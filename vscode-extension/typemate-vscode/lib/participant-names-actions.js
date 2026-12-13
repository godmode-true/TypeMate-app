const fs = require("fs");
const os = require("os");
const path = require("path");
const vscode = require("vscode");
const {
  DEFAULT_NAMES,
  assignedParticipantSlots,
  normalizeParticipantNames,
  participantNameStatusEntries,
} = require("./participant-names");
const { normalizeWord } = require("./text-normalize");

const PARTICIPANT_NAMES_REFRESH_POLL_INTERVAL_MS = 500;
const PARTICIPANT_NAMES_LOCK_STALE_MS = 10_000;
const PARTICIPANT_NAMES_LOCK_RETRY_COUNT = 8;
const PARTICIPANT_NAMES_LOCK_RETRY_BASE_MS = 15;

let participantNamesTempSequence = 0;

let actionsConfig = {
  clearScheduledTimer: (timer, clearFunction = clearInterval) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  updateParticipantNamesStatusBar: () => {},
  onParticipantNamesChanged: () => {},
  openTextDocument: async () => {},
  pathExists: () => false,
  getDefaultNamesPath: () => "",
  expandPath: (value) => String(value || ""),
};

let cachedNames = null;
let cachedNamesPath = "";
let cachedNamesMtimeMs = -1;
let cachedNamesSize = -1;
let participantNamesRefreshTimer = null;
let lastParticipantNamesStamp = "";

function configureParticipantNamesActions(config = {}) {
  actionsConfig = { ...actionsConfig, ...config };
}

function clearParticipantNamesCache() {
  cachedNames = null;
  cachedNamesPath = "";
  cachedNamesMtimeMs = -1;
  cachedNamesSize = -1;
}

function getNamesPath() {
  const configuredPath = vscode.workspace.getConfiguration("typemate").get("namesPath", "").trim();
  return configuredPath ? actionsConfig.expandPath(configuredPath) : actionsConfig.getDefaultNamesPath();
}

function participantNamesStamp() {
  const namesPath = getNamesPath();
  try {
    const stat = fs.statSync(namesPath);
    return `${namesPath}:${stat.mtimeMs}:${stat.size}`;
  } catch {
    return `${namesPath}:missing`;
  }
}

function readParticipantNames() {
  const namesPath = getNamesPath();
  try {
    const stat = fs.statSync(namesPath);
    if (
      cachedNames &&
      cachedNamesPath === namesPath &&
      cachedNamesMtimeMs === stat.mtimeMs &&
      cachedNamesSize === stat.size
    ) {
      return cachedNames;
    }
    cachedNames = readParticipantNamesFromDisk(namesPath);
    cachedNamesPath = namesPath;
    cachedNamesMtimeMs = stat.mtimeMs;
    cachedNamesSize = stat.size;
    return cachedNames;
  } catch {
    cachedNames = readParticipantNamesFromDisk(namesPath);
    cachedNamesPath = namesPath;
    cachedNamesMtimeMs = -1;
    cachedNamesSize = -1;
    return cachedNames;
  }
}

function ensureParticipantNamesFile() {
  const namesPath = getNamesPath();
  fs.mkdirSync(path.dirname(namesPath), { recursive: true });
  if (!fs.existsSync(namesPath)) {
    const lock = acquireParticipantNamesLock(namesPath);
    try {
      if (!fs.existsSync(namesPath)) {
        const backupContent = readUsableParticipantNamesText(`${namesPath}.bak`);
        writeParticipantNamesAtomic(namesPath, backupContent || DEFAULT_NAMES.join(os.EOL), false);
      }
    } finally {
      releaseParticipantNamesLock(lock);
    }
  }
  return namesPath;
}

function refreshParticipantNames(reason = "external") {
  clearParticipantNamesCache();
  const names = readParticipantNames();
  lastParticipantNamesStamp = participantNamesStamp();
  actionsConfig.updateParticipantNamesStatusBar();
  try {
    actionsConfig.onParticipantNamesChanged(names, reason);
  } catch (error) {
    console.warn("TypeMate: failed to refresh participant-name dependants", error);
  }
  return names;
}

