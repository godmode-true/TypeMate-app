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
  normalizeCompletionText,
  normalizeWord,
};
