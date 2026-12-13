const fs = require("fs");
const crypto = require("crypto");
const http = require("http");
const https = require("https");
const path = require("node:path");
const vscode = require("vscode");
const { parseVlcStatus, parseVlcPlaylistCurrentItem } = require("./typemate-process");
const {
  getTranscriptLinkedJobs,
  hasExactVlcMediaIdentity,
  mediaIdentityForVlcStatus,
  normalizeMediaPath,
} = require("./typemate-status");
const { findSubtitleBlockIndex, prepareSubtitleCommasForTyping } = require("./srt-parse");
const { isSubtitleGap } = require("./subtitle-word-timing");

const VLC_STATUS_CACHE_MS = 350;
const VLC_STATUS_PAUSED_CACHE_MS = 750;
const VLC_STATUS_UNAVAILABLE_CACHE_MS = 1500;
const VLC_STATUS_MAX_BODY_CHARS = 65536;
// Keep aligned with INLINE_COMPLETION_CONTEXT_CACHE_MS in inline-completion-provider.js.
const CACHED_VLC_SUBTITLE_CONTEXT_MAX_AGE_MS = 10000;
const VLC_NEW_SESSION_SETTLE_MS = 2500;
const VLC_SESSION_CONTINUITY_MS = 300;

let contextConfig = {
  getDefaultStatePath: () => "",
  expandPath: (value) => String(value || ""),
  resolveAutocompleteJob: () => null,
  getActiveStateJob: () => null,
  getSubtitleWordsNearTime: () => [],
  getSubtitleWordsNearTimeWithAdjacentBlocksOnPause: () => [],
  getSubtitleWordsNearTimeWithPreviousContext: () => [],
  parseSrt: () => [],
};

let cachedState = null;
let cachedStatePath = "";
let cachedStateFingerprint = "";
let cachedStateMtimeMs = -1;
let cachedStateSize = -1;
let cachedAutocompleteJob = null;
let cachedSubtitle = null;
let cachedSubtitlePath = "";
let cachedSubtitleMtimeMs = -1;
let cachedSubtitleSize = -1;
let cachedSubtitleRevision = "";
let cachedVlcStatus = createUnavailableVlcStatus();
let pendingVlcStatusPromise = null;
let pendingVlcStatusKey = "";
let vlcStatusObservationRevision = 0;
let latestVlcStatusRequestRevision = 0;
let desiredVlcStatusCacheKey = "";
let acceptedVlcSessionKey = "";
let pendingVlcSession = null;
let cachedSubtitleContextForStatus = null;
let cachedSubtitleContextForStatusKey = "";

function configureVlcSubtitleContext(config = {}) {
  contextConfig = { ...contextConfig, ...config };
  cachedAutocompleteJob = null;
}

function clearVlcSubtitleFileCaches() {
  cachedState = null;
  cachedStatePath = "";
  cachedStateFingerprint = "";
  cachedStateMtimeMs = -1;
  cachedStateSize = -1;
  cachedAutocompleteJob = null;
  cachedSubtitle = null;
  cachedSubtitlePath = "";
  cachedSubtitleMtimeMs = -1;
  cachedSubtitleSize = -1;
  cachedSubtitleRevision = "";
  cachedSubtitleContextForStatus = null;
  cachedSubtitleContextForStatusKey = "";
}

function clearVlcStatusCache(preserveSessionStability = false) {
  cachedVlcStatus = createUnavailableVlcStatus();
  latestVlcStatusRequestRevision = ++vlcStatusObservationRevision;
  desiredVlcStatusCacheKey = "";
  cachedSubtitleContextForStatus = null;
  cachedSubtitleContextForStatusKey = "";
  if (!preserveSessionStability) {
    acceptedVlcSessionKey = "";
    pendingVlcSession = null;
  }
}

function vlcSessionKey(status = {}) {
  const mediaIdentity = String(status.mediaIdentity || mediaIdentityForVlcStatus(status));
  const playlistId = String(status.playlistId || "").trim();
  return mediaIdentity && playlistId ? `${mediaIdentity}|${playlistId}` : "";
}

