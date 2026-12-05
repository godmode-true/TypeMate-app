const os = require("os");
const { normalizeWord } = require("./text-normalize");
const { sanitizeStatusBarText, truncateStatusBarText, HOTSTRING_HINT_BADGE_SEPARATOR } = require("./hotstring-hints");

const DEFAULT_NAMES = [
  "Респондент 1",
  "Респондент 2",
  "Респондент 3",
  "Респондент 4",
  "Респондент 5",
  "Респондент 6",
  "Респондент 7",
  "Респондент 8",
  "Респондент 9",
  "Респондент 10",
  "Респондент 11",
  "Респондент 12",
];
const PARTICIPANT_KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="];
const PARTICIPANT_STATUS_BAR_PRIORITY = 99;

function participantNameStatusEntries(names) {
  return DEFAULT_NAMES.map((defaultName, index) => ({
    key: PARTICIPANT_KEYS[index] || String(index + 1),
    name: names[index] || defaultName,
    defaultName,
  })).filter((entry) => entry.name && entry.name !== entry.defaultName);
}

function formatParticipantNamesStatusText(entries) {
  const maxVisible = 6;
  const visible = entries.slice(0, maxVisible);
  const hiddenCount = Math.max(0, entries.length - visible.length);
  const text = visible
    .map((entry) => `${entry.key}: ${truncateStatusBarText(sanitizeStatusBarText(entry.name), 16)}`)
    .join(HOTSTRING_HINT_BADGE_SEPARATOR);
  return hiddenCount > 0 ? `${text}${HOTSTRING_HINT_BADGE_SEPARATOR}+${hiddenCount}` : text;
}

function normalizeParticipantNames(lines) {
  const preparedLines = Array.isArray(lines) ? lines : [];
  const names = DEFAULT_NAMES.map((defaultName, index) => preparedLines[index] || defaultName);
  const seen = new Set(names.map(normalizeWord));
  for (let index = DEFAULT_NAMES.length; index < preparedLines.length; index += 1) {
    const value = String(preparedLines[index] || "").trim();
    if (!value) {
      continue;
    }
    const key = normalizeWord(value);
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    names.push(value);
  }
  return names;
}

function normalizeParticipantNamesText(content) {
  const lines = String(content || "")
    .replace(/^\uFEFF/u, "")
    .split(/\r?\n/u)
    .map((line) => line.trim());
  return normalizeParticipantNames(lines).join(os.EOL);
}

module.exports = {
  DEFAULT_NAMES,
  PARTICIPANT_KEYS,
  PARTICIPANT_STATUS_BAR_PRIORITY,
  participantNameStatusEntries,
  formatParticipantNamesStatusText,
  normalizeParticipantNames,
  normalizeParticipantNamesText,
};
