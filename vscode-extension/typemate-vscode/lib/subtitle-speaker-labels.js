const { normalizeWord } = require("./text-normalize");

const BUILTIN_SPEAKER_LABELS = ["Модератор", "Респондент", "Интервьюер"];

let builtinParticipantDefaults = () => [];

// Subtitle completion asks the same speaker-label questions many times while it
// ranks one short cue. Scanning backwards from every candidate made common words
// such as "и" cubic in practice and could block the whole Extension Host for
// seconds. Parsed subtitle word arrays are immutable for their cache lifetime, so
// keep one linear speaker index per words/labels pair and answer hot-path lookups
// in O(1).
const speakerLabelAnalysisCache = new WeakMap();
const speakerLabelSignatureCache = new WeakMap();

function configureBuiltinParticipantDefaults(options = {}) {
  if (typeof options.builtinParticipantDefaults === "function") {
    builtinParticipantDefaults = options.builtinParticipantDefaults;
  }
}

function escapeRegExp(value) {
  return String(value).replace(/[\\^$.*+?()[\]{}|]/g, "\\$&");
}

function buildSpeakerLabels(names) {
  const labels = new Set(BUILTIN_SPEAKER_LABELS);

  for (const name of builtinParticipantDefaults()) {
    labels.add(name);
  }

  for (const name of names || []) {
    const normalized = String(name || "")
      .trim()
      .replace(/:+$/, "")
      .trim();
    if (normalized) {
      labels.add(normalized);
    }
  }

  return Array.from(labels);
}

function createSpeakerLabelMatcher(names) {
  const labels = buildSpeakerLabels(names)
    .map(escapeRegExp)
    .sort((left, right) => right.length - left.length);

  return new RegExp(`^\\s*(${labels.join("|")}):\\s*`, "u");
}

function speakerLabelKeySet(speakerNames) {
  return new Set(buildSpeakerLabels(speakerNames).map(normalizeWord));
}

function maxSpeakerLabelWords(labels) {
  let maxWords = 1;
  if (!labels) {
    return maxWords;
  }

  for (const label of labels) {
    maxWords = Math.max(
      maxWords,
      String(label || "")
        .split(/\s+/u)
        .filter(Boolean).length,
    );
  }

  return maxWords;
}

function speakerLabelSignature(labels) {
  if (!labels) {
    return "";
  }

  const canCache = typeof labels === "object" || typeof labels === "function";
  if (canCache) {
    const cached = speakerLabelSignatureCache.get(labels);
    if (cached !== undefined) {
      return cached;
    }
  }

  const signature = JSON.stringify(Array.from(labels, (label) => String(label || "")));
  if (canCache) {
    speakerLabelSignatureCache.set(labels, signature);
  }
  return signature;
}

function findSpeakerLabelAt(words, start, labels, maxWords = maxSpeakerLabelWords(labels)) {
  if (!Array.isArray(words) || !labels || start < 0 || start >= words.length) {
    return null;
  }

  let key = "";
  const availableWords = Math.min(maxWords, words.length - start);
  for (let length = 1; length <= availableWords; length += 1) {
    const word = words[start + length - 1];
    if (!word) {
      break;
    }

    key = key ? `${key} ${word.norm}` : word.norm;
    if (!/^\s*:/u.test(String(word.after || ""))) {
      continue;
    }

    if (labels.has(key)) {
      return { key, length };
    }
  }

  return null;
}

function buildSpeakerLabelAnalysis(words, labels) {
  const speakersAt = new Array(words.length).fill(null);
  const speakerWord = new Array(words.length).fill(false);
  const speakerEndingAt = new Array(words.length).fill("");
  const nearestBefore = new Array(words.length + 1).fill("");
  const maxWords = maxSpeakerLabelWords(labels);

  for (let start = 0; start < words.length; start += 1) {
    const speaker = findSpeakerLabelAt(words, start, labels, maxWords);
    if (!speaker) {
      continue;
    }

    speakersAt[start] = speaker;
    const end = Math.min(words.length - 1, start + speaker.length - 1);
    // When labels overlap ("Респондент 1" and "1"), the previous backward
    // search preferred the earliest/longest label ending at this word.
    if (!speakerEndingAt[end]) {
      speakerEndingAt[end] = speaker.key;
    }
    for (let index = start; index <= end; index += 1) {
      speakerWord[index] = true;
    }
  }

  let nearestKey = "";
  for (let index = 0; index < words.length; index += 1) {
    nearestBefore[index] = nearestKey;
    if (speakerEndingAt[index]) {
      nearestKey = speakerEndingAt[index];
    }
  }
  nearestBefore[words.length] = nearestKey;

  return { speakersAt, speakerWord, nearestBefore };
}

