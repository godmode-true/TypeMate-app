const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const Module = require("node:module");
const { createMockVscode, withMockVscode } = require("./mock-vscode");

const {
  countRewardCharacters,
  formatRewardAmount,
  indexRewardCharacters,
  updateRewardCharacterIndex,
  rewardDirectory,
  recordRewardLevels,
} = withMockVscode(() =>
  require("../vscode-extension/typemate-vscode/lib/transcript-rewards"));

test("transcript rewards count the same characters as Live Word Count", () => {
  assert.equal(countRewardCharacters("Слова,\tещё\u00a0слова.\r\nЁ! 😀"), 19);
  assert.equal(countRewardCharacters("а ".repeat(999) + "\tб\n"), 1000);
});

test("status bar keeps a neutral count beside the income accent and labels selection scope", async () => {
  const lines = ["а".repeat(12705), "\u00a0б\tв."];
  let fullReads = 0;
  const document = {
    uri: { scheme: "untitled" },
    languageId: "plaintext",
    version: 1,
    lineCount: lines.length,
    lineAt: (line) => ({ text: lines[line] }),
    getText(range) {
      if (range) return range.text;
      fullReads += 1;
      return lines.join("\r\n");
    },
  };
  const editor = { document, selection: { isEmpty: true } };
  const listeners = {};
  const commands = {};
  const items = new Map();
  const on = (name) => (handler) => { listeners[name] = handler; };
  const vscode = createMockVscode({ window: {
    activeTextEditor: editor,
    state: { focused: true },
    createStatusBarItem(id, alignment, priority) {
      const item = { alignment, priority, show() { this.visible = true; }, hide() { this.visible = false; } };
      items.set(id, item);
      return item;
    },
    onDidChangeActiveTextEditor: on("active"),
    onDidChangeTextEditorSelection: on("selection"),
  } });
  let enabled;
  vscode.ThemeColor = class { constructor(id) { this.id = id; } };
  vscode.ConfigurationTarget = { Global: 1, Workspace: 2 };
  vscode.workspace = {
    onDidOpenTextDocument: on("open"),
    onDidChangeTextDocument: on("edit"),
    onDidChangeConfiguration: on("config"),
    getConfiguration(section) {
      return section === "liveWordCount" ? { get: () => true } : {
        inspect: () => ({ globalValue: enabled, defaultValue: true }),
        async update(_key, value) {
          enabled = value;
          listeners.config({ affectsConfiguration: (key) => key === "typemate.characterCountEnabled" });
        },
      };
    },
  };
  vscode.commands.registerCommand = (id, handler) => { commands[id] = handler; };

  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/transcript-rewards");
  const cached = require.cache[modulePath];
  const originalLoad = Module._load;
  try {
    delete require.cache[modulePath];
    Module._load = (request, parent, isMain) => request === "vscode" ? vscode : originalLoad(request, parent, isMain);
    require(modulePath).registerTranscriptRewards({ subscriptions: [] });
  } finally {
    Module._load = originalLoad;
    require.cache[modulePath] = cached;
  }

  const countItem = items.get("typemate.transcriptCharacterCount");
  const incomeItem = items.get("typemate.transcriptReward");
  const displayed = () => [countItem, incomeItem].filter((item) => item.visible)
    .map((item) => item.text.normalize("NFKC").replace("$(typemate-bold-tenge)", "₸"));
  assert.equal(items.size, 2);
  assert.equal(countItem.alignment, vscode.StatusBarAlignment.Left);
  assert.equal(incomeItem.alignment, countItem.alignment);
  assert.ok(countItem.priority > incomeItem.priority && countItem.priority - incomeItem.priority < 1);
  assert.equal(countItem.color, undefined);
  assert.equal(incomeItem.color.id, "charts.green");
  assert.deepEqual(displayed(), ["СБП: 12708", "+3812,4 ₸"]);
  assert.match(countItem.tooltip, /Символов без пробелов в документе — 12708/u);

  editor.selection = { isEmpty: false, text: "б\tв" };
  listeners.selection({ textEditor: editor });
  assert.deepEqual(displayed(), ["СБП выделения: 2", "+3812,4 ₸ за документ"]);
  assert.match(incomeItem.accessibilityInformation.label, /Доход за документ — 3812,4 тенге/u);

  editor.selection = { isEmpty: true };
  const position = { line: 1, character: lines[1].length };
  lines[1] += "!";
  document.version += 1;
  listeners.edit({ document, contentChanges: [{ range: { start: position, end: position }, rangeLength: 0, text: "!" }] });
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);
  assert.equal(fullReads, 1);

  await commands[countItem.command]();
  assert.deepEqual(displayed(), ["+3812,7 ₸"]);
  assert.match(incomeItem.tooltip, /показать счётчик/u);
  await commands[incomeItem.command]();
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);

  const codeEditor = { document: { ...document, languageId: "javascript" }, selection: { isEmpty: true } };
  listeners.active(codeEditor);
  assert.deepEqual(displayed(), ["СБП: 12709"]);
  listeners.active(undefined);
  assert.deepEqual(displayed(), []);
});

