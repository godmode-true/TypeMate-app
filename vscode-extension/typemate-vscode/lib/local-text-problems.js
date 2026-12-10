const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { isLowercaseLetter } = require("./text-char-utils");
const {
  documentLineText,
  colonStartsTimecode,
} = require("./problem-shared");
const { DEFAULT_NAMES } = require("./participant-names");
const {
  collectSpeakerLabelExceptionKeys,
  normalizeSpeakerLabelException,
  speakerLabelExceptionBaseKey,
  speakerLabelExceptionKey,
  stripSpeakerLabelTrailingNumber,
} = require("./speaker-label-exceptions");

const DEFAULT_SINGLE_LETTER_WORD_EXCEPTIONS = ["а", "б", "в", "ж", "и", "к", "о", "с", "у", "я", "a", "i"];
const MAX_SPEAKER_NAME_SUGGESTIONS = 3;
const SPEAKER_LABEL_PREFIX_PATTERN = /^(\s*)([^:\n]{1,80}?)(\s*):/u;
const WORD_TOKEN_PATTERN = /[\p{L}]+/gu;
const SINGLE_LETTER_AFTER_BOUNDARY_PATTERN = /^[\s,!?:;]$/u;
const CYRILLIC_LETTER_PATTERN = /\p{Script=Cyrillic}/u;
const COMMON_DOTTED_SINGLE_LETTER_ABBREVIATIONS = new Set(["г", "р", "ч"]);
const BUILTIN_ROLE_LABEL_BASE_KEYS = new Set(
  [
    "модератор", "интервьюер", "респондент", "участник", "участница", "ведущий", "ведущая",
    "moderator", "interviewer", "interviewee", "respondent", "participant", "speaker", "host", "guest",
  ].map(normalizeWord),
);
const NON_NAME_LABELS = new Set([
  "вопрос", "ответ", "тема", "примечание", "ремарка", "запись", "вывод", "выводы",
  "пример", "вступление", "заключение", "все", "хор", "спикер", "диктор",
  "note", "notes", "topic", "question", "answer", "intro", "summary", "zoom",
  "модератор", "интервьюер", "респондент", "участник", "участница", "ведущий", "ведущая",
]);
const PERSONAL_NAME_LABEL_PATTERN = /^\p{Lu}[\p{L}\p{M}]+(?:[-‐‑’'][\p{L}\p{M}]+)*(?:\s+[\p{L}\p{M}]+(?:[-‐‑’'][\p{L}\p{M}]+)*){0,3}$/u;

function parseSpeakerLabelCandidateInLine(lineText) {
  const text = String(lineText || "");
  const match = text.match(SPEAKER_LABEL_PREFIX_PATTERN);
  if (!match) {
    return null;
  }

  const leading = match[1] || "";
  const rawLabel = match[2] || "";
  const trailing = match[3] || "";
  const labelName = normalizeSpeakerLabelException(rawLabel);
  if (!labelName) {
    return null;
  }

  const rawStart = leading.length;
  const rawEnd = rawStart + rawLabel.length;
  const labelStart = rawStart + rawLabel.length - rawLabel.trimStart().length;
  const labelEnd = rawEnd - rawLabel.length + rawLabel.trimEnd().length;
  const colon = leading.length + rawLabel.length + trailing.length;
  if (colonStartsTimecode(text, colon)) {
    return null;
  }
  return {
    labelName,
    start: labelStart,
    end: labelEnd,
    colon,
  };
}

function createSingleLetterWordExceptionSet(configuredExceptions = []) {
  const result = new Set();
  for (const value of [...DEFAULT_SINGLE_LETTER_WORD_EXCEPTIONS, ...normalizeConfiguredList(configuredExceptions)]) {
    const key = normalizeWord(String(value || "").trim());
    if (key && Array.from(key).length === 1) {
      result.add(key);
    }
  }
  return result;
}

function normalizeConfiguredList(value) {
  return Array.isArray(value) ? value : [];
}

