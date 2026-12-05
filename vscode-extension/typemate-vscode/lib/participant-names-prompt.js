const fs = require("fs").promises;
const path = require("path");
const { createHash, randomUUID } = require("crypto");
const { setTimeout: delay } = require("timers/promises");
const vscode = require("vscode");
const { DEFAULT_NAMES } = require("./participant-names");
const { getNamesPath, readParticipantNames, resetParticipantNamesIfUnchanged, restoreParticipantNamesIfUnchanged } = require("./participant-names-actions");
const { getDefaultNamesPath, getTypeMateDataDir } = require("./typemate-paths");
const { readTypeMateState } = require("./typemate-job-actions");
const { resolveTranscriptMedia } = require("./typemate-status-bar");
const { isTypeMateAppRunning } = require("./typemate-app-lifecycle");

const RESET_LABEL = "Сбросить назначения";
const KEEP_LABEL = "Оставить назначения";
const STARTER_TEXT = /^Вступление (?:модератора|интервьюера)\.$/u;

function starterTranscriptKind(document) {
  const uri = document?.uri;
  if (document?.isDirty || uri?.scheme !== "file" || path.extname(uri.fsPath).toLowerCase() !== ".txt") {
    return "";
  }
  const firstLine = document.lineAt(0).text.trim();
  if (firstLine && !STARTER_TEXT.test(firstLine)) {
    return "";
  }
  const text = document.getText().trim();
  return STARTER_TEXT.test(text) ? "template" : text ? "" : "empty";
}

async function askInTypeMate(fileName, signal) {
  const folder = path.join(getTypeMateDataDir(), "participant-reset-prompts");
  const request = path.join(folder, randomUUID() + ".signal");
  const temporary = request + ".tmp";
  const reply = request + ".result";
  try {
    await fs.mkdir(folder, { recursive: true });
    await fs.writeFile(temporary, fileName, "utf8");
    await fs.rename(temporary, request);
    let deadline = Date.now() + 3000;
    while (!signal.aborted && Date.now() < deadline) {
      try {
        const choice = (await fs.readFile(reply, "utf8")).replace(/^\uFEFF/u, "").trim();
        if (choice === "shown") {
          deadline = Infinity;
        } else if (choice === "keep" || choice === "reset") {
          return choice;
        }
      } catch (error) {
        if (error.code !== "ENOENT") {
          throw error;
        }
      }
      await delay(120);
    }
    return null;
  } finally {
    await Promise.allSettled([fs.unlink(temporary), fs.unlink(request), fs.unlink(reply)]);
  }
}

async function askForReset(document, namesPath, signal) {
  const fileName = path.basename(document.uri.fsPath);
  if (process.platform === "win32" && namesPath === getDefaultNamesPath() && await isTypeMateAppRunning()) {
    if (signal.aborted) {
      return false;
    }
    const choice = await askInTypeMate(fileName, signal);
    if (choice !== null) {
      return choice === "reset";
    }
  }
  if (signal.aborted || vscode.window.state?.focused === false) {
    return false;
  }
  return await vscode.window.showInformationMessage(
    "Новая расшифровка «" + fileName + "». Вернуть стандартные имена участников?",
    { modal: true, detail: "Текущие назначения сохранятся в истории." },
    KEEP_LABEL,
    RESET_LABEL,
  ) === RESET_LABEL;
}

async function findPriorParticipantAssignments(namesPath, transcriptPath, signal) {
  const folder = namesPath + ".history";
  let versions;
  try {
    versions = await fs.readdir(folder);
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
    return null;
  }
  for (const id of versions.filter((name) => /^\d{13}-\d+-\d+\.txt$/u.test(name)).sort().reverse()) {
    if (signal.aborted) return null;
    let text;
    try {
      text = await fs.readFile(path.join(folder, id), "utf8");
    } catch (error) {
      if (error.code === "ENOENT") continue;
      throw error;
    }
    const lines = text.replace(/^\uFEFF/u, "").trimEnd().split(/\r?\n/u);
    const source = lines[DEFAULT_NAMES.length]?.match(/^source=(.+\.txt)$/iu)?.[1];
    if (lines.length === DEFAULT_NAMES.length + 1 && source && path.isAbsolute(source) && path.relative(source, transcriptPath) === "") {
      const slots = lines.slice(0, DEFAULT_NAMES.length);
      if (slots.every((name) => name.trim())) return { id, slots };
    }
  }
  return null;
}

