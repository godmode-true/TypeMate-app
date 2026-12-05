const assert = require("node:assert/strict");
const fs = require("node:fs");
const Module = require("node:module");
const os = require("node:os");
const path = require("node:path");
const { test } = require("node:test");
const { createMockVscode } = require("./mock-vscode");

const vscode = createMockVscode();
vscode.TextDocumentChangeReason.Redo = 2;
vscode.workspace.getConfiguration = () => ({
  get: (key, fallback) => ["wrongLayoutCorrectionEnabled", "hyphenCorrectionEnabled", "capitalizationCorrectionEnabled"].includes(key)
    ? false : fallback,
});

const load = Module._load;
let typing;
let catalog;
let spelling;
let handleDocumentChange;
let subtitleCorrections;
let provider;
let createParticipantNameCompletion;
try {
  Module._load = (request, ...args) => request === "vscode" ? vscode : load.call(Module, request, ...args);
  const lib = "../vscode-extension/typemate-vscode/lib/";
  typing = require(lib + "typing-corrections");
  const { createTypingCorrectionHandlerMap, configureTypingCorrectionHandlers } = require(lib + "typing-correction-handlers");
  const editorEvents = require(lib + "editor-event-handlers");
  catalog = require(lib + "hotstring-catalog");
  spelling = require(lib + "spelling-replacements");
  subtitleCorrections = require(lib + "subtitle-correction-suggestions");
  provider = require(lib + "inline-completion-provider");
  ({ createParticipantNameCompletion } = require(lib + "participant-name-completion"));
  const { configureSubtitleAutocomplete } = require(lib + "subtitle-autocomplete");
  const { DEFAULT_NAMES } = require(lib + "participant-names");
  configureSubtitleAutocomplete({ builtinParticipantDefaults: () => DEFAULT_NAMES });
  configureTypingCorrectionHandlers({ getSubtitleTypoCorrectionPlan: provider.getSubtitleTypoCorrectionPlan });
  typing.configureTypingCorrections({ handlers: createTypingCorrectionHandlerMap() });
  editorEvents.configureEditorEventHandlers({ ...typing, ...subtitleCorrections, saveSubtitleCorrection: () => {} });
  handleDocumentChange = editorEvents.handleDocumentChange;
} finally {
  Module._load = load;
}

