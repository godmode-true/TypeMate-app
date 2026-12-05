const fs = require("fs");
const path = require("path");
const vscode = require("vscode");
const { takeRequestFile } = require("./request-mailbox");

const SUBTITLE_RELOAD_REQUEST_FILE = "vscode-subtitle-reload-request.json";
const SUBTITLE_RELOAD_REQUEST_MAX_AGE_MS = 15000;
const SUBTITLE_RELOAD_REQUEST_POLL_INTERVAL_MS = 50;
const SUBTITLE_RELOAD_MAX_CONTENT_CHARS = 8_000_000;

let subtitleReloadConfig = {
  clearScheduledTimer: (timer, clearFunction = clearInterval) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  getRequestPath: () => "",
  getAllowedSubtitlePaths: () => [],
  clearInlineSubtitleContext: () => {},
  clearVlcSubtitleFileCaches: () => {},
  clearInlineCompletionCaches: () => {},
  updateInlineCompletionPrefetch: () => {},
  scheduleInlineCompletionTrigger: () => {},
};

let subtitleReloadRequestTimer = null;
let isProcessingSubtitleReloadRequest = false;
let lastSubtitleReloadRequestId = "";

function configureSubtitleReload(config = {}) {
  subtitleReloadConfig = { ...subtitleReloadConfig, ...config };
}

function notifySubtitleReloadApplied() {
  try {
    if (typeof subtitleReloadConfig.clearVlcSubtitleFileCaches === "function") {
      subtitleReloadConfig.clearVlcSubtitleFileCaches();
    }
  } catch {
    // File caches are best-effort.
  }
  try {
    if (typeof subtitleReloadConfig.clearInlineSubtitleContext === "function") {
      subtitleReloadConfig.clearInlineSubtitleContext();
    }
  } catch {
    // Hint caches are best-effort.
  }
  try {
    if (typeof subtitleReloadConfig.clearInlineCompletionCaches === "function") {
      subtitleReloadConfig.clearInlineCompletionCaches({
        clearObservation: true,
        hideSuggestion: true,
        clearSuppression: false,
      });
    }
  } catch {
    // Ghost caches are best-effort.
  }
  try {
    if (typeof subtitleReloadConfig.scheduleInlineCompletionTrigger === "function") {
      // The edited SRT is the autocomplete source, while the user normally types in
      // a separate TXT document. Re-arm the active editor instead of targeting the
      // source document, otherwise the fast refresh is discarded as a mismatch.
      subtitleReloadConfig.scheduleInlineCompletionTrigger(undefined, { immediate: true });
    }
  } catch {
    // Trigger is best-effort.
  }
  try {
    if (typeof subtitleReloadConfig.updateInlineCompletionPrefetch === "function") {
      // Validate the synchronous cached-status refresh in the background. The
      // immediate trigger above can already read the newly written SRT from disk.
      subtitleReloadConfig.updateInlineCompletionPrefetch({ forceRefresh: true });
    }
  } catch {
    // Prefetch is best-effort.
  }
}

function disposeSubtitleReloadRequestWatcher() {
  subtitleReloadRequestTimer = subtitleReloadConfig.clearScheduledTimer(
    subtitleReloadRequestTimer,
    clearInterval,
  );
  isProcessingSubtitleReloadRequest = false;
  lastSubtitleReloadRequestId = "";
}

function startSubtitleReloadRequestWatcher(context) {
  void processSubtitleReloadRequest();
  subtitleReloadRequestTimer = setInterval(() => {
    void processSubtitleReloadRequest();
  }, SUBTITLE_RELOAD_REQUEST_POLL_INTERVAL_MS);
  context.subscriptions.push({
    dispose() {
      disposeSubtitleReloadRequestWatcher();
    },
  });
}

async function processSubtitleReloadRequest() {
  if (isProcessingSubtitleReloadRequest) {
    return false;
  }

  isProcessingSubtitleReloadRequest = true;
  try {
    const request = takeRequestFile(subtitleReloadConfig.getRequestPath(), readSubtitleReloadRequest);
    if (!request || request.id === lastSubtitleReloadRequestId) {
      return false;
    }
    lastSubtitleReloadRequestId = request.id;
    if (!isFreshSubtitleReloadRequest(request, Date.now())) {
      return false;
    }
    return await applySubtitleReloadRequest(request);
  } catch (error) {
    console.warn("TypeMate: failed to process subtitle reload request", error);
    return false;
  } finally {
    isProcessingSubtitleReloadRequest = false;
  }
}

