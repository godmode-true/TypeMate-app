const vscode = require("vscode");

let debugChannel = null;
let debugEnabledCache = null;
let debugEnabledCheckedAt = 0;
const DEBUG_ENABLED_TTL_MS = 1000;

function isAutocompleteDebugEnabled(now = Date.now()) {
  if (debugEnabledCache !== null && now - debugEnabledCheckedAt < DEBUG_ENABLED_TTL_MS) {
    return debugEnabledCache;
  }
  try {
    debugEnabledCache = !!vscode.workspace.getConfiguration("typemate").get("debugAutocomplete", false);
  } catch {
    debugEnabledCache = false;
  }
  debugEnabledCheckedAt = now;
  return debugEnabledCache;
}

function ensureAutocompleteDebugChannel() {
  if (debugChannel || !vscode.window || typeof vscode.window.createOutputChannel !== "function") {
    return debugChannel;
  }
  debugChannel = vscode.window.createOutputChannel("TypeMate Autocomplete");
  return debugChannel;
}

function logAutocompleteDebug(event, details = {}) {
  if (!isAutocompleteDebugEnabled()) {
    return;
  }
  const channel = ensureAutocompleteDebugChannel();
  if (!channel) {
    return;
  }
  const stamp = new Date().toISOString();
  let payload = "";
  try {
    payload = Object.keys(details).length ? ` ${JSON.stringify(details)}` : "";
  } catch {
    payload = " [unserializable]";
  }
  channel.appendLine(`[${stamp}] ${event}${payload}`);
}

function disposeAutocompleteDebug() {
  if (debugChannel) {
    debugChannel.dispose();
    debugChannel = null;
  }
  debugEnabledCache = null;
  debugEnabledCheckedAt = 0;
}

module.exports = {
  isAutocompleteDebugEnabled,
  logAutocompleteDebug,
  disposeAutocompleteDebug,
};
