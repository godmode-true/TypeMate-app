const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { getTypeMateDataDir } = require("./typemate-paths");

const SPEAKER_LABEL_EXCEPTIONS_FILE_NAME = "speaker_label_exceptions.txt";
const DEFAULT_SPEAKER_LABEL_EXCEPTIONS = [
  "Респондент",
  "Участник",
  "Участница",
  "Модератор",
  "Интервьюер",
  "Respondent",
  "Participant",
  "Moderator",
  "Interviewer",
  "R",
  "P",
];
const SPEAKER_LABEL_EXCEPTION_PART_SPLIT_PATTERN = /[,;]+/u;

let speakerLabelExceptionsCache = {
  path: "",
  mtimeMs: -1,
  size: -1,
  labels: [],
  keys: new Set(),
  version: "missing",
};

function getSpeakerLabelExceptionsPath() {
  return path.join(getTypeMateDataDir(), SPEAKER_LABEL_EXCEPTIONS_FILE_NAME);
}

function normalizeSpeakerLabelException(value) {
  return String(value || "")
    .replace(/^\uFEFF/u, "")
    .trim()
    .replace(/:+$/u, "")
    .trim()
    .replace(/\s+/gu, " ");
}

function stripSpeakerLabelTrailingNumber(value) {
  return normalizeSpeakerLabelException(value).replace(/\s*[#№-]?\s*\d+$/u, "").trim();
}

function speakerLabelExceptionKey(value) {
  return normalizeWord(normalizeSpeakerLabelException(value));
}

function speakerLabelExceptionBaseKey(value) {
  return normalizeWord(stripSpeakerLabelTrailingNumber(value));
}

function collectSpeakerLabelExceptionKeys(labels) {
  const keys = new Set();
  for (const label of labels || []) {
    const key = speakerLabelExceptionKey(label);
    const baseKey = speakerLabelExceptionBaseKey(label);
    if (key) {
      keys.add(key);
    }
    if (baseKey) {
      keys.add(baseKey);
    }
  }
  return keys;
}

function parseSpeakerLabelExceptions(content) {
  const seen = new Set();
  const labels = [];
  const collect = (rawValue) => {
    const label = normalizeSpeakerLabelException(rawValue);
    const key = speakerLabelExceptionKey(label);
    if (!label || !key || seen.has(key)) {
      return;
    }
    seen.add(key);
    labels.push(label);
  };

  for (const rawLine of String(content || "").split(/\r?\n/u)) {
    const line = rawLine.replace(/^\uFEFF/u, "").trim();
    if (!line || line.startsWith("#") || line.startsWith(";")) {
      continue;
    }
    line.split(SPEAKER_LABEL_EXCEPTION_PART_SPLIT_PATTERN).forEach(collect);
  }

  return labels;
}

function defaultSpeakerLabelExceptionsContent() {
  return [
    "# TypeMate: labels before ':' that should not be checked as respondent names.",
    "# One label per line. A base label also covers numbered forms, for example R -> R1.",
    ...DEFAULT_SPEAKER_LABEL_EXCEPTIONS,
    "",
  ].join("\n");
}

function ensureSpeakerLabelExceptionsFile() {
  const filePath = getSpeakerLabelExceptionsPath();
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  if (!fs.existsSync(filePath)) {
    fs.writeFileSync(filePath, defaultSpeakerLabelExceptionsContent(), "utf8");
  }
  return filePath;
}

function statSpeakerLabelExceptionsFile(filePath) {
  try {
    return fs.statSync(filePath);
  } catch {
    return null;
  }
}

function readSpeakerLabelExceptions() {
  const filePath = ensureSpeakerLabelExceptionsFile();
  const stat = statSpeakerLabelExceptionsFile(filePath);
  const mtimeMs = stat ? stat.mtimeMs : -1;
  const size = stat ? stat.size : -1;
  if (
    speakerLabelExceptionsCache.path === filePath &&
    speakerLabelExceptionsCache.mtimeMs === mtimeMs &&
    speakerLabelExceptionsCache.size === size
  ) {
    return speakerLabelExceptionsCache.labels.slice();
  }

  let content = "";
  if (stat) {
    try {
      content = fs.readFileSync(filePath, "utf8");
    } catch {
      content = "";
    }
  }

  const merged = [...DEFAULT_SPEAKER_LABEL_EXCEPTIONS, ...parseSpeakerLabelExceptions(content)];
  const labels = parseSpeakerLabelExceptions(merged.join("\n"));
  speakerLabelExceptionsCache = {
    path: filePath,
    mtimeMs,
    size,
    labels,
    keys: collectSpeakerLabelExceptionKeys(labels),
    version: stat ? `${Math.round(mtimeMs)}:${size}` : "missing",
  };
  return labels.slice();
}

function readSpeakerLabelExceptionKeySet() {
  readSpeakerLabelExceptions();
  return new Set(speakerLabelExceptionsCache.keys);
}

function addSpeakerLabelException(value) {
  const label = normalizeSpeakerLabelException(value);
  const key = speakerLabelExceptionKey(label);
  if (!label || !key) {
    return {
      ok: false,
      label: "",
      added: false,
      path: getSpeakerLabelExceptionsPath(),
      message: "Не удалось определить метку.",
    };
  }

  const filePath = ensureSpeakerLabelExceptionsFile();
  const labels = readSpeakerLabelExceptions();
  const keys = readSpeakerLabelExceptionKeySet();
  if (keys.has(key)) {
    return { ok: true, label, added: false, path: filePath, message: "Метка уже есть в исключениях." };
  }

  fs.appendFileSync(filePath, `${label}\n`, "utf8");
  speakerLabelExceptionsCache = {
    path: "",
    mtimeMs: -2,
    size: -1,
    labels: [],
    keys: new Set(),
    version: "dirty",
  };
  labels.push(label);
  return { ok: true, label, added: true, path: filePath, message: "Метка добавлена в исключения." };
}

module.exports = {
  SPEAKER_LABEL_EXCEPTIONS_FILE_NAME,
  DEFAULT_SPEAKER_LABEL_EXCEPTIONS,
  getSpeakerLabelExceptionsPath,
  normalizeSpeakerLabelException,
  stripSpeakerLabelTrailingNumber,
  speakerLabelExceptionKey,
  speakerLabelExceptionBaseKey,
  collectSpeakerLabelExceptionKeys,
  parseSpeakerLabelExceptions,
  ensureSpeakerLabelExceptionsFile,
  readSpeakerLabelExceptions,
  readSpeakerLabelExceptionKeySet,
  addSpeakerLabelException,
};
