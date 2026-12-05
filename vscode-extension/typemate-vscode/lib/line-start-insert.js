const fs = require("fs");
const vscode = require("vscode");
const { takeRequestFile } = require("./request-mailbox");

const LINE_START_INSERT_REQUEST_FILE = "vscode-line-start-insert-request.json";
const LINE_START_INSERT_REQUEST_MAX_AGE_MS = 2000;
const LINE_START_INSERT_REQUEST_POLL_INTERVAL_MS = 400;

let lineStartInsertConfig = {
  clearScheduledTimer: (timer, clearFunction = clearInterval) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  getRequestPath: () => "",
  replaceLineStartWithText: async () => false,
};

let lineStartInsertRequestTimer = null;
let isProcessingLineStartInsertRequest = false;
let lastLineStartInsertRequestId = "";

function configureLineStartInsert(config = {}) {
  lineStartInsertConfig = { ...lineStartInsertConfig, ...config };
}

function disposeLineStartInsertRequestWatcher() {
  lineStartInsertRequestTimer = lineStartInsertConfig.clearScheduledTimer(
    lineStartInsertRequestTimer,
    clearInterval,
  );
  isProcessingLineStartInsertRequest = false;
  lastLineStartInsertRequestId = "";
}

function startLineStartInsertRequestWatcher(context) {
  void processLineStartInsertRequest();
  lineStartInsertRequestTimer = setInterval(() => {
    void processLineStartInsertRequest();
  }, LINE_START_INSERT_REQUEST_POLL_INTERVAL_MS);
  context.subscriptions.push({
    dispose() {
      disposeLineStartInsertRequestWatcher();
    },
  });
}

async function processLineStartInsertRequest() {
  if (isProcessingLineStartInsertRequest || vscode.window?.state?.focused === false) {
    return false;
  }

  isProcessingLineStartInsertRequest = true;
  try {
    const request = takeRequestFile(lineStartInsertConfig.getRequestPath(), readLineStartInsertRequest);
    if (!request || request.id === lastLineStartInsertRequestId) {
      return false;
    }
    lastLineStartInsertRequestId = request.id;
    if (!isFreshLineStartInsertRequest(request, Date.now())) {
      return false;
    }
    await lineStartInsertConfig.replaceLineStartWithText(request.text);
    return true;
  } catch (error) {
    console.warn("TypeMate: failed to process VS Code line-start insert request", error);
    return false;
  } finally {
    isProcessingLineStartInsertRequest = false;
  }
}

function readLineStartInsertRequest(requestPath) {
  try {
    return normalizeLineStartInsertRequest(JSON.parse(fs.readFileSync(requestPath, "utf8").replace(/^\uFEFF/u, "")));
  } catch {
    return null;
  }
}

function normalizeLineStartInsertRequest(value) {
  if (!value || typeof value !== "object") {
    return null;
  }
  const text = typeof value.text === "string" ? value.text : "";
  if (!text || text.length > 200 || /[\r\n]/u.test(text)) {
    return null;
  }
  const id = typeof value.id === "string" && value.id.trim() ? value.id.trim() : "";
  const requestedAt = Number(value.requestedAt);
  if (!id || !Number.isFinite(requestedAt)) {
    return null;
  }
  return {
    id,
    text,
    requestedAt,
  };
}

function isFreshLineStartInsertRequest(request, now = Date.now(), maxAgeMs = LINE_START_INSERT_REQUEST_MAX_AGE_MS) {
  if (!request || !Number.isFinite(Number(request.requestedAt))) {
    return false;
  }
  const ageMs = Number(now) - Number(request.requestedAt);
  return ageMs >= -500 && ageMs <= maxAgeMs;
}

module.exports = {
  LINE_START_INSERT_REQUEST_FILE,
  LINE_START_INSERT_REQUEST_MAX_AGE_MS,
  LINE_START_INSERT_REQUEST_POLL_INTERVAL_MS,
  configureLineStartInsert,
  disposeLineStartInsertRequestWatcher,
  startLineStartInsertRequestWatcher,
  processLineStartInsertRequest,
  readLineStartInsertRequest,
  normalizeLineStartInsertRequest,
  isFreshLineStartInsertRequest,
};
