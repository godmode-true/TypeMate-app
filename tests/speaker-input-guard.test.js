const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const { createMockVscode } = require("./mock-vscode");

test("only the empty reply of a repeated known speaker rejects typing, and each rejected key gets one cue", async (t) => {
  const vscode = createMockVscode();
  const events = {};
  const commands = new Map();
  const sent = [];
  const cues = [];
  const lines = ["Респондент: Всё понятно.", "Респондент: "];
  const document = {
    languageId: "plaintext", uri: { scheme: "file" }, version: 1, lineCount: 2,
    lineAt: (line) => ({ text: lines[line] }),
  };
  const editor = {
    document,
    selection: { isEmpty: true, active: new vscode.Position(1, lines[1].length) },
    get selections() { return [this.selection]; },
  };
  const status = {
    show() { this.visible = true; },
    dispose() { this.visible = false; },
  };
  let enabled = true;
  Object.assign(vscode.window, {
    activeTextEditor: editor,
    createStatusBarItem: () => status,
    onDidChangeTextEditorSelection: (fn) => { events.select = fn; },
    onDidChangeActiveTextEditor: (fn) => { events.editor = fn; },
    onDidChangeWindowState: (fn) => { events.window = fn; },
  });
  Object.assign(vscode.workspace, {
    onDidChangeTextDocument: (fn) => { events.change = fn; },
    onDidChangeConfiguration: (fn) => { events.config = fn; },
    getConfiguration: () => ({ get: () => enabled }),
  });
  vscode.commands.registerCommand = (id, fn) => {
    assert.ok(!commands.has(id));
    commands.set(id, fn);
    return { dispose: () => commands.delete(id) };
  };
  vscode.commands.executeCommand = (id, args) => {
    if (id === "default:type") sent.push(args);
  };
  const load = Module._load;
  let handlers, digits, inline;
  try {
    Module._load = (name, ...args) => name === "vscode" ? vscode : load.call(Module, name, ...args);
    const feedback = require("../vscode-extension/typemate-vscode/lib/editor-status-bar");
    t.mock.method(feedback, "showEditorPreview", () => null);
    t.mock.method(feedback, "sendEditorSound", (doc, kind) => cues.push([doc, kind]));
    handlers = require("../vscode-extension/typemate-vscode/lib/speaker-paragraph-handlers");
    digits = require("../vscode-extension/typemate-vscode/lib/line-start-actions");
    inline = require("../vscode-extension/typemate-vscode/lib/inline-completion-actions");
  } finally {
    Module._load = load;
  }
  const subscriptions = [];
  handlers.configureSpeakerParagraphHandlers({ readParticipantNames: () => ["Саша"] });
  handlers.registerSpeakerDraftBackspace({ subscriptions });
  assert.ok(status.visible);
  assert.match(status.text, /Ctrl\+Backspace/u);
  const type = commands.get("type");
  type({ text: "а" });
  type({ text: " " });
  await digits.handleParticipantDigit(1);
  await inline.queueAcceptPreferredInlineCompletion();
  assert.equal(cues.length, 4);
  assert.ok(cues.every(([doc, kind]) => doc === document && kind === "speaker-blocked"));
  assert.deepEqual(sent, []);

  function move(line, character = lines[line].length, isEmpty = true) {
    editor.selection = { isEmpty, active: new vscode.Position(line, character) };
    events.select({ textEditor: editor });
  }
  move(1, 2);
  assert.ok(!status.visible && !commands.has("type"), "the name stays editable");
  type({ text: "и" });
  assert.deepEqual(sent, [{ text: "и" }], "late commands still reach the editor");
  move(1);
  assert.ok(commands.has("type"));
  move(1, lines[1].length, false);
  assert.ok(!commands.has("type"), "the user can replace selected text");
  for (const [previous, current] of [
    ["Саша: Да.", "Саша: Здесь уже есть текст."], ["Модератор: Да.", "Респондент: "],
    ["Цена: 90", "Цена: "], ["", "Саша: "], ["Продолжение фразы.", "Респондент: "],
  ]) {
    lines.splice(0, 2, previous, current);
    move(1);
    assert.ok(!commands.has("type"), current);
  }
  lines.splice(0, 2, "САША: Да.", "Саша: ");
  move(1);
  assert.ok(commands.has("type"));
  enabled = false;
  events.config({ affectsConfiguration: () => true });
  assert.ok(!commands.has("type"));
  enabled = true;
  move(1);
  vscode.window.activeTextEditor = undefined;
  events.editor();
  assert.ok(!status.visible && !commands.has("type"));
  assert.equal(cues.length, 4);
  for (const disposable of subscriptions) disposable?.dispose();
});

test("a slow centered speaker warning never shifts status controls or leaves a stale fallback", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "setInterval"] });
  const vscode = createMockVscode();
  const editor = {
    document: { version: 1 },
    selections: [{}],
    selection: { isEmpty: true, active: new vscode.Position(1, 12) },
  };
  const statuses = [];
  vscode.window.activeTextEditor = editor;
  vscode.window.createStatusBarItem = () => {
    const status = {
      show() { this.visible = true; },
      dispose() { this.visible = false; },
    };
    statuses.push(status);
    return status;
  };
  vscode.commands.registerCommand = () => ({ dispose() {} });
  vscode.commands.executeCommand = () => {};
  const previews = [];
  const id = require.resolve("../vscode-extension/typemate-vscode/lib/speaker-input-guard");
  const previous = require.cache[id];
  const load = Module._load;
  let guard;
  try {
    delete require.cache[id];
    Module._load = (name, ...args) => name === "vscode" ? vscode : load.call(Module, name, ...args);
    const feedback = require("../vscode-extension/typemate-vscode/lib/editor-status-bar");
    t.mock.method(feedback, "showEditorPreview", () => {
      const preview = { dispose() { this.closed = true; }, renew: async () => true };
      preview.shown = new Promise((resolve) => { preview.ack = resolve; });
      previews.push(preview);
      return preview;
    });
    guard = require(id);
  } finally {
    Module._load = load;
    if (previous) require.cache[id] = previous;
    else delete require.cache[id];
  }
  t.after(guard.clearSpeakerInputGuard);
  guard.updateSpeakerInputGuard(editor);
  t.mock.timers.tick(400);
  assert.equal(statuses.length, 0, "the desktop result is still pending");
  previews[0].ack(true);
  await previews[0].shown;
  t.mock.timers.tick(500);
  assert.equal(statuses.length, 0, "only the centered warning is shown");
  guard.clearSpeakerInputGuard();
  assert.equal(previews[0].closed, true);
  guard.updateSpeakerInputGuard(editor);
  guard.clearSpeakerInputGuard();
  guard.updateSpeakerInputGuard(editor);
  previews[1].ack(false);
  await previews[1].shown;
  assert.equal(statuses.length, 0, "a cancelled request cannot show a warning");
  previews[2].ack(false);
  await previews[2].shown;
  assert.equal(statuses[0].visible, true, "a failed desktop preview still explains the lock");
  guard.clearSpeakerInputGuard();
  assert.equal(statuses[0].visible, false);
});
