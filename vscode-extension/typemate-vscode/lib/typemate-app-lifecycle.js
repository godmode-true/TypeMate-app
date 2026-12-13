const childProcess = require("child_process");
const os = require("os");
const path = require("path");
const vscode = require("vscode");
const { readTypeMateState } = require("./typemate-job-actions");
const {
  TYPEMATE_APP_PROCESS_NAMES,
  isProcessRunning,
  parseTasklistHasProcess,
  isTypeMateStateFresh,
  findExistingTypeMateExecutablePath,
  parseRegQueryValue,
  parseTypeMateStartupCommand,
} = require("./typemate-process");

const TYPEMATE_APP_PROCESS_CACHE_MS = 2500;
const TYPEMATE_APP_PROCESS_CHECK_TIMEOUT_MS = 1500;

let lifecycleConfig = {
  readTypeMateState: () => null,
  getExtensionContext: () => null,
  onAppRunningChanged: () => {},
};

let cachedTypeMateAppRunning = null;
let cachedTypeMateAppRunningAt = 0;
let pendingTypeMateAppRunningPromise = null;

function configureTypeMateAppLifecycle(config = {}) {
  lifecycleConfig = { ...lifecycleConfig, ...config };
}

function shouldHideTypeMateAuxiliaryStatus() {
  // Problem navigation and transcript checks must work even when TypeMate.exe is not running.
  return false;
}

function getCachedTypeMateAppRunning() {
  return cachedTypeMateAppRunning;
}

function clearTypeMateAppRunningCache() {
  cachedTypeMateAppRunning = null;
}

function cacheTypeMateAppRunning(running) {
  const nextValue = running === true;
  const changed = cachedTypeMateAppRunning !== nextValue;
  cachedTypeMateAppRunning = nextValue;
  cachedTypeMateAppRunningAt = Date.now();
  if (changed) {
    lifecycleConfig.onAppRunningChanged();
  }
}

function queryTypeMateAppRunning() {
  if (process.platform !== "win32") {
    return Promise.resolve(isTypeMateStateFresh(lifecycleConfig.readTypeMateState(), Date.now()));
  }
  return new Promise((resolve) => {
    childProcess.execFile(
      "tasklist",
      ["/FI", `IMAGENAME eq ${TYPEMATE_APP_PROCESS_NAMES[0]}`, "/FO", "CSV", "/NH"],
      {
        windowsHide: true,
        timeout: TYPEMATE_APP_PROCESS_CHECK_TIMEOUT_MS,
        maxBuffer: 256 * 1024,
      },
      (error, stdout) => {
        if (error && !stdout) {
          resolve(false);
          return;
        }
        resolve(parseTasklistHasProcess(stdout, TYPEMATE_APP_PROCESS_NAMES));
      },
    );
  });
}

async function isTypeMateAppRunning() {
  const now = Date.now();
  if (cachedTypeMateAppRunning !== null && now - cachedTypeMateAppRunningAt < TYPEMATE_APP_PROCESS_CACHE_MS) {
    return cachedTypeMateAppRunning;
  }
  if (pendingTypeMateAppRunningPromise) {
    return pendingTypeMateAppRunningPromise;
  }
  pendingTypeMateAppRunningPromise = queryTypeMateAppRunning()
    .then((running) => {
      cacheTypeMateAppRunning(running);
      return cachedTypeMateAppRunning;
    })
    .catch(() => {
      cacheTypeMateAppRunning(false);
      return false;
    })
    .finally(() => {
      pendingTypeMateAppRunningPromise = null;
    });
  return pendingTypeMateAppRunningPromise;
}

