const { normalizeWord } = require("./text-normalize");
const { extractLineWords, prepareSubtitleLinePrefix } = require("./subtitle-line-context");
const { activeParticipantSuggestionNames, firstNaturalNameWord } = require("./subtitle-speaker-labels");

const QUESTION_ADDRESSEE_STAFF_SPEAKER_KEYS = new Set(["модератор", "интервьюер"]);

function isQuestionAddresseeStaffSpeaker(speakerKey) {
  return QUESTION_ADDRESSEE_STAFF_SPEAKER_KEYS.has(String(speakerKey || "").trim());
}

function findPrecedingParagraphLines(document, line, speakerNames) {
  if (!document || typeof document.lineAt !== "function" || !Number.isInteger(line) || line <= 0) {
    return [];
  }

  const lines = [];
  for (let index = line - 1; index >= 0; index -= 1) {
    const text = String(document.lineAt(index).text || "").trim();
    if (!text) {
      if (lines.length > 0) {
        break;
      }
      continue;
    }

    const hasSpeakerLabel = prepareSubtitleLinePrefix(text, speakerNames).afterSpeakerLabel;
    if (lines.length > 0 && hasSpeakerLabel) {
      const blockStartsWithContinuation = !prepareSubtitleLinePrefix(lines[0], speakerNames).afterSpeakerLabel;
      if (blockStartsWithContinuation) {
        lines.unshift(text);
      }
      break;
    }

    lines.unshift(text);
  }

  return lines;
}

function buildParagraphScanText(paragraphLines, speakerNames) {
  if (!Array.isArray(paragraphLines) || paragraphLines.length === 0) {
    return { textToScan: "", excludedSpeakerKey: "" };
  }

  const firstPrepared = prepareSubtitleLinePrefix(paragraphLines[0], speakerNames);
  const excludedSpeakerKey = firstPrepared.afterSpeakerLabel ? firstPrepared.speakerKey : "";
  const parts = [];

  if (firstPrepared.afterSpeakerLabel) {
    const firstBody = firstPrepared.textPrefix.trim();
    if (firstBody) {
      parts.push(firstBody);
    }
  } else {
    parts.push(paragraphLines[0]);
  }

  for (let index = 1; index < paragraphLines.length; index += 1) {
    parts.push(paragraphLines[index]);
  }

  return {
    textToScan: parts.join(" "),
    excludedSpeakerKey,
  };
}

function extractQuestionSentences(text) {
  const source = String(text || "").trim();
  if (!source.includes("?")) {
    return [];
  }

  const sentences = [];
  let buffer = "";

  for (const char of source) {
    buffer += char;
    if (char === "?" || char === "!" || char === ".") {
      if (buffer.includes("?")) {
        sentences.push(buffer.trim());
      }
      buffer = "";
    }
  }

  const trailing = buffer.trim();
  if (trailing.includes("?")) {
    sentences.push(trailing);
  }

  if (sentences.length === 0) {
    sentences.push(source);
  }

  return sentences.filter((sentence) => sentence.includes("?"));
}

function isDirectAddresseeMention(sentence, displayName) {
  const trimmed = String(displayName || "")
    .trim()
    .replace(/:+$/u, "")
    .trim();
  if (!trimmed) {
    return false;
  }

  const escaped = trimmed.replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
  const source = String(sentence || "");
  const patterns = [
    new RegExp(`(?:^|[\\s,.!?«"'])${escaped}\\s*,`, "iu"),
    new RegExp(`,\\s*${escaped}\\s*\\?`, "iu"),
    new RegExp(`(?:считает|думает|думаете|считаете)\\s+${escaped}\\s*\\?`, "iu"),
    new RegExp(`^${escaped}\\s*\\?$`, "iu"),
  ];
  return patterns.some((pattern) => pattern.test(source));
}

function findParticipantNamesInSentence(sentence, activeNames, excludedSpeakerKey) {
  const words = extractLineWords(sentence);
  const wordKeys = new Set(words.map((word) => word.norm));
  const found = [];
  const seen = new Set();

  for (const name of activeNames) {
    const displayName = String(name || "")
      .trim()
      .replace(/:+$/u, "")
      .trim();
    const firstWord = firstNaturalNameWord(displayName);
    const key = normalizeWord(firstWord || displayName);
    if (!key || seen.has(key)) {
      continue;
    }
    if (excludedSpeakerKey && key === excludedSpeakerKey) {
      continue;
    }
    if (!isDirectAddresseeMention(sentence, displayName)) {
      continue;
    }
    if (wordKeys.has(key)) {
      seen.add(key);
      found.push(displayName);
    }
  }

  return found;
}

function findQuestionAddresseeFromDocument(document, line, speakerNames) {
  const paragraphLines = findPrecedingParagraphLines(document, line, speakerNames);
  if (paragraphLines.length === 0) {
    return "";
  }

  const blockSpeaker = prepareSubtitleLinePrefix(paragraphLines[0], speakerNames);
  if (!blockSpeaker.afterSpeakerLabel || !isQuestionAddresseeStaffSpeaker(blockSpeaker.speakerKey)) {
    return "";
  }

  const activeNames = activeParticipantSuggestionNames(speakerNames);
  if (activeNames.length === 0) {
    return "";
  }

  const { textToScan, excludedSpeakerKey } = buildParagraphScanText(paragraphLines, speakerNames);
  const questionSentences = extractQuestionSentences(textToScan);
  if (questionSentences.length === 0) {
    return "";
  }

  const lastQuestion = String(questionSentences[questionSentences.length - 1] || "").trim();
  if (!lastQuestion.includes("?")) {
    return "";
  }

  const addressees = findParticipantNamesInSentence(lastQuestion, activeNames, excludedSpeakerKey);
  if (addressees.length !== 1) {
    return "";
  }

  return addressees[0];
}

module.exports = {
  findQuestionAddresseeFromDocument,
  extractQuestionSentences,
  findPrecedingParagraphLines,
};