function readParticipantNamesText(filePath) {
  try {
    return fs.readFileSync(filePath, "utf8").replace(/^\uFEFF/u, "");
  } catch {
    return "";
  }
}

function isUsableParticipantNamesText(content) {
  return (
    typeof content === "string" &&
    content.trim() !== "" &&
    content.split(/\r?\n/u).length >= DEFAULT_NAMES.length
  );
}

function readUsableParticipantNamesText(filePath) {
  const content = readParticipantNamesText(filePath);
  return isUsableParticipantNamesText(content) ? content : "";
}

function readParticipantNamesContentFromDisk(namesPath) {
  const primaryContent = readParticipantNamesText(namesPath);
  const backupContent = isUsableParticipantNamesText(primaryContent)
    ? ""
    : readUsableParticipantNamesText(`${namesPath}.bak`);
  return backupContent || primaryContent;
}

function readParticipantNamesFromDisk(namesPath) {
  const content = readParticipantNamesContentFromDisk(namesPath);
  if (!content.trim()) {
    return DEFAULT_NAMES.slice();
  }
  const lines = content.split(/\r?\n/u).map((line) => line.trim());
  return normalizeParticipantNames(lines);
}

function readParticipantNamesStorageFromDisk(namesPath) {
  const content = readParticipantNamesContentFromDisk(namesPath);
  if (!content.trim()) {
    return DEFAULT_NAMES.slice();
  }
  return normalizeParticipantNamesForStorage(content.split(/\r?\n/u).map((line) => line.trim()));
}

function sleepParticipantNamesLock(milliseconds) {
  if (milliseconds <= 0) {
    return;
  }
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, milliseconds);
}

function removeStaleParticipantNamesLock(lockPath) {
  try {
    const ageMs = Date.now() - fs.statSync(lockPath).mtimeMs;
    if (ageMs < PARTICIPANT_NAMES_LOCK_STALE_MS) {
      return false;
    }
    fs.unlinkSync(lockPath);
    return true;
  } catch (error) {
    return error && error.code === "ENOENT";
  }
}

function acquireParticipantNamesLock(namesPath) {
  const lockPath = `${namesPath}.lock`;
  fs.mkdirSync(path.dirname(namesPath), { recursive: true });

  for (let attempt = 0; attempt < PARTICIPANT_NAMES_LOCK_RETRY_COUNT; attempt += 1) {
    try {
      const descriptor = fs.openSync(lockPath, "wx", 0o600);
      try {
        fs.writeFileSync(descriptor, `${process.pid}\n${Date.now()}\n`, "utf8");
        return { descriptor, lockPath };
      } catch (error) {
        try {
          fs.closeSync(descriptor);
        } finally {
          try {
            fs.unlinkSync(lockPath);
          } catch {
            // The metadata write error remains the actionable failure.
          }
        }
        throw error;
      }
    } catch (error) {
      if (!error || error.code !== "EEXIST") {
        throw error;
      }
      if (removeStaleParticipantNamesLock(lockPath)) {
        continue;
      }
      if (attempt + 1 < PARTICIPANT_NAMES_LOCK_RETRY_COUNT) {
        sleepParticipantNamesLock(Math.min(75, PARTICIPANT_NAMES_LOCK_RETRY_BASE_MS * (attempt + 1)));
      }
    }
  }

  throw new Error("Файл имён занят другим процессом. Повторите действие.");
}

function releaseParticipantNamesLock(lock) {
  if (!lock) {
    return;
  }
  try {
    fs.closeSync(lock.descriptor);
  } finally {
    try {
      fs.unlinkSync(lock.lockPath);
    } catch (error) {
      if (!error || error.code !== "ENOENT") {
        console.warn("TypeMate: failed to release participant names lock", error);
      }
    }
  }
}