function speakerNameCandidateFromLabel(labelName) {
  return stripSpeakerLabelTrailingNumber(labelName) || normalizeSpeakerLabelException(labelName);
}

function participantNameInSpeakerLabel(lineText, exceptionKeys = new Set()) {
  const label = parseSpeakerLabelCandidateInLine(lineText);
  if (!label || !labelHasCyrillicLetter(label.labelName) || isBuiltInTechnicalSpeakerLabel(label.labelName, exceptionKeys)) {
    return null;
  }
  const name = speakerNameCandidateFromLabel(label.labelName);
  return PERSONAL_NAME_LABEL_PATTERN.test(name) && !NON_NAME_LABELS.has(normalizeWord(name.split(/\s+/u, 1)[0]))
    ? { name, start: label.start, end: label.end }
    : null;
}

function collectNewParticipantNames(document, names, exceptionKeys) {
  const seen = new Set(names.map(normalizeWord));
  const candidates = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    const label = participantNameInSpeakerLabel(documentLineText(document, line), exceptionKeys);
    const key = label && normalizeWord(label.name);
    if (key && !seen.has(key)) {
      seen.add(key);
      candidates.push(label.name);
    }
  }
  return candidates;
}

function firstNaturalSpeakerNameWord(value) {
  const candidate = speakerNameCandidateFromLabel(value);
  const match = candidate.match(/^[\p{L}\p{M}]+(?:[-‐‑’'][\p{L}\p{M}]+)*/u);
  return match ? match[0] : "";
}

function addSpeakerNameKeys(keys, value) {
  const candidate = speakerNameCandidateFromLabel(value);
  const fullKey = normalizeWord(candidate);
  const firstWordKey = normalizeWord(firstNaturalSpeakerNameWord(candidate));
  if (fullKey) {
    keys.add(fullKey);
  }
  if (firstWordKey) {
    keys.add(firstWordKey);
  }
}

function addKnownSpeakerNameCandidate(candidates, seen, value) {
  const name = normalizeSpeakerLabelException(value);
  const key = normalizeWord(name);
  if (!name || !key || seen.has(key)) {
    return;
  }
  seen.add(key);
  candidates.push({ name, key });
}

function createKnownSpeakerNameCandidates(participantNames = []) {
  const candidates = [];
  const seen = new Set();
  const defaults = DEFAULT_NAMES || [];
  for (let index = 0; index < (participantNames || []).length; index += 1) {
    const name = normalizeSpeakerLabelException(participantNames[index]);
    if (!name || name === defaults[index]) {
      continue;
    }
    if (isBuiltInTechnicalSpeakerLabel(name, new Set())) {
      continue;
    }
    addKnownSpeakerNameCandidate(candidates, seen, speakerNameCandidateFromLabel(name));
    addKnownSpeakerNameCandidate(candidates, seen, firstNaturalSpeakerNameWord(name));
  }
  return candidates;
}

function createKnownSpeakerNameKeySet(participantNames = []) {
  const keys = new Set();
  const defaults = DEFAULT_NAMES || [];
  for (let index = 0; index < (participantNames || []).length; index += 1) {
    const name = normalizeSpeakerLabelException(participantNames[index]);
    if (!name || name === defaults[index]) {
      continue;
    }
    if (isBuiltInTechnicalSpeakerLabel(name, new Set())) {
      continue;
    }
    addSpeakerNameKeys(keys, name);
  }
  return keys;
}

function normalizeKnownSpeakerNameCandidate(entry) {
  if (entry && typeof entry === "object") {
    const name = normalizeSpeakerLabelException(entry.name || entry.value || "");
    const key = normalizeWord(entry.key || name);
    return name && key ? { name, key } : null;
  }
  const name = normalizeSpeakerLabelException(entry);
  const key = normalizeWord(name);
  return name && key ? { name, key } : null;
}

function speakerNameSuggestionIsReliable(distance, sourceLength, candidateLength, similarity) {
  if (distance === 1) {
    return true;
  }
  const maxLength = Math.max(sourceLength, candidateLength);
  const lengthDelta = Math.abs(sourceLength - candidateLength);
  return distance === 2 && maxLength >= 10 && lengthDelta <= 1 && similarity >= 0.82;
}

function damerauLevenshteinDistance(left, right) {
  const a = Array.from(left || "");
  const b = Array.from(right || "");
  if (!a.length) {
    return b.length;
  }
  if (!b.length) {
    return a.length;
  }

  let previousPrevious = null;
  let previous = Array.from({ length: b.length + 1 }, (_, index) => index);
  for (let row = 1; row <= a.length; row += 1) {
    const current = [row];
    for (let column = 1; column <= b.length; column += 1) {
      const cost = a[row - 1] === b[column - 1] ? 0 : 1;
      current[column] = Math.min(
        current[column - 1] + 1,
        previous[column] + 1,
        previous[column - 1] + cost,
      );
      if (
        previousPrevious &&
        row > 1 &&
        column > 1 &&
        a[row - 1] === b[column - 2] &&
        a[row - 2] === b[column - 1]
      ) {
        current[column] = Math.min(current[column], previousPrevious[column - 2] + 1);
      }
    }
    previousPrevious = previous;
    previous = current;
  }
  return previous[b.length];
}

function findSimilarSpeakerNameSuggestions(nameCandidate, knownNameCandidates = [], limit = MAX_SPEAKER_NAME_SUGGESTIONS) {
  const source = normalizeWord(speakerNameCandidateFromLabel(nameCandidate));
  const sourceLength = Array.from(source).length;
  if (sourceLength < 2) {
    return [];
  }

  const ranked = [];
  const seen = new Set();
  for (const rawCandidate of knownNameCandidates || []) {
    const candidate = normalizeKnownSpeakerNameCandidate(rawCandidate);
    if (!candidate || seen.has(candidate.key) || candidate.key === source) {
      continue;
    }
    seen.add(candidate.key);
    const candidateLength = Array.from(candidate.key).length;
    const maxLength = Math.max(sourceLength, candidateLength);
    const distance = damerauLevenshteinDistance(source, candidate.key);
    const similarity = maxLength > 0 ? 1 - distance / maxLength : 0;
    if (distance <= 0 || !speakerNameSuggestionIsReliable(distance, sourceLength, candidateLength, similarity)) {
      continue;
    }
    ranked.push({
      name: candidate.name,
      distance,
      lengthDelta: Math.abs(sourceLength - candidateLength),
      similarity,
    });
  }

  return ranked
    .sort((left, right) => {
      if (left.distance !== right.distance) {
        return left.distance - right.distance;
      }
      if (left.lengthDelta !== right.lengthDelta) {
        return left.lengthDelta - right.lengthDelta;
      }
      if (left.similarity !== right.similarity) {
        return right.similarity - left.similarity;
      }
      return left.name.localeCompare(right.name, "ru");
    })
    .slice(0, Math.max(0, limit))
    .map((item) => item.name);
}

function labelHasCyrillicLetter(labelName) {
  return CYRILLIC_LETTER_PATTERN.test(String(labelName || ""));
}

function isOneLetterLabel(labelName) {
  return Array.from(speakerNameCandidateFromLabel(labelName)).length === 1;
}

function isBuiltInTechnicalSpeakerLabel(labelName, exceptionKeys) {
  const normalized = normalizeSpeakerLabelException(labelName);
  const key = speakerLabelExceptionKey(normalized);
  const baseKey = speakerLabelExceptionBaseKey(normalized);
  if (!normalized || !key) {
    return true;
  }
  if (exceptionKeys.has(key) || exceptionKeys.has(baseKey)) {
    return true;
  }
  if (BUILTIN_ROLE_LABEL_BASE_KEYS.has(baseKey) || NON_NAME_LABELS.has(baseKey)) {
    return true;
  }
  if (isOneLetterLabel(normalized)) {
    return true;
  }
  return false;
}

let referenceSpeakerNameKeys;

function readReferenceSpeakerNameKeys() {
  if (!referenceSpeakerNameKeys) {
    let content = "";
    try {
      content = fs.readFileSync(path.join(__dirname, "../dictionaries/given-names.txt"), "utf8");
    } catch {
      // Older or incomplete installations still use configured participants.
    }
    referenceSpeakerNameKeys = new Set(content.split(/\r?\n/u).filter(Boolean).map(referenceNameKey));
  }
  return referenceSpeakerNameKeys;
}

function referenceNameKey(name) {
  return normalizeWord(name.normalize("NFC").replace(/[\p{Pd}−]/gu, "-").replace(/[’']/gu, "ʼ"));
}

function isKnownSpeakerName(labelName, knownNameKeys, referenceKeys) {
  const candidate = speakerNameCandidateFromLabel(labelName);
  const firstWord = firstNaturalSpeakerNameWord(candidate);
  return knownNameKeys.has(normalizeWord(candidate))
    || knownNameKeys.has(normalizeWord(firstWord))
    || referenceKeys.has(referenceNameKey(candidate))
    || referenceKeys.has(referenceNameKey(firstWord));
}

function findUnknownSpeakerNameRanges(document, options = {}) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const knownNameKeys =
    options.knownNameKeys instanceof Set
      ? options.knownNameKeys
      : createKnownSpeakerNameKeySet(options.participantNames || []);
  const knownNameCandidates = Array.isArray(options.knownNameCandidates)
    ? options.knownNameCandidates
    : createKnownSpeakerNameCandidates(options.participantNames || []);
  const exceptionKeys =
    options.speakerLabelExceptionKeys instanceof Set
      ? options.speakerLabelExceptionKeys
      : collectSpeakerLabelExceptionKeys(options.speakerLabelExceptions || []);
  const referenceKeys = readReferenceSpeakerNameKeys();
  const result = [];

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    const parsed = parseSpeakerLabelCandidateInLine(lineText);
    if (!parsed) {
      continue;
    }
    if (isBuiltInTechnicalSpeakerLabel(parsed.labelName, exceptionKeys)) {
      continue;
    }
    const candidate = speakerNameCandidateFromLabel(parsed.labelName);
    if ((!labelHasCyrillicLetter(candidate) && (!PERSONAL_NAME_LABEL_PATTERN.test(candidate) || !/\p{Ll}/u.test(candidate)))
      || isKnownSpeakerName(parsed.labelName, knownNameKeys, referenceKeys)) {
      continue;
    }

    const highlightLength = Math.max(1, candidate.length);
    result.push({
      start: { line, character: parsed.start },
      end: { line, character: Math.min(parsed.end, parsed.start + highlightLength) },
      labelName: parsed.labelName,
      nameCandidate: candidate,
      nameSuggestions: findSimilarSpeakerNameSuggestions(candidate, knownNameCandidates),
    });
  }

  return result;
}

function findSingleLetterWordRanges(document, options = {}) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const allowed =
    options.allowedWords instanceof Set
      ? options.allowedWords
      : createSingleLetterWordExceptionSet(options.singleLetterWordExceptions || []);
  const result = [];

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    const speakerLabel = parseSpeakerLabelCandidateInLine(lineText);
    const pattern = new RegExp(WORD_TOKEN_PATTERN.source, WORD_TOKEN_PATTERN.flags);
    let match;
    while ((match = pattern.exec(lineText)) !== null) {
      const word = match[0];
      if (Array.from(word).length !== 1 || !isLowercaseLetter(word)) {
        continue;
      }
      const start = match.index;
      const end = start + word.length;
      if (isInsideSpeakerLabelPrefix(start, end, speakerLabel)) {
        continue;
      }
      if (allowed.has(normalizeWord(word))) {
        continue;
      }
      if (!hasSingleLetterErrorBoundaries(lineText, start, end)) {
        continue;
      }
      if (isSingleLetterAbbreviation(lineText, start, end, word)) {
        continue;
      }
      result.push({
        start: { line, character: start },
        end: { line, character: end },
        word,
      });
    }
  }

  return result;
}

function isInsideSpeakerLabelPrefix(start, end, parsedSpeakerLabel) {
  return (
    isLikelySpeakerLabelPrefix(parsedSpeakerLabel) &&
    start >= parsedSpeakerLabel.start &&
    end <= parsedSpeakerLabel.colon
  );
}

function isLikelySpeakerLabelPrefix(parsedSpeakerLabel) {
  if (!parsedSpeakerLabel) {
    return false;
  }
  const firstLetter = Array.from(String(parsedSpeakerLabel.labelName || "").trim())[0] || "";
  return !!firstLetter && !isLowercaseLetter(firstLetter);
}

function hasSingleLetterErrorBoundaries(lineText, start, end) {
  const before = start > 0 ? lineText[start - 1] : "";
  if (!/\s/u.test(before)) {
    return false;
  }
  if (end >= lineText.length) {
    return false;
  }
  return SINGLE_LETTER_AFTER_BOUNDARY_PATTERN.test(lineText[end] || "");
}

function isSingleLetterAbbreviation(lineText, start, end, word) {
  if (lineText[end] !== ".") {
    return false;
  }

  const key = normalizeWord(word);
  if (COMMON_DOTTED_SINGLE_LETTER_ABBREVIATIONS.has(key)) {
    return true;
  }

  const prefix = lineText.slice(0, start);
  return ["д", "е", "п", "н"].includes(key) && /(?:^|\s)т\.\s*$/u.test(prefix);
}

function createSingleLetterWordFixPlan(document, problem) {
  if (!document || !problem || !problem.start || !problem.end) {
    return null;
  }

  const line = Number(problem.start.line);
  const startCharacter = Number(problem.start.character);
  const endCharacter = Number(problem.end.character);
  if (!Number.isInteger(line) || !Number.isInteger(startCharacter) || !Number.isInteger(endCharacter)) {
    return null;
  }

  const lineText = documentLineText(document, line);
  let deleteStart = startCharacter;
  let deleteEnd = endCharacter;
  if (deleteStart > 0 && /\s/u.test(lineText[deleteStart - 1] || "")) {
    while (deleteStart > 0 && /\s/u.test(lineText[deleteStart - 1] || "")) {
      deleteStart -= 1;
    }
  } else {
    while (deleteEnd < lineText.length && /\s/u.test(lineText[deleteEnd] || "")) {
      deleteEnd += 1;
    }
  }

  return {
    start: { line, character: deleteStart },
    end: { line, character: deleteEnd },
    replacement: "",
  };
}

function createUnknownSpeakerNameHoverDetails(match) {
  const name = String((match && (match.nameCandidate || match.labelName)) || "").trim();
  return `Имени «${name}» нет в справочнике и личном словаре TypeMate. Проверьте написание или добавьте имя через быстрые исправления.`;
}

function createSingleLetterWordHoverDetails(match) {
  const word = String((match && match.word) || "").trim();
  return `Одиночная строчная буква «${word}» похожа на случайно оставленный символ.`;
}

module.exports = {
  DEFAULT_SINGLE_LETTER_WORD_EXCEPTIONS,
  SPEAKER_LABEL_PREFIX_PATTERN,
  parseSpeakerLabelCandidateInLine,
  createSingleLetterWordExceptionSet,
  createKnownSpeakerNameCandidates,
  createKnownSpeakerNameKeySet,
  findSimilarSpeakerNameSuggestions,
  firstNaturalSpeakerNameWord,
  speakerNameCandidateFromLabel,
  participantNameInSpeakerLabel,
  collectNewParticipantNames,
  isBuiltInTechnicalSpeakerLabel,
  isKnownSpeakerName,
  findUnknownSpeakerNameRanges,
  findSingleLetterWordRanges,
  createSingleLetterWordFixPlan,
  createUnknownSpeakerNameHoverDetails,
  createSingleLetterWordHoverDetails,
};