test("a newly created transcript at a reused path can earn rewards from its own balance", async (t) => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-new-transcript-"));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const uri = { fsPath: path.join(root, "Повторное имя.txt") };
  const oldLedger = await rewardDirectory(root, uri);
  await recordRewardLevels(oldLedger, 78, false);
  await fs.writeFile(uri.fsPath, "а".repeat(6999), "utf8");
  const currentLedger = await rewardDirectory(root, uri);
  assert.notEqual(currentLedger, oldLedger);
  assert.deepEqual(await recordRewardLevels(currentLedger, 6, false), { level: 6, earned: 0 });
  assert.deepEqual(await recordRewardLevels(currentLedger, 7, true), { level: 7, earned: 1 });
  assert.deepEqual(await recordRewardLevels(await rewardDirectory(root, uri), 7, true), { level: 7, earned: 0 });
});

test("live transcript amount follows inserts, line splits and deletions without rescanning the document", () => {
  let lines = ["а ".repeat(999), ""];
  let snapshotReads = 0;
  const document = {
    version: 1,
    get lineCount() { return lines.length; },
    getText() { snapshotReads += 1; return lines.join("\r\n"); },
    lineAt(line) { return { text: lines[line] }; },
  };
  let index = indexRewardCharacters(document);
  function edit(nextLines, start, end, rangeLength, text) {
    lines = nextLines;
    document.version += 1;
    index = updateRewardCharacterIndex(index, document, [{ range: { start, end }, rangeLength, text }]);
    assert.equal(index.count, countRewardCharacters(lines.join("\r\n")));
    return formatRewardAmount(index.count);
  }
  const start = { line: 1, character: 0 };
  assert.equal(formatRewardAmount(index.count), "299,7");
  assert.equal(edit([lines[0], "б"], start, start, 0, "б"), "300");
  const afterB = { line: 1, character: 1 };
  assert.equal(edit([lines[0], "б", "я 😀"], afterB, afterB, 0, "\r\nя 😀"), "300,9");
  assert.equal(edit([lines[0], ""], start, { line: 2, character: 4 }, 7, ""), "299,7");
  assert.equal(snapshotReads, 1);
});

test("transcript rewards remember a quiet opening balance and claim each new threshold once", async (t) => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-transcript-rewards-"));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const first = path.join(root, "first");
  const second = path.join(root, "second");
  assert.deepEqual(await recordRewardLevels(first, 2, false), { level: 2, earned: 0 });
  assert.deepEqual(await recordRewardLevels(first, 1, true), { level: 2, earned: 0 });
  const concurrent = await Promise.all([
    recordRewardLevels(first, 3, true),
    recordRewardLevels(first, 4, true),
  ]);
  assert.equal(concurrent.reduce((total, result) => total + result.earned, 0), 2);
  assert.deepEqual(await recordRewardLevels(first, 4, true), { level: 4, earned: 0 });
  assert.deepEqual(await recordRewardLevels(second, 1, true), { level: 1, earned: 1 });
});
