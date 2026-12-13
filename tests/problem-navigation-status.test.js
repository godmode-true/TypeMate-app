const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const { createMockVscode } = require("./mock-vscode");

const vscode = createMockVscode();
const lib = "../vscode-extension/typemate-vscode/lib/";
const original = Module._load;
let nav, state, showTranscriptPreflight;
try {
  Module._load = (request, ...args) => request === "vscode" ? vscode : original(request, ...args);
  nav = require(lib + "problem-navigation");
  state = require(lib + "problem-navigation-shared");
  ({ showTranscriptPreflight } = require(lib + "transcript-preflight"));
} finally {
  Module._load = original;
}

function review(t, lines) {
  const items = new Map();
  const commands = new Map();
  const menus = [];
  vscode.Selection = class extends vscode.Range {
    get active() { return this.end; }
    get isEmpty() { return this.start.line === this.end.line && this.start.character === this.end.character; }
  };
  vscode.CodeActionKind = { QuickFix: { value: "quickfix" } };
  vscode.CodeAction = class { constructor(title) { this.title = title; } };
  vscode.CancellationTokenSource = class {
    token = {};
    cancel() { this.token.isCancellationRequested = true; }
    dispose() {}
  };
  vscode.commands.registerCommand = (id, run) => { commands.set(id, run); return { dispose() {} }; };
  vscode.commands.executeCommand = async () => {};
  vscode.window.showQuickPick = async (rows) => { menus.push(rows); };
  vscode.workspace.getConfiguration = () => ({
    get: (key, fallback) => ["sageCorrectionEnabled", "russianSpellingEnabled"].includes(key) ? false : fallback,
  });
  const document = {
    languageId: "plaintext", fileName: "review.txt", version: 1,
    uri: { scheme: "file", fsPath: "review.txt", toString: () => "file:///review.txt" },
    lineCount: lines.length, lineAt: (line) => ({ text: lines[line] }),
    offsetAt: ({ line, character }) => line * 100 + character,
    positionAt: (offset) => new vscode.Position(Math.floor(offset / 100), offset % 100),
    validatePosition: (position) => position,
  };
  const editor = {
    document, get selections() { return [this.selection]; },
    visibleRanges: [{ contains: () => true }],
    revealRange: () => assert.fail("Visible text must stay in place"),
  };
  vscode.window.activeTextEditor = editor;
  nav.configureProblemNavigation({
    createStatusBarItem(_, options) {
      const item = { ...options, show() { this.visible = true; }, hide() { this.visible = false; } };
      items.set(options.id, item);
      return item;
    },
  });
  const subscriptions = [];
  nav.registerProblemStatusBars({ subscriptions });
  t.after(() => {
    state.clearProblemNavigationKey();
    nav.disposeProblemNavigation();
    subscriptions.forEach((sub) => sub.dispose());
    vscode.window.activeTextEditor = null;
  });
  function move(line) {
    state.clearProblemNavigationKey();
    const cursor = new vscode.Position(line, lines[line].length);
    editor.selection = new vscode.Selection(cursor, cursor);
    nav.updateProblemStatusBars();
  }
  const count = items.get("typemate.problemCount");
  const next = () => commands.get(count.command.command)(...count.command.arguments);
  return { editor, move, next, count, menus, fragment: items.get("typemate.problemFragment"), prev: items.get("typemate.problemPrev"),
    skip: items.get("typemate.problemSkip"), others: items.get("typemate.otherProblems") };
}

test("draft punctuation waits for paragraph exit, except during final check or deliberate review", async (t) => {
  const { move, count, others, prev, skip, next, menus, editor, fragment } = review(t, ["Респондент: Да.", "Модератор: Не всегда "]);
  move(1);
  assert.equal(count.text, "$(check) 0");
  assert.equal(others.visible, false);
  await nav.showProblemStatusMenu();
  const menu = menus.pop().map((row) => row.command);
  assert.ok(!menu.includes("typemate.reviewOtherProblems"));
  assert.ok(menu.includes("typemate.showDictionaryMenu"));
  assert.ok(menu.includes("typemate.openTranscriptMediaInVlc"));
  await showTranscriptPreflight();
  assert.ok(menus.pop().some((row) => row.position?.start[0] === 1));
  move(0);
  assert.match(others.text, /Остальные замечания: 1$/u);
  assert.equal(prev.visible, false);
  await next();
  assert.equal(editor.selection.active.line, 1);
  assert.ok(editor.selection.isEmpty, "typing a period must not overwrite the last word");
  assert.equal(skip.visible, true);
  assert.equal(fragment.text, "Поставить точку");
  assert.equal(fragment.command.command, "typemate.fixProblem");
  assert.match(count.text, /1\/1/u);
  assert.doesNotMatch(count.text, /chevron/u);
  await next();
  assert.ok(menus.pop().some((row) => row.command?.command === "typemate.fixProblem"));
  move(1);
  assert.equal(others.visible, false);
  assert.equal(skip.visible, false);
});

test("a multi-line draft keeps real repeats, and deliberate review can visit both issues in order", async (t) => {
  const { move, others, next, editor } = review(t, ["Модератор: Да да, бывает", "и такое", "Респондент: Хорошо."]);
  move(0);
  assert.match(others.text, /: 1$/u);
  move(1);
  assert.match(others.text, /: 1$/u);
  move(2);
  assert.match(others.text, /: 2$/u);
  await next();
  assert.equal(editor.selection.active.line, 0);
  assert.match(others.text, /: 2$/u);
  await next();
  assert.equal(editor.selection.active.line, 1);
  nav.navigateToPrevProblem();
  await nav.dismissCurrentProblem();
  assert.equal(editor.selection.active.line, 1);
  assert.match(others.text, /: 1$/u);
});

test("both arrows wrap from the end, keep their targets and collapse after a skip", async (t) => {
  const { editor, move, next, prev, count, skip, others } = review(t, ["Я я здесь.", "Мы мы дома.", "Готово."]);
  move(2);
  assert.equal(prev.visible, true);
  assert.match(prev.tooltip, /2 из 2/u);
  assert.match(count.tooltip, /1 из 2/u);
  nav.navigateToPrevProblem();
  assert.equal(editor.selection.active.line, 1);
  assert.match(count.tooltip, /1 из 2/u);
  await next();
  assert.equal(editor.selection.active.line, 0);
  assert.match(count.tooltip, /2 из 2/u);
  nav.navigateToPrevProblem();
  assert.equal(editor.selection.active.line, 1);
  await nav.advanceProblemReview("displayed", skip.command.arguments[0]);
  assert.match(others.text, /: 1$/u);
  assert.equal(prev.visible, false);
  assert.equal(skip.visible, false);
  await next();
  assert.equal(editor.selection.active.line, 0);
});

test("rapid steps before a repaint advance once each, while stale skips and document versions are refused", async (t) => {
  const { editor, move, next, count, skip } = review(t, ["Я я здесь.", "Мы мы дома.", "Ты ты рядом."]);
  move(2);
  await next();
  const step = count.command.arguments[0];
  const oldSkip = skip.command.arguments[0];
  await Promise.all([nav.advanceProblemReview("displayed", step), nav.advanceProblemReview("displayed", step)]);
  assert.equal(editor.selection.active.line, 2);
  assert.equal(await nav.advanceProblemReview("displayed", oldSkip), false);
  editor.document.version++;
  assert.equal(await nav.advanceProblemReview("displayed", step), false);
  assert.equal(editor.selection.active.line, 2);
});
