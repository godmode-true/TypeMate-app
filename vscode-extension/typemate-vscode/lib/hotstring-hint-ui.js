const vscode = require("vscode");
const {
  HOTSTRING_HINT_MIN_PREFIX_LENGTH,
  HOTSTRING_HINT_BADGE_DEFAULT_MAX_MATCHES,
  findHotstringHintForLinePrefix,
  formatHotstringHintBadgeSegments,
  buildHotstringHintBadgeDecorationParts,
  hotstringHintBadgePartSignature,
  hotstringHintMatches,
  normalizeHotstringHintBadgeMaxMatches,
  sanitizeStatusBarText,
  truncateStatusBarText,
} = require("./hotstring-hints");
const {
  TYPEMATE_GHOST_BASE_FONT_SIZE,
  TYPEMATE_GHOST_TOTAL_MAX_CHARS,
  estimateGhostPreviewBudget,
} = require("./subtitle-ghost-preview");
const { resolveHotstringExpansionReplacement } = require("./hotstring-expansion");
const {
  capitalizationCorrectionOptions,
  createCapitalizationExceptionMap,
} = require("./capitalization-correction");
const { participantSuggestionNames } = require("./subtitle-autocomplete");
const { isRestoredWordAtBoundary } = require("./typing-corrections");
const { showCenteredHotstringPreview } = require("./editor-status-bar");

const HOTSTRING_HINT_UPDATE_DEBOUNCE_MS = 40;
const HOTSTRING_HINT_BADGE_PRIMARY_COLOR = "#f2c94c";
const HOTSTRING_HINT_BADGE_SECONDARY_COLOR = "#9aa4b2";
// Keep these exports for tests/callers, but render as true ghost text: no box, no
// padding/border that shifts the editor baseline while the caret advances.
const HOTSTRING_HINT_BADGE_FRAME_BACKGROUND = "transparent";
const HOTSTRING_HINT_BADGE_FRAME_BORDER = "none";
const HOTSTRING_HINT_BADGE_UNIT_PADDING = "0";
const HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION =
  "none; display: inline; box-sizing: border-box; padding: 0; line-height: inherit; vertical-align: baseline; letter-spacing: 0";
const HOTSTRING_HINT_BADGE_SOLO_TEXT_DECORATION = HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_INTERPUNCT_PADDING = "0";
const HOTSTRING_HINT_BADGE_ARROW_PADDING = "0";
const HOTSTRING_HINT_BADGE_SEPARATOR_TEXT_DECORATION = HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_SEGMENT_BODY_DECORATION = HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_LEAD_TEXT_DECORATION = HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_PRIMARY_FIRST_TEXT_DECORATION = HOTSTRING_HINT_BADGE_LEAD_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_PRIMARY_AFTER_LEAD_TEXT_DECORATION = HOTSTRING_HINT_BADGE_SEGMENT_BODY_DECORATION;
const HOTSTRING_HINT_BADGE_PRIMARY_LAST_TEXT_DECORATION = HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_SECONDARY_MIDDLE_TEXT_DECORATION = HOTSTRING_HINT_BADGE_SEGMENT_BODY_DECORATION;
const HOTSTRING_HINT_BADGE_SECONDARY_LAST_TEXT_DECORATION = HOTSTRING_HINT_BADGE_PRIMARY_LAST_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_TEXT_DECORATION = HOTSTRING_HINT_BADGE_SOLO_TEXT_DECORATION;
const HOTSTRING_HINT_BADGE_LEAD_MARGIN = "0 0 0 0.4ch";
const HOTSTRING_HINT_TIGHT_DISPLAY_BUDGET_CHARS = 8;
const HOTSTRING_HINT_STATUS_BAR_PRIORITY = Number.MIN_SAFE_INTEGER;
const HOTSTRING_HINT_STATUS_BAR_REPLACEMENT_MAX_LENGTH = 36;
const HOTSTRING_PREVIEW_IDLE_MS = 320;