function observeVlcSessionStability(status, now = Date.now()) {
  const key = vlcSessionKey(status);
  if (!key || status.available === false || status.mediaIdentityExact === false) {
    return false;
  }
  if (acceptedVlcSessionKey && key === acceptedVlcSessionKey) {
    pendingVlcSession = null;
    return true;
  }

  const currentTime = Number(status.time);
  const currentState = String(status.state || "").toLowerCase();
  if (!pendingVlcSession || pendingVlcSession.key !== key) {
    pendingVlcSession = {
      key,
      firstSeenAt: now,
      continuousSince: now,
      lastSeenAt: now,
      lastTime: currentTime,
      lastState: currentState,
    };
    return false;
  }

  const elapsedSeconds = Math.max(0, now - pendingVlcSession.lastSeenAt) / 1000;
  const expectedDelta = pendingVlcSession.lastState === "playing" ? elapsedSeconds : 0;
  const actualDelta = currentTime - pendingVlcSession.lastTime;
  const discontinuity =
    !Number.isFinite(currentTime) ||
    currentTime < 0 ||
    (currentState !== "playing" && currentState !== "paused") ||
    currentState !== pendingVlcSession.lastState ||
    Math.abs(actualDelta - expectedDelta) > 1.5;
  if (discontinuity) {
    pendingVlcSession.continuousSince = now;
  }
  pendingVlcSession.lastSeenAt = now;
  pendingVlcSession.lastTime = currentTime;
  pendingVlcSession.lastState = currentState;

  if (
    now - pendingVlcSession.firstSeenAt < VLC_NEW_SESSION_SETTLE_MS ||
    now - pendingVlcSession.continuousSince < VLC_SESSION_CONTINUITY_MS ||
    (currentState !== "playing" && currentState !== "paused")
  ) {
    return false;
  }
  acceptedVlcSessionKey = key;
  pendingVlcSession = null;
  return true;
}

function getStatePath() {
  const configuredPath = vscode.workspace.getConfiguration("typemate").get("statePath", "").trim();
  return configuredPath ? contextConfig.expandPath(configuredPath) : contextConfig.getDefaultStatePath();
}

function readTypeMateState() {
  return readTypeMateStateFromPath(getStatePath());
}

function readTypeMateStateFromPath(statePath) {
  try {
    const stat = fs.statSync(statePath);
    if (
      cachedState &&
      cachedStatePath === statePath &&
      cachedStateMtimeMs === stat.mtimeMs &&
      cachedStateSize === stat.size
    ) {
      return cachedState;
    }
    const contentBuffer = fs.readFileSync(statePath);
    const fingerprint = crypto.createHash("sha256").update(contentBuffer).digest("hex");
    if (cachedState && cachedStatePath === statePath && cachedStateFingerprint === fingerprint) {
      cachedStateMtimeMs = stat.mtimeMs;
      cachedStateSize = stat.size;
      return cachedState;
    }
    const content = contentBuffer.toString("utf8").replace(/^\uFEFF/, "");
    cachedState = JSON.parse(content);
    cachedStatePath = statePath;
    cachedStateFingerprint = fingerprint;
    cachedStateMtimeMs = stat.mtimeMs;
    cachedStateSize = stat.size;
    return cachedState;
  } catch {
    cachedState = null;
    cachedStatePath = statePath;
    cachedStateFingerprint = "";
    cachedStateMtimeMs = -1;
    cachedStateSize = -1;
    return null;
  }
}

