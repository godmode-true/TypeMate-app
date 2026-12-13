const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const Module = require("node:module");
const { createMockVscode, withMockVscode } = require("./mock-vscode");

test("correction feedback shows the original and the accented replacement together", (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const document = {};
  const items = new Map();
  let changeEditor;
  const window = {
    activeTextEditor: { document },
    createStatusBarItem(id, alignment, priority) {
      const item = { alignment, priority, show() { this.visible = true; }, hide() { this.visible = false; }, dispose() {} };
      items.set(id, item);
      return item;
    },
    onDidChangeActiveTextEditor(listener) { changeEditor = listener; },
  };
  const feedback = withMockVscode(() =>
    require("../vscode-extension/typemate-vscode/lib/sage-autocorrect-feedback"), { window });
  t.after(feedback.disposeSageAutocorrectFeedback);
  feedback.registerCorrectionMessages({ subscriptions: [] });
  const original = items.get("typemate.correctionOriginal");
  const corrected = items.get("typemate.correctionMessage");
  const replacement = feedback.correctionReplacementFeedback("Пирвет", "Привет", "");

  feedback.showCorrectionMessage(document, replacement);
  assert.deepEqual([original.text, corrected.text], ["Пирвет →", "Привет"]);
  assert.equal(original.alignment, corrected.alignment);
  assert.ok(original.priority > corrected.priority);
  assert.equal(original.color, undefined);
  assert.equal(corrected.color, "#f8cf6d");
  assert.equal(original.tooltip, "Пирвет → Привет");
  assert.equal(corrected.tooltip, original.tooltip);
  assert.equal(original.visible && corrected.visible, true);

  t.mock.timers.tick(1500);
  feedback.showCorrectionMessage(document, feedback.correctionReplacementFeedback("опчетка", "опечатка", ""));
  t.mock.timers.tick(501);
  assert.equal(original.visible && corrected.visible, true);
  t.mock.timers.tick(1500);
  assert.equal(original.visible || corrected.visible, false);

  feedback.showCorrectionMessage(document, replacement);
  feedback.showCorrectionMessage(document, "Фрагмент удалён");
  assert.equal(original.visible, false);
  assert.equal(corrected.text, "$(check) Фрагмент удалён");
  changeEditor();
  assert.equal(original.visible || corrected.visible, false);
  feedback.showCorrectionMessage({}, replacement);
  assert.equal(original.visible || corrected.visible, false);
});

