const CORRECTION_CATEGORY_SPELLING = "spelling";
const CORRECTION_CATEGORY_PUNCTUATION = "punctuation";
const CORRECTION_CATEGORY_AGREEMENT = "agreement";

const SPELLING_PROBLEM_COLOR = "rgba(255, 64, 64, 0.95)";
const SPELLING_PROBLEM_BACKGROUND_COLOR = "rgba(255, 64, 64, 0.12)";
const SAGE_PUNCTUATION_PROBLEM_COLOR = "rgba(68, 132, 255, 0.95)";
const SAGE_PUNCTUATION_PROBLEM_BACKGROUND_COLOR = "rgba(68, 132, 255, 0.14)";
const AGREEMENT_PROBLEM_COLOR = "rgba(255, 140, 64, 0.95)";
const AGREEMENT_PROBLEM_BACKGROUND_COLOR = "rgba(255, 140, 64, 0.12)";

const LETTER_PATTERN = /[А-Яа-яЁёA-Za-z]/u;
const PUNCTUATION_CHARS = /^[\s.,;:!?…«»""''()[\]{}—–\-]+$/u;

function normalizeYo(value) {
  return String(value || "")
    .toLowerCase()
    .replace(/ё/gu, "е");
}

function wordLetters(value) {
  return String(value || "").replace(/[^А-Яа-яЁёA-Za-z]/gu, "");
}

function commonPrefixLength(left, right) {
  const limit = Math.min(left.length, right.length);
  let index = 0;
  while (index < limit && left[index] === right[index]) {
    index += 1;
  }
  return index;
}

function similarityRatio(left, right) {
  if (!left && !right) {
    return 1;
  }
  if (!left || !right) {
    return 0;
  }
  const matrix = Array.from({ length: left.length + 1 }, () => new Array(right.length + 1).fill(0));
  for (let i = 0; i <= left.length; i += 1) {
    matrix[i][0] = i;
  }
  for (let j = 0; j <= right.length; j += 1) {
    matrix[0][j] = j;
  }
  for (let i = 1; i <= left.length; i += 1) {
    for (let j = 1; j <= right.length; j += 1) {
      const cost = left[i - 1] === right[j - 1] ? 0 : 1;
      matrix[i][j] = Math.min(matrix[i - 1][j] + 1, matrix[i][j - 1] + 1, matrix[i - 1][j - 1] + cost);
    }
  }
  const distance = matrix[left.length][right.length];
  return 1 - distance / Math.max(left.length, right.length);
}

function isPunctuationOnly(value) {
  const text = String(value || "");
  return text.length > 0 && !LETTER_PATTERN.test(text) && PUNCTUATION_CHARS.test(text);
}

function classifyCorrectionCategory(fragment, replacement) {
  const frag = String(fragment ?? "");
  const repl = String(replacement ?? "");
  const fragLetters = wordLetters(frag);
  const replLetters = wordLetters(repl);

  if (!fragLetters && !replLetters) {
    return CORRECTION_CATEGORY_PUNCTUATION;
  }
  if (!fragLetters || !replLetters) {
    if (isPunctuationOnly(frag) || isPunctuationOnly(repl)) {
      return CORRECTION_CATEGORY_PUNCTUATION;
    }
    return CORRECTION_CATEGORY_SPELLING;
  }

  const left = normalizeYo(fragLetters);
  const right = normalizeYo(replLetters);
  if (left === right) {
    const fragmentWords = String(frag).match(/[А-Яа-яЁёA-Za-z]+/gu) || [];
    const replacementWords = String(repl).match(/[А-Яа-яЁёA-Za-z]+/gu) || [];
    if (fragmentWords.length !== replacementWords.length) {
      return CORRECTION_CATEGORY_SPELLING;
    }
    return CORRECTION_CATEGORY_PUNCTUATION;
  }

  const ratio = similarityRatio(left, right);
  const prefix = commonPrefixLength(left, right);
  const lengthDelta = Math.abs(left.length - right.length);

  if (prefix >= 3 && ratio >= 0.55 && lengthDelta <= 4) {
    return CORRECTION_CATEGORY_AGREEMENT;
  }

  return CORRECTION_CATEGORY_SPELLING;
}

function correctionCategoryTitle(category) {
  switch (category) {
    case CORRECTION_CATEGORY_PUNCTUATION:
      return "Пунктуация";
    case CORRECTION_CATEGORY_AGREEMENT:
      return "Согласование";
    default:
      return "Орфография";
  }
}

function problemCorrectionCategory(problem) {
  const category = problem && problem.correctionCategory;
  if (
    category === CORRECTION_CATEGORY_SPELLING ||
    category === CORRECTION_CATEGORY_PUNCTUATION ||
    category === CORRECTION_CATEGORY_AGREEMENT
  ) {
    return category;
  }
  return CORRECTION_CATEGORY_SPELLING;
}

function decorationColorsForCategory(category) {
  switch (category) {
    case CORRECTION_CATEGORY_PUNCTUATION:
      return {
        color: SAGE_PUNCTUATION_PROBLEM_COLOR,
        backgroundColor: SAGE_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
      };
    case CORRECTION_CATEGORY_AGREEMENT:
      return {
        color: AGREEMENT_PROBLEM_COLOR,
        backgroundColor: AGREEMENT_PROBLEM_BACKGROUND_COLOR,
      };
    default:
      return {
        color: SPELLING_PROBLEM_COLOR,
        backgroundColor: SPELLING_PROBLEM_BACKGROUND_COLOR,
      };
  }
}

module.exports = {
  CORRECTION_CATEGORY_SPELLING,
  CORRECTION_CATEGORY_PUNCTUATION,
  CORRECTION_CATEGORY_AGREEMENT,
  SPELLING_PROBLEM_COLOR,
  SPELLING_PROBLEM_BACKGROUND_COLOR,
  SAGE_PUNCTUATION_PROBLEM_COLOR,
  SAGE_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
  AGREEMENT_PROBLEM_COLOR,
  AGREEMENT_PROBLEM_BACKGROUND_COLOR,
  classifyCorrectionCategory,
  correctionCategoryTitle,
  problemCorrectionCategory,
  decorationColorsForCategory,
};
