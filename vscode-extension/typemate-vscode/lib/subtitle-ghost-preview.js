const { normalizeCompletionText } = require("./text-normalize");

const TYPEMATE_GHOST_TOTAL_MAX_CHARS = 96;
const TYPEMATE_GHOST_PRIMARY_MAX_CHARS = 64;
const TYPEMATE_GHOST_SECONDARY_MAX_CHARS = 48;
const TYPEMATE_GHOST_MIN_RENDER_CHARS = 6;
const TYPEMATE_GHOST_BASE_FONT_SIZE = 22;
const TYPEMATE_GHOST_BASE_WRAP_COLUMNS = 72;
const TYPEMATE_GHOST_MIN_WRAP_COLUMNS = 32;
const TYPEMATE_GHOST_LINE_END_PADDING_CHARS = 2;

function withGhostPreview(completion, primaryText, secondaryText = "") {
  if (!completion) {
    return completion;
  }

  return {
    ...completion,
    ghost: {
      primaryText: String(primaryText || ""),
      secondaryText: String(secondaryText || ""),
    },
  };
}

function estimateGhostWrapColumn(options = {}) {
  const wordWrap = String(options.wordWrap || "").toLowerCase();
  const configuredColumn = normalizePositiveInteger(options.wordWrapColumn, 0);

  if (wordWrap === "wordwrapcolumn") {
    return configuredColumn || TYPEMATE_GHOST_BASE_WRAP_COLUMNS;
  }

  if (wordWrap === "bounded" && configuredColumn > 0) {
    return configuredColumn;
  }

  if (wordWrap === "off") {
    return 0;
  }

  const fontSize = Math.max(8, Number(options.fontSize) || TYPEMATE_GHOST_BASE_FONT_SIZE);
  const scaledColumn = Math.floor((TYPEMATE_GHOST_BASE_WRAP_COLUMNS * TYPEMATE_GHOST_BASE_FONT_SIZE) / fontSize);
  return Math.max(TYPEMATE_GHOST_MIN_WRAP_COLUMNS, Math.min(TYPEMATE_GHOST_TOTAL_MAX_CHARS, scaledColumn));
}

function estimateTextColumn(text, tabSize = 4) {
  let column = 0;
  for (const char of String(text || "")) {
    if (char === "\t") {
      column += tabSize - (column % tabSize);
    } else {
      column += 1;
    }
  }

  return column;
}

function normalizePositiveInteger(value, fallback) {
  const number = Number(value);
  if (!Number.isFinite(number) || number <= 0) {
    return fallback;
  }

  return Math.floor(number);
}

function estimateGhostPreviewBudget(options = {}) {
  const wrapColumn = estimateGhostWrapColumn(options);
  if (wrapColumn <= 0) {
    return TYPEMATE_GHOST_TOTAL_MAX_CHARS;
  }

  const tabSize = normalizePositiveInteger(options.tabSize, 4);
  const visualColumn = estimateTextColumn(String(options.linePrefix || ""), tabSize);
  const usedColumn = visualColumn % wrapColumn;
  const availableColumns = wrapColumn - usedColumn - TYPEMATE_GHOST_LINE_END_PADDING_CHARS;

  if (availableColumns < TYPEMATE_GHOST_MIN_RENDER_CHARS) {
    return 0;
  }

  return Math.min(TYPEMATE_GHOST_TOTAL_MAX_CHARS, availableColumns);
}

function compactGhostPreview(ghost, maxChars = TYPEMATE_GHOST_TOTAL_MAX_CHARS) {
  return {
    primaryText: normalizeCompletionText((ghost && ghost.primaryText) || ""),
    secondaryText: normalizeCompletionText((ghost && ghost.secondaryText) || ""),
  };
}

function compactGhostPreviewForDisplay(ghost, maxChars = TYPEMATE_GHOST_TOTAL_MAX_CHARS) {
  return compactGhostPreview(ghost, maxChars);
}

module.exports = {
  TYPEMATE_GHOST_TOTAL_MAX_CHARS,
  TYPEMATE_GHOST_PRIMARY_MAX_CHARS,
  TYPEMATE_GHOST_SECONDARY_MAX_CHARS,
  TYPEMATE_GHOST_MIN_RENDER_CHARS,
  TYPEMATE_GHOST_BASE_FONT_SIZE,
  TYPEMATE_GHOST_BASE_WRAP_COLUMNS,
  TYPEMATE_GHOST_MIN_WRAP_COLUMNS,
  TYPEMATE_GHOST_LINE_END_PADDING_CHARS,
  withGhostPreview,
  estimateGhostPreviewBudget,
  estimateGhostWrapColumn,
  estimateTextColumn,
  normalizePositiveInteger,
  compactGhostPreview,
  compactGhostPreviewForDisplay,
};
