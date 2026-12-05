const net = require("net");
const { spawn } = require("child_process");
const fs = require("fs");
const path = require("path");
const {
  getTypeMateDataDir,
  getTypeMateRuntimeDir,
  readSageServerEndpoint,
} = require("./typemate-paths");

const DEFAULT_MODEL_ID = "ai-forever/sage-fredt5-distilled-95m";
const SAGE_REQUEST_PRIORITY_BACKGROUND = 10;
const DEFAULT_SAGE_REQUEST_TIMEOUT_MS = 45000;
const DEFAULT_SAGE_BATCH_SIZE = 1;
const MIN_SAGE_BATCH_SIZE = 1;
const MAX_SAGE_BATCH_SIZE = 32;
const DEFAULT_SAGE_THREADS = "auto";
const DEFAULT_SAGE_PROCESS_PRIORITY = "normal";
const SAGE_TIER_ACCURATE = "accurate";
const SAGE_STARTUP_WAIT_MS = 300000;
const SAGE_COLD_START_WAIT_MS = 180000;

let serviceState = {
  ready: false,
  nextRequestId: 1,
  starting: null,
  modelId: DEFAULT_MODEL_ID,
  batchSize: DEFAULT_SAGE_BATCH_SIZE,
  threads: DEFAULT_SAGE_THREADS,
  processPriority: DEFAULT_SAGE_PROCESS_PRIORITY,
  pythonCommand: "",
  scriptPath: "",
  onReadyListeners: new Set(),
  useTcp: false,
  tcpEndpoint: null,
  child: null,
  stopGeneration: 0,
  lastReadyAt: 0,
};

const sageRequestQueue = [];
let sageRequestActive = 0;
const SAGE_MAX_CONCURRENT = 1;

function clearQueuedSageRequests(error = new Error("Sage service was stopped.")) {
  while (sageRequestQueue.length) {
    const item = sageRequestQueue.shift();
    try {
      item.reject(error);
    } catch {
      // ignore rejected queue listeners
    }
  }
}

function enqueueSageRequest(work, priority = SAGE_REQUEST_PRIORITY_BACKGROUND) {
  return new Promise((resolve, reject) => {
    const item = { work, resolve, reject, priority: Number(priority) || 0 };
    const index = sageRequestQueue.findIndex((queued) => queued.priority < item.priority);
    if (index < 0) {
      sageRequestQueue.push(item);
    } else {
      sageRequestQueue.splice(index, 0, item);
    }
    pumpSageRequestQueue();
  });
}

function pumpSageRequestQueue() {
  while (sageRequestActive < SAGE_MAX_CONCURRENT && sageRequestQueue.length) {
    const item = sageRequestQueue.shift();
    sageRequestActive += 1;
    Promise.resolve()
      .then(() => item.work())
      .then(item.resolve, item.reject)
      .finally(() => {
        sageRequestActive -= 1;
        pumpSageRequestQueue();
      });
  }
}

function invalidateTcpEndpoint() {
  serviceState.ready = false;
  serviceState.useTcp = false;
  serviceState.tcpEndpoint = null;
}

function isInvalidTcpTokenResponse(response) {
  return !!(response && !response.ok && /invalid token/i.test(String(response.error || "")));
}

function configureSageCorrectionService(config = {}) {
  if (config.modelId) {
    serviceState.modelId = config.modelId;
  }
  if (config.batchSize !== undefined) {
    serviceState.batchSize = resolveSageBatchSize(config.batchSize);
  }
  if (config.threads !== undefined) {
    serviceState.threads = resolveSageThreads(config.threads);
  }
  if (config.processPriority !== undefined) {
    serviceState.processPriority = normalizeSageProcessPriority(config.processPriority);
  }
  if (config.pythonCommand) {
    serviceState.pythonCommand = config.pythonCommand;
  }
  if (config.scriptPath) {
    serviceState.scriptPath = config.scriptPath;
  }
  if (typeof config.onServiceReady === "function") {
    serviceState.onReadyListeners.add(config.onServiceReady);
  }
}

