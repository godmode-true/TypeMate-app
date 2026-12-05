const { documentLineText, isBlankLine } = require("./problem-shared");
const { extractSpeakerNameFromLine } = require("./duplicate-speaker-problems");
const {
  hasValidParagraphEnding,
  isTimecodeOnlyLine,
  isTranscriptContinuationLine,
} = require("./paragraph-punctuation-problems");
const { findTimecodeHighlightRangesInText } = require("./transcript-highlight-ranges");

const MISSING_SPEAKER_LABEL_PREVIEW_MAX_LENGTH = 90;

function createMissingSpeakerLabelPreview(lineText) {
  const text = String(lineText || "").trim().replace(/\s+/gu, " ");
  if (text.length <= MISSING_SPEAKER_LABEL_PREVIEW_MAX_LENGTH) {
    return text;
  }
  return `${text.slice(0, MISSING_SPEAKER_LABEL_PREVIEW_MAX_LENGTH - 1).trimEnd()}…`;
}

function lineCompletesTranscriptParagraph(lineText) {
  return hasValidParagraphEnding(lineText) && !isTranscriptContinuationLine(lineText);
}

function createMissingSpeakerLabelRange(document, startLine, endLine) {
  const firstLineText = documentLineText(document, startLine);
  return {
    start: { line: startLine, character: 0 },
    end: { line: endLine, character: documentLineText(document, endLine).length },
    lineText: firstLineText,
    preview: createMissingSpeakerLabelPreview(firstLineText),
  };
}

function paragraphContainsTimecode(document, paragraph) {
  if (!paragraph) {
    return false;
  }

  for (let line = paragraph.startLine; line <= paragraph.endLine; line += 1) {
    const ranges = findTimecodeHighlightRangesInText(documentLineText(document, line));
    if (ranges.intervals.length || ranges.singles.length) {
      return true;
    }
  }
  return false;
}

function findMissingSpeakerLabelLineRanges(document) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const paragraphs = [];
  let hasSpeakerLabels = false;
  let activeParagraph = null;

  const finishActiveParagraph = () => {
    if (activeParagraph) {
      paragraphs.push(activeParagraph);
      activeParagraph = null;
    }
  };

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    if (isBlankLine(lineText) || isTimecodeOnlyLine(lineText)) {
      finishActiveParagraph();
      continue;
    }

    const hasSpeakerLabel = Boolean(extractSpeakerNameFromLine(lineText));
    if (hasSpeakerLabel) {
      hasSpeakerLabels = true;
      finishActiveParagraph();
      activeParagraph = { startLine: line, endLine: line, hasSpeakerLabel: true };
    } else if (!activeParagraph) {
      activeParagraph = { startLine: line, endLine: line, hasSpeakerLabel: false };
    } else {
      const previousLineText = documentLineText(document, line - 1);
      if (lineCompletesTranscriptParagraph(previousLineText)) {
        finishActiveParagraph();
        activeParagraph = { startLine: line, endLine: line, hasSpeakerLabel: false };
      } else {
        activeParagraph.endLine = line;
      }
    }
  }
  finishActiveParagraph();

  // Plain notes without any speaker markup are not transcripts. Once at least
  // one labelled paragraph exists, every other text paragraph must be labelled.
  if (!hasSpeakerLabels) {
    return [];
  }

  const lastParagraphIndex = paragraphs.length - 1;
  return paragraphs
    .filter(
      (paragraph, index) =>
        !paragraph.hasSpeakerLabel &&
        index > 0 &&
        index < lastParagraphIndex &&
        !paragraphContainsTimecode(document, paragraph),
    )
    .map((paragraph) => createMissingSpeakerLabelRange(document, paragraph.startLine, paragraph.endLine));
}

function createMissingSpeakerLabelHoverDetails(match) {
  const preview = String((match && match.preview) || "").trim();
  const suffix = preview ? ` Абзац начинается так: «${preview}».` : "";
  return `В начале абзаца нет метки спикера вида «Имя: ».${suffix}`;
}

module.exports = {
  MISSING_SPEAKER_LABEL_PREVIEW_MAX_LENGTH,
  createMissingSpeakerLabelPreview,
  lineCompletesTranscriptParagraph,
  paragraphContainsTimecode,
  findMissingSpeakerLabelLineRanges,
  createMissingSpeakerLabelHoverDetails,
};
