const { CAPITALIZATION_BOUNDARY_TEXTS, isSingleTypingChange, isLowercaseLetter, isUppercaseLetter } = require("./capitalization-text-utils");
const {
  DEFAULT_CAPITALIZATION_EXCEPTIONS,
  correctTrailingUppercaseBeforeComma,
  createCapitalizationExceptionMap,
  correctKnownCapitalizationException,
  correctSentenceInitialWord,
  normalizeSentenceInitialCapitalizationInText,
  correctKnownNameCapitalization,
} = require("./capitalization-word-rules");
const {
  createSentenceInitialTypingCorrectionPlan,
  createTwoInitialCapsCorrectionPlan,
  createApostropheCapsCorrectionPlan,
  createBoundaryCapitalizationCorrectionPlan,
} = require("./capitalization-plan-builders");

const CAPITALIZATION_SUPPRESSION_TTL_MS = 10 * 60 * 1000;
const CAPITALIZATION_SUPPRESSION_SEPARATOR = "\u0001";

function createCapitalizationCorrectionSuppressionKey(documentKey, plan, originalText, lineText) {
  if (!plan || !plan.start || !plan.end) {
    return "";
  }

  const text = String(lineText || "");
  const startCharacter = Math.max(0, Math.min(Number(plan.start.character) || 0, text.length));
  const prefix = text.slice(0, startCharacter);
  return [
    String(documentKey || ""),
    String(plan.reason || ""),
    String(plan.start.line || 0),
    String(startCharacter),
    prefix,
    String(originalText || ""),
    String(plan.replacement || ""),
  ].join(CAPITALIZATION_SUPPRESSION_SEPARATOR);
}

function createCapitalizationCorrectionPlan(document, change, options = {}) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }

  const insertedText = String(change.text || "");
  if (!isSingleTypingChange(insertedText)) {
    return null;
  }

  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");

  if (CAPITALIZATION_BOUNDARY_TEXTS.has(insertedText)) {
    return createBoundaryCapitalizationCorrectionPlan(
      lineText.slice(0, start.character),
      start.line,
      start.character,
      options,
    );
  }

  if (insertedText.includes("\n") || insertedText.includes("\r")) {
    return null;
  }

  const insertedChars = Array.from(insertedText);
  if (insertedChars.length !== 1) {
    return null;
  }

  const endCharacter = start.character + insertedText.length;
  const linePrefix = lineText.slice(0, endCharacter);
  const insertedChar = insertedChars[0];

  if (isLowercaseLetter(insertedChar)) {
    return (
      createSentenceInitialTypingCorrectionPlan(linePrefix, start.line, endCharacter, options) ||
      createTwoInitialCapsCorrectionPlan(linePrefix, start.line, endCharacter, options)
    );
  }

  if (isUppercaseLetter(insertedChar)) {
    return createApostropheCapsCorrectionPlan(linePrefix, start.line, endCharacter, options);
  }

  return null;
}

function capitalizationCorrectionOptions(config) {
  return {
    twoInitialCaps: config.get("capitalizationCorrectionTwoInitialCapsEnabled", true),
    apostropheCaps: config.get("capitalizationCorrectionApostropheCapsEnabled", true),
    sentenceStarts: config.get("capitalizationCorrectionSentenceStartsEnabled", true),
    trailingUppercaseBeforeComma: config.get("capitalizationCorrectionTrailingUppercaseBeforeCommaEnabled", true),
    names: config.get("capitalizationCorrectionNamesEnabled", true),
  };
}

module.exports = {
  DEFAULT_CAPITALIZATION_EXCEPTIONS,
  CAPITALIZATION_SUPPRESSION_TTL_MS,
  createCapitalizationCorrectionPlan,
  capitalizationCorrectionOptions,
  createCapitalizationExceptionMap,
  correctKnownCapitalizationException,
  correctSentenceInitialWord,
  normalizeSentenceInitialCapitalizationInText,
  correctKnownNameCapitalization,
  correctTrailingUppercaseBeforeComma,
  createCapitalizationCorrectionSuppressionKey,
};
