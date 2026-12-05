const fs = require("fs");
const os = require("os");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { participantSuggestionNames } = require("./subtitle-speaker-labels");
const { BUILTIN_SPEAKER_LABELS } = require("./subtitle-speaker-labels");
const { readEnabledHotstringSuggestions } = require("./hotstring-catalog");
const { getTypeMateDataDir } = require("./typemate-paths");
const { readAcceptedWords } = require("./accepted-words");

const PLACEHOLDER_PREFIX = "\uF8FFTM";
const PLACEHOLDER_SUFFIX = "\uF8FF";
const MIN_PROTECTED_TERM_LENGTH = 3;
const PROTECTED_TERM_WORD_PATTERN = /[\p{L}\p{N}]+(?:[’'`-][\p{L}\p{N}]+)*/gu;

function normalizeProtectedTerm(value) {
  return normalizeWord(String(value || "").replace(/:+$/u, "").trim());
}

function normalizeProtectedFragmentText(value) {
  return normalizeProtectedTerm(String(value || "").replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, ""));
}

function addProtectedTerm(terms, value) {
  const trimmed = String(value || "").trim();
  if (!trimmed) {
    return;
  }
  const key = normalizeProtectedTerm(trimmed);
  if (key && key.length >= MIN_PROTECTED_TERM_LENGTH) {
    terms.set(key, trimmed);
  }
  for (const part of trimmed.split(/\s+/u)) {
    const word = part.trim();
    const partKey = normalizeProtectedTerm(word);
    if (partKey && partKey.length >= MIN_PROTECTED_TERM_LENGTH) {
      terms.set(partKey, word);
    }
  }
}

function readManualTranscriptStyleEntries(env = process.env, homeDir = os.homedir()) {
  const filePath = path.join(getTypeMateDataDir(env, homeDir), "transcript_style_variants.txt");
  let content = "";
  try {
    content = fs.readFileSync(filePath, "utf8");
  } catch {
    return [];
  }

  const entries = [];
  for (const rawLine of content.split(/\r?\n/u)) {
    const line = rawLine.replace(/^\uFEFF/u, "").trim();
    if (!line || line.startsWith(";")) {
      continue;
    }
    const separator = line.includes("=") ? "=" : line.includes("|") ? "|" : "";
    if (!separator) {
      continue;
    }
    const splitIndex = line.indexOf(separator);
    const variant = line.slice(0, splitIndex).trim();
    const canonical = line.slice(splitIndex + 1).trim();
    if (variant && canonical) {
      entries.push({ variant, canonical });
    }
  }
  return entries;
}

function buildProtectedTranscriptTerms(options = {}) {
  const terms = new Map();
  const names = Array.isArray(options.participantNames) ? options.participantNames : [];
  for (const name of participantSuggestionNames(names)) {
    addProtectedTerm(terms, name);
  }
  for (const label of BUILTIN_SPEAKER_LABELS || []) {
    addProtectedTerm(terms, label);
  }
  for (const label of names || []) {
    addProtectedTerm(terms, label);
  }

  const suggestions = options.hotstringSuggestions || readEnabledHotstringSuggestions();
  if (suggestions instanceof Map) {
    for (const [abbr, suggestion] of suggestions.entries()) {
      addProtectedTerm(terms, abbr);
      if (suggestion && suggestion.replacement) {
        addProtectedTerm(terms, suggestion.replacement);
      }
      if (suggestion && suggestion.rawReplacement) {
        addProtectedTerm(terms, suggestion.rawReplacement);
      }
    }
  }

  const styleEntries = options.manualStyleEntries || readManualTranscriptStyleEntries();
  for (const entry of styleEntries) {
    addProtectedTerm(terms, entry.variant);
    addProtectedTerm(terms, entry.canonical);
  }

  const acceptedWords = Array.isArray(options.acceptedWords) ? options.acceptedWords : readAcceptedWords();
  for (const word of acceptedWords) {
    addProtectedTerm(terms, word);
  }

  if (Array.isArray(options.extraTerms)) {
    for (const term of options.extraTerms) {
      addProtectedTerm(terms, term);
    }
  }

  return terms;
}

function escapeRegExp(value) {
  return String(value || "").replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
}

function findProtectedRanges(lineText, terms) {
  if (!lineText || !terms || terms.size === 0) {
    return [];
  }

  const values = [...new Set([...terms.values()].filter((value) => value.length >= MIN_PROTECTED_TERM_LENGTH))];
  values.sort((left, right) => right.length - left.length);
  const ranges = [];
  const occupied = [];

  for (const value of values) {
    const pattern = new RegExp(
      `(?<![А-Яа-яЁёA-Za-z0-9_])${escapeRegExp(value)}(?![А-Яа-яЁёA-Za-z0-9_])`,
      "giu",
    );
    let match = pattern.exec(lineText);
    while (match) {
      const start = match.index;
      const end = start + match[0].length;
      if (!occupied.some((range) => start < range.end && end > range.start)) {
        ranges.push({ start, end, text: match[0] });
        occupied.push({ start, end });
      }
      match = pattern.exec(lineText);
    }
  }

  return ranges.sort((left, right) => left.start - right.start);
}

function spanOverlapsProtectedRange(start, end, ranges) {
  return ranges.some((range) => start < range.end && end > range.start);
}

function maskProtectedTerms(text, ranges) {
  if (!text || !Array.isArray(ranges) || !ranges.length) {
    return { text, original: text };
  }

  const chars = [...text];
  for (const range of ranges) {
    for (let index = range.start; index < range.end; index += 1) {
      chars[index] = "\uE000";
    }
  }
  return { text: chars.join(""), original: text };
}

function restoreMaskedCorrection(corrected, original, masked) {
  const source = String(original || "");
  const mask = String(masked || "");
  const candidate = String(corrected || "");
  const length = Math.max(source.length, mask.length, candidate.length);
  let restored = "";
  for (let index = 0; index < length; index += 1) {
    if (mask[index] === "\uE000" && source[index]) {
      restored += source[index];
    } else if (candidate[index]) {
      restored += candidate[index];
    } else if (source[index]) {
      restored += source[index];
    }
  }
  return restored;
}

function unmaskProtectedTerms(text, placeholders) {
  return text;
}

function isProtectedFragment(lineText, start, end, terms) {
  const ranges = findProtectedRanges(lineText, terms);
  return spanOverlapsProtectedRange(start, end, ranges);
}

function isProtectedTermText(value, terms) {
  if (!terms || typeof terms.has !== "function") {
    return false;
  }

  const wholeKey = normalizeProtectedFragmentText(value);
  if (wholeKey && wholeKey.length >= MIN_PROTECTED_TERM_LENGTH && terms.has(wholeKey)) {
    return true;
  }

  const wordKeys = [];
  for (const match of String(value || "").matchAll(PROTECTED_TERM_WORD_PATTERN)) {
    const key = normalizeProtectedTerm(match[0]);
    if (key && key.length >= MIN_PROTECTED_TERM_LENGTH) {
      wordKeys.push(key);
    }
  }
  return wordKeys.length > 0 && wordKeys.every((key) => terms.has(key));
}

module.exports = {
  MIN_PROTECTED_TERM_LENGTH,
  buildProtectedTranscriptTerms,
  readManualTranscriptStyleEntries,
  findProtectedRanges,
  spanOverlapsProtectedRange,
  maskProtectedTerms,
  unmaskProtectedTerms,
  restoreMaskedCorrection,
  isProtectedFragment,
  isProtectedTermText,
};
