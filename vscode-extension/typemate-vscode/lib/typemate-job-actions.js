const fs = require("fs");
const path = require("path");
const vscode = require("vscode");
const { getDefaultStatePath, getTypeMateDataDir } = require("./typemate-paths");
const { getStateJobs } = require("./typemate-status");

function normalizeFsPath(value) {
  return path.normalize(String(value || "")).toLowerCase();
}

function readTypeMateState(statePath = getDefaultStatePath()) {
  try {
    return JSON.parse(fs.readFileSync(statePath, "utf8").replace(/^\uFEFF/u, ""));
  } catch {
    return null;
  }
}

function findJobForDocument(document, state = readTypeMateState()) {
  if (!document || document.uri.scheme !== "file") {
    return null;
  }
  const docPath = normalizeFsPath(document.uri.fsPath);
  if (!docPath) {
    return null;
  }

  const jobs = getStateJobs(state);
  const linked = jobs.filter((job) => job?.workingTranscriptPath && normalizeFsPath(job.workingTranscriptPath) === docPath);
  if (linked.length !== 0) {
    return linked.length === 1 ? linked[0] : null;
  }
  for (const job of jobs) {
    if (!job) {
      continue;
    }
    const candidates = [
      job.subtitlePath,
      job.mediaPath,
      job.sourcePath,
      job.playbackPath,
      job.preparedPlaybackPath,
      job.enhancedPlaybackPath,
    ];
    for (const candidate of candidates) {
      if (candidate && normalizeFsPath(candidate) === docPath) {
        return job;
      }
    }
    const jobDir = String(job.dir || "");
    if (jobDir) {
      const dirKey = normalizeFsPath(jobDir);
      if (docPath === dirKey || docPath.startsWith(`${dirKey}${path.sep}`.toLowerCase())) {
        return job;
      }
    }
  }
  return null;
}

function jobActionSignalPath() {
  return path.join(getTypeMateDataDir(), "job-action.signal");
}

const ALLOWED_JOB_ACTIONS = new Set(["pausePolishJob", "polishJobSubtitle", "stopJob", "resumeJob"]);

function requestTypeMateJobAction(action, jobId) {
  const name = String(action || "").trim();
  const id = String(jobId || "").trim();
  if (!ALLOWED_JOB_ACTIONS.has(name) || !id) {
    return false;
  }

  const signalPath = jobActionSignalPath();
  const token = `${Date.now()}.${Date.now()}.${process.pid}`;
  try {
    fs.mkdirSync(path.dirname(signalPath), { recursive: true });
    fs.writeFileSync(signalPath, `${token}\n${name}\n${id}`, "utf8");
    return true;
  } catch {
    return false;
  }
}

function canExportFinishedTranscript(document) {
  return document?.languageId === "plaintext" && document.uri?.scheme === "file" && /\.txt$/iu.test(document.uri.fsPath);
}

async function exportFinishedTranscript() {
  const document = vscode.window.activeTextEditor?.document;
  if (!canExportFinishedTranscript(document)) {
    return false;
  }
  const source = document.uri.fsPath;
  const sourceDirectory = path.dirname(findJobForDocument(document)?.sourcePath || source);
  const outputName = `${path.basename(source, path.extname(source))} — готово.txt`;
  const version = document.version;
  const destination = await vscode.window.showSaveDialog({
    title: "Сохранить копию TXT для сдачи",
    defaultUri: vscode.Uri.file(path.join(fs.existsSync(sourceDirectory) ? sourceDirectory : path.dirname(source), outputName)),
    filters: { "Текстовый файл": ["txt"] },
  });
  if (!destination || destination.scheme !== "file") {
    return false;
  }
  if (vscode.window.activeTextEditor?.document !== document || document.version !== version) {
    vscode.window.setStatusBarMessage("Расшифровка изменилась. Сохраните копию ещё раз.", 3000);
    return false;
  }
  const output = /\.txt$/iu.test(destination.fsPath) ? destination.fsPath : `${destination.fsPath}.txt`;
  let file;
  try {
    const snapshot = document.getText();
    file = await fs.promises.open(output, "wx");
    await file.writeFile(snapshot, "utf8");
    await file.close();
  } catch (error) {
    if (file) {
      await file.close().catch(() => {});
      await fs.promises.unlink(output).catch(() => {});
    }
    await vscode.window.showErrorMessage(error.code === "EEXIST"
      ? "Файл с таким именем уже есть. Выберите другое имя для копии."
      : `Не удалось сохранить копию TXT. ${error.message}`);
    return false;
  }
  vscode.window.setStatusBarMessage(`Копия сохранена · ${path.basename(output)}`, 3600);
  return true;
}

module.exports = {
  findJobForDocument,
  readTypeMateState,
  requestTypeMateJobAction,
  canExportFinishedTranscript,
  exportFinishedTranscript,
  jobActionSignalPath,
  ALLOWED_JOB_ACTIONS,
};
