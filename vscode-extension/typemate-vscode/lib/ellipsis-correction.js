const { hasTechnicalPunctuationContext } = require("./punctuation-spacing");

const ASCII_ELLIPSIS = "...";
const ELLIPSIS = "…";
const ELLIPSIS_NORMALIZATION_PATTERN = /(?:\.{3,}|…+)([?!])|([?!])(?:\.{2,}|…+)|\.{3,}|…{2,}/gu;

function ellipsisNormalizationReplacement(trailingMark, leadingMark) {
  if (trailingMark) {
    return `${trailingMark}..`;
  }
  if (leadingMark) {
    return `${leadingMark}..`;
  }
  return ELLIPSIS;
}

function findEllipsisNormalizationReplacementsInText(value) {
  const text = String(value || "");
  const replacements = [];
  const pattern = new RegExp(ELLIPSIS_NORMALIZATION_PATTERN.source, ELLIPSIS_NORMALIZATION_PATTERN.flags);
  let match;

  while ((match = pattern.exec(text)) !== null) {
    const replacement = ellipsisNormalizationReplacement(match[1], match[2]);
    if (replacement !== match[0]) {
      replacements.push({
        start: match.index,
        end: match.index + match[0].length,
        replacement,
      });
    }
  }

  return replacements;
}

function normalizeEllipsisPunctuationInText(value) {
  const text = String(value || "");
  return text.replace(
    new RegExp(ELLIPSIS_NORMALIZATION_PATTERN.source, ELLIPSIS_NORMALIZATION_PATTERN.flags),
    (_match, trailingMark, leadingMark) => ellipsisNormalizationReplacement(trailingMark, leadingMark),
  );
}

function buildEllipsisNormalizationTextEdits(document, TextEdit, Range, lineNumbers) {
  if (!document || typeof document.lineCount !== "number" || !TextEdit || !Range) {
    return [];
  }

  const edits = [];
  const lineCount = lineNumbers?.length ?? document.lineCount;
  for (let index = 0; index < lineCount; index += 1) {
    const lineNumber = lineNumbers?.[index] ?? index;
    const lineText = String(document.lineAt(lineNumber).text || "");
    for (const replacement of findEllipsisNormalizationReplacementsInText(lineText)) {
      edits.push(
        TextEdit.replace(
          new Range(lineNumber, replacement.start, lineNumber, replacement.end),
          replacement.replacement,
        ),
      );
    }
  }

  return edits;
}

function createEllipsisCorrectionPlan(document, change, normalizeCombinations = true) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  if (typeof change.rangeLength === "number" && change.rangeLength !== 0) {
    return null;
  }

  const insertedText = String(change.text || "");
  if (!/^[.!?…]$/u.test(insertedText)) {
    return null;
  }

  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  const endCharacter = start.character + insertedText.length;
  if (lineText[start.character] !== insertedText) {
    return null;
  }
  const run = normalizeCombinations && /[.?!…]+$/u.exec(lineText.slice(0, endCharacter));
  if (run && /[?!]/u.test(run[0]) && !hasTechnicalPunctuationContext(lineText.slice(0, run.index))) {
    const replacement = normalizeEllipsisPunctuationInText(run[0]);
    return replacement === run[0] ? null : {
      start: { line: start.line, character: run.index },
      end: { line: start.line, character: endCharacter },
      replacement,
      cursor: { line: start.line, character: run.index + replacement.length },
    };
  }
  const replacementStart = endCharacter - ASCII_ELLIPSIS.length;
  if (insertedText !== "." || replacementStart < 0 || lineText.slice(replacementStart, endCharacter) !== ASCII_ELLIPSIS) {
    return null;
  }

  return {
    start: {
      line: start.line,
      character: replacementStart,
    },
    end: {
      line: start.line,
      character: endCharacter,
    },
    replacement: ELLIPSIS,
    cursor: {
      line: start.line,
      character: replacementStart + ELLIPSIS.length,
    },
  };
}

module.exports = {
  ASCII_ELLIPSIS,
  ELLIPSIS,
  ELLIPSIS_NORMALIZATION_PATTERN,
  createEllipsisCorrectionPlan,
  findEllipsisNormalizationReplacementsInText,
  normalizeEllipsisPunctuationInText,
  buildEllipsisNormalizationTextEdits,
};
