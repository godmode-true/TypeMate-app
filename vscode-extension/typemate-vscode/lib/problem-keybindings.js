const DEFAULT_PROBLEM_NAVIGATION_KEYS = {
  next: "alt+]",
  prev: "alt+[",
  fix: "ctrl+alt+.",
  dismiss: "ctrl+alt+,",
};

const PROBLEM_NAVIGATION_CONFIG_KEYS = {
  next: "problemNavigationNextKey",
  prev: "problemNavigationPrevKey",
  fix: "problemNavigationFixKey",
  dismiss: "problemNavigationDismissKey",
};

const PROBLEM_NAVIGATION_COMMANDS = {
  next: "typemate.gotoNextProblem",
  prev: "typemate.gotoPrevProblem",
  fix: "typemate.fixCurrentProblem",
  dismiss: "typemate.dismissCurrentProblem",
};

const KEYBINDING_LABELS = {
  ctrl: "Ctrl",
  alt: "Alt",
  shift: "Shift",
  win: "Win",
  meta: "Win",
};

function normalizeVSCodeKeybinding(value, fallback = "") {
  const normalized = String(value || "")
    .trim()
    .toLowerCase()
    .replace(/\s+/g, "");
  if (!normalized) {
    return fallback;
  }
  if (!/^([a-z0-9_.[\],\-+]+)(\+[a-z0-9_.[\],\-+]+)*$/u.test(normalized)) {
    return fallback;
  }
  return normalized;
}

function formatKeybindingLabel(vscodeChord) {
  return String(vscodeChord || "")
    .split("+")
    .filter(Boolean)
    .map((part) => KEYBINDING_LABELS[part] || part)
    .join("+");
}

function readProblemNavigationKey(config, id) {
  const fallback = DEFAULT_PROBLEM_NAVIGATION_KEYS[id];
  const keyName = PROBLEM_NAVIGATION_CONFIG_KEYS[id];
  if (!config || typeof config.get !== "function" || !keyName) {
    return fallback;
  }
  return normalizeVSCodeKeybinding(config.get(keyName, fallback), fallback);
}

function getProblemNavigationKeybindings(config) {
  return {
    next: readProblemNavigationKey(config, "next"),
    prev: readProblemNavigationKey(config, "prev"),
    fix: readProblemNavigationKey(config, "fix"),
    dismiss: readProblemNavigationKey(config, "dismiss"),
  };
}

const PROBLEM_STATUS_ACTION_SKIP_TEXT = "Пропустить";
const PROBLEM_STATUS_ACTION_FIX_TEXT = "Исправить";
const PROBLEM_STATUS_ACTION_PREV_TEXT = "$(chevron-left)";
const PROBLEM_STATUS_ACTION_NEXT_TEXT = "$(chevron-right)";

function formatProblemStatusSkipText() {
  return PROBLEM_STATUS_ACTION_SKIP_TEXT;
}

function formatProblemStatusFixText() {
  return PROBLEM_STATUS_ACTION_FIX_TEXT;
}

function formatProblemStatusPrevText() {
  return PROBLEM_STATUS_ACTION_PREV_TEXT;
}

function formatProblemStatusNextText() {
  return PROBLEM_STATUS_ACTION_NEXT_TEXT;
}

function formatProblemResolveTooltip(_problem, config) {
  const keyLabel = formatKeybindingLabel(getProblemNavigationKeybindings(config).dismiss);
  return `Пропустить это замечание (${keyLabel})`;
}

function formatProblemFixTooltip(_problem, config) {
  const keyLabel = formatKeybindingLabel(getProblemNavigationKeybindings(config).fix);
  return `Исправить замечание: ${keyLabel}`;
}

function formatProblemNavigatePrevTooltip(config) {
  return `Предыдущее замечание (${formatKeybindingLabel(getProblemNavigationKeybindings(config).prev)}).`;
}

function formatProblemNavigateNextTooltip(config) {
  return `Следующее замечание (${formatKeybindingLabel(getProblemNavigationKeybindings(config).next)}).`;
}

function problemNavigationConfigurationAffects(event) {
  if (!event || typeof event.affectsConfiguration !== "function") {
    return false;
  }
  return Object.values(PROBLEM_NAVIGATION_CONFIG_KEYS).some((key) => event.affectsConfiguration(`typemate.${key}`));
}

module.exports = {
  DEFAULT_PROBLEM_NAVIGATION_KEYS,
  PROBLEM_NAVIGATION_CONFIG_KEYS,
  PROBLEM_NAVIGATION_COMMANDS,
  normalizeVSCodeKeybinding,
  formatKeybindingLabel,
  getProblemNavigationKeybindings,
  formatProblemStatusSkipText,
  formatProblemStatusFixText,
  formatProblemStatusPrevText,
  formatProblemStatusNextText,
  PROBLEM_STATUS_ACTION_SKIP_TEXT,
  PROBLEM_STATUS_ACTION_FIX_TEXT,
  PROBLEM_STATUS_ACTION_PREV_TEXT,
  PROBLEM_STATUS_ACTION_NEXT_TEXT,
  formatProblemResolveTooltip,
  formatProblemFixTooltip,
  formatProblemNavigatePrevTooltip,
  formatProblemNavigateNextTooltip,
  problemNavigationConfigurationAffects,
};
