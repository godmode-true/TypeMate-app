const fs = require("fs");
const path = require("path");
const childProcess = require("child_process");
const vscode = require("vscode");
const { contributes } = require("../package.json");
const { registerBackgroundTasksStatusBar, updateBackgroundTasksStatusBar } = require("./background-tasks");
const {
  describeVlcMedia,
  getTranscriptLinkedJobs,
  hasExactVlcMediaIdentity,
  jobMediaPathCandidates,
  normalizeMediaPath,
  stripMediaExtension,
} = require("./typemate-status");

const STATUS_BAR_UPDATE_INTERVAL_MS = 2500;
const DEFAULT_WORKBENCH_NAV_MENU_ITEMS =
  contributes.configuration.properties["typemate.workbenchNavMenuItems"].default;
const WORKBENCH_NAV_VIEW_COMMANDS = {
  explorer: "workbench.view.explorer",
  extensions: "workbench.view.extensions",
  search: "workbench.view.search",
  scm: "workbench.view.scm",
  debug: "workbench.view.debug",
  run: "workbench.view.debug",
  remote: "workbench.view.remote",
};
const WORKBENCH_NAV_ALIAS_COMMANDS = {
  settings: "workbench.action.openSettings",
  profiles: "workbench.profiles.actions.manageProfiles",
  commands: "workbench.action.showCommands",
};
const TYPEMATE_STATUS_BAR_PRIORITY = 99999;
const WORKBENCH_NAV_STATUS_BAR_PRIORITY = 100000;
const WORKBENCH_NAV_STATUS_BAR_TEXT = "$(gear)";
const WORKBENCH_NAV_STATUS_BAR_TOOLTIP = "Разделы и команды VS Code";

let statusBarConfig = {
  clearScheduledTimer: () => null,
  registerProblemStatusBars: () => {},
  updateProblemStatusBars: () => {},
  shouldHideTypeMateAuxiliaryStatus: () => false,
  readParticipantNames: () => [],
  participantNameStatusEntries: () => [],
  participantStatusBarPriority: 99998,
  isTypeMateAppRunning: async () => false,
  getCachedTypeMateAppRunning: () => null,
  clearTypeMateAppRunningCache: () => {},
  readTypeMateState: () => null,
  readVlcStatus: async () => null,
  resolveStatusBarJob: () => null,
  resolveStatusBarDisplayJob: null,
  getRunningJob: () => null,
  getActiveStateJob: () => null,
  hasJobSubtitle: () => false,
  isAutocompleteReadyJob: () => false,
  isJobPolishInProgress: () => false,
  isJobPolishPaused: () => false,
  statusBarTooltip: () => "",
  resolveStatusBarPrimaryJobAction: () => null,
  statusBarProgressText: () => "",
  statusBarJobText: () => "",
  formatTypeMateAppStatusText: () => "TypeMate ●",
  formatTypeMateAppStatusTooltip: () => "",
  jobDisplayName: () => "",
  fileNameFromPath: (value) => String(value || ""),
  findTypeMateLaunchCommand: async () => null,
  stopTypeMateApp: async () => false,
  requestTypeMateJobAction: () => false,
};

let typeMateStatusBar = null;
let typeMateWorkbenchNavStatusBar = null;
let participantNamesStatusBar = null;
let transcriptMediaStatusBar = null;
let transcriptMediaStatusRevision = 0;
let typeMateStatusTimer = null;
let lastStatusBarJob = null;

function configureTypeMateStatusBar(config = {}) {
  statusBarConfig = { ...statusBarConfig, ...config };
}

function createStatusBarItem(context, options) {
  const item = vscode.window.createStatusBarItem(options.alignment, options.priority);
  item.name = options.name;
  if (options.command) {
    item.command = options.command;
  }
  context.subscriptions.push(item);
  return item;
}

function showStatusBarItem(item, options) {
  item.text = options.text;
  item.tooltip = options.tooltip;
  item.color = options.color;
  item.backgroundColor = options.backgroundColor;
  item.show();
}

