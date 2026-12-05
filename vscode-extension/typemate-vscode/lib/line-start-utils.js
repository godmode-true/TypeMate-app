function isAtExpandableLineStart(lineText, character) {
  const text = String(lineText || "");
  const safeCharacter = Math.max(0, Math.min(Number(character) || 0, text.length));
  return text.slice(0, safeCharacter).trim() === "";
}

function createLineStartReplacementPlan(lineText, character, replacement, line = 0) {
  if (!isAtExpandableLineStart(lineText, character)) {
    return null;
  }
  const text = String(lineText || "");
  const safeCharacter = Math.max(0, Math.min(Number(character) || 0, text.length));
  const replaceWholeLine = text.trim() === "";
  const startCharacter = 0;
  const endCharacter = replaceWholeLine ? text.length : safeCharacter;
  return {
    start: {
      line,
      character: startCharacter,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line,
      character: startCharacter + String(replacement || "").length,
    },
  };
}

module.exports = {
  isAtExpandableLineStart,
  createLineStartReplacementPlan,
};
