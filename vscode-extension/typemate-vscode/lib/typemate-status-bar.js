const fs = require("fs");
const path = require("path");
const childProcess = require("child_process");
const vscode = require("vscode");
const { RIGHT_STATUS_PRIORITY } = require("./status-bar-order");
const { shouldScanDocument } = require("./problem-shared");
const { canExportFinishedTranscript } = require("./typemate-job-actions");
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
const WORKBENCH_NAV_ICONS = new Map([
  ["workbench.view.explorer", "$(files)"],
  ["workbench.view.search", "$(search)"],
  ["workbench.actions.view.problems", "$(warning)"],
  ["workbench.action.toggleSidebarVisibility", "$(layout-sidebar-left)"],
  ["workbench.action.showCommands", "$(chevron-right)"],
  ["workbench.action.openSettings", "$(settings-gear)"],
  ["workbench.action.openGlobalKeybindings", "$(keyboard)"],
  ["workbench.view.extensions", "$(extensions)"],
  ["workbench.profiles.actions.manageProfiles", "$(account)"],
]);
const TYPEMATE_STATUS_BAR_PRIORITY = 99999;
const WORKBENCH_NAV_STATUS_BAR_PRIORITY = 100000;
const WORKBENCH_NAV_STATUS_BAR_TEXT = "$(menu)";
const WORKBENCH_NAV_STATUS_BAR_TOOLTIP = "Разделы и команды VS Code";

