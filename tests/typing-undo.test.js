const assert = require("node:assert/strict");
const fs = require("node:fs");
const Module = require("node:module");
const os = require("node:os");
const path = require("node:path");
const { test } = require("node:test");
const { createMockVscode } = require("./mock-vscode");

const vscode = createMockVscode();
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
let russianSpellingWordStatus;
let russianSpellingRevision;
let collectRussianSpellingProblems;
let loadRussianSpellingDictionary;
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
  ({ russianSpellingWordStatus, russianSpellingRevision, collectRussianSpellingProblems } = require(lib + "russian-spelling-problems"));
  ({ loadRussianSpellingDictionary } = require(lib + "russian-spelling-dictionary"));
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

  let buffer = initial;
  let lastCorrection;
  let typedBeforeNextEdit;
  let reveals = 0;
  let feedback;
  vscode.window.setStatusBarMessage = (message) => { feedback = message; };
  let document = {
    uri: { scheme: "untitled", toString: () => "untitled:typing-undo-test" },
    languageId: "plaintext", isDirty: true, version: 1,
    get lineCount() { return buffer.split(/\r?\n/u).length; },
    lineAt: (line) => ({ text: buffer.split(/\r?\n/u)[line] }),
    offsetAt({ line, character }) {
      const breaks = Array.from(buffer.matchAll(/\r?\n/gu));
      return line ? breaks[line - 1].index + breaks[line - 1][0].length + character : character;
    },
  };
  const position = (offset) => {
    const lines = buffer.slice(0, offset).split(/\r?\n/u);
    return new vscode.Position(lines.length - 1, lines.at(-1).length);
  };
  const range = (from, to) => new vscode.Range(position(from), position(to));
  const editor = {
    document,
    get selections() { return [this.selection]; },
    visibleRanges: [{ contains: (position) => position.line === 0 && position.character <= visibleThrough }],
    revealRange() { reveals += 1; },
    async edit(callback) {
      if (typedBeforeNextEdit !== undefined) {
        const text = typedBeforeNextEdit;
        typedBeforeNextEdit = undefined;
        const offset = document.offsetAt(this.selection.active);
        change(offset, offset, text);
        return false;
      }
      callback({ replace: ({ start, end }, text) => {
        const from = document.offsetAt(start);
        const to = document.offsetAt(end);
        lastCorrection = { offset: from, before: buffer.slice(from, to), after: text };
        const activeOffset = document.offsetAt(this.selection.active);
        const caretOffset = activeOffset < from ? activeOffset : Math.max(activeOffset - to, 0) + from + text.length;
        change(from, to, text, undefined, caretOffset);
      } });
      return true;
    },
  };
  vscode.window.activeTextEditor = editor;

  function change(from, to, text, reason, caretOffset = from + text.length) {
    const contentChange = { text, range: range(from, to), rangeOffset: from, rangeLength: to - from };
    buffer = buffer.slice(0, from) + text + buffer.slice(to);
    document.version += 1;
    const caret = position(caretOffset);
    editor.selection = Object.assign(new vscode.Selection(caret, caret), { isEmpty: true });
    handleDocumentChange({ document, reason, contentChanges: [contentChange] });
  }

  function placeCaret(offset) {
    const caret = position(offset);
    editor.selection = Object.assign(new vscode.Selection(caret, caret), { isEmpty: true });
  }
  placeCaret(buffer.length);

  return {
    placeCaret,
    typeBeforeNextEdit(text) { typedBeforeNextEdit = text; },
    text: () => buffer,
    caret: () => editor.selection.active,
    reveals: () => reveals,
    feedback: () => feedback,
    showInlineOffer(insertText) {
      const caret = editor.selection.active;
      provider.rememberVisibleInlineCompletion(document, caret, document.lineAt(caret.line).text.slice(0, caret.character), {
        insertText, appendOnly: true, subtitleSourceKey: "test-subtitle",
      });
    },
    async typeTogether(inputs) {
      for (const input of inputs) {
        const offset = document.offsetAt(editor.selection.active);
        change(offset, offset, typeof input === "string" ? input : input.text, input.reason);
      }
      await typing.flushTypingCorrectionChain();
      await typing.flushTypingCorrectionChain();
    },
    showSubtitleWord(word) {
      subtitleCorrections.rememberSubtitleCorrectionOffer(document, {
        completionText: word, typedWord: "", subtitleSourceKey: "test-subtitle",
        line: 0, wordStart: buffer.length, character: buffer.length,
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

for (const [text, offset, trigger] of [["Здесь текст", 0, "М"], ["А тут", 2, "-"], ["А я", 2, ","]]) {
  test(`deleting a queued ${trigger} leaves the original text intact`, async (t) => {
    const doc = openTranscript(t, text);
    await Promise.all([doc.edit(offset, offset, trigger), doc.edit(offset, offset + 1, "")]);
    assert.equal(doc.text(), text);
    assert.equal(doc.caret().character, offset);
  });
}

for (const [initial, keys, expected] of [
  ["Люблю фан", [" ", "и"], "Люблю FAN и"],
  ["", ["Р", "Я"], "Респондент: Я"],
  ["Люблю фан", [" ", "\n", "а"], "Люблю FAN \nа"],
]) {
  test(`fast input after expansion stays at the end of ${JSON.stringify(expected)}`, async (t) => {
    const doc = openTranscript(t, initial);
    await doc.typeTogether(keys);
    assert.equal(doc.text(), expected);
    await doc.typeTogether(["б"]);
    assert.equal(doc.text(), expected + "б");
  });
}

test("native Redo restores the literal keystroke without triggering a new expansion", async (t) => {
  const doc = openTranscript(t, "");
  await doc.typeTogether([{ text: "Р", reason: vscode.TextDocumentChangeReason.Redo }]);
  assert.equal(doc.text(), "Р");
  await doc.edit(0, 1, "Люблю фан");
  await doc.typeTogether([{ text: " ", reason: vscode.TextDocumentChangeReason.Redo }]);
  assert.equal(doc.text(), "Люблю фан ");
});

test("a repeated bilingual phrase survives fast typing, punctuation and an explicit undo", async (t) => {
  const config = vscode.workspace.getConfiguration();
  t.mock.method(vscode.workspace, "getConfiguration", () => ({
    get: (key, fallback) => key === "wrongLayoutCorrectionEnabled" || config.get(key, fallback),
  }));
  const prefix = "Спикер: Написать дофамин up, в том числе\n\nСпикер: Указать дофамин ";
  const doc = openTranscript(t, prefix);
  russianSpellingWordStatus("");
  await loadRussianSpellingDictionary();
  await doc.typeTogether(["г", "з", " ", "и"]);
  assert.equal(doc.text(), prefix + "up и");
  await doc.undo();
  assert.equal(doc.text(), prefix + "гз и");
  await doc.edit(prefix.length + 2, doc.text().length, "");
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), prefix + "гз ");
  await doc.edit(prefix.length, doc.text().length, "");
  await doc.typeTogether(["г", "з", ",", " "]);
  assert.equal(doc.text(), prefix + "up, ");
  await doc.edit(prefix.length, doc.text().length, "гз");
  await doc.typeTogether([" ", " "]);
  assert.equal(doc.text(), prefix + "up, ");
});

test("a typed pair replaces an existing separator even when a subtitle offer is visible", async (t) => {
  const text = "Ибрагим: Что происходило что сделали";
  const doc = openTranscript(t, text + " ");
  doc.showInlineOffer("в тот день ");
  await doc.typeTogether([" ", " "]);
  assert.equal(doc.text(), text + ", ");
  assert.equal(doc.caret().character, text.length + 2);
});

test("redo does not count as the first Space while a subtitle offer is visible", async (t) => {
  const text = "Что происходило";
  const doc = openTranscript(t, text);
  doc.showInlineOffer(" дальше ");
  await doc.typeTogether([{ text: " ", reason: vscode.TextDocumentChangeReason.Redo }, " "]);
  assert.equal(doc.text(), text + " ");
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), text + ", ");
});

