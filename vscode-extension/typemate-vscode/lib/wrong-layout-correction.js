const fs = require("node:fs");
const path = require("node:path");
const { russianSpellingWordStatus } = require("./russian-spelling-problems");
const { isLineBreakInsertion } = require("./text-char-utils");
const languageModel = require("../dictionaries/layout-language-model.json");

const RUSSIAN_KEYS = "йцукенгшщзхъфывапролджэячсмитьбюё";
const ENGLISH_KEYS = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`";
const SHIFTED_ENGLISH_KEYS = "QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>~";
const languageProfiles = Object.fromEntries(Object.entries(languageModel).map(([language, { pairs, triples }]) =>
  [language, { pairs: new Set(pairs.split(" ")), triples: new Set(triples.split(" ")) }]));
const ENGLISH_KEYBOARD_TERM = /^[a-z0-9][a-z0-9.'-]{1,31}$/u;
const SHORT_WORDS_IN_ENGLISH = new Set([
  "am", "an", "and", "are", "as", "at", "be", "but", "by", "can", "did", "do", "for", "get", "got", "has",
  "had", "he", "her", "him", "his", "how", "if", "in", "is", "it", "let", "may", "me", "my", "new", "no", "nor",
  "not", "now", "of", "off", "on", "one", "or", "out", "our", "own", "per", "put", "say", "see", "she", "so",
  "the", "to", "too", "try", "two", "up", "use", "was", "way", "we", "who", "why", "yet", "you",
]);
const ENGLISH_PAIRS = new Set([
  "back up", "check in", "check out", "close up", "flash up", "follow up", "hold on", "line up", "log in", "log on",
  "log out", "pepsi max", "pick up", "pop up", "power off", "power on", "power up", "round up", "set up",
  "show up", "sign in", "sign out",
  "sign up", "stand by", "stand up", "start up", "take off", "take up", "top up", "turn off", "turn on", "wake up",
]);
let layoutVocabulary;

function readLayoutVocabulary() {
  if (layoutVocabulary) {
    return layoutVocabulary;
  }
  const words = new Set();
  const pairs = new Set(ENGLISH_PAIRS);
  for (const filename of ["en-layout-wordfreq.txt", "en-layout-terms.txt", "en-layout-geonames.txt"]) {
    try {
      const file = path.join(__dirname, "../dictionaries", filename);
      for (const line of fs.readFileSync(file, "utf8").split(/\r?\n/u)) {
        const term = line.trim().toLowerCase();
        if (term.length >= 3 && ENGLISH_KEYBOARD_TERM.test(term)) {
          words.add(term);
          continue;
        }
        const parts = term.split(" ");
        if (parts.length === 2 && parts.every((part) => ENGLISH_KEYBOARD_TERM.test(part))) {
          pairs.add(term);
        }
      }
    } catch (error) {
      console.warn(`TypeMate: unable to load keyboard correction vocabulary ${filename}`, error);
    }
  }
  layoutVocabulary = { words, pairs, pairEndings: new Set(Array.from(pairs, (pair) => pair.split(" ")[1])) };
  return layoutVocabulary;
}

function translateRussianKeys(word) {
  let translated = "";
  for (const letter of word) {
    if (/[0-9-]/u.test(letter)) {
      translated += letter;
      continue;
    }
    const lower = letter.toLowerCase();
    const index = RUSSIAN_KEYS.indexOf(lower);
    if (index < 0) {
      return "";
    }
    translated += lower === letter ? ENGLISH_KEYS[index] : SHIFTED_ENGLISH_KEYS[index];
  }
  return translated;
}

function translateEnglishKeys(word) {
  let translated = "";
  for (const letter of word) {
    if (letter === "-") {
      translated += letter;
      continue;
    }
    const plain = ENGLISH_KEYS.indexOf(letter);
    const shifted = SHIFTED_ENGLISH_KEYS.indexOf(letter);
    if (plain < 0 && shifted < 0) {
      return "";
    }
    translated += plain >= 0 ? RUSSIAN_KEYS[plain] : RUSSIAN_KEYS[shifted].toUpperCase();
  }
  return translated;
}

function unusualSequences(word, profile) {
  let pairs = 0;
  let triples = 0;
  for (const part of word.replaceAll("ё", "е").split("-")) {
    const bounded = "^" + part + "$";
    for (let index = 0; index < bounded.length - 1; index += 1) {
      if (!profile.pairs.has(bounded.slice(index, index + 2))) pairs += 1;
      if (index + 2 < bounded.length && !profile.triples.has(bounded.slice(index, index + 3))) triples += 1;
    }
  }
  return { pairs, triples };
}

function plausibleLayoutChange(original, converted, from, to, knownTarget = false) {
  if (converted.length < (knownTarget ? 4 : 5) || !/^[a-zа-яё]+(?:-[a-zа-яё]+)*$/iu.test(converted)) {
    return false;
  }
  const source = unusualSequences(original, languageProfiles[from]);
  if (knownTarget) {
    return (source.pairs >= 1 || source.triples >= Math.max(2, Math.ceil(original.length * 0.3))) &&
      unusualSequences(converted, languageProfiles[to]).pairs <= 1;
  }
  if (source.pairs < 1 || source.triples < Math.max(3, Math.ceil(original.length * 0.5))) {
    return false;
  }
  const target = unusualSequences(converted, languageProfiles[to]);
  return target.pairs === 0 && target.triples <= Math.floor(converted.length / 5);
}

function wordBeforeBoundary(text, boundaryCharacter, delimiter) {
  const hasLineBreak = delimiter !== " ";
  if (hasLineBreak ? text.length !== boundaryCharacter : text[boundaryCharacter] !== " ") {
    return null;
  }
  const prefix = text.slice(0, boundaryCharacter);
  const match = /(?:^|[\s(\[«„“"'—–])([А-Яа-яЁё0-9]+(?:-[А-Яа-яЁё0-9]+)*)([,.!?;:…)\]}»”"]*)$/u.exec(prefix);
  if (!match || match[1].length < 2 || match[1].length > 32 || !/[А-Яа-яЁё]/u.test(match[1])) {
    return null;
  }
  const end = boundaryCharacter - match[2].length;
  return { word: match[1], start: end - match[1].length, end, suffix: match[2] };
}

function englishKeysBeforeBoundary(text, boundaryCharacter, delimiter) {
  if (delimiter === " " ? text[boundaryCharacter] !== " " || /^[A-Za-z0-9_]/u.test(text[boundaryCharacter + 1] || "")
      : text.length !== boundaryCharacter) {
    return null;
  }
  const prefix = text.slice(0, boundaryCharacter);
  const match = /(?:^|[\s(«„“"—–])([\[{\x60~]?[A-Za-z][A-Za-z[\]{};:'"\x60~<>.,-]*?)([,.!?;:…)\]}»”"]*)$/u.exec(prefix);
  if (!match || match[1].length < 4 || match[1].length > 32 ||
      /\.(?:com|org|net|ru|kz|io|txt|srt|pdf|json)$/iu.test(match[1])) {
    return null;
  }
  const end = boundaryCharacter - match[2].length;
  return { word: match[1], start: end - match[1].length, end, suffix: match[2] };
}

function captureWrongLayoutCandidate(event) {
  const { document, contentChanges } = event ?? {};
  if (event?.reason !== undefined || contentChanges?.length !== 1) {
    return null;
  }
  const { range, rangeLength, text } = contentChanges[0];
  if (rangeLength !== 0 || (text !== " " && !isLineBreakInsertion(text))) {
    return null;
  }
  const { line, character } = range.start;
  return wrongLayoutCandidateAtBoundary(document, line, character, text);
}

function wrongLayoutCandidateAtBoundary(document, line, character, delimiter) {
  if (!["plaintext", "srt"].includes(document?.languageId) || !["file", "untitled"].includes(document.uri?.scheme) ||
      line >= document.lineCount) {
    return null;
  }
  const text = document.lineAt(line).text;
  const russian = wordBeforeBoundary(text, character, delimiter);
  const original = russian || englishKeysBeforeBoundary(text, character, delimiter);
  const replacement = !original ? "" : russian ? translateRussianKeys(original.word) : translateEnglishKeys(original.word);
  return replacement ? { ...original, line, character, delimiter, replacement, from: russian ? "ru" : "en" } : null;
}

function englishWordBefore(text, wordStart) {
  const prefix = text.slice(0, wordStart);
  const match = /(?:^|[\s(\[«„“"'—–])([A-Za-z0-9][A-Za-z0-9.'-]*)[ \t]+$/u.exec(prefix);
  return match ? { word: match[1], start: prefix.trimEnd().length - match[1].length } : null;
}

// Reuse an unambiguous spelling already present in the same part of the
// transcript. Never persist this context or scan the whole document per key.
function repeatsEnglishEnding(document, line, start, original, translated) {
  if (original !== original.toLowerCase() || !SHORT_WORDS_IN_ENGLISH.has(translated)) return false;
  const prefix = document.lineAt(line).text.slice(Math.max(0, start - 2048), start);
  const head = /(?:^|[\s(«„“"—–])([а-яё]{3,32})[ \t]+$/iu.exec(prefix)?.[1];
  if (!head) return false;
  // Both interpolated tokens contain letters only.
  const phrase = new RegExp('(?:^|[\\s(«„“"—–])' + head + '[ \\t]+(' + translated + '|' + original +
    ')(?=$|[\\s,!?;:…)»”"]|\\.(?![\\p{L}\\p{N}]))', 'giu');
  let found = false;
  for (let i = line; i >= Math.max(0, line - 8); i -= 1) {
    const before = i === line ? prefix : document.lineAt(i).text.slice(-2048);
    for (const match of before.matchAll(phrase)) {
      if (match[1] !== translated) return false;
      found = true;
    }
  }
  return found;
}

function createWrongLayoutCorrectionPlan(document, candidate, previousCorrection, {
  russianWordStatus = russianSpellingWordStatus,
  isCatalogTitleWord = () => false,
  allowStandaloneUp = false,
} = {}) {
  if (!candidate || candidate.line >= document.lineCount) {
    return null;
  }
  const text = document.lineAt(candidate.line).text;
  const readWord = candidate.from === "en" ? englishKeysBeforeBoundary : wordBeforeBoundary;
  const live = readWord(text, candidate.character, candidate.delimiter);
  if (!live || live.start !== candidate.start || live.word !== candidate.word || live.suffix !== candidate.suffix) {
    return null;
  }

  const translated = candidate.replacement.toLowerCase();
  const { words, pairs, pairEndings } = readLayoutVocabulary();
  if (candidate.from === "en") {
    const source = live.word.toLowerCase();
    if (words.has(source) || SHORT_WORDS_IN_ENGLISH.has(source) || isCatalogTitleWord(source)) {
      return null;
    }
    const status = russianWordStatus(candidate.replacement);
    if (status === "loading" || !plausibleLayoutChange(source, translated, "en", "ru", status !== "unknown")) {
      return null;
    }
    return {
      start: { line: candidate.line, character: live.start },
      end: { line: candidate.line, character: live.end },
      replacement: candidate.replacement,
    };
  }
  const previous = translated.length < 4 || pairEndings.has(translated) ? englishWordBefore(text, live.start) : null;
  const pair = previous && pairs.has(`${previous.word.toLowerCase()} ${translated}`);
  const continuesCorrection = previous && previousCorrection?.line === candidate.line &&
    previousCorrection.character === previous.start && previousCorrection.word === previous.word;
  const afterEnglishWithPunctuation = previous && live.word === live.word.toLowerCase() && /[,.!?;:…]/u.test(live.suffix) &&
    (words.has(previous.word.toLowerCase()) || SHORT_WORDS_IN_ENGLISH.has(previous.word.toLowerCase()) ||
      isCatalogTitleWord(previous.word.toLowerCase()));
  const repeatedEnding = translated.length < 4 && !previous &&
    repeatsEnglishEnding(document, candidate.line, live.start, live.word, translated);
  const standaloneUp = (allowStandaloneUp || afterEnglishWithPunctuation || repeatedEnding) &&
    translated === "up" && live.word !== "ГЗ";
  const precedingRaw = !previous && pairEndings.has(translated) && text[live.start - 1] === " "
    ? wordBeforeBoundary(text, live.start - 1, " ")
    : null;
  const precedingReplacement = precedingRaw?.end === live.start - 1 ? translateRussianKeys(precedingRaw.word) : "";
  const typedPair = precedingReplacement && pairs.has(`${precedingReplacement.toLowerCase()} ${translated}`);
  const knownEnglish = standaloneUp || pair || typedPair || repeatedEnding || words.has(translated) ||
    ((continuesCorrection || afterEnglishWithPunctuation) && SHORT_WORDS_IN_ENGLISH.has(translated)) ||
    (translated.length >= 4 && isCatalogTitleWord(translated));
  if (!knownEnglish && !plausibleLayoutChange(live.word.toLowerCase(), translated, "ru", "en")) {
    return null;
  }
  const russianStatus = russianWordStatus(live.word);
  // The double-space gesture also allows standalone «гз»/«Гз». Keep «ГЗ» as
  // an abbreviation unless the preceding converted word establishes the phrase.
  const convertPair = typedPair && russianWordStatus(precedingRaw.word) === "unknown";
  const canReadUp = translated === "up" && (standaloneUp || (pair && continuesCorrection) || convertPair);
  if (russianStatus !== "unknown" && !(russianStatus === "known" && canReadUp)) {
    return null;
  }
  if (typedPair && !convertPair && !words.has(translated)) {
    return null;
  }
  return {
    start: { line: candidate.line, character: convertPair ? precedingRaw.start : live.start },
    end: { line: candidate.line, character: live.end },
    replacement: convertPair ? `${precedingReplacement} ${candidate.replacement}` : candidate.replacement,
  };
}

module.exports = { captureWrongLayoutCandidate, wrongLayoutCandidateAtBoundary, createWrongLayoutCorrectionPlan };