let statusBarConfig = {
  clearScheduledTimer: () => null,
  registerProblemStatusBars: () => {},
  updateProblemStatusBars: () => {},
  shouldHideTypeMateAuxiliaryStatus: () => false,
  showDictionaryMenu: () => {},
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
let statusBarRevision = 0;
let displayedJobAction = null;

function configureTypeMateStatusBar(config = {}) {
  statusBarConfig = { ...statusBarConfig, ...config };
}

function createStatusBarItem(context, options) {
  const item = vscode.window.createStatusBarItem(options.id, options.alignment, options.priority);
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
    id: "typemate.workbenchNavigation",
    alignment: vscode.StatusBarAlignment.Left,
    priority: WORKBENCH_NAV_STATUS_BAR_PRIORITY,
    name: "TypeMate · Навигация VS Code",
    command: "typemate.showWorkbenchNavMenu",
  });
  typeMateWorkbenchNavStatusBar.accessibilityInformation = {
    role: "button",
    label: WORKBENCH_NAV_STATUS_BAR_TOOLTIP,
  };
  typeMateStatusBar = createStatusBarItem(context, {
    id: "typemate.connection",
    alignment: vscode.StatusBarAlignment.Left,
    priority: TYPEMATE_STATUS_BAR_PRIORITY,
    name: "TypeMate",
    command: "typemate.openCurrentJobActions",
  });
  participantNamesStatusBar = createStatusBarItem(context, {
    id: "typemate.participantNames",
    alignment: vscode.StatusBarAlignment.Left,
    priority: statusBarConfig.participantStatusBarPriority,
    name: "TypeMate · Имена участников",
    command: "typemate.showParticipantNamesActions",
  });
  const dictionary = createStatusBarItem(context, {
    id: "typemate.dictionary",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.dictionary,
    name: "Словарь и автозамены",
    command: "typemate.showDictionaryMenu",
  });
  dictionary.accessibilityInformation = { label: "Открыть словарь и автозамены", role: "button" };
  showStatusBarItem(dictionary, {
    text: "$(book)",
    tooltip: "Словарь и автозамены · найти, исправить или удалить",
  });
  transcriptMediaStatusBar = createStatusBarItem(context, {
    id: "typemate.transcriptMedia",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.transcriptMedia,
    name: "Открыть запись в VLC",
    command: "typemate.openTranscriptMediaInVlc",
  });
  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor(() => {
      transcriptMediaStatusBar?.hide();
      void updateTranscriptMediaStatus();
    }),
    vscode.commands.registerCommand("typemate.showDictionaryMenu", statusBarConfig.showDictionaryMenu),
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
    const icon = WORKBENCH_NAV_ICONS.get(resolveWorkbenchNavCommandId(item.target));
    const label = icon && !item.label.startsWith("$(") ? `${icon} ${item.label}` : item.label;
    rows.push({ label, description: item.tooltip, target: item.target });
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
  const summary = entries.length ? `Назначено имён — ${entries.length}` : "Стандартные имена";
  participantNamesStatusBar.accessibilityInformation = {
    label: `Имена участников. ${summary}. Открыть меню.`,
    role: "button",
  };
  showStatusBarItem(participantNamesStatusBar, {
    text: entries.length ? `$(organization) ${entries.length}` : "$(organization)",
    tooltip: [
      "Имена участников · открыть меню",
      ...(entries.length ? entries.map((entry) => `${entry.key}: ${entry.name}`) : [summary]),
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
  const action = otherMediaOpen ? "Открыть связанную запись в VLC" : "Открыть запись в VLC";
  const detail = target.paths.length === 1 ? path.basename(target.paths[0]) : "Выбрать запись для открытой расшифровки";
  transcriptMediaStatusBar.accessibilityInformation = { label: action, role: "button" };
  showStatusBarItem(transcriptMediaStatusBar, {
    text: otherMediaOpen ? "$(link) Запись в VLC" : "$(play) VLC",
    tooltip: action + "\n" + detail,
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
    await launchTypeMateProcess(command, [...args, path.normalize(mediaPath)]);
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
  const revision = ++statusBarRevision;
  const appRunning = await statusBarConfig.isTypeMateAppRunning();
  if (revision !== statusBarRevision) return;
  const vlcStatus = appRunning
    ? await statusBarConfig.readVlcStatus(vscode.workspace.getConfiguration("typemate"))
    : null;
  if (revision !== statusBarRevision) return;
  const state = statusBarConfig.readTypeMateState();
  const backgroundJobs = updateBackgroundTasksStatusBar(state, appRunning);
  const job = appRunning ? resolveDisplayJob(state, vlcStatus) : null;
  const primary = job && statusBarConfig.resolveStatusBarPrimaryJobAction(job);
  displayedJobAction = primary ? { jobId: job.id, action: primary.action } : null;
  typeMateStatusBar.accessibilityInformation = primary
    ? { label: `TypeMate. ${primary.label}. ${statusBarConfig.jobDisplayName(job)}`, role: "button" }
    : undefined;
  if (!job) {
    showTypeMateAppStatus(appRunning);
    return;
  }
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
  const tooltip = statusBarConfig.statusBarTooltip(job, { hasSubtitle, autocompleteReady });
  if (backgroundJobs.has(job.id) || (autocompleteReady && !polishPaused && !polishing)) {
    showTypeMateAppStatus(true, tooltip);
    return;
  }
  typeMateStatusBar.tooltip = tooltip;
  typeMateStatusBar.backgroundColor = undefined;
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
  showTypeMateAppStatus(true, tooltip);
}

function showTypeMateAppStatus(isRunning, tooltip) {
  if (!typeMateStatusBar) {
    return;
  }
  typeMateStatusBar.text = statusBarConfig.formatTypeMateAppStatusText(isRunning, displayedJobAction?.action);
  typeMateStatusBar.tooltip = tooltip ?? statusBarConfig.formatTypeMateAppStatusTooltip(isRunning);
  typeMateStatusBar.color = new vscode.ThemeColor(isRunning ? "charts.green" : "charts.red");
  typeMateStatusBar.backgroundColor = undefined;
  typeMateStatusBar.show();
}

async function handleOpenCurrentJobActions() {
  const displayed = displayedJobAction;
  const appRunning =
    statusBarConfig.getCachedTypeMateAppRunning() === true || (await statusBarConfig.isTypeMateAppRunning());
  if (!appRunning) {
    await launchTypeMateAppFromStatusBar();
    return;
  }
  const vlcStatus = await statusBarConfig.readVlcStatus(vscode.workspace.getConfiguration("typemate"));
  const job = resolveDisplayJob(statusBarConfig.readTypeMateState(), vlcStatus);
  const primary = job && statusBarConfig.resolveStatusBarPrimaryJobAction(job);
  if (primary && job.id) {
    // A click on Pause must never resume a task or stop another recording.
    if (displayed?.jobId !== job.id || displayed.action !== primary.action) {
      vscode.window.setStatusBarMessage("TypeMate: задача изменилась. Проверьте действие в строке состояния.", 2500);
      void updateTypeMateStatusBarAsync();
      return;
    }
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
  const document = vscode.window.activeTextEditor?.document;
  const separator = vscode.QuickPickItemKind.Separator;
  if (shouldScanDocument(document)) {
    items.push({
      label: "$(checklist) Вычитка текста…",
      description: "Замечания и пропуски",
      run: () => vscode.commands.executeCommand("typemate.showProblemStatusMenu"),
    });
  }
  if (canExportFinishedTranscript(document)) {
    items.push({
      label: "$(tasklist) Проверка перед сдачей…",
      run: () => vscode.commands.executeCommand("typemate.showTranscriptPreflight"),
    });
  }
  if (job) {
    const files = [];
    const subtitlePath = String(job.subtitlePath || "");
    const logPath = jobLogPath(job);
    const mediaPath = String(job.mediaPath || "");
    const jobDir = String(job.dir || "");
    if (subtitlePath && pathExists(subtitlePath)) {
      files.push({
        label: "$(file-text) Открыть субтитры SRT",
        run: () => openTextDocument(subtitlePath),
      });
    }
    if (pathExists(logPath)) {
      files.push({
        label: "$(output) Открыть журнал распознавания",
        run: () => openTextDocument(logPath),
      });
    }
    if (mediaPath && pathExists(mediaPath)) {
      files.push({
        label: "$(play-circle) Открыть запись",
        description: statusBarConfig.fileNameFromPath(mediaPath),
        run: () => openExternalPath(mediaPath),
      });
    }
    if (jobDir && pathExists(jobDir)) {
      files.push({
        label: "$(folder-opened) Открыть папку",
        description: statusBarConfig.jobDisplayName(job),
        run: () => openExternalPath(jobDir),
      });
    }
    if (files.length) {
      items.push({ label: statusBarConfig.jobDisplayName(job) || "Запись", kind: separator }, ...files);
    }
  }
  items.push({ label: "Программа", kind: separator });
  items.push({
    label: "$(settings-gear) Настройки расширения",
    run: () => vscode.commands.executeCommand("workbench.action.openSettings", "@ext:typemate.typemate-vscode"),
  });
  items.push({
    label: "$(close) Закрыть TypeMate",
    run: () => stopTypeMateAppFromStatusBar(),
  });
  const picked = await vscode.window.showQuickPick(items, {
    title: "TypeMate",
    placeHolder: "Выберите действие",
    matchOnDescription: true,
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

function launchTypeMateProcess(command, args) {
  return new Promise((resolve, reject) => {
    const child = childProcess.spawn(command.file, args, {
      cwd: command.cwd || path.dirname(command.file), detached: true, stdio: "ignore", windowsHide: true,
    });
    child.once("error", reject);
    child.once("spawn", () => {
      child.unref();
      resolve();
    });
  });
}

async function launchTypeMateAppFromStatusBar() {
  const command = await statusBarConfig.findTypeMateLaunchCommand();
  if (!command) {
    vscode.window.showWarningMessage("TypeMate.exe не найден. Запустите TypeMate вручную.");
    return false;
  }
  try {
    await launchTypeMateProcess(command, command.args);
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

function resolveDisplayJob(state, vlcStatus) {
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

async function openTextDocument(filePath) {
  try {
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
  statusBarRevision++;
  transcriptMediaStatusRevision++;
  displayedJobAction = null;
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