test("a single Space reuses the existing separator before the next word", async (t) => {
  const text = "Что происходило";
  const doc = openTranscript(t, text + " там");
  doc.placeCaret(text.length);
  doc.showInlineOffer(" потом ");
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), text + " там");
  assert.equal(doc.caret().character, text.length + 1);
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), text + ", там");
});

test("a faster Space still completes the pair when an earlier collapse loses the edit race", async (t) => {
  const text = "Что происходило";
  const doc = openTranscript(t, text + " ");
  doc.showInlineOffer(" потом ");
  doc.typeBeforeNextEdit(" ");
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), text + ", ");
  assert.equal(doc.caret().character, text.length + 2);
});

test("an accepted suggestion with a trailing separator starts a fresh Space sequence", async (t) => {
  const doc = openTranscript(t, "Что");
  doc.showInlineOffer(" сделали ");
  await doc.typeTogether([" сделали ", " "]);
  assert.equal(doc.text(), "Что сделали ");
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), "Что сделали, ");
});

test("a new editor document does not inherit a Space sequence from an old buffer", async (t) => {
  const doc = openTranscript(t, "Что происходило");
  await doc.typeTogether([" "]);
  doc.reopen();
  await doc.typeTogether([" "]);
  assert.equal(doc.text(), "Что происходило ");
});

