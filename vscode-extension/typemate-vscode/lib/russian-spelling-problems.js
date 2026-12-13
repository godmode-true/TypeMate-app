const { RUSSIAN_LETTERS, swapLetters, loadRussianSpellingDictionary } = require("./russian-spelling-dictionary");
const { spellingRuleFixes } = require("./russian-spelling-rules");
const { isLineBreakInsertion } = require("./text-char-utils");
const { CORRECTION_CATEGORY_SPELLING, CORRECTION_CATEGORY_AGREEMENT } = require("./sage-correction-categories");
const { RUSSIAN_CASE_GOVERNMENT_SOURCE, findRussianCaseGovernmentIssues } = require("./russian-case-government");
const { findRussianAgreementIssues } = require("./russian-agreement");
const { readSageProtectedDictionaryEntries } = require("./sage-correction-problems");
const { readHotstringCatalogRevision } = require("./hotstring-catalog");
const { acceptedWordsVersion } = require("./accepted-words");
const { normalizeWord } = require("./text-normalize");
const { parseSpeakerLabelCandidateInLine } = require("./local-text-problems");
const { createProblemKey } = require("./problem-collection");
const { getNavigationConfig } = require("./problem-navigation-shared");
const { isSpellingReplacementPair } = require("./spelling-replacements");
const {
  PROBLEM_KIND_TEXT_CORRECTION,
  PROBLEM_KIND_REPEATED_WORD,
  documentLineText,
  documentProblemDocumentId,
  problemRangesIntersect,
  shouldScanDocument,
} = require("./problem-shared");

const RUSSIAN_SPELLING_SOURCE = "russianSpelling";
const LINK_OR_WORD = /(?:[\p{L}][\p{L}\d+.-]*:\/\/|www\.)[^\s<>]+|[\p{L}\p{N}_.+-]+@[\p{L}\p{N}.-]+|[\p{L}\p{M}\p{N}_]+(?:[-‐‑][\p{L}\p{M}\p{N}_]+)*/giu;
const RUSSIAN_WORD = /^(?:[а-яё]{2,32}(?:-[а-яё]{1,32})*|в-(?:общем|принципе))$/iu;
const RUSSIAN_CASE = /^[А-ЯЁ]?[а-яё]+(?:-[А-ЯЁ]?[а-яё]*)*$/u;
const RUSSIAN_ACCIDENTAL_FINAL_CAPITAL = /^[А-ЯЁ]?[а-яё]{2,}[А-ЯЁ]$/u;
const ADJACENT_SWAP_RANK = 0;
const MISSING_SOFT_SIGN_RANK = 1;
const UNSTRESSED_VOWEL_RANK = 2;
const MISSING_DOUBLE_RANK = 2;
const SINGLE_EDIT_RANK = 3;
const NEARBY_SWAP_RANK = 4;
const LETTER_MOVE_RANK = 5;
const TWO_EDIT_RANK = 7;
const SUPPLEMENTAL_RANK_PENALTY = 2;
const UNATTESTED_RANK_PENALTY = 4;
// ru-spacing stores count.bit_length(). A score of 9 means at least 256 occurrences.
const COMMON_SHORT_WORD_FREQUENCY = 9;
const UNSTRESSED_VOWEL_PAIRS = new Set(["ао", "оа", "еи", "ие", "ея", "яе"]);
const languageIssuesByDocument = new WeakMap();
const suggestionsByWord = new Map();
let dictionary;
let dictionaryRequested = false;
let protectedWordsRevision;
let protectedWords = new Set();

function russianSpellingRevision(document, config) {
  if (!shouldScanDocument(document) || document.languageId === "markdown" || !config?.get("russianSpellingEnabled", true)) {
    return "off";
  }
  return ensureRussianSpellingDictionary() ? updateProtectedWords() : "loading";
}

