const {
  DEFAULT_HYPHEN_SUFFIX_RULES,
  resolveHyphenSuffixRules,
  instantHyphenTypingMatch,
  getTrailingHyphenTypingToken,
  hyphenFullSuffixReplacement,
  hyphenWordReplacement,
} = require("./hyphen-logic");
const { isSingleTypingChange, isWordCharacter } = require("./text-char-utils");
const { normalizeWord } = require("./text-normalize");

function isHyphenCorrectionFeatureEnabled() {
  return true;
}

function withHyphenPlanMetadata(plan, metadata) {
  for (const [key, value] of Object.entries(metadata || {})) {
    Object.defineProperty(plan, key, {
      value,
      enumerable: false,
      configurable: true,
    });
  }
  return plan;
}

function createHyphenCorrectionPlan(document, change, options = {}) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  if (typeof change.rangeLength === "number" && change.rangeLength !== 0) {
    return null;
  }
  const insertedText = String(change.text || "");
  if (!isSingleTypingChange(insertedText)) {
    return null;
  }
  const start = change.range.start;
  if (start.line >= document.lineCount) {
    return null;
  }
  const lineText = String(document.lineAt(start.line).text || "");
  const endCharacter = start.character + insertedText.length;
  const linePrefix = lineText.slice(0, start.character) + insertedText;
  const suffixRules = resolveHyphenSuffixRules(options.suffixRules || DEFAULT_HYPHEN_SUFFIX_RULES);
  const words = options.words || {};
  const instantWords = options.instantWords || {};
  const wordContinuations = options.wordContinuations || {};
  if (insertedText.length === 1 && isWordCharacter(insertedText)) {
    const typedWord = normalizeWord(getTrailingHyphenTypingToken(linePrefix));
    if (options.protectedInstantPrefixes?.has(typedWord)) {
      return null;
    }
    const match = instantHyphenTypingMatch(linePrefix, suffixRules, instantWords, wordContinuations);
    if (!match) {
      return null;
    }
    const startCharacter = endCharacter - match.eraseLength;
    return withHyphenPlanMetadata({
      kind: "replace",
      start: {
        line: start.line,
        character: startCharacter,
      },
      end: {
        line: start.line,
        character: endCharacter,
      },
      replacement: match.replacement,
      cursor: {
        line: start.line,
        character: startCharacter + match.replacement.length,
      },
    }, {
      expectedOriginal: linePrefix.slice(startCharacter, endCharacter),
      deferForTrailingInput: true,
    });
  }
  const lineBreak = insertedText === "\n" || insertedText === "\r" || insertedText === "\r\n";
  if (insertedText.length === 1 || lineBreak) {
    const wordPrefix = linePrefix.slice(0, -insertedText.length);
    const wordMatch = /[\p{L}\p{N}_]+$/u.exec(wordPrefix);
    if (!wordMatch) {
      return null;
    }
    const word = wordMatch[0];
    const replacement = hyphenWordReplacement(word, words) || hyphenFullSuffixReplacement(word, suffixRules);
    if (!replacement || replacement === word) {
      return null;
    }
    const wordStart = endCharacter - insertedText.length - word.length;
    if (wordStart > 0 && wordPrefix[wordStart - 1] === "-") {
      return null;
    }
    if (wordStart > 0 && isWordCharacter(wordPrefix[wordStart - 1])) {
      return null;
    }
    return withHyphenPlanMetadata({
      kind: "replace",
      start: {
        line: start.line,
        character: wordStart,
      },
      end: {
        line: start.line,
        character: start.character,
      },
      replacement,
      cursor: lineBreak
        ? { line: start.line + 1, character: 0 }
        : { line: start.line, character: wordStart + replacement.length + insertedText.length },
    }, {
      expectedOriginal: word,
      expectedBoundary: lineBreak ? "\n" : insertedText,
    });
  }
  return null;
}

function prepareHyphenCorrectionPlanForCurrentDocument(document, plan) {
  if (!document || !plan || plan.start.line >= document.lineCount) {
    return null;
  }
  const lineText = String(document.lineAt(plan.start.line).text || "");
  const endCharacter = plan.end.character;
  if (lineText.slice(plan.start.character, endCharacter) !== plan.expectedOriginal) {
    return null;
  }
  if (plan.expectedBoundary === "\n") {
    return endCharacter === lineText.length && plan.end.line + 1 < document.lineCount ? plan : null;
  }
  if (plan.expectedBoundary && !lineText.startsWith(plan.expectedBoundary, endCharacter)) {
    return null;
  }
  if (plan.deferForTrailingInput && isWordCharacter(lineText[endCharacter] || "")) {
    return null;
  }
  return plan;
}

module.exports = {
  isHyphenCorrectionFeatureEnabled,
  createHyphenCorrectionPlan,
  prepareHyphenCorrectionPlanForCurrentDocument,
};
