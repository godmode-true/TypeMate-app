const fs = require("fs");
const vscode = require("vscode");
const { takeNextRequest } = require("./request-mailbox");

const EDITOR_COMMAND_REQUEST_FILE = "vscode-editor-command-request.json";
const EDITOR_COMMAND_REQUEST_MAX_AGE_MS = 2000;
const EDITOR_COMMAND_REQUEST_POLL_INTERVAL_MS = 50;

const ALLOWED_EDITOR_COMMANDS = new Set([
  "typemate.acceptInlineCompletionWithComma",
  "typemate.acceptSkippedWordInlineCompletion",
  "typemate.rearmInlineCompletion",
  "typemate.processSubtitleReload",
  "typemate.restartSageDocumentScan",
]);

let editorCommandConfig = {
  clearScheduledTimer: (timer, clearFunction = clearInterval) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  getRequestPath: () => "",
  runEditorCommand: async () => false,
};

let editorCommandRequestTimer = null;
let isProcessingEditorCommandRequest = false;
let lastEditorCommandRequestId = "";

function configureEditorCommandRequest(config = {}) {
  editorCommandConfig = { ...editorCommandConfig, ...config };
}

function disposeEditorCommandRequestWatcher() {
  editorCommandRequestTimer = editorCommandConfig.clearScheduledTimer(editorCommandRequestTimer, clearInterval);
  isProcessingEditorCommandRequest = false;
  lastEditorCommandRequestId = "";
}

function startEditorCommandRequestWatcher(context) {
  void processEditorCommandRequest();
  editorCommandRequestTimer = setInterval(() => {
    void processEditorCommandRequest();
  }, EDITOR_COMMAND_REQUEST_POLL_INTERVAL_MS);
  context.subscriptions.push({
    dispose() {
      disposeEditorCommandRequestWatcher();
    },
  });
}

async function processEditorCommandRequest() {
  if (isProcessingEditorCommandRequest || vscode.window?.state?.focused === false) {
    return false;
  }

  isProcessingEditorCommandRequest = true;
  try {
    const request = takeNextRequest(editorCommandConfig.getRequestPath(), (file) => {
      const request = readEditorCommandRequest(file);
      return isFreshEditorCommandRequest(request) ? request : null;
    });
    if (!request || request.id === lastEditorCommandRequestId) {
      return false;
    }
    lastEditorCommandRequestId = request.id;
    if (ALLOWED_EDITOR_COMMANDS.has(request.command)) {
      await editorCommandConfig.runEditorCommand(request.command);
    }
    return true;
  } catch (error) {
    console.warn("TypeMate: failed to process VS Code editor command request", error);
    return false;
  } finally {
    isProcessingEditorCommandRequest = false;
  }
}

function readEditorCommandRequest(requestPath) {
  try {
    return normalizeEditorCommandRequest(JSON.parse(fs.readFileSync(requestPath, "utf8").replace(/^\uFEFF/u, "")));
  } catch {
    return null;
  }
}

function normalizeEditorCommandRequest(value) {
  if (!value || typeof value !== "object") {
    return null;
  }
  const id = String(value.id || "").trim();
  const command = String(value.command || "").trim();
  const requestedAt = Number(value.requestedAt);
  if (!id || !command || !Number.isFinite(requestedAt)) {
    return null;
  }
  return { id, command, requestedAt };
}

function isFreshEditorCommandRequest(request, now = Date.now(), maxAgeMs = EDITOR_COMMAND_REQUEST_MAX_AGE_MS) {
  const ageMs = now - request?.requestedAt;
  return ageMs >= -500 && ageMs <= maxAgeMs;
}

module.exports = {
  EDITOR_COMMAND_REQUEST_FILE,
  ALLOWED_EDITOR_COMMANDS,
  configureEditorCommandRequest,
  disposeEditorCommandRequestWatcher,
  startEditorCommandRequestWatcher,
  processEditorCommandRequest,
  readEditorCommandRequest,
  normalizeEditorCommandRequest,
  isFreshEditorCommandRequest,
};