function notifySageServiceReady() {
  for (const listener of serviceState.onReadyListeners) {
    try {
      listener();
    } catch (error) {
      console.warn("TypeMate Sage: onServiceReady listener failed", error);
    }
  }
}

function resolvePythonCommand(configured) {
  if (configured) {
    return configured;
  }
  if (process.env.TYPEMATE_PYTHON) {
    return process.env.TYPEMATE_PYTHON;
  }
  return process.platform === "win32" ? "pyw -3" : "python3";
}

function resolveServerScript(configured) {
  if (configured && fs.existsSync(configured)) {
    return configured;
  }
  const runtimeScript = path.join(getTypeMateRuntimeDir(), "scripts", "sage-correction-server.py");
  if (fs.existsSync(runtimeScript)) {
    return runtimeScript;
  }
  return path.join(__dirname, "..", "..", "..", "scripts", "sage-correction-server.py");
}

function resolveSageEndpointFilePath() {
  return path.join(getTypeMateDataDir(), "Sage", "server.endpoint.json");
}

function resolveSageStartingFilePath() {
  return path.join(getTypeMateDataDir(), "Sage", "server.starting.json");
}

function isProcessAlive(pid) {
  const numericPid = Number(pid) || 0;
  if (!numericPid) {
    return false;
  }
  try {
    process.kill(numericPid, 0);
    return true;
  } catch {
    return false;
  }
}

function readSageStartingLock() {
  const startingPath = resolveSageStartingFilePath();
  try {
    if (!fs.existsSync(startingPath)) {
      return null;
    }
    const payload = JSON.parse(fs.readFileSync(startingPath, "utf8"));
    if (!payload || typeof payload !== "object") {
      return null;
    }
    const pid = Number(payload.pid) || 0;
    if (!pid || !isProcessAlive(pid)) {
      try {
        fs.unlinkSync(startingPath);
      } catch {
        // Stale lock cleanup is best-effort.
      }
      return null;
    }
    return {
      pid,
      model: String(payload.model || ""),
      startedAt: String(payload.startedAt || ""),
    };
  } catch {
    return null;
  }
}

function clearSageStartingLock() {
  try {
    fs.unlinkSync(resolveSageStartingFilePath());
  } catch {
    // ignore missing lock
  }
}

function splitCommandLine(value) {
  const text = String(value || "").trim();
  if (!text) {
    return [];
  }
  const parts = [];
  const pattern = /"([^"]*)"|'([^']*)'|[^\s]+/gu;
  let match;
  while ((match = pattern.exec(text))) {
    parts.push(match[1] ?? match[2] ?? match[0]);
  }
  return parts;
}

function resolvePythonSpawnParts(configured) {
  const command = resolvePythonCommand(configured);
  if (command && fs.existsSync(command)) {
    return [resolveWindowedPythonExecutable(command)];
  }
  const parts = splitCommandLine(command);
  if (parts.length) {
    return [resolveWindowedPythonExecutable(parts[0]), ...parts.slice(1)];
  }
  return process.platform === "win32" ? ["pyw", "-3"] : ["python3"];
}

function resolveWindowedPythonExecutable(command) {
  if (process.platform !== "win32") {
    return command;
  }

  const value = String(command || "");
  const parsed = path.parse(value);
  const baseName = parsed.base.toLowerCase();
  const windowedName =
    baseName === "py.exe" || baseName === "py"
      ? "pyw.exe"
      : baseName === "python.exe" || baseName === "python"
        ? "pythonw.exe"
        : "";
  if (!windowedName) {
    return command;
  }

  if (path.isAbsolute(value)) {
    const candidate = path.join(parsed.dir, windowedName);
    return fs.existsSync(candidate) ? candidate : command;
  }

  return windowedName.replace(/\.exe$/iu, "");
}

function resolveSageBatchSize(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return DEFAULT_SAGE_BATCH_SIZE;
  }
  return Math.max(MIN_SAGE_BATCH_SIZE, Math.min(MAX_SAGE_BATCH_SIZE, Math.floor(parsed)));
}