function speakerLabelAnalysis(words, labels) {
  if (!Array.isArray(words) || !labels) {
    return null;
  }

  let byLabels = speakerLabelAnalysisCache.get(words);
  if (!byLabels) {
    byLabels = new Map();
    speakerLabelAnalysisCache.set(words, byLabels);
  }

  const signature = speakerLabelSignature(labels);
  let analysis = byLabels.get(signature);
  if (!analysis) {
    analysis = buildSpeakerLabelAnalysis(words, labels);
    byLabels.set(signature, analysis);
  }
  return analysis;
}

function speakerLabelAt(words, start, labels) {
  if (!Array.isArray(words) || !labels || start < 0 || start >= words.length) {
    return null;
  }
  const analysis = speakerLabelAnalysis(words, labels);
  return analysis ? analysis.speakersAt[start] : null;
}

function isSpeakerLabelWord(words, index, labels) {
  if (!Array.isArray(words) || index < 0 || index >= words.length) {
    return false;
  }
  const analysis = speakerLabelAnalysis(words, labels);
  return !!(analysis && analysis.speakerWord[index]);
}

function nearestSpeakerKeyBefore(words, index, labels) {
  if (!Array.isArray(words) || words.length === 0 || !labels) {
    return "";
  }
  const lookupIndex = Math.min(Math.max(0, Math.trunc(Number(index) || 0)), words.length);
  const analysis = speakerLabelAnalysis(words, labels);
  return analysis ? analysis.nearestBefore[lookupIndex] || "" : "";
}

function speakerLabelDisplayForKey(speakerKey, speakerNames) {
  const key = String(speakerKey || "");
  return buildSpeakerLabels(speakerNames).find((label) => normalizeWord(label) === key) || "";
}

function firstNaturalNameWord(value) {
  const text = String(value || "")
    .trim()
    .replace(/:+$/u, "")
    .trim();
  const match = text.match(/^[\p{L}]+(?:[’'`-][\p{L}]+)*/u);
  return match ? match[0] : "";
}

function collectSuggestionNameEntry(result, seen, value) {
  const trimmed = String(value || "").trim();
  if (!trimmed) {
    return;
  }

  const firstWord = firstNaturalNameWord(trimmed);
  const key = normalizeWord(firstWord || trimmed);
  if (!key || seen.has(key)) {
    return;
  }

  seen.add(key);
  result.push(trimmed);
}

function activeParticipantSuggestionNames(names) {
  const result = [];
  const seen = new Set();
  const defaults = builtinParticipantDefaults();
  const entries = names || [];

  for (let index = 0; index < defaults.length; index += 1) {
    const value = entries[index];
    if (!value || value === defaults[index]) {
      continue;
    }
    collectSuggestionNameEntry(result, seen, value);
  }

  return result;
}

function dictionarySuggestionNames(names, seenKeys = null) {
  const result = [];
  const seen = seenKeys || new Set();
  const defaults = builtinParticipantDefaults();
  const entries = names || [];

  if (!seenKeys) {
    for (const name of activeParticipantSuggestionNames(entries)) {
      const key = normalizeWord(firstNaturalNameWord(name) || name);
      if (key) {
        seen.add(key);
      }
    }
  }

  for (let index = defaults.length; index < entries.length; index += 1) {
    collectSuggestionNameEntry(result, seen, entries[index]);
  }

  return result;
}

function participantSuggestionNames(names) {
  return activeParticipantSuggestionNames(names).concat(dictionarySuggestionNames(names));
}

module.exports = {
  BUILTIN_SPEAKER_LABELS,
  configureBuiltinParticipantDefaults,
  buildSpeakerLabels,
  createSpeakerLabelMatcher,
  speakerLabelKeySet,
  isSpeakerLabelWord,
  nearestSpeakerKeyBefore,
  speakerLabelAt,
  maxSpeakerLabelWords,
  speakerLabelDisplayForKey,
  participantSuggestionNames,
  activeParticipantSuggestionNames,
  dictionarySuggestionNames,
  firstNaturalNameWord,
  escapeRegExp,
};