function registerTypeMateStatusBar(context) {
  typeMateWorkbenchNavStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Left,
    priority: WORKBENCH_NAV_STATUS_BAR_PRIORITY,
    name: "TypeMate Workbench Navigation",
    command: "typemate.showWorkbenchNavMenu",
  });
  typeMateStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Left,
    priority: TYPEMATE_STATUS_BAR_PRIORITY,
    name: "TypeMate",
    command: "typemate.openCurrentJobActions",
  });
  participantNamesStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Left,
    priority: statusBarConfig.participantStatusBarPriority,
    name: "TypeMate Respondent Names",
    command: "typemate.showParticipantNamesActions",
  });
  transcriptMediaStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 100,
    name: "Открыть запись в VLC",
    command: "typemate.openTranscriptMediaInVlc",
  });
  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor(() => {
      transcriptMediaStatusBar?.hide();
      void updateTranscriptMediaStatus();
    }),
    vscode.commands.registerCommand("typemate.openTranscriptMediaInVlc", openTranscriptMediaInVlc),
  );
  registerBackgroundTasksStatusBar(context);
  statusBarConfig.registerProblemStatusBars(context);
  updateWorkbenchNavStatusBar();
  updateTypeMateStatusBar();
  updateParticipantNamesStatusBar();
  statusBarConfig.updateProblemStatusBars();
  typeMateStatusTimer = setInterval(() => {
    updateWorkbenchNavStatusBar();
    updateTypeMateStatusBar();
    updateParticipantNamesStatusBar();
    statusBarConfig.updateProblemStatusBars();
  }, STATUS_BAR_UPDATE_INTERVAL_MS);
  context.subscriptions.push({
    dispose: () => {
      typeMateStatusTimer = statusBarConfig.clearScheduledTimer(typeMateStatusTimer, clearInterval);
    },
  });
}

function updateWorkbenchNavStatusBar() {
  if (!typeMateWorkbenchNavStatusBar) {
    return;
  }
  const configuration = vscode.workspace.getConfiguration("typemate");
  if (!configuration.get("workbenchNavMenuEnabled", true)) {
    typeMateWorkbenchNavStatusBar.hide();
    return;
  }
  showStatusBarItem(typeMateWorkbenchNavStatusBar, {
    text: WORKBENCH_NAV_STATUS_BAR_TEXT,
    tooltip: WORKBENCH_NAV_STATUS_BAR_TOOLTIP,
  });
}

function resolveWorkbenchNavMenuItems(configuration = vscode.workspace.getConfiguration("typemate")) {
  const configured = configuration.get("workbenchNavMenuItems");
  const source =
    Array.isArray(configured) && configured.length > 0 ? configured : DEFAULT_WORKBENCH_NAV_MENU_ITEMS;
  return source
    .map((item) => ({
      label: String(item?.label || item?.tooltip || "").trim(),
      target: String(item?.target || item?.name || "").trim(),
      tooltip: String(item?.tooltip || "").trim(),
      ...(String(item?.group || "").trim() ? { group: String(item.group).trim() } : {}),
    }))
    .filter((item) => item.label && item.target);
}

function resolveWorkbenchNavCommandId(target) {
  const value = String(target || "").trim();
  if (!value) {
    return "";
  }
  if (value.startsWith("command.")) {
    return value.slice("command.".length);
  }
  if (Object.hasOwn(WORKBENCH_NAV_ALIAS_COMMANDS, value)) {
    return WORKBENCH_NAV_ALIAS_COMMANDS[value];
  }
  if (Object.hasOwn(WORKBENCH_NAV_VIEW_COMMANDS, value)) {
    return WORKBENCH_NAV_VIEW_COMMANDS[value];
  }
  if (value.startsWith("workbench.")) {
    return value;
  }
  return `workbench.view.${value}`;
}

