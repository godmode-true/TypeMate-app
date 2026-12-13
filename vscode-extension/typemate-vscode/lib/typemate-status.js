const path = require("path");
const { sanitizeStatusBarText, truncateStatusBarText } = require("./hotstring-hints");

const MEDIA_OUTPUT_SUFFIXES = ["-vlc-video", "-vlc-light", "-speech-clean", "_enhanced"];

function formatTypeMateAppStatusText(isRunning = true, action) {
  if (isRunning && action === "stopJob") return "TypeMate $(debug-stop)";
  if (isRunning && action === "pausePolishJob") return "TypeMate $(debug-pause)";
  return isRunning ? "TypeMate ●" : "$(play) Запустить TypeMate";
}

function formatTypeMateAppStatusTooltip(isRunning) {
  return isRunning
    ? "TypeMate запущен. Нажмите, чтобы открыть меню."
    : "TypeMate не запущен. Нажмите, чтобы запустить.";
}

function isJobPolishInProgress(job) {
  if (!job) {
    return false;
  }
  if (isJobPolishPaused(job) || String(job.progressPhase || "") === "polish_paused") {
    return false;
  }
  return job.polishRunning === true || String(job.progressPhase || "") === "polish_text";
}

function isJobPolishPaused(job) {
  if (!job) {
    return false;
  }
  return job.polishPaused === true || String(job.progressPhase || "") === "polish_paused";
}

function statusBarProgressText(job) {
  const label = statusBarProgressStageLabel(job);
  const icon = statusBarProgressIcon(job);
  const prefix = icon ? `${icon} ` : "";
  const progressText = String((job && job.progressText) || "").trim();
  if (progressText) {
    return `${prefix}${progressText}`;
  }

  const percent = Number(job && job.progressPercent);
  if (Number.isFinite(percent) && percent >= 0) {
    return `${prefix}${label}: ${Math.round(percent)}%`;
  }
  return `${prefix}${label}...`;
}

function statusBarProgressStageLabel(job) {
  const status = String((job && job.status) || "");
  switch (String((job && job.progressPhase) || "")) {
    case "prepare_video":
      return "Подготовка видео";
    case "enhance_extract":
      return "Подготовка звука";
    case "enhance_deepfilter":
      return "Очистка звука нейросетью";
    case "enhance_normalize":
      return "Программная очистка звука";
    case "enhance_audio":
      return "Очистка звука";
    case "enhance_playback":
      return "Обновление видео";
    case "transcription":
      return "Расшифровка";
    case "polish_text":
      return "ИИ-проверка";
    case "polish_paused":
      return "ИИ-проверка на паузе";
  }
  if (status === "downloading_model") {
    return "Загрузка модели";
  }
  if (status === "installing_vibe") {
    return "Подготовка распознавания";
  }
  if (status === "queued") {
    return "Ждет запуска";
  }
  return "Расшифровка";
}

function statusBarProgressIcon(job) {
  const status = String((job && job.status) || "");
  if (status === "downloading_model") {
    return "$(cloud-download)";
  }
  if (status === "installing_vibe") {
    return "$(tools)";
  }
  if (status === "queued") {
    return "$(clock)";
  }
  if (isJobPolishPaused(job)) {
    return "$(debug-pause)";
  }
  if (isJobPolishInProgress(job)) {
    return "$(wand)";
  }
  return "$(sync~spin)";
}

function statusBarJobText(job, suffix, icon) {
  const name = truncateStatusBarText(sanitizeStatusBarText(jobDisplayName(job)), 34);
  return `${icon ? `${icon} ` : ""}${name || "Файл"}: ${suffix}`;
}

function jobDisplayName(job) {
  if (!job) {
    return "";
  }
  const candidates = [
    job.mediaBaseName,
    stripMediaExtension(fileNameFromPath(job.mediaFileName || "")),
    stripMediaExtension(fileNameFromPath(job.mediaPath || "")),
    stripMediaExtension(job.name || ""),
    job.id,
  ];
  return String(candidates.find((candidate) => String(candidate || "").trim()) || "").trim();
}

