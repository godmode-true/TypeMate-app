const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");

const SPEAKER_SEGMENTS_FILE = "speaker-segments.json";
const SPEAKER_MAP_FILE = "speaker-map.json";

let sidecarsConfig = {
  dominantSpeakerIdForWords: () => "",
};

let cachedSpeakerSidecars = null;
let cachedSpeakerSidecarsKey = "";
let cachedSpeakerSidecarsMtimeKey = "";

function configureSpeakerSidecars(config = {}) {
  sidecarsConfig = { ...sidecarsConfig, ...config };
}

function fileMtimeKey(filePath) {
  try {
    return String(fs.statSync(filePath).mtimeMs);
  } catch {
    return "missing";
  }
}

function readJsonFileIfExists(filePath) {
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf8").replace(/^\uFEFF/, ""));
  } catch {
    return null;
  }
}

function readSpeakerSidecarsForJob(job) {
  const jobDir = job && job.dir ? String(job.dir) : "";
  if (!jobDir) {
    return null;
  }
  const segmentsPath = path.join(jobDir, SPEAKER_SEGMENTS_FILE);
  const mapPath = path.join(jobDir, SPEAKER_MAP_FILE);
  const cacheKey = `${segmentsPath}\n${mapPath}`;
  const mtimeKey = `${fileMtimeKey(segmentsPath)}\n${fileMtimeKey(mapPath)}`;
  if (cachedSpeakerSidecars && cachedSpeakerSidecarsKey === cacheKey && cachedSpeakerSidecarsMtimeKey === mtimeKey) {
    return cachedSpeakerSidecars;
  }
  const segmentsJson = readJsonFileIfExists(segmentsPath);
  const mapJson = readJsonFileIfExists(mapPath);
  const sidecars = {
    segments: parseSpeakerSegments(segmentsJson),
    speakerMap: parseSpeakerMap(mapJson),
  };
  cachedSpeakerSidecars = sidecars;
  cachedSpeakerSidecarsKey = cacheKey;
  cachedSpeakerSidecarsMtimeKey = mtimeKey;
  return sidecars;
}

function speakerLabelFromJobSidecars() {
  return "";
}

function clearSpeakerSidecarsCache() {
  cachedSpeakerSidecars = null;
  cachedSpeakerSidecarsKey = "";
  cachedSpeakerSidecarsMtimeKey = "";
}

function parseSpeakerSegments(value) {
  const rawSegments = Array.isArray(value) ? value : Array.isArray(value && value.segments) ? value.segments : [];
  const segments = [];
  for (const segment of rawSegments) {
    const start = Number(segment && segment.start);
    const end = Number(segment && segment.end);
    const speaker = segment && (segment.speakerId ?? segment.speaker_id ?? segment.speaker ?? segment.label);
    const speakerId = normalizeSpeakerId(speaker);
    if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start || speakerId === "") {
      continue;
    }
    segments.push({ start, end, speakerId });
  }
  return segments.sort((left, right) => left.start - right.start || left.end - right.end);
}

function parseSpeakerMap(value) {
  const rawMap =
    value && typeof value === "object" && !Array.isArray(value) ? value.speakers || value.map || value : {};
  const speakerMap = new Map();
  if (Array.isArray(rawMap)) {
    for (const entry of rawMap) {
      addSpeakerMapEntry(
        speakerMap,
        entry && (entry.speakerId ?? entry.speaker_id ?? entry.speaker ?? entry.id),
        entry && (entry.label ?? entry.name),
      );
    }
    return speakerMap;
  }
  for (const [speakerId, label] of Object.entries(rawMap || {})) {
    addSpeakerMapEntry(speakerMap, speakerId, label);
  }
  return speakerMap;
}

function addSpeakerMapEntry(speakerMap, speakerId, label) {
  const key = normalizeSpeakerId(speakerId);
  const value = String(label || "")
    .trim()
    .replace(/:+$/u, "")
    .trim();
  if (key && value) {
    speakerMap.set(key, value);
  }
}

function normalizeSpeakerId(value) {
  if (value === null || value === undefined) {
    return "";
  }
  const raw = String(value).trim();
  const match = raw.match(/(?:speaker[_\s-]*)?(\d+)$/iu);
  if (match) {
    return String(Number(match[1]));
  }
  return normalizeWord(raw);
}

function resolveSpeakerLabelFromSidecars(sidecars, currentTime, words, dominantSpeakerIdForWords) {
  if (!sidecars || sidecars.segments.length === 0 || sidecars.speakerMap.size === 0) {
    return "";
  }
  const speakerId = dominantSpeakerIdForWords(sidecars.segments, currentTime, words);
  if (speakerId === "") {
    return "";
  }
  return sidecars.speakerMap.get(speakerId) || "";
}

module.exports = {
  SPEAKER_SEGMENTS_FILE,
  SPEAKER_MAP_FILE,
  configureSpeakerSidecars,
  readSpeakerSidecarsForJob,
  speakerLabelFromJobSidecars,
  clearSpeakerSidecarsCache,
  parseSpeakerSegments,
  parseSpeakerMap,
  addSpeakerMapEntry,
  normalizeSpeakerId,
  resolveSpeakerLabelFromSidecars,
};
