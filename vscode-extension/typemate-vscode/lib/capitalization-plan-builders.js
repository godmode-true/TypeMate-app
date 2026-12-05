const { normalizeWord } = require("./text-normalize");
const {
  hasWordCharacterBefore,
  isLowercaseLetter,
  isUppercaseLetter,
} = require("./capitalization-text-utils");
const {
  correctTrailingUppercaseBeforeComma,
  createCapitalizationExceptionMap,
  correctKnownCapitalizationException,
  correctSentenceInitialWord,
  correctKnownNameCapitalization,
  correctGeographicNameCapitalization,
  correctContextualOrganizationName,
  getOrganizationPhraseCorrection,
} = require("./capitalization-word-rules");

const CAPITALIZATION_WORD_WITH_SUFFIX = /([\p{L}]+(?:[’'`-][\p{L}]+)*)([,\.;:!?…]*[)"\]\}»”’]*)$/u;

function isCapitalizationCaseEnabled(options, id) {
  const correctionOptions = (options && options.correctionOptions) || {};
  return !Object.prototype.hasOwnProperty.call(correctionOptions, id) || correctionOptions[id] !== false;
}

function createSentenceInitialTypingCorrectionPlan(linePrefix, line, endCharacter, options = {}) {
  if (!isCapitalizationCaseEnabled(options, "sentenceStarts")) {
    return null;
  }

  const text = String(linePrefix || "");
  const match = /[\p{L}]+$/u.exec(text);
  if (!match) {
    return null;
  }

  const word = match[0];
  const prefix = text.slice(0, match.index);
  if (hasWordCharacterBefore(text, match.index)) {
    return null;
  }

  const corrected = correctSentenceInitialWord(word, prefix, options.speakerNames || []);
  if (corrected === word || corrected.length !== word.length) {
    return null;
  }

  return {
    reason: "sentenceInitialTyping",
    start: {
      line,
      character: endCharacter - word.length,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement: corrected,
    expectedOriginal: word,
  };
}

function createTwoInitialCapsCorrectionPlan(linePrefix, line, endCharacter, options = {}) {
  if (!isCapitalizationCaseEnabled(options, "twoInitialCaps")) {
    return null;
  }

  const text = String(linePrefix || "");
  const match = /[\p{L}]+$/u.exec(text);
  if (!match) {
    return null;
  }

  const word = match[0];
  const chars = Array.from(word);
  if (chars.length !== 3 || hasWordCharacterBefore(text, match.index)) {
    return null;
  }

  if (!isUppercaseLetter(chars[0]) || !isUppercaseLetter(chars[1]) || !isLowercaseLetter(chars[2])) {
    return null;
  }

  const replacement = `${chars[0]}${chars[1].toLocaleLowerCase()}${chars[2]}`;
  if (replacement === word || replacement.length !== word.length) {
    return null;
  }

  return {
    reason: "twoInitialCaps",
    start: {
      line,
      character: endCharacter - word.length,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    expectedOriginal: word,
  };
}

function createApostropheCapsCorrectionPlan(linePrefix, line, endCharacter, options = {}) {
  if (!isCapitalizationCaseEnabled(options, "apostropheCaps")) {
    return null;
  }

  const text = String(linePrefix || "");
  const match = /([\p{L}]+)([’'`])(\p{L})$/u.exec(text);
  if (!match || hasWordCharacterBefore(text, match.index)) {
    return null;
  }

  const wordBeforeApostrophe = match[1];
  const typedChar = match[3];
  const wordChars = Array.from(wordBeforeApostrophe);
  if (wordChars.length < 2 || !wordChars.every(isLowercaseLetter) || !isUppercaseLetter(typedChar)) {
    return null;
  }

  const replacement = typedChar.toLocaleLowerCase();
  if (replacement === typedChar || replacement.length !== typedChar.length) {
    return null;
  }

  return {
    reason: "apostropheCaps",
    start: {
      line,
      character: endCharacter - typedChar.length,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    expectedOriginal: typedChar,
  };
}

function createBoundaryCapitalizationCorrectionPlan(linePrefix, line, endCharacter, options = {}) {
  const text = String(linePrefix || "");
  const match = CAPITALIZATION_WORD_WITH_SUFFIX.exec(text);
  if (!match) {
    return null;
  }

  const token = match[0];
  const word = match[1];
  const suffix = match[2] || "";
  const prefix = text.slice(0, match.index);
  if (isHotstringAbbreviation(word, options.hotstringAbbreviations)) {
    return null;
  }
  const namesEnabled = isCapitalizationCaseEnabled(options, "names");
  const phrase = namesEnabled ? getOrganizationPhraseCorrection(text.slice(0, text.length - suffix.length)) : null;
  if (phrase) {
    return {
      reason: "organizationName",
      start: { line, character: phrase.start },
      end: { line, character: endCharacter - suffix.length },
      expectedOriginal: phrase.expectedOriginal,
      replacement: phrase.replacement,
    };
  }

  let correctedWord = isCapitalizationCaseEnabled(options, "trailingUppercaseBeforeComma")
    ? correctTrailingUppercaseBeforeComma(word, suffix)
    : word;
  const exceptionCorrected = correctKnownCapitalizationException(
    correctedWord,
    options.capitalizationExceptions instanceof Map
      ? options.capitalizationExceptions
      : createCapitalizationExceptionMap(options.capitalizationExceptions || []),
  );
  if (exceptionCorrected !== correctedWord) {
    correctedWord = exceptionCorrected;
  } else if (isCapitalizationCaseEnabled(options, "sentenceStarts")) {
    correctedWord = correctSentenceInitialWord(correctedWord, prefix, options.speakerNames || []);
  }
  if (namesEnabled) {
    correctedWord = correctKnownNameCapitalization(correctedWord, options.nameCandidates || options.speakerNames || [], prefix);
    correctedWord = correctContextualOrganizationName(correctedWord, prefix);
    correctedWord = correctGeographicNameCapitalization(correctedWord, prefix);
  }

  const replacement = `${correctedWord}${suffix}`;
  if (replacement === token || replacement.length !== token.length) {
    return null;
  }

  return {
    reason: "wordBoundary",
    start: {
      line,
      character: endCharacter - token.length,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    expectedOriginal: token,
  };
}

function isHotstringAbbreviation(currentWord, hotstringAbbreviations) {
  if (!currentWord || !hotstringAbbreviations) {
    return false;
  }

  const normalized = normalizeWord(currentWord);
  if (hotstringAbbreviations instanceof Set) {
    return hotstringAbbreviations.has(normalized);
  }

  if (Array.isArray(hotstringAbbreviations)) {
    return hotstringAbbreviations.some((abbr) => normalizeWord(abbr) === normalized);
  }

  return false;
}

module.exports = {
  createSentenceInitialTypingCorrectionPlan,
  createTwoInitialCapsCorrectionPlan,
  createApostropheCapsCorrectionPlan,
  createBoundaryCapitalizationCorrectionPlan,
};
