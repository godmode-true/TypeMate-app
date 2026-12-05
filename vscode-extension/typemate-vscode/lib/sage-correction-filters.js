const {
  classifyCorrectionCategory,
  CORRECTION_CATEGORY_AGREEMENT,
  CORRECTION_CATEGORY_PUNCTUATION,
  CORRECTION_CATEGORY_SPELLING,
} = require("./sage-correction-categories");

const SPEAKER_SPEECH_PATTERN = /^(\s*(?:\([^)]+\)\s*)?[А-Яа-яЁё][А-Яа-яЁё-]{0,40}):\s+/u;
const DEFAULT_SAGE_SPEAKER_LABEL = "Спикер";
const SAGE_INFERENCE_PREFIX_PATTERN = /^[А-Яа-яЁё][А-Яа-яЁё-]{0,40}:\s+/u;
const WORD_PATTERN = /[А-Яа-яЁё][А-Яа-яЁё-]*/gu;
const SENTENCE_SPLIT_PATTERN = /[^.!?…]+(?:[.!?…]+|$)/gu;
const MIN_SENTENCE_CHARS = 10;
const SUBORDINATE_COMMA_CONNECTORS = new Set([
  "будто",
  "где",
  "если",
  "зачем",
  "как",
  "какая",
  "какие",
  "каким",
  "какими",
  "каких",
  "какого",
  "какое",
  "какой",
  "когда",
  "которое",
  "которого",
  "которой",
  "котором",
  "которому",
  "которую",
  "которые",
  "который",
  "которым",
  "которыми",
  "которых",
  "куда",
  "откуда",
  "пока",
  "почему",
  "словно",
  "что",
  "чтобы",
]);

const COMPOUND_CONJUNCTION_PREFIXES_BEFORE_CHTO = new Set([
  "потому",
  "затем",
  "так",
  "мало",
  "лишь",
  "только",
  "оттого",
]);

const LEFT_BLOCK_BEFORE_KAK = new Set([
  "же",
  "такой",
  "такая",
  "такое",
  "такие",
  "таким",
  "такими",
  "таких",
  "такого",
  "такому",
  "такую",
  "столь",
  "настолько",
  "почти",
  "именно",
  "прямо",
  "просто",
  "так",
]);

const CLAUSE_STARTERS_AFTER_KAK = new Set([
  "я",
  "ты",
  "он",
  "она",
  "оно",
  "мы",
  "вы",
  "они",
  "это",
  "кто",
  "что",
  "где",
  "куда",
  "откуда",
  "когда",
  "если",
  "чтобы",
]);

const WEAK_LEFT_BEFORE_SUBORDINATE = new Set([
  "а",
  "и",
  "но",
  "да",
  "ну",
  "вот",
  "там",
  "тут",
  "здесь",
  "еще",
  "ещё",
  "уже",
  "сейчас",
  "просто",
  "только",
  "лишь",
  "даже",
  "тоже",
  "также",
]);

const VERBISH_LEFT_BEFORE_SUBORDINATE_ENDINGS = [
  "ешь",
  "ёшь",
  "ишь",
  "ете",
  "ите",
  "аем",
  "яем",
  "уем",
  "юем",
  "ал",
  "ала",
  "али",
  "ял",
  "яла",
  "яли",
  "ыл",
  "ыла",
  "ыли",
  "ил",
  "ила",
  "или",
  "ул",
  "ула",
  "ули",
  "ют",
  "ут",
  "ат",
  "ят",
  "ет",
  "ит",
];

function buildSageInferencePayload(lineText, speechText) {
  return {
    requestText: String(speechText || ""),
    prefixLength: 0,
  };
}

function stripSageInferencePrefix(correctedText, prefixLength) {
  const corrected = String(correctedText || "");
  if (!(prefixLength > 0)) {
    return corrected;
  }
  if (corrected.length >= prefixLength) {
    const maybePrefix = corrected.slice(0, prefixLength);
    if (SAGE_INFERENCE_PREFIX_PATTERN.test(maybePrefix)) {
      return corrected.slice(prefixLength);
    }
  }
  const match = corrected.match(SAGE_INFERENCE_PREFIX_PATTERN);
  if (match) {
    return corrected.slice(match[0].length);
  }
  return corrected;
}

