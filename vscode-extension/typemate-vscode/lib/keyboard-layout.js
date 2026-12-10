const childProcess = require("child_process");
const fs = require("fs");
const path = require("path");
const { getTypeMateDataDir } = require("./typemate-paths");
const { isProcessRunning } = require("./typemate-process");

const RUSSIAN_KEYBOARD_LANG_ID = 0x419;
const LAYOUT_CACHE_MS = 750;

let forcedLayout = null;
let cachedLayout = null;
let checkedAt = 0;
let pending = null;

function configureKeyboardLayout({ forceRussianLayout } = {}) {
  if (typeof forceRussianLayout === "boolean") forcedLayout = forceRussianLayout;
}

function clearKeyboardLayoutCache() {
  cachedLayout = null;
  checkedAt = 0;
  pending = null;
}

function buildRussianKeyboardLayoutScript() {
  const bindings = [
    '[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();',
    '[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, IntPtr processId);',
    '[DllImport("user32.dll")] public static extern IntPtr GetKeyboardLayout(uint threadId);',
  ].join(" ");
  return [
    "$ErrorActionPreference='Stop'",
    "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class TypeMateKeyboardLayout { " + bindings + " }'",
    "$window = [TypeMateKeyboardLayout]::GetForegroundWindow()",
    "$thread = [TypeMateKeyboardLayout]::GetWindowThreadProcessId($window, [IntPtr]::Zero)",
    "if (!$thread) { exit 2 }",
    "$langId = [TypeMateKeyboardLayout]::GetKeyboardLayout($thread).ToInt64() -band 0xFFFF",
    "if (!$langId) { exit 2 }",
    "if ($langId -eq " + RUSSIAN_KEYBOARD_LANG_ID + ") { exit 0 } else { exit 1 }",
  ].join(";");
}

function readPublishedKeyboardLayout(file = path.join(getTypeMateDataDir(), "vscode-keyboard-layout.txt"), isAlive = isProcessRunning) {
  try {
    const match = fs.readFileSync(file, "utf8").trim().match(/^([1-9]\d*)\|([1-9]\d*)$/u);
    if (!match || Number(match[2]) > 0xFFFF || !isAlive(Number(match[1]))) return null;
    return Number(match[2]) === RUSSIAN_KEYBOARD_LANG_ID;
  } catch {
    return null;
  }
}

function queryRussianKeyboardLayoutWindows() {
  return new Promise((resolve) => {
    childProcess.execFile(
      "powershell.exe",
      ["-NoProfile", "-NonInteractive", "-Command", buildRussianKeyboardLayoutScript()],
      { windowsHide: true, timeout: 1200 },
      (error) => resolve(!error ? true : error.code === 1 ? false : null),
    );
  });
}

function refreshLayoutFromWindows() {
  if (pending) return pending;
  if (Date.now() - checkedAt < LAYOUT_CACHE_MS) return Promise.resolve(cachedLayout);
  const request = queryRussianKeyboardLayoutWindows().then((value) => {
    if (pending === request) {
      cachedLayout = value;
      checkedAt = Date.now();
      pending = null;
    }
    return value;
  });
  pending = request;
  return request;
}

async function isRussianKeyboardLayoutActive() {
  if (forcedLayout !== null) return forcedLayout;
  if (process.platform !== "win32") return true;
  const published = readPublishedKeyboardLayout();
  return published ?? (await refreshLayoutFromWindows()) ?? true;
}

function shouldApplyRussianQuoteCorrectionSync() {
  if (forcedLayout !== null) return forcedLayout;
  if (process.platform !== "win32") return true;
  const published = readPublishedKeyboardLayout();
  if (published !== null) return published;
  void refreshLayoutFromWindows();
  return cachedLayout ?? true;
}

function refreshRussianKeyboardLayoutCache() {
  clearKeyboardLayoutCache();
  if (forcedLayout === null && process.platform === "win32" && readPublishedKeyboardLayout() === null) {
    void refreshLayoutFromWindows();
  }
}

module.exports = {
  RUSSIAN_KEYBOARD_LANG_ID,
  configureKeyboardLayout,
  clearKeyboardLayoutCache,
  buildRussianKeyboardLayoutScript,
  readPublishedKeyboardLayout,
  isRussianKeyboardLayoutActive,
  shouldApplyRussianQuoteCorrectionSync,
  refreshRussianKeyboardLayoutCache,
};
