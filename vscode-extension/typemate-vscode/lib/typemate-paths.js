const os = require("os");
const path = require("path");
const fs = require("fs");

function expandPath(value, env = process.env, homeDir = os.homedir()) {
  let result = value;
  if (result === "~" || result.startsWith("~/") || result.startsWith("~\\")) {
    result = path.join(homeDir, result.slice(1));
  }
  result = result.replace(/%([^%]+)%/g, (_, name) => env[name] || `%${name}%`);
  result = result.replace(/\$\{env:([^}]+)\}/g, (_, name) => env[name] || "");
  return path.resolve(result);
}

function getTypeMateDataDir(env = process.env, homeDir = os.homedir()) {
  const appData = env.APPDATA || path.join(homeDir, "AppData", "Roaming");
  return path.join(appData, "TypeMate");
}

function getTypeMateRuntimeDir(env = process.env, homeDir = os.homedir()) {
  const appData = env.APPDATA || path.join(homeDir, "AppData", "Roaming");
  const localAppData = env.LOCALAPPDATA || appData.replace(/[\\/]Roaming$/iu, `${path.sep}Local`);
  const root = path.join(localAppData, "TypeMate", "Runtime");
  try {
    const release = fs.readFileSync(path.join(root, "current-release.txt"), "utf8").trim();
    if (/^\d{1,5}\.\d{1,5}\.\d{1,5}$/u.test(release)) {
      const directory = path.join(root, "releases", release);
      if (fs.statSync(directory).isDirectory()) return directory;
    }
  } catch {
    // Older and portable versions use the shared directory.
  }
  return root;
}

function getDefaultStatePath(env = process.env, homeDir = os.homedir()) {
  return path.join(getTypeMateDataDir(env, homeDir), "state.json");
}

function getDefaultNamesPath(env = process.env, homeDir = os.homedir()) {
  return path.join(getTypeMateDataDir(env, homeDir), "names.txt");
}

function getExtensionActiveMarkerPath(env = process.env, homeDir = os.homedir()) {
  return path.join(getTypeMateDataDir(env, homeDir), "vscode-extension-active.json");
}

function writeExtensionActiveMarker(version, env = process.env, homeDir = os.homedir(), requestQueue = true) {
  const markerPath = getExtensionActiveMarkerPath(env, homeDir);
  if (!requestQueue) {
    try {
      const current = JSON.parse(fs.readFileSync(markerPath, "utf8"));
      if (current?.pid !== process.pid) return;
    } catch {
      // Publish the inactive marker if no other host owns it yet.
    }
  }
  fs.mkdirSync(path.dirname(markerPath), { recursive: true });
  const marker = { version, activatedAt: new Date().toISOString(), pid: process.pid, requestQueue };
  const temporary = `${markerPath}.${process.pid}.tmp`;
  try {
    fs.writeFileSync(temporary, JSON.stringify(marker, null, 2) + "\n", "utf8");
    fs.renameSync(temporary, markerPath);
  } finally {
    try { fs.unlinkSync(temporary); } catch {}
  }
}

function clearExtensionActiveMarker(env = process.env, homeDir = os.homedir()) {
  const markerPath = getExtensionActiveMarkerPath(env, homeDir);
  try {
    const marker = JSON.parse(fs.readFileSync(markerPath, "utf8"));
    if (marker?.pid === process.pid) {
      fs.unlinkSync(markerPath);
    }
  } catch {
    // Best effort during deactivate.
  }
}

function readExtensionActiveMarker(env = process.env, homeDir = os.homedir()) {
  const markerPath = getExtensionActiveMarkerPath(env, homeDir);
  try {
    if (!fs.existsSync(markerPath)) {
      return { version: "", activatedAt: "" };
    }
    const parsed = JSON.parse(fs.readFileSync(markerPath, "utf8"));
    return {
      version: typeof parsed.version === "string" ? parsed.version : "",
      activatedAt: typeof parsed.activatedAt === "string" ? parsed.activatedAt : "",
    };
  } catch {
    return { version: "", activatedAt: "" };
  }
}

function readSageReadyMarker(env = process.env, homeDir = os.homedir()) {
  const markerPath = path.join(getTypeMateDataDir(env, homeDir), "Sage", "sage.ready");
  try {
    if (!fs.existsSync(markerPath)) {
      return { python: "", model: "", readyAt: "" };
    }
    const marker = { python: "", model: "", readyAt: "" };
    for (const line of fs.readFileSync(markerPath, "utf8").replace(/^\uFEFF/u, "").split(/\r?\n/u)) {
      if (line.startsWith("python=")) {
        marker.python = line.slice(7).trim();
      } else if (line.startsWith("model=")) {
        marker.model = line.slice(6).trim();
      } else if (line.startsWith("readyAt=")) {
        marker.readyAt = line.slice(8).trim();
      }
    }
    return marker;
  } catch {
    return { python: "", model: "", readyAt: "" };
  }
}

function getSagePythonCommand(env = process.env, homeDir = os.homedir()) {
  const marker = readSageReadyMarker(env, homeDir);
  if (marker.python) {
    return marker.python;
  }
  if (env.TYPEMATE_PYTHON) {
    return env.TYPEMATE_PYTHON;
  }
  return "";
}

function readSageServerEndpoint(env = process.env, homeDir = os.homedir()) {
  const endpointPath = path.join(getTypeMateDataDir(env, homeDir), "Sage", "server.endpoint.json");
  try {
    if (!fs.existsSync(endpointPath)) {
      return null;
    }
    const payload = JSON.parse(fs.readFileSync(endpointPath, "utf8"));
    if (!payload || typeof payload !== "object") {
      return null;
    }
    const port = Number(payload.port) || 0;
    if (!port) {
      return null;
    }
    return {
      host: String(payload.host || "127.0.0.1"),
      port,
      token: String(payload.token || ""),
      pid: Number(payload.pid) || 0,
      model: String(payload.model || ""),
    };
  } catch {
    return null;
  }
}

module.exports = {
  expandPath,
  getTypeMateDataDir,
  getTypeMateRuntimeDir,
  getDefaultStatePath,
  getDefaultNamesPath,
  getExtensionActiveMarkerPath,
  writeExtensionActiveMarker,
  clearExtensionActiveMarker,
  readExtensionActiveMarker,
  readSageReadyMarker,
  getSagePythonCommand,
  readSageServerEndpoint,
};
