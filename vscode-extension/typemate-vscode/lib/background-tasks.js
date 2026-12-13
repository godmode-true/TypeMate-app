const fs = require("fs");
const os = require("os");
const path = require("path");
const vscode = require("vscode");
const { sanitizeStatusBarText, truncateStatusBarText } = require("./hotstring-hints");
const { getTypeMateDataDir } = require("./typemate-paths");
const { isProcessRunning, isTypeMateStateFresh } = require("./typemate-process");
const { getStateJobs, isJobPolishPaused, jobDisplayName, statusBarProgressStageLabel } = require("./typemate-status");

const SETUP_STEP_COUNT = 5;
const INSTALLER_STATUS_MAX_AGE_MS = 6 * 60 * 60 * 1000;
const editorTasks = new Map();
let desktopTasks = [];
let foregroundEditorTask;
let statusBarItem;

function readRecentProgressIni(file, now) {
  try {
    const stat = fs.statSync(file);
    if (!stat.isFile() || stat.size > 8192 || now - stat.mtimeMs > INSTALLER_STATUS_MAX_AGE_MS) return {};
    const lines = fs.readFileSync(file, "utf16le").split(/\r?\n/u);
    const entries = lines.map((line) => line.match(/^([a-z]+)=(.*)$/iu)).filter(Boolean);
    return Object.fromEntries(entries.map(([, key, value]) => [key, value]));
  } catch {
    return {};
  }
}

function readInstallerTasks(dataDir, localAppData, isAlive = isProcessRunning, now = Date.now()) {
  const tasks = [];
  const updatePath = path.join(localAppData, "Programs", "TypeMate", "updates", "status.ini");
  const update = readRecentProgressIni(updatePath, now);
  if (["applying", "recovering"].includes(update.State) && isAlive(Number(update.WorkerPid))) {
    tasks.push({
      id: "update",
      title: update.State === "applying" ? "Установка обновления" : "Восстановление TypeMate",
      text: update.Version ? "Версия " + update.Version : "",
    });
  }

  const setupDir = path.join(dataDir, "installer-progress");
  let files;
  try {
    files = fs.readdirSync(setupDir);
  } catch {
    return tasks;
  }
  for (const file of files) {
    const pid = file.match(/^setup-([1-9]\d*)\.ini$/u)?.[1];
    if (!pid || !isAlive(Number(pid))) continue;
    const setup = readRecentProgressIni(path.join(setupDir, file), now);
    const step = Number(setup.Step);
    if (!Number.isInteger(step) || step < 1 || step > SETUP_STEP_COUNT) continue;
    tasks.push({
      id: file,
      title: "Установка TypeMate",
      stepLabel: [step, SETUP_STEP_COUNT].join("/"),
      text: setup.Message || "Распаковка установщика",
    });
  }
  return tasks;
}

function collectDesktopTasks(state, installerTasks, isAlive = isProcessRunning, legacyAppRunning = true) {
  const tasks = [...installerTasks];
  if (!state) return tasks;
  const appRunning = state.processId ? isAlive(state.processId) : legacyAppRunning && isTypeMateStateFresh(state);

  const background = Array.isArray(state.backgroundTasks) ? state.backgroundTasks : [];
  for (const task of background) {
    if (typeof task?.title !== "string" || !task.title.trim() || tasks.some(({ id }) => id === task.id)) continue;
    // Released updaters can replace and restart the app while the extension host keeps running.
    const running = task.id === "update" ? isAlive(task.workerPid) : appRunning;
    if (running) tasks.push(task);
  }
  if (!appRunning) return tasks;
  const recognitionIsShared = tasks.some(({ id }) => id === "recognition");
  for (const job of getStateJobs(state)) {
    const queued = job.status === "queued";
    if (!job.id || isJobPolishPaused(job) || (!queued && job.progressMode !== "running" && job.polishRunning !== true)) continue;
    // These jobs use the same component worker and progress as the desktop component row.
    if (recognitionIsShared && ["installing_vibe", "downloading_model"].includes(job.status)) continue;
    tasks.push({
      id: "job:" + job.id,
      title: statusBarProgressStageLabel(job),
      text: [jobDisplayName(job), job.progressText].filter(Boolean).join(" · "),
      percent: queued ? undefined : job.progressPercent,
      queued,
    });
  }
  return tasks;
}

function taskLabel(task) {
  const title = truncateStatusBarText(sanitizeStatusBarText(task.title), 34);
  if (task.stepLabel) return title + " " + task.stepLabel;
  if (Number.isFinite(task.percent) && task.percent >= 0 && task.percent <= 100) {
    return title + " " + Math.round(task.percent) + "%";
  }
  return title;
}

function renderBackgroundTasks() {
  if (!statusBarItem) return;
  const tasks = [...desktopTasks];
  for (const [id, task] of editorTasks) {
    if (id !== foregroundEditorTask) tasks.push(task);
  }
  if (tasks.length === 0) {
    statusBarItem.hide();
    return;
  }
  const lead = tasks.find((task) => !task.queued) || tasks[0];
  const count = tasks.length;
  const icon = lead.queued ? "$(clock)" : "$(sync~spin)";
  statusBarItem.text = [icon, taskLabel(lead), count > 1 ? "+" + (count - 1) : ""].filter(Boolean).join(" ");
  const descriptions = tasks.map((task) => [taskLabel(task), task.text].filter(Boolean).join(" · "));
  statusBarItem.tooltip = ["Фоновые задачи TypeMate", ...descriptions].join("\n");
  statusBarItem.accessibilityInformation = { label: ["Фоновые задачи TypeMate", ...descriptions].join(". ") };
  statusBarItem.show();
}

function registerBackgroundTasksStatusBar(context) {
  const item = vscode.window.createStatusBarItem("typemate.backgroundTasks", vscode.StatusBarAlignment.Left, 99998.5);
  item.name = "Фоновые задачи TypeMate";
  statusBarItem = item;
  context.subscriptions.push({
    dispose() {
      if (statusBarItem === item) {
        statusBarItem = undefined;
        desktopTasks = [];
        foregroundEditorTask = undefined;
        editorTasks.clear();
      }
      item.dispose();
    },
  });
}

function updateBackgroundTasksStatusBar(state, legacyAppRunning) {
  const localAppData = process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
  const installerTasks = process.platform === "win32" ? readInstallerTasks(getTypeMateDataDir(), localAppData) : [];
  desktopTasks = collectDesktopTasks(state, installerTasks, isProcessRunning, legacyAppRunning);
  renderBackgroundTasks();
  return new Set(desktopTasks.filter(({ id }) => typeof id === "string" && id.startsWith("job:")).map(({ id }) => id.slice(4)));
}

function setEditorBackgroundTask(id, task) {
  if (task) editorTasks.set(id, task);
  else if (!editorTasks.delete(id)) return;
  if (id !== foregroundEditorTask) renderBackgroundTasks();
}

// Keep the task registered when its own editor control is visible. Switching
// tabs must restore it immediately, even while the worker is still loading.
function setForegroundEditorTask(id) {
  if (foregroundEditorTask === id) return;
  const refresh = editorTasks.has(foregroundEditorTask) || editorTasks.has(id);
  foregroundEditorTask = id;
  if (refresh) renderBackgroundTasks();
}

module.exports = {
  collectDesktopTasks,
  readInstallerTasks,
  registerBackgroundTasksStatusBar,
  setEditorBackgroundTask,
  setForegroundEditorTask,
  updateBackgroundTasksStatusBar,
};