function statusBarTooltip(job, readiness = {}) {
  const title = jobDisplayName(job) ? `TypeMate: ${jobDisplayName(job)}` : "TypeMate";
  const primary = resolveStatusBarPrimaryJobAction(job);
  if (primary) {
    const progressLine = job.progressText || statusBarProgressText(job).replace(/^\$\([^)]+\)\s*/u, "");
    return `${title}\n${progressLine}\nКлик: ${primary.label.toLowerCase()} (как в дашборде).`;
  }
  if (job.status === "failed" || job.status === "cancelled") {
    const outcome = job.status === "failed" ? "Ошибка распознавания." : "Распознавание остановлено.";
    return [title, outcome, job.progressText, "Нажмите, чтобы открыть действия по файлу."].filter(Boolean).join("\n");
  }
  if (readiness.autocompleteReady) {
    return `${title}\nСубтитры готовы для автодополнения.\nНажмите, чтобы открыть действия по файлу.`;
  }
  if (readiness.hasSubtitle) {
    return `${title}\nСубтитры готовы.\nНажмите, чтобы открыть действия по файлу.`;
  }
  if (job.progressText) {
    return `${title}\n${job.progressText}\nНажмите, чтобы открыть действия по файлу.`;
  }
  return `${title}\nНажмите, чтобы открыть действия по файлу.`;
}

function resolveStatusBarPrimaryJobAction(job) {
  if (!job || !job.id) {
    return null;
  }
  // Paused checkpoint wins over a stale polishRunning / polish_text snapshot.
  if (isJobPolishPaused(job) || String(job.progressPhase || "") === "polish_paused") {
    return {
      action: "polishJobSubtitle",
      label: "Продолжить",
      message: "Продолжаю ИИ-проверку…",
    };
  }
  if (isJobPolishInProgress(job)) {
    return {
      action: "pausePolishJob",
      label: "Пауза",
      message: "Ставлю ИИ-проверку на паузу…",
    };
  }
  const status = String(job.status || "");
  if (status === "failed" || status === "cancelled") {
    if (job.canResume === true) {
      return {
        action: "resumeJob",
        label: "Продолжить",
        message: "Продолжаю распознавание…",
      };
    }
    return null;
  }
  if (
    job.canStop === true ||
    status === "transcribing" ||
    status === "queued" ||
    status === "installing_vibe" ||
    status === "downloading_model" ||
    job.isRunning === true
  ) {
    return {
      action: "stopJob",
      label: "Остановить",
      message: "Останавливаю задачу…",
    };
  }
  return null;
}

function resolveAutocompleteJob(state, vlcStatus) {
  const readyJobs = getStateJobs(state).filter(isAutocompleteReadyJob);
  if (readyJobs.length === 0) {
    return null;
  }
  if (hasExactVlcMediaIdentity(vlcStatus)) {
    return findUniqueJobByVlcFilename(readyJobs, vlcStatus);
  }

  const vlcFilename = String((vlcStatus && vlcStatus.filename) || "").trim();
  if (vlcFilename) {
    const byFilename = findUniqueJobByFallbackFilename(readyJobs, vlcFilename);
    if (byFilename) {
      return byFilename;
    }
  }

  const activeJobId = String((state && state.activeJobId) || "");
  if (activeJobId) {
    const active = readyJobs.find((job) => String(job && job.id) === activeJobId);
    if (active) {
      return active;
    }
  }

  return readyJobs.length === 1 ? readyJobs[0] : null;
}

function resolveStatusBarJob(state, vlcStatus) {
  const jobs = getStateJobs(state);
  if (jobs.length === 0) {
    return null;
  }
  return findUniqueJobByVlcFilename(jobs, vlcStatus);
}

function getStateJobs(state) {
  if (!state) {
    return [];
  }
  if (Array.isArray(state.jobs)) {
    return state.jobs.filter(Boolean);
  }
  if (state.job) {
    return [state.job];
  }
  return [];
}

function getActiveStateJob(state) {
  if (!state) {
    return null;
  }
  const activeJobId = String(state.activeJobId || "");
  const jobs = getStateJobs(state);
  if (activeJobId) {
    const match = jobs.find((job) => String(job && job.id) === activeJobId);
    if (match) {
      return match;
    }
  }
  return state.job || null;
}

function getRunningJob(state) {
  return (
    getStateJobs(state).find((job) => {
      const status = String(job.status || "");
      return (
        job.isRunning === true ||
        status === "transcribing" ||
        status === "installing_vibe" ||
        status === "downloading_model"
      );
    }) || null
  );
}

function getPolishProgressJob(state) {
  return (
    getStateJobs(state).find((job) => isJobPolishInProgress(job) || isJobPolishPaused(job)) || null
  );
}

// Same priority as dashboard GlobalProgressSummary: pipeline progress beats VLC/active ready job.
function resolveStatusBarDisplayJob(state, vlcStatus) {
  return (
    getRunningJob(state) ||
    getPolishProgressJob(state) ||
    resolveStatusBarJob(state, vlcStatus) ||
    getActiveStateJob(state)
  );
}