function nextParticipantNamesTempPath(namesPath) {
  participantNamesTempSequence += 1;
  return `${namesPath}.tmp.${process.pid}.${Date.now()}.${participantNamesTempSequence}`;
}

function writeParticipantNamesAtomic(namesPath, content, createBackup = true) {
  const tempPath = nextParticipantNamesTempPath(namesPath);
  let descriptor = null;
  try {
    if (createBackup && readUsableParticipantNamesText(namesPath)) {
      fs.copyFileSync(namesPath, `${namesPath}.bak`);
    }
    descriptor = fs.openSync(tempPath, "wx", 0o600);
    fs.writeFileSync(descriptor, content, "utf8");
    fs.fsyncSync(descriptor);
    fs.closeSync(descriptor);
    descriptor = null;
    fs.renameSync(tempPath, namesPath);
  } finally {
    if (descriptor !== null) {
      try {
        fs.closeSync(descriptor);
      } catch {
        // The original write error is more useful than a cleanup error.
      }
    }
    try {
      fs.unlinkSync(tempPath);
    } catch (error) {
      if (!error || error.code !== "ENOENT") {
        console.warn("TypeMate: failed to remove participant names temp file", error);
      }
    }
  }
}

function normalizeParticipantNamesForStorage(names) {
  const rawNames = Array.isArray(names) ? names : [];
  const normalized = normalizeParticipantNames(rawNames);
  const participants = normalized.slice(0, DEFAULT_NAMES.length);
  const result = participants.slice();
  const dictionarySeen = new Set();
  const dictionaryCandidates = [
    ...rawNames.slice(DEFAULT_NAMES.length),
    ...assignedParticipantSlots(participants),
  ];

  for (const candidate of dictionaryCandidates) {
    const name = String(candidate || "").trim();
    const key = normalizeWord(name);
    if (!name || !key || dictionarySeen.has(key)) {
      continue;
    }
    dictionarySeen.add(key);
    result.push(name);
  }
  return result;
}

function sameParticipantNames(left, right) {
  return left.length === right.length && left.every((name, index) => name === right[index]);
}

function assignmentPayload(assignments, source) {
  return [...assignments, ...(source ? ["source=" + source] : [])].join(os.EOL);
}

function participantDocumentPath(document, namesPath) {
  const uri = document?.uri;
  if (uri?.scheme !== "file" || !/\.txt$/iu.test(uri.fsPath) || path.relative(namesPath, uri.fsPath) === "") {
    return "";
  }
  return uri.fsPath;
}

function mutateParticipantNames(mutator, reason = "write") {
  const namesPath = getNamesPath();
  fs.mkdirSync(path.dirname(namesPath), { recursive: true });
  const lock = acquireParticipantNamesLock(namesPath);
  let mutation;
  try {
    const primaryWasUsable = isUsableParticipantNamesText(readParticipantNamesText(namesPath));
    const latestNames = readParticipantNamesStorageFromDisk(namesPath);
    mutation = mutator(latestNames) || {};
    const nextNames = normalizeParticipantNamesForStorage(mutation.names || latestNames);
    mutation.names = nextNames;
    mutation.changed = !primaryWasUsable || !sameParticipantNames(latestNames, nextNames);
    mutation.path = namesPath;
    if (mutation.changed) {
      const previousAssignments = latestNames.slice(0, DEFAULT_NAMES.length);
      const nextAssignments = nextNames.slice(0, DEFAULT_NAMES.length);
      const contextPath = namesPath + ".context";
      let previousContext = "";
      let contextWritten = false;
      if (!sameParticipantNames(previousAssignments, nextAssignments)) {
        previousContext = readParticipantNamesText(contextPath);
        const lines = previousContext.split(/\r?\n/u);
        const previousSource = lines.length === DEFAULT_NAMES.length + 1 &&
          sameParticipantNames(lines.slice(0, DEFAULT_NAMES.length), previousAssignments)
          ? lines[DEFAULT_NAMES.length].match(/^source=(.+\.txt)$/iu)?.[1]
          : "";
        const historyDir = namesPath + ".history";
        fs.mkdirSync(historyDir, { recursive: true });
        const filename = [Date.now(), process.pid, ++participantNamesTempSequence].join("-") + ".txt";
        writeParticipantNamesAtomic(path.join(historyDir, filename), assignmentPayload(previousAssignments, previousSource), false);
        const nextSource = !sameParticipantNames(nextAssignments, DEFAULT_NAMES)
          ? participantDocumentPath(vscode.window.activeTextEditor?.document, namesPath)
          : "";
        if (nextSource || previousContext) {
          writeParticipantNamesAtomic(contextPath, assignmentPayload(nextAssignments, nextSource), false);
          contextWritten = true;
        }
      }
      try {
        writeParticipantNamesAtomic(namesPath, nextNames.join(os.EOL));
      } catch (error) {
        if (contextWritten && previousContext) {
          try {
            writeParticipantNamesAtomic(contextPath, previousContext, false);
          } catch (restoreError) {
            console.warn("TypeMate: could not restore participant history context", restoreError);
          }
        }
        throw error;
      }
    }
  } finally {
    releaseParticipantNamesLock(lock);
  }
  refreshParticipantNames(reason);
  return mutation;
}

