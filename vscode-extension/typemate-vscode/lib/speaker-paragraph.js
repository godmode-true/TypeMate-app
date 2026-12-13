const { createSpeakerLabelMatcher } = require("./subtitle-autocomplete");
const { isBlankLine } = require("./problem-shared");
const { parseSpeakerLabelCandidateInLine } = require("./local-text-problems");
const { speakerLabelKeySet } = require("./subtitle-speaker-labels");
const { normalizeWord } = require("./text-normalize");
const { extractSpeakerNameFromLine, normalizeSpeakerName } = require("./duplicate-speaker-problems");

function participantLabels(names) {
  const labels = new Set();
  for (const name of names || []) {
    const normalized = String(name || "")
      .trim()
      .replace(/:+$/, "")
      .trim();
    if (normalized) {
      labels.add(normalized);
    }
  }
  return labels;
}

function isStandaloneParticipantNameLine(text, names) {
  const trimmed = String(text || "").trim();
  if (!trimmed || trimmed.includes(":")) {
    return false;
  }
  for (const label of participantLabels(names)) {
    if (trimmed.localeCompare(label, "ru", { sensitivity: "accent" }) === 0) {
      return true;
    }
  }
  return false;
}

function isSpeakerParagraphBoundaryLine(text, names, matcher) {
  return isBlankLine(text) || matcher.test(text) || isStandaloneParticipantNameLine(text, names);
}

function findSpeakerParagraphSpan(document, activeLine, names) {
  if (!document || activeLine < 0 || activeLine >= document.lineCount) {
    return null;
  }

  const activeText = document.lineAt(activeLine).text;
  if (isBlankLine(activeText)) {
    return null;
  }

  const matcher = createSpeakerLabelMatcher(names);
  const activeIsSpeakerLine =
    matcher.test(activeText) || isStandaloneParticipantNameLine(activeText, names);

  if (!activeIsSpeakerLine) {
    return {
      speakerLine: activeLine,
      endLine: activeLine,
      labelLength: 0,
    };
  }

  let labelLength = 0;
  if (matcher.test(activeText)) {
    const speakerMatch = activeText.match(matcher);
    labelLength = speakerMatch ? speakerMatch[0].length : 0;
  }

  let endLine = activeLine;
  for (let line = activeLine + 1; line < document.lineCount; line += 1) {
    const text = document.lineAt(line).text;
    if (isSpeakerParagraphBoundaryLine(text, names, matcher)) {
      break;
    }
    endLine = line;
  }

  return {
    speakerLine: activeLine,
    endLine,
    labelLength,
  };
}

function createClearSpeakerParagraphPlan(document, activeLine, names) {
  const span = findSpeakerParagraphSpan(document, activeLine, names);
  if (!span) {
    return null;
  }
  return {
    start: {
      line: span.speakerLine,
      character: span.labelLength,
    },
    end: {
      line: span.endLine,
      character: document.lineAt(span.endLine).text.length,
    },
    cursor: {
      line: span.speakerLine,
      character: span.labelLength,
    },
  };
}

function createDeleteSpeakerParagraphPlan(document, activeLine, names) {
  const span = findSpeakerParagraphSpan(document, activeLine, names);
  if (!span) {
    return null;
  }
  const spansMultipleLines = span.endLine > span.speakerLine;
  const nextLine = span.endLine + 1;
  const hasFollowingLine = nextLine < document.lineCount;
  const deleteThroughFollowingLineStart = spansMultipleLines && hasFollowingLine;
  return {
    start: {
      line: span.speakerLine,
      character: 0,
    },
    end: deleteThroughFollowingLineStart
      ? {
          line: nextLine,
          character: 0,
        }
      : {
          line: span.endLine,
          character: document.lineAt(span.endLine).text.length,
        },
    cursor: {
      line: span.speakerLine,
      character: 0,
    },
  };
}

function createSpeakerDraftBackspacePlan(document, caret, names, { allowRepeatedSpeaker = true } = {}) {
  const text = document.lineAt(caret.line).text;
  const label = parseSpeakerLabelCandidateInLine(text);
  if (!label || caret.character <= label.colon || !speakerLabelKeySet(names).has(normalizeWord(label.labelName))) {
    return null;
  }
  if (isBlankLine(text.slice(label.colon + 1))) {
    const start = { line: caret.line, character: 0 };
    const end = { line: caret.line, character: text.length };
    return { start, end, cursor: start };
  }
  if (!allowRepeatedSpeaker || caret.character !== text.length || caret.line === 0) return null;

  const previousEnd = caret.line - 1;
  for (let line = previousEnd; line >= 0; line -= 1) {
    const previousText = document.lineAt(line).text;
    if (isBlankLine(previousText) || isStandaloneParticipantNameLine(previousText, names)) return null;
    const previousLabel = parseSpeakerLabelCandidateInLine(previousText);
    if (!previousLabel) continue;
    if (normalizeWord(previousLabel.labelName) !== normalizeWord(label.labelName) ||
        (line === previousEnd && isBlankLine(previousText.slice(previousLabel.colon + 1)))) return null;
    const start = { line: previousEnd, character: document.lineAt(previousEnd).text.length };
    return { start, end: caret, cursor: start };
  }
  return null;
}

// A same-line draft plan already verifies the speaker, the caret after
// the colon and an empty reply. Never protect a completed transcript line.
function isRepeatedSpeakerDraft(document, plan) {
  if (!plan || plan.start.line === 0 || plan.start.line !== plan.end.line) return false;
  const line = plan.start.line;
  const previous = extractSpeakerNameFromLine(document.lineAt(line - 1).text);
  return Boolean(previous) && normalizeSpeakerName(previous) === normalizeSpeakerName(document.lineAt(line).text);
}

function findContainingTranscriptParagraphLineRange(document, activeLine, names) {
  if (!document || activeLine < 0 || activeLine >= document.lineCount) {
    return null;
  }

  const activeText = document.lineAt(activeLine).text;
  if (isBlankLine(activeText)) {
    return null;
  }

  const matcher = createSpeakerLabelMatcher(names);
  let startLine = activeLine;
  for (let line = activeLine - 1; line >= 0; line -= 1) {
    const text = document.lineAt(line).text;
    if (isBlankLine(text)) {
      break;
    }
    if (matcher.test(text) || isStandaloneParticipantNameLine(text, names)) {
      break;
    }
    startLine = line;
  }

  let endLine = activeLine;
  for (let line = activeLine + 1; line < document.lineCount; line += 1) {
    const text = document.lineAt(line).text;
    if (isBlankLine(text)) {
      break;
    }
    if (matcher.test(text) || isStandaloneParticipantNameLine(text, names)) {
      break;
    }
    endLine = line;
  }

  return { startLine, endLine };
}

module.exports = {
  findSpeakerParagraphSpan,
  findContainingTranscriptParagraphLineRange,
  createClearSpeakerParagraphPlan,
  createDeleteSpeakerParagraphPlan,
  createSpeakerDraftBackspacePlan,
  isRepeatedSpeakerDraft,
};
