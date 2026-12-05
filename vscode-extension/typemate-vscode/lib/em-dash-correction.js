const HYPHEN_MINUS = "-";
const EM_DASH = "—";

function emDashCorrectionReplacement(lineText, hyphenIndex) {
  return EM_DASH;
}

function shouldReplaceHyphenWithEmDash(lineText, hyphenIndex) {
  const index = Number(hyphenIndex) || 0;
  if (index <= 0) {
    return false;
  }
  const charBefore = String(lineText || "")[index - 1];
  return /\s/u.test(charBefore);
}

function createEmDashCorrectionPlan(document, change) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  const insertedText = String(change.text || "");
  if (insertedText !== HYPHEN_MINUS) {
    return null;
  }
  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  if (!shouldReplaceHyphenWithEmDash(lineText, start.character)) {
    return null;
  }
  const replacement = emDashCorrectionReplacement(lineText, start.character);
  return {
    start: {
      line: start.line,
      character: start.character,
    },
    end: {
      line: start.line,
      character: start.character + insertedText.length,
    },
    replacement,
    cursor: {
      line: start.line,
      character: start.character + replacement.length,
    },
  };
}

module.exports = {
  HYPHEN_MINUS,
  EM_DASH,
  emDashCorrectionReplacement,
  shouldReplaceHyphenWithEmDash,
  createEmDashCorrectionPlan,
};
