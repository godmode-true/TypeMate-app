const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const Module = require("node:module");
const { createMockVscode } = require("./mock-vscode");

const vscode = createMockVscode();
const original = Module._load;
const lib = "../vscode-extension/typemate-vscode/lib/";
const { scan, createProblemReview, exceptionValue } = (() => {
  try {
    Module._load = function load(request, ...args) {
      return request === "vscode" ? vscode : original.call(this, request, ...args);
    };
    return {
      scan: require(lib + "sage-correction-problems"),
      createProblemReview: require(lib + "problem-review-panel").createProblemReview,
      exceptionValue: require(lib + "problem-navigation").sageCorrectionExceptionFromProblem,
    };
  } finally {
    Module._load = original;
  }
})();

async function fixture(t, text, changes, scope = "sage") {
  let receive;
  let state;
  let disposed;
  let close;
  const subscriptions = [];
  const edits = [];
  const document = {
    fileName: "review.txt", uri: { scheme: "untitled", toString: () => "untitled:review.txt" },
    lineCount: 1, version: 1, lineAt: () => ({ text }),
    getText: (range) => range ? text.slice(range.start.character, range.end.character) : text,
    offsetAt: (position) => position.character,
  };
  const problems = changes.map(([fragment, replacement], index) => {
    const at = text.indexOf(fragment);
    return {
      key: String(index), kind: "textCorrection", source: "Sage", fragment, replacement,
      start: { line: 0, character: at }, end: { line: 0, character: at + fragment.length },
      rankedFixes: [{ replacement }], title: "Исправление",
    };
  });
  scan.installSageDocumentProblemsForTests(document, problems);
  const untilDisposed = () => ({ dispose() {} });
  const panel = {
    active: true, visible: true, dispose() { disposed(); },
    onDidDispose(callback) { disposed = callback; },
    onDidChangeViewState: untilDisposed,
    webview: {
      postMessage(message) { state = message; },
      onDidReceiveMessage(callback) { receive = callback; return untilDisposed(); },
    },
  };
  vscode.window.activeTextEditor = { document, viewColumn: 1 };
  vscode.window.createWebviewPanel = () => panel;
  vscode.workspace.onDidChangeTextDocument = untilDisposed;
  vscode.workspace.onDidCloseTextDocument = (callback) => { close = callback; return untilDisposed(); };
  vscode.WorkspaceEdit = class {
    changes = [];
    replace(uri, range, text) {
      assert.equal(uri, document.uri);
      this.changes.push({ range, text });
    }
  };
  function edit(contentChanges, reason) {
    for (const { range, text: value } of contentChanges) {
      text = text.slice(0, range.start.character) + value + text.slice(range.end.character);
    }
    document.version++;
    scan.syncSageProblemsForDocumentChange({ document, contentChanges, reason });
  }
  vscode.workspace.applyEdit = async ({ changes }) => {
    edits.push(changes);
    edit(changes.slice().reverse());
    return true;
  };
  const saveException = t.mock.fn(async () => ({ ok: true }));
  const open = createProblemReview({ subscriptions }, {
    dictionaryActions: (_, problem) => exceptionValue(problem) ? [{ label: "Исключить", title: "Добавить?", save: saveException }] : [],
    refresh() {},
  });
  open(scope);
  vscode.window.activeTextEditor = undefined;
  t.after(() => subscriptions.forEach((sub) => sub.dispose()));
  const send = (action, ids, extra) => receive({ action, revision: state?.revision, ids, ...extra });
  await send("ready");
  return { send, edits, edit, document, close, saveException, view: () => state, html: panel.webview.html };
}