async function executeWorkbenchNavTarget(target) {
  const value = String(target || "").trim();
  const commandId = resolveWorkbenchNavCommandId(value);
  if (!commandId) {
    return false;
  }

  try {
    await vscode.commands.executeCommand(commandId);
    return true;
  } catch {
    // Legacy Activitus-style "settings" used workbench.view.settings, which does not exist.
    if (value === "settings" || commandId === "workbench.action.openSettings") {
      try {
        await vscode.commands.executeCommand("workbench.action.openSettings2");
        return true;
      } catch {
        // fall through
      }
    }
    try {
      vscode.window.showWarningMessage(`TypeMate: команда не найдена — ${commandId}`);
    } catch {
      // ignore UI failures
    }
    return false;
  }
}

async function showWorkbenchNavMenu() {
  const configuration = vscode.workspace.getConfiguration("typemate");
  const items = resolveWorkbenchNavMenuItems(configuration);
  if (!items.length) {
    vscode.window.showInformationMessage("TypeMate: меню навигации пусто.");
    return;
  }
  const rows = [];
  let group = "";
  for (const item of items) {
    if ((item.group || "") !== group) {
      group = item.group || "";
      rows.push({ label: group, kind: vscode.QuickPickItemKind.Separator });
    }
    rows.push({ label: item.label, description: item.tooltip, target: item.target });
  }
  const picked = await vscode.window.showQuickPick(rows, {
    title: "Навигация VS Code",
    placeHolder: "Найти раздел или команду",
    matchOnDescription: true,
  });
  if (picked?.target) {
    await executeWorkbenchNavTarget(picked.target);
  }
}

function updateParticipantNamesStatusBar() {
  if (!participantNamesStatusBar) {
    return;
  }
  if (statusBarConfig.shouldHideTypeMateAuxiliaryStatus()) {
    participantNamesStatusBar.hide();
    return;
  }
  const entries = statusBarConfig.participantNameStatusEntries(statusBarConfig.readParticipantNames());
  if (!entries.length) {
    participantNamesStatusBar.hide();
    return;
  }
  showStatusBarItem(participantNamesStatusBar, {
    text: `$(organization) ${entries.length}`,
    tooltip: [
      "TypeMate: участники",
      "Нажмите, чтобы открыть назначения и словарь имён.",
      "",
      ...entries.map((entry) => `${entry.key}: ${entry.name}`),
    ].join("\n"),
    color: new vscode.ThemeColor("statusBar.foreground"),
  });
}

function updateTypeMateStatusBar() {
  void updateTranscriptMediaStatus();
  void updateTypeMateStatusBarAsync();
}

function transcriptDocumentPath(editor, allowSubtitles = false) {
  const uri = editor?.document?.uri;
  const extension = allowSubtitles ? /\.(?:txt|srt)$/iu : /\.txt$/iu;
  return process.platform === "win32" && uri?.scheme === "file" && extension.test(uri.fsPath)
    ? uri.fsPath
    : "";
}

async function resolveTranscriptMedia(documentPath, state, expectedJobId = "") {
  const linkedJobs = getTranscriptLinkedJobs(state, documentPath);
  const job = linkedJobs.length === 1 ? linkedJobs[0] : null;
  if (!documentPath || (expectedJobId && String(job?.id || "") !== expectedJobId)) {
    return { paths: [], identity: new Set() };
  }
  if (job) {
    const candidates = new Set([job.playbackPath, job.mediaPath, ...jobMediaPathCandidates(job)].filter(Boolean));
    for (const candidate of candidates) {
      try {
        if ((await fs.promises.stat(candidate)).isFile()) {
          return { paths: [candidate], identity: new Set([...candidates].map(normalizeMediaPath).filter(Boolean)) };
        }
      } catch {
        // A removed or moved rendition must not hide a usable original.
      }
    }
  }
  if (expectedJobId) {
    return { paths: [], identity: new Set() };
  }
  const parent = path.dirname(documentPath);
  const stem = path.basename(documentPath, path.extname(documentPath)).normalize("NFC").toLowerCase();
  let paths = [];
  try {
    const siblings = await fs.promises.readdir(parent, { withFileTypes: true });
    paths = siblings.filter((entry) => {
      const original = stripMediaExtension(entry.name);
      const normalized = original.replace(/(?:_enhanced|_enchanced)+$/iu, "") || "Расшифровка";
      return entry.isFile() && original !== entry.name && (
        original.normalize("NFC").toLowerCase() === stem || normalized.normalize("NFC").toLowerCase() === stem
      );
    }).map((entry) => path.join(parent, entry.name));
  } catch {
    // The folder may be unavailable while the editor still holds its document.
  }
  return { paths, identity: new Set(paths.map(normalizeMediaPath)) };
}