function readSubtitle(subtitlePath, revision = "") {
  try {
    const stat = fs.statSync(subtitlePath);
    // Hot path: typing peeks the same SRT constantly. Trust mtime+size; only read/hash on change.
    if (
      cachedSubtitle &&
      cachedSubtitlePath === subtitlePath &&
      cachedSubtitleMtimeMs === stat.mtimeMs &&
      cachedSubtitleSize === stat.size
    ) {
      return cachedSubtitle;
    }
    const contentBuffer = fs.readFileSync(subtitlePath);
    const contentRevision = `sha256:${crypto.createHash("sha256").update(contentBuffer).digest("hex")}:${contentBuffer.length}`;
    if (
      cachedSubtitle &&
      cachedSubtitlePath === subtitlePath &&
      cachedSubtitleRevision === contentRevision
    ) {
      cachedSubtitleMtimeMs = stat.mtimeMs;
      cachedSubtitleSize = stat.size;
      return cachedSubtitle;
    }
    const content = contentBuffer.toString("utf8").replace(/^\uFEFF/, "");
    let disabledRules = new Set();
    const statePath = contextConfig.getDefaultStatePath?.();
    if (statePath) {
      try {
        disabledRules = new Set(fs.readFileSync(path.join(path.dirname(statePath), "punctuation_comma_disabled.txt"), "utf8")
          .split(/\r?\n/u).map((line) => line.trim()).filter(Boolean));
      } catch (error) {
        if (error.code !== "ENOENT") {
          // Keep source suggestions available even when local punctuation settings cannot be read.
          disabledRules = null;
        }
      }
    }
    const blocks = contextConfig.parseSrt(content);
    cachedSubtitle = {
      blocks: disabledRules ? prepareSubtitleCommasForTyping(blocks, disabledRules) : blocks,
      mtimeMs: stat.mtimeMs,
      size: contentBuffer.length,
      revision: contentRevision,
      stateRevision: String(revision || ""),
    };
    cachedSubtitlePath = subtitlePath;
    cachedSubtitleMtimeMs = stat.mtimeMs;
    cachedSubtitleSize = stat.size;
    cachedSubtitleRevision = contentRevision;
    return cachedSubtitle;
  } catch {
    cachedSubtitle = null;
    cachedSubtitlePath = subtitlePath;
    cachedSubtitleMtimeMs = -1;
    cachedSubtitleSize = -1;
    cachedSubtitleRevision = "";
    return null;
  }
}

function vlcStatusCacheTtlMs(status) {
  if (!status || status.available === false) {
    return VLC_STATUS_UNAVAILABLE_CACHE_MS;
  }
  const state = String(status.state || "").toLowerCase();
  if (state === "paused" || state === "stopped") {
    return VLC_STATUS_PAUSED_CACHE_MS;
  }
  return VLC_STATUS_CACHE_MS;
}

function peekCachedVlcStatus() {
  return cachedVlcStatus;
}

async function readVlcStatus(config, options = {}) {
  const now = Date.now();
  const statusUrl = config.get("vlcStatusUrl", "http://127.0.0.1:8080/requests/status.xml");
  const authHeader = config.get("vlcHttpAuthHeader", "Basic OjAwMDA=");
  const cacheKey = `${statusUrl}\n${authHeader || ""}`;
  desiredVlcStatusCacheKey = cacheKey;
  const forceRefresh = !!options.forceRefresh;
  const cacheTtlMs = vlcStatusCacheTtlMs(cachedVlcStatus);
  if (!forceRefresh && cachedVlcStatus.cacheKey === cacheKey && now - cachedVlcStatus.checkedAt < cacheTtlMs) {
    return cachedVlcStatus;
  }
  if (pendingVlcStatusPromise && pendingVlcStatusKey === cacheKey) {
    if (!forceRefresh) {
      return pendingVlcStatusPromise;
    }
    try {
      await pendingVlcStatusPromise;
    } catch {
      // A forced observation starts after any older in-flight request settles.
    }
    if (desiredVlcStatusCacheKey !== cacheKey) {
      return {
        ...createUnavailableVlcStatus(),
        checkedAt: Date.now(),
        cacheKey,
        observationRevision: vlcStatusObservationRevision,
      };
    }
  }
  return startVlcStatusRequest(statusUrl, authHeader, cacheKey, options);
}