function resolveSageThreads(value) {
  const text = String(value || DEFAULT_SAGE_THREADS).trim().toLowerCase();
  if (!text || text === "auto") {
    return DEFAULT_SAGE_THREADS;
  }
  if (text === "all" || text === "max") {
    return "max";
  }
  const parsed = Number.parseInt(text, 10);
  return Number.isFinite(parsed) && parsed > 0 ? String(parsed) : DEFAULT_SAGE_THREADS;
}

function normalizeSageProcessPriority(value) {
  const text = String(value || DEFAULT_SAGE_PROCESS_PRIORITY).trim().toLowerCase();
  if (text === "idle") {
    return "idle";
  }
  if (text === "normal") {
    return "normal";
  }
  return DEFAULT_SAGE_PROCESS_PRIORITY;
}

function applyWindowsSageProcessPriority(child, priority = DEFAULT_SAGE_PROCESS_PRIORITY) {
  if (process.platform !== "win32" || !child || !child.pid) {
    return;
  }
  applyWindowsSageProcessPriorityToPid(child.pid, priority);
}

function applyWindowsSageProcessPriorityToPid(pid, priority = DEFAULT_SAGE_PROCESS_PRIORITY) {
  if (process.platform !== "win32") {
    return;
  }
  const numericPid = Number(pid) || 0;
  if (!numericPid) {
    return;
  }
  const normalized = normalizeSageProcessPriority(priority);
  const priorityClass = normalized === "idle" ? "Idle" : normalized === "belowNormal" ? "BelowNormal" : "Normal";
  const command = `$p = Get-Process -Id ${numericPid} -ErrorAction SilentlyContinue; if ($p) { $p.PriorityClass = '${priorityClass}' }`;
  try {
    const prioritySetter = spawn("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", command], {
      windowsHide: true,
      stdio: "ignore",
    });
    prioritySetter.unref();
  } catch {
    // Process priority is a best-effort responsiveness guard.
  }
}

function killSharedSageServerProcess(pid) {
  const numericPid = Number(pid) || 0;
  if (!numericPid) {
    return;
  }
  try {
    process.kill(numericPid);
  } catch {
    if (process.platform === "win32") {
      try {
        spawn("taskkill", ["/PID", String(numericPid), "/F"], { windowsHide: true, stdio: "ignore" }).unref();
      } catch {
        // Best-effort recovery from a stuck CUDA generate.
      }
    }
  }
}

function bounceSharedSageServerAfterStuckRequest() {
  const endpoint = readSageServerEndpoint() || serviceState.tcpEndpoint || {};
  const starting = readSageStartingLock();
  const pid =
    Number(endpoint.pid) ||
    (starting && starting.pid) ||
    (serviceState.child && serviceState.child.pid) ||
    0;
  if (pid) {
    killSharedSageServerProcess(pid);
  }
  if (serviceState.child && (!pid || serviceState.child.pid === pid)) {
    serviceState.child = null;
  }
  try {
    fs.unlinkSync(resolveSageEndpointFilePath());
  } catch {
    // Endpoint file may already be gone.
  }
  clearSageStartingLock();
  invalidateTcpEndpoint();
}

function listSageServerPids() {
  if (process.platform !== "win32") {
    const child = serviceState.child;
    return child && child.pid ? [child.pid] : [];
  }
  try {
    const { execFileSync } = require("child_process");
    const output = execFileSync(
      "powershell",
      [
        "-NoProfile",
        "-Command",
        "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'sage-correction-server' } | Select-Object -ExpandProperty ProcessId",
      ],
      { encoding: "utf8", windowsHide: true, timeout: 4000 },
    );
    return String(output || "")
      .split(/\r?\n/u)
      .map((line) => Number(line.trim()) || 0)
      .filter((pid) => pid > 0);
  } catch {
    return [];
  }
}

function findLiveForeignSageServerPid() {
  const ownPid = serviceState.child && serviceState.child.pid ? Number(serviceState.child.pid) : 0;
  for (const pid of listSageServerPids()) {
    if (pid && pid !== ownPid && isProcessAlive(pid)) {
      return pid;
    }
  }
  return 0;
}