function isTranscriptMediaOpen(target, vlcStatus) {
  return hasExactVlcMediaIdentity(vlcStatus) && target.identity.has(describeVlcMedia(vlcStatus).pathKey);
}

async function updateTranscriptMediaStatus() {
  if (!transcriptMediaStatusBar) return;
  const revision = ++transcriptMediaStatusRevision;
  const editor = vscode.window.activeTextEditor;
  const documentPath = transcriptDocumentPath(editor);
  if (!documentPath) {
    transcriptMediaStatusBar.hide();
    return;
  }
  const target = await resolveTranscriptMedia(documentPath, statusBarConfig.readTypeMateState());
  if (revision !== transcriptMediaStatusRevision || editor !== vscode.window.activeTextEditor) return;
  if (!target.paths.length) {
    transcriptMediaStatusBar?.hide();
    return;
  }
  const status = await statusBarConfig.readVlcStatus(vscode.workspace.getConfiguration("typemate"));
  if (!transcriptMediaStatusBar || revision !== transcriptMediaStatusRevision || editor !== vscode.window.activeTextEditor) return;
  if (isTranscriptMediaOpen(target, status)) {
    transcriptMediaStatusBar.hide();
    return;
  }
  const otherMediaOpen = hasExactVlcMediaIdentity(status);
  showStatusBarItem(transcriptMediaStatusBar, {
    text: otherMediaOpen ? "$(link) Открыть связанную запись" : "$(play) Открыть запись в VLC",
    tooltip: target.paths.length === 1 ? path.basename(target.paths[0]) : "Выбрать запись для открытой расшифровки",
  });
}

async function openTranscriptMediaInVlc(request) {
  const editor = vscode.window.activeTextEditor;
  const startSecond = request?.startSecond;
  const seekOnOpen = Number.isFinite(startSecond) && startSecond >= 0;
  if (request?.documentUri && request.documentUri !== editor?.document?.uri?.toString()) return false;
  const documentPath = transcriptDocumentPath(editor, seekOnOpen);
  if (!documentPath) return;
  const target = await resolveTranscriptMedia(documentPath, statusBarConfig.readTypeMateState(), request?.jobId);
  if (editor !== vscode.window.activeTextEditor) return;
  if (!target.paths.length) {
    void updateTranscriptMediaStatus();
    vscode.window.showInformationMessage("Для открытого текста не найден аудио- или видеофайл.");
    return;
  }
  if (!seekOnOpen) {
    const status = await statusBarConfig.readVlcStatus(vscode.workspace.getConfiguration("typemate"), { forceRefresh: true });
    if (editor !== vscode.window.activeTextEditor) return false;
    if (isTranscriptMediaOpen(target, status)) {
      void updateTranscriptMediaStatus();
      return true;
    }
  }
  const mediaPath = target.paths.length === 1 ? target.paths[0] : (
    await vscode.window.showQuickPick(target.paths.map((file) => ({ label: path.basename(file), file })), {
      placeHolder: "Выберите запись для VLC",
    })
  )?.file;
  if (!mediaPath || editor !== vscode.window.activeTextEditor) return;

  const command = await statusBarConfig.findTypeMateLaunchCommand();
  if (editor !== vscode.window.activeTextEditor) return;
  if (!command) {
    vscode.window.showWarningMessage("TypeMate.exe не найден. Запустите TypeMate и попробуйте снова.");
    return;
  }
  try {
    const args = seekOnOpen ? [...command.args, "--media-start-second=" + startSecond.toFixed(3)] : command.args;
    await new Promise((resolve, reject) => {
      const child = childProcess.spawn(command.file, [...args, path.normalize(mediaPath)], {
        cwd: command.cwd || path.dirname(command.file), detached: true, stdio: "ignore", windowsHide: true,
      });
      child.once("error", reject);
      child.once("spawn", () => {
        child.unref();
        resolve();
      });
    });
    return true;
  } catch (error) {
    vscode.window.showErrorMessage(`Не удалось открыть запись в VLC: ${error.message}`);
    return false;
  }
}