test("an unavailable review script leaves no blank tab or stale panel on retry", (t) => {
  const document = { fileName: "review.txt", lineCount: 1 };
  const open = createProblemReview({ subscriptions: [] }, {});
  const read = fs.readFileSync;
  t.mock.method(fs, "readFileSync", (file, ...args) => {
    if (String(file).endsWith("problem-review.js")) throw new Error("missing review script");
    return read(file, ...args);
  });
  t.mock.method(console, "warn", () => {});
  vscode.window.showErrorMessage = t.mock.fn();
  vscode.window.createWebviewPanel = t.mock.fn();
  open("other", document);
  open("other", document);
  assert.equal(vscode.window.createWebviewPanel.mock.callCount(), 0);
  assert.equal(vscode.window.showErrorMessage.mock.callCount(), 2);
});

test("review applies only checked ranges in one undoable edit and restores suggestions on undo", async (t) => {
  const source = "🙂 мн книгы два чужые";
  const f = await fixture(t, source, [["мн", "много"], ["книгы", "книг"], ["чужые", "чужие"]]);
  const [a, b, c] = f.view().rows;
  await f.send("apply", [c.id, a.id], { text: "ignore client-supplied replacements" });
  assert.equal(f.edits.length, 1);
  assert.equal(f.edits[0].length, 2);
  assert.equal(f.document.getText(), "🙂 много книгы два чужие");
  assert.deepEqual(f.view().rows.map((row) => [row.id, row.before, row.fragment]), [[b.id, "🙂 много ", "книгы"]]);
  const first = f.document.getText().indexOf("много");
  const last = f.document.getText().indexOf("чужие");
  f.edit([
    { range: new vscode.Range(0, last, 0, last + 5), text: "чужые" },
    { range: new vscode.Range(0, first, 0, first + 5), text: "мн" },
  ], vscode.TextDocumentChangeReason.Undo);
  assert.equal(f.document.getText(), source);
  assert.deepEqual(scan.getSageCorrectionProblems(f.document).map((p) => p.fragment), ["мн", "книгы", "чужые"]);
});

test("review refuses stale, forged, overlapping and rejected edits without partial changes", async (t) => {
  const f = await fixture(t, "коллос", [["коллос", "колос"], ["лл", "л"]]);
  const { rows: [a, b], revision } = f.view();
  for (const ids of [[a.id, a.id], [a.id, 900], [], [a.id, b.id]]) {
    await f.send("apply", ids);
    assert.equal(f.view().error, true);
  }
  await f.send("apply", [a.id], { revision });
  assert.equal(f.view().error, true);
  f.document.version++;
  await f.send("apply", [a.id]);
  assert.equal(f.view().error, true);
  assert.equal(f.edits.length, 0);
  vscode.workspace.applyEdit = async () => false;
  await f.send("apply", [a.id]);
  assert.match(f.view().message, /Не удалось применить/u);
  assert.equal(f.document.getText(), "коллос");
  assert.equal(f.view().rows.length, 2);
});

test("review keeps skip local, confirms exceptions against live text and permits explicit custom edits", async (t) => {
  const f = await fixture(t, "Я </script> знию,,", [["знию", "знаю"], [",,", ""]]);
  const [a, b] = f.view().rows;
  assert.match(a.before, /<\/script>/u);
  assert.ok(!f.html.includes("знию"));
  assert.deepEqual(b.dictionaries, []);
  await f.send("skip", [a.id]);
  assert.equal(f.view().canRestore, true);
  assert.deepEqual(f.view().rows.map((row) => row.id), [b.id]);
  await f.send("restore");
  assert.equal(f.view().rows.length, 2);
  const restored = f.view().rows[0].id;
  assert.equal(f.view().rows[0].dictionaries.length, 1);
  vscode.window.showWarningMessage = async () => undefined;
  await f.send("dictionary", [restored], { index: 0 });
  vscode.window.showWarningMessage = async (_, options, yes) => {
    assert.ok(options.modal);
    f.document.version++;
    return yes;
  };
  await f.send("dictionary", [restored], { index: 0 });
  assert.equal(f.saveException.mock.callCount(), 0);
  assert.match(f.view().message, /изменились/u);
  await f.send("custom", [restored], { text: "помню\nещё" });
  assert.equal(f.edits.length, 0);
  await f.send("custom", [restored], { text: "помню" });
  await f.send("apply", [b.id]);
  assert.equal(f.document.getText(), "Я </script> помню");
  assert.deepEqual(f.view().rows, []);
});

