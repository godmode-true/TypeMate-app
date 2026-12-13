const { SUBTITLE_WORD_SOURCE, normalizeWord } = require("./text-normalize");
const { createSpeakerLabelMatcher, speakerLabelKeySet, speakerLabelAt, isSpeakerLabelWord } = require("./subtitle-speaker-labels");
const SUBTITLE_WORDS = new RegExp(SUBTITLE_WORD_SOURCE, "gu");
const SUBTITLE_WORD_AT_CARET = new RegExp("(?:" + SUBTITLE_WORD_SOURCE + ")$", "u");

function isQuotedDirectSpeechPrefix(prefix) {
  // Any typed opening quote ends the previous word boundary. Restricting this to
  // ":" / dash only left `А почему «` matching inside "почему" and re-offered `«`.
  return /["«“„]$/u.test(String(prefix || "").trimEnd());
}

function extractLineWords(text) {
  return Array.from(String(text || "").matchAll(SUBTITLE_WORDS), (match) => ({
    text: match[0],
    norm: normalizeWord(match[0]),
  }));
}

function prepareSubtitleLinePrefix(linePrefix, speakerNames) {
  const prefix = String(linePrefix || "");
  const matcher = createSpeakerLabelMatcher(speakerNames);
  const match = prefix.match(matcher);

  if (!match) {
    return { textPrefix: prefix, afterSpeakerLabel: false, speakerKey: "" };
  }

  return {
    textPrefix: prefix.slice(match[0].length),
    afterSpeakerLabel: true,
    speakerKey: normalizeWord(match[1]),
  };
}

function getTypedSubtitleContext(textPrefix) {
  const prefix = String(textPrefix || "");
  const words = extractLineWords(prefix);
  // Align with inline word-boundary detection: trailing punctuation ("сделать?") is
  // already past the token, so offer the next subtitle word instead of prefix-matching
  // the finished one.
  const afterWhitespace =
    /\s$/u.test(prefix) || isQuotedDirectSpeechPrefix(prefix) || (words.length > 0 && !getCurrentWordPrefix(prefix));
  const currentWord = afterWhitespace || words.length === 0 ? "" : words[words.length - 1].text;
  const completedWords = currentWord ? words.slice(0, -1) : words;

  return {
    afterWhitespace,
    currentWord,
    completedWords: completedWords.map((word) => word.norm),
  };
}

function getPreviousTranscriptLineWords(document, line, speakerNames) {
  for (let index = line - 1; index >= Math.max(0, line - 3); index -= 1) {
    const { textPrefix } = prepareSubtitleLinePrefix(document.lineAt(index).text, speakerNames);
    if (textPrefix.trim()) {
      return extractLineWords(textPrefix.slice(-240)).slice(-6).map(({ norm }) => norm);
    }
  }
  return [];
}

function getPreviousWordWhenAfterWhitespace(linePrefix) {
  if (!/\s$/u.test(linePrefix)) {
    return "";
  }

  const beforeWhitespace = linePrefix
    .trimEnd()
    .replace(/\s+[-‐‑‒–—]$/u, "")
    .replace(/[%‰,.!?;:…)\]}»“]+$/u, "")
    .trimEnd();
  const match = beforeWhitespace.match(SUBTITLE_WORD_AT_CARET);
  return match ? match[0] : "";
}

function getCurrentWordPrefix(linePrefix) {
  const match = String(linePrefix || "").match(SUBTITLE_WORD_AT_CARET);
  return match ? match[0] : "";
}

function startsWithUppercaseLetter(value) {
  const first = Array.from(String(value || ""))[0] || "";
  return first !== "" && first.toLocaleUpperCase("ru-RU") === first && first.toLocaleLowerCase("ru-RU") !== first;
}

function trailingBoundaryAfterLastLineWord(linePrefix) {
  const text = String(linePrefix || "");
  const matches = Array.from(text.matchAll(SUBTITLE_WORDS));
  const last = matches[matches.length - 1];
  if (!last) {
    return "";
  }

  return text.slice((last.index || 0) + last[0].length);
}

function findFirstContentWordIndexForSpeaker(words, speakerNames, _activeSpeakerKey = "") {
  if (!Array.isArray(words) || words.length === 0) {
    return -1;
  }

  const labels = speakerLabelKeySet(speakerNames);
  // A fresh turn starts on the live cue. Its lookbehind may have its own label.
  const liveIndex = words.findIndex((word) => !word.subtitleLookbehindBlock);
  if (liveIndex < 0) {
    return -1;
  }
  const speaker = speakerLabelAt(words, liveIndex, labels);
  // Editorial labels (Модератор:/Татьяна:) may differ from SRT diarization.
  // Still start the content chain after the cue's speaker token so Tab on a
  // new paragraph does not kill the subtitle word chain.
  const index = liveIndex + (speaker?.length ?? 0);
  return index < words.length && !isSpeakerLabelWord(words, index, labels) ? index : -1;
}

function getInlineCompletionTriggerKind(linePrefix, speakerNames, lineSuffix = "") {
  const prefix = String(linePrefix || "");
  if (String(lineSuffix || "").trim() !== "") {
    return "none";
  }

  if (prefix.trim() === "") {
    return "blank";
  }

  const prepared = prepareSubtitleLinePrefix(prefix, speakerNames);
  if (prepared.afterSpeakerLabel) {
    return "text";
  }

  if (isQuotedDirectSpeechPrefix(prepared.textPrefix)) {
    return "text";
  }

  return getCurrentWordPrefix(prefix) || getPreviousWordWhenAfterWhitespace(prefix) ? "text" : "none";
}

module.exports = {
  isQuotedDirectSpeechPrefix,
  getInlineCompletionTriggerKind,
  prepareSubtitleLinePrefix,
  getTypedSubtitleContext,
  getPreviousTranscriptLineWords,
  extractLineWords,
  findFirstContentWordIndexForSpeaker,
  getCurrentWordPrefix,
  getPreviousWordWhenAfterWhitespace,
  trailingBoundaryAfterLastLineWord,
  startsWithUppercaseLetter,
};