function openTranscript(t, initial, { visibleThrough = Infinity } = {}) {
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-typing-undo-"));
  const previousAppData = process.env.APPDATA;
  process.env.APPDATA = scratch;
  t.after(() => {
    spelling.disposeSpellingReplacements();
    if (previousAppData === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = previousAppData;
    fs.rmSync(scratch, { recursive: true, force: true });
  });
  catalog.configureHotstringCatalog({
    getDataDir: () => scratch,
    getRuntimeDir: () => scratch,
    getBundledCatalogPath: () => path.resolve(__dirname, "../resources/hotstrings_catalog.txt"),
  });

  let line = initial;
  let lastCorrection;
  let reveals = 0;
  let feedback;
  vscode.window.setStatusBarMessage = (message) => { feedback = message; };
  let document = {
    uri: { scheme: "untitled", toString: () => "untitled:typing-undo-test" },
    languageId: "plaintext", isDirty: true, version: 1, lineCount: 1,
    lineAt: () => ({ text: line }),
    offsetAt: (position) => position.character,
  };
  const position = (offset) => new vscode.Position(0, offset);
  const range = (from, to) => new vscode.Range(position(from), position(to));
  const editor = {
    document,
    get selections() { return [this.selection]; },
    visibleRanges: [{ contains: (position) => position.line === 0 && position.character <= visibleThrough }],
    revealRange() { reveals += 1; },
    async edit(callback) {
      callback({ replace: ({ start, end }, text) => {
        lastCorrection = { offset: start.character, before: line.slice(start.character, end.character), after: text };
        change(start.character, end.character, text);
      } });
      return true;
    },
  };
  vscode.window.activeTextEditor = editor;

  function change(from, to, text, reason) {
    line = line.slice(0, from) + text + line.slice(to);
    document.version += 1;
    const caret = position(from + text.length);
    editor.selection = Object.assign(new vscode.Selection(caret, caret), { isEmpty: true });
    handleDocumentChange({ document, reason, contentChanges: [{ text, range: range(from, to), rangeOffset: from, rangeLength: to - from }] });
  }

  return {
    text: () => line,
    reveals: () => reveals,
    feedback: () => feedback,
    showSubtitleWord(word) {
      subtitleCorrections.rememberSubtitleCorrectionOffer(document, {
        completionText: word, typedWord: "", subtitleSourceKey: "test-subtitle",
        line: 0, wordStart: line.length, character: line.length,
      });
    },
    reopen() {
      // VS Code can recycle the URI of an untitled tab for a new buffer.
      document = { ...document, version: 1 };
      editor.document = document;
    },
    async edit(from, to, text, reason) {
      change(from, to, text, reason);
      await typing.flushTypingCorrectionChain();
    },
    async undo() {
      const { offset, before, after } = lastCorrection;
      change(offset, offset + after.length, before, vscode.TextDocumentChangeReason.Undo);
      await typing.flushTypingCorrectionChain();
    },
    async redo() {
      const { offset, before, after } = lastCorrection;
      change(offset, offset + before.length, after, vscode.TextDocumentChangeReason.Redo);
      await typing.flushTypingCorrectionChain();
    },
  };
}

test("an undone hotstring stays literal through punctuation, and the next occurrence still expands", async (t) => {
  const doc = openTranscript(t, "Люблю фан");
  await doc.edit(9, 9, " ");
  assert.equal(doc.text(), "Люблю FAN ");
  assert.equal(doc.reveals(), 0, "expanding a visible word must leave the viewport alone");
  await doc.undo();
  assert.equal(doc.text(), "Люблю фан ");
  await doc.edit(9, 10, "");
  await doc.edit(9, 9, ",");
  assert.equal(doc.text(), "Люблю фан,");
  await doc.edit(10, 10, " фан");
  await doc.edit(14, 14, ",");
  assert.equal(doc.text(), "Люблю фан, FAN,");
});

test("expansion can reveal the caret when the replacement extends outside the viewport", async (t) => {
  const doc = openTranscript(t, "Люблю фан", { visibleThrough: 9 });
  await doc.edit(9, 9, " ");
  assert.equal(doc.text(), "Люблю FAN ");
  assert.equal(doc.reveals(), 1);
});

test("double Space after Undo adds a comma without recovering the cancelled hotstring", async (t) => {
  const doc = openTranscript(t, "Люблю фан");
  await doc.edit(9, 9, " ");
  await doc.undo();
  await doc.edit(10, 10, " ");
  assert.equal(doc.text(), "Люблю фан, ");
});

test("fast typing after a comma cannot reapply the cancelled hotstring from a queued edit", async (t) => {
  const doc = openTranscript(t, "Люблю фан");
  await doc.edit(9, 9, " ");
  await doc.undo();
  await doc.edit(9, 10, "");
  const comma = doc.edit(9, 9, ",");
  const letter = doc.edit(10, 10, "м");
  await Promise.all([comma, letter]);
  assert.equal(doc.text(), "Люблю фан, м");
});

test("Redo keeps native undo history, and typing a different word releases suppression", async (t) => {
  const doc = openTranscript(t, "Люблю фан");
  await doc.edit(9, 9, ",");
  assert.equal(doc.text(), "Люблю FAN,");
  await doc.undo();
  await doc.redo();
  assert.equal(doc.text(), "Люблю FAN,");
  await doc.undo();
  await doc.edit(9, 10, "");
  await doc.edit(9, 9, "та");
  await doc.edit(11, 11, ".");
  assert.equal(doc.text(), "Люблю Fanta.");
});

test("a remembered spelling stays literal after Undo and a different delimiter", async (t) => {
  const doc = openTranscript(t, "Он ответил нте");
  spelling.saveSpellingReplacement("нте", "нет");
  await doc.edit(14, 14, " ");
  assert.equal(doc.text(), "Он ответил нет ");
  await doc.undo();
  await doc.edit(14, 15, "");
  await doc.edit(14, 14, "?");
  assert.equal(doc.text(), "Он ответил нте?");
});

test("manual undo and a new document with the same URI do not inherit a cancelled correction", async (t) => {
  const doc = openTranscript(t, "Люблю FAN");
  await doc.edit(6, 9, "фан", vscode.TextDocumentChangeReason.Undo);
  await doc.edit(9, 9, " ");
  assert.equal(doc.text(), "Люблю FAN ");
  await doc.undo();
  await doc.edit(9, 10, "");
  doc.reopen();
  await doc.edit(9, 9, ",");
  assert.equal(doc.text(), "Люблю FAN,");
});

test("typing a doubled letter in the offered subtitle word is corrected and undoable", async (t) => {
  const doc = openTranscript(t, "Потому что тут ");
  doc.showSubtitleWord("больше.");
  for (const key of "болььше ") await doc.edit(doc.text().length, doc.text().length, key);
  assert.equal(doc.text(), "Потому что тут больше ");
  assert.equal(doc.feedback(), "болььше → больше");
  assert.equal(doc.reveals(), 0);

  await doc.undo();
  assert.equal(doc.text(), "Потому что тут болььше ");
  await doc.edit(doc.text().length - 1, doc.text().length, "");
  await doc.edit(doc.text().length, doc.text().length, ".");
  assert.equal(doc.text(), "Потому что тут болььше.");
});

test("only unmistakable uppercase Cyrillic letter designations are quoted while typing", async (t) => {
  const doc = openTranscript(t, "");
  for (const [initial, key, expected] of [
    ["А", ".", "«А»."],
    ["Респондент: В", ".", "Респондент: «В»."],
    ["Почему А выбрали", "?", "Почему «А» выбрали?"],
    ["Выбрали вариант В", ".", "Выбрали вариант «В»."],
    ["А", " ", "А "],
    ["Почему Я выбрала", "?", "Почему Я выбрала?"],
    ["Почему а выбрали", "?", "Почему а выбрали?"],
    ["Он пошёл В", " ", "Он пошёл В "],
    ["Вариант A", ".", "Вариант A."],
  ]) {
    await doc.edit(0, doc.text().length, initial);
    await doc.edit(initial.length, initial.length, key);
    assert.equal(doc.text(), expected, initial);
  }
});

test("a hotstring and an assigned name coexist and Escape preserves the presented item", async (t) => {
  const doc = openTranscript(t, "Модератор: А");
  const abbreviation = encodeURIComponent("ас");
  const expansion = encodeURIComponent('"Асем Ай"');
  fs.writeFileSync(path.join(process.env.APPDATA, "hotstrings_catalog.txt"), `food_drinks||${abbreviation}|${expansion}\n`);
  const editor = vscode.window.activeTextEditor;
  const commands = new Map();
  const calls = [];
  let complete;
  const OriginalItem = vscode.InlineCompletionItem;
  vscode.InlineCompletionItem = class {
    constructor(insertText, range) {
      this.insertText = insertText;
      this.range = range;
    }
  };
  vscode.commands.registerCommand = (id, handler) => {
    commands.set(id, handler);
    return { dispose: () => commands.delete(id) };
  };
  vscode.commands.executeCommand = async (...args) => { calls.push(args); };
  vscode.languages.registerInlineCompletionItemProvider = (_selector, itemProvider) => {
    complete = itemProvider.provideInlineCompletionItems;
    return { dispose() {} };
  };
  provider.configureInlineCompletionProvider({
    createParticipantNameCompletion,
    rememberSubtitleCorrectionOffer: subtitleCorrections.rememberSubtitleCorrectionOffer,
    readParticipantNames: () => ["Асема"],
    readEnabledHotstringAbbreviations: catalog.readEnabledHotstringAbbreviations,
  });
  t.after(() => {
    provider.disposeInlineCompletionProvider();
    vscode.InlineCompletionItem = OriginalItem;
    delete vscode.commands.registerCommand;
    delete vscode.commands.executeCommand;
    delete vscode.languages.registerInlineCompletionItemProvider;
  });
  provider.registerTypeMateInlineCompletionProvider({ subscriptions: [] });
  await doc.edit(doc.text().length, doc.text().length, "с");

  const position = editor.selection.active;
  const { items: [name] } = await complete(editor.document, position);
  assert.equal(name.insertText, "Асема ");
  assert.equal(doc.text().slice(name.range.start.character, name.range.end.character), "Ас");
  const escape = require("../vscode-extension/typemate-vscode/package.json").contributes.keybindings
    .find((binding) => binding.command === "typemate.keepInlineSuggestion");
  assert.equal(escape.key, "escape");
  assert.match(escape.when, /inlineSuggestionVisible && typemate.inlineSuggestionPresented/u);
  assert.match(escape.when, /!suggestWidgetVisible/u);
  const keep = commands.get(escape.command);
  await keep();
  assert.deepEqual(calls, [["setContext", "typemate.inlineSuggestionPresented", true]]);
  assert.equal(provider.getTabArmedInlineCompletionIfValid(editor.document, position).completionText, "Асема ");
  await doc.edit(doc.text().length, doc.text().length, " ");
  assert.equal(doc.text(), "Модератор: «Асем Ай» ");
  provider.clearVisibleInlineCompletion({ hideSuggestion: false });
  await keep();
  assert.deepEqual(calls.at(-1), ["editor.action.inlineSuggest.hide"]);

  await doc.edit(0, doc.text().length, "Он ");
  doc.showSubtitleWord("призагружается");
  for (const key of "переза") await doc.edit(doc.text().length, doc.text().length, key);
  assert.equal((await complete(editor.document, editor.selection.active)).items.length, 0);
  for (const key of "гру") await doc.edit(doc.text().length, doc.text().length, key);
  const caret = editor.selection.active;
  const { items: [remainder] } = await complete(editor.document, caret);
  assert.equal(remainder.insertText, "жается");
  assert.deepEqual([remainder.range.start, remainder.range.end], [caret, caret]);
  await doc.edit(caret.character, caret.character, remainder.insertText);
  assert.equal(doc.text(), "Он перезагружается");
});