function spellingWordAtBoundary(document, line, character, delimiter) {
  const lineBreak = isLineBreakInsertion(delimiter);
  if (!["plaintext", "srt"].includes(document.languageId) || !["file", "untitled"].includes(document.uri?.scheme) ||
      line >= document.lineCount || (!lineBreak && !/^[ .,!…?;]$/u.test(delimiter))) {
    return null;
  }
  const text = documentLineText(document, line);
  if (lineBreak ? text.length !== character : text[character] !== delimiter || /^[\p{L}\p{N}_]/u.test(text[character + 1] || "")) {
    return null;
  }
  const original = /(?:^|[\s([«„“"'—–])([А-Яа-яЁё]+(?:-[А-Яа-яЁё]+)*)$/u.exec(text.slice(0, character))?.[1];
  if (!original) {
    return null;
  }
  const startCharacter = character - original.length;
  if (startCharacter <= (parseSpeakerLabelCandidateInLine(text)?.colon ?? -1)) {
    return null;
  }
  return { original, start: { line, character: startCharacter }, end: { line, character } };
}

function createRememberedSpellingPlan(document, line, character, delimiter, rules) {
  const word = rules && spellingWordAtBoundary(document, line, character, delimiter);
  const key = word?.original.toLowerCase();
  if (!key || !Object.hasOwn(rules, key) || !isSpellingReplacementPair(word.original, rules[key])) {
    return null;
  }
  const { original, start, end } = word;
  const inputParts = original.split("-");
  const replacement = rules[key].split("-").map((part, index) => {
    const input = inputParts[index];
    if (original === original.toUpperCase()) return part.toUpperCase();
    if (input && /^[А-ЯЁ]/u.test(input)) return part[0].toUpperCase() + part.slice(1);
    return part.toLowerCase();
  }).join("-");
  return { start, end, replacement };
}

function lowercaseAccidentalFinalCapital(word) {
  return RUSSIAN_ACCIDENTAL_FINAL_CAPITAL.test(word)
    ? word.slice(0, -1) + word.at(-1).toLowerCase()
    : "";
}

function createUniqueRussianSpellingPlan(document, line, character, delimiter) {
  const word = spellingWordAtBoundary(document, line, character, delimiter);
  if (!word || !RUSSIAN_WORD.test(word.original) || word.original.length > 32) {
    return null;
  }
  const capitalization = lowercaseAccidentalFinalCapital(word.original);
  if (!capitalization && !RUSSIAN_CASE.test(word.original)) return null;
  const status = russianSpellingWordStatus(word.original);
  if (status === "protected" || status === "loading") return null;
  if (capitalization) return status === "known" ? { ...word, replacement: capitalization } : null;
  if ((status === "known" && !dictionary.suggestWordSplit(word.original)) ||
      (word.original.includes("-") && word.original.split("-").every(isKnownWord))) {
    return null;
  }
  const fixes = russianSpellingSuggestions(word.original);
  if (fixes.length !== 1 || fixes[0].requiresSelection) {
    return null;
  }
  return { ...word, replacement: fixes[0].replacement };
}

function ensureRussianSpellingDictionary() {
  if (!dictionaryRequested) {
    dictionaryRequested = true;
    loadRussianSpellingDictionary().then((loaded) => {
      dictionary = loaded;
      getNavigationConfig().scheduleDocumentDecorationsUpdate(undefined, { immediate: true });
    }).catch((error) => console.error("TypeMate: unable to load the Russian spelling dictionary", error));
  }
  return dictionary;
}

function updateProtectedWords() {
  const names = getNavigationConfig().readParticipantNames();
  const revision = JSON.stringify([acceptedWordsVersion(), names, readHotstringCatalogRevision()]);
  if (revision !== protectedWordsRevision) {
    protectedWords = new Set([...names, ...readSageProtectedDictionaryEntries()].flatMap((entry) =>
      [entry, ...entry.split(/\s+/u)].map(normalizeWord),
    ));
    protectedWordsRevision = revision;
    suggestionsByWord.clear();
  }
  return revision;
}

function findLineLanguageIssues(text) {
  const words = [];
  const labelEnd = (parseSpeakerLabelCandidateInLine(text)?.colon ?? -1) + 1;
  const tokens = [...text.matchAll(LINK_OR_WORD)];
  for (const match of tokens) {
    const fragment = match[0];
    const word = fragment.replace(/[‐‑]/gu, "-");
    if (fragment.length > 32 || match.index < labelEnd || !RUSSIAN_WORD.test(word)) continue;
    const replacement = lowercaseAccidentalFinalCapital(word);
    if (replacement && dictionary.hasWord(replacement) && !dictionary.hasPlaceName(replacement)) {
      words.push({ fragment, offset: match.index, replacement, capitalization: true });
      continue;
    }
    if (!RUSSIAN_CASE.test(word) || dictionary.hasPlaceName(word)) continue;
    const rankedFixes = spellingRuleFixes(word, dictionary, match, text);
    if (rankedFixes) {
      if (rankedFixes.length) words.push({ fragment, offset: match.index, rankedFixes });
      continue;
    }
    if ((isKnownWord(word) && !dictionary.suggestWordSplit(word)) ||
        (word.includes("-") && word.split("-").every(isKnownWord))) continue;
    words.push({ fragment, offset: match.index });
  }
  return words.concat(
    findRussianCaseGovernmentIssues(text, tokens, labelEnd, dictionary),
    findRussianAgreementIssues(text, tokens, labelEnd, dictionary),
  );
}

function isKnownWord(word) {
  return dictionary.hasPlaceName(word) || dictionary.hasWord(word) || dictionary.hasPossibleNegatedAdjective(word);
}

function russianSpellingWordStatus(word) {
  if (!ensureRussianSpellingDictionary()) {
    return "loading";
  }
  updateProtectedWords();
  if (protectedWords.has(normalizeWord(word)) || dictionary.hasPlaceName(word)) {
    return "protected";
  }
  return isKnownWord(word) ? "known" : "unknown";
}

function getLineLanguageIssues(document) {
  const previous = languageIssuesByDocument.get(document);
  if (previous && Number.isInteger(document.version) && previous.version === document.version) {
    return previous.lines;
  }
  const byText = new Map();
  const lines = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    const text = documentLineText(document, line);
    const words = byText.get(text) ?? previous?.byText.get(text) ?? findLineLanguageIssues(text);
    byText.set(text, words);
    if (words.length) {
      lines.push({ line, words });
    }
  }
  languageIssuesByDocument.set(document, { version: document.version, byText, lines });
  return lines;
}

function collectRussianSpellingProblems(document, revision, otherProblems) {
  if (revision === "off" || revision === "loading") {
    return [];
  }
  const overlapping = new Map();
  for (const problem of otherProblems) {
    if (problem.kind === PROBLEM_KIND_TEXT_CORRECTION || problem.kind === PROBLEM_KIND_REPEATED_WORD) {
      for (let line = problem.start.line; line <= problem.end.line; line += 1) {
        if (!overlapping.has(line)) {
          overlapping.set(line, []);
        }
        overlapping.get(line).push(problem);
      }
    }
  }
  const result = [];
  const documentId = documentProblemDocumentId(document);
  for (const { line, words } of getLineLanguageIssues(document)) {
    for (const { fragment, offset, replacement, rankedFixes, preposition, caseName, relatedWord, source, details, capitalization } of words) {
      if (protectedWords.has(normalizeWord(fragment)) || (relatedWord && protectedWords.has(normalizeWord(relatedWord)))) {
        continue;
      }
      const problem = {
        kind: PROBLEM_KIND_TEXT_CORRECTION,
        correctionCategory: replacement && !capitalization ? CORRECTION_CATEGORY_AGREEMENT : CORRECTION_CATEGORY_SPELLING,
        source: source || (preposition ? RUSSIAN_CASE_GOVERNMENT_SOURCE : RUSSIAN_SPELLING_SOURCE),
        title: capitalization ? "Лишняя заглавная буква" : source ? "Согласование слов" : preposition ? "Падеж после предлога" : "Возможная опечатка",
        details: details || (capitalization ? `Последняя буква должна быть строчной. «${replacement}».` :
           preposition ? `После «${preposition}» нужен ${caseName} падеж.` : `Проверьте написание «${fragment}».`),
        ...(rankedFixes ? { rankedFixes } : replacement ? { replacement, rankedFixes: [{ replacement }] } : {}),
        start: { line, character: offset },
        end: { line, character: offset + fragment.length },
        fragment,
        documentId,
      };
      if (!overlapping.get(line)?.some((other) => problemRangesIntersect(problem, other))) {
        problem.key = createProblemKey(problem.kind, problem, document);
        result.push(problem);
      }
    }
  }
  return result;
}

function russianSpellingSuggestions(fragment) {
  if (suggestionsByWord.has(fragment)) {
    return suggestionsByWord.get(fragment);
  }
  const word = fragment.toLowerCase().replace(/[‐‑]/gu, "-");
  if (!dictionary || !RUSSIAN_WORD.test(word) || word.length > 32) {
    return [];
  }
  const ruleFixes = spellingRuleFixes(fragment.replace(/[‐‑]/gu, "-"), dictionary);
  if (ruleFixes) return ruleFixes;
  const suggestions = new Map();
  const doubled = new Set();
  const short = word.length <= 4 && !word.includes("-");
  function add(candidate, rank = SINGLE_EDIT_RANK) {
    if (candidate.length >= 2 && candidate !== word && !suggestions.has(candidate) &&
        (!short || dictionary.isShortSuggestion(candidate)) && dictionary.hasWord(candidate)) {
      suggestions.set(candidate, rank);
    }
  }

  for (let index = 0; index + 1 < word.length; index += 1) {
    add(swapLetters(word, index, index + 1), ADJACENT_SWAP_RANK);
  }
  const transpositions = suggestions.size;
  for (let index = 0; index <= word.length; index += 1) {
    const prefix = word.slice(0, index);
    const rest = word.slice(index);
    if (rest) {
      add(prefix + rest.slice(1));
      if (rest[0] === rest[1]) doubled.add(prefix + rest.slice(1));
    }
    for (const letter of RUSSIAN_LETTERS) {
      const missedDouble = short && (letter === rest[0] || letter === prefix.at(-1));
      add(prefix + letter + rest, missedDouble ? MISSING_DOUBLE_RANK : SINGLE_EDIT_RANK);
      if (rest) {
        const rank = UNSTRESSED_VOWEL_PAIRS.has(rest[0] + letter) ? UNSTRESSED_VOWEL_RANK : SINGLE_EDIT_RANK;
        add(prefix + letter + rest.slice(1), rank);
      }
    }
  }
  if (word.length >= 5) {
    for (let index = 0; index + 2 < word.length; index += 1) {
      const letters = word.slice(index, index + 3);
      if (letters.includes("-")) {
        continue;
      }
      if (word[index] !== word[index + 2]) {
        add(swapLetters(word, index, index + 2), NEARBY_SWAP_RANK);
      }
      const prefix = word.slice(0, index);
      const suffix = word.slice(index + 3);
      add(prefix + letters.slice(1) + letters[0] + suffix, LETTER_MOVE_RANK);
      add(prefix + letters[2] + letters.slice(0, 2) + suffix, LETTER_MOVE_RANK);
    }
  }

  const parts = fragment.split(/[-‐‑]/u);
  const hyphen = fragment.match(/[‐‑]/u)?.[0] ?? "-";
  const split = RUSSIAN_CASE.test(fragment) && !protectedWords.has(normalizeWord(fragment))
    ? dictionary.suggestWordSplit(fragment)
    : "";
  // For equally plausible edits, keep the visible ending when the typo can
  // be explained by a change earlier in the word.
  const ending = word.length >= 5 && !word.includes("-") ? word.slice(-2) : "";
  // A missing soft sign in «говориш» or «боишся» explains the final ш.
  // Keep other inflections available instead of committing to the subject's person.
  const secondPerson = word.replace(/([еиё]ш)(ся)?$/u, "$1ь$2");
  const ranked = [...suggestions].map(([candidate, editRank]) => {
    const inMainDictionary = dictionary.hasCSpellWord(candidate);
    const frequency = dictionary.wordFrequency(candidate);
    // Both a repeated key and a swap can produce dictionary words. Let usage
    // break that tie, and keep unattested forms behind ordinary single edits.
    let rank = editRank;
    if (candidate === secondPerson) rank = MISSING_SOFT_SIGN_RANK;
    else if (doubled.has(candidate) && frequency) rank = ADJACENT_SWAP_RANK;
    if (!frequency) rank += UNATTESTED_RANK_PENALTY;
    return {
      candidate, editRank, inMainDictionary,
      rank: rank + (inMainDictionary ? 0 : SUPPLEMENTAL_RANK_PENALTY),
      keepsEnding: Number(ending !== "" && candidate.endsWith(ending)),
      frequency,
    };
  }).sort((a, b) => a.rank - b.rank || b.keepsEnding - a.keepsEnding || b.frequency - a.frequency);

  // Use the broader search only when the direct search offers no established
  // word. Keep the extra options few and require an explicit selection.
  if (!split && word.length >= 6 && !word.includes("-") &&
      !ranked.some(({ editRank, inMainDictionary, frequency }) =>
        editRank === ADJACENT_SWAP_RANK || inMainDictionary || frequency > 0)) {
    const distant = new Map();
    dictionary.forEachTwoEditWord(word, (candidate) => {
      const frequency = dictionary.wordFrequency(candidate);
      if (frequency > 0 && !suggestions.has(candidate)) {
        distant.set(candidate, { candidate, editRank: TWO_EDIT_RANK, frequency });
      }
    });
    // At distance two, a length difference of two preserves every typed
    // letter (or deletes only the two extra ones).
    ranked.push(...[...distant.values()].sort((a, b) =>
      Math.abs(b.candidate.length - word.length) - Math.abs(a.candidate.length - word.length) ||
        b.frequency - a.frequency,
    ).slice(0, 3));
  }

  // Short tokens have many accidental neighbours (initials, codes and
  // abbreviations). Pruning the menu alone must never authorize an edit.
  const limit = short ? 4 : split ? 7 : 8;
  const result = ranked.slice(0, limit).map(({ candidate, editRank, frequency }) => {
    const uncertainShort = short && (word.length < 3 || editRank !== ADJACENT_SWAP_RANK ||
      frequency < COMMON_SHORT_WORD_FREQUENCY);
    const replacement = candidate.split("-").map((part, index) =>
      part && /^[А-ЯЁ]/u.test(parts[index] ?? "") ? part[0].toUpperCase() + part.slice(1) : part,
    ).join(hyphen);
    return {
      replacement,
      isPreferred: !split && candidate === ranked[0].candidate && editRank === ADJACENT_SWAP_RANK && transpositions === 1 && word.length >= 4,
      ...(uncertainShort || editRank >= LETTER_MOVE_RANK || candidate === secondPerson ? { requiresSelection: true } : {}),
    };
  });
  if (split) result.unshift({ replacement: split, isPreferred: true });
  if (suggestionsByWord.size >= 512) {
    suggestionsByWord.delete(suggestionsByWord.keys().next().value);
  }
  suggestionsByWord.set(fragment, result);
  return result;
}

module.exports = {
  RUSSIAN_SPELLING_SOURCE,
  russianSpellingRevision,
  russianSpellingWordStatus,
  collectRussianSpellingProblems,
  russianSpellingSuggestions,
  createRememberedSpellingPlan,
  createUniqueRussianSpellingPlan,
};