let uiConfig = {
  clearScheduledTimer: (timer) => timer,
  documentDecorationCacheKey: () => "",
  shouldHideTypeMateAuxiliaryStatus: () => false,
  readEnabledHotstringSuggestions: () => null,
  readParticipantNames: () => [],
};

let typeMateHotstringHintBadgePartDecorationTypes = [];
let typeMateHotstringHintStatusBar = null;
let typeMateHotstringHintDecorationSignature = "";
let pendingHotstringHintUpdateTimer = null;
let hotstringPreview = null;

function configureHotstringHintUi(config = {}) {
  uiConfig = { ...uiConfig, ...config };
}

function scheduleHotstringHintUpdate() {
  if (hotstringPreview && !isCurrentHotstringPreview(hotstringPreview)) {
    clearHotstringStatusHint();
  }
  pendingHotstringHintUpdateTimer = uiConfig.clearScheduledTimer(pendingHotstringHintUpdateTimer);
  pendingHotstringHintUpdateTimer = setTimeout(() => {
    pendingHotstringHintUpdateTimer = null;
    updateHotstringHintUi();
  }, HOTSTRING_HINT_UPDATE_DEBOUNCE_MS);
}

function registerHotstringHintStatusBar(context) {
  if (typeMateHotstringHintStatusBar || !context) {
    return;
  }
  typeMateHotstringHintStatusBar = vscode.window.createStatusBarItem(
    "typemate.hotstringHint",
    vscode.StatusBarAlignment.Right,
    HOTSTRING_HINT_STATUS_BAR_PRIORITY,
  );
  typeMateHotstringHintStatusBar.name = "TypeMate · Раскрытие сокращений";
  typeMateHotstringHintStatusBar.color = new vscode.ThemeColor("charts.green");
  context.subscriptions.push(typeMateHotstringHintStatusBar);
  updateHotstringHintUi();
}

