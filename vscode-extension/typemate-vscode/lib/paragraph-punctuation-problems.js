const {
  PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_REPEATED_WORD,
  documentLineText,
  isBlankLine,
  lineTrimEndIndex,
  problemRangesIntersect,
} = require("./problem-shared");
const { SPEAKER_LINE_PREFIX_PATTERN } = require("./duplicate-speaker-problems");
const { findTimecodeHighlightRangesInText } = require("./transcript-highlight-ranges");
const { findMisplacedTerminalSeparator } = require("./punctuation-spacing");
const { isLineBreakInsertion } = require("./text-char-utils");

const PARAGRAPH_ENDING_HIGHLIGHT_SPACES_AFTER_QUOTE = 2;
const CLOSING_QUOTE_CHARACTERS = "»\"";
const TERMINAL_PUNCTUATION_BEFORE_CLOSING_QUOTE_PATTERN = new RegExp(
  `(?:\\.{3}|…|[!?])\\s*[${CLOSING_QUOTE_CHARACTERS}]\\s*$`,
  "u",
);
const PARAGRAPH_VALID_ENDING_PATTERN =
  /(?:\.{3}|…|[.!?]|\(\d{2}:\d{2}:\d{2}\)|\[\d{2}:\d{2}:\d{2}\]|(?<![\d:])(\d{2}:\d{2}:\d{2})(?![\d:])|[\(\[][^\n\)\]]*?\d{2}:\d{2}:\d{2}[^\n\(\[]*?[\)\]]|(?:\.{3}|…|[!?])\s*[»"])\s*$/u;
const PARAGRAPH_VALID_ENDING_MARKER_PATTERNS = [
  /\.{3}/gu,
  /…/gu,
  /[.!?]/gu,
  TERMINAL_PUNCTUATION_BEFORE_CLOSING_QUOTE_PATTERN,
  /\(\d{2}:\d{2}:\d{2}\)/gu,
  /\[\d{2}:\d{2}:\d{2}\]/gu,
  /(?<![\d:])(\d{2}:\d{2}:\d{2})(?![\d:])/gu,
  /[\(\[][^\n\)\]]*?\d{2}:\d{2}:\d{2}[^\n\(\[]*?[\)\]]/gu,
];

function hasValidParagraphEnding(lineText) {
  const text = String(lineText || "").trimEnd();
  if (!text) {
    return true;
  }

  return PARAGRAPH_VALID_ENDING_PATTERN.test(text) && !findMisplacedTerminalSeparator(text);
}

function createParagraphEndPeriodPlan(document, change, { lineEdited = false } = {}) {
  if (document?.languageId !== "plaintext" || change?.rangeLength !== 0 || !isLineBreakInsertion(change.text)) {
    return null;
  }
  const line = change.range.start.line;
  const source = documentLineText(document, line);
  const text = source.trimEnd();
  const beforeClosingQuotes = text.replace(/[»"”\s]+$/u, "");
  if ((!lineEdited && change.range.start.character !== source.length) ||
      !isBlankLine(documentLineText(document, line + 1)) ||
      !/[\p{L}\p{N}]$/u.test(beforeClosingQuotes) || hasValidParagraphEnding(text) ||
      /(?:https?:\/\/\S+|www\.\S+|\S+@\S+\.\S+)$/iu.test(text)) {
    return null;
  }
  const end = { line, character: text.length };
  return { start: end, end, replacement: "." };
}

function findLastValidParagraphEndingEndIndex(lineText) {
  const text = String(lineText || "").trimEnd();
  if (!text) {
    return null;
  }

  let bestEndIndex = null;
  PARAGRAPH_VALID_ENDING_MARKER_PATTERNS.forEach((pattern) => {
    const markerPattern = new RegExp(pattern.source, "gu");
    let match;

    while ((match = markerPattern.exec(text)) !== null) {
      const endIndex = match.index + match[0].length;
      if (bestEndIndex === null || endIndex > bestEndIndex) {
        bestEndIndex = endIndex;
      }
    }
  });

  return bestEndIndex;
}

function findTrailingJunkAfterTerminalPunctuationRangeInLine(lineText) {
  const trimEnd = lineTrimEndIndex(lineText);
  const trimmed = String(lineText || "").slice(0, trimEnd);
  if (!trimmed) {
    return null;
  }

  const match = trimmed.match(/([.!?…]|\.{3})\s*(\S+)\s*$/u);
  if (!match || !match[2]) {
    return null;
  }

  const junk = match[2];
  const startCharacter = trimEnd - junk.length;
  return {
    start: startCharacter,
    end: trimEnd,
    word: junk,
  };
}

function hasTerminalPunctuationImmediatelyBeforeClosingQuote(lineText) {
  return TERMINAL_PUNCTUATION_BEFORE_CLOSING_QUOTE_PATTERN.test(String(lineText || "").trimEnd());
}

function findBareClosingQuoteHighlightRangeInLine(lineText) {
  const line = String(lineText || "");
  const trimEnd = lineTrimEndIndex(line);
  const trimmed = line.slice(0, trimEnd);
  if (!trimmed) {
    return null;
  }

  const lastCharacter = trimmed[trimmed.length - 1];
  if (lastCharacter !== "»" && lastCharacter !== '"') {
    return null;
  }

  if (hasTerminalPunctuationImmediatelyBeforeClosingQuote(trimmed)) {
    return null;
  }

  const quoteIndex = trimEnd - 1;
  const highlightStart = quoteIndex + 1;
  const highlightEnd = Math.min(line.length, highlightStart + PARAGRAPH_ENDING_HIGHLIGHT_SPACES_AFTER_QUOTE);
  if (highlightEnd > highlightStart) {
    return {
      start: highlightStart,
      end: highlightEnd,
      word: line.slice(highlightStart, highlightEnd),
    };
  }

  return {
    start: quoteIndex,
    end: quoteIndex + 1,
    word: lastCharacter,
  };
}

function findTrailingDigitOneOrSevenRangeInLine(lineText) {
  const trimEnd = lineTrimEndIndex(lineText);
  const trimmed = String(lineText || "").slice(0, trimEnd);
  const match = trimmed.match(/([17])(?:\s*)$/u);
  if (!match) {
    return null;
  }

  const digit = match[1];
  const startCharacter = trimEnd - match[0].length;
  return {
    start: startCharacter,
    end: startCharacter + digit.length,
    word: digit,
  };
}

function findLastWordRangeInLine(lineText) {
  const text = String(lineText || "");
  const tokenPattern = /[\p{L}]+(?:[’'`-][\p{L}]+)*/gu;
  let lastMatch = null;
  let match;

  while ((match = tokenPattern.exec(text)) !== null) {
    lastMatch = match;
  }

  if (!lastMatch) {
    return null;
  }

  const startCharacter = lastMatch.index;
  return {
    start: startCharacter,
    end: startCharacter + lastMatch[0].length,
    word: lastMatch[0],
  };
}

function findMissingPunctuationAfterLastWordRangeInLine(lineText) {
  const line = String(lineText || "");
  const trimEnd = lineTrimEndIndex(line);
  const trimmed = line.slice(0, trimEnd);
  if (!trimmed || hasValidParagraphEnding(line)) {
    return null;
  }

  if (line.length > trimEnd) {
    return {
      start: trimEnd,
      end: line.length,
      word: line.slice(trimEnd, line.length),
    };
  }

  const lastWord = findLastWordRangeInLine(trimmed);
  if (!lastWord) {
    return null;
  }

  const trailingAfterWord = trimmed.slice(lastWord.end);
  if (trailingAfterWord && !/[\p{L}]/u.test(trailingAfterWord)) {
    return {
      start: lastWord.start,
      end: lastWord.end,
      word: lastWord.word,
    };
  }

  if (trimEnd > lastWord.end) {
    return {
      start: lastWord.end,
      end: trimEnd,
      word: line.slice(lastWord.end, trimEnd),
    };
  }

  return {
    start: lastWord.start,
    end: lastWord.end,
    word: lastWord.word,
  };
}

function findInvalidParagraphEndingRangeInLine(lineText) {
  const text = String(lineText || "");
  const ending = findMisplacedTerminalSeparator(text);
  if (ending) {
    return { start: ending.start, end: ending.end, word: text.slice(ending.start, ending.end), misplacedSeparator: true };
  }
  if (!text.trim() || PARAGRAPH_VALID_ENDING_PATTERN.test(text)) {
    return null;
  }

  return (
    findTrailingJunkAfterTerminalPunctuationRangeInLine(text) ||
    findBareClosingQuoteHighlightRangeInLine(text) ||
    findTrailingDigitOneOrSevenRangeInLine(text) ||
    findMissingPunctuationAfterLastWordRangeInLine(text)
  );
}

function lineStartsWithSpeakerLabel(lineText) {
  return SPEAKER_LINE_PREFIX_PATTERN.test(String(lineText || ""));
}

function markCoveredRange(covered, start, end) {
  for (let index = start; index < end; index += 1) {
    covered[index] = true;
  }
}

function isTimecodeOnlyLine(lineText) {
  const text = String(lineText || "").trim();
  if (!text) {
    return false;
  }

  const ranges = findTimecodeHighlightRangesInText(text);
  const highlights = [...ranges.intervals, ...ranges.singles];
  if (!highlights.length) {
    return false;
  }

  const covered = new Array(text.length).fill(false);
  highlights.forEach((range) => {
    markCoveredRange(covered, range.start, range.end);
  });

  for (let index = 0; index < text.length; index += 1) {
    if (covered[index]) {
      continue;
    }

    const character = text[index];
    if (!/[\s\(\[\)\]-–—]/u.test(character)) {
      return false;
    }
  }

  return true;
}

function isTranscriptContinuationLine(lineText) {
  const trimmed = String(lineText || "").trimEnd();
  if (!trimmed) {
    return false;
  }
  return /[,;:—–-…]$/u.test(trimmed);
}

function shouldCheckParagraphEnding(document, line) {
  if (!document || typeof document.lineCount !== "number" || !Number.isInteger(line)) {
    return false;
  }

  const lineText = documentLineText(document, line);
  if (isBlankLine(lineText)) {
    return false;
  }

  const nextLine = line + 1;
  if (nextLine >= document.lineCount) {
    return true;
  }

  const nextLineText = documentLineText(document, nextLine);
  if (isBlankLine(nextLineText)) {
    return true;
  }

  if (lineStartsWithSpeakerLabel(nextLineText)) {
    return true;
  }

  return isTimecodeOnlyLine(nextLineText);
}

function findParagraphPunctuationIssues(document) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const issues = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    if (!shouldCheckParagraphEnding(document, line)) {
      continue;
    }

    const lineText = documentLineText(document, line);
    if (isTimecodeOnlyLine(lineText)) {
      continue;
    }

    const highlightRange = findInvalidParagraphEndingRangeInLine(lineText);
    if (!highlightRange) {
      continue;
    }

    issues.push({
      start: { line, character: highlightRange.start },
      end: { line, character: highlightRange.end },
      word: highlightRange.word,
      ...(highlightRange.misplacedSeparator ? { misplacedSeparator: true } : {}),
      lineText,
    });
  }

  return issues;
}

function findOverlappingProblemOfKind(problem, allProblems, kind) {
  for (const other of allProblems || []) {
    if (!other || other.kind !== kind || !other.start) {
      continue;
    }

    if (problemRangesIntersect(problem, other)) {
      return other;
    }
  }

  return null;
}

function paragraphPunctuationProblemOverlapsOtherProblems(problem, allProblems) {
  return !!findOverlappingProblemOfKind(problem, allProblems, PROBLEM_KIND_REPEATED_WORD);
}

function findTranscriptParagraphSpan(document, line) {
  if (!document || typeof document.lineCount !== "number" || !Number.isInteger(line)) {
    return null;
  }
  if (line < 0 || line >= document.lineCount) {
    return null;
  }
  if (isBlankLine(documentLineText(document, line))) {
    return null;
  }

  let startLine = line;
  while (startLine > 0) {
    const previousLineText = documentLineText(document, startLine - 1);
    if (isBlankLine(previousLineText)) {
      break;
    }
    if (lineStartsWithSpeakerLabel(documentLineText(document, startLine))) {
      break;
    }
    startLine -= 1;
  }

  let endLine = line;
  while (endLine + 1 < document.lineCount) {
    const nextLineText = documentLineText(document, endLine + 1);
    if (isBlankLine(nextLineText) || lineStartsWithSpeakerLabel(nextLineText) || isTimecodeOnlyLine(nextLineText)) {
      break;
    }
    endLine += 1;
  }

  return { startLine, endLine };
}

function isCursorInSameParagraphAsProblem(document, editor, problem) {
  if (!document || !editor?.selection?.active || !problem?.start) {
    return false;
  }
  if (editor.selection.active.line === problem.start.line) return true;

  const activeSpan = findTranscriptParagraphSpan(document, editor.selection.active.line);
  const problemSpan = findTranscriptParagraphSpan(document, problem.start.line);
  return !!activeSpan && !!problemSpan &&
    activeSpan.startLine === problemSpan.startLine && activeSpan.endLine === problemSpan.endLine;
}

function shouldShowParagraphPunctuationProblem(document, editor, problem, allProblems = []) {
  if (!problem || problem.kind !== PROBLEM_KIND_PARAGRAPH_PUNCTUATION) {
    return true;
  }
  if (paragraphPunctuationProblemOverlapsOtherProblems(problem, allProblems)) {
    return false;
  }
  if (!document || !editor?.selection) {
    return true;
  }
  if (isCursorInSameParagraphAsProblem(document, editor, problem)) {
    return false;
  }
  return true;
}

function filterVisibleDocumentProblems(problems, editor) {
  if (!editor || !editor.document) {
    return problems || [];
  }

  const items = Array.isArray(problems) ? problems : [];
  return items.filter((problem) =>
    shouldShowParagraphPunctuationProblem(editor.document, editor, problem, items),
  );
}

function filterNavigableDocumentProblems(problems) {
  const items = Array.isArray(problems) ? problems : [];
  const repeats = items.filter((problem) => problem.kind === PROBLEM_KIND_REPEATED_WORD);
  if (!repeats.length) {
    return items;
  }
  return items.filter((problem) =>
    problem.kind !== PROBLEM_KIND_PARAGRAPH_PUNCTUATION ||
    !paragraphPunctuationProblemOverlapsOtherProblems(problem, repeats),
  );
}

function filterParagraphPunctuationProblemsForEditor(problems, editor, allProblems = problems) {
  if (!editor || !editor.selection || !editor.document) {
    return problems || [];
  }

  return (problems || []).filter((problem) =>
    shouldShowParagraphPunctuationProblem(editor.document, editor, problem, allProblems),
  );
}

function createParagraphPunctuationHoverDetails(match) {
  if (match?.misplacedSeparator) {
    return "Перед завершающим знаком стоит лишний знак препинания.";
  }
  const fragment = String((match && match.word) || "").trim();
  if (fragment === "»" || fragment === '"') {
    return "После закрывающей кавычки нужна точка, вопросительный или восклицательный знак, либо многоточие.";
  }

  return `Абзац должен заканчиваться точкой, знаком вопроса или восклицания, многоточием или таймкодом. Фрагмент: «${fragment}».`;
}

function createParagraphPunctuationHoverMessage(problem) {
  if (problem?.misplacedSeparator) {
    return createParagraphPunctuationHoverDetails(problem);
  }
  const fragment = String((problem && problem.fragment) || "").trim();
  if (fragment) {
    return `«${fragment}»: ${String((problem && problem.title) || "")}.`;
  }

  return `${String((problem && problem.title) || "")}.`;
}

module.exports = {
  PARAGRAPH_ENDING_HIGHLIGHT_SPACES_AFTER_QUOTE,
  isTranscriptContinuationLine,
  findParagraphPunctuationIssues,
  shouldCheckParagraphEnding,
  hasValidParagraphEnding,
  createParagraphEndPeriodPlan,
  findInvalidParagraphEndingRangeInLine,
  findBareClosingQuoteHighlightRangeInLine,
  findTrailingDigitOneOrSevenRangeInLine,
  findMissingPunctuationAfterLastWordRangeInLine,
  findLastValidParagraphEndingEndIndex,
  findLastWordRangeInLine,
  lineStartsWithSpeakerLabel,
  isTimecodeOnlyLine,
  filterParagraphPunctuationProblemsForEditor,
  filterVisibleDocumentProblems,
  filterNavigableDocumentProblems,
  findTranscriptParagraphSpan,
  isCursorInSameParagraphAsProblem,
  shouldShowParagraphPunctuationProblem,
  paragraphPunctuationProblemOverlapsOtherProblems,
  findOverlappingProblemOfKind,
  hasTerminalPunctuationImmediatelyBeforeClosingQuote,
  createParagraphPunctuationHoverDetails,
  createParagraphPunctuationHoverMessage,
};