function extractSpeakerSpeech(lineText) {
  const line = String(lineText || "");
  const match = line.match(SPEAKER_SPEECH_PATTERN);
  if (!match) {
    return { text: line, offset: 0, hasSpeaker: false };
  }
  const offset = match[0].length;
  return {
    text: line.slice(offset),
    offset,
    hasSpeaker: true,
    speaker: match[1],
  };
}

function splitCheckSentences(text, minChars = MIN_SENTENCE_CHARS) {
  const source = String(text || "");
  const sentences = [];
  const pattern = new RegExp(SENTENCE_SPLIT_PATTERN.source, SENTENCE_SPLIT_PATTERN.flags);
  let match = pattern.exec(source);
  while (match) {
    const raw = match[0];
    const trimmed = raw.trim();
    if (trimmed.length >= minChars) {
      const leading = raw.length - raw.trimStart().length;
      sentences.push({
        text: trimmed,
        offset: match.index + leading,
      });
    }
    match = pattern.exec(source);
  }
  return sentences;
}

function expandSpanToWord(lineText, start, end) {
  const line = String(lineText || "");
  const safeStart = Math.max(0, Number(start) || 0);
  const safeEnd = Math.min(line.length, Math.max(safeStart, Number(end) || safeStart));
  const pattern = new RegExp(WORD_PATTERN.source, WORD_PATTERN.flags);
  let match = pattern.exec(line);
  while (match) {
    const wordStart = match.index;
    const wordEnd = match.index + match[0].length;
    if (safeStart >= wordStart && safeEnd <= wordEnd) {
      return { start: wordStart, end: wordEnd, word: match[0] };
    }
    match = pattern.exec(line);
  }
  return { start: safeStart, end: safeEnd, word: line.slice(safeStart, safeEnd) };
}

function expandSpanToOverlappingWord(lineText, start, end) {
  const line = String(lineText || "");
  const safeStart = Math.max(0, Number(start) || 0);
  const safeEnd = Math.min(line.length, Math.max(safeStart, Number(end) || safeStart));
  const pattern = new RegExp(WORD_PATTERN.source, WORD_PATTERN.flags);
  let match = pattern.exec(line);
  while (match) {
    const wordStart = match.index;
    const wordEnd = match.index + match[0].length;
    const startsInsideWord = safeStart >= wordStart && safeStart < wordEnd;
    const endsInsideWord = safeEnd > wordStart && safeEnd <= wordEnd;
    const containsWord = safeStart <= wordStart && safeEnd >= wordEnd;
    if (startsInsideWord || endsInsideWord || containsWord) {
      return { start: wordStart, end: wordEnd, word: match[0] };
    }
    match = pattern.exec(line);
  }
  return { start: safeStart, end: safeEnd, word: line.slice(safeStart, safeEnd) };
}

