const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const { createMockVscode } = require("./mock-vscode");

test("a spelling quick fix stays skipped while typing the next words in the same file", async (t) => {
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
  let editorEvents;
  let dictionary;
  let spelling;
  let storageKey;
  const sounds = [];
  try {
    Module._load = function loadWithVscode(request, parent, isMain) {
      return request === "vscode" ? vscode : originalLoad.call(this, request, parent, isMain);
    };
    const feedback = require("../vscode-extension/typemate-vscode/lib/editor-status-bar");
    t.mock.method(feedback, "sendManualCorrectionSound", (doc) => sounds.push(doc.uri.fsPath));
    nav = require("../vscode-extension/typemate-vscode/lib/problem-navigation");
    editorEvents = require("../vscode-extension/typemate-vscode/lib/editor-event-handlers");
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
  const editor = { document, selection, selections: [selection] };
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

  const sentence = makeDocument("swap-menu.txt", ["Модератор: Только очки вариант ыбл"]);
  const swap = nav.getVisibleDocumentProblems(sentence, undefined, options).find((problem) => problem.fragment === "ыбл");
  assert.ok(swap);
  const quickFixes = nav.provideProblemCodeActions(sentence, new vscode.Range(swap.start, swap.end), {
    only: { value: "typemate.spelling." + swap.key },
  });
  assert.deepEqual(quickFixes.map((action) => action.title), [
    "Пропустить", "Добавить в словарь: ыбл", "Всегда исправлять на «был»", "был",
  ]);

  await t.test("selection leaves typing in the editor and still exposes explicit quick fixes", (t) => {
    const events = {};
    const callbacks = [];
    const { Keyboard, Mouse, Command } = vscode.TextEditorSelectionChangeKind;
    const target = { document: sentence };
    vscode.window.activeTextEditor = target;
    const ignore = () => {};
    Object.assign(vscode.window, {
      onDidChangeActiveTextEditor: ignore, onDidChangeVisibleTextEditors: ignore,
      onDidChangeTextEditorSelection: (fn) => { events.select = fn; },
      onDidChangeWindowState: (fn) => { events.focus = fn; },
    });
    Object.assign(vscode.workspace, {
      onDidChangeTextDocument: ignore, onWillSaveTextDocument: ignore,
      onDidSaveTextDocument: ignore, onDidOpenTextDocument: ignore, onDidChangeConfiguration: ignore,
    });
    const subscriptions = [];
    t.mock.timers.enable({ apis: ["setTimeout"] });
    vscode.commands.executeCommand = (...args) => callbacks.push(args);
    editorEvents.registerEditorEventHandlers({ subscriptions });
    function select(kind, start = swap.start, end = swap.end, multiple = false) {
      const selection = { start, end, active: start, anchor: end, isEmpty: start === end, isEqual: (s) => s === selection };
      target.selection = selection;
      target.selections = multiple ? [selection, selection] : [selection];
      events.select({ textEditor: target, selections: target.selections, kind });
    }
    const wait = () => t.mock.timers.tick(400);
    for (const kind of [Mouse, Keyboard]) {
      select(kind);
      select(kind);
      wait();
      assert.deepEqual(callbacks, []);
      const actions = nav.provideProblemCodeActions(sentence, target.selection, {});
      assert.ok(actions.some((action) => action.title === "был"));
    }
    select(Keyboard, swap.end, swap.end);
    select(undefined); // Ctrl+Shift+Left from the end of the misspelt word
    wait();
    assert.deepEqual(callbacks, []);
    select(Keyboard, swap.start, swap.start);
    select(undefined); // unrelated jump, anchor changed
    wait();
    select(Keyboard, swap.end, swap.end);
    select(Command);
    wait();
    select(Mouse, swap.start, swap.end, true);
    wait();
    select(Mouse);
    select(Mouse, new vscode.Position(0, 0));
    wait();
    select(Keyboard, swap.start, new vscode.Position(0, swap.end.character - 1));
    wait();
    select(Mouse);
    sentence.version++;
    wait();
    select(Mouse);
    events.focus({ focused: false });
    wait();
    select(Keyboard);
    vscode.window.activeTextEditor = editor;
    wait();
    assert.deepEqual(callbacks, []);
    assert.deepEqual(sounds, []);
    subscriptions.forEach((s) => s?.dispose());
  });

  await t.test("Shift confirms a successful edit once, even if the same action is then retried", async () => {
    const tap = new vscode.Position(swap.end.line, swap.end.character);
    const atTypo = { start: tap, end: tap, anchor: tap, active: tap, isEmpty: true };
    const typing = { document: sentence, selection: atTypo, selections: [atTypo], edit: async () => false };
    sentence.getText = (range) => sentence.lineAt(0).text.slice(range.start.character, range.end.character);
    vscode.window.activeTextEditor = typing;
    assert.equal(await nav.handleQuickFixTap(), false);
    assert.deepEqual(sounds, [], "rejected edit must be silent");
    typing.edit = async (apply) => {
      apply({ replace(range, replacement) {
        assert.equal(sentence.getText(range), "ыбл");
        assert.equal(replacement, "был");
      } });
      sentence.version++;
      return true;
    };
    assert.equal(await nav.handleQuickFixTap(), true);
    assert.deepEqual(sounds, ["swap-menu.txt"]);
    assert.equal(await nav.fixProblem(...quickFixes.at(-1).command.arguments), false);
    vscode.window.activeTextEditor = editor;
  });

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

  const turns = ["Это эот.", "Мы мы уже здесь.", "", "Проверяем. " + "Слово ".repeat(80) + "обязатенльо."];
  const transcript = makeDocument("turns.txt", turns);
  const active = { document: transcript };
  vscode.window.activeTextEditor = active;
  function move(line, character, startLine = line) {
    const pos = new vscode.Position(line, character);
    active.selection = {
      start: startLine === line ? pos : new vscode.Position(startLine, 0),
      end: pos, active: pos, isEmpty: startLine === line,
    };
    active.selections = [active.selection];
  }
  commands.length = 0;
  for (const position of [[2, 0], [3, 4], [3, 4, 0]]) {
    move(...position);
    await nav.handleQuickFixTap();
    await nav.handleQuickFixTap();
    assert.equal(await nav.applyPreferredQuickFix(), false);
  }
  assert.deepEqual(commands, []);
  move(3, turns[3].length);
  await nav.handleQuickFixTap();
  assert.equal(commands.length, 1);
  const [command, { kind }] = commands[0];
  assert.equal(command, "editor.action.codeAction");
  const afterWrap = nav.provideProblemCodeActions(transcript, active.selection, { only: { value: kind } }).at(-1);
  assert.equal(afterWrap.title, "обязательно");
  move(2, 0);
  assert.equal(await nav.fixProblem(...afterWrap.command.arguments), false, "the caret moved while the menu was open");
  const phrase = "Акмаль: Даже карту там показывают. атм ";
  active.document = makeDocument("atmosphere.txt", [phrase]);
  move(0, phrase.length);
  await nav.handleQuickFixTap();
  const menuKind = commands.at(-1)[1].kind;
  const choices = nav.provideProblemCodeActions(active.document, active.selection, { only: { value: menuKind } });
  assert.equal(choices.at(-1).title, "Там");
  assert.ok(!choices.some((action) => action.title.startsWith("Всегда исправлять")));
  vscode.window.activeTextEditor = editor;

  const initial = misspellings(document).find((problem) => problem.fragment === "наругают");
  assert.ok(initial, "the reported word is flagged by the local dictionary");
  const target = new vscode.Range(initial.start, initial.end);
  const skip = nav.provideProblemCodeActions(document, target).find((item) => item.title === "Пропустить");
  assert.equal(skip?.command.command, "typemate.dismissProblem");
  await nav.dismissProblem(...skip.command.arguments);
  assert.deepEqual(sounds, ["swap-menu.txt"], "opening menus, skipping or accepting a stale action must be silent");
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