function resetParticipantNamesIfUnchanged(expectedNames, expectedPath) {
  return restoreParticipantNamesIfUnchanged(DEFAULT_NAMES, expectedNames, expectedPath, "reset");
}

function restoreParticipantNamesIfUnchanged(restoredNames, expectedNames, expectedPath, reason = "restore") {
  if (expectedPath !== getNamesPath()) {
    return false;
  }
  const result = mutateParticipantNames((latestNames) => {
    const assignments = latestNames.slice(0, DEFAULT_NAMES.length);
    if (!sameParticipantNames(expectedNames, assignments)) {
      return {};
    }
    return {
      names: [...restoredNames.slice(0, DEFAULT_NAMES.length), ...latestNames.slice(DEFAULT_NAMES.length)],
      restored: true,
    };
  }, reason);
  return !!result.restored && result.changed;
}

function normalizeParticipantDictionaryName(value) {
  const name = String(value || "").normalize("NFC")
    .replace(/[\p{Pd}−]/gu, "-")
    .replace(/\s+/gu, " ")
    .replace(/[^\p{L}\p{M}\p{Nd} -]/gu, "")
    .trim();
  return /[\p{L}\p{Nd}]/u.test(name) ? name : "";
}

function addParticipantName(value) {
  const rawName = normalizeParticipantDictionaryName(value);
  if (!rawName) {
    return { ok: false, name: "", added: false, path: getNamesPath(), message: "Не удалось определить имя." };
  }

  try {
    const key = normalizeWord(rawName);
    const { added, path: namesPath } = mutateParticipantNames((latest) => {
      const known = latest.some((name) => normalizeWord(name) === key);
      return { names: known ? latest : [...latest, rawName], added: !known };
    });
    return {
      ok: true,
      name: rawName,
      added,
      path: namesPath,
      message: added ? "Имя добавлено в словарь." : "Имя уже есть в словаре.",
    };
  } catch (error) {
    return {
      ok: false,
      name: rawName,
      added: false,
      path: getNamesPath(),
      message: `Не удалось добавить имя: ${error.message}`,
    };
  }
}

function reloadParticipantNames() {
  refreshParticipantNames("reload");
  vscode.window.setStatusBarMessage("Назначения и словарь обновлены из файла имён.", 2200);
}

function disposeParticipantNamesRefreshWatcher() {
  participantNamesRefreshTimer = actionsConfig.clearScheduledTimer(participantNamesRefreshTimer, clearInterval);
  lastParticipantNamesStamp = "";
}

function processParticipantNamesRefresh() {
  const stamp = participantNamesStamp();
  if (stamp === lastParticipantNamesStamp) {
    return false;
  }
  lastParticipantNamesStamp = stamp;
  refreshParticipantNames("file");
  return true;
}