async function startSharedSageServer(stopGeneration = serviceState.stopGeneration) {
  const scriptPath = resolveServerScript(serviceState.scriptPath);
  if (!scriptPath || !fs.existsSync(scriptPath)) {
    return false;
  }

  // Another TypeMate process (AHK or a prior editor host) may already be loading.
  // Wait for that instance instead of spawning a second 1–3GB model copy.
  const existingStarter = readSageStartingLock();
  if (existingStarter) {
    return waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
  }
  if (await tryAttachSharedServer(stopGeneration)) {
    return true;
  }
  const foreignPid = findLiveForeignSageServerPid();
  if (foreignPid) {
    return waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
  }

  try {
    const endpointPath = resolveSageEndpointFilePath();
    const endpoint = readSageServerEndpoint();
    if (endpoint && endpoint.pid && isProcessAlive(endpoint.pid)) {
      return waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
    }
    // Never delete a live peer's starting lock — that used to unlock a second
    // 1–3GB model load racing the first.
    if (readSageStartingLock() || findLiveForeignSageServerPid()) {
      return waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
    }
    try {
      fs.unlinkSync(endpointPath);
    } catch {
      // Ignore missing or locked stale endpoint files.
    }
    spawnSharedSageServerProcess(scriptPath, endpointPath);
  } catch (error) {
    console.warn("TypeMate Sage: failed to start shared server", error);
    return false;
  }

  return waitForSharedServer(SAGE_COLD_START_WAIT_MS, 500, stopGeneration);
}

function spawnSharedSageServerProcess(scriptPath, endpointFilePath = resolveSageEndpointFilePath()) {
  const modelId = serviceState.modelId;
  const threads = resolveSageThreads(serviceState.threads);
  fs.mkdirSync(path.dirname(endpointFilePath), { recursive: true });
  const options = {
    cwd: path.dirname(scriptPath),
    env: {
      ...process.env,
      TYPEMATE_SAGE_MODEL: modelId,
      TYPEMATE_SAGE_THREADS: threads,
      PYTHONUTF8: "1",
      PYTHONIOENCODING: "utf-8",
    },
    detached: process.platform !== "win32",
    windowsHide: true,
    stdio: "ignore",
  };
  const args = [
    scriptPath,
    "--serve",
    "--endpoint-file",
    endpointFilePath,
    "--model",
    modelId,
    "--threads",
    threads,
  ];
  const parts = resolvePythonSpawnParts(serviceState.pythonCommand || process.env.TYPEMATE_PYTHON || "");
  const child = spawn(parts[0], [...parts.slice(1), ...args], options);
  serviceState.child = child;
  applyWindowsSageProcessPriority(child, serviceState.processPriority);
  child.once("exit", () => {
    if (serviceState.child === child) {
      serviceState.child = null;
    }
  });
  child.unref();
  return child;
}

function readTcpLine(socket, timeoutMs) {
  return new Promise((resolve, reject) => {
    let buffer = "";
    const timer = setTimeout(() => {
      socket.destroy();
      reject(new Error("Sage request timed out."));
    }, timeoutMs);
    const onData = (chunk) => {
      buffer += String(chunk);
      if (!buffer.includes("\n")) {
        return;
      }
      clearTimeout(timer);
      socket.off("error", onError);
      try {
        resolve(JSON.parse(buffer.split("\n")[0]));
      } catch (error) {
        reject(error);
      }
    };
    const onError = (error) => {
      clearTimeout(timer);
      reject(error);
    };
    socket.on("data", onData);
    socket.on("error", onError);
  });
}

function pingTcpEndpoint(endpoint, timeoutMs = 4000) {
  return new Promise((resolve) => {
    const host = endpoint.host || "127.0.0.1";
    const port = Number(endpoint.port) || 0;
    if (!port) {
      resolve(false);
      return;
    }
    const socket = net.createConnection({ host, port }, () => {
      socket.write(`${JSON.stringify({ id: "ping", action: "ping", token: endpoint.token || "" })}\n`);
    });
    readTcpLine(socket, timeoutMs)
      .then((response) => resolve(!!(response && response.ok && response.ready)))
      .catch(() => resolve(false))
      .finally(() => {
        try {
          socket.end();
        } catch {
          // ignore
        }
      });
  });
}