function startVlcStatusRequest(statusUrl, authHeader, cacheKey, options = {}) {
  const requestRevision = ++vlcStatusObservationRevision;
  latestVlcStatusRequestRevision = requestRevision;
  pendingVlcStatusKey = cacheKey;
  const requestPromise = fetchVlcStatus(statusUrl, authHeader, options)
    .catch(() => ({ ...createUnavailableVlcStatus(), checkedAt: Date.now() }))
    .then((status) => {
      const observedStatus = {
        ...status,
        checkedAt: Date.now(),
        cacheKey,
        observationRevision: requestRevision,
      };
      const observationCurrent =
        requestRevision === latestVlcStatusRequestRevision && desiredVlcStatusCacheKey === cacheKey;
      observedStatus.observationCurrent = observationCurrent;
      observedStatus.mediaIdentity = mediaIdentityForVlcStatus(observedStatus);
      observedStatus.sessionStable = observationCurrent
        ? observeVlcSessionStability(observedStatus, observedStatus.checkedAt)
        : false;
      if (observationCurrent) {
        cachedVlcStatus = observedStatus;
      }
      return observedStatus;
    })
    .finally(() => {
      if (pendingVlcStatusPromise === requestPromise) {
        pendingVlcStatusPromise = null;
        pendingVlcStatusKey = "";
      }
    });
  pendingVlcStatusPromise = requestPromise;
  return requestPromise;
}

async function fetchVlcStatus(statusUrl, authHeader, options = {}) {
  const body = await fetchVlcXml(statusUrl, authHeader);
  if (body === null) {
    return createUnavailableVlcStatus();
  }
  const status = { available: true, ...parseVlcStatus(body) };
  const playlistId = String(status.playlistId || "").trim();
  if (!playlistId) {
    return { ...status, available: false, mediaIdentityExact: false };
  }
  let mediaPathKey = normalizeMediaPath(status.mediaPath || status.mediaUri || status.uri || "");
  if (!mediaPathKey) {
    const playlistIdentity = await readVlcPlaylistIdentity(statusUrl, authHeader, status, options);
    const playlistPathKey = normalizeMediaPath(playlistIdentity.mediaUri || "");
    if (String(playlistIdentity.playlistId || "").trim() !== playlistId || !playlistPathKey) {
      return { ...status, available: false, filename: "", mediaUri: "", mediaIdentityExact: false };
    }
    status.mediaUri = playlistIdentity.mediaUri;
    mediaPathKey = playlistPathKey;
    if (!status.filename && playlistIdentity.filename) {
      status.filename = playlistIdentity.filename;
    }
  }
  status.mediaIdentityExact = mediaPathKey !== "";
  return status;
}

function fetchVlcXml(requestUrl, authHeader) {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (value) => {
      if (settled) {
        return;
      }
      settled = true;
      resolve(value);
    };
    let url;
    try {
      url = new URL(requestUrl);
    } catch {
      finish(null);
      return;
    }
    if (url.protocol !== "http:" && url.protocol !== "https:") {
      finish(null);
      return;
    }
    const headers = {};
    if (authHeader) {
      headers.Authorization = authHeader;
    }
    const client = url.protocol === "https:" ? https : http;
    const request = client.get(
      {
        hostname: url.hostname,
        port: url.port || (url.protocol === "https:" ? 443 : 80),
        path: `${url.pathname}${url.search}`,
        headers,
        timeout: 350,
      },
      (response) => {
        if (Number(response.statusCode) < 200 || Number(response.statusCode) >= 300) {
          response.resume();
          finish(null);
          return;
        }
        let body = "";
        response.setEncoding("utf8");
        response.on("data", (chunk) => {
          if (body.length < VLC_STATUS_MAX_BODY_CHARS) {
            body += String(chunk).slice(0, VLC_STATUS_MAX_BODY_CHARS - body.length);
          }
        });
        response.on("end", () => finish(body));
        response.on("aborted", () => finish(null));
        response.on("error", () => finish(null));
        response.on("close", () => {
          if (!response.complete) {
            finish(null);
          }
        });
      },
    );
    request.on("timeout", () => {
      request.destroy();
      finish(null);
    });
    request.on("error", () => finish(null));
  });
}

