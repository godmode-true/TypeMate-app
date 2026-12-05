const { normalizeCompletionText } = require("./text-normalize");
const {
  speakerLabelKeySet,
  speakerLabelAt,
  speakerLabelDisplayForKey,
  isSpeakerLabelWord,
} = require("./subtitle-speaker-labels");
const { prepareSubtitleLinePrefix } = require("./subtitle-line-context");
const { getFirstSubtitleBlockWords } = require("./subtitle-word-timing");
const { completionForWord } = require("./subtitle-chain-matching");
const { findQuestionAddresseeFromDocument } = require("./question-addressee");

function isBlankLineAfterSpeakerTurn(document, line, speakerNames) {
  if (!document || typeof document.lineAt !== "function" || !Number.isInteger(line) || line <= 0) {
    return false;
  }

  const text = String(document.lineAt(line - 1).text || "").trim();
  return Boolean(text) && prepareSubtitleLinePrefix(text, speakerNames).afterSpeakerLabel;
}

function createSpeakerLineCompletion(speakerLabel, words, startIndex, labels) {
  const label = String(speakerLabel || "")
    .trim()
    .replace(/:+$/u, "")
    .trim();
  if (!label || startIndex < 0 || startIndex >= words.length) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  if (isSpeakerLabelWord(words, startIndex, labels)) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const firstWordCompletion = completionForWord(words[startIndex], 0);
  if (!firstWordCompletion) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const insertText = normalizeCompletionText(`${label}: ${firstWordCompletion}`);
  return {
    insertText,
    prefix: "",
    completionText: insertText,
  };
}

function firstVlcContentWordIndex(words, labels) {
  const explicitSpeaker = speakerLabelAt(words, 0, labels);
  if (explicitSpeaker) {
    return explicitSpeaker.length;
  }

  return 0;
}

function createAddresseeBlankLineCompletion(addresseeLabel, words, startIndex, labels) {
  const label = String(addresseeLabel || "")
    .trim()
    .replace(/:+$/u, "")
    .trim();
  if (!label) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  if (
    Array.isArray(words) &&
    startIndex >= 0 &&
    startIndex < words.length &&
    !isSpeakerLabelWord(words, startIndex, labels)
  ) {
    const firstWordCompletion = completionForWord(words[startIndex], 0);
    if (firstWordCompletion) {
      const insertText = normalizeCompletionText(`${label}: ${firstWordCompletion}`);
      return {
        insertText,
        prefix: "",
        completionText: insertText,
      };
    }
  }

  const insertText = normalizeCompletionText(`${label}: `);
  return {
    insertText,
    prefix: "",
    completionText: insertText,
  };
}

function createBlankLineSubtitleCompletion(words, speakerNames, options = {}) {
  const blockWords = getFirstSubtitleBlockWords(words);
  const labels = speakerLabelKeySet(speakerNames);

  const addressee = findQuestionAddresseeFromDocument(options.document, options.line, speakerNames);
  if (addressee) {
    return createAddresseeBlankLineCompletion(addressee, blockWords, firstVlcContentWordIndex(blockWords, labels), labels);
  }

  if (isBlankLineAfterSpeakerTurn(options.document, options.line, speakerNames)) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  if (blockWords.length === 0) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const explicitSpeaker = speakerLabelAt(blockWords, 0, labels);
  if (explicitSpeaker) {
    return createSpeakerLineCompletion(
      speakerLabelDisplayForKey(explicitSpeaker.key, speakerNames),
      blockWords,
      explicitSpeaker.length,
      labels,
    );
  }

  if (options.speakerLabel) {
    return createSpeakerLineCompletion(options.speakerLabel, blockWords, 0, labels);
  }

  return { insertText: "", prefix: "", completionText: "" };
}

module.exports = {
  createBlankLineSubtitleCompletion,
  createSpeakerLineCompletion,
  createAddresseeBlankLineCompletion,
  findQuestionAddresseeFromDocument,
};