function startParticipantNamesRefreshWatcher(context) {
  lastParticipantNamesStamp = participantNamesStamp();
  participantNamesRefreshTimer = setInterval(() => {
    processParticipantNamesRefresh();
  }, PARTICIPANT_NAMES_REFRESH_POLL_INTERVAL_MS);
  context.subscriptions.push({
    dispose() {
      disposeParticipantNamesRefreshWatcher();
    },
  });
}

async function handleParticipantNamesActions() {
  const items = [
    { label: "$(arrow-circle-down) Импорт участников из TXT…", run: importParticipantNames },
    { label: "$(arrow-circle-up) Экспорт участников в TXT…", run: exportParticipantNames },
    { label: "", kind: vscode.QuickPickItemKind.Separator },
    {
      label: "$(discard) Сбросить назначения…",
      description: "Прежние имена останутся в истории",
      run: resetParticipantNames,
    },
  ];
  const picked = await vscode.window.showQuickPick(items, {
    title: "Участники",
    placeHolder: "Найти действие",
    matchOnDescription: true,
  });
  if (picked && typeof picked.run === "function") {
    await picked.run();
  }
}

async function openParticipantNamesFile() {
  const namesPath = ensureParticipantNamesFile();
  await actionsConfig.openTextDocument(namesPath);
}

function parseParticipantAssignments(content) {
  // Older exports include dictionary entries after the last participant key.
  const rows = content.replace(/^\uFEFF/u, "").split(/\r\n?|\n/u, DEFAULT_NAMES.length);
  const slots = rows.map((row, index) => {
    const name = row.trim().replace(/[:：]+$/u, "").trim();
    if (/[:：\u0000\uFFFD]/u.test(name)) {
      throw new Error(`Проверьте строку ${index + 1}. В каждой строке должно быть только имя участника.`);
    }
    return name;
  });
  return normalizeParticipantNames(assignedParticipantSlots(slots));
}

async function importParticipantNames() {
  const selected = await vscode.window.showOpenDialog({
    canSelectFiles: true,
    canSelectFolders: false,
    canSelectMany: false,
    filters: { "Текстовый файл": ["txt"] },
    title: "Импорт участников из TXT",
  });
  if (!selected?.[0]) {
    return;
  }
  try {
    const slots = parseParticipantAssignments(fs.readFileSync(selected[0].fsPath, "utf8"));
    const entries = participantNameStatusEntries(slots);
    if (!entries.length) {
      vscode.window.showWarningMessage("В файле нет назначенных участников. Текущие имена сохранены.");
      return;
    }
    const namesPath = getNamesPath();
    const current = readParticipantNamesFromDisk(namesPath).slice(0, DEFAULT_NAMES.length);
    if (sameParticipantNames(current, slots)) {
      vscode.window.setStatusBarMessage("Эти имена уже назначены.", 2200);
      return;
    }
    const preview = entries.map(({ key, name }) => `${key}: ${name}`).join("\n");
    const accepted = await vscode.window.showWarningMessage(
      "Заменить текущие назначения участников?",
      {
        modal: true,
        detail: `${preview}\n\nДля остальных клавиш вернутся стандартные имена. Прежние назначения сохранятся в истории. Новые имена попадут в личный словарь.`,
      },
      "Импортировать",
    );
    if (accepted !== "Импортировать") {
      return;
    }
    if (!restoreParticipantNamesIfUnchanged(slots, current, namesPath, "import")) {
      vscode.window.showWarningMessage("Назначения изменились. Проверьте их и повторите импорт.");
      return;
    }
    vscode.window.setStatusBarMessage("Имена участников импортированы.", 2200);
  } catch (error) {
    vscode.window.showWarningMessage(`Не удалось импортировать участников. ${error.message}`);
  }
}

function formatAssignedParticipantNames(names) {
  return assignedParticipantSlots(names).join(os.EOL).trimEnd();
}

