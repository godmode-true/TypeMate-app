const fs = require("node:fs");
const path = require("node:path");
const { russianSpellingWordStatus } = require("./russian-spelling-problems");

const RUSSIAN_KEYS = "йцукенгшщзхъфывапролджэячсмитьбюё";
const ENGLISH_KEYS = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`";
const SHIFTED_ENGLISH_KEYS = "QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>~";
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

function captureWrongLayoutCandidate(event) {
  const { document, contentChanges } = event ?? {};
  if (event?.reason !== undefined || contentChanges?.length !== 1) {
    return null;
  }
  const { range, rangeLength, text } = contentChanges[0];
  if (rangeLength !== 0 || ![" ", "\n", "\r\n"].includes(text)) {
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
  const original = wordBeforeBoundary(document.lineAt(line).text, character, delimiter);
  const replacement = original ? translateRussianKeys(original.word) : "";
  return replacement ? { ...original, line, character, delimiter, replacement } : null;
}

function englishWordBefore(text, wordStart) {
  const prefix = text.slice(0, wordStart);
  const match = /(?:^|[\s(\[«„“"'—–])([A-Za-z0-9][A-Za-z0-9.'-]*)[ \t]+$/u.exec(prefix);
  return match ? { word: match[1], start: prefix.trimEnd().length - match[1].length } : null;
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
  const live = wordBeforeBoundary(text, candidate.character, candidate.delimiter);
  if (!live || live.start !== candidate.start || live.word !== candidate.word || live.suffix !== candidate.suffix) {
    return null;
  }

  const translated = candidate.replacement.toLowerCase();
  const { words, pairs, pairEndings } = readLayoutVocabulary();
  const previous = translated.length < 4 || pairEndings.has(translated) ? englishWordBefore(text, live.start) : null;
  const pair = previous && pairs.has(`${previous.word.toLowerCase()} ${translated}`);
  const continuesCorrection = previous && previousCorrection?.line === candidate.line &&
    previousCorrection.character === previous.start && previousCorrection.word === previous.word;
  const afterEnglishWithPunctuation = previous && live.word === live.word.toLowerCase() && /[,.!?;:…]/u.test(live.suffix) &&
    (words.has(previous.word.toLowerCase()) || SHORT_WORDS_IN_ENGLISH.has(previous.word.toLowerCase()) ||
      isCatalogTitleWord(previous.word.toLowerCase()));
  const standaloneUp = (allowStandaloneUp || afterEnglishWithPunctuation) && translated === "up" && live.word !== "ГЗ";
  const precedingRaw = !previous && pairEndings.has(translated) && text[live.start - 1] === " "
    ? wordBeforeBoundary(text, live.start - 1, " ")
    : null;
  const precedingReplacement = precedingRaw?.end === live.start - 1 ? translateRussianKeys(precedingRaw.word) : "";
  const typedPair = precedingReplacement && pairs.has(`${precedingReplacement.toLowerCase()} ${translated}`);
  const knownEnglish = standaloneUp || pair || typedPair || words.has(translated) ||
    ((continuesCorrection || afterEnglishWithPunctuation) && SHORT_WORDS_IN_ENGLISH.has(translated)) ||
    (translated.length >= 4 && isCatalogTitleWord(translated));
  if (!knownEnglish) {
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
