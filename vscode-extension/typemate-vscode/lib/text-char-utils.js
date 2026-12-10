const CAPITALIZATION_BOUNDARY_TEXTS = new Set([" ", "\t", "\n", "\r\n"]);

function isSingleTypingChange(text) {
  const value = String(text || "");
  return CAPITALIZATION_BOUNDARY_TEXTS.has(value) || Array.from(value).length === 1;
}

function isLineBreakInsertion(text) {
  return /^(?:\r\n?|\n)[ \t]*$/u.test(text || "");
}

function hasWordCharacterBefore(text, index) {
  if (index <= 0) {
    return false;
  }
  const char = lastCodePoint(String(text || "").slice(0, index));
  return isWordCharacter(char);
}

function isWordCharacter(char) {
  return /^[\p{L}\p{N}_]$/u.test(String(char || ""));
}

function isCasedLetter(char) {
  const value = String(char || "");
  return /^\p{L}$/u.test(value) && value.toLocaleLowerCase() !== value.toLocaleUpperCase();
}

function isLowercaseLetter(char) {
  const value = String(char || "");
  return isCasedLetter(value) && value === value.toLocaleLowerCase();
}

function isUppercaseLetter(char) {
  const value = String(char || "");
  return isCasedLetter(value) && value === value.toLocaleUpperCase();
}

function lastCodePoint(value) {
  const chars = Array.from(String(value || ""));
  return chars.length ? chars[chars.length - 1] : "";
}

module.exports = {
  CAPITALIZATION_BOUNDARY_TEXTS,
  isSingleTypingChange,
  isLineBreakInsertion,
  hasWordCharacterBefore,
  isWordCharacter,
  isCasedLetter,
  isLowercaseLetter,
  isUppercaseLetter,
  lastCodePoint,
};