function readSubtitleReloadRequest(requestPath) {
  try {
    return normalizeSubtitleReloadRequest(JSON.parse(fs.readFileSync(requestPath, "utf8").replace(/^\uFEFF/u, "")));
  } catch {
    return null;
  }
}

function normalizeSubtitleReloadRequest(value) {
  if (!value || typeof value !== "object") {
    return null;
  }
  const id = typeof value.id === "string" && value.id.trim() ? value.id.trim() : "";
  const filePath = typeof value.path === "string" ? value.path.trim() : "";
  const content = typeof value.content === "string" ? value.content : "";
  const requestedAt = Number(value.requestedAt);
  if (!id || !filePath || !Number.isFinite(requestedAt)) {
    return null;
  }
  return {
    id,
    path: filePath,
    content,
    requestedAt,
  };
}

function isFreshSubtitleReloadRequest(request, now = Date.now(), maxAgeMs = SUBTITLE_RELOAD_REQUEST_MAX_AGE_MS) {
  if (!request || !Number.isFinite(Number(request.requestedAt))) {
    return false;
  }
  const ageMs = Number(now) - Number(request.requestedAt);
  return ageMs >= -2000 && ageMs <= maxAgeMs;
}

function normalizeFsPath(value) {
  const rawPath = String(value || "").trim();
  return rawPath ? path.normalize(rawPath).toLowerCase() : "";
}

function isAllowedSubtitleReloadPath(filePath) {
  const rawPath = String(filePath || "").trim();
  if (!rawPath || !path.isAbsolute(rawPath)) {
    return false;
  }
  const targetPath = normalizeFsPath(filePath);
  if (!targetPath) {
    return false;
  }
  const openMatch = (vscode.workspace.textDocuments || []).some(
    (doc) => doc && doc.uri && doc.uri.scheme === "file" && normalizeFsPath(doc.uri.fsPath) === targetPath,
  );
  if (openMatch) {
    return true;
  }
  try {
    const allowedSubtitlePaths = subtitleReloadConfig.getAllowedSubtitlePaths();
    if (
      Array.isArray(allowedSubtitlePaths) &&
      allowedSubtitlePaths.some((allowedPath) => normalizeFsPath(allowedPath) === targetPath)
    ) {
      return true;
    }
  } catch {
    // Fall through to the workspace boundary check.
  }
  const folders = vscode.workspace.workspaceFolders || [];
  return folders.some((folder) => {
    if (!folder || !folder.uri || folder.uri.scheme !== "file") {
      return false;
    }
    const root = normalizeFsPath(folder.uri.fsPath);
    return targetPath === root || targetPath.startsWith(`${root}${path.sep}`);
  });
}

async function applySubtitleReloadRequest(request) {
  if (!isAllowedSubtitleReloadPath(request.path)) {
    console.warn("TypeMate: rejected subtitle reload outside TypeMate jobs/open editors/workspace", request.path);
    return false;
  }
  if (String(request.content ?? "").length > SUBTITLE_RELOAD_MAX_CONTENT_CHARS) {
    console.warn("TypeMate: rejected oversized subtitle reload request");
    return false;
  }

  try {
    const stat = fs.statSync(request.path);
    if (!stat.isFile() || stat.size > SUBTITLE_RELOAD_MAX_CONTENT_CHARS * 4) {
      return false;
    }
  } catch {
    return false;
  }
  // TypeMate has saved the file. VS Code's file watcher reloads clean editors
  // and preserves dirty buffers, with its normal save conflict handling.
  notifySubtitleReloadApplied();
  return true;
}

module.exports = {
  SUBTITLE_RELOAD_REQUEST_FILE,
  SUBTITLE_RELOAD_REQUEST_MAX_AGE_MS,
  SUBTITLE_RELOAD_REQUEST_POLL_INTERVAL_MS,
  configureSubtitleReload,
  disposeSubtitleReloadRequestWatcher,
  startSubtitleReloadRequestWatcher,
  processSubtitleReloadRequest,
  readSubtitleReloadRequest,
  normalizeSubtitleReloadRequest,
  isFreshSubtitleReloadRequest,
  isAllowedSubtitleReloadPath,
  notifySubtitleReloadApplied,
  applySubtitleReloadRequest,
};
