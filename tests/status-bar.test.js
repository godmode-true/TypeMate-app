const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { createMockVscode } = require("./mock-vscode");

const items = new Map();
const messages = [];
const vscode = createMockVscode();
vscode.commands.registerCommand = () => ({ dispose() {} });
Object.assign(vscode.window, {
  onDidChangeActiveTextEditor: () => ({ dispose() {} }),
  createStatusBarItem(id, alignment, priority) {
    assert.equal(typeof id, "string");
    assert.ok(!items.has(id), "independent visibility requires distinct item IDs");
    const item = {
      alignment, priority,
      show() { this.visible = true; },
      hide() { this.visible = false; },
      dispose() { items.delete(id); },
    };
    items.set(id, item);
    return item;
  },
  setStatusBarMessage: (message) => messages.push(message),
  showQuickPick: async () => undefined,
});

// Use real status bar and suggestion code, controlling only the editor and scan results.
let problems = [];
const originalLoad = Module._load;
const lib = "../vscode-extension/typemate-vscode/lib/";
let bar, review, source, kind, showDictionaryMenu, placeCaretAfterEdit;
try {
  Module._load = (request, ...args) => request === "vscode" ? vscode : originalLoad(request, ...args);
  bar = require(lib + "typemate-status-bar");
  ({ showDictionaryMenu } = require(lib + "dictionary-menu"));
  ({ placeCaretAfterEdit } = require(lib + "transcript-view-state"));
  require(lib + "problem-navigation-shared").configureProblemNavigation({ createStatusBarItem: bar.createStatusBarItem });
  require(lib + "problem-document-problems").getNavigableDocumentProblems = () => problems;
  require(lib + "problems").getSageScanProgress = () => ({ visible: false });
  source = require(lib + "russian-spelling-problems").RUSSIAN_SPELLING_SOURCE;
  kind = require(lib + "problem-shared").PROBLEM_KIND_TEXT_CORRECTION;
  review = require(lib + "problem-status-bar");
} finally {
  Module._load = originalLoad;
}

const flush = () => new Promise(setImmediate);

test("the status bar ignores late VLC results and never stops a stale or different job", async (t) => {
  let release;
  const first = new Promise((resolve) => { release = resolve; });
  let job = { id: "a", status: "transcribing" };
  const sent = [];
  const subscriptions = [];
  bar.configureTypeMateStatusBar({
    clearScheduledTimer: (timer, clear) => clear(timer),
    isTypeMateAppRunning: async () => true,
    readVlcStatus: () => first,
    resolveStatusBarDisplayJob: (_state, vlc) => vlc?.old ? { id: "old", status: "failed" } : job,
    statusBarProgressText: (job) => job.id,
    statusBarJobText: (job) => job.id,
    resolveStatusBarPrimaryJobAction: require(lib + "typemate-status").resolveStatusBarPrimaryJobAction,
    requestTypeMateJobAction: (...args) => { sent.push(args); return true; },
  });
  t.after(() => {
    bar.disposeTypeMateStatusBar();
    for (const sub of subscriptions) sub.dispose();
  });
  bar.registerTypeMateStatusBar({ subscriptions });
  await flush();
  bar.configureTypeMateStatusBar({ readVlcStatus: async () => ({}) });
  bar.updateTypeMateStatusBar();
  await flush();
  const status = items.get("typemate.connection");
  assert.equal(status.text, "a");
  release({ old: true });
  await flush();
  assert.equal(status.text, "a");
  job = null;
  await bar.handleOpenCurrentJobActions();
  assert.deepEqual(sent, []);
  job = { id: "b", status: "transcribing" };
  await bar.handleOpenCurrentJobActions();
  assert.deepEqual(sent, []);
  assert.match(messages.at(-1), /изменилась/u);
  await flush();
  assert.equal(status.text, "b");
  await bar.handleOpenCurrentJobActions();
  assert.deepEqual(sent, [["stopJob", "b"]]);
  await flush();
  job = { id: "b", polishPaused: true };
  await bar.handleOpenCurrentJobActions();
  assert.deepEqual(sent, [["stopJob", "b"]], "the same job changed from stop to resume");
  await flush();
  assert.match(status.accessibilityInformation.label, /Продолжить/u);
  bar.configureTypeMateStatusBar({ isTypeMateAppRunning: async () => false, formatTypeMateAppStatusText: () => "offline" });
  bar.updateTypeMateStatusBar();
  await flush();
  assert.equal(status.text, "offline");
});