function requestSageViaTcp(endpoint, payload, timeoutMs = 45000) {
  return new Promise((resolve, reject) => {
    const host = endpoint.host || "127.0.0.1";
    const port = Number(endpoint.port) || 0;
    if (!port) {
      reject(new Error("Sage endpoint is missing a valid port."));
      return;
    }
    const socket = net.createConnection({ host, port }, () => {
      socket.write(`${JSON.stringify({ ...payload, token: endpoint.token || "" })}\n`);
    });
    readTcpLine(socket, timeoutMs)
      .then(resolve)
      .catch(reject)
      .finally(() => {
        try {
          socket.end();
        } catch {
          // ignore
        }
      });
  }).catch((error) => {
    const message = error && error.message ? String(error.message) : String(error || "");
    if (/timed out|timeout/i.test(message)) {
      // Client abort cannot cancel CUDA generate; bounce the worker or the
      // next batches wait behind a zombie inference under the TCP lock.
      bounceSharedSageServerAfterStuckRequest();
    } else if (/ECONNRESET|ECONNREFUSED|EPIPE|closed/i.test(message)) {
      invalidateTcpEndpoint();
    }
    return { ok: false, error: message };
  });
}

function sendRawSageTcpLine(endpoint, line, timeoutMs = 2000) {
  return new Promise((resolve) => {
    const host = endpoint.host || "127.0.0.1";
    const port = Number(endpoint.port) || 0;
    if (!port) {
      resolve(false);
      return;
    }
    const socket = net.createConnection({ host, port }, () => {
      socket.write(`${line}\n`);
    });
    readTcpLine(socket, timeoutMs)
      .then((response) => resolve(!!(response && response.ok)))
      .catch(() => resolve(false))
      .finally(() => {
        try {
          socket.end();
        } catch {
          // ignore
        }
      });
  });
}

function killChildProcessTree(child) {
  if (!child || !child.pid) {
    return;
  }
  try {
    if (process.platform === "win32") {
      const killer = spawn("taskkill", ["/PID", String(child.pid), "/T", "/F"], {
        windowsHide: true,
        stdio: "ignore",
      });
      killer.unref();
      return;
    }
    child.kill("SIGTERM");
  } catch {
    try {
      child.kill();
    } catch {
      // ignore kill failures
    }
  }
}

async function stopSageCorrectionService() {
  serviceState.stopGeneration += 1;
  const child = serviceState.child;
  const endpoint = serviceState.tcpEndpoint || readSageServerEndpoint();
  const starting = readSageStartingLock();
  serviceState.ready = false;
  serviceState.starting = null;
  serviceState.useTcp = false;
  serviceState.tcpEndpoint = null;
  serviceState.child = null;
  clearQueuedSageRequests();
  if (endpoint && endpoint.port) {
    await sendRawSageTcpLine(endpoint, "__shutdown__", 2000);
  }
  killChildProcessTree(child);
  if (starting && starting.pid) {
    killSharedSageServerProcess(starting.pid);
  }
  clearSageStartingLock();
}

async function waitForSharedServer(maxWaitMs = 60000, intervalMs = 500, stopGeneration = serviceState.stopGeneration) {
  const deadline = Date.now() + Math.max(0, Number(maxWaitMs) || 0);
  while (Date.now() < deadline && serviceState.stopGeneration === stopGeneration) {
    if (await tryAttachSharedServer(stopGeneration)) {
      return true;
    }
    await new Promise((resolve) => setTimeout(resolve, Math.max(100, Number(intervalMs) || 500)));
  }
  return false;
}