function registerParticipantNamesPrompt(context) {
  const seen = new Set();
  const offeredHistory = new Set();
  let pending;

  async function consider(document, signal) {
    if (document?.uri?.scheme !== "file" || !/\.txt$/iu.test(document.uri.fsPath) || vscode.window.state?.focused === false) {
      return;
    }
    const filePath = document.uri.fsPath;
    const namesPath = getNamesPath();
    if (path.relative(namesPath, filePath) === "") return;
    const saved = await findPriorParticipantAssignments(namesPath, filePath, signal);
    if (signal.aborted) return;
    if (saved) {
      const assignments = readParticipantNames().slice(0, DEFAULT_NAMES.length);
      const offerKey = `${filePath}\n${saved.id}`;
      if (!offeredHistory.has(offerKey) && saved.slots.some((name, index) => name !== assignments[index])) {
        offeredHistory.add(offerKey);
        const restore = "Восстановить назначения";
        const choice = await vscode.window.showInformationMessage(`Для файла «${path.basename(filePath)}» есть сохранённые назначения.`, restore);
        if (choice === restore && !signal.aborted && vscode.window.activeTextEditor?.document === document &&
            restoreParticipantNamesIfUnchanged(saved.slots, assignments, namesPath)) {
          vscode.window.setStatusBarMessage("Назначения для этого TXT восстановлены.", 2800);
        }
      }
      return;
    }
    const kind = starterTranscriptKind(document);
    if (!kind) return;
    const key = "participantNamesPrompt." + createHash("sha256").update(path.normalize(filePath).toLowerCase()).digest("hex");
    if (seen.has(key) || context.globalState.get(key, false)) {
      return;
    }
    if (kind === "empty" && !(await resolveTranscriptMedia(filePath, readTypeMateState())).paths.length) {
      return;
    }
    if (signal.aborted || !starterTranscriptKind(document)) {
      return;
    }
    seen.add(key);
    void context.globalState.update(key, true).catch((error) => {
      console.warn("TypeMate: could not remember the participant names prompt", error);
    });
    const assignments = readParticipantNames().slice(0, DEFAULT_NAMES.length);
    if (assignments.every((name, index) => name === DEFAULT_NAMES[index])) {
      return;
    }
    const reset = await askForReset(document, namesPath, signal);
    if (reset && !signal.aborted && vscode.window.activeTextEditor?.document === document && starterTranscriptKind(document)) {
      if (resetParticipantNamesIfUnchanged(assignments, namesPath)) {
        vscode.window.setStatusBarMessage("Стандартные имена восстановлены. Прежние назначения в истории.", 3500);
      }
    }
  }

  function activeEditorChanged(editor) {
    const document = editor?.document;
    if (pending?.document === document) {
      return;
    }
    pending?.controller.abort();
    if (!document) {
      pending = undefined;
      return;
    }
    const request = { document, controller: new AbortController() };
    pending = request;
    return consider(document, request.controller.signal).catch((error) => {
      if (!request.controller.signal.aborted) {
        vscode.window.showWarningMessage("TypeMate: не удалось обновить имена участников. " + error.message);
      }
    }).finally(() => {
      if (pending === request) {
        pending = undefined;
      }
    });
  }

  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor(activeEditorChanged),
    { dispose: () => pending?.controller.abort() },
  );
  activeEditorChanged(vscode.window.activeTextEditor);
}

module.exports = { registerParticipantNamesPrompt, starterTranscriptKind };