async function readVlcPlaylistIdentity(statusUrl, authHeader, status, _options = {}) {
  const playlistUrl = vlcPlaylistUrlForStatusUrl(statusUrl);
  if (!playlistUrl) {
    return { playlistId: status.playlistId || "", filename: "", mediaUri: "" };
  }
  const playlistId = String(status.playlistId || "");
  const body = await fetchVlcXml(playlistUrl, authHeader);
  return body === null
    ? { playlistId, filename: "", mediaUri: "" }
    : parseVlcPlaylistCurrentItem(body, playlistId);
}

function vlcPlaylistUrlForStatusUrl(statusUrl) {
  try {
    const url = new URL(statusUrl);
    url.pathname = url.pathname.replace(/\/status\.xml$/iu, "/playlist.xml");
    if (!/\/playlist\.xml$/iu.test(url.pathname)) {
      return "";
    }
    return url.toString();
  } catch {
    return "";
  }
}

function createUnavailableVlcStatus() {
  return {
    available: false,
    mediaIdentityExact: false,
    sessionStable: false,
    observationCurrent: false,
    checkedAt: 0,
    cacheKey: "",
    observationRevision: 0,
    time: -1,
    filename: "",
    state: "",
    mediaIdentity: "",
  };
}

function resolveSubtitleContextJob(state, vlcStatus) {
  const mediaIdentity = mediaIdentityForVlcStatus(vlcStatus);
  if (!mediaIdentity) {
    return contextConfig.resolveAutocompleteJob(state, vlcStatus);
  }
  if (cachedAutocompleteJob?.state === state && cachedAutocompleteJob.mediaIdentity === mediaIdentity) {
    return cachedAutocompleteJob.job;
  }

  const job = contextConfig.resolveAutocompleteJob(state, vlcStatus);
  // The same parsed state can serve many playhead observations for one media item.
  cachedAutocompleteJob = { state, mediaIdentity, job };
  return job;
}

function getCurrentSubtitleContextForVlcStatus(vlcStatus, token) {
  const baseContext = subtitleContextEnvelope(vlcStatus);
  if (!baseContext.vlcAvailable) {
    return baseContext;
  }
  const state = readTypeMateState();
  const job = resolveSubtitleContextJob(state, vlcStatus);
  const subtitlePath = job && job.subtitlePath;
  if (!subtitlePath) {
    return {
      ...baseContext,
      job: job || null,
      contextStatus: !baseContext.vlcAvailable
        ? "unavailable"
        : baseContext.mediaIdentity
          ? "unmatched"
          : "unavailable",
    };
  }
  const stateSubtitleRevision = String(job.subtitleRevision || "");
  const subtitle = readSubtitle(subtitlePath, stateSubtitleRevision);
  const currentTime = Number(vlcStatus && vlcStatus.time);
  const statusState = String((vlcStatus && vlcStatus.state) || "");
  const observationRevision = Number((vlcStatus && vlcStatus.observationRevision) || 0);
  const contextCacheKey = [
    baseContext.mediaIdentity,
    observationRevision,
    currentTime,
    statusState,
    cachedStatePath,
    cachedStateMtimeMs,
    cachedStateSize,
    subtitlePath,
    cachedSubtitleMtimeMs,
    cachedSubtitleSize,
    stateSubtitleRevision,
  ].join("|");
  if (
    cachedSubtitleContextForStatus &&
    cachedSubtitleContextForStatusKey === contextCacheKey &&
    !(token && token.isCancellationRequested)
  ) {
    return cachedSubtitleContextForStatus;
  }
  if (!subtitle || subtitle.blocks.length === 0) {
    const unready = {
      ...baseContext,
      job,
      subtitleKey: subtitle ? `${subtitlePath}|${subtitle.revision}` : String(subtitlePath),
      contextStatus: "unready",
    };
    cachedSubtitleContextForStatus = unready;
    cachedSubtitleContextForStatusKey = contextCacheKey;
    return unready;
  }
  const subtitleKey = `${subtitlePath}|${subtitle.revision}`;
  if (currentTime < 0 || (token && token.isCancellationRequested)) {
    return {
      ...baseContext,
      job,
      subtitleKey,
      contextStatus: "unavailable",
    };
  }
  const isPaused = statusState.toLowerCase() === "paused";
  const blockIndex = findSubtitleBlockIndex(subtitle.blocks, currentTime);
  const activeCue = subtitle.blocks[blockIndex];
  const activeCueWords = activeCue && activeCue.start <= currentTime ? activeCue.words : [];
  let result;
  if (isSubtitleGap(subtitle.blocks, blockIndex, currentTime)) {
    result = { ...baseContext, job, subtitleKey, currentTime, activeCueWords, contextStatus: "subtitle-gap" };
  } else if (isPaused) {
    const words = contextConfig.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(subtitle.blocks, currentTime);
    result = {
      ...baseContext,
      words,
      chainWords: words,
      activeCueWords,
      subtitleBlocks: subtitle.blocks,
      job,
      currentTime,
      vlcState: vlcStatus.state || "",
      subtitleKey,
      contextStatus: words.length > 0 ? "matched" : "matched-empty",
    };
  } else {
    const words = contextConfig.getSubtitleWordsNearTime(subtitle.blocks, currentTime);
    result = {
      ...baseContext,
      words,
      chainWords: contextConfig.getSubtitleWordsNearTimeWithPreviousContext(subtitle.blocks, currentTime),
      activeCueWords,
      job,
      currentTime,
      vlcState: vlcStatus.state || "",
      subtitleKey,
      contextStatus: words.length > 0 ? "matched" : "matched-empty",
    };
  }
  cachedSubtitleContextForStatus = result;
  cachedSubtitleContextForStatusKey = contextCacheKey;
  return result;
}

