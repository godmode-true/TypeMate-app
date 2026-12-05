const MODERATOR_LABEL = "Модератор";
const RESPONDENT_LABEL = "Респондент";
const INTERVIEWER_LABEL = "Интервьюер";
const SPEAKER_ROLE_LINE_START_TRIGGERS = new Map([
  ["М", MODERATOR_LABEL],
  ["Р", RESPONDENT_LABEL],
  ["И", INTERVIEWER_LABEL],
]);

function createLineStartSpeakerRoleExpansionPlan(document, change) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  const insertedText = String(change.text || "");
  const insertedChars = Array.from(insertedText);
  if (insertedChars.length !== 1) {
    return null;
  }
  const label = SPEAKER_ROLE_LINE_START_TRIGGERS.get(insertedChars[0].toUpperCase());
  if (!label) {
    return null;
  }
  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  const endCharacter = start.character + insertedText.length;
  const beforeTyped = lineText.slice(0, start.character);
  // Keep any text after the caret (same as digit/name line-start insert):
  // "|Глиниды" + "Р" → "Респондент: Глиниды".
  if (beforeTyped.trim() !== "") {
    return null;
  }
  const replacement = `${label}: `;
  return {
    start: {
      line: start.line,
      character: 0,
    },
    end: {
      line: start.line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line: start.line,
      character: replacement.length,
    },
  };
}

module.exports = {
  MODERATOR_LABEL,
  RESPONDENT_LABEL,
  INTERVIEWER_LABEL,
  SPEAKER_ROLE_LINE_START_TRIGGERS,
  createLineStartSpeakerRoleExpansionPlan,
};