test("a native replacement signal contains the applied text and leaves no stale message without the desktop app", {
  skip: process.platform !== "win32",
}, async (t) => {
  const os = require("node:os");
  const path = require("node:path");
  const root = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-editor-feedback-"));
  const originalAppData = process.env.APPDATA;
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/editor-status-bar");
  const cached = require.cache[modulePath];
  delete require.cache[modulePath];
  t.after(async () => {
    if (originalAppData === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = originalAppData;
    if (cached) require.cache[modulePath] = cached;
    else delete require.cache[modulePath];
    await fs.rm(root, { recursive: true, force: true });
  });
  process.env.APPDATA = root;
  const document = { fileName: path.join(root, "Интервью.txt") };
  const window = { state: { focused: true }, activeTextEditor: { document } };
  const { sendEditorReplacementFeedback, sendCharacterCountFeedback, sendManualCorrectionSound, showCenteredHotstringPreview, showEditorPreview, sendEditorSound } =
    withMockVscode(() => require(modulePath), { window });
  const feedback = { originalText: "бор →", correctedText: "Borjomi" };
  const directory = path.join(root, "TypeMate", "editor-feedback-events");
  async function readSignal() {
    for (let tries = 0; tries < 40; tries += 1) {
      const signal = (await fs.readdir(directory).catch(() => [])).find((name) => name.endsWith(".signal"));
      if (signal) {
        const file = path.join(directory, signal);
        const lines = (await fs.readFile(file, "utf8")).split("\n");
        return { file, lines };
      }
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.fail("TypeMate did not publish the editor feedback signal");
  }

  const first = sendEditorReplacementFeedback(document, feedback);
  const { file, lines } = await readSignal();
  assert.deepEqual(lines.slice(1), ["1000", "22", "Интервью.txt", "correction", "бор →", "Borjomi"]);
  await fs.unlink(file);
  assert.equal(await first, true);

  const copied = sendCharacterCountFeedback(document, 11424);
  const confirmation = await readSignal();
  assert.deepEqual(confirmation.lines.slice(1, 5), ["1000", "22", "Интервью.txt", "count-copy"]);
  assert.match(confirmation.lines[5], /Скопировано.*СБП/u);
  assert.equal(confirmation.lines[6], "11424", "the emphasized value must match the clipboard digits exactly");
  await fs.unlink(confirmation.file);
  assert.equal(await copied, true);

  document.version = 4;
  assert.equal(sendManualCorrectionSound(document, 4), null, "no edit occurred");
  const cue = sendManualCorrectionSound(document, 3);
  const manual = await readSignal();
  assert.match(manual.lines[0], /^\d{13}$/u);
  assert.deepEqual(manual.lines.slice(1), ["Интервью.txt", "manual-fix"]);
  await fs.unlink(manual.file);
  assert.equal(await cue, true);
  const undone = sendManualCorrectionSound(document, 3);
  document.version += 1;
  assert.equal(await undone, false);
  assert.deepEqual(await fs.readdir(directory), []);

  const lock = showEditorPreview(document, { originalText: "Повтор имени", correctedText: "Ctrl+Backspace" }, "speaker-block");
  const lockSignal = await readSignal();
  assert.deepEqual(lockSignal.lines.slice(4), ["speaker-block", "Повтор имени", "Ctrl+Backspace"]);
  await fs.rename(lockSignal.file, lockSignal.file + ".preview");
  assert.equal(await lock.shown, true);
  assert.equal(await lock.renew(), true);
  const rejected = sendEditorSound(document, "speaker-blocked");
  const rejectedSignal = await readSignal();
  assert.deepEqual(rejectedSignal.lines.slice(1), ["Интервью.txt", "speaker-blocked"]);
  await fs.unlink(rejectedSignal.file);
  assert.equal(await rejected, true);
  lock.dispose();
  assert.equal(await lock.renew(), false);

  const preview = showCenteredHotstringPreview(document, feedback);
  const previewSignal = await readSignal();
  assert.deepEqual(previewSignal.lines.slice(1), ["1000", "22", "Интервью.txt", "hotstring-preview", "бор →", "Borjomi"]);
  await fs.rename(previewSignal.file, previewSignal.file + ".preview");
  assert.equal(await preview.shown, true);
  preview.dispose();
  assert.equal(await showCenteredHotstringPreview(document, feedback).shown, false);
  assert.equal(await sendEditorReplacementFeedback(document, feedback), false);
  assert.deepEqual(await fs.readdir(directory), []);
  window.state.focused = false;
  assert.equal(sendCharacterCountFeedback(document, 11424), null);
  assert.equal(sendEditorReplacementFeedback(document, feedback), null);
  assert.equal(sendManualCorrectionSound(document, 4), null);
});

test("keyboard movement follows the newest caret under VLC and normal scrolling resumes when it closes", {
  skip: process.platform !== "win32",
}, async (t) => {
  let now = 1000;
  t.mock.method(Date, "now", () => now);
  let marker = String(process.pid);
  t.mock.method(fs, "readFile", async () => marker);

  const document = { languageId: "plaintext", version: 1, lineCount: 80, lineAt: () => ({ text: "Текст" }) };
  const reveals = [];
  const editor = {
    document,
    visibleRanges: [{ contains: (position) => position.line >= 40 && position.line < 60 }],
    revealRange: (range, where) => reveals.push([range.start.line, where]),
  };
  let selectionChanged;
  let documentChanged;
  const ignore = () => {};
  const vscode = createMockVscode({ window: {
    activeTextEditor: editor,
    state: { focused: true },
    onDidChangeActiveTextEditor: ignore,
    onDidChangeVisibleTextEditors: ignore,
    onDidChangeTextEditorSelection: (listener) => { selectionChanged = listener; },
    onDidChangeWindowState: ignore,
  } });
  vscode.commands.executeCommand = (name, args) => reveals.push([name, args]);
  Object.assign(vscode.workspace, {
    onDidChangeTextDocument: (listener) => { documentChanged = listener; },
    onWillSaveTextDocument: ignore,
    onDidSaveTextDocument: ignore,
    onDidOpenTextDocument: ignore,
    onDidChangeConfiguration: ignore,
  });

  const originalLoad = Module._load;
  const modulePath = "../vscode-extension/typemate-vscode/lib/editor-event-handlers";
  const handlers = (() => {
    Module._load = (id, parent, main) => id === "vscode" ? vscode : originalLoad(id, parent, main);
    try { return require(modulePath); }
    finally { Module._load = originalLoad; }
  })();
  handlers.registerEditorEventHandlers({ subscriptions: [] });

  const moveCaret = (line, kind = vscode.TextEditorSelectionChangeKind.Keyboard, isEmpty = true) => {
    editor.selection = { isEmpty, active: { line, character: 4 } };
    selectionChanged({ textEditor: editor, selections: [editor.selection], kind });
  };
  const flushEvents = () => new Promise(setImmediate);
  moveCaret(46);
  moveCaret(45);
  await flushEvents();
  assert.deepEqual(reveals, [["revealLine", { lineNumber: 45, at: "bottom" }]]);
  assert.equal(fs.readFile.mock.callCount(), 1);
  moveCaret(46, vscode.TextEditorSelectionChangeKind.Mouse);
  moveCaret(44, vscode.TextEditorSelectionChangeKind.Keyboard, false);
  await flushEvents();
  assert.equal(reveals.length, 1);

  document.version += 1;
  documentChanged({ document, contentChanges: [{ range: { start: { line: 44, character: 3 } }, text: " " }] });
  moveCaret(44);
  await flushEvents();
  assert.equal(reveals.length, 1, "a space in the current line must leave the viewport alone");

  document.version += 1;
  documentChanged({ document, contentChanges: [{ range: { start: { line: 44, character: 0 } }, text: "Вторая\nПервая" }] });
  moveCaret(45);
  await flushEvents();
  assert.equal(reveals.length, 1, "a line reorder must not be treated as caret navigation");

  document.version += 1;
  documentChanged({ document, contentChanges: [{ range: { start: { line: 45, character: 12 } }, text: "\r\n    " }] });
  moveCaret(46);
  await flushEvents();
  assert.deepEqual(reveals.pop(), ["revealLine", { lineNumber: 46, at: "bottom" }]);

  marker = "";
  now += 300;
  moveCaret(43);
  await flushEvents();
  assert.equal(reveals.length, 1);
  moveCaret(60, vscode.TextEditorSelectionChangeKind.Command);
  handlers.revealTranscriptCaret(editor);
  await flushEvents();
  assert.deepEqual(reveals[1], [60, vscode.TextEditorRevealType.Default]);
});

test("the participant menu groups assignment transfers first and separates reset", async () => {
  let menu;
  const actions = withMockVscode(() =>
    require("../vscode-extension/typemate-vscode/lib/participant-names-actions"), { window: {
    async showQuickPick(items) { menu = items; },
  } });
  await actions.handleParticipantNamesActions();
  const [load, save, separator, reset] = menu;
  assert.match(load.label, /^\$\(arrow-circle-down\) Импорт.*TXT/u);
  assert.match(save.label, /^\$\(arrow-circle-up\) Экспорт.*TXT/u);
  assert.equal(separator.kind, createMockVscode().QuickPickItemKind.Separator);
  assert.equal(separator.run, undefined);
  assert.equal(menu.at(-1), reset);
  assert.match(reset.label, /^\$\(discard\) Сбросить/u);
  assert.match(reset.description, /истории/u);
});

test("the TypeMate menu opens on a useful action and never offers an absent log", async (t) => {
  const window = { async showQuickPick(items) { this.items = items.filter((item) => item.run); } };
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/typemate-status-bar");
  const previous = require.cache[modulePath];
  delete require.cache[modulePath];
  t.after(() => {
    if (previous) require.cache[modulePath] = previous;
    else delete require.cache[modulePath];
  });
  const bar = withMockVscode(() => require(modulePath), { window });
  let job = null;
  bar.configureTypeMateStatusBar({
    getCachedTypeMateAppRunning: () => true,
    resolveStatusBarDisplayJob: () => job,
    jobDisplayName: () => "Интервью",
  });
  await bar.handleOpenCurrentJobActions();
  assert.match(window.items[0].label, /Настройки/u);
  assert.match(window.items.at(-1).label, /Закрыть/u);
  window.activeTextEditor = { document: { lineCount: 1, languageId: "plaintext", uri: { scheme: "file", fsPath: "a.txt" } } };
  job = { id: "one", logPath: __filename + ".missing" };
  await bar.handleOpenCurrentJobActions();
  assert.match(window.items[0].label, /Вычитка/u);
  assert.ok(window.items.some((item) => item.label.includes("перед сдачей")));
  assert.ok(!window.items.some((item) => item.label.includes("журнал")));
  job.logPath = __filename;
  await bar.handleOpenCurrentJobActions();
  assert.ok(window.items.some((item) => item.label.includes("журнал")));
});