function scheduleBackgroundSharedServerAttach(maxWaitMs = 120000, stopGeneration = serviceState.stopGeneration) {
  void waitForSharedServer(maxWaitMs, 500, stopGeneration).then((attached) => {
    if (attached && serviceState.stopGeneration === stopGeneration) {
      notifySageServiceReady();
    }
  });
}

async function tryAttachSharedServer(stopGeneration = serviceState.stopGeneration) {
  const endpoint = readSageServerEndpoint();
  if (!endpoint || !endpoint.port) {
    return false;
  }
  const alive = await pingTcpEndpoint(endpoint);
  if (serviceState.stopGeneration !== stopGeneration) {
    return false;
  }
  if (!alive) {
    return false;
  }
  const wasReady = serviceState.ready;
  const endpointChanged =
    !serviceState.tcpEndpoint ||
    serviceState.tcpEndpoint.port !== endpoint.port ||
    serviceState.tcpEndpoint.token !== endpoint.token;
  serviceState.useTcp = true;
  serviceState.tcpEndpoint = endpoint;
  serviceState.ready = true;
  serviceState.lastReadyAt = Date.now();
  if (endpoint.pid) {
    applyWindowsSageProcessPriorityToPid(endpoint.pid, serviceState.processPriority);
  }
  if (!wasReady || endpointChanged) {
    notifySageServiceReady();
  }
  return true;
}

function ensureSageCorrectionService() {
  if (serviceState.ready) {
    if (serviceState.useTcp) {
      const endpoint = readSageServerEndpoint();
      if (!endpoint || !endpoint.port) {
        invalidateTcpEndpoint();
        return ensureSageCorrectionService();
      }
      serviceState.tcpEndpoint = endpoint;
      // Skip frequent pings while the model is busy; a 4s ping during a long
      // generate used to mark a healthy server as dead and restart mid-scan.
      if (Date.now() - (serviceState.lastReadyAt || 0) < 20000) {
        return Promise.resolve(true);
      }
      return pingTcpEndpoint(endpoint).then((alive) => {
        if (alive) {
          serviceState.lastReadyAt = Date.now();
          return true;
        }
        invalidateTcpEndpoint();
        return ensureSageCorrectionService();
      });
    }
    serviceState.ready = false;
  }
  if (serviceState.starting) {
    return serviceState.starting;
  }

  serviceState.starting = (async () => {
    const stopGeneration = serviceState.stopGeneration;
    if (await tryAttachSharedServer(stopGeneration)) {
      serviceState.starting = null;
      return true;
    }

    const starter = readSageStartingLock();
    if (starter) {
      const attached = await waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
      serviceState.starting = null;
      return attached;
    }
    if (findLiveForeignSageServerPid()) {
      const attached = await waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
      serviceState.starting = null;
      return attached;
    }

    for (let attempt = 0; attempt < 16 && serviceState.stopGeneration === stopGeneration; attempt += 1) {
      await new Promise((resolve) => setTimeout(resolve, 500));
      if (await tryAttachSharedServer(stopGeneration)) {
        serviceState.starting = null;
        return true;
      }
      if (readSageStartingLock() || findLiveForeignSageServerPid()) {
        const attached = await waitForSharedServer(SAGE_STARTUP_WAIT_MS, 500, stopGeneration);
        serviceState.starting = null;
        return attached;
      }
    }
    if (serviceState.stopGeneration !== stopGeneration) {
      serviceState.starting = null;
      return false;
    }
    if (await startSharedSageServer(stopGeneration)) {
      serviceState.starting = null;
      return true;
    }
    scheduleBackgroundSharedServerAttach(SAGE_STARTUP_WAIT_MS, stopGeneration);
    serviceState.starting = null;
    return false;
  })();

  return serviceState.starting;
}

function getSageRequestTimeoutMs(config) {
  const configured = config
    ? Number(config.get("sageCorrectionTimeoutMs", DEFAULT_SAGE_REQUEST_TIMEOUT_MS))
    : DEFAULT_SAGE_REQUEST_TIMEOUT_MS;
  return Number.isFinite(configured) && configured >= 10000 ? configured : DEFAULT_SAGE_REQUEST_TIMEOUT_MS;
}