function typeMateExecutableCandidates(includeDevelopment = true) {
  const candidates = [];
  const addCandidate = (candidate) => {
    if (candidate && !candidates.includes(candidate)) {
      candidates.push(candidate);
    }
  };
  if (includeDevelopment && vscode.workspace?.isTrusted !== false) {
    const workspaceFolders = vscode.workspace?.workspaceFolders || [];
    for (const folder of workspaceFolders) {
      const root = folder?.uri?.fsPath;
      if (!root) continue;
      addCandidate(path.join(root, "dist", "TypeMate.exe"));
      addCandidate(path.join(root, "TypeMate.exe"));
    }
    const context = lifecycleConfig.getExtensionContext();
    const extensionRoot = context?.extensionPath || path.join(__dirname, "..");
    addCandidate(path.resolve(extensionRoot, "..", "..", "dist", "TypeMate.exe"));
    addCandidate(path.resolve(extensionRoot, "..", "..", "..", "dist", "TypeMate.exe"));
    addCandidate(path.resolve(process.cwd(), "dist", "TypeMate.exe"));
  }
  const localAppData = process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
  const appData = process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming");
  addCandidate(path.join(localAppData, "TypeMate", "TypeMate.exe"));
  addCandidate(path.join(localAppData, "Programs", "TypeMate", "TypeMate.exe"));
  addCandidate(path.join(appData, "TypeMate", "TypeMate.exe"));
  return candidates;
}

function findTypeMateWordExportExecutable() {
  return findInstalledTypeMateExecutable(readTypeMateState());
}

function findInstalledTypeMateExecutable(state) {
  // The editor snapshot is handed to the installed app, including a locally
  // rebuilt copy that published its executable path on launch.
  const publishedPath = state?.executablePath;
  const candidates = typeMateExecutableCandidates(false);
  if (typeof publishedPath === "string" && path.isAbsolute(publishedPath) &&
      path.basename(publishedPath).toLowerCase() === "typemate.exe") {
    candidates.unshift(publishedPath);
  }
  return findExistingTypeMateExecutablePath(candidates);
}

function readTypeMateStartupCommand() {
  if (process.platform !== "win32") {
    return Promise.resolve("");
  }
  return new Promise((resolve) => {
    childProcess.execFile(
      "reg",
      ["query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run", "/v", "TypeMate"],
      {
        windowsHide: true,
        timeout: TYPEMATE_APP_PROCESS_CHECK_TIMEOUT_MS,
        maxBuffer: 256 * 1024,
      },
      (error, stdout) => {
        resolve(error && !stdout ? "" : parseRegQueryValue(stdout, "TypeMate"));
      },
    );
  });
}

async function findTypeMateLaunchCommand() {
  const executable = findExistingTypeMateExecutablePath(typeMateExecutableCandidates());
  if (executable) {
    return {
      file: executable,
      args: ["--background"],
      cwd: path.dirname(executable),
    };
  }
  const startupCommand = await readTypeMateStartupCommand();
  const launch = parseTypeMateStartupCommand(startupCommand);
  return launch && { ...launch, args: launch.args.filter((arg) => arg !== "--windows-startup") };
}

async function stopTypeMateApp() {
  if (process.platform !== "win32") return false;
  // Only the local app's state may select the executable, never a workspace setting.
  const state = readTypeMateState();
  const pid = state?.processId;
  if (!isProcessRunning(pid)) return false;
  const executable = findInstalledTypeMateExecutable(state);
  if (!executable) return false;
  const sent = await new Promise((resolve) => {
    childProcess.execFile(executable, ["--shutdown"], {
      cwd: path.dirname(executable),
      windowsHide: true,
      timeout: 5000,
    }, (error) => resolve(!error));
  });
  if (!sent) return false;
  // The helper exits after signalling. Wait for the running app to flush VLC state.
  const deadline = Date.now() + 5000;
  while (isProcessRunning(pid)) {
    if (Date.now() >= deadline) return false;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  cacheTypeMateAppRunning(false);
  return true;
}

module.exports = {
  TYPEMATE_APP_PROCESS_CACHE_MS,
  TYPEMATE_APP_PROCESS_CHECK_TIMEOUT_MS,
  configureTypeMateAppLifecycle,
  shouldHideTypeMateAuxiliaryStatus,
  getCachedTypeMateAppRunning,
  clearTypeMateAppRunningCache,
  isTypeMateAppRunning,
  findTypeMateLaunchCommand,
  findTypeMateWordExportExecutable,
  stopTypeMateApp,
  typeMateExecutableCandidates,
  readTypeMateStartupCommand,
};
