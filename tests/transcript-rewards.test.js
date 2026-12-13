const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const Module = require("node:module");
const { spawnSync } = require("node:child_process");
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

async function setupEditor(t) {
  const data = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-rewards-"));
  const oldData = process.env.APPDATA;
  process.env.APPDATA = data;
  t.after(async () => {
    if (oldData === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = oldData;
    await fs.rm(data, { recursive: true, force: true });
  });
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
  const updates = [];
  let input;
  const on = (name) => (handler) => { listeners[name] = handler; };
  const vscode = createMockVscode({ window: {
    activeTextEditor: editor,
    state: { focused: true },
    createInputBox() {
      input = {
        onDidHide: on("hide"), onDidAccept: on("accept"), onDidChangeValue: on("value"),
        onDidTriggerButton: on("button"),
        show() { this.visible = true; }, hide() { listeners.hide(); }, dispose() { this.visible = false; },
        type(value) { this.value = value; listeners.value(value); },
      };
      return input;
    },
    createStatusBarItem(id, alignment, priority) {
      const item = { alignment, priority, show() { this.visible = true; }, hide() { this.visible = false; } };
      items.set(id, item);
      return item;
    },
    onDidChangeActiveTextEditor: on("active"),
    onDidChangeTextEditorSelection: on("selection"),
  } });
  let enabled, rate;
  vscode.ThemeIcon = class { constructor(id) { this.id = id; } };
  vscode.ThemeColor = class { constructor(id) { this.id = id; } };
  vscode.ConfigurationTarget = { Global: 1, Workspace: 2 };
  vscode.workspace = {
    onDidOpenTextDocument: on("open"),
    onDidChangeTextDocument: on("edit"),
    onDidChangeConfiguration: on("config"),
    getConfiguration(section) {
      return section === "liveWordCount" ? { get: () => true } : {
        inspect: () => ({ globalValue: enabled, defaultValue: true }),
        get: (key) => key === "transcriptRatePerThousand" ? rate : undefined,
        async update(key, value, target) {
          if (listeners.fail) throw new Error("settings read-only");
          updates.push([key, value, target]);
          if (key === "characterCountEnabled") enabled = value;
          else if (key === "transcriptRatePerThousand") rate = value;
          listeners.config({ affectsConfiguration: (name) => name === "typemate." + key });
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
  function clickIncome() {
    const done = commands[incomeItem.command]();
    return { input, done };
  }
  return { editor, document, lines, countItem, incomeItem, items, displayed, vscode, commands, listeners, updates,
    fullReads: () => fullReads, clickIncome, signals: path.join(data, "TypeMate", "transcript-reward-events") };
}

test("status bar keeps a neutral count beside the income accent and labels selection scope", async (t) => {
  const { editor, document, lines, countItem, incomeItem, items, displayed, vscode, commands, listeners, fullReads,
    clickIncome } = await setupEditor(t);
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

  editor.selections = [editor.selection, { isEmpty: true }, { isEmpty: false, text: "ааа" }];
  listeners.selection({ textEditor: editor });
  assert.deepEqual(displayed(), ["СБП выделений: 5", "+3812,4 ₸ за документ"]);
  assert.match(countItem.accessibilityInformation.label, /в выделенных фрагментах — 5/u);
  editor.selection = { isEmpty: true };
  editor.selections = [editor.selection];
  const position = { line: 1, character: lines[1].length };
  lines[1] += "!";
  document.version += 1;
  listeners.edit({ document, contentChanges: [{ range: { start: position, end: position }, rangeLength: 0, text: "!" }] });
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);
  assert.equal(fullReads(), 1);

  await commands["typemate.toggleCharacterCount"]();
  assert.deepEqual(displayed(), ["+3812,7 ₸"]);
  assert.match(incomeItem.tooltip, /показать счётчик/u);
  const { input, done } = clickIncome();
  assert.deepEqual(displayed(), ["+3812,7 ₸"]);
  await listeners.button(input.buttons.find((button) => button.iconPath.id === "eye"));
  input.hide();
  await done;
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);

  const codeEditor = { document: { ...document, languageId: "javascript" }, selection: { isEmpty: true } };
  listeners.active(codeEditor);
  assert.deepEqual(displayed(), ["СБП: 12709"]);
  const subtitles = { document: { ...document, languageId: "srt" }, selection: { isEmpty: true } };
  listeners.active(subtitles);
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);
  listeners.selection({ textEditor: codeEditor });
  assert.deepEqual(displayed(), ["СБП: 12709", "+3812,7 ₸"]);
  listeners.active(undefined);
  assert.deepEqual(displayed(), []);
});

test("clicking СБП copies only the displayed digits, including multiple selections and zero", async (t) => {
  const feedback = require("../vscode-extension/typemate-vscode/lib/editor-status-bar");
  const confirm = t.mock.method(feedback, "sendCharacterCountFeedback", () => {});
  const { countItem, editor, listeners, vscode, commands, displayed, updates, fullReads } = await setupEditor(t);
  const copied = [];
  vscode.env = { clipboard: { writeText: async (text) => copied.push(text) } };
  for (const [selections, expected] of [
    [[], "12708"],
    [["а\tб"], "2"],
    [["а\tб", "во т"], "5"],
    [["  \n"], "0"],
  ]) {
    editor.selections = selections.map((text) => ({ text, isEmpty: false }));
    listeners.selection({ textEditor: editor });
    const before = displayed();
    assert.match(countItem.tooltip, /Нажмите, чтобы скопировать количество СБП в буфер обмена/u);
    assert.match(countItem.accessibilityInformation.label, /скопировать количество СБП/u);
    await commands[countItem.command]();
    assert.deepEqual(copied.splice(0), [expected]);
    assert.deepEqual(confirm.mock.calls.at(-1).arguments, [editor.document, Number(expected)]);
    assert.deepEqual(displayed(), before);
    assert.match(countItem.tooltip, /скопировано/u);
  }
  await commands["typemate.toggleCharacterCount"]();
  assert.deepEqual(updates, [["characterCountEnabled", false, vscode.ConfigurationTarget.Global]]);
  await commands[countItem.command]();
  assert.deepEqual(copied, []);
  assert.equal(fullReads(), 1);
});

test("СБП feedback follows the clicked count and does not report a failed clipboard write as a copy", async (t) => {
  const feedback = require("../vscode-extension/typemate-vscode/lib/editor-status-bar");
  const confirm = t.mock.method(feedback, "sendCharacterCountFeedback", () => {});
  const { countItem, editor, listeners, vscode, commands, displayed, updates } = await setupEditor(t);
  const messages = [];
  vscode.window.setStatusBarMessage = (message) => messages.push(message);
  let finish;
  vscode.env = { clipboard: { writeText: () => new Promise((resolve) => { finish = resolve; }) } };
  const pending = commands[countItem.command]();
  editor.selection = { isEmpty: false, text: "да" };
  listeners.selection({ textEditor: editor });
  finish();
  await pending;
  assert.match(countItem.tooltip, /Нажмите, чтобы скопировать/u);
  vscode.env.clipboard.writeText = async () => { throw new Error("Clipboard busy"); };
  await commands[countItem.command]();
  assert.match(messages[0], /Не удалось скопировать/u);
  assert.equal(confirm.mock.callCount(), 0);
  assert.equal(countItem.color, undefined);
  assert.deepEqual(displayed(), ["СБП выделения: 2", "+3812,4 ₸ за документ"]);
  assert.deepEqual(updates, []);
});

test("income opens a personal rate with document preview, validation, safe cancellation and reset", async (t) => {
  const { editor, countItem, incomeItem, displayed, vscode, listeners, updates, fullReads, clickIncome } = await setupEditor(t);
  assert.notEqual(incomeItem.command, countItem.command);
  assert.match(incomeItem.tooltip, /300 ₸ за 1\s000 СБП/);
  editor.selection = { isEmpty: false, text: "да" };
  listeners.selection({ textEditor: editor });
  const first = clickIncome();
  assert.equal(first.input.value, "300");
  for (const invalid of ["", "0", "-1", "1e3", "1 2", "1.234", "1,00,00", "1000001"]) {
    first.input.type(invalid);
    await listeners.accept();
    assert.ok(first.input.validationMessage && first.input.visible);
  }
  first.input.type("425,50");
  assert.match(first.input.prompt, /5407,25 ₸/);
  first.input.hide();
  await first.done;
  assert.deepEqual(updates, []);
  assert.deepEqual(displayed(), ["СБП выделения: 2", "+3812,4 ₸ за документ"]);
  const second = clickIncome();
  second.input.type("425.50");
  listeners.fail = true;
  await listeners.accept();
  assert.ok(second.input.validationMessage && second.input.enabled && second.input.visible);
  listeners.fail = false;
  await listeners.accept();
  await second.done;
  assert.deepEqual(updates, [["transcriptRatePerThousand", 425.5, vscode.ConfigurationTarget.Global]]);
  assert.deepEqual(displayed(), ["СБП выделения: 2", "+5407,25 ₸ за документ"]);
  assert.match(incomeItem.tooltip, /425,5 ₸/);
  const third = clickIncome();
  assert.equal(third.input.value, "425,5");
  await listeners.button(third.input.buttons.find((button) => button.iconPath.id === "discard"));
  assert.equal(third.input.value, "300");
  await listeners.accept();
  await third.done;
  assert.deepEqual(displayed(), ["СБП выделения: 2", "+3812,4 ₸ за документ"]);
  assert.equal(fullReads(), 1);
});

test("a rate change does not replay milestones and the next reward agrees with the status bar", async (t) => {
  const { document, lines, displayed, listeners, clickIncome, signals } = await setupEditor(t);
  const { input, done } = clickIncome();
  input.type("425,50");
  await listeners.accept();
  await done;
  const position = { line: 1, character: lines[1].length };
  const text = "я".repeat(1293); // 12,708 → 14,001
  lines[1] += text;
  document.version++;
  listeners.edit({ document, contentChanges: [{ range: { start: position, end: position }, rangeLength: 0, text }] });
  assert.deepEqual(displayed(), ["СБП: 14001", "+5957,43 ₸"]);
  for (let i = 0; i < 100; i++) {
    const files = await fs.readdir(signals).catch(() => []);
    if (files.some((name) => name.endsWith(".signal"))) break;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  const files = await fs.readdir(signals);
  assert.equal(files.length, 1);
  const payload = await fs.readFile(path.join(signals, files[0]), "utf8");
  assert.deepEqual(payload.split("\n").slice(0, 4), ["v2", "42550", "2", "595743"]);
  assert.equal(formatRewardAmount(1, 500), "0,01");
  assert.equal(formatRewardAmount(1000, 35001), "350,01");
});

test("Windows renders fractional rates, still accepts old milestones and rejects invalid rewards", {
  skip: process.platform !== "win32",
}, async (t) => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-reward-format-"));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const includes = path.resolve(__dirname, "../includes");
  const harness = path.join(root, "reward.ahk");
  await fs.writeFile(harness, `#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(includes, "app_launch.ahk")}
#Include ${path.join(includes, "notification_center.ahk")}
for payload in ["v2|42550|2|595743|1250|22", "v2|1|1|1", "300|900|9003", "600|1200",
    "v2|0|2|1", "v2|100000001|1|100000001", "v2|42550|2|42550", "v2|3.5|1|5", "1|1"] {
    result := AppLaunch.ParseTranscriptReward(StrReplace(payload, "|", Chr(10)))
    if IsObject(result)
        FileAppend(NotificationCenter.FormatTenge(result.earnedTiyn) "|" NotificationCenter.FormatTenge(result.documentTiyn)
            . (IsObject(result.bar) ? "|" result.bar.zoom "|" result.bar.height : "") Chr(10), "*", "UTF-8-RAW")
}
ExitApp(0)
`);
  const ahk = path.join(process.env.ProgramFiles, "AutoHotkey", "v2", "AutoHotkey64.exe");
  const run = spawnSync(ahk, ["/ErrorStdOut", harness], { windowsHide: true, encoding: "utf8", timeout: 10000 });
  assert.equal(run.status, 0, run.stdout + run.stderr);
  assert.deepEqual(run.stdout.trim().split(/\r?\n/u), [
    "851 ₸|5 957,43 ₸|1250|22", "0,01 ₸|0,01 ₸", "300 ₸|900,3 ₸", "600 ₸|1 200 ₸",
  ]);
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