function hasJobSubtitle(job) {
  if (!job) {
    return false;
  }
  return !!job.hasSubtitle || !!job.subtitlePath;
}

function isJobTranscriptPolished(job) {
  if (!job) {
    return false;
  }
  return job.transcriptPolished === true || String(job.transcriptPolishedAt || "").trim() !== "";
}

function getTranscriptLinkedJobs(state, documentPath) {
  const documentKey = normalizeMediaPath(documentPath);
  if (!documentKey) {
    return [];
  }
  return getStateJobs(state).filter((job) => [job.workingTranscriptPath, job.subtitlePath]
    .some((candidate) => normalizeMediaPath(candidate) === documentKey));
}

function isAutocompleteReadyJob(job) {
  // Sage «ИИ-проверка» is optional/manual — ghost hints work from the raw transcript.
  return hasJobSubtitle(job);
}

function findUniqueJobByVlcFilename(jobs, vlcMedia) {
  const candidates = (Array.isArray(jobs) ? jobs : []).filter(Boolean);
  if (!hasExactVlcMediaIdentity(vlcMedia)) {
    return null;
  }
  const descriptor = describeVlcMedia(vlcMedia);
  if (candidates.length === 0 || !descriptor.pathKey) {
    return null;
  }

  const exactPathMatches = candidates.filter((job) =>
    jobMediaPathCandidates(job).some((candidate) => normalizeMediaPath(candidate) === descriptor.pathKey),
  );
  return exactPathMatches.length === 1 ? exactPathMatches[0] : null;
}

function jobMatchesVlcFilename(job, vlcMedia) {
  if (!hasExactVlcMediaIdentity(vlcMedia)) {
    return false;
  }
  const descriptor = describeVlcMedia(vlcMedia);
  return (
    !!descriptor.pathKey &&
    jobMediaPathCandidates(job).some((candidate) => normalizeMediaPath(candidate) === descriptor.pathKey)
  );
}

function findUniqueJobByFallbackFilename(jobs, vlcFilename) {
  const matches = jobs.filter((job) => jobMatchesFallbackFilename(job, vlcFilename));
  return matches.length === 1 ? matches[0] : null;
}

function jobMatchesFallbackFilename(job, vlcFilename) {
  const vlcKeys = mediaNameKeys(vlcFilename);
  if (vlcKeys.size === 0) {
    return false;
  }
  const candidates = [
    job.mediaFileName,
    ...jobMediaPathCandidates(job).map(fileNameFromPath),
    job.mediaBaseName,
    job.name,
  ];
  return candidates.some((candidate) => {
    for (const key of mediaNameKeys(candidate)) {
      if (vlcKeys.has(key)) {
        return true;
      }
    }
    return false;
  });
}

function mediaNameKeys(value) {
  const raw = String(value || "").trim();
  const keys = new Set();
  if (!raw) {
    return keys;
  }
  const fileName = fileNameFromPath(raw);
  for (const item of [raw, fileName, stripMediaExtension(fileName), stripMediaExtension(raw)]) {
    addMediaNameKey(keys, item);
  }
  return keys;
}

function addMediaNameKey(keys, value) {
  const key = normalizeMediaName(value);
  if (!key) {
    return;
  }
  keys.add(key);
  for (const suffix of MEDIA_OUTPUT_SUFFIXES) {
    if (!key.endsWith(suffix)) {
      continue;
    }
    const baseKey = key.slice(0, -suffix.length).trim();
    if (baseKey) {
      keys.add(baseKey);
    }
  }
}

function hasExactVlcMediaIdentity(vlcMedia) {
  if (!vlcMedia || typeof vlcMedia !== "object") {
    return false;
  }
  if (
    vlcMedia.available === false ||
    vlcMedia.observationCurrent === false ||
    vlcMedia.mediaIdentityExact === false
  ) {
    return false;
  }
  return String(vlcMedia.playlistId || "").trim() !== "" && describeVlcMedia(vlcMedia).pathKey !== "";
}

function describeVlcMedia(value) {
  const status = value && typeof value === "object" ? value : null;
  const pathCandidates = status
    ? [status.mediaPath, status.mediaUri, status.uri]
    : [String(value || "")];
  let pathKey = "";
  for (const candidate of pathCandidates) {
    const normalized = normalizeMediaPath(candidate);
    if (normalized) {
      pathKey = normalized;
      break;
    }
  }
  return { pathKey };
}