test("double Space next to an existing comma keeps one comma", async (t) => {
  const text = "Что происходило, и что сделали?";
  const doc = openTranscript(t, text);
  doc.placeCaret(text.indexOf(","));
  await doc.typeTogether([" ", " "]);
  assert.equal(doc.text(), text);
});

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
  assert.equal(doc.text(), "Люблю фан ");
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

test("typing leaves isolated Cyrillic letters unquoted", async (t) => {
  const doc = openTranscript(t, "");
  for (const [initial, key, expected] of [
    ["А", ".", "А."],
    ["Респондент: В", ".", "Респондент: В."],
    ["Почему А выбрали", "?", "Почему А выбрали?"],
    ["Выбрали вариант В", ".", "Выбрали вариант В."],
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

test("Enter expands abbreviations and supplies a period on the preceding line", async (t) => {
  const doc = openTranscript(t, "");
  const entries = [["трж", "«фраза»"], ["сов", "«фраза!»"], ["дсж", "длинная фраза"]];
  const catalogText = entries.map(([abbr, replacement]) =>
    `food_drinks||${encodeURIComponent(abbr)}|${encodeURIComponent(replacement)}`).join("\n");
  fs.writeFileSync(path.join(process.env.APPDATA, "hotstrings_catalog.txt"), catalogText);

  for (const [abbr, newline, expected] of [
    ["трж", "\r\n  ", "«фраза»."], ["сов", "\r\n", "«фраза!»"], ["дсж", "\n", "длинная фраза."],
  ]) {
    const line = `Это ${abbr}`;
    await doc.edit(0, doc.text().length, line);
    await doc.edit(line.length, line.length, newline);
    assert.equal(doc.text(), `Это ${expected}${newline}`);
    assert.equal(doc.caret().line, 1);
    assert.equal(doc.caret().character, newline.split("\n")[1].length);
  }
});

test("typing applies the only spelling fix and Undo keeps the original word available", async (t) => {
  const doc = openTranscript(t, "Мы смортели");
  russianSpellingWordStatus("");
  await loadRussianSpellingDictionary();

  await doc.edit(doc.text().length, doc.text().length, " ");
  assert.equal(doc.text(), "Мы смотрели ");
  await doc.undo();
  assert.equal(doc.text(), "Мы смортели ");
  await doc.edit(doc.text().length - 1, doc.text().length, "");
  await doc.edit(doc.text().length, doc.text().length, " ");
  assert.equal(doc.text(), "Мы смортели ");

  for (const word of ["карова", "зьраствуйте"]) {
    await doc.edit(0, doc.text().length, word);
    await doc.edit(word.length, word.length, " ");
    assert.equal(doc.text(), word + " ");
  }
});

test("a frequent short swap is corrected at the boundary and stays literal after Undo", async (t) => {
  const original = "Модератор: Только очки вариант ыбл";
  const doc = openTranscript(t, original);
  russianSpellingWordStatus("");
  await loadRussianSpellingDictionary();
  await doc.edit(original.length, original.length, "?");
  assert.equal(doc.text(), "Модератор: Только очки вариант был?");
  await doc.undo();
  assert.equal(doc.text(), original + "?");
  await doc.edit(original.length, original.length + 1, "");
  await doc.edit(original.length, original.length, " ");
  assert.equal(doc.text(), original + " ");
});

test("final capitals in common Russian words are found and fixed without changing the first letter", async (t) => {
  const doc = openTranscript(t, "Модератор: ПочемУ? КамАЗ, ПРИВЕТ, https://example.org/ПочемУ.");
  russianSpellingWordStatus("");
  await loadRussianSpellingDictionary();
  const document = vscode.window.activeTextEditor.document;
  const problems = collectRussianSpellingProblems(document, russianSpellingRevision(document, vscode.workspace.getConfiguration("typemate")), []);
  const capitalization = problems.filter((problem) => problem.title === "Лишняя заглавная буква");
  assert.deepEqual(capitalization.map(({ fragment, replacement }) => [fragment, replacement]), [["ПочемУ", "Почему"]]);

  const line = "Модератор: ПочемУ";
  await doc.edit(0, doc.text().length, line);
  await doc.edit(line.length, line.length, "?");
  assert.equal(doc.text(), "Модератор: Почему?");
  await doc.undo();
  assert.equal(doc.text(), "Модератор: ПочемУ?");
});

test("two typed spaces add one comma after numbers, 18+ and closed phrases with a subtitle suggestion", async (t) => {
  const doc = openTranscript(t, "");
  for (const text of [
    "Сейчас в 02:00", "Число 10.00", "Результат 0", "Расскажите про 18+",
    "Расскажите про (18+)", "Тема «18+»", "[18+]", "Я пишу на C++",
    "Было 18°", "Падение на 10 %", "Время (00:34:56)", "Это «да?»",
  ]) {
    await doc.edit(0, doc.text().length, text);
    await doc.edit(text.length, text.length, " ");
    assert.equal(doc.text(), text + " ", text);
    doc.showSubtitleWord("знаете,");
    await doc.edit(text.length + 1, text.length + 1, " ");
    assert.equal(doc.text(), text + ", ", text);
    await doc.edit(text.length + 2, text.length + 2, " ");
    assert.equal(doc.text(), text + ", ", text);
  }
  for (const text of ["(18+),", "18+,", "18+.", "Нужно сложить 2 +", "00:34:56", "00:34:56.000", "example.com", "https://example.com/18+"]) {
    await doc.edit(0, doc.text().length, text);
    await doc.edit(text.length, text.length, " ");
    await doc.edit(text.length + 1, text.length + 1, " ");
    assert.equal(doc.text(), text + " ", text);
  }
});

test("a native subtitle chain continues from a score through a dash and percent sign while paused", async (t) => {
  const { parseSrt, prepareSubtitleCommasForTyping } = require("../vscode-extension/typemate-vscode/lib/srt-parse");
  const { getSubtitleWordsNearTime } = require("../vscode-extension/typemate-vscode/lib/subtitle-word-timing");
  const doc = openTranscript(t, "Модератор: По шкале, где ");
  const { document } = vscode.window.activeTextEditor;
  document.uri = { scheme: "file", toString: () => "file:///score.txt" };
  document.getText = ({ start, end }) => doc.text().slice(start.character, end.character);
  const blocks = prepareSubtitleCommasForTyping(parseSrt(
    "1\n00:00:00,000 --> 00:00:08,000\nгде 10 — это прям хороший продукт, удовлетворяет на все 100%, один",
  ), new Set());
  const words = getSubtitleWordsNearTime(blocks, 0.1);
  const context = {
    words, chainWords: words, activeCueWords: words, subtitleBlocks: blocks,
    mediaIdentity: "path:score.mp4", subtitleKey: "score.srt|1",
    contextStatus: "matched", currentTime: 0.1, vlcState: "paused", observationRevision: 1,
  };
  provider.clearInlineSubtitleContext();
  provider.configureInlineCompletionProvider({
    readParticipantNames: () => ["Модератор"], getCurrentSubtitleContextFromCachedVlcStatus: () => context,
    getCurrentSubtitleContextForAutocomplete: async () => context,
  });
  t.after(() => {
    provider.disposeInlineCompletionProvider();
    provider.configureInlineCompletionProvider({
      readParticipantNames: () => [], getCurrentSubtitleContextFromCachedVlcStatus: () => null,
      getCurrentSubtitleContextForAutocomplete: async () => null,
    });
  });
  provider.observeInlineSubtitleContext(document, context);
  provider.rememberInlineSubtitleContext(document, context);
  for (const expected of ["10", "— это", "прям", "хороший", "продукт,", "удовлетворяет", "на", "все", "100%,", "один"]) {
    const { items: [item] } = await provider.provideSubtitleInlineCompletionItems(document, doc.caret());
    assert.ok(item, "Lost the suggestion after " + doc.text());
    assert.equal(item.insertText, expected + " ");
    assert.equal(item.range.start.character, doc.text().length);
    if (expected === "10") {
      const offer = provider.getTabArmedInlineCompletionIfValid(document, doc.caret());
      assert.match(provider.resolveCurrentSubtitleCueCompletion(document, doc.caret(), offer), /^10 — это прям /u);
    }
    await doc.edit(item.range.start.character, item.range.end.character, item.insertText);
    assert.equal(provider.onAcceptedSubtitleCompletion(item.command.arguments[0]), true);
  }
  assert.equal(doc.text(), "Модератор: По шкале, где 10 — это прям хороший продукт, удовлетворяет на все 100%, один ");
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