function isParticipantStoragePath(namesPath, targetPath) {
  const relative = path.relative(path.dirname(namesPath), targetPath);
  const file = path.basename(namesPath);
  const key = process.platform === "win32" ? relative.toLowerCase() : relative;
  const base = process.platform === "win32" ? file.toLowerCase() : file;
  return [base, base + ".bak", base + ".lock", base + ".context"].includes(key)
    || key.startsWith(base + ".history" + path.sep);
}

async function exportParticipantNames() {
  const namesPath = getNamesPath();
  const assigned = formatAssignedParticipantNames(readParticipantNamesFromDisk(namesPath));
  if (!assigned) {
    vscode.window.showInformationMessage("Для экспорта назначьте хотя бы одно имя участника.");
    return;
  }
  const documentUri = vscode.window.activeTextEditor?.document.uri;
  const recordingName = documentUri?.scheme === "file" ? path.parse(documentUri.fsPath).name : "";
  const filename = `${recordingName || "TypeMate"}_names.txt`;
  const desktop = path.join(os.homedir(), "Desktop");
  const defaultDir = actionsConfig.pathExists(desktop) ? desktop : os.homedir();
  const target = await vscode.window.showSaveDialog({
    defaultUri: vscode.Uri.file(path.join(defaultDir, filename)),
    filters: { "Текстовый файл": ["txt"] },
    title: "Экспорт участников в TXT",
  });
  if (!target) {
    return;
  }
  try {
    if (isParticipantStoragePath(namesPath, target.fsPath)
        || (documentUri?.scheme === "file" && path.relative(documentUri.fsPath, target.fsPath) === "")) {
      vscode.window.showWarningMessage("Выберите отдельный файл для экспорта участников.");
      return;
    }
    writeParticipantNamesAtomic(target.fsPath, assigned + os.EOL, false);
    vscode.window.setStatusBarMessage("Назначенные имена сохранены в TXT.", 2200);
  } catch (error) {
    vscode.window.showWarningMessage(`Не удалось сохранить имена в TXT. ${error.message}`);
  }
}

async function resetParticipantNames() {
  const namesPath = getNamesPath();
  const assignments = readParticipantNames().slice(0, DEFAULT_NAMES.length);
  if (sameParticipantNames(assignments, DEFAULT_NAMES)) {
    vscode.window.setStatusBarMessage("Уже используются стандартные имена.", 2200);
    return;
  }
  const accepted = await vscode.window.showWarningMessage(
    "Вернуть стандартные имена участников?",
    { modal: true, detail: "Текущие назначения сохранятся в истории." },
    "Сбросить",
  );
  if (accepted !== "Сбросить") {
    return;
  }
  try {
    if (resetParticipantNamesIfUnchanged(assignments, namesPath)) {
      vscode.window.setStatusBarMessage("Стандартные имена восстановлены. Прежние назначения в истории.", 2500);
    }
  } catch (error) {
    vscode.window.showWarningMessage(`Не удалось сбросить назначения. ${error.message}`);
  }
}

module.exports = {
  PARTICIPANT_NAMES_REFRESH_POLL_INTERVAL_MS,
  PARTICIPANT_NAMES_LOCK_STALE_MS,
  configureParticipantNamesActions,
  clearParticipantNamesCache,
  getNamesPath,
  readParticipantNames,
  ensureParticipantNamesFile,
  refreshParticipantNames,
  readParticipantNamesFromDisk,
  readParticipantNamesStorageFromDisk,
  acquireParticipantNamesLock,
  releaseParticipantNamesLock,
  writeParticipantNamesAtomic,
  normalizeParticipantNamesForStorage,
  mutateParticipantNames,
  resetParticipantNamesIfUnchanged,
  restoreParticipantNamesIfUnchanged,
  addParticipantName,
  reloadParticipantNames,
  disposeParticipantNamesRefreshWatcher,
  startParticipantNamesRefreshWatcher,
  processParticipantNamesRefresh,
  handleParticipantNamesActions,
  openParticipantNamesFile,
  importParticipantNames,
  exportParticipantNames,
  formatAssignedParticipantNames,
  resetParticipantNames,
};
