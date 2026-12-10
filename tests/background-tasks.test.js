const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const { createMockVscode, withMockVscode } = require("./mock-vscode");

const modulePath = "../vscode-extension/typemate-vscode/lib/background-tasks";
const currentProcess = (pid) => pid === process.pid;

test("media and simultaneous pipeline tasks appear in one left status item and clear on completion", (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-status-item-"));
  const saved = { APPDATA: process.env.APPDATA, LOCALAPPDATA: process.env.LOCALAPPDATA };
  process.env.APPDATA = root;
  process.env.LOCALAPPDATA = root;
  t.after(() => {
    for (const [key, value] of Object.entries(saved)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
    fs.rmdirSync(root);
  });
  const vscode = createMockVscode();
  const item = {
    show() { this.visible = true; },
    hide() { this.visible = false; },
    dispose() { this.visible = false; },
  };
  vscode.window.createStatusBarItem = (id, alignment) => {
    assert.equal(id, "typemate.backgroundTasks");
    assert.equal(alignment, vscode.StatusBarAlignment.Left);
    return item;
  };
  const tasks = withMockVscode(() => require(modulePath), vscode);
  const context = { subscriptions: [] };
  tasks.registerBackgroundTasksStatusBar(context);
  t.after(() => context.subscriptions.forEach((sub) => sub.dispose()));

  const state = {
    processId: process.pid,
    backgroundTasks: [{ id: "media", title: "Медиа для Telegram", percent: 23, text: "Сжатие копии" }],
    jobs: [
      { id: "active", status: "transcribing", progressMode: "running", progressPercent: 52, name: "Интервью" },
      { id: "queue", status: "queued", progressPercent: 0, name: "Вторая запись" },
      { id: "done", status: "ready", progressMode: "complete", name: "Завершённая запись" },
    ],
  };
  assert.deepEqual([...tasks.updateBackgroundTasksStatusBar(state)], ["active", "queue"]);
  assert.equal(item.visible, true);
  assert.match(item.text, /Медиа для Telegram 23% \+2$/u);
  assert.match(item.tooltip, /Расшифровка 52% · Интервью/u);
  assert.match(item.accessibilityInformation.label, /Вторая запись/u);
  assert.doesNotMatch(item.tooltip, /Завершённая запись|Ж[деё]+т запуска 0%/u);

  tasks.setEditorBackgroundTask("word-export", { title: "Экспорт в Word" });
  tasks.updateBackgroundTasksStatusBar({ processId: process.pid, jobs: [] });
  assert.match(item.text, /Экспорт в Word$/u);
  tasks.setEditorBackgroundTask("word-export");
  assert.equal(item.visible, false);
});

test("installation stays visible while TypeMate restarts, then stale workers disappear", (t) => {
  const tasks = withMockVscode(() => require(modulePath));
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-background-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const updateDir = path.join(root, "Programs", "TypeMate", "updates");
  const setupDir = path.join(root, "installer-progress");
  fs.mkdirSync(updateDir, { recursive: true });
  fs.mkdirSync(setupDir);
  const statusPath = path.join(updateDir, "status.ini");
  fs.writeFileSync(statusPath, "\uFEFF[Update]\r\nState=applying\r\nVersion=0.4.7\r\nWorkerPid=" + process.pid + "\r\n", "utf16le");
  fs.writeFileSync(path.join(setupDir, "setup-" + process.pid + ".ini"), "\uFEFF[Setup]\r\nStep=3\r\nMessage=Настройка профиля\r\n", "utf16le");
  fs.writeFileSync(path.join(setupDir, "setup-999.ini"), "[Setup]\r\nStep=4\r\n", "utf16le");

  const current = tasks.readInstallerTasks(root, root, currentProcess);
  assert.deepEqual(tasks.collectDesktopTasks(null, current, currentProcess).map(({ title, text, stepLabel }) => [title, text, stepLabel]), [
    ["Установка обновления", "Версия 0.4.7", undefined],
    ["Установка TypeMate", "Настройка профиля", "3/5"],
  ]);
  const stateWithOldUpdater = {
    processId: 999,
    backgroundTasks: [
      { id: "update", title: "Установка обновления", workerPid: process.pid },
      { id: "media", title: "Сжатие" },
    ],
  };
  assert.deepEqual(tasks.collectDesktopTasks(stateWithOldUpdater, [], currentProcess).map(({ id }) => id), ["update"]);
  assert.deepEqual(tasks.collectDesktopTasks(stateWithOldUpdater, current, currentProcess), current);
  assert.deepEqual(tasks.readInstallerTasks(root, root, () => false), []);
  assert.deepEqual(tasks.readInstallerTasks(root, root, currentProcess, Date.now() + 8 * 60 * 60 * 1000), []);
  fs.writeFileSync(statusPath, "\uFEFF[Update]\r\nState=current\r\nVersion=0.4.7\r\nWorkerPid=" + process.pid + "\r\n", "utf16le");
  assert.equal(tasks.readInstallerTasks(root, root, currentProcess).length, 1);
});

test("component download shared by multiple jobs is shown once and stale app state is ignored", () => {
  const { collectDesktopTasks } = withMockVscode(() => require(modulePath));
  const component = { id: "recognition", title: "Подготовка TypeMate", percent: 13 };
  const waitingForModel = { id: "needs-model", status: "downloading_model", progressMode: "running" };
  const state = { processId: process.pid, backgroundTasks: [component], jobs: [waitingForModel] };
  assert.deepEqual(collectDesktopTasks(state, [], currentProcess), [component]);
  assert.deepEqual(collectDesktopTasks(state, [], () => false), []);
});