function jobMediaPathCandidates(job) {
  if (!job) {
    return [];
  }
  return [
    ...(Array.isArray(job.mediaAliases) ? job.mediaAliases : []),
    job.sourcePath,
    job.mediaPath,
    job.preparedPlaybackPath,
    job.playbackPath,
    job.enhancedPlaybackPath,
    job.enhancedAudioPath,
    job.desktopPreparedPlaybackPath,
    job.desktopEnhancedPath,
  ].filter(Boolean);
}

function mediaIdentityForVlcStatus(vlcStatus) {
  if (
    !vlcStatus ||
    typeof vlcStatus !== "object" ||
    vlcStatus.available === false ||
    vlcStatus.mediaIdentityExact === false
  ) {
    return "";
  }
  const descriptor = describeVlcMedia(vlcStatus);
  const playlistId = String(vlcStatus.playlistId || "").trim();
  if (!playlistId || !descriptor.pathKey) {
    return "";
  }
  return `playlist:${playlistId}|path:${descriptor.pathKey}`;
}

function normalizeMediaPath(value) {
  let text = String(value || "").trim();
  if (!text) {
    return "";
  }
  if (/^file:/iu.test(text)) {
    try {
      const url = new URL(text);
      let pathname = decodeUriComponentSafe(url.pathname || "");
      if (url.hostname && url.hostname.toLowerCase() !== "localhost") {
        text = `\\\\${url.hostname}${pathname.replace(/\//gu, "\\")}`;
      } else {
        if (/^\/[a-z]:/iu.test(pathname)) {
          pathname = pathname.slice(1);
        }
        text = pathname;
      }
    } catch {
      text = decodeUriComponentSafe(text.replace(/^file:\/\/\/?/iu, ""));
    }
  }
  text = text.replace(/\//gu, "\\");
  if (!/^(?:[a-z]:\\|\\\\)/iu.test(text)) {
    return "";
  }
  return path.win32
    .normalize(text)
    .replace(/\\+$/u, "")
    .normalize("NFC")
    .toLocaleLowerCase("en-US");
}

function decodeUriComponentSafe(value) {
  try {
    return decodeURIComponent(String(value || ""));
  } catch {
    return String(value || "");
  }
}

function fileNameFromPath(value) {
  let text = String(value || "").trim();
  if (/^file:/iu.test(text)) {
    try {
      const url = new URL(text);
      text = decodeUriComponentSafe(url.pathname || "");
    } catch {
      text = decodeUriComponentSafe(text.replace(/^file:\/\/\/?/iu, ""));
    }
  }
  const normalized = text.replace(/\//gu, "\\");
  return path.win32.basename(normalized) || path.basename(text) || text;
}

function stripMediaExtension(value) {
  return String(value || "").replace(
    /\.(aac|aif|aiff|avi|flac|m2t|m2ts|m4a|m4v|mkv|mov|mp3|mp4|mpeg|mpg|mts|oga|ogg|opus|wav|webm|wma)$/iu,
    "",
  );
}

function normalizeMediaName(value) {
  return String(value || "")
    .trim()
    .toLocaleLowerCase("ru-RU")
    .replace(/ё/gu, "е")
    .replace(/\s+/gu, " ");
}

module.exports = {
  MEDIA_OUTPUT_SUFFIXES,
  formatTypeMateAppStatusText,
  formatTypeMateAppStatusTooltip,
  isJobPolishInProgress,
  isJobPolishPaused,
  statusBarProgressText,
  statusBarProgressStageLabel,
  statusBarProgressIcon,
  statusBarJobText,
  jobDisplayName,
  statusBarTooltip,
  resolveStatusBarPrimaryJobAction,
  resolveAutocompleteJob,
  resolveStatusBarJob,
  resolveStatusBarDisplayJob,
  getStateJobs,
  getTranscriptLinkedJobs,
  getActiveStateJob,
  getRunningJob,
  getPolishProgressJob,
  hasJobSubtitle,
  isJobTranscriptPolished,
  isAutocompleteReadyJob,
  findUniqueJobByVlcFilename,
  jobMatchesVlcFilename,
  findUniqueJobByFallbackFilename,
  jobMatchesFallbackFilename,
  mediaNameKeys,
  addMediaNameKey,
  hasExactVlcMediaIdentity,
  describeVlcMedia,
  jobMediaPathCandidates,
  mediaIdentityForVlcStatus,
  normalizeMediaPath,
  fileNameFromPath,
  stripMediaExtension,
  normalizeMediaName,
};