function normalizeComparable(value) {
  return String(value || "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase()
    .replace(/ё/gu, "е");
}

function extractRussianWords(text) {
  const words = [];
  const pattern = new RegExp(WORD_PATTERN.source, WORD_PATTERN.flags);
  let match = pattern.exec(String(text || ""));
  while (match) {
    words.push({
      text: match[0],
      start: match.index,
      end: match.index + match[0].length,
    });
    match = pattern.exec(String(text || ""));
  }
  return words;
}

function mergeDiffOpcodes(opcodes) {
  const merged = [];
  for (const opcode of opcodes) {
    const previous = merged[merged.length - 1];
    if (
      previous &&
      previous.tag === "delete" &&
      opcode.tag === "insert" &&
      previous.i1 === opcode.i1 &&
      previous.j2 === opcode.j1
    ) {
      previous.tag = "replace";
      previous.j2 = opcode.j2;
      continue;
    }
    merged.push({ ...opcode });
  }
  return merged;
}

function coalesceWordDiffOpcodes(opcodes) {
  const result = [];
  let index = 0;
  while (index < opcodes.length) {
    const opcode = opcodes[index];
    if (opcode.tag === "equal") {
      result.push(opcode);
      index += 1;
      continue;
    }
    let i1 = opcode.i1;
    let i2 = opcode.i2;
    let j1 = opcode.j1;
    let j2 = opcode.j2;
    index += 1;
    while (index < opcodes.length && opcodes[index].tag !== "equal") {
      const next = opcodes[index];
      i2 = Math.max(i2, next.i2);
      j2 = Math.max(j2, next.j2);
      index += 1;
    }
    let tag = "replace";
    if (i2 <= i1 && j2 > j1) {
      tag = "insert";
    } else if (i2 > i1 && j2 <= j1) {
      tag = "delete";
    }
    result.push({ tag, i1, i2, j1, j2 });
  }
  return result;
}

function buildWordSequenceOpcodes(leftWords, rightWords) {
  const left = leftWords.map((word) => normalizeComparable(word.text));
  const right = rightWords.map((word) => normalizeComparable(word.text));
  const leftCount = left.length;
  const rightCount = right.length;
  const lcs = Array.from({ length: leftCount + 1 }, () => Array(rightCount + 1).fill(0));
  for (let leftIndex = leftCount - 1; leftIndex >= 0; leftIndex -= 1) {
    for (let rightIndex = rightCount - 1; rightIndex >= 0; rightIndex -= 1) {
      lcs[leftIndex][rightIndex] =
        left[leftIndex] === right[rightIndex]
          ? lcs[leftIndex + 1][rightIndex + 1] + 1
          : Math.max(lcs[leftIndex + 1][rightIndex], lcs[leftIndex][rightIndex + 1]);
    }
  }

  const opcodes = [];
  let leftIndex = 0;
  let rightIndex = 0;
  while (leftIndex < leftCount && rightIndex < rightCount) {
    if (left[leftIndex] === right[rightIndex]) {
      opcodes.push({ tag: "equal", i1: leftIndex, i2: leftIndex + 1, j1: rightIndex, j2: rightIndex + 1 });
      leftIndex += 1;
      rightIndex += 1;
      continue;
    }
    if (lcs[leftIndex + 1][rightIndex] >= lcs[leftIndex][rightIndex + 1]) {
      opcodes.push({ tag: "delete", i1: leftIndex, i2: leftIndex + 1, j1: rightIndex, j2: rightIndex });
      leftIndex += 1;
      continue;
    }
    opcodes.push({ tag: "insert", i1: leftIndex, i2: leftIndex, j1: rightIndex, j2: rightIndex + 1 });
    rightIndex += 1;
  }
  while (leftIndex < leftCount) {
    opcodes.push({ tag: "delete", i1: leftIndex, i2: leftIndex + 1, j1: rightIndex, j2: rightIndex });
    leftIndex += 1;
  }
  while (rightIndex < rightCount) {
    opcodes.push({ tag: "insert", i1: leftIndex, i2: leftIndex, j1: rightIndex, j2: rightIndex + 1 });
    rightIndex += 1;
  }
  return coalesceWordDiffOpcodes(mergeDiffOpcodes(opcodes));
}

function wordSimilarityRatio(left, right) {
  const a = normalizeComparable(left);
  const b = normalizeComparable(right);
  if (!a || !b) {
    return 0;
  }
  if (a === b) {
    return 1;
  }
  const m = a.length;
  const n = b.length;
  const dp = Array.from({ length: m + 1 }, () => new Array(n + 1).fill(0));
  for (let i = 1; i <= m; i += 1) {
    for (let j = 1; j <= n; j += 1) {
      dp[i][j] = a[i - 1] === b[j - 1] ? dp[i - 1][j - 1] + 1 : Math.max(dp[i - 1][j], dp[i][j - 1]);
    }
  }
  return (2 * dp[m][n]) / (m + n);
}

function wordEditDistance(left, right) {
  const a = normalizeComparable(wordLettersOnly(left));
  const b = normalizeComparable(wordLettersOnly(right));
  if (a === b) {
    return 0;
  }
  if (!a) {
    return b.length;
  }
  if (!b) {
    return a.length;
  }

  const previous = Array.from({ length: b.length + 1 }, (_, index) => index);
  for (let leftIndex = 1; leftIndex <= a.length; leftIndex += 1) {
    const current = [leftIndex];
    for (let rightIndex = 1; rightIndex <= b.length; rightIndex += 1) {
      const substitutionCost = a[leftIndex - 1] === b[rightIndex - 1] ? 0 : 1;
      current.push(
        Math.min(
          previous[rightIndex] + 1,
          current[rightIndex - 1] + 1,
          previous[rightIndex - 1] + substitutionCost,
        ),
      );
    }
    previous.splice(0, previous.length, ...current);
  }
  return previous[previous.length - 1];
}

function isPlausibleSpellingDistance(fragment, replacement) {
  const left = normalizeComparable(wordLettersOnly(fragment));
  const right = normalizeComparable(wordLettersOnly(replacement));
  if (!left || !right) {
    return false;
  }
  if (left === right) {
    return true;
  }
  const maxLength = Math.max(left.length, right.length);
  const maxDistance = maxLength <= 7 ? 2 : Math.max(2, Math.floor(maxLength * 0.28));
  return wordEditDistance(left, right) <= maxDistance;
}

const MIN_WORD_FIX_SIMILARITY = 0.4;

function isUsefulSageWordFix(fragment, replacement) {
  const frag = String(fragment || "").trim();
  const repl = String(replacement || "").trim();
  if (!frag || !repl) {
    return false;
  }
  if (normalizeComparable(frag) === normalizeComparable(repl)) {
    return false;
  }
  if (frag.length <= 1 && repl.length <= 1 && !/[а-яё]/iu.test(frag) && !/[а-яё]/iu.test(repl)) {
    return false;
  }
  const category = classifyCorrectionCategory(frag, repl);
  if (category === CORRECTION_CATEGORY_PUNCTUATION) {
    return false;
  }
  const fragmentWord = normalizeComparable(wordLettersOnly(frag));
  const replacementWord = normalizeComparable(wordLettersOnly(repl));
  if (category !== CORRECTION_CATEGORY_AGREEMENT && Math.min(fragmentWord.length, replacementWord.length) <= 2) {
    return false;
  }
  if (category === CORRECTION_CATEGORY_SPELLING && !isPlausibleSpellingDistance(frag, repl)) {
    return false;
  }
  const minSimilarity = category === CORRECTION_CATEGORY_AGREEMENT ? 0.58 : 0.72;
  return wordSimilarityRatio(frag, repl) >= Math.max(MIN_WORD_FIX_SIMILARITY, minSimilarity);
}

function hasLetters(value) {
  return /[А-Яа-яЁёA-Za-z]/u.test(String(value || ""));
}

function wordLettersOnly(value) {
  return String(value || "").replace(/[^А-Яа-яЁёA-Za-z]/gu, "");
}

function isTrustworthySagePunctuationFix(fragment, replacement) {
  const frag = String(fragment || "").trim();
  const repl = String(replacement || "").trim();
  if (!frag || normalizeComparable(frag) === normalizeComparable(repl)) {
    return false;
  }

  const fragmentHasLetters = hasLetters(frag);
  const replacementHasLetters = hasLetters(repl);
  if (fragmentHasLetters !== replacementHasLetters) {
    return false;
  }
  if (!fragmentHasLetters) {
    return /^[\s.,;:!?…«»“”"'()[\]{}\-–—]+$/u.test(frag + repl);
  }
  if (!repl) {
    return false;
  }

  const fragmentLetters = normalizeComparable(wordLettersOnly(frag));
  const replacementLetters = normalizeComparable(wordLettersOnly(repl));
  if (!fragmentLetters || !replacementLetters) {
    return false;
  }
  if (fragmentLetters === replacementLetters) {
    return true;
  }
  return wordSimilarityRatio(fragmentLetters, replacementLetters) >= 0.85;
}

function stripSageCorrectionArtifacts(text) {
  let value = String(text || "").trim();
  const quotePairs = [
    ['"', '"'],
    ["«", "»"],
    ["“", "”"],
    ["'", "'"],
  ];
  for (const [open, close] of quotePairs) {
    if (!value.startsWith(open)) {
      continue;
    }
    const tail = value.slice(open.length);
    const closeIndex = tail.lastIndexOf(close);
    if (closeIndex <= 0) {
      continue;
    }
    const inner = tail.slice(0, closeIndex);
    const after = tail.slice(closeIndex + close.length);
    if (after && !/^[\s.,;:!?…]+$/u.test(after)) {
      continue;
    }
    if (inner.includes(open) || inner.includes(close)) {
      continue;
    }
    value = `${inner}${after}`.trim();
    break;
  }
  return value;
}

function buildWordDiffSuggestions(original, corrected, maxSuggestions = 12) {
  const source = String(original || "");
  const target = String(corrected || "");
  if (!source || !target || source === target) {
    return [];
  }

  const leftWords = extractRussianWords(source);
  const rightWords = extractRussianWords(target);
  if (!leftWords.length || !rightWords.length) {
    return [];
  }

  const suggestions = [];
  for (const opcode of buildWordSequenceOpcodes(leftWords, rightWords)) {
    if (suggestions.length >= maxSuggestions || opcode.tag === "equal") {
      continue;
    }
    const leftSlice = leftWords.slice(opcode.i1, opcode.i2);
    const rightSlice = rightWords.slice(opcode.j1, opcode.j2);
    const phraseSuggestion = buildWordReplacementSuggestion(source, target, leftSlice, rightSlice, opcode.tag);
    if (phraseSuggestion) {
      suggestions.push(phraseSuggestion);
      continue;
    }
    const pairCount = Math.max(leftSlice.length, rightSlice.length);
    for (let index = 0; index < pairCount && suggestions.length < maxSuggestions; index += 1) {
      const leftWord = leftSlice[index];
      const rightWord = rightSlice[index];
      if (!leftWord || !rightWord) {
        continue;
      }
      const fragment = source.slice(leftWord.start, leftWord.end);
      const replacement = target.slice(rightWord.start, rightWord.end);
      if (!isUsefulSageWordFix(fragment, replacement)) {
        continue;
      }
      suggestions.push({
        start: leftWord.start,
        end: leftWord.end,
        replacement,
        fragment,
        label: replacement || fragment,
        tag: opcode.tag,
      });
    }
  }

  return suggestions;
}

function buildWordReplacementSuggestion(source, target, leftSlice, rightSlice, tag) {
  if (!leftSlice.length || !rightSlice.length) {
    return null;
  }
  if (leftSlice.length <= 1 && rightSlice.length <= 1) {
    return null;
  }
  const firstLeft = leftSlice[0];
  const lastLeft = leftSlice[leftSlice.length - 1];
  const firstRight = rightSlice[0];
  const lastRight = rightSlice[rightSlice.length - 1];
  const fragment = source.slice(firstLeft.start, lastLeft.end);
  const replacement = target.slice(firstRight.start, lastRight.end);
  if (!isUsefulSageWordFix(fragment, replacement)) {
    return null;
  }
  return {
    start: firstLeft.start,
    end: lastLeft.end,
    replacement,
    fragment,
    label: replacement || fragment,
    tag,
  };
}

const SEPARATOR_PUNCT_PATTERN = /^[\s.,;:!?…«»“”"'()\-–—]*$/u;

function separatorPunctChars(value) {
  return String(value || "").replace(/\s+/gu, "");
}

function separatorPunctOffset(value, punct) {
  const index = String(value || "").indexOf(punct);
  return index >= 0 ? index : 0;
}

function normalizeRussianWordToken(value) {
  return normalizeComparable(wordLettersOnly(value));
}

function isInfinitiveLikeWord(value) {
  const word = normalizeRussianWordToken(value);
  return word.length >= 4 && (word.endsWith("ть") || word.endsWith("ти") || word.endsWith("чь"));
}

function isAdverbialParticipleLikeWord(value) {
  const word = normalizeRussianWordToken(value);
  if (word.length < 5) {
    return false;
  }
  return (
    word.endsWith("вши") ||
    word.endsWith("вшись") ||
    word.endsWith("аясь") ||
    word.endsWith("яясь") ||
    word.endsWith("учи") ||
    word.endsWith("ючи")
  );
}

function isSafeCommaInsertion(prevWord, nextWord, followingWord) {
  const next = normalizeRussianWordToken(nextWord && nextWord.text);
  if (!SUBORDINATE_COMMA_CONNECTORS.has(next)) {
    return false;
  }
  const prev = normalizeRussianWordToken(prevWord && prevWord.text);
  if (next === "что" && COMPOUND_CONJUNCTION_PREFIXES_BEFORE_CHTO.has(prev)) {
    return false;
  }
  if (next === "как") {
    if (LEFT_BLOCK_BEFORE_KAK.has(prev)) {
      return false;
    }
    const follow = normalizeRussianWordToken(followingWord && followingWord.text);
    if (!CLAUSE_STARTERS_AFTER_KAK.has(follow)) {
      return false;
    }
  }
  if (
    (next === "если" || next === "когда" || next === "пока" || next === "где" || next === "куда" || next === "откуда") &&
    WEAK_LEFT_BEFORE_SUBORDINATE.has(prev)
  ) {
    return false;
  }
  if ((next === "если" || next === "когда" || next === "пока") && VERBISH_LEFT_BEFORE_SUBORDINATE_ENDINGS.some((ending) => prev.endsWith(ending))) {
    return false;
  }
  return true;
}

function isSafeCommaDeletion(prevWord, nextWord) {
  void prevWord;
  const text = nextWord && nextWord.text;
  return isInfinitiveLikeWord(text) || isAdverbialParticipleLikeWord(text);
}

function buildPunctuationDiffSuggestions(original, corrected, maxSuggestions = 8) {
  // Parity helper mirroring scripts/sage_correction_lib.py. Live scan uses backend suggestions only.
  const source = String(original || "");
  const target = String(corrected || "");
  if (!source || !target || source === target) {
    return [];
  }

  const leftWords = extractRussianWords(source);
  const rightWords = extractRussianWords(target);
  if (leftWords.length < 2 || rightWords.length < 2) {
    return [];
  }

  const aligned = [];
  for (const opcode of buildWordSequenceOpcodes(leftWords, rightWords)) {
    if (opcode.tag !== "equal") {
      continue;
    }
    const count = Math.min(opcode.i2 - opcode.i1, opcode.j2 - opcode.j1);
    for (let offset = 0; offset < count; offset += 1) {
      aligned.push({ left: leftWords[opcode.i1 + offset], right: rightWords[opcode.j1 + offset] });
    }
  }

  const suggestions = [];
  for (let index = 0; index + 1 < aligned.length && suggestions.length < maxSuggestions; index += 1) {
    const prev = aligned[index];
    const next = aligned[index + 1];
    const sepOrig = source.slice(prev.left.end, next.left.start);
    const sepCorr = target.slice(prev.right.end, next.right.start);
    if (sepOrig === sepCorr || !SEPARATOR_PUNCT_PATTERN.test(sepOrig) || !SEPARATOR_PUNCT_PATTERN.test(sepCorr)) {
      continue;
    }
    const punctOrig = separatorPunctChars(sepOrig);
    const punctCorr = separatorPunctChars(sepCorr);
    if (punctOrig === "" && punctCorr === ",") {
      if (!isSafeCommaInsertion(prev.left, next.left, aligned[index + 2] && aligned[index + 2].left)) {
        continue;
      }
      const fragment = prev.left.text;
      suggestions.push({
        start: prev.left.start,
        end: prev.left.end,
        fragment,
        replacement: `${fragment},`,
        label: `${fragment},`,
        category: CORRECTION_CATEGORY_PUNCTUATION,
        tag: "replace",
      });
      continue;
    }
    if (punctOrig === "," && punctCorr === "") {
      if (!isSafeCommaDeletion(prev.left, next.left)) {
        continue;
      }
      const start = prev.left.end + separatorPunctOffset(sepOrig, ",");
      suggestions.push({
        start,
        end: start + 1,
        fragment: ",",
        replacement: "",
        label: "удалить запятую",
        category: CORRECTION_CATEGORY_PUNCTUATION,
        tag: "delete",
      });
    }
  }

  return suggestions;
}

function isCapitalizationOnlyChange(fragment, replacement) {
  const frag = String(fragment || "").trim();
  const repl = String(replacement || "").trim();
  if (!frag) {
    return !repl;
  }
  if (frag.toLowerCase() === repl.toLowerCase()) {
    return true;
  }
  return frag.length > 2 && repl.length <= 1;
}

function isNumericOrPunctuationReplacement(replacement) {
  const value = String(replacement || "").trim();
  if (!value) {
    return true;
  }
  return /^[\d.,:;!?…\-–—\s]+$/u.test(value);
}

function isTrustworthySageSpan(lineText, start, end, fragment, replacement) {
  const slice = String(lineText || "").slice(start, end);
  const frag = String(fragment || slice).trim();
  const repl = String(replacement ?? "").trim();
  if (!frag && !repl) {
    return false;
  }
  if (isCapitalizationOnlyChange(frag, repl)) {
    return false;
  }
  if (classifyCorrectionCategory(frag, repl) === CORRECTION_CATEGORY_PUNCTUATION) {
    return isTrustworthySagePunctuationFix(frag, repl);
  }
  if (isNumericOrPunctuationReplacement(repl)) {
    return false;
  }
  if (frag.length < 2 && repl.length < 2) {
    return false;
  }
  if (frag.length === 1 && repl.length <= 1) {
    return false;
  }
  return isUsefulSageWordFix(frag, repl);
}

function refineSageSpan(lineText, start, end, fragment, replacement) {
  let nextStart = Math.max(0, Number(start) || 0);
  let nextEnd = Math.min(String(lineText || "").length, Number(end) || nextStart);
  const frag = String(fragment || "").trim();
  if (frag.length < 3) {
    const expanded = expandSpanToWord(lineText, nextStart, nextEnd);
    nextStart = expanded.start;
    nextEnd = expanded.end;
  }
  const refinedFragment = String(lineText || "").slice(nextStart, nextEnd).trim();
  if (!isTrustworthySageSpan(lineText, nextStart, nextEnd, refinedFragment, replacement)) {
    return null;
  }
  const ignoreFragment =
    refinedFragment && !/\s/u.test(refinedFragment)
      ? String(expandSpanToOverlappingWord(lineText, nextStart, nextEnd).word || refinedFragment).trim()
      : refinedFragment;
  return {
    start: nextStart,
    end: nextEnd,
    fragment: refinedFragment,
    replacement,
    ignoreFragment,
  };
}

  module.exports = {
  MIN_SENTENCE_CHARS,
  DEFAULT_SAGE_SPEAKER_LABEL,
  extractSpeakerSpeech,
  buildSageInferencePayload,
  stripSageInferencePrefix,
  splitCheckSentences,
  expandSpanToWord,
  expandSpanToOverlappingWord,
  extractRussianWords,
  buildWordDiffSuggestions,
  buildPunctuationDiffSuggestions,
  wordEditDistance,
  isPlausibleSpellingDistance,
  isSafeCommaInsertion,
  isSafeCommaDeletion,
  isTrustworthySageSpan,
  isTrustworthySagePunctuationFix,
  isUsefulSageWordFix,
  wordSimilarityRatio,
  stripSageCorrectionArtifacts,
  refineSageSpan,
};
