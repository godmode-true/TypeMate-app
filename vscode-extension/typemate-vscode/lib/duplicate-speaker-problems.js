const {
  createDocumentLineRange,
  documentLineText,
  isBlankLine,
} = require("./problem-shared");

const SPEAKER_LINE_PREFIX_PATTERN = /^\s*(.+?):\s/u;

function normalizeSpeakerName(value) {
  return String(value || "")
    .trim()
    .replace(/:+$/, "")
    .trim()
    .toLowerCase();
}

function extractSpeakerNameFromLine(lineText) {
  const text = String(lineText || "");
  const match = text.match(SPEAKER_LINE_PREFIX_PATTERN);
  if (!match) {
    return "";
  }

  return String(match[1] || "").trim();
}

function findDuplicateSpeakerLineRanges(document) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const duplicateLines = new Set();
  let previousSpeaker = "";
  let previousLine = -1;

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    if (isBlankLine(lineText)) {
      previousSpeaker = "";
      previousLine = -1;
      continue;
    }

    const speakerName = extractSpeakerNameFromLine(lineText);
    if (!speakerName) {
      previousSpeaker = "";
      previousLine = -1;
      continue;
    }

    const normalizedSpeaker = normalizeSpeakerName(speakerName);
    if (previousSpeaker && normalizedSpeaker === previousSpeaker) {
      duplicateLines.add(previousLine);
      duplicateLines.add(line);
    }

    previousSpeaker = normalizedSpeaker;
    previousLine = line;
  }

  return Array.from(duplicateLines)
    .sort((left, right) => left - right)
    .map((line) => ({
      ...createDocumentLineRange(document, line),
      speakerName: extractSpeakerNameFromLine(documentLineText(document, line)),
    }));
}

function createDuplicateSpeakerHoverDetails(match) {
  const speakerName = String((match && match.speakerName) || "").trim();
  return `Два соседних абзаца начинаются с имени «${speakerName}». Проверьте разметку вручную.`;
}

function createDuplicateSpeakerHoverMessage(problem) {
  const fragment = String((problem && problem.fragment) || "").trim();
  if (fragment) {
    return `«${fragment}»: ${String((problem && problem.title) || "")}.`;
  }

  return `${String((problem && problem.title) || "")}.`;
}

module.exports = {
  SPEAKER_LINE_PREFIX_PATTERN,
  normalizeSpeakerName,
  extractSpeakerNameFromLine,
  findDuplicateSpeakerLineRanges,
  createDuplicateSpeakerHoverDetails,
  createDuplicateSpeakerHoverMessage,
};
