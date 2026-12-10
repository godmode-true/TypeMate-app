const fs = require("fs");
const os = require("os");
const path = require("path");
const vscode = require("vscode");
const {
  DEFAULT_NAMES,
  normalizeParticipantNames,
  normalizeParticipantNamesText,
} = require("./participant-names");
const { normalizeWord } = require("./text-normalize");
const { collectNewParticipantNames } = require("./local-text-problems");
const { readSpeakerLabelExceptionKeySet } = require("./speaker-label-exceptions");
const { pluralRu, shouldScanDocument } = require("./problem-shared");

const ADD_PARTICIPANT_NAMES_LABEL = "Добавить имена из открытой расшифровки…";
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
  fileNameFromPath: (value) => String(value || ""),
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

function customParticipantNames(names) {
  return DEFAULT_NAMES.flatMap((defaultName, index) => {
    const name = String(names[index] || "").trim();
    return name && normalizeWord(name) !== normalizeWord(defaultName) ? [name] : [];
  });
}

function normalizeParticipantNamesForStorage(names) {
  const rawNames = Array.isArray(names) ? names : [];
  const normalized = normalizeParticipantNames(rawNames);
  const participants = normalized.slice(0, DEFAULT_NAMES.length);
  const result = participants.slice();
  const dictionarySeen = new Set();
  const dictionaryCandidates = [
    ...rawNames.slice(DEFAULT_NAMES.length),
    ...customParticipantNames(participants),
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

function mergeParticipantNamesForWrite(incomingNames, latestNames, additionalDictionaryNames = []) {
  const incoming = normalizeParticipantNamesForStorage(incomingNames);
  const latest = normalizeParticipantNamesForStorage(latestNames);
  const result = incoming.slice(0, DEFAULT_NAMES.length);
  const dictionarySeen = new Set();
  const dictionaryCandidates = [
    ...latest.slice(DEFAULT_NAMES.length),
    ...incoming.slice(DEFAULT_NAMES.length),
    ...additionalDictionaryNames,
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

function participantNamesFromText(content) {
  return normalizeParticipantNamesText(content)
    .split(/\r?\n/u)
    .map((line) => line.trim());
}

function writeParticipantNames(content) {
  const incomingNames = participantNamesFromText(content);
  return mutateParticipantNames((latestNames) => ({
    names: mergeParticipantNamesForWrite(incomingNames, latestNames),
  }));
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
    return { names: mergeParticipantNamesForWrite(restoredNames, latestNames), restored: true };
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

function addParticipantNames(names) {
  return mutateParticipantNames((latestNames) => {
    const known = new Set(latestNames.map(normalizeWord));
    const added = [];
    for (const value of names) {
      const name = normalizeParticipantDictionaryName(value);
      const key = normalizeWord(name);
      if (key && !known.has(key)) {
        known.add(key);
        added.push(name);
      }
    }
    return { names: mergeParticipantNamesForWrite(latestNames, latestNames, added), added };
  });
}

function addParticipantName(value) {
  const rawName = normalizeParticipantDictionaryName(value);
  if (!rawName) {
    return { ok: false, name: "", added: false, path: getNamesPath(), message: "Не удалось определить имя." };
  }

  try {
    const mutation = addParticipantNames([rawName]);
    const added = mutation.added.length > 0;
    return {
      ok: true,
      name: rawName,
      added,
      path: mutation.path,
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

async function addParticipantNamesFromDocument() {
  const document = vscode.window.activeTextEditor?.document;
  if (!shouldScanDocument(document)) {
    vscode.window.setStatusBarMessage("Откройте расшифровку, из которой хотите добавить имена.", 2600);
    return;
  }
  const version = document.version;
  const names = collectNewParticipantNames(document, readParticipantNames(), readSpeakerLabelExceptionKeySet());
  if (!names.length) {
    vscode.window.setStatusBarMessage("В репликах нет новых имён для словаря.", 2600);
    return;
  }
  const selected = await vscode.window.showQuickPick(names.map((label) => ({ label, picked: true })), {
    title: "Имена говорящих",
    placeHolder: "Отметьте имена, которые хотите добавить в словарь",
    canPickMany: true,
  });
  if (!selected?.length) {
    return;
  }
  if (vscode.window.activeTextEditor?.document !== document || document.version !== version) {
    vscode.window.setStatusBarMessage("Расшифровка изменилась. Откройте список имён ещё раз.", 2600);
    return;
  }
  try {
    const { added } = addParticipantNames(selected.map((item) => item.label));
    vscode.window.setStatusBarMessage(added.length
      ? `В словарь добавлено ${added.length} ${pluralRu(added.length, "имя", "имени", "имён")}.`
      : "Эти имена уже есть в словаре.", 2800);
  } catch (error) {
    vscode.window.showWarningMessage("Не удалось добавить имена в словарь. " + error.message);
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
  const separator = vscode.QuickPickItemKind.Separator;
  const items = [
    { label: "Состав", kind: separator },
    {
      label: `$(person-add) ${ADD_PARTICIPANT_NAMES_LABEL}`,
      description: "Сохранит имена говорящих в словарь",
      run: addParticipantNamesFromDocument,
    },
    {
      label: "$(folder-opened) Загрузить назначения из TXT…",
      description: "Заменит назначения и пополнит словарь",
      run: () => importParticipantNames(),
    },
    { label: "Сохранение", kind: separator },
    {
      label: "$(save-as) Сохранить назначенные имена в TXT…",
      description: "Файл для повторной загрузки",
      run: () => exportParticipantNames(true),
    },
    {
      label: "$(save-as) Сохранить словарь имён в TXT…",
      description: "Назначения и все сохранённые имена",
      run: () => exportParticipantNames(),
    },
    { label: "Файл имён", kind: separator },
    {
      label: "$(file-text) Открыть файл имён",
      description: actionsConfig.fileNameFromPath(getNamesPath()),
      run: () => openParticipantNamesFile(),
    },
    {
      label: "$(refresh) Применить изменения из файла имён",
      description: "После ручного редактирования",
      run: reloadParticipantNames,
    },
    { label: "Сброс", kind: separator },
    {
      label: "🔴 Сбросить назначения…",
      description: "Вернёт стандартные имена. Прежние — в истории",
      run: () => resetParticipantNames(),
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

async function importParticipantNames() {
  const selected = await vscode.window.showOpenDialog({
    canSelectFiles: true,
    canSelectFolders: false,
    canSelectMany: false,
    filters: { "Текстовый файл": ["txt"] },
    title: "Загрузить назначения из TXT",
  });
  if (!selected || !selected[0]) {
    return;
  }
  const accepted = await vscode.window.showWarningMessage(
    "Заменить текущие назначения именами из файла?",
    { modal: true, detail: "Первые 12 строк задают назначения. Пустые позиции получат стандартные имена. Прежний словарь сохранится." },
    "Загрузить",
  );
  if (accepted !== "Загрузить") {
    return;
  }
  try {
    const content = fs.readFileSync(selected[0].fsPath, "utf8");
    if (!content.trim()) {
      vscode.window.showWarningMessage("Файл с именами пуст.");
      return;
    }
    writeParticipantNames(normalizeParticipantNamesText(content));
    vscode.window.setStatusBarMessage("Назначения загружены. Словарь имён обновлён.", 2200);
  } catch (error) {
    vscode.window.showWarningMessage(`Не удалось загрузить назначения. ${error.message}`);
  }
}

function formatAssignedParticipantNames(names) {
  return DEFAULT_NAMES.map((defaultName, index) => {
    const name = String(names[index] || "").trim();
    return normalizeWord(name) === normalizeWord(defaultName) ? "" : name;
  }).join(os.EOL).trimEnd();
}

async function exportParticipantNames(assignedOnly = false) {
  const namesPath = assignedOnly ? getNamesPath() : ensureParticipantNamesFile();
  const assigned = assignedOnly ? formatAssignedParticipantNames(readParticipantNames()) : "";
  if (assignedOnly && !assigned) {
    vscode.window.showInformationMessage("Назначьте хотя бы одно имя участника, чтобы сохранить состав в TXT.");
    return;
  }

  const documentUri = vscode.window.activeTextEditor?.document.uri;
  const recordingName = documentUri?.scheme === "file" ? path.parse(documentUri.fsPath).name : "";
  const filename = assignedOnly ? `${recordingName || "TypeMate"}_names.txt` : "typemate-participants.txt";
  const desktop = path.join(os.homedir(), "Desktop");
  const defaultDir = actionsConfig.pathExists(desktop) ? desktop : os.homedir();
  const target = await vscode.window.showSaveDialog({
    defaultUri: vscode.Uri.file(path.join(defaultDir, filename)),
    filters: { "Текстовый файл": ["txt"] },
    title: assignedOnly ? "Сохранить назначенные имена в TXT" : "Сохранить словарь имён в TXT",
  });
  if (!target) {
    return;
  }
  try {
    if (path.relative(namesPath, target.fsPath) === "") {
      vscode.window.showWarningMessage("Выберите другой файл. Этот файл используется для назначений и словаря.");
      return;
    }
    if (assignedOnly) {
      writeParticipantNamesAtomic(target.fsPath, assigned + os.EOL, false);
    } else {
      fs.copyFileSync(namesPath, target.fsPath);
    }
    vscode.window.setStatusBarMessage(assignedOnly ? "Назначенные имена сохранены." : "Словарь имён сохранён.", 2200);
  } catch (error) {
    vscode.window.showWarningMessage(`Не удалось сохранить имена в TXT. ${error.message}`);
  }
}

async function resetParticipantNames() {
  const namesPath = getNamesPath();
  const assignments = readParticipantNames().slice(0, DEFAULT_NAMES.length);
  if (sameParticipantNames(assignments, DEFAULT_NAMES)) {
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
  ADD_PARTICIPANT_NAMES_LABEL,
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
  mergeParticipantNamesForWrite,
  normalizeParticipantNamesForStorage,
  mutateParticipantNames,
  writeParticipantNames,
  resetParticipantNamesIfUnchanged,
  restoreParticipantNamesIfUnchanged,
  addParticipantName,
  addParticipantNames,
  addParticipantNamesFromDocument,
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