async function updateTypeMateStatusBarAsync() {
  if (!typeMateStatusBar) {
    return;
  }
  const appRunning = await statusBarConfig.isTypeMateAppRunning();
  const state = statusBarConfig.readTypeMateState();
  const backgroundJobs = updateBackgroundTasksStatusBar(state, appRunning);
  showTypeMateAppStatus(appRunning);
  if (!appRunning) {
    lastStatusBarJob = null;
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const vlcStatus = await statusBarConfig.readVlcStatus(config);
  const job =
    typeof statusBarConfig.resolveStatusBarDisplayJob === "function"
      ? statusBarConfig.resolveStatusBarDisplayJob(state, vlcStatus)
      : statusBarConfig.getRunningJob(state) ||
        statusBarConfig.resolveStatusBarJob(state, vlcStatus) ||
        statusBarConfig.getActiveStateJob(state);
  if (!job) {
    lastStatusBarJob = null;
    return;
  }
  lastStatusBarJob = job;
  const status = String(job.status || "");
  const hasSubtitle = statusBarConfig.hasJobSubtitle(job);
  const autocompleteReady = statusBarConfig.isAutocompleteReadyJob(job);
  const polishPaused =
    typeof statusBarConfig.isJobPolishPaused === "function"
      ? statusBarConfig.isJobPolishPaused(job)
      : job.polishPaused === true || String(job.progressPhase || "") === "polish_paused";
  const polishing =
    typeof statusBarConfig.isJobPolishInProgress === "function"
      ? statusBarConfig.isJobPolishInProgress(job)
      : !polishPaused &&
        (job.polishRunning === true || String(job.progressPhase || "") === "polish_text");
  if (!typeMateStatusBar) {
    return;
  }
  typeMateStatusBar.tooltip = statusBarConfig.statusBarTooltip(job, { hasSubtitle, autocompleteReady });
  typeMateStatusBar.backgroundColor = undefined;
  if (backgroundJobs.has(job.id)) {
    return;
  }
  // Optional Sage polish may still run after hints are already available.
  if (polishPaused) {
    typeMateStatusBar.text = statusBarConfig.statusBarProgressText(job);
    typeMateStatusBar.color = new vscode.ThemeColor("charts.orange");
    typeMateStatusBar.show();
    return;
  }
  if (polishing) {
    typeMateStatusBar.text = statusBarConfig.statusBarProgressText(job);
    typeMateStatusBar.color = new vscode.ThemeColor("charts.yellow");
    typeMateStatusBar.show();
    return;
  }
  if (autocompleteReady) {
    return;
  }
  if (hasSubtitle) {
    typeMateStatusBar.text = statusBarConfig.statusBarProgressText(job);
    typeMateStatusBar.color = new vscode.ThemeColor("statusBar.foreground");
    typeMateStatusBar.show();
    return;
  }
  if (status === "failed") {
    typeMateStatusBar.text = statusBarConfig.statusBarJobText(job, "ошибка", "$(error)");
    typeMateStatusBar.color = undefined;
    typeMateStatusBar.backgroundColor = new vscode.ThemeColor("statusBarItem.errorBackground");
    typeMateStatusBar.show();
    return;
  }
  if (status === "cancelled") {
    typeMateStatusBar.text = statusBarConfig.statusBarJobText(job, "остановлено", "$(circle-slash)");
    typeMateStatusBar.color = new vscode.ThemeColor("statusBar.foreground");
    typeMateStatusBar.show();
    return;
  }
  if (["transcribing", "installing_vibe", "downloading_model", "queued"].includes(status)) {
    typeMateStatusBar.text = statusBarConfig.statusBarProgressText(job);
    typeMateStatusBar.color = new vscode.ThemeColor("charts.green");
    typeMateStatusBar.show();
    return;
  }
  showTypeMateAppStatus(true);
}

function showTypeMateAppStatus(isRunning) {
  if (!typeMateStatusBar) {
    return;
  }
  typeMateStatusBar.text = statusBarConfig.formatTypeMateAppStatusText();
  typeMateStatusBar.tooltip = statusBarConfig.formatTypeMateAppStatusTooltip(isRunning);
  typeMateStatusBar.color = new vscode.ThemeColor(isRunning ? "charts.green" : "charts.red");
  typeMateStatusBar.backgroundColor = undefined;
  typeMateStatusBar.show();
}

async function handleOpenCurrentJobActions() {
  const appRunning =
    statusBarConfig.getCachedTypeMateAppRunning() === true || (await statusBarConfig.isTypeMateAppRunning());
  if (!appRunning) {
    await launchTypeMateAppFromStatusBar();
    return;
  }
  const job = (await resolveCurrentStatusJob()) || lastStatusBarJob;
  const primary =
    typeof statusBarConfig.resolveStatusBarPrimaryJobAction === "function"
      ? statusBarConfig.resolveStatusBarPrimaryJobAction(job)
      : null;
  if (primary && job && job.id) {
    const sent = statusBarConfig.requestTypeMateJobAction(primary.action, job.id);
    if (!sent) {
      vscode.window.showWarningMessage("TypeMate: не удалось отправить действие в программу.");
      return;
    }
    vscode.window.setStatusBarMessage(`TypeMate: ${primary.message || primary.label}`, 1800);
    void updateTypeMateStatusBarAsync();
    return;
  }
  const items = [];
  if (job) {
    const subtitlePath = String(job.subtitlePath || "");
    const logPath = jobLogPath(job);
    const mediaPath = String(job.mediaPath || "");
    const jobDir = String(job.dir || "");
    if (subtitlePath && pathExists(subtitlePath)) {
      items.push({
        label: "$(file-text) Открыть субтитры SRT",
        run: () => openTextDocument(subtitlePath),
      });
    }
    if (logPath) {
      items.push({
        label: "$(output) Открыть журнал распознавания",
        description: pathExists(logPath) ? "" : "Журнал ещё не создан",
        run: () => openTextDocument(logPath, true),
      });
    }
    if (mediaPath && pathExists(mediaPath)) {
      items.push({
        label: "$(device-camera-video) Открыть запись",
        description: statusBarConfig.fileNameFromPath(mediaPath),
        run: () => openExternalPath(mediaPath),
      });
    }
    if (jobDir && pathExists(jobDir)) {
      items.push({
        label: "$(folder-opened) Открыть папку",
        description: statusBarConfig.jobDisplayName(job),
        run: () => openExternalPath(jobDir),
      });
    }
  }
  items.push({
    label: "$(debug-stop) Закрыть TypeMate",
    run: () => stopTypeMateAppFromStatusBar(),
  });
  const picked = await vscode.window.showQuickPick(items, {
    placeHolder: job
      ? `${statusBarConfig.jobDisplayName(job) || "Файл"}: действие TypeMate`
      : "TypeMate: действия",
  });
  if (picked && typeof picked.run === "function") {
    await picked.run();
  }
}

async function stopTypeMateAppFromStatusBar() {
  const stopped = await statusBarConfig.stopTypeMateApp();
  if (!stopped) {
    vscode.window.showWarningMessage("Не удалось закрыть TypeMate.");
    return false;
  }
  vscode.window.setStatusBarMessage("TypeMate закрыт.", 1800);
  statusBarConfig.clearTypeMateAppRunningCache();
  void updateTypeMateStatusBarAsync();
  return true;
}

async function launchTypeMateAppFromStatusBar() {
  const command = await statusBarConfig.findTypeMateLaunchCommand();
  if (!command) {
    vscode.window.showWarningMessage("TypeMate.exe не найден. Запустите TypeMate вручную.");
    return false;
  }
  try {
    const child = childProcess.spawn(command.file, command.args, {
      cwd: command.cwd || path.dirname(command.file),
      detached: true,
      stdio: "ignore",
      windowsHide: true,
    });
    child.unref();
    vscode.window.setStatusBarMessage("TypeMate запускается...", 1800);
    setTimeout(() => {
      statusBarConfig.clearTypeMateAppRunningCache();
      void updateTypeMateStatusBarAsync();
    }, 1200);
    return true;
  } catch (error) {
    vscode.window.showErrorMessage(`Не удалось запустить TypeMate: ${error.message || error}`);
    return false;
  }
}

async function resolveCurrentStatusJob() {
  const config = vscode.workspace.getConfiguration("typemate");
  const state = statusBarConfig.readTypeMateState();
  const vlcStatus = await statusBarConfig.readVlcStatus(config);
  return typeof statusBarConfig.resolveStatusBarDisplayJob === "function"
    ? statusBarConfig.resolveStatusBarDisplayJob(state, vlcStatus)
    : statusBarConfig.getRunningJob(state) ||
        statusBarConfig.resolveStatusBarJob(state, vlcStatus) ||
        statusBarConfig.getActiveStateJob(state);
}

function jobLogPath(job) {
  if (!job) {
    return "";
  }
  if (job.logPath) {
    return String(job.logPath);
  }
  return job.dir ? path.join(String(job.dir), "transcript.sona.log") : "";
}

async function openTextDocument(filePath, createIfMissing = false) {
  try {
    if (createIfMissing && !pathExists(filePath)) {
      fs.mkdirSync(path.dirname(filePath), { recursive: true });
      fs.writeFileSync(filePath, "", "utf8");
    }
    await vscode.window.showTextDocument(vscode.Uri.file(filePath), { preview: false });
  } catch (error) {
    vscode.window.showWarningMessage(`TypeMate: не удалось открыть файл: ${error.message}`);
  }
}

async function openExternalPath(filePath) {
  try {
    await vscode.env.openExternal(vscode.Uri.file(filePath));
  } catch (error) {
    vscode.window.showWarningMessage(`TypeMate: не удалось открыть путь: ${error.message}`);
  }
}

function pathExists(filePath) {
  try {
    return !!filePath && fs.existsSync(filePath);
  } catch {
    return false;
  }
}

function disposeTypeMateStatusBar() {
  typeMateStatusTimer = statusBarConfig.clearScheduledTimer(typeMateStatusTimer, clearInterval);
  typeMateStatusBar = null;
  typeMateWorkbenchNavStatusBar = null;
  participantNamesStatusBar = null;
  transcriptMediaStatusBar = null;
  lastStatusBarJob = null;
}

module.exports = {
  configureTypeMateStatusBar,
  registerTypeMateStatusBar,
  createStatusBarItem,
  updateTypeMateStatusBar,
  updateParticipantNamesStatusBar,
  updateWorkbenchNavStatusBar,
  showWorkbenchNavMenu,
  handleOpenCurrentJobActions,
  disposeTypeMateStatusBar,
  TYPEMATE_STATUS_BAR_PRIORITY,
  DEFAULT_WORKBENCH_NAV_MENU_ITEMS,
  resolveWorkbenchNavMenuItems,
  resolveWorkbenchNavCommandId,
  executeWorkbenchNavTarget,
  resolveTranscriptMedia,
  isTranscriptMediaOpen,
  openTextDocument,
  pathExists,
};