test("review rejects a changed span and cannot target a closed or different document", async (t) => {
  const f = await fixture(t, "Мне нуна вода", [["нуна", "нужна"]]);
  f.edit([{ range: new vscode.Range(0, 5, 0, 6), text: "а" }]);
  await f.send("apply", [f.view().rows[0].id]);
  assert.equal(f.view().rows[0].changed, true);
  await f.send("apply", [f.view().rows[0].id]);
  assert.equal(f.edits.length, 0);
  f.document.isClosed = true;
  f.close(f.document);
  vscode.window.activeTextEditor = { document: { ...f.document, isClosed: false } };
  await f.send("apply", [f.view().rows[0].id]);
  assert.equal(f.edits.length, 0);
});

test("ordinary review separates sources and requires an explicit spelling choice in a mixed batch", async (t) => {
  const text = "Модератор: Как как вам эот вариант оптики? Првиет.";
  const spelling = require(lib + "russian-spelling-problems");
  spelling.russianSpellingRevision({ lineCount: 1 }, vscode.workspace.getConfiguration("typemate"));
  await require(lib + "russian-spelling-dictionary").loadRussianSpellingDictionary();
  const f = await fixture(t, text, [["Првиет", "Привет"]], "other");
  const { rows } = f.view();
  assert.ok(!rows.some((row) => row.fragment === "Првиет"));
  const repeat = rows.find((row) => row.fragment === "как");
  const typo = rows.find((row) => row.fragment === "эот");
  assert.ok(repeat.automatic);
  assert.equal(typo.automatic, false);
  const choice = typo.choices.findIndex((fix) => fix.replacement === "этот");
  assert.ok(choice >= 0);
  const ids = [repeat.id, typo.id];
  await f.send("apply", ids);
  assert.equal(f.view().error, true);
  assert.equal(f.edits.length, 0);
  await f.send("apply", ids, { choices: { [typo.id]: choice } });
  assert.equal(f.document.getText(), "Модератор: Как вам этот вариант оптики? Првиет.");
  assert.equal(f.edits.length, 1);
  assert.deepEqual(scan.getSageCorrectionProblems(f.document).map((p) => p.fragment), ["Првиет"]);
});

test("paragraph actions only touch punctuation and speaker labels, even if a diagnostic spans the whole turn", async (t) => {
  const { createReviewItem, applyReviewEdits } = require(lib + "problem-review-items");
  const f = await fixture(t, "Респондент: Ответ без точки", []);
  const item = (kind) => createReviewItem(f.document, {
    kind, start: { line: 0, character: 0 }, end: { line: 0, character: f.document.getText().length },
  }, 1, () => []);
  const name = item("duplicateSpeaker");
  assert.equal(name.row.fragment, "Респондент");
  assert.equal(name.row.choices.length, 0);
  assert.equal(await applyReviewEdits(f.document, [name], { action: "custom", text: "Анна:" }), "");
  assert.equal(f.document.getText(), "Анна: Ответ без точки");
  assert.equal(await applyReviewEdits(f.document, [item("paragraphPunctuation")], { action: "apply" }), "");
  assert.equal(f.document.getText(), "Анна: Ответ без точки.");
  const other = await fixture(t, "Текст первого ответа.", []);
  const missing = createReviewItem(other.document, {
    kind: "missingSpeakerLabel", start: { line: 0, character: 0 }, end: { line: 1, character: 100 },
  }, 1, () => []);
  assert.equal(await applyReviewEdits(other.document, [missing], { action: "custom", text: "Борис:" }), "");
  assert.equal(other.document.getText(), "Борис: Текст первого ответа.");
});