function getSageBatchSize(config) {
  const configured = config
    ? config.get("sageBatchSize", serviceState.batchSize || DEFAULT_SAGE_BATCH_SIZE)
    : serviceState.batchSize;
  return resolveSageBatchSize(configured);
}

function requestSageCorrections(texts, timeoutMs = DEFAULT_SAGE_REQUEST_TIMEOUT_MS, priority = SAGE_REQUEST_PRIORITY_BACKGROUND) {
  const items = Array.isArray(texts) ? texts.map((item) => String(item || "")) : [];
  if (!items.length) {
    return Promise.resolve([]);
  }

  return enqueueSageRequest(async () => {
    if (items.length === 1) {
      return requestSageCorrection(
        { action: "correct", text: items[0], tier: SAGE_TIER_ACCURATE },
        timeoutMs,
        true,
        false,
      ).then((result) => [result]);
    }

    const chunkSize = resolveSageBatchSize(serviceState.batchSize);
    const results = [];
    for (let index = 0; index < items.length; index += chunkSize) {
      const chunk = items.slice(index, index + chunkSize);
      const batch = await requestSageCorrection(
        { action: "correct_batch", texts: chunk, tier: SAGE_TIER_ACCURATE },
        timeoutMs,
        true,
        false,
      );
      if (batch && batch.ok && Array.isArray(batch.results) && batch.results.length === chunk.length) {
        results.push(...batch.results);
        continue;
      }
      for (const text of chunk) {
        results.push(
          await requestSageCorrection(
            { action: "correct", text, tier: SAGE_TIER_ACCURATE },
            timeoutMs,
            true,
            false,
          ),
        );
      }
    }
    return results;
  }, priority);
}

function requestSageCorrection(
  payload,
  timeoutMs = DEFAULT_SAGE_REQUEST_TIMEOUT_MS,
  allowTokenRetry = true,
  useQueue = true,
  priority = SAGE_REQUEST_PRIORITY_BACKGROUND,
) {
  const effectivePayload = payload && payload.tier ? payload : { ...payload, tier: SAGE_TIER_ACCURATE };
  const run = () =>
    ensureSageCorrectionService().then(async (ready) => {
      if (!ready) {
        return { ok: false, error: "Sage service is not ready." };
      }

      if (serviceState.useTcp && serviceState.tcpEndpoint) {
        const id = `req-${serviceState.nextRequestId++}`;
        const response = await requestSageViaTcp(serviceState.tcpEndpoint, { ...effectivePayload, id }, timeoutMs);
        if (response && response.ok) {
          serviceState.lastReadyAt = Date.now();
        }
        if (allowTokenRetry && isInvalidTcpTokenResponse(response)) {
          invalidateTcpEndpoint();
          const reattached = await ensureSageCorrectionService();
          if (reattached && serviceState.useTcp && serviceState.tcpEndpoint) {
            const retryId = `req-${serviceState.nextRequestId++}`;
            const retryResponse = await requestSageViaTcp(
              serviceState.tcpEndpoint,
              { ...effectivePayload, id: retryId },
              timeoutMs,
            );
            if (retryResponse && retryResponse.ok) {
              serviceState.lastReadyAt = Date.now();
            }
            return retryResponse;
          }
        }
        return response;
      }

      return { ok: false, error: "Sage service is not ready." };
    });

  if (!useQueue) {
    return run();
  }
  return enqueueSageRequest(run, priority);
}

function disposeSageCorrectionService() {
  void stopSageCorrectionService();
}

module.exports = {
  SAGE_REQUEST_PRIORITY_BACKGROUND,
  DEFAULT_SAGE_REQUEST_TIMEOUT_MS,
  DEFAULT_SAGE_BATCH_SIZE,
  getSageRequestTimeoutMs,
  getSageBatchSize,
  configureSageCorrectionService,
  ensureSageCorrectionService,
  stopSageCorrectionService,
  requestSageCorrection,
  requestSageCorrections,
  bounceSharedSageServerAfterStuckRequest,
  disposeSageCorrectionService,
};
