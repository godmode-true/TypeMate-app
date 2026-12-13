const fs = require("fs");
const os = require("os");
const path = require("path");
const { INLINE_COMPLETION_WORD_SOURCE } = require("./text-normalize");
const FIND_WORD = new RegExp(INLINE_COMPLETION_WORD_SOURCE, "u");

const INLINE_COMPLETION_SIGNAL_FILE = "inline-completion.txt";
const POST_UNDO_HOTSTRING_SIGNAL_FILE = "post-undo-hotstring.txt";
const INLINE_COMPLETION_SIGNAL_DEDUP_MS = 1000;
const INLINE_COMPLETION_SIGNAL_WRITE_DEBOUNCE_MS = 80;

let ipcConfig = {
  getDataDir: () => "",
  getActiveEditor: () => null,
  getCurrentWordPrefix: () => "",
  clearScheduledTimer: (timer, clearFunction = clearTimeout) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
};

let inlineCompletionSignalExists = false;
let inlineCompletionSignalContent = "";
let lastInlineCompletionSignalWrite = 0;
let pendingInlineCompletionSignalTimer = null;
let pendingInlineCompletionSignalContent = "";

function configureInlineCompletionIpc(config = {}) {
  ipcConfig = { ...ipcConfig, ...config };
}

function disposeInlineCompletionIpc() {
  pendingInlineCompletionSignalTimer = ipcConfig.clearScheduledTimer(pendingInlineCompletionSignalTimer);
  pendingInlineCompletionSignalContent = "";
  clearLeftoverPostUndoHotstringSignal();
  clearInlineCompletionSignal();
}

function signalPathFor(file) {
  // A relative bridge path would read or overwrite files in the workspace.
  const directory = ipcConfig.getDataDir();
  return directory && path.isAbsolute(directory) ? path.join(directory, file) : "";
}

function getInlineCompletionSignalPath() {
  return signalPathFor(INLINE_COMPLETION_SIGNAL_FILE);
}

function getPostUndoHotstringSignalPath() {
  return signalPathFor(POST_UNDO_HOTSTRING_SIGNAL_FILE);
}

function extractInlineCompletionFindWord(completion) {
  if (!completion || !completion.insertText) {
    return "";
  }
  const fullText = String(
    completion.completionText || `${completion.prefix || ""}${completion.insertText || ""}`,
  ).trim();
  const match = fullText.match(FIND_WORD);
  return match ? match[0] : "";
}

function flushInlineCompletionSignalWrite(content) {
  try {
    const now = Date.now();
    if (
      inlineCompletionSignalExists &&
      inlineCompletionSignalContent === content &&
      now - lastInlineCompletionSignalWrite < INLINE_COMPLETION_SIGNAL_DEDUP_MS
    ) {
      return;
    }
    const signalPath = getInlineCompletionSignalPath();
    if (!signalPath) return;
    fs.mkdirSync(path.dirname(signalPath), { recursive: true });
    fs.writeFileSync(signalPath, [content, String(now)].join(os.EOL), "utf8");
    inlineCompletionSignalExists = true;
    inlineCompletionSignalContent = content;
    lastInlineCompletionSignalWrite = now;
  } catch {
    // The marker is only a best-effort bridge to AutoHotkey hotstrings / find-replace.
  }
}

function publishInlineCompletionSignal(completion) {
  const findWord = extractInlineCompletionFindWord(completion);
  if (!findWord) {
    clearInlineCompletionSignal();
    return;
  }
  const prefix = String((completion && completion.prefix) || "");
  const completionText = String(
    (completion && completion.completionText) ||
      `${prefix}${completion && completion.insertText ? completion.insertText : ""}`,
  );
  // findWord first so AHK can seed Find/Replace from hanging next-word ghosts too.
  const content = [findWord, prefix, completionText].join(os.EOL);
  pendingInlineCompletionSignalContent = content;
  if (
    inlineCompletionSignalExists &&
    inlineCompletionSignalContent === content &&
    Date.now() - lastInlineCompletionSignalWrite < INLINE_COMPLETION_SIGNAL_DEDUP_MS
  ) {
    return;
  }
  if (pendingInlineCompletionSignalTimer) {
    return;
  }
  pendingInlineCompletionSignalTimer = setTimeout(() => {
    pendingInlineCompletionSignalTimer = null;
    const pending = pendingInlineCompletionSignalContent;
    pendingInlineCompletionSignalContent = "";
    if (pending) {
      flushInlineCompletionSignalWrite(pending);
    }
  }, INLINE_COMPLETION_SIGNAL_WRITE_DEBOUNCE_MS);
}

function clearInlineCompletionSignal() {
  pendingInlineCompletionSignalTimer = ipcConfig.clearScheduledTimer(pendingInlineCompletionSignalTimer);
  pendingInlineCompletionSignalContent = "";
  if (!inlineCompletionSignalExists) {
    return;
  }
  try {
    const signalPath = getInlineCompletionSignalPath();
    if (signalPath && fs.existsSync(signalPath)) {
      fs.unlinkSync(signalPath);
    }
  } catch {
    // Ignore cleanup failures; the AutoHotkey side also expires stale markers.
  } finally {
    inlineCompletionSignalExists = false;
    inlineCompletionSignalContent = "";
    lastInlineCompletionSignalWrite = 0;
  }
}

// Older builds claimed Space via AHK after writing this marker. Expansion is
// extension-only now; delete leftovers so a stale file cannot confuse tooling.
function clearLeftoverPostUndoHotstringSignal() {
  try {
    const signalPath = getPostUndoHotstringSignalPath();
    if (signalPath && fs.existsSync(signalPath)) {
      fs.unlinkSync(signalPath);
    }
  } catch {
    // Best-effort cleanup of a retired IPC file.
  }
}

module.exports = {
  INLINE_COMPLETION_SIGNAL_FILE,
  POST_UNDO_HOTSTRING_SIGNAL_FILE,
  configureInlineCompletionIpc,
  disposeInlineCompletionIpc,
  extractInlineCompletionFindWord,
  publishInlineCompletionSignal,
  clearInlineCompletionSignal,
  getInlineCompletionSignalPath,
  clearLeftoverPostUndoHotstringSignal,
  getPostUndoHotstringSignalPath,
};