test("navigation uses the configured target even with a custom label or icon", async (t) => {
  const configured = [
    { target: "search", label: "Найти текст" },
    { target: "settings", label: "$(tools) Мои параметры" },
    { target: "command.example.open", label: "Моя команда" },
  ];
  const invoked = [];
  t.mock.method(vscode.workspace, "getConfiguration", () => ({ get: () => configured }));
  t.mock.method(vscode.window, "showQuickPick", async (rows) => {
    assert.deepEqual(rows.map((item) => item.label), ["$(search) Найти текст", configured[1].label, configured[2].label]);
    return rows[0];
  });
  vscode.commands.executeCommand = async (id) => invoked.push(id);
  t.after(() => { delete vscode.commands.executeCommand; });
  await bar.showWorkbenchNavMenu();
  assert.deepEqual(invoked, ["workbench.view.search"]);
});

test("the participant menu stays reachable for default names and after a reset", (t) => {
  const { DEFAULT_NAMES, participantNameStatusEntries } = require(lib + "participant-names");
  let names = [...DEFAULT_NAMES];
  const subscriptions = [];
  bar.configureTypeMateStatusBar({
    clearScheduledTimer: (timer, clear) => clear(timer),
    isTypeMateAppRunning: async () => false,
    readParticipantNames: () => names,
    participantNameStatusEntries,
  });
  t.after(() => {
    bar.disposeTypeMateStatusBar();
    for (const sub of subscriptions) sub.dispose();
  });
  bar.registerTypeMateStatusBar({ subscriptions });
  const dictionary = items.get("typemate.dictionary");
  assert.equal(dictionary.alignment, vscode.StatusBarAlignment.Right);
  assert.equal(dictionary.text, "$(book)");
  assert.equal(dictionary.visible, true);
  assert.equal(dictionary.command, "typemate.showDictionaryMenu");
  assert.match(dictionary.accessibilityInformation.label, /словарь/iu);
  const item = items.get("typemate.participantNames");
  const checkMenu = (text) => {
    assert.equal(item.visible, true);
    assert.equal(item.command, "typemate.showParticipantNamesActions");
    assert.equal(item.text, text);
    assert.match(item.accessibilityInformation.label, /Имена участников/u);
  };
  checkMenu("$(organization)");
  names[1] = DEFAULT_NAMES[1].toUpperCase();
  bar.updateParticipantNamesStatusBar();
  checkMenu("$(organization)");
  names[0] = "Алина";
  names[3] = "Ринат";
  bar.updateParticipantNamesStatusBar();
  checkMenu("$(organization) 2");
  assert.match(item.tooltip, /1: Алина/u);
  assert.match(item.tooltip, /4: Ринат/u);
  names = [];
  bar.updateParticipantNamesStatusBar();
  checkMenu("$(organization)");
  assert.doesNotMatch(item.tooltip, /Алина|Ринат/u);
});

test("the job indicator distinguishes destructive actions and reports stopped jobs even without progress", () => {
  const { statusBarTooltip, formatTypeMateAppStatusText } = require(lib + "typemate-status");
  assert.notEqual(formatTypeMateAppStatusText(true, "stopJob"), formatTypeMateAppStatusText(true));
  assert.notEqual(formatTypeMateAppStatusText(true, "pausePolishJob"), formatTypeMateAppStatusText(true, "stopJob"));
  assert.match(statusBarTooltip({ id: "test", status: "failed" }), /Ошибка/u);
  assert.match(statusBarTooltip({ id: "test", status: "cancelled" }), /остановлено/u);
});

