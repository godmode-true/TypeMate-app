const EXTENSION_LIB_MODULE_IDS = [
  "hyphen-logic",
  "hyphen-resources",
  "text-normalize",
  "srt-parse",
  "russian-quotes",
  "keyboard-layout",
  "problem-shared",
  "repeated-word-problems",
  "duplicate-speaker-problems",
  "paragraph-punctuation-problems",
  "speaker-markup-problems",
  "speaker-label-exceptions",
  "local-text-problems",
  "sage-correction-categories",
  "sage-correction-exceptions",
  "sage-correction-filters",
  "sage-correction-targets",
  "sage-correction-service",
  "sage-correction-problems",
  "problem-keybindings",
  "transcript-highlight-ranges",
  "problem-collection",
  "problems",
  "subtitle-speaker-labels",
  "subtitle-word-timing",
  "subtitle-ghost-preview",
  "subtitle-line-context",
  "subtitle-chain-matching",
  "question-addressee",
  "subtitle-blank-line",
  "subtitle-completion",
  "subtitle-autocomplete",
  "hotstring-hints",
  "hotstring-hint-ui",
  "hotstring-expansion",
  "capitalization-text-utils",
  "capitalization-word-rules",
  "capitalization-plan-builders",
  "capitalization-correction",
  "typemate-status",
  "editor-status-bar",
  "transcript-rewards",
  "russian-word-forms",
  "russian-spelling-dictionary",
  "russian-spelling-problems",
  "russian-case-government",
  "russian-agreement",
  "wrong-layout-correction",
  "subtitle-correction-suggestions",
  "typemate-process",
  "vlc-timecode-links",
  "vlc-timecode-insertion",
  "centered-layout",
  "typemate-app-lifecycle",
  "word-export",
  "editor-event-handlers",
  "transcriber-editor-profile",
  "extension-context",
  "participant-name-completion",
  "line-start-utils",
  "capitalization-suppressions",
  "inline-completion-actions",
  "participant-names",
  "participant-names-actions",
  "participant-names-prompt",
  "extension-commands",
  "transcript-preflight",
  "transcript-view-state",
  "typemate-paths",
  "typemate-job-actions",
  "speaker-paragraph",
  "adjacent-timecodes",
  "speaker-role-expansion",
  "em-dash-correction",
  "ellipsis-correction",
  "punctuation-spacing",
  "text-char-utils",
  "hyphen-correction",
  "typing-correction-handlers",
  "line-start-actions",
  "speaker-paragraph-handlers",
  "extension-wiring",
  "extension-command-handlers",
  "extension-activate",
  "request-mailbox",
  "line-start-insert",
  "subtitle-reload",
  "typemate-status-bar",
  "problem-navigation-shared",
  "problem-review-state",
  "problem-highlight",
  "problem-document-problems",
  "problem-status-bar",
  "problem-fix-utils",
  "problem-diagnostics",
  "transcript-autocorrect-problems",
  "accepted-words",
  "spelling-replacements",
  "sage-scan-cache",
  "sage-autocorrect-feedback",
  "protected-transcript-terms",
  "quick-fix-request",
  "problem-navigation",
  "speaker-sidecars",
  "double-space-comma",
  "hotstring-catalog",
  "typing-corrections",
  "inline-completion-ipc",
  "document-decorations",
  "editor-command-request",
  "autocomplete-debug",
  "inline-completion-provider",
  "vlc-subtitle-context",
];

function camelCaseModuleId(moduleId) {
  return moduleId.replace(/-([a-z])/g, (_, char) => char.toUpperCase());
}

function loadExtensionLibModules() {
  const byId = {};
  const byCamel = {};

  for (const moduleId of EXTENSION_LIB_MODULE_IDS) {
    let loadedModule;
    try {
      loadedModule = require(`./${moduleId}`);
    } catch (error) {
      const message = error && error.message ? error.message : String(error);
      throw new Error(`TypeMate extension failed loading module "${moduleId}": ${message}`);
    }
    byId[moduleId] = loadedModule;
    byCamel[camelCaseModuleId(moduleId)] = loadedModule;
  }

  return { byId, byCamel, ids: EXTENSION_LIB_MODULE_IDS };
}

module.exports = {
  EXTENSION_LIB_MODULE_IDS,
  camelCaseModuleId,
  loadExtensionLibModules,
};
