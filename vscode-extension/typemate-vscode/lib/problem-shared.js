const REPEATED_WORD_MAX_SCAN_LINES = 50000;
const PROBLEM_KIND_REPEATED_WORD = "repeatedWord";
const PROBLEM_KIND_DUPLICATE_SPEAKER = "duplicateSpeaker";
const PROBLEM_KIND_MISSING_SPEAKER_LABEL = "missingSpeakerLabel";
const PROBLEM_KIND_PARAGRAPH_PUNCTUATION = "paragraphPunctuation";
const PROBLEM_KIND_UNKNOWN_SPEAKER_NAME = "unknownSpeakerName";
const PROBLEM_KIND_SINGLE_LETTER_WORD = "singleLetterWord";
const PROBLEM_KIND_TEXT_CORRECTION = "textCorrection";
const PROBLEM_SQUIGGLE_UNDERLINE_OFFSET = "0.2em";
const HIGHLIGHT_COLOR_PATTERN = /^#?([0-9A-F]{6})$/iu;

function comparePositions(left, right) {
  const leftLine = Number(left && left.line) || 0;
  const rightLine = Number(right && right.line) || 0;
  if (leftLine !== rightLine) {
    return leftLine - rightLine;
  }
  return (Number(left && left.character) || 0) - (Number(right && right.character) || 0);
}

function positionsEqual(left, right) {
  return comparePositions(left, right) === 0;
}

function problemRangesIntersect(left, right) {
  const leftStart = left && left.start;
  const leftEnd = (left && left.end) || leftStart;
  const rightStart = right && right.start;
  const rightEnd = (right && right.end) || rightStart;
  if (!leftStart || !leftEnd || !rightStart || !rightEnd) {
    return false;
  }

  return comparePositions(leftStart, rightEnd) < 0 && comparePositions(leftEnd, rightStart) > 0;
}

function documentLineText(document, line) {
  try {
    if (!document || typeof document.lineAt !== "function") {
      return "";
    }
    const lineInfo = document.lineAt(line);
    return String((lineInfo && lineInfo.text) || "");
  } catch {
    return "";
  }
}

function pluralRu(count, one, few, many) {
  const value = Math.abs(Number(count) || 0);
  const lastTwo = value % 100;
  const last = value % 10;
  if (lastTwo >= 11 && lastTwo <= 14) {
    return many;
  }
  if (last === 1) {
    return one;
  }
  if (last >= 2 && last <= 4) {
    return few;
  }
  return many;
}

function stableStringHash(value) {
  const text = String(value || "");
  let hash = 2166136261;
  for (let index = 0; index < text.length; index += 1) {
    hash ^= text.charCodeAt(index);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(36);
}

function hexColorToRgba(hex, alpha, fallbackHex) {
  const normalized = normalizeHighlightColor(hex, fallbackHex);
  const channels = normalized.slice(1);
  const red = Number.parseInt(channels.slice(0, 2), 16);
  const green = Number.parseInt(channels.slice(2, 4), 16);
  const blue = Number.parseInt(channels.slice(4, 6), 16);
  return `rgba(${red}, ${green}, ${blue}, ${alpha})`;
}

function normalizeHighlightColor(value, fallback) {
  const match = String(value || "").trim().match(HIGHLIGHT_COLOR_PATTERN);
  if (!match) {
    return fallback;
  }

  return `#${match[1].toUpperCase()}`;
}

function isBlankLine(text) {
  return text.trim() === "";
}

function colonStartsTimecode(text, colon) {
  return /^\d{2}:\d{2}:\d{2}$/u.test(text.slice(colon - 2, colon + 6));
}

function shouldScanDocument(document) {
  return (
    document &&
    !document.isClosed &&
    (!document.languageId || ["plaintext", "srt", "markdown"].includes(document.languageId)) &&
    (!document.uri?.scheme || document.uri.scheme === "file" || document.uri.scheme === "untitled") &&
    typeof document.lineCount === "number" &&
    document.lineCount <= REPEATED_WORD_MAX_SCAN_LINES
  );
}

function shouldScanRepeatedWords(document) {
  return shouldScanDocument(document);
}

function documentDecorationCacheKey(document) {
  const uri = document && document.uri && typeof document.uri.toString === "function" ? document.uri.toString() : "";
  return `${uri}|${document && document.version}`;
}

function documentProblemDocumentId(document) {
  if (document && document.uri && typeof document.uri.toString === "function") {
    return document.uri.toString();
  }

  return String((document && document.fileName) || "untitled");
}

function createDocumentLineRange(document, line) {
  const lineText = documentLineText(document, line);
  return {
    start: { line, character: 0 },
    end: { line, character: lineText.length },
  };
}

function lineTrimEndIndex(lineText) {
  const line = String(lineText || "");
  let index = line.length;
  while (index > 0 && /\s/u.test(line[index - 1])) {
    index -= 1;
  }
  return index;
}

function positionIsInsideProblem(position, problem) {
  if (!position || !problem || !problem.start || !problem.end) {
    return false;
  }

  if (position.line < problem.start.line || position.line > problem.end.line) {
    return false;
  }
  if (position.line === problem.start.line && position.character < problem.start.character) {
    return false;
  }
  if (position.line === problem.end.line && position.character >= problem.end.character) {
    return false;
  }
  return true;
}

module.exports = {
  REPEATED_WORD_MAX_SCAN_LINES,
  PROBLEM_KIND_REPEATED_WORD,
  PROBLEM_KIND_DUPLICATE_SPEAKER,
  PROBLEM_KIND_MISSING_SPEAKER_LABEL,
  PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_UNKNOWN_SPEAKER_NAME,
  PROBLEM_KIND_SINGLE_LETTER_WORD,
  PROBLEM_KIND_TEXT_CORRECTION,
  PROBLEM_SQUIGGLE_UNDERLINE_OFFSET,
  HIGHLIGHT_COLOR_PATTERN,
  comparePositions,
  positionsEqual,
  problemRangesIntersect,
  documentLineText,
  pluralRu,
  stableStringHash,
  hexColorToRgba,
  normalizeHighlightColor,
  isBlankLine,
  colonStartsTimecode,
  shouldScanDocument,
  shouldScanRepeatedWords,
  documentDecorationCacheKey,
  documentProblemDocumentId,
  createDocumentLineRange,
  lineTrimEndIndex,
  positionIsInsideProblem,
};
