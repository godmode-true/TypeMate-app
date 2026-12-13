// Keep a numeric interval intact when it is offered with a single Tab.
const NUMBER_SOURCE = /(?<![\p{L}\p{N}_]|\d,)\d+,\d+(?![\p{L}\p{N}_]|,\d)/u.source +
  "|" + /(?<![\p{L}\p{N}_]|\d[.,–])\d+–\d+(?![\p{L}\p{N}_]|[.,–]\d)/u.source;
const SUBTITLE_WORD_SOURCE = NUMBER_SOURCE + "|" + /[\p{L}\p{N}]+(?:[’'`-][\p{L}\p{N}]+)*/u.source;
const INLINE_COMPLETION_WORD_SOURCE = NUMBER_SOURCE + "|" + /[\p{L}\p{N}_]+(?:[’'`-][\p{L}\p{N}_]+)*/u.source;
const INLINE_WORD_AT_CARET = new RegExp("(?:" + NUMBER_SOURCE + "|" + /[\p{L}\p{N}_-]+/u.source + ")$", "u");

function normalizeCompletionText(text) {
  return String(text || "")
    .replace(/\s+/gu, " ")
    .replace(/\s+([,.;:!?…])/gu, "$1")
    .replace(/([([{«„])\s+/gu, "$1")
    .replace(/\s+([)\]}»“])/gu, "$1");
}

function normalizeWord(value) {
  return String(value || "")
    .toLowerCase()
    .replace(/ё/gu, "е");
}

module.exports = {
  SUBTITLE_WORD_SOURCE,
  INLINE_COMPLETION_WORD_SOURCE,
  INLINE_WORD_AT_CARET,
  normalizeCompletionText,
  normalizeWord,
};