test("spelling in the status bar offers a direct edit only for one confident suggestion", (t) => {
  const start = new vscode.Position(0, 0);
  const end = new vscode.Position(0, 3);
  const document = {
    lineCount: 1, languageId: "plaintext", version: 3, uri: vscode.Uri.file("test.txt"),
    lineAt: () => ({ text: "ыбл" }), getText: () => "ыбл",
  };
  vscode.window.activeTextEditor = { document, selection: { start, end, active: end, isEmpty: false } };
  const subscriptions = [];
  t.after(() => {
    vscode.window.activeTextEditor = null;
    review.disposeProblemStatusBars();
    for (const sub of subscriptions) sub.dispose();
  });
  review.registerProblemStatusBars({ subscriptions });
  const fragment = items.get("typemate.problemFragment");
  const render = (...rankedFixes) => {
    problems = [{ source, kind, key: "typo", fragment: "ыбл", start, end, rankedFixes }];
    review.updateProblemStatusBars();
  };
  const fix = { id: "one", replacement: "был", isPreferred: true };
  render(fix);
  assert.equal(fragment.text, "→ был");
  assert.equal(fragment.command.command, "typemate.fixProblem");
  assert.deepEqual(fragment.command.arguments, ["test.txt", "typo", "one", 3]);
  render({ ...fix, requiresSelection: true });
  assert.equal(fragment.command, "typemate.showCurrentProblemActions");
  assert.equal(items.get("typemate.problemFix").visible, false);
  render(fix, { id: "two", replacement: "былъ" });
  assert.equal(fragment.command, "typemate.showCurrentProblemActions");
  render({ ...fix, replacement: "$(check)" });
  assert.equal(fragment.command, "typemate.showCurrentProblemActions");
  vscode.window.activeTextEditor = null;
  review.updateProblemStatusBars();
  assert.equal(fragment.visible, false);
  assert.equal(items.get("typemate.problemCount").visible, false);
});

test("both halves of a completed correction reveal only its exact text and never reapply it", (t) => {
  const feedback = require(lib + "sage-autocorrect-feedback");
  const shared = require(lib + "problem-navigation-shared");
  feedback.disposeSageAutocorrectFeedback();
  const handlers = new Map();
  const subscriptions = [];
  t.mock.method(vscode.commands, "registerCommand", (key, fn) => {
    handlers.set(key, fn);
    return { dispose() { handlers.delete(key); } };
  });
  t.after(() => {
    vscode.window.activeTextEditor = null;
    shared.clearProblemNavigationKey();
    review.disposeProblemStatusBars();
    feedback.disposeSageAutocorrectFeedback();
    for (const sub of subscriptions) sub.dispose();
  });
  const phrase = "восьмой класс и начало следующего учебного года";
  const prefix = phrase + ". Другой вариант — ";
  let text = prefix + phrase + ".";
  const document = {
    lineCount: 1, languageId: "plaintext", version: 7, uri: vscode.Uri.file("review.txt"),
    eol: vscode.EndOfLine.LF, lineAt: () => ({ text }),
    offsetAt: (p) => p.character, positionAt: (offset) => new vscode.Position(0, offset),
    getText: (range) => range ? text.slice(range.start.character, range.end.character) : text,
  };
  const start = document.positionAt(prefix.length);
  const caret = { isEmpty: true, active: document.positionAt(text.length - 1) };
  const jumps = [];
  const editor = { document, selection: caret, revealRange: (...args) => jumps.push(args) };
  vscode.window.activeTextEditor = editor;
  problems = [];
  review.registerProblemStatusBars({ subscriptions });
  const target = { editor, start, version: document.version };
  const pair = feedback.correctionReplacementFeedback("возьмой", phrase, "", target);
  shared.setProblemReviewOutcome(editor, { anchor: caret.active, feedback: pair });
  review.updateProblemStatusBars();
  const before = items.get("typemate.problemFragment");
  const after = items.get("typemate.problemFix");
  assert.ok(before.visible && after.visible && after.text.length < phrase.length);
  const invoke = (command) => handlers.get(command.command)(...command.arguments);
  for (const item of [before, after]) {
    assert.equal(invoke(item.command), true);
    assert.deepEqual(editor.selection.anchor, start);
    assert.equal(editor.selection.active.character, prefix.length + phrase.length);
    assert.deepEqual(jumps.at(-1), [editor.selection, vscode.TextEditorRevealType.InCenterIfOutsideViewport]);
    editor.selection = caret;
  }
  const stale = before.command;
  vscode.window.activeTextEditor = { ...editor };
  assert.equal(invoke(stale), false);
  vscode.window.activeTextEditor = editor;
  text = prefix + "другая фраза.";
  assert.equal(invoke(stale), false, "must not fall back to another identical match");
  text = prefix + phrase + ".";
  document.version++;
  assert.equal(invoke(stale), false, "undo and redo invalidate the old target");
  assert.equal(jumps.length, 2);
  shared.setProblemReviewOutcome(editor, { feedback: "Фрагмент удалён" });
  review.updateProblemStatusBars();
  assert.equal(before.command, undefined);
  assert.equal(after.visible, false);

  // The short-lived status items also support a pasted phrase with Windows line breaks.
  const lines = ["Текст:  первый", "второй ."];
  const secondLine = lines[0].length + 2;
  text = lines.join("\r\n");
  Object.assign(document, {
    eol: vscode.EndOfLine.CRLF, lineCount: 2,
    offsetAt: ({ line, character }) => (line ? secondLine : 0) + character,
    positionAt: (offset) => offset < secondLine
      ? new vscode.Position(0, offset) : new vscode.Position(1, offset - secondLine),
    getText: (range) => text.slice(document.offsetAt(range.start), document.offsetAt(range.end)),
  });
  const multiline = feedback.correctionReplacementFeedback("старый", " первый\nвторой ", "", {
    editor, start: document.positionAt(7), version: document.version,
  });
  feedback.showCorrectionMessage(document, multiline);
  const temporary = items.get("typemate.correctionMessage");
  const jump = temporary.command;
  assert.equal(invoke(jump), true);
  assert.deepEqual(editor.selection.anchor, new vscode.Position(0, 8));
  assert.deepEqual(editor.selection.active, new vscode.Position(1, 6));
  feedback.showCorrectionMessage(document, "Фрагмент удалён");
  assert.equal(temporary.command, undefined);
  assert.equal(invoke(jump), false);
});

