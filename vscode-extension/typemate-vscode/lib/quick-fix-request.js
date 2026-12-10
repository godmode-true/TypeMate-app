const fs = require("fs");
const vscode = require("vscode");
const { takeNextRequest } = require("./request-mailbox");

const QUICK_FIX_REQUEST_FILE = "vscode-quick-fix-request.json";
const QUICK_FIX_REQUEST_MAX_AGE_MS = 2000;
const QUICK_FIX_REQUEST_POLL_INTERVAL_MS = 150;

let quickFixConfig = {
  clearScheduledTimer: (timer, clearFunction = clearInterval) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  getRequestPath: () => "",
  applyPreferredQuickFix: async () => false,
};

let quickFixRequestTimer = null;
let isProcessingQuickFixRequest = false;
let lastQuickFixRequestId = "";

function configureQuickFixRequest(config = {}) {
  quickFixConfig = { ...quickFixConfig, ...config };
}

function disposeQuickFixRequestWatcher() {
  quickFixRequestTimer = quickFixConfig.clearScheduledTimer(quickFixRequestTimer, clearInterval);
  isProcessingQuickFixRequest = false;
  lastQuickFixRequestId = "";
}

function startQuickFixRequestWatcher(context) {
  void processQuickFixRequest();
  quickFixRequestTimer = setInterval(() => {
    void processQuickFixRequest();
  }, QUICK_FIX_REQUEST_POLL_INTERVAL_MS);
  context.subscriptions.push({
    dispose() {
      disposeQuickFixRequestWatcher();
    },
  });
}

async function processQuickFixRequest() {
  if (isProcessingQuickFixRequest || vscode.window?.state?.focused === false) {
    return false;
  }

  isProcessingQuickFixRequest = true;
  try {
    const request = takeNextRequest(quickFixConfig.getRequestPath(), (file) => {
      const request = readQuickFixRequest(file);
      return isFreshQuickFixRequest(request) ? request : null;
    });
    if (!request || request.id === lastQuickFixRequestId) {
      return false;
    }
    lastQuickFixRequestId = request.id;
    if (request.action === "applyPreferred") {
      await quickFixConfig.applyPreferredQuickFix();
    }
    return true;
  } catch (error) {
    console.warn("TypeMate: failed to process VS Code quick-fix request", error);
    return false;
  } finally {
    isProcessingQuickFixRequest = false;
  }
}

function readQuickFixRequest(requestPath) {
  try {
    return normalizeQuickFixRequest(JSON.parse(fs.readFileSync(requestPath, "utf8").replace(/^\uFEFF/u, "")));
  } catch {
    return null;
  }
}

function normalizeQuickFixRequest(value) {
  if (!value || typeof value !== "object") {
    return null;
  }
  const action = typeof value.action === "string" && value.action.trim() ? value.action.trim() : "openMenu";
  const id = typeof value.id === "string" && value.id.trim() ? value.id.trim() : "";
  const requestedAt = Number(value.requestedAt);
  if (!id || !Number.isFinite(requestedAt)) {
    return null;
  }
  return { id, action, requestedAt };
}

function isFreshQuickFixRequest(request, now = Date.now(), maxAgeMs = QUICK_FIX_REQUEST_MAX_AGE_MS) {
  if (!request || !Number.isFinite(Number(request.requestedAt))) {
    return false;
  }
  const ageMs = Number(now) - Number(request.requestedAt);
  return ageMs >= -500 && ageMs <= maxAgeMs;
}

module.exports = {
  QUICK_FIX_REQUEST_FILE,
  QUICK_FIX_REQUEST_MAX_AGE_MS,
  QUICK_FIX_REQUEST_POLL_INTERVAL_MS,
  configureQuickFixRequest,
  disposeQuickFixRequestWatcher,
  startQuickFixRequestWatcher,
  processQuickFixRequest,
  readQuickFixRequest,
  normalizeQuickFixRequest,
  isFreshQuickFixRequest,
};