function updateHotstringHintUi() {
  if (uiConfig.shouldHideTypeMateAuxiliaryStatus()) {
    clearHotstringHintDecoration();
    clearHotstringStatusHint();
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const editorBadgeEnabled = config.get("hotstringHintEditorBadgeEnabled", false);
  const statusBarEnabled = config.get("hotstringHintStatusBarEnabled", true);
  const editor = editorBadgeEnabled || statusBarEnabled ? vscode.window.activeTextEditor : null;
  const hint = editor ? createHotstringHintForEditor(editor, uiConfig.readEnabledHotstringSuggestions()) : null;
  scheduleHotstringStatusHint(editor, hint, config);
  if (!editorBadgeEnabled) {
    clearHotstringHintDecoration();
    return;
  }
  showHotstringHintDecoration(editor, hint, config);
}

function isCurrentHotstringPreview(preview) {
  const editor = vscode.window.activeTextEditor;
  const position = editor?.selection?.active;
  return vscode.window.state?.focused && editor === preview.editor && editor.document.version === preview.version &&
    editor.selections.length === 1 && editor.selection.isEmpty &&
    position.line === preview.line && position.character === preview.character;
}

function clearHotstringStatusHint() {
  clearTimeout(hotstringPreview?.timer);
  hotstringPreview?.native?.dispose();
  hotstringPreview = null;
  updateHotstringHintStatusBar(null);
}

function scheduleHotstringStatusHint(editor, hint, config) {
  const match = hotstringHintMatches(hint)[0];
  const replacement = formatHotstringHintStatusBarText(hint);
  if (!typeMateHotstringHintStatusBar || !editor || !vscode.window.state?.focused || !match?.exact || !replacement ||
      !config.get("hotstringHintStatusBarEnabled", true) || !config.get("hotstringExpansionEnabled", true)) {
    clearHotstringStatusHint();
    return;
  }
  const original = sanitizeStatusBarText(hint.typed || match.abbr || match.normalizedAbbr);
  if (hotstringPreview && isCurrentHotstringPreview(hotstringPreview) &&
      hotstringPreview.original === original && hotstringPreview.replacement === replacement) return;
  clearHotstringStatusHint();
  const { line, character } = editor.selection.active;
  const preview = hotstringPreview = { editor, line, character, version: editor.document.version, original, replacement };
  preview.timer = setTimeout(() => {
    if (hotstringPreview !== preview || !isCurrentHotstringPreview(preview)) return;
    preview.native = showCenteredHotstringPreview(editor.document, {
      originalText: `${truncateStatusBarText(original, 28)} →`,
      correctedText: replacement,
    });
    function showInStatusBar() {
      if (hotstringPreview === preview && isCurrentHotstringPreview(preview)) updateHotstringHintStatusBar(hint, config);
    }
    if (preview.native) {
      void preview.native.shown.then((shown) => { if (!shown) showInStatusBar(); });
    } else {
      showInStatusBar();
    }
  }, HOTSTRING_PREVIEW_IDLE_MS);
}

function updateHotstringHintStatusBar(hint, config = vscode.workspace.getConfiguration("typemate")) {
  const item = typeMateHotstringHintStatusBar;
  if (!item) {
    return;
  }
  const replacement = formatHotstringHintStatusBarText(hint);
  if (!replacement || !config.get("hotstringHintStatusBarEnabled", true)) {
    item.hide();
    return;
  }

  const match = hotstringHintMatches(hint)[0];
  const expansion = sanitizeStatusBarText(match.replacement);
  const abbr = sanitizeStatusBarText(match.abbr || match.normalizedAbbr);
  item.text = `│\u202f${replacement}\u202f│`;
  item.tooltip = match.exact ? `${abbr} → ${expansion}` : `Допишите «${abbr}», чтобы раскрыть сокращение.\n${expansion}`;
  item.accessibilityInformation = { label: item.tooltip };
  item.show();
}

function formatHotstringHintStatusBarText(hint) {
  return truncateStatusBarText(
    sanitizeStatusBarText(hotstringHintMatches(hint)[0]?.replacement),
    HOTSTRING_HINT_STATUS_BAR_REPLACEMENT_MAX_LENGTH,
  );
}

function showHotstringHintDecoration(editor, hint, config) {
  if (!editor || !hint) {
    clearHotstringHintDecoration();
    return;
  }
  const position = editor.selection.active;
  const displayBudget = getHotstringHintBadgeDisplayBudget(editor, position);
  const badgeOptions = {
    maxMatches: normalizeHotstringHintBadgeMaxMatches(
      config && config.get("hotstringHintBadgeMaxMatches", HOTSTRING_HINT_BADGE_DEFAULT_MAX_MATCHES),
    ),
    displayBudget: Math.max(1, displayBudget),
  };
  const badgeSegments = formatHotstringHintBadgeSegments(hint, badgeOptions);
  const badgeParts = buildHotstringHintBadgeDecorationParts(badgeSegments);
  if (badgeParts.length === 0) {
    clearHotstringHintDecoration();
    return;
  }
  // Content-only signature: caret motion must not dispose/recreate types (that flash
  // is the jitter). Apply the new decorations first, then dispose the previous set.
  const signature = [
    uiConfig.documentDecorationCacheKey(editor.document),
    position.line,
    hotstringHintBadgePartSignature(badgeParts),
  ].join("\n");
  const range = new vscode.Range(position, position);
  if (typeMateHotstringHintDecorationSignature !== signature) {
    const previousTypes = typeMateHotstringHintBadgePartDecorationTypes;
    typeMateHotstringHintDecorationSignature = signature;
    typeMateHotstringHintBadgePartDecorationTypes = badgeParts.map((part) =>
      createHotstringHintBadgeDecorationType(part.kind, part.position, part.text),
    );
    for (const decorationType of typeMateHotstringHintBadgePartDecorationTypes) {
      editor.setDecorations(decorationType, [{ range }]);
    }
    for (const decorationType of previousTypes) {
      try {
        editor.setDecorations(decorationType, []);
      } catch {
        // Editor may already be disposed while swapping hint decorations.
      }
      decorationType.dispose();
    }
    return;
  }
  for (const decorationType of typeMateHotstringHintBadgePartDecorationTypes) {
    editor.setDecorations(decorationType, [{ range }]);
  }
}

function getHotstringHintBadgeDisplayBudget(editor, position) {
  try {
    const editorConfig = vscode.workspace.getConfiguration("editor", editor.document.uri);
    const linePrefix = editor.document.lineAt(position.line).text.slice(0, position.character);
    const budget = estimateGhostPreviewBudget({
      linePrefix,
      fontSize: editorConfig.get("fontSize", TYPEMATE_GHOST_BASE_FONT_SIZE),
      wordWrap: editorConfig.get("wordWrap", "on"),
      wordWrapColumn: editorConfig.get("wordWrapColumn", 0),
      tabSize: editor.options && editor.options.tabSize,
    });

    if (budget <= 0) {
      return HOTSTRING_HINT_TIGHT_DISPLAY_BUDGET_CHARS;
    }

    return Math.max(1, budget);
  } catch {
    return TYPEMATE_GHOST_TOTAL_MAX_CHARS;
  }
}

function createHotstringHintBadgeDecorationType(kind, position, contentText) {
  const isPrimary = kind === "primary";
  return vscode.window.createTextEditorDecorationType({
    rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
    after: {
      contentText: String(contentText || ""),
      color: isPrimary ? HOTSTRING_HINT_BADGE_PRIMARY_COLOR : HOTSTRING_HINT_BADGE_SECONDARY_COLOR,
      backgroundColor: HOTSTRING_HINT_BADGE_FRAME_BACKGROUND,
      border: HOTSTRING_HINT_BADGE_FRAME_BORDER,
      fontStyle: isPrimary ? "normal" : "italic",
      margin: hotstringHintBadgeDecorationMargin(kind, position),
      // StatusBarItem has no fontWeight; editor ghost badge can bold via CSS.
      textDecoration: isPrimary
        ? `${HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION}; font-weight: 700`
        : HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION,
    },
  });
}

function hotstringHintBadgeDecorationMargin(_kind, position) {
  if (position === "lead" || position === "solo" || position === "first") {
    return HOTSTRING_HINT_BADGE_LEAD_MARGIN;
  }
  return "0";
}

function hotstringHintBadgeDecorationStyle(_kind, _position) {
  return {
    border: HOTSTRING_HINT_BADGE_FRAME_BORDER,
    textDecoration: HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION,
  };
}

function clearHotstringHintDecoration() {
  for (const decorationType of typeMateHotstringHintBadgePartDecorationTypes) {
    decorationType.dispose();
  }
  typeMateHotstringHintBadgePartDecorationTypes = [];
  typeMateHotstringHintDecorationSignature = "";
}

function enrichHotstringHintForDisplay(hint, linePrefix, config) {
  if (!hint) {
    return null;
  }

  const typed = String(hint.typed || "");
  const prefixBeforeAbbr = linePrefix.slice(0, linePrefix.length - typed.length);
  const participantNames = uiConfig.readParticipantNames();
  const capitalizationContext = {
    capitalizationCorrectionEnabled: config.get("capitalizationCorrectionEnabled", true),
    capitalizationCorrectionOptions: capitalizationCorrectionOptions(config),
    capitalizationExceptions: createCapitalizationExceptionMap(config.get("capitalizationExceptions", [])),
    speakerNames: participantNames,
    nameCandidates: participantSuggestionNames(participantNames),
    prefixBeforeAbbr,
    typed,
  };
  const formatReplacement = (entry) =>
    resolveHotstringExpansionReplacement(
      {
        categoryId: entry.categoryId ?? hint.categoryId ?? "",
        options: entry.options ?? hint.options ?? "",
        rawReplacement: entry.rawReplacement || entry.replacement,
        replacement: entry.replacement,
      },
      capitalizationContext,
    );

  return {
    ...hint,
    replacement: formatReplacement(hint),
    matches: (hint.matches || []).map((match) => ({
      ...match,
      replacement: formatReplacement(match),
    })),
  };
}

function createHotstringHintForEditor(editor, suggestions) {
  if (!editor || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return null;
  }
  if (!["file", "untitled"].includes(editor.document.uri.scheme)) {
    return null;
  }
  const position = editor.selection.active;
  return createHotstringHintForEditorPosition(editor, position, suggestions);
}

function createHotstringHintForEditorPosition(editor, position, suggestions) {
  if (!editor || !editor.document || !position || !["file", "untitled"].includes(editor.document.uri?.scheme)) {
    return null;
  }
  const lineCount = Number(editor.document.lineCount);
  if (
    !Number.isInteger(position.line) ||
    !Number.isInteger(position.character) ||
    position.line < 0 ||
    position.character < 0 ||
    !Number.isInteger(lineCount) ||
    position.line >= lineCount
  ) {
    return null;
  }

  let lineText = "";
  try {
    lineText = String(editor.document.lineAt(position.line).text || "");
  } catch {
    return null;
  }
  if (position.character > lineText.length || isRestoredWordAtBoundary(editor.document, position)) {
    return null;
  }
  const linePrefix = lineText.slice(0, position.character);
  const lineSuffix = lineText.slice(position.character);
  const config = vscode.workspace.getConfiguration("typemate");
  return enrichHotstringHintForDisplay(
    findHotstringHintForLinePrefix(linePrefix, lineSuffix, suggestions, {
      minPrefixLength: config.get("hotstringHintMinPrefixLength", HOTSTRING_HINT_MIN_PREFIX_LENGTH),
    }),
    linePrefix,
    config,
  );
}

function disposeHotstringHintUi() {
  pendingHotstringHintUpdateTimer = uiConfig.clearScheduledTimer(pendingHotstringHintUpdateTimer);
  clearHotstringStatusHint();
  clearHotstringHintDecoration();
  typeMateHotstringHintStatusBar?.dispose();
  typeMateHotstringHintStatusBar = null;
}

module.exports = {
  HOTSTRING_HINT_UPDATE_DEBOUNCE_MS,
  HOTSTRING_HINT_BADGE_PRIMARY_COLOR,
  HOTSTRING_HINT_BADGE_SECONDARY_COLOR,
  HOTSTRING_HINT_BADGE_FRAME_BACKGROUND,
  HOTSTRING_HINT_BADGE_FRAME_BORDER,
  HOTSTRING_HINT_BADGE_UNIT_PADDING,
  HOTSTRING_HINT_BADGE_LEAD_MARGIN,
  HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_SOLO_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_INTERPUNCT_PADDING,
  HOTSTRING_HINT_BADGE_ARROW_PADDING,
  HOTSTRING_HINT_BADGE_SEPARATOR_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_SEGMENT_BODY_DECORATION,
  HOTSTRING_HINT_BADGE_LEAD_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_PRIMARY_FIRST_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_PRIMARY_AFTER_LEAD_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_PRIMARY_LAST_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_SECONDARY_MIDDLE_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_SECONDARY_LAST_TEXT_DECORATION,
  HOTSTRING_HINT_BADGE_TEXT_DECORATION,
  HOTSTRING_HINT_STATUS_BAR_PRIORITY,
  configureHotstringHintUi,
  registerHotstringHintStatusBar,
  disposeHotstringHintUi,
  scheduleHotstringHintUpdate,
  updateHotstringHintUi,
  updateHotstringHintStatusBar,
  formatHotstringHintStatusBarText,
  clearHotstringHintDecoration,
  createHotstringHintForEditor,
  createHotstringHintForEditorPosition,
  createHotstringHintBadgeDecorationType,
};