test("the dictionary can undo only newly added forms, edit one word and retire a saved rule without moving the editor", async (t) => {
  const words = require(lib + "accepted-words");
  const rules = require(lib + "spelling-replacements");
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-dictionary-"));
  const previous = process.env.APPDATA;
  const priorLocal = process.env.LOCALAPPDATA;
  const priorPython = process.env.TYPEMATE_PYTHON;
  process.env.APPDATA = root;
  process.env.LOCALAPPDATA = root;
  const originalWindow = { ...vscode.window };
  const originalDocuments = vscode.workspace.textDocuments;
  t.after(() => {
    rules.disposeSpellingReplacements();
    if (previous === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = previous;
    if (priorLocal === undefined) delete process.env.LOCALAPPDATA;
    else process.env.LOCALAPPDATA = priorLocal;
    if (priorPython === undefined) delete process.env.TYPEMATE_PYTHON;
    else process.env.TYPEMATE_PYTHON = priorPython;
    delete vscode.window.createQuickPick;
    Object.assign(vscode.window, originalWindow);
    vscode.workspace.textDocuments = originalDocuments;
    fs.rmSync(root, { recursive: true, force: true });
  });
  const file = words.ensureAcceptedWordsFile();
  const initial = "\uFEFF# заметка\r\nКоллега, тест; опечатка\r\n; конец";
  fs.writeFileSync(file, initial);
  const read = () => fs.readFileSync(file, "utf8");
  let refresh = 0;
  const errors = [];
  vscode.workspace.textDocuments = [];
  vscode.window.showErrorMessage = (error) => errors.push(error);
  const choose = async (...steps) => {
    vscode.window.createQuickPick = () => ({
      value: "", selectedItems: [], activeItems: [],
      onDidChangeValue(fn) { this.change = fn; },
      onDidAccept(fn) { this.accept = fn; },
      onDidHide(fn) { this.hide = fn; },
      show() {}, dispose() {},
      set busy(busy) {
        if (busy) return;
        const match = steps.shift();
        const item = typeof match === "function" ? match(this) : this.items.find((entry) => match.test(entry.label));
        if (!item) throw new Error("Missing dictionary choice " + match);
        this.selectedItems = [item];
        this.accept();
      },
    });
    vscode.window.showQuickPick = async (items) => {
      const match = steps.shift();
      if (typeof match === "function") return match(items);
      return items.find((item) => match.test(item.label));
    };
    vscode.window.showInputBox = async () => steps.shift();
    vscode.window.showWarningMessage = async () => steps.shift();
    await showDictionaryMenu(() => { refresh++; });
    assert.deepEqual(steps, []);
  };
  words.addAcceptedWord("Коллегами", ["коллега", "коллегой"]);
  await choose(/Отменить добавление/u, "Убрать из словаря");
  assert.equal(read(), initial);
  await choose(/^тест$/u, /Исправить/u, "текст");
  assert.equal(read(), initial.replace("тест", "текст"));
  await choose(/^опечатка$/u, /Удалить/u, undefined);
  assert.equal(refresh, 2);
  await choose(/^опечатка$/u, /Удалить/u, "Удалить");
  const edited = "\uFEFF# заметка\r\nКоллега, текст\r\n; конец";
  assert.equal(read(), edited);
  assert.equal(words.readAcceptedWordKeySet().has("опечатка"), false);
  assert.equal(refresh, 3);
  assert.deepEqual(errors, []);
  vscode.workspace.textDocuments = [{ isDirty: true, uri: { scheme: "file", fsPath: file } }];
  await choose(/^Коллега$/u, /Удалить/u, "Удалить");
  assert.match(errors.pop(), /несохранённые/u);
  assert.equal(read(), edited);
  const opened = words.acceptedWordsSnapshot();
  fs.appendFileSync(file, "\r\nДобавили");
  assert.throws(() => words.changeAcceptedWord(opened, "Коллега", ""), /изменился/u);
  assert.equal(read(), edited + "\r\nДобавили");
  vscode.workspace.textDocuments = [];
  const annotated = edited + "\r\nДобавили # заметка";
  fs.writeFileSync(file, annotated);
  await choose(/^Добавили$/u, /Удалить/u, "Удалить");
  assert.match(errors.pop(), /редакторе/u);
  assert.equal(read(), annotated);
  rules.saveSpellingReplacement("нте", "нет");
  await choose(/Автозамены/u, /нте → нет/u, /Исправить/u, "неа");
  assert.equal(rules.readSpellingReplacements().нте, "неа");
  assert.throws(() => rules.changeSpellingReplacement("нте", "нет", ""), /изменилась/u);
  await choose(/Автозамены/u, /нте → неа/u, /Удалить/u, "Удалить");
  assert.equal(rules.readSpellingReplacements().нте, undefined);
  assert.deepEqual(errors, []);

  // Simulate the CLI with a tiny family. Real inflection is covered in russian-morph.test.js.
  const scripts = path.join(root, "TypeMate", "Runtime", "scripts");
  fs.mkdirSync(scripts, { recursive: true });
  process.env.TYPEMATE_PYTHON = process.execPath;
  fs.writeFileSync(path.join(scripts, "russian-morph-cli.py"), `
    const words = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    if (words.includes("чекает")) console.log(JSON.stringify([["чекать", "чекаю", "чекает", "чекаем"]]));
  `);
  const partial = "\uFEFF# слова\r\nчекает, тест\r\n; конец";
  fs.writeFileSync(file, partial);
  await choose(/^чекает$/, /недостающие формы/, "Добавить");
  assert.deepEqual(words.readAcceptedWords(), ["тест", "чекаем", "чекает", "чекать", "чекаю"]);
  await choose(/Отменить добавление/, "Убрать из словаря");
  assert.equal(read(), partial);
  await choose(/^чекает$/, /недостающие формы/, "Добавить");
  await choose((picker) => {
    assert.equal(picker.items.filter((item) => item.group).length, 2);
    picker.change("чекаю");
    return picker.items.find((item) => item.label === "чекаю" && item.description.includes("чекать"));
  }, /Выбрать словоформы/, (items) => {
    assert.ok(items.every((entry) => entry.picked));
    return items.filter((entry) => entry.label !== "чекаем");
  }, "Удалить");
  assert.ok(!words.readAcceptedWordKeySet().has("чекаем"));
  assert.ok(words.readAcceptedWordKeySet().has("чекаю"));
  const beforeCancel = read();
  await choose(/^чекать$/, /Удалить все формы/, undefined);
  assert.equal(read(), beforeCancel);
  await choose(/^чекать$/, /Удалить все формы/, "Удалить");
  assert.equal(read(), "\uFEFF# слова\r\n тест\r\n; конец\r\n");
  assert.deepEqual(errors, []);
});

test("post-edit positioning leaves the viewport still unless the new caret is outside it", () => {
  const original = vscode.window.activeTextEditor;
  const reveals = [];
  const editor = {
    document: {},
    visibleRanges: [{ contains: (p) => p.line >= 20 && p.line <= 30 }],
    revealRange: (range) => reveals.push(range.start.line),
  };
  try {
    vscode.window.activeTextEditor = editor;
    placeCaretAfterEdit(editor, new vscode.Position(28, 7));
    assert.equal(editor.selection.active.character, 7);
    assert.deepEqual(reveals, []);
    placeCaretAfterEdit(editor, new vscode.Position(31, 0));
    vscode.window.activeTextEditor = undefined;
    placeCaretAfterEdit(editor, new vscode.Position(32, 0));
    assert.deepEqual(reveals, [31]);
  } finally {
    vscode.window.activeTextEditor = original;
  }
});
