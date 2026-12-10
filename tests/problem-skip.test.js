const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const { createMockVscode } = require("./mock-vscode");

test("a spelling quick fix stays skipped while typing the next words in the same file", async () => {
  const vscode = createMockVscode();
  vscode.CodeActionKind = { QuickFix: { value: "quickfix" } };
  vscode.CodeAction = class {
    constructor(title, kind) {
      this.title = title;
      this.kind = kind;
    }
  };
  vscode.window.setStatusBarMessage = () => {};
  const options = {
    get: (key, fallback) => ["sageCorrectionEnabled", "paragraphPunctuationCheckEnabled"].includes(key) ? false : fallback,
  };
  vscode.workspace.getConfiguration = () => options;

  const originalLoad = Module._load;
  let nav;
  let dictionary;
  let spelling;
  let storageKey;
  try {
    Module._load = function loadWithVscode(request, parent, isMain) {
      return request === "vscode" ? vscode : originalLoad.call(this, request, parent, isMain);
    };
    nav = require("../vscode-extension/typemate-vscode/lib/problem-navigation");
    dictionary = require("../vscode-extension/typemate-vscode/lib/russian-spelling-dictionary");
    spelling = require("../vscode-extension/typemate-vscode/lib/russian-spelling-problems");
    ({ dismissedProblemsStorageKey: storageKey } = require("../vscode-extension/typemate-vscode/lib/problem-document-problems"));
  } finally {
    Module._load = originalLoad;
  }

  function memento() {
    const values = new Map();
    return {
      get: (key, fallback) => values.get(key) ?? fallback,
      async update(key, value) {
        values.set(key, value);
      },
    };
  }
  function makeDocument(name, lines) {
    return {
      uri: { scheme: "file", fsPath: name, toString: () => `file:///${name}` },
      languageId: "plaintext",
      version: 1,
      lineCount: lines.length,
      lineAt: (line) => ({ text: lines[line] }),
      offsetAt: ({ line, character }) => lines.slice(0, line).reduce((length, text) => length + text.length + 1, 0) + character,
    };
  }
  function misspellings(document) {
    return nav.getVisibleDocumentProblems(document, editor, options).filter((problem) => problem.source === spelling.RUSSIAN_SPELLING_SOURCE);
  }

  const workspaceState = memento();
  const globalState = memento();
  nav.configureProblemNavigation({ getExtensionContext: () => ({ workspaceState, globalState }) });
  const lines = ["Да, наругают"];
  const document = makeDocument("recording.txt", lines);
  const caret = new vscode.Position(0, lines[0].length);
  const selection = { start: caret, end: caret, active: caret };
  const editor = { document, selection };
  vscode.window.activeTextEditor = editor;

  spelling.russianSpellingRevision(document, options);
  await dictionary.loadRussianSpellingDictionary();
  const menuDocument = makeDocument("spelling-menu.txt", ["Мы обсуждали эот вариант."]);
  const typo = nav.getVisibleDocumentProblems(menuDocument, undefined, options)
    .find((problem) => problem.fragment === "эот");
  assert.ok(typo);
  const menu = nav.provideProblemCodeActions(menuDocument, new vscode.Range(typo.start, typo.end), {
    only: { value: "typemate.spelling." + typo.key },
  }).map((action) => action.title);
  assert.deepEqual(menu.slice(-4), [
    "Пропустить", "Добавить в словарь: эот", "Всегда исправлять на «это»", "это",
  ]);
  assert.deepEqual(menu.slice(0, -4).reverse(), spelling.russianSpellingSuggestions("эот")
    .map((suggestion) => suggestion.replacement).filter((replacement) => replacement !== "это"));

  const casing = makeDocument("casing-menu.txt", ["Модератор: ПочемУ? ТолькО вчера."]);
  const casingProblems = nav.getVisibleDocumentProblems(casing, undefined, options)
    .filter(({ source }) => source === spelling.RUSSIAN_SPELLING_SOURCE);
  assert.deepEqual(casingProblems.map(({ fragment, replacement }) => [fragment, replacement]),
    [["ПочемУ", "Почему"], ["ТолькО", "Только"]]);
  for (const problem of casingProblems) {
    const range = new vscode.Range(problem.start, problem.end);
    const fixes = (context) => nav.provideProblemCodeActions(casing, range, context)
      .filter(({ command }) => command.command === "typemate.fixProblem");
    assert.deepEqual(fixes().map(({ title, isPreferred }) => [title, isPreferred]), [[problem.replacement, true]]);
    assert.deepEqual(fixes({ only: { value: "typemate.spelling." + problem.key } }).map(({ title }) => title),
      [problem.replacement]);
  }

  const displacedDocument = makeDocument("displaced.txt", ["Это обязатенльо."]);
  const displaced = nav.getVisibleDocumentProblems(displacedDocument, undefined, options)
    .find((problem) => problem.fragment === "обязатенльо");
  assert.ok(displaced);
  const displacedSelection = { start: displaced.end, end: displaced.end, active: displaced.end, isEmpty: true };
  vscode.window.activeTextEditor = { document: displacedDocument, selection: displacedSelection, selections: [displacedSelection] };
  const commands = [];
  vscode.commands.executeCommand = async (...args) => { commands.push(args); };
  await nav.handleQuickFixTap();
  assert.deepEqual(commands, [["editor.action.codeAction", { kind: "typemate.spelling." + displaced.key, apply: "never" }]]);
  const displacedMenu = nav.provideProblemCodeActions(displacedDocument, new vscode.Range(displaced.start, displaced.end), {
    only: { value: "typemate.spelling." + displaced.key },
  });
  assert.equal(displacedMenu.at(-1).title, "обязательно");
  vscode.window.activeTextEditor = editor;

  const initial = misspellings(document).find((problem) => problem.fragment === "наругают");
  assert.ok(initial, "the reported word is flagged by the local dictionary");
  const target = new vscode.Range(initial.start, initial.end);
  const skip = nav.provideProblemCodeActions(document, target).find((item) => item.title === "Пропустить");
  assert.equal(skip?.command.command, "typemate.dismissProblem");
  await nav.dismissProblem(...skip.command.arguments);
  assert.equal(editor.selection, selection);
  assert.deepEqual(misspellings(document), []);

  async function append(text) {
    const end = new vscode.Position(0, lines[0].length);
    lines[0] += text;
    document.version += 1;
    await nav.pruneDismissedProblemsForDocumentChange({
      document,
      contentChanges: [{ range: new vscode.Range(end, end), rangeOffset: end.character, rangeLength: 0, text }],
    });
  }
  await append(" как");
  assert.deepEqual(misspellings(document), []);
  await append(" написали. Дальше снова наругают, а потом опчеатка.");
  assert.deepEqual(misspellings(document).map((problem) => problem.fragment), ["опчеатка"]);

  const reopened = makeDocument("recording.txt", ["Отдельная реплика.", ...lines]);
  assert.deepEqual(misspellings(reopened).map((problem) => problem.fragment), ["опчеатка"]);
  const otherFile = makeDocument("another-recording.txt", ["Да, наругают"]);
  const [otherProblem] = misspellings(otherFile);
  assert.equal(otherProblem.fragment, "наругают");
  await workspaceState.update(storageKey(otherFile), [otherProblem.key]);
  assert.deepEqual(misspellings(otherFile), [], "existing skip data is still read");

  assert.equal(await nav.restoreDismissedProblemsForActiveDocument(), true);
  assert.deepEqual(misspellings(document).map((problem) => problem.fragment), ["наругают", "наругают", "опчеатка"]);
});