function subtitleContextEnvelope(vlcStatus = {}) {
  const currentTime = Number(vlcStatus && vlcStatus.time);
  const observationCurrent = vlcStatus.observationCurrent !== false;
  const mediaIdentityExact = vlcStatus.mediaIdentityExact !== false;
  const sessionStable = vlcStatus.sessionStable !== false;
  const mediaIdentity = observationCurrent && mediaIdentityExact
    ? String(vlcStatus.mediaIdentity || mediaIdentityForVlcStatus(vlcStatus))
    : "";
  // Exact path+playlist identity is enough for autocomplete. Session settle only
  // tracks continuity; blocking on it made ghosts disappear for seconds after
  // every media open/switch.
  const vlcAvailable =
    observationCurrent &&
    mediaIdentityExact &&
    vlcStatus.available !== false &&
    mediaIdentity !== "" &&
    Number.isFinite(currentTime) &&
    currentTime >= 0;
  return {
    words: [],
    chainWords: [],
    job: null,
    currentTime: Number.isFinite(currentTime) ? currentTime : -1,
    vlcState: String(vlcStatus.state || ""),
    mediaIdentity,
    subtitleKey: "",
    observationRevision: Number(vlcStatus.observationRevision) || 0,
    statusCheckedAt: Number(vlcStatus.checkedAt) || 0,
    observationCurrent,
    mediaIdentityExact,
    sessionStable,
    vlcAvailable,
    contextStatus: vlcAvailable
      ? "unmatched"
      : !observationCurrent
        ? "superseded"
        : mediaIdentityExact
          ? "unavailable"
          : "unverified",
  };
}

function getCurrentSubtitleContextFromCachedVlcStatus(maxAgeMs = CACHED_VLC_SUBTITLE_CONTEXT_MAX_AGE_MS) {
  if (!cachedVlcStatus || cachedVlcStatus.time < 0 || Date.now() - cachedVlcStatus.checkedAt > maxAgeMs) {
    return {
      ...subtitleContextEnvelope(cachedVlcStatus),
      words: [],
      chainWords: [],
      job: null,
      mediaIdentity: "",
      subtitleKey: "",
      vlcAvailable: false,
      contextStatus: "unavailable",
    };
  }
  return getCurrentSubtitleContextForVlcStatus(cachedVlcStatus);
}

