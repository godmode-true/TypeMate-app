const fs = require("node:fs/promises");
const path = require("node:path");
const { randomUUID } = require("node:crypto");
const { setTimeout: delay } = require("node:timers/promises");
const vscode = require("vscode");
const { getTypeMateDataDir } = require("./typemate-paths");

let feedbackSequence = 0;

function editorStatusBarMetrics(document) {
  if (!vscode.window.state?.focused || vscode.window.activeTextEditor?.document !== document) return [];
  const workbench = vscode.workspace.getConfiguration("workbench");
  if (!workbench.get("statusBar.visible", true)) return [];
  const window = vscode.workspace.getConfiguration("window");
  const zoom = Math.round(1000 * 1.2 ** window.get("zoomLevel", 0));
  if (!Number.isInteger(zoom) || zoom < 250 || zoom > 4000) return [];
  const height = workbench.get("experimental.modernUI", false)
    ? (window.get("density.layout", "default") === "compact" ? 26 : 28)
    : 22;
  return [zoom, height];
}

function editorFeedbackMessage(document, kind, title, message) {
  if (process.platform !== "win32" || !document?.fileName) return null;
  const metrics = editorStatusBarMetrics(document);
  if (!metrics.length) return null;
  feedbackSequence = Math.max(Date.now(), feedbackSequence + 1);
  return [feedbackSequence, ...metrics, path.basename(document.fileName), kind, title, message].join("\n");
}

function newEditorFeedbackPath() {
  const directory = path.join(getTypeMateDataDir(), "editor-feedback-events");
  return path.join(directory, randomUUID() + ".signal");
}

async function publishEditorFeedback(file, content, isCurrent) {
  const temporary = file + ".tmp";
  try {
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(temporary, content, { encoding: "utf8", flag: "wx" });
    if (!isCurrent()) return false;
    await fs.rename(temporary, file);
    return true;
  } catch {
    return false;
  } finally {
    await fs.rm(temporary, { force: true }).catch(() => {});
  }
}

function isFocusedEditorDocument(document) {
  return vscode.window.state?.focused && vscode.window.activeTextEditor?.document === document;
}

// Manual edits can also finish in the review bar, without a replacement popup.
// Keep this cue independent of visual feedback and never send transcript text.
function sendManualCorrectionSound(document, previousVersion) {
  if (document?.version === previousVersion) return null;
  return sendEditorSound(document, "manual-fix");
}

function sendEditorSound(document, kind) {
  if (process.platform !== "win32" || !document?.fileName || !isFocusedEditorDocument(document)) return null;
  const version = document.version;
  const content = [Date.now(), path.basename(document.fileName), kind].join("\n");
  return sendTransientEditorFeedback(content, () =>
    isFocusedEditorDocument(document) && document.version === version,
  );
}

function sendEditorReplacementFeedback(document, feedback) {
  return sendEditorNotice(document, "correction", feedback.originalText, feedback.correctedText);
}

function sendCharacterCountFeedback(document, count) {
  return sendEditorNotice(document, "count-copy", "Скопировано количество СБП —", String(count));
}

function sendEditorNotice(document, kind, title, message) {
  const content = editorFeedbackMessage(document, kind, title, message);
  if (!content) return null;
  const sequence = feedbackSequence;
  return sendTransientEditorFeedback(
    content, () => sequence === feedbackSequence && isFocusedEditorDocument(document),
  );
}

async function sendTransientEditorFeedback(content, isCurrent) {
  const file = newEditorFeedbackPath();
  if (!await publishEditorFeedback(file, content, isCurrent)) return false;
  await delay(650);
  try {
    await fs.unlink(file);
    return false;
  } catch (error) {
    // The desktop app acknowledges a signal by taking it from the mailbox.
    return error.code === "ENOENT";
  }
}

function showCenteredHotstringPreview(document, feedback) {
  return showEditorPreview(document, feedback, "hotstring-preview");
}

function showEditorPreview(document, feedback, kind) {
  const content = editorFeedbackMessage(document, kind, feedback.originalText, feedback.correctedText);
  if (!content) return null;
  const file = newEditorFeedbackPath();
  const displayed = file + ".preview";
  let disposed = false;

  async function clear() {
    await fs.rm(file, { force: true }).catch(() => {});
    await fs.rm(displayed, { force: true }).catch(() => {});
  }

  async function show() {
    if (!await publishEditorFeedback(file, content, () => !disposed && isFocusedEditorDocument(document))) return false;
    const expiresAt = Date.now() + 650;
    while (!disposed && Date.now() < expiresAt) {
      if (await fs.access(displayed).then(() => true, () => false)) return !disposed;
      await delay(25);
    }
    await clear();
    return false;
  }

  return {
    shown: show(),
    async renew() {
      if (disposed) return false;
      const now = new Date();
      return fs.utimes(displayed, now, now).then(() => !disposed, () => false);
    },
    dispose() { disposed = true; void clear(); },
  };
}

module.exports = {
  editorStatusBarMetrics, sendEditorReplacementFeedback, sendManualCorrectionSound, showCenteredHotstringPreview,
  sendCharacterCountFeedback, sendEditorSound, showEditorPreview,
};