async function getCurrentSubtitleContextForAutocomplete(config, token, options = {}) {
  const vlcStatus = await readVlcStatus(config, options);
  if (token && token.isCancellationRequested) {
    return { ...subtitleContextEnvelope(vlcStatus), contextStatus: "cancelled" };
  }
  return getCurrentSubtitleContextForVlcStatus(vlcStatus, token);
}

async function getCurrentSubtitleWordsForAutocomplete(config, token) {
  return (await getCurrentSubtitleContextForAutocomplete(config, token)).words;
}

function getSubtitleSeekCorpus(document, vlcStatus = cachedVlcStatus) {
  const state = readTypeMateState();
  const linkedJobs = getTranscriptLinkedJobs(state, document?.uri?.fsPath);
  const documentPath = normalizeMediaPath(document?.uri?.fsPath);
  const linkedJob = linkedJobs.length === 1 ? linkedJobs[0] : null;
  const hasLiveInput = hasExactVlcMediaIdentity(vlcStatus) && !/^(?:stopped|ended)$/iu.test(vlcStatus.state || "");
  const liveJob = hasLiveInput ? resolveSubtitleContextJob(state, vlcStatus) : null;
  const useLiveInput = hasLiveInput && (!linkedJobs.length || linkedJobs.some((owner) => owner.id === liveJob?.id));
  if (!useLiveInput && (document?.uri?.scheme !== "file" || !linkedJob?.id)) {
    return { blocked: true };
  }

  const job = useLiveInput ? liveJob : linkedJob;
  const mediaPath = normalizeMediaPath(vlcStatus?.mediaPath || vlcStatus?.mediaUri || vlcStatus?.uri);
  const allowPositional = linkedJobs.length > 0 || Boolean(documentPath && mediaPath
    && documentPath.replace(/\.[^\\/.]+$/u, "") === mediaPath.replace(/\.[^\\/.]+$/u, ""));
  const subtitlePath = job?.subtitlePath;
  const preferredTime = useLiveInput ? Number(vlcStatus.time) : NaN;
  const subtitle = subtitlePath ? readSubtitle(subtitlePath, String(job.subtitleRevision || "")) : null;
  return {
    blocks: subtitle && Array.isArray(subtitle.blocks) ? subtitle.blocks : [],
    preferredTime: Number.isFinite(preferredTime) && preferredTime >= 0 ? preferredTime : null,
    subtitlePath: String(subtitlePath || ""),
    allowPositional,
    openJobId: useLiveInput ? "" : String(linkedJob.id),
  };
}

module.exports = {
  VLC_STATUS_CACHE_MS,
  VLC_STATUS_PAUSED_CACHE_MS,
  VLC_STATUS_UNAVAILABLE_CACHE_MS,
  VLC_STATUS_MAX_BODY_CHARS,
  CACHED_VLC_SUBTITLE_CONTEXT_MAX_AGE_MS,
  VLC_NEW_SESSION_SETTLE_MS,
  VLC_SESSION_CONTINUITY_MS,
  configureVlcSubtitleContext,
  clearVlcSubtitleFileCaches,
  clearVlcStatusCache,
  getStatePath,
  readTypeMateState,
  readTypeMateStateFromPath,
  readSubtitle,
  readVlcStatus,
  peekCachedVlcStatus,
  vlcStatusCacheTtlMs,
  fetchVlcStatus,
  fetchVlcXml,
  readVlcPlaylistIdentity,
  vlcPlaylistUrlForStatusUrl,
  createUnavailableVlcStatus,
  vlcSessionKey,
  observeVlcSessionStability,
  subtitleContextEnvelope,
  getCurrentSubtitleContextForVlcStatus,
  getCurrentSubtitleContextFromCachedVlcStatus,
  getCurrentSubtitleContextForAutocomplete,
  getCurrentSubtitleWordsForAutocomplete,
  getSubtitleSeekCorpus,
};
