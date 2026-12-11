const vscode = require("vscode");
const { normalizeSubtitleSuggestionSpacing } = require("./punctuation-spacing");
const {
  getInlineCompletionTriggerKind,
  buildSpeakerLabels,
  createSpeakerLabelMatcher,
  withSubtitleGhostPreview,
  withGhostPreview,
  createSubtitleCompletion,
  createBlankLineSubtitleCompletion,
  limitSubtitleCompletionToSingleWord,
  limitBlankLineInlineCompletion,
  normalizeMinPrefixLength,
  findTimedContentWordIndex,
} = require("./subtitle-autocomplete");
const {
  prepareSubtitleLinePrefix, getTypedSubtitleContext, getPreviousTranscriptLineWords, findFirstContentWordIndexForSpeaker,
} = require("./subtitle-line-context");
const { INLINE_COMPLETION_WORD_SOURCE, INLINE_WORD_AT_CARET, normalizeCompletionText, normalizeWord } = require("./text-normalize");
const { SPEAKER_ROLE_LINE_START_TRIGGERS } = require("./speaker-role-expansion");
const { PARTICIPANT_KEYS } = require("./participant-names");
const { publishInlineCompletionSignal, clearInlineCompletionSignal } = require("./inline-completion-ipc");
const { logAutocompleteDebug, disposeAutocompleteDebug } = require("./autocomplete-debug");
const { createSubtitleTypoCorrectionPlan, completeSubtitleWordAfterDifferentPrefix } = require("./subtitle-correction-suggestions");
const { readAcceptedWordKeySet } = require("./accepted-words");
const { correctGeographicNameCapitalization } = require("./capitalization-word-rules");
const { getSubtitleWordsAtAcceptedWord, findUniqueAcceptedSubtitleWord } = require("./subtitle-word-timing");
const { isHotstringAbbreviation } = require("./hotstring-catalog");
const { hasLoadedRussianSpellingWord } = require("./russian-spelling-dictionary");

const INLINE_COMPLETION_CONTEXT_CACHE_MS = 10000;
const INLINE_COMPLETION_PREFETCH_INTERVAL_MS = 350;
const INLINE_COMPLETION_PREFETCH_PAUSED_MS = 750;
const INLINE_COMPLETION_PREFETCH_UNAVAILABLE_MS = 1500;
const INLINE_COMPLETION_PREFETCH_UNFOCUSED_MS = 2500;
const INLINE_COMPLETION_TRIGGER_DEBOUNCE_MS = 80;
const INLINE_COMPLETION_TRIGGER_MIN_INTERVAL_MS = 150;
const INLINE_COMPLETION_WORDS = new RegExp(INLINE_COMPLETION_WORD_SOURCE, "gu");
const FIRST_OFFERED_WORD = new RegExp(INLINE_COMPLETION_WORD_SOURCE, "u");

let providerConfig = {
  clearScheduledTimer: (timer, clearFunction = clearTimeout) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  readParticipantNames: () => [],
  createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
  speakerLabelFromJobSidecars: () => "",
  readEnabledHotstringAbbreviations: () => new Set(),
  readEnabledHotstringTitleWords: () => new Set(),
  getCurrentSubtitleContextForAutocomplete: async () => ({ words: [], job: null, currentTime: -1 }),
  getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], job: null, currentTime: -1 }),
  peekCachedVlcStatus: () => null,
  rememberSubtitleCorrectionOffer: () => {},
  clearSubtitleCorrectionOffer: () => {},
};

let inlineCompletionPrefetchTimer = null;
let pendingInlineCompletionPrefetchPromise = null;
let inlineCompletionPrefetchQueued = false;
let inlineCompletionPrefetchQueuedForceRefresh = false;
let inlineCompletionTriggerTimer = null;
let cachedInlineSubtitleContext = null;
let stableInlineSubtitleCompletion = null;
let visibleInlineCompletion = null;
// Exact text last presented to the editor as an InlineCompletionItem. Tab inserts only this.
let tabArmedInlineCompletion = null;
let latestInlineSubtitleObservation = null;
let pausedSubtitleChain = null;
let lastInlineCompletionContextSignature = "";
let lastInlineCompletionCueSignature = "";
let lastInlineCompletionTriggerAt = 0;
// After the user diverges from a hanging next-word ghost mid-word, stay silent until
// they finish that token (space / punctuation / quotes / brackets).
let suppressInlineCompletionUntilWordBoundary = false;
let ghostSuggestionRefreshBlock = false;
let typeMateInlineCompletionProviderDisposable = null;
let inlineCompletionCommandDisposables = [];
let inlineSubtitleContextGeneration = 0;

function blockTypeMateGhostSuggestionRefresh() {
  ghostSuggestionRefreshBlock = true;
}

function unblockTypeMateGhostSuggestionRefresh() {
  ghostSuggestionRefreshBlock = false;
}

function configureInlineCompletionProvider(config = {}) {
  providerConfig = { ...providerConfig, ...config };
}

function disposeInlineCompletionProvider() {
  inlineCompletionPrefetchTimer = providerConfig.clearScheduledTimer(inlineCompletionPrefetchTimer, clearInterval);
  inlineCompletionTriggerTimer = providerConfig.clearScheduledTimer(inlineCompletionTriggerTimer);
  pendingInlineCompletionPrefetchPromise = null;
  inlineCompletionPrefetchQueued = false;
  inlineCompletionPrefetchQueuedForceRefresh = false;
  if (typeMateInlineCompletionProviderDisposable) {
    typeMateInlineCompletionProviderDisposable.dispose();
    typeMateInlineCompletionProviderDisposable = null;
  }
  for (const command of inlineCompletionCommandDisposables) command.dispose();
  inlineCompletionCommandDisposables = [];
  clearInlineSubtitleContext();
  clearTypeMateGhostSuggestion();
  disposeAutocompleteDebug();
}

function clearInlineSubtitleContext() {
  pausedSubtitleChain = null;
  inlineSubtitleContextGeneration += 1;
  clearInlineCompletionCaches({ clearObservation: true, hideSuggestion: true });
}

function clearInlineCompletionCaches(options = {}) {
  providerConfig.clearSubtitleCorrectionOffer();
  const hadCompletionState = !!(
    cachedInlineSubtitleContext ||
    stableInlineSubtitleCompletion ||
    visibleInlineCompletion ||
    lastInlineCompletionContextSignature ||
    lastInlineCompletionCueSignature
  );
  cachedInlineSubtitleContext = null;
  stableInlineSubtitleCompletion = null;
  visibleInlineCompletion = null;
  setTabArmedInlineCompletion(null);
  lastInlineCompletionContextSignature = "";
  lastInlineCompletionCueSignature = "";
  if (options.clearSuppression !== false) {
    suppressInlineCompletionUntilWordBoundary = false;
  }
  if (options.clearObservation !== false) {
    latestInlineSubtitleObservation = null;
  }
  if (hadCompletionState) {
    clearInlineCompletionSignal();
    clearTypeMateGhostSuggestion();
    if (options.hideSuggestion) {
      hideStaleInlineSuggestion();
    }
  }
  return hadCompletionState;
}

function clearVisibleInlineCompletion(options = {}) {
  const hideSuggestion = options.hideSuggestion !== false;
  const hadVisible = !!(visibleInlineCompletion || tabArmedInlineCompletion);
  const previousInsert = visibleInlineCompletion
    ? String(visibleInlineCompletion.insertText || "")
    : tabArmedInlineCompletion
      ? String(tabArmedInlineCompletion.insertText || "")
      : "";
  visibleInlineCompletion = null;
  setTabArmedInlineCompletion(null);
  clearTypeMateGhostSuggestion();
  // Clearing memory without dismissing the native Inline Suggest leaves a painted
  // ghost that Tab can no longer accept — the classic "shown ≠ inserted" failure.
  if (hideSuggestion && hadVisible) {
    hideStaleInlineSuggestion();
  }
  if (hadVisible) {
    logAutocompleteDebug("clearVisible", { hideSuggestion, previousInsert });
  }
}

function setTabArmedInlineCompletion(offer) {
  const wasArmed = Boolean(tabArmedInlineCompletion);
  tabArmedInlineCompletion = offer;
  if (wasArmed !== Boolean(offer)) {
    const update = vscode.commands?.executeCommand?.("setContext", "typemate.inlineSuggestionPresented", Boolean(offer));
    void update?.then?.(undefined, (error) => console.warn("TypeMate: unable to update inline suggestion context", error));
  }
}

function keepInlineSuggestion() {
  const editor = vscode.window.activeTextEditor;
  if (editor?.selection?.isEmpty && editor.selections?.length === 1 &&
      getTabArmedInlineCompletionIfValid(editor.document, editor.selection.active)) {
    return;
  }
  return vscode.commands.executeCommand("editor.action.inlineSuggest.hide");
}

function armTabInlineCompletion(document, position, linePrefix, completion) {
  if (!completion || !completion.insertText || !document || !position) {
    setTabArmedInlineCompletion(null);
    return;
  }
  const current = currentInlineWord(linePrefix);
  const completionText =
    completion.completionText ||
    (current.word ? `${current.word}${completion.insertText}` : String(completion.insertText));
  setTabArmedInlineCompletion({
    documentKey: documentInlineCompletionCacheKey(document),
    line: position.line,
    character: position.character,
    linePrefix: String(linePrefix || ""),
    wordStart: current.start,
    lineBeforeWord: current.before,
    insertText: String(completion.insertText),
    prefix: completion.prefix || current.word || "",
    completionText: String(completionText),
    ghostPrimaryText: completion.ghost
      ? String(completion.ghost.primaryText || completion.insertText)
      : String(completion.insertText),
    ghostSecondaryText: completion.ghost ? String(completion.ghost.secondaryText || "") : "",
    subtitleSourceKey: String(completion.subtitleSourceKey || ""),
    subtitleCueSignature: String(completion.subtitleCueSignature || ""),
    subtitleContextSignature: String(completion.subtitleContextSignature || ""),
    subtitleObservationRevision: Number(completion.subtitleObservationRevision) || 0,
    cachedAt: Date.now(),
  });
}

function tabArmedInlineCompletionSnapshot(armed, insertText, prefix) {
  const nextInsert = String(insertText || "");
  return {
    insertText: nextInsert,
    prefix: String(prefix || ""),
    completionText: String(armed.completionText || ""),
    ghost: {
      // Keep ghost metadata aligned with the Tab insert text after rebases/peeks.
      primaryText: nextInsert || String(armed.ghostPrimaryText || armed.insertText || ""),
      secondaryText: String(armed.ghostSecondaryText || ""),
    },
    subtitleSourceKey: armed.subtitleSourceKey,
    subtitleCueSignature: armed.subtitleCueSignature,
    subtitleContextSignature: armed.subtitleContextSignature,
    subtitleObservationRevision: armed.subtitleObservationRevision,
  };
}

function getTabArmedInlineCompletionIfValid(document, position) {
  const armed = tabArmedInlineCompletion;
  if (!armed || !document || !position) {
    return null;
  }
  if (armed.documentKey !== documentInlineCompletionCacheKey(document)) {
    return null;
  }

  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  if (isPendingLineStartLabel(linePrefix)) {
    return null;
  }
  const speakerNames = readInlineParticipantNames();
  if (armed.line !== position.line) {
    // Reanchor the same presented word onto the new line — never substitute stable/peek text.
    if (
      !armed.prefix &&
      isInlineWordBoundaryPrefix(armed.linePrefix) &&
      hangingMatchesLiveCue(armed) &&
      (isStructuralOnlyInlinePrefix(linePrefix, speakerNames) ||
        isLineStartLabelExpansionTriggerPrefix(linePrefix)) &&
      isInlineWordBoundaryPrefix(linePrefix)
    ) {
      reanchorHangingNextWordState(armed, document, position, linePrefix);
      return tabArmedInlineCompletionSnapshot(armed, armed.insertText, "");
    }
    return null;
  }

  if (position.character === armed.character && linePrefix === armed.linePrefix) {
    armed.cachedAt = Date.now();
    return tabArmedInlineCompletionSnapshot(armed, armed.insertText, armed.prefix);
  }

  if (
    !armed.prefix &&
    isInlineWordBoundaryPrefix(armed.linePrefix) &&
    isStructuralOnlyInlinePrefix(linePrefix, speakerNames) &&
    isInlineWordBoundaryPrefix(linePrefix)
  ) {
    reanchorHangingNextWordState(armed, document, position, linePrefix);
    return tabArmedInlineCompletionSnapshot(armed, armed.insertText, "");
  }

  if (
    !armed.prefix &&
    isInlineWordBoundaryPrefix(armed.linePrefix) &&
    isLineStartLabelExpansionTriggerPrefix(linePrefix)
  ) {
    return tabArmedInlineCompletionSnapshot(armed, armed.insertText, "");
  }

  // Only shrink the same armed offer while the user types into it — never swap words.
  if (position.character > armed.character && linePrefix.startsWith(armed.linePrefix)) {
    const appendedText = linePrefix.slice(armed.linePrefix.length);
    if (
      appendedText &&
      position.character === armed.character + appendedText.length &&
      completionsStartWithSameText(armed.insertText, appendedText)
    ) {
      const insertText = remainderAfterMatchingPrefix(armed.insertText, appendedText);
      if (!insertText) {
        return null;
      }
      const rebasedWord = currentInlineWord(linePrefix);
      return tabArmedInlineCompletionSnapshot(armed, insertText, rebasedWord.word || armed.prefix);
    }
  }

  if (armed.completionText && Number.isInteger(armed.wordStart)) {
    const current = currentInlineWord(linePrefix);
    if (
      current.word &&
      current.start === armed.wordStart &&
      current.before === armed.lineBeforeWord &&
      completionsStartWithSameText(armed.completionText, current.word)
    ) {
      const insertText = remainderAfterMatchingPrefix(armed.completionText, current.word);
      if (!insertText) {
        return null;
      }
      return tabArmedInlineCompletionSnapshot(armed, insertText, current.word);
    }
  }

  return null;
}

function isInlineWordBoundaryPrefix(linePrefix) {
  return !currentInlineWord(linePrefix).word;
}

function readInlineParticipantNames() {
  return typeof providerConfig.readParticipantNames === "function" ? providerConfig.readParticipantNames() : [];
}

function isStructuralOnlyInlinePrefix(linePrefix, speakerNames = readInlineParticipantNames()) {
  const prefix = String(linePrefix || "");
  if (prefix.trim() === "") {
    return true;
  }
  const prepared = prepareSubtitleLinePrefix(prefix, speakerNames);
  return prepared.afterSpeakerLabel && prepared.textPrefix.trim() === "";
}

function isLineStartLabelExpansionTriggerPrefix(linePrefix) {
  const chars = Array.from(String(linePrefix || "").trimStart());
  if (chars.length !== 1) {
    return false;
  }
  const trigger = chars[0];
  // М/Р/И roles, or 1-9/0/-/= participant name hotkeys.
  return SPEAKER_ROLE_LINE_START_TRIGGERS.has(trigger) || PARTICIPANT_KEYS.includes(trigger);
}

function isPendingLineStartLabel(linePrefix, config = vscode.workspace?.getConfiguration("typemate")) {
  const prefix = String(linePrefix || "").trimStart();
  if (prefix === "") {
    return true;
  }
  if (prefix.length !== 1) {
    return false;
  }
  return (config?.get("expandSpeakerRolesOnBlankLine", true) !== false && SPEAKER_ROLE_LINE_START_TRIGGERS.has(prefix))
    || (config?.get("expandParticipantDigitsOnBlankLine", true) !== false && PARTICIPANT_KEYS.includes(prefix));
}

function isHangingNextWordVisibleState(state) {
  return !!(state && state.insertText && !state.typedWord && isInlineWordBoundaryPrefix(state.linePrefix));
}

function liveCueSignatureForHangGuard() {
  const hot =
    typeof providerConfig.getCurrentSubtitleContextFromCachedVlcStatus === "function"
      ? providerConfig.getCurrentSubtitleContextFromCachedVlcStatus()
      : null;
  return (
    subtitleCueSignature(hot) ||
    subtitleCueSignature(cachedInlineSubtitleContext) ||
    lastInlineCompletionCueSignature ||
    ""
  );
}

function hangingMatchesLiveCue(hang) {
  const hangCue = String((hang && hang.subtitleCueSignature) || "");
  const liveCue = liveCueSignatureForHangGuard();
  // A known live cue must not be overridden by an untagged/stale hang ("С..." vs "Давайте").
  if (liveCue && !hangCue) {
    return false;
  }
  if (!hangCue || !liveCue) {
    // Keep an untagged hang only while VLC has no authoritative cue yet.
    return !liveCue;
  }
  return hangCue === liveCue;
}

function hasCarriableHangingNextWord(document) {
  const documentKey = documentInlineCompletionCacheKey(document);
  if (
    stableInlineSubtitleCompletion &&
    stableInlineSubtitleCompletion.kind === "nextWord" &&
    stableInlineSubtitleCompletion.documentKey === documentKey &&
    String(stableInlineSubtitleCompletion.insertText || stableInlineSubtitleCompletion.completionText || "") &&
    hangingMatchesLiveCue(stableInlineSubtitleCompletion)
  ) {
    return true;
  }
  if (
    isHangingNextWordVisibleState(visibleInlineCompletion) &&
    visibleInlineCompletion.documentKey === documentKey &&
    hangingMatchesLiveCue(visibleInlineCompletion)
  ) {
    return true;
  }
  return !!(
    tabArmedInlineCompletion &&
    tabArmedInlineCompletion.documentKey === documentKey &&
    !tabArmedInlineCompletion.prefix &&
    isInlineWordBoundaryPrefix(tabArmedInlineCompletion.linePrefix) &&
    String(tabArmedInlineCompletion.insertText || tabArmedInlineCompletion.completionText || "") &&
    hangingMatchesLiveCue(tabArmedInlineCompletion)
  );
}

function peekCarriableHangingNextWordCompletion(document) {
  if (!hasCarriableHangingNextWord(document)) {
    return null;
  }
  const documentKey = documentInlineCompletionCacheKey(document);
  if (
    stableInlineSubtitleCompletion &&
    stableInlineSubtitleCompletion.kind === "nextWord" &&
    stableInlineSubtitleCompletion.documentKey === documentKey &&
    completionMatchesLatestSubtitleObservation(stableInlineSubtitleCompletion) &&
    hangingMatchesLiveCue(stableInlineSubtitleCompletion)
  ) {
    const completion = hangingNextWordCompletionFromState(stableInlineSubtitleCompletion);
    if (completion && completion.insertText) {
      return completion;
    }
  }
  if (
    visibleInlineCompletion &&
    isHangingNextWordVisibleState(visibleInlineCompletion) &&
    visibleInlineCompletion.documentKey === documentKey &&
    completionMatchesLatestSubtitleObservation(visibleInlineCompletion) &&
    hangingMatchesLiveCue(visibleInlineCompletion)
  ) {
    return hangingNextWordCompletionFromState(visibleInlineCompletion);
  }
  if (
    tabArmedInlineCompletion &&
    tabArmedInlineCompletion.documentKey === documentKey &&
    !tabArmedInlineCompletion.prefix &&
    isInlineWordBoundaryPrefix(tabArmedInlineCompletion.linePrefix) &&
    completionMatchesLatestSubtitleObservation(tabArmedInlineCompletion) &&
    hangingMatchesLiveCue(tabArmedInlineCompletion)
  ) {
    return hangingNextWordCompletionFromState(tabArmedInlineCompletion);
  }
  return null;
}

function syncHangingNextWordStatesToPrefix(document, position, linePrefix, insertText, sourceState) {
  const text = String(insertText || "");
  if (!text) {
    return;
  }
  const documentKey = documentInlineCompletionCacheKey(document);
  if (stableInlineSubtitleCompletion && stableInlineSubtitleCompletion.documentKey === documentKey) {
    reanchorHangingNextWordState(stableInlineSubtitleCompletion, document, position, linePrefix);
    stableInlineSubtitleCompletion.kind = "nextWord";
    stableInlineSubtitleCompletion.insertText = text;
    stableInlineSubtitleCompletion.completionText = text;
    stableInlineSubtitleCompletion.prefix = "";
    if (sourceState) {
      stableInlineSubtitleCompletion.ghostSecondaryText = String(
        sourceState.ghostSecondaryText || stableInlineSubtitleCompletion.ghostSecondaryText || "",
      );
    }
  }
  if (visibleInlineCompletion && visibleInlineCompletion.documentKey === documentKey) {
    reanchorHangingNextWordState(visibleInlineCompletion, document, position, linePrefix);
    visibleInlineCompletion.insertText = text;
    visibleInlineCompletion.completionText = text;
    visibleInlineCompletion.prefix = "";
    visibleInlineCompletion.typedWord = "";
    visibleInlineCompletion.ghostPrimaryText = text;
    if (sourceState) {
      visibleInlineCompletion.ghostSecondaryText = String(
        sourceState.ghostSecondaryText || visibleInlineCompletion.ghostSecondaryText || "",
      );
    }
  }
  if (tabArmedInlineCompletion && tabArmedInlineCompletion.documentKey === documentKey) {
    reanchorHangingNextWordState(tabArmedInlineCompletion, document, position, linePrefix);
    tabArmedInlineCompletion.insertText = text;
    tabArmedInlineCompletion.completionText = text;
    tabArmedInlineCompletion.prefix = "";
    tabArmedInlineCompletion.ghostPrimaryText = text;
    if (sourceState) {
      tabArmedInlineCompletion.ghostSecondaryText = String(
        sourceState.ghostSecondaryText || tabArmedInlineCompletion.ghostSecondaryText || "",
      );
    }
  }
}

function hangingNextWordCompletionFromState(state) {
  if (!state || !state.insertText) {
    return null;
  }
  return tagInlineCompletionMetadata(
    {
      insertText: String(state.insertText || state.completionText || ""),
      prefix: "",
      completionText: String(state.completionText || state.insertText || ""),
      ghost: {
        primaryText: String(state.ghostPrimaryText || state.insertText || state.completionText || ""),
        secondaryText: String(state.ghostSecondaryText || ""),
      },
    },
    {
      subtitleSourceKey: state.subtitleSourceKey,
      subtitleCueSignature: state.subtitleCueSignature,
      subtitleContextSignature: state.subtitleContextSignature,
      subtitleObservationRevision: state.subtitleObservationRevision,
    },
  );
}

function reanchorHangingNextWordState(state, document, position, linePrefix) {
  const current = currentInlineWord(linePrefix);
  state.line = position.line;
  state.character = position.character;
  state.linePrefix = String(linePrefix || "");
  state.wordStart = current.start;
  state.lineBeforeWord = current.before;
  if (Object.prototype.hasOwnProperty.call(state, "typedWord")) {
    state.typedWord = current.word;
  }
  if (typeof document.version === "number") {
    state.documentVersion = document.version;
  }
  state.cachedAt = Date.now();
}

function tryReanchorHangingNextWordCompletion(document, position, linePrefix, speakerNames = readInlineParticipantNames()) {
  if (!document || !position || !isInlineWordBoundaryPrefix(linePrefix)) {
    return null;
  }
  if (!isStructuralOnlyInlinePrefix(linePrefix, speakerNames)) {
    return null;
  }
  const documentKey = documentInlineCompletionCacheKey(document);

  if (
    stableInlineSubtitleCompletion &&
    stableInlineSubtitleCompletion.kind === "nextWord" &&
    stableInlineSubtitleCompletion.documentKey === documentKey &&
    completionMatchesLatestSubtitleObservation(stableInlineSubtitleCompletion) &&
    hangingMatchesLiveCue(stableInlineSubtitleCompletion)
  ) {
    const insertText = String(
      stableInlineSubtitleCompletion.insertText || stableInlineSubtitleCompletion.completionText || "",
    );
    if (insertText) {
      syncHangingNextWordStatesToPrefix(
        document,
        position,
        linePrefix,
        insertText,
        stableInlineSubtitleCompletion,
      );
      return hangingNextWordCompletionFromState(stableInlineSubtitleCompletion);
    }
  }

  if (
    visibleInlineCompletion &&
    isHangingNextWordVisibleState(visibleInlineCompletion) &&
    visibleInlineCompletion.documentKey === documentKey &&
    completionMatchesLatestSubtitleObservation(visibleInlineCompletion) &&
    hangingMatchesLiveCue(visibleInlineCompletion)
  ) {
    const insertText = String(visibleInlineCompletion.insertText || "");
    syncHangingNextWordStatesToPrefix(document, position, linePrefix, insertText, visibleInlineCompletion);
    return hangingNextWordCompletionFromState(visibleInlineCompletion);
  }

  if (
    tabArmedInlineCompletion &&
    tabArmedInlineCompletion.documentKey === documentKey &&
    !tabArmedInlineCompletion.prefix &&
    isInlineWordBoundaryPrefix(tabArmedInlineCompletion.linePrefix) &&
    completionMatchesLatestSubtitleObservation(tabArmedInlineCompletion) &&
    hangingMatchesLiveCue(tabArmedInlineCompletion)
  ) {
    const insertText = String(tabArmedInlineCompletion.insertText || tabArmedInlineCompletion.completionText || "");
    if (insertText) {
      syncHangingNextWordStatesToPrefix(document, position, linePrefix, insertText, tabArmedInlineCompletion);
      return hangingNextWordCompletionFromState(tabArmedInlineCompletion);
    }
  }

  return null;
}

function isCaretAtDocumentEnd(document, position) {
  if (!document || !position || typeof document.lineCount !== "number" || document.lineCount <= 0) {
    return false;
  }
  const lastLine = document.lineCount - 1;
  if (position.line !== lastLine) {
    return false;
  }
  const lineText = document.lineAt(lastLine).text;
  return position.character >= lineText.length;
}

function shouldKeepTrailingBoundaryGhost(document, position, linePrefix) {
  return (
    isCaretAtDocumentEnd(document, position) &&
    /\s$/u.test(String(linePrefix || "")) &&
    !suppressInlineCompletionUntilWordBoundary
  );
}

function clearInlineCompletionSuppressionIfAtBoundary(linePrefix) {
  if (suppressInlineCompletionUntilWordBoundary && isInlineWordBoundaryPrefix(linePrefix)) {
    suppressInlineCompletionUntilWordBoundary = false;
  }
}

function nextInlineCompletionPrefetchDelayMs() {
  if (vscode.window?.state?.focused === false) {
    return INLINE_COMPLETION_PREFETCH_UNFOCUSED_MS;
  }
  const status =
    typeof providerConfig.peekCachedVlcStatus === "function" ? providerConfig.peekCachedVlcStatus() : null;
  if (!status || status.available === false) {
    return INLINE_COMPLETION_PREFETCH_UNAVAILABLE_MS;
  }
  const state = String(status.state || "").toLowerCase();
  if (state === "paused" || state === "stopped") {
    return INLINE_COMPLETION_PREFETCH_PAUSED_MS;
  }
  return INLINE_COMPLETION_PREFETCH_INTERVAL_MS;
}

function scheduleNextInlineCompletionPrefetch() {
  inlineCompletionPrefetchTimer = providerConfig.clearScheduledTimer(inlineCompletionPrefetchTimer);
  const delayMs = nextInlineCompletionPrefetchDelayMs();
  inlineCompletionPrefetchTimer = setTimeout(() => {
    inlineCompletionPrefetchTimer = null;
    Promise.resolve(updateInlineCompletionPrefetch())
      .catch(() => {})
      .finally(() => {
        scheduleNextInlineCompletionPrefetch();
      });
  }, delayMs);
}

function startInlineCompletionPrefetch(context) {
  updateInlineCompletionPrefetch();
  scheduleNextInlineCompletionPrefetch();
  context.subscriptions.push({
    dispose: () => {
      inlineCompletionPrefetchTimer = providerConfig.clearScheduledTimer(inlineCompletionPrefetchTimer);
    },
  });
}

function updateInlineCompletionPrefetch(options = {}) {
  const forceRefresh = !!options.forceRefresh;
  if (pendingInlineCompletionPrefetchPromise) {
    inlineCompletionPrefetchQueued = true;
    inlineCompletionPrefetchQueuedForceRefresh ||= forceRefresh;
    return pendingInlineCompletionPrefetchPromise;
  }
  if (vscode.window?.state?.focused === false) {
    return;
  }
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.uri.scheme !== "file") {
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("inlineAutocompleteEnabled", true)) {
    return;
  }
  inlineCompletionPrefetchQueued = false;
  inlineCompletionPrefetchQueuedForceRefresh = false;
  const contextGeneration = inlineSubtitleContextGeneration;
  pendingInlineCompletionPrefetchPromise = (async () => {
    const subtitleContext = await providerConfig.getCurrentSubtitleContextForAutocomplete(config, null, {
      forceRefresh,
    });
    if (inlineSubtitleContextGeneration === contextGeneration && vscode.window.activeTextEditor === editor) {
      const previousSignature = lastInlineCompletionContextSignature;
      const observation = observeInlineSubtitleContext(editor.document, subtitleContext);
      if (observation.changed && lastInlineCompletionContextSignature !== previousSignature) {
        // Mid-word sticky owns the cursor until the user diverges or accepts.
        // After-space hanging offers stay visible; trigger only to seamlessly swap text.
        const stickyMidWord = !!stableInlineSubtitleCompletion && stableInlineSubtitleCompletion.kind === "prefix";
        if (!stickyMidWord) {
          refreshHangingBoundaryOfferInPlace(editor);
          scheduleInlineCompletionTrigger(editor.document);
        }
      }
    }
  })()
    .catch(() => {
      invalidateInlineSubtitleObservationAfterError(editor.document, contextGeneration);
    })
    .finally(() => {
      pendingInlineCompletionPrefetchPromise = null;
      if (inlineCompletionPrefetchQueued) {
        const queuedForceRefresh = inlineCompletionPrefetchQueuedForceRefresh;
        inlineCompletionPrefetchQueued = false;
        inlineCompletionPrefetchQueuedForceRefresh = false;
        updateInlineCompletionPrefetch({ forceRefresh: queuedForceRefresh });
      }
    });
  return pendingInlineCompletionPrefetchPromise;
}

function scheduleInlineCompletionTrigger(document = null, options = {}) {
  if (!vscode.commands || typeof vscode.commands.executeCommand !== "function") {
    return;
  }

  const editor = vscode.window.activeTextEditor;
  const snapshot = inlineEditorTextSnapshot(editor, document);
  if (!snapshot || !shouldTriggerInlineCompletionForEditor(editor, document, snapshot)) {
    inlineCompletionTriggerTimer = providerConfig.clearScheduledTimer(inlineCompletionTriggerTimer);
    return;
  }

  inlineCompletionTriggerTimer = providerConfig.clearScheduledTimer(inlineCompletionTriggerTimer);
  const elapsed = Date.now() - lastInlineCompletionTriggerAt;
  const linePrefix = snapshot.linePrefix;
  // Mid-word with a cached ghost: debounce instead of delay 0 so rapid letters
  // coalesce into one VS Code inlineSuggest.trigger / provide cycle.
  const midWord = !isInlineWordBoundaryPrefix(linePrefix);
  const hasCachedGhost = !!visibleInlineCompletion || !!stableInlineSubtitleCompletion;
  const midWordWithCachedGhost = midWord && hasCachedGhost;
  const wantsImmediate =
    !!options.immediate ||
    (!midWordWithCachedGhost && hasCachedGhost) ||
    /\s$/u.test(linePrefix);
  const delayMs = wantsImmediate
    ? 0
    : Math.max(INLINE_COMPLETION_TRIGGER_DEBOUNCE_MS, INLINE_COMPLETION_TRIGGER_MIN_INTERVAL_MS - elapsed);
  inlineCompletionTriggerTimer = setTimeout(() => {
    inlineCompletionTriggerTimer = null;
    try {
      triggerInlineCompletionForDocument(document);
    } catch {
      // The document or caret can change between scheduling and this callback.
      // A stale trigger is disposable; it must never escape into Extension Host.
    }
  }, delayMs);
}

function inlineEditorTextSnapshot(editor, document = null) {
  if (!editor || !editor.document || editor.document.uri?.scheme !== "file") {
    return null;
  }
  if (document && editor.document !== document) {
    return null;
  }
  const selection = editor.selection;
  const position = selection && selection.active;
  const lineCount = Number(editor.document.lineCount);
  if (
    !position ||
    !Number.isInteger(position.line) ||
    !Number.isInteger(position.character) ||
    position.line < 0 ||
    position.character < 0 ||
    !Number.isInteger(lineCount) ||
    position.line >= lineCount
  ) {
    return null;
  }

  try {
    const lineText = String(editor.document.lineAt(position.line).text || "");
    if (position.character > lineText.length) {
      return null;
    }
    return {
      position,
      lineText,
      linePrefix: lineText.slice(0, position.character),
      lineSuffix: lineText.slice(position.character),
    };
  } catch {
    return null;
  }
}

function shouldTriggerInlineCompletionForEditor(editor, document = null, textSnapshot = null) {
  const snapshot = textSnapshot || inlineEditorTextSnapshot(editor, document);
  if (!snapshot) {
    return false;
  }
  if (vscode.window?.state?.focused === false) {
    return false;
  }
  // Automatic triggers must leave a manually scrolled viewport alone.
  if (Array.isArray(editor.visibleRanges) &&
      !editor.visibleRanges.some((range) => range.contains(snapshot.position))) {
    return false;
  }
  if (
    !editor.selection ||
    (Array.isArray(editor.selections) && editor.selections.length !== 1) ||
    !editor.selection.isEmpty
  ) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("inlineAutocompleteEnabled", true)) {
    return false;
  }

  const participantNames = providerConfig.readParticipantNames();
  const { linePrefix, lineSuffix } = snapshot;
  if (isPendingLineStartLabel(linePrefix, config)) {
    return false;
  }
  const triggerKind = getInlineCompletionTriggerKind(linePrefix, participantNames, lineSuffix);
  if (triggerKind === "none") {
    return false;
  }

  return hasImmediateTypeMateInlineCompletion(editor.document, snapshot.position, config, participantNames);
}

function triggerInlineCompletionForDocument(document = null) {
  const editor = vscode.window.activeTextEditor;
  if (!shouldTriggerInlineCompletionForEditor(editor, document)) {
    return;
  }

  lastInlineCompletionTriggerAt = Date.now();
  try {
    const result = vscode.commands.executeCommand("editor.action.inlineSuggest.trigger");
    if (result && typeof result.catch === "function") {
      result.catch(() => {});
    }
  } catch {
    // Some VS Code builds or test doubles may not expose the inline suggest command.
  }
}

function shouldTriggerTypeMateInlineCompletion(linePrefix, speakerNames) {
  return getInlineCompletionTriggerKind(linePrefix, speakerNames) === "text";
}

function hasImmediateTypeMateInlineCompletion(document, position, config, participantNames) {
  try {
    const lineText = document.lineAt(position.line).text;
    const linePrefix = lineText.slice(0, position.character);
    // Cheap gate for mid-word: memory-only rebase, no state/SRT disk.
    if (!isInlineWordBoundaryPrefix(linePrefix)) {
      const visible = getVisibleInlineCompletionIfValid(document, position);
      if (visible && visible.insertText) {
        return true;
      }
      const stable = stableSubtitleCompletionForPrefix(document, position, linePrefix);
      if (stable && stable.insertText) {
        return true;
      }
    }
    return !!createPreferredTypeMateCompletionSync(document, position, config, participantNames).completion.insertText;
  } catch {
    return false;
  }
}

function registerTypeMateInlineCompletionProvider(context) {
  if (typeMateInlineCompletionProviderDisposable) {
    return typeMateInlineCompletionProviderDisposable;
  }
  if (!vscode.languages || typeof vscode.languages.registerInlineCompletionItemProvider !== "function") {
    return null;
  }
  typeMateInlineCompletionProviderDisposable = vscode.languages.registerInlineCompletionItemProvider(
    { scheme: "file" },
    { provideInlineCompletionItems: provideSubtitleInlineCompletionItems },
  );
  if (typeof vscode.commands?.registerCommand === "function") {
    inlineCompletionCommandDisposables = [
      vscode.commands.registerCommand("typemate.onAcceptedSubtitleCompletion", onAcceptedSubtitleCompletion),
      vscode.commands.registerCommand("typemate.keepInlineSuggestion", keepInlineSuggestion),
    ];
  }
  if (context && Array.isArray(context.subscriptions)) {
    context.subscriptions.push(typeMateInlineCompletionProviderDisposable, ...inlineCompletionCommandDisposables);
  }
  return typeMateInlineCompletionProviderDisposable;
}

function documentInlineCompletionCacheKey(document) {
  if (!document || !document.uri) {
    return "";
  }
  return typeof document.uri.toString === "function" ? document.uri.toString() : String(document.uri);
}

function subtitleContextStatus(subtitleContext) {
  const explicitStatus = String((subtitleContext && subtitleContext.contextStatus) || "");
  if (explicitStatus) {
    return explicitStatus;
  }
  return hasSubtitleContextWords(subtitleContext) ? "matched" : "";
}

function subtitleContextMediaIdentity(subtitleContext) {
  const explicitIdentity = String((subtitleContext && subtitleContext.mediaIdentity) || "");
  if (explicitIdentity) {
    return explicitIdentity;
  }
  const job = subtitleContext && subtitleContext.job;
  const subtitlePath = String((job && job.subtitlePath) || "");
  return subtitlePath ? `subtitle:${subtitlePath}` : hasSubtitleContextWords(subtitleContext) ? "legacy:subtitle" : "";
}

function subtitleContextSubtitleKey(subtitleContext) {
  return String(
    (subtitleContext && subtitleContext.subtitleKey) ||
      (subtitleContext && subtitleContext.job && subtitleContext.job.subtitlePath) ||
      "",
  );
}

function subtitleContextSourceKey(subtitleContext) {
  const mediaIdentity = subtitleContextMediaIdentity(subtitleContext);
  const subtitleKey = subtitleContextSubtitleKey(subtitleContext);
  return mediaIdentity ? `${mediaIdentity}|subtitle:${subtitleKey}` : "";
}

function subtitleContextObservationRevision(subtitleContext) {
  const revision = Number(subtitleContext && subtitleContext.observationRevision);
  return Number.isFinite(revision) && revision > 0 ? revision : 0;
}

function isAuthoritativeSubtitleContext(subtitleContext) {
  return !!(
    subtitleContext &&
    (String(subtitleContext.contextStatus || "") ||
      String(subtitleContext.mediaIdentity || "") ||
      subtitleContextObservationRevision(subtitleContext) > 0)
  );
}

function isTransientSubtitleContextStatus(status) {
  return (
    status === "unavailable" ||
    status === "settling" ||
    status === "superseded" ||
    status === "unverified" ||
    status === "cancelled" ||
    status === "unready"
  );
}

function observeInlineSubtitleContext(document, subtitleContext, options = {}) {
  if (
    !subtitleContext ||
    (!isAuthoritativeSubtitleContext(subtitleContext) && !hasSubtitleContextWords(subtitleContext))
  ) {
    return { accepted: false, changed: false, invalidated: false };
  }

  const revision = subtitleContextObservationRevision(subtitleContext);
  const previousRevision = subtitleContextObservationRevision(latestInlineSubtitleObservation);
  if (revision > 0 && previousRevision > 0 && revision < previousRevision) {
    return { accepted: false, changed: false, invalidated: false };
  }

  const status = subtitleContextStatus(subtitleContext);
  const sourceKey = subtitleContextSourceKey(subtitleContext);
  const previousSourceKey =
    subtitleContextSourceKey(cachedInlineSubtitleContext) || subtitleContextSourceKey(latestInlineSubtitleObservation);
  const mediaIdentity = subtitleContextMediaIdentity(subtitleContext);
  const previousMediaIdentity =
    subtitleContextMediaIdentity(cachedInlineSubtitleContext) ||
    subtitleContextMediaIdentity(latestInlineSubtitleObservation);
  const previousStatus = subtitleContextStatus(latestInlineSubtitleObservation);
  const sourceChanged = !!previousSourceKey && !!sourceKey && sourceKey !== previousSourceKey;
  const mediaChanged = !!previousMediaIdentity && !!mediaIdentity && mediaIdentity !== previousMediaIdentity;
  const statusChanged = status !== previousStatus;
  const hasWords = hasSubtitleContextWords(subtitleContext);

  // Brief VLC gaps must not wipe a usable cache or the ghost the user is typing into.
  if (isTransientSubtitleContextStatus(status)) {
    return { accepted: false, changed: false, invalidated: false };
  }

  latestInlineSubtitleObservation = {
    ...subtitleContext,
    documentKey: documentInlineCompletionCacheKey(document),
    mediaIdentity,
    subtitleKey: subtitleContextSubtitleKey(subtitleContext),
    contextStatus: status,
    observationRevision: revision,
  };

  const shouldInvalidate =
    (status === "matched" && hasWords && sourceChanged) || (status === "unmatched" && mediaChanged);
  if (shouldInvalidate) {
    clearInlineCompletionCaches({ clearObservation: false, hideSuggestion: true });
  }

  if (status !== "matched" || !hasWords || !sourceKey) {
    return {
      accepted: true,
      changed: shouldInvalidate || sourceChanged || mediaChanged || statusChanged,
      invalidated: shouldInvalidate,
    };
  }

  const previousSignature = lastInlineCompletionContextSignature;
  if (options.rememberMatchedContext !== false) {
    rememberInlineSubtitleContext(document, latestInlineSubtitleObservation);
  }
  return {
    accepted: true,
    changed: sourceChanged || statusChanged || previousSignature !== lastInlineCompletionContextSignature,
    invalidated: shouldInvalidate,
  };
}

function invalidateInlineSubtitleObservationAfterError(document, contextGeneration) {
  if (inlineSubtitleContextGeneration !== contextGeneration) {
    return false;
  }
  const previousRevision = subtitleContextObservationRevision(latestInlineSubtitleObservation);
  const revisionIncrement = subtitleContextStatus(latestInlineSubtitleObservation) === "unavailable" ? 0 : 1;
  observeInlineSubtitleContext(document, {
    words: [],
    contextStatus: "unavailable",
    mediaIdentity: "",
    observationRevision: previousRevision + revisionIncrement,
  });
  return true;
}

function rememberInlineSubtitleContext(document, subtitleContext) {
  if (!subtitleContext || !Array.isArray(subtitleContext.words) || subtitleContext.words.length === 0) {
    return;
  }
  const currentTime = Number(subtitleContext.currentTime);
  cachedInlineSubtitleContext = {
    documentKey: documentInlineCompletionCacheKey(document),
    cachedAt: Date.now(),
    words: subtitleContext.words,
    chainWords: Array.isArray(subtitleContext.chainWords) ? subtitleContext.chainWords : subtitleContext.words,
    subtitleBlocks: subtitleContext.subtitleBlocks,
    vlcState: subtitleContext.vlcState,
    job: subtitleContext.job || null,
    currentTime: Number.isFinite(currentTime) ? currentTime : -1,
    mediaIdentity: subtitleContextMediaIdentity(subtitleContext),
    subtitleKey: subtitleContextSubtitleKey(subtitleContext),
    contextStatus: subtitleContextStatus(subtitleContext) || "matched",
    observationRevision: subtitleContextObservationRevision(subtitleContext),
  };
  const nextSignature = inlineSubtitleContextSignature(cachedInlineSubtitleContext);
  const nextCueSignature = subtitleCueSignature(cachedInlineSubtitleContext);
  // Never blank the hanging ghost on playback alone. Mid-word stays sticky; after-space
  // next-word may seamlessly swap to a newer relevant offer on the next provide/prefetch.
  lastInlineCompletionContextSignature = nextSignature;
  lastInlineCompletionCueSignature = nextCueSignature;
  latestInlineSubtitleObservation = { ...cachedInlineSubtitleContext };
}

function inlineSubtitleContextSignature(subtitleContext) {
  const words = Array.isArray(subtitleContext && subtitleContext.words) ? subtitleContext.words : [];
  if (words.length === 0) {
    return "";
  }

  const currentTime = Number(subtitleContext.currentTime);
  const timeBucket = Number.isFinite(currentTime) ? Math.floor(currentTime * 2) : -1;
  const estimatedWordIndex = words.reduce((current, word) => {
    if (Number.isFinite(current)) {
      return current;
    }
    const value = Number(word && word.subtitleEstimatedWordIndex);
    return Number.isFinite(value) ? value : current;
  }, NaN);
  return [
    subtitleCueSignature(subtitleContext),
    timeBucket,
    Number.isFinite(estimatedWordIndex) ? estimatedWordIndex : "",
  ].join("|");
}

function subtitleCueSignature(subtitleContext) {
  const words = Array.isArray(subtitleContext && subtitleContext.words) ? subtitleContext.words : [];
  if (words.length === 0) {
    return "";
  }
  const first = words[0] || {};
  const last = words[words.length - 1] || {};
  return [
    subtitleContextSourceKey(subtitleContext),
    words.length,
    first.subtitleBlockIndex,
    first.norm || first.text || "",
    last.subtitleBlockIndex,
    last.norm || last.text || "",
  ].join("|");
}

function hasSubtitleContextWords(subtitleContext) {
  return Array.isArray(subtitleContext && subtitleContext.words) && subtitleContext.words.length > 0;
}

function subtitleContextTime(subtitleContext) {
  const value = Number(subtitleContext && subtitleContext.currentTime);
  return Number.isFinite(value) ? value : -1;
}

function isLiveSubtitleContextNewer(liveSubtitleContext, cachedSubtitleContext) {
  if (!hasSubtitleContextWords(liveSubtitleContext)) {
    return false;
  }
  if (!hasSubtitleContextWords(cachedSubtitleContext)) {
    return true;
  }

  const liveTime = subtitleContextTime(liveSubtitleContext);
  const cachedTime = subtitleContextTime(cachedSubtitleContext);
  if (liveTime >= 0 && cachedTime >= 0) {
    if (liveTime - cachedTime >= 0.25) {
      return true;
    }
    if (cachedTime - liveTime >= 0.25) {
      return false;
    }
  }

  return inlineSubtitleContextSignature(liveSubtitleContext) !== inlineSubtitleContextSignature(cachedSubtitleContext);
}

function orderedSubtitleContexts(cachedSubtitleContext, liveSubtitleContext) {
  const contexts = [];
  const liveFirst = isLiveSubtitleContextNewer(liveSubtitleContext, cachedSubtitleContext);
  if (liveFirst) {
    contexts.push({ subtitleContext: liveSubtitleContext, remember: true });
  }
  if (hasSubtitleContextWords(cachedSubtitleContext)) {
    contexts.push({ subtitleContext: cachedSubtitleContext, remember: false });
  }
  if (!liveFirst && hasSubtitleContextWords(liveSubtitleContext)) {
    contexts.push({ subtitleContext: liveSubtitleContext, remember: true });
  }
  return contexts;
}

function getCachedInlineSubtitleContext(document) {
  if (!cachedInlineSubtitleContext) {
    return null;
  }
  if (Date.now() - cachedInlineSubtitleContext.cachedAt > INLINE_COMPLETION_CONTEXT_CACHE_MS) {
    cachedInlineSubtitleContext = null;
    return null;
  }
  const documentKey = documentInlineCompletionCacheKey(document);
  if (
    cachedInlineSubtitleContext.documentKey &&
    documentKey &&
    cachedInlineSubtitleContext.documentKey !== documentKey
  ) {
    return null;
  }
  if (latestInlineSubtitleObservation) {
    const latestSourceKey = subtitleContextSourceKey(latestInlineSubtitleObservation);
    const cachedSourceKey = subtitleContextSourceKey(cachedInlineSubtitleContext);
    if (
      subtitleContextStatus(latestInlineSubtitleObservation) === "matched" &&
      hasSubtitleContextWords(latestInlineSubtitleObservation) &&
      latestSourceKey &&
      cachedSourceKey &&
      latestSourceKey !== cachedSourceKey
    ) {
      return null;
    }
  }
  return cachedInlineSubtitleContext;
}

function createBlankLineInlineCompletion(
  document,
  position,
  linePrefix,
  participantNames,
  config,
  subtitleContext = null,
) {
  const words = Array.isArray(subtitleContext && subtitleContext.words) ? subtitleContext.words : [];
  const completion = createBlankLineSubtitleCompletion(words, participantNames, {
    document,
    line: position.line,
    speakerLabel:
      subtitleContext && words.length > 0
        ? providerConfig.speakerLabelFromJobSidecars(subtitleContext.job, subtitleContext.currentTime, words)
        : "",
  });
  completion.insertText = completion.insertText.replace(/,(?=\s*$)/u, "");
  const preview = withSubtitleGhostPreview(completion, linePrefix, words, config, {
    speakerNames: participantNames,
    hotstringAbbreviations: providerConfig.readEnabledHotstringAbbreviations(),
    hotstringTitleWords: providerConfig.readEnabledHotstringTitleWords(),
  });
  return subtitleContext && words.length > 0 ? tagSubtitleCompletion(preview, subtitleContext) : preview;
}

function tagSubtitleCompletion(completion, subtitleContext) {
  if (!completion || !completion.insertText) {
    return completion;
  }
  return tagInlineCompletionMetadata(completion, {
    subtitleSourceKey: subtitleContextSourceKey(subtitleContext),
    subtitleCueSignature: subtitleCueSignature(subtitleContext),
    subtitleContextSignature: inlineSubtitleContextSignature(subtitleContext),
    subtitleObservationRevision: subtitleContextObservationRevision(subtitleContext),
  });
}

function tagInlineCompletionMetadata(completion, metadata) {
  const tagged = { ...completion };
  for (const [key, value] of Object.entries(metadata)) {
    Object.defineProperty(tagged, key, {
      value,
      enumerable: false,
      configurable: true,
    });
  }
  return tagged;
}

function createSubtitleInlineCompletionFromContext(
  triggerKind,
  subtitleContext,
  document,
  position,
  linePrefix,
  participantNames,
  config,
) {
  const words = Array.isArray(subtitleContext && subtitleContext.words) ? subtitleContext.words : [];
  if (triggerKind === "blank") {
    return createBlankLineInlineCompletion(document, position, linePrefix, participantNames, config, subtitleContext);
  }
  if (words.length === 0) {
    return { insertText: "", prefix: "", completionText: "" };
  }
  const chainWords =
    Array.isArray(subtitleContext && subtitleContext.chainWords) && subtitleContext.chainWords.length > 0
      ? subtitleContext.chainWords
      : words;
  const prepared = prepareSubtitleLinePrefix(linePrefix, participantNames);
  const typed = getTypedSubtitleContext(prepared.textPrefix);
  // Brand-new content after an editorial label starts on the live cue. Lookbehind
  // chainWords remain for mid-fragment catch-up once the user has typed into the line.
  const usePlayheadOnly =
    prepared.afterSpeakerLabel && !typed.currentWord && typed.completedWords.length === 0;
  const anchor = pausedChainAtCaret(document, position, linePrefix, subtitleContext);
  const anchoredWords = anchor ? getSubtitleWordsAtAcceptedWord(subtitleContext.subtitleBlocks, anchor.word) : [];
  const completionWords = anchoredWords.length ? anchoredWords : usePlayheadOnly ? words : chainWords;
  // Right after Модератор:/Респондент: short prefixes must not weak-match a prior cue.
  const tightenAfterSpeaker = prepared.afterSpeakerLabel && typed.completedWords.length <= 1;
  const firstTypedWord = typed.completedWords.length + Number(Boolean(typed.currentWord)) === 1;
  const options = {
    speakerNames: participantNames,
    hotstringAbbreviations: providerConfig.readEnabledHotstringAbbreviations(),
    hotstringTitleWords: providerConfig.readEnabledHotstringTitleWords(),
    allowWeakBlockStartPrefix: !tightenAfterSpeaker,
    allowWeakInterruptedPrefix: !tightenAfterSpeaker,
    verifiedCommasOnly: true,
    acceptedWord: anchoredWords.length ? anchor.word : null,
    previousLineWords: tightenAfterSpeaker && firstTypedWord && !anchoredWords.length
      ? getPreviousTranscriptLineWords(document, position.line, participantNames) : undefined,
  };
  const completion = createSubtitleCompletion(linePrefix, completionWords, config, options);
  if (!completion.prefix && config.get("capitalizationCorrectionEnabled", true) &&
      config.get("capitalizationCorrectionNamesEnabled", true)) {
    completion.insertText = completion.insertText.replace(/^([^\p{L}\p{N}_]*)([а-яё]+(?:-[а-яё]+)*)/u,
      (_match, leading, word) => leading + correctGeographicNameCapitalization(word, linePrefix + leading));
  }
  return tagSubtitleCompletion(
    withSubtitleGhostPreview(completion, linePrefix, completionWords, config, options),
    subtitleContext,
  );
}

function pausedChainMatchesContext(chain, context) {
  return chain && String(context?.vlcState || "").toLowerCase() === "paused" &&
    subtitleContextSourceKey(context) === chain.sourceKey &&
    Math.abs(context.currentTime - chain.pausedAt) <= 0.75;
}

function pausedChainAtCaret(document, position, linePrefix, context) {
  const chain = pausedSubtitleChain;
  if (pausedChainMatchesContext(chain, context) && chain.document === document && chain.version === document.version &&
      chain.line === position.line && chain.linePrefix === linePrefix) {
    return chain;
  }
  return null;
}

function rememberPausedSubtitleChain(document, position, completion, context) {
  if (!context?.subtitleBlocks || String(context.vlcState).toLowerCase() !== "paused" ||
      subtitleContextSourceKey(context) !== completion.subtitleSourceKey) {
    pausedSubtitleChain = null;
    return false;
  }
  const linePrefix = document.lineAt(position.line).text.slice(0, position.character);
  const typed = getTypedSubtitleContext(prepareSubtitleLinePrefix(linePrefix, readInlineParticipantNames()).textPrefix);
  if (typed.currentWord) {
    return false;
  }
  const previous = pausedSubtitleChain;
  const continues = pausedChainMatchesContext(previous, context) && previous.document === document &&
    previous.version + 1 === document.version && previous.line === position.line && linePrefix.startsWith(previous.linePrefix);
  const words = continues ? getSubtitleWordsAtAcceptedWord(context.subtitleBlocks, previous.word) : context.chainWords;
  const word = findUniqueAcceptedSubtitleWord(words || [], typed.completedWords);
  if (!word) {
    pausedSubtitleChain = null;
    return false;
  }
  pausedSubtitleChain = {
    document, version: document.version, line: position.line, linePrefix, word,
    sourceKey: completion.subtitleSourceKey, pausedAt: context.currentTime,
  };
  return true;
}

function currentInlineWord(linePrefix) {
  const text = String(linePrefix || "");
  const match = INLINE_WORD_AT_CARET.exec(text);
  const word = match ? match[0] : "";
  return {
    word,
    start: text.length - word.length,
    before: text.slice(0, text.length - word.length),
  };
}

function completionsStartWithSameText(completionText, prefix) {
  const fullText = String(completionText || "");
  const typedPrefix = String(prefix || "");
  return fullText.toLocaleLowerCase("ru-RU").startsWith(typedPrefix.toLocaleLowerCase("ru-RU"));
}

function livePlayheadPrefixShouldReplaceStable(stable, linePrefix, subtitleContext, participantNames) {
  if (!stable || stable.kind === "nextWord" || !subtitleContext) {
    return false;
  }
  const words =
    Array.isArray(subtitleContext.chainWords) && subtitleContext.chainWords.length > 0
      ? subtitleContext.chainWords
      : Array.isArray(subtitleContext.words)
        ? subtitleContext.words
        : [];
  if (!words.length) {
    return false;
  }
  const prepared = prepareSubtitleLinePrefix(linePrefix, participantNames);
  const typed = getTypedSubtitleContext(prepared.textPrefix);
  const currentWord = String(typed.currentWord || "");
  if (!currentWord) {
    return false;
  }
  const timedIndex = findTimedContentWordIndex(words, {
    speakerNames: participantNames,
    activeSpeakerKey: prepared.speakerKey || "",
  });
  if (timedIndex < 0) {
    return false;
  }
  const timed = words[timedIndex];
  const typedNorm = normalizeWord(currentWord);
  if (!timed || !timed.norm || !timed.norm.startsWith(typedNorm)) {
    return false;
  }
  const stableNorm = normalizeWord(String(stable.completionText || ""));
  if (!stableNorm) {
    return false;
  }
  // Same stem (or still completing it) — keep the mid-word sticky ghost.
  if (stableNorm === timed.norm || timed.norm.startsWith(stableNorm) || stableNorm.startsWith(timed.norm)) {
    return false;
  }
  return true;
}

function rememberStableSubtitleCompletion(document, position, linePrefix, completion) {
  if (!completion || !completion.insertText) {
    return;
  }
  const current = currentInlineWord(linePrefix);
  const shared = {
    documentKey: documentInlineCompletionCacheKey(document),
    line: position.line,
    subtitleSourceKey: String(completion.subtitleSourceKey || ""),
    subtitleCueSignature: String(completion.subtitleCueSignature || ""),
    subtitleContextSignature: String(completion.subtitleContextSignature || ""),
    subtitleObservationRevision: Number(completion.subtitleObservationRevision) || 0,
    cachedAt: Date.now(),
  };

  const ghostSecondaryText = completion.ghost ? String(completion.ghost.secondaryText || "") : "";

  // Mid-word: stick to the chosen completionText while the typed prefix grows.
  if (
    completion.prefix &&
    completion.completionText &&
    current.word &&
    completionsStartWithSameText(completion.completionText, current.word)
  ) {
    stableInlineSubtitleCompletion = {
      ...shared,
      kind: "prefix",
      wordStart: current.start,
      lineBeforeWord: current.before,
      linePrefix: null,
      completionText: completion.completionText,
      insertText: "",
      prefix: completion.prefix,
      ghostSecondaryText,
    };
    return;
  }

  // After Space / Tab-accept: stick to the exact next-word offer for this cursor prefix.
  if (!current.word) {
    stableInlineSubtitleCompletion = {
      ...shared,
      kind: "nextWord",
      wordStart: current.start,
      lineBeforeWord: current.before,
      linePrefix: String(linePrefix || ""),
      completionText: completion.insertText,
      insertText: completion.insertText,
      prefix: "",
      ghostSecondaryText,
    };
  }
}

function rememberVisibleInlineCompletion(document, position, linePrefix, completion) {
  if (!completion || !completion.insertText) {
    visibleInlineCompletion = null;
    return;
  }
  const current = currentInlineWord(linePrefix);
  const completionText =
    completion.completionText ||
    (current.word ? `${current.word}${completion.insertText}` : String(completion.insertText));
  visibleInlineCompletion = {
    documentKey: documentInlineCompletionCacheKey(document),
    documentVersion: typeof document.version === "number" ? document.version : -1,
    line: position.line,
    character: position.character,
    linePrefix: String(linePrefix || ""),
    wordStart: current.start,
    lineBeforeWord: current.before,
    typedWord: current.word,
    insertText: completion.insertText,
    prefix: completion.prefix || current.word,
    completionText,
    appendOnly: completion.appendOnly === true,
    ghostPrimaryText: completion.ghost
      ? String(completion.ghost.primaryText || completion.insertText)
      : String(completion.insertText),
    ghostSecondaryText: completion.ghost ? String(completion.ghost.secondaryText || "") : "",
    subtitleSourceKey: String(completion.subtitleSourceKey || ""),
    subtitleCueSignature: String(completion.subtitleCueSignature || ""),
    subtitleContextSignature: String(completion.subtitleContextSignature || ""),
    subtitleObservationRevision: Number(completion.subtitleObservationRevision) || 0,
    cachedAt: Date.now(),
  };
}

async function getSubtitleTypoCorrectionPlan(offer) {
  if (!offer?.automaticTypo || !completionMatchesLatestSubtitleObservation(offer)) return null;
  const generation = inlineSubtitleContextGeneration;
  const plan = await createSubtitleTypoCorrectionPlan(offer, (word) => {
    const key = normalizeWord(word);
    return hasLoadedRussianSpellingWord(word) || readAcceptedWordKeySet().has(key) || buildSpeakerLabels(providerConfig.readParticipantNames())
      .some((label) => label.split(/\s+/u).some((part) => normalizeWord(part) === key));
  });
  return generation === inlineSubtitleContextGeneration && completionMatchesLatestSubtitleObservation(offer) ? plan : null;
}

function visibleInlineCompletionSnapshot(visible) {
  return tagInlineCompletionMetadata(
    {
      insertText: visible.insertText,
      prefix: visible.prefix,
      completionText: visible.completionText,
      ...(visible.appendOnly ? { appendOnly: true } : {}),
      ghost: {
        primaryText: String(visible.ghostPrimaryText || visible.insertText || ""),
        secondaryText: String(visible.ghostSecondaryText || ""),
      },
    },
    {
      subtitleSourceKey: visible.subtitleSourceKey,
      subtitleCueSignature: visible.subtitleCueSignature,
      subtitleContextSignature: visible.subtitleContextSignature,
      subtitleObservationRevision: visible.subtitleObservationRevision,
    },
  );
}

function retireVisibleInlineCompletion(options = {}) {
  if (options.suppressUntilBoundary) {
    suppressInlineCompletionUntilWordBoundary = true;
    stableInlineSubtitleCompletion = null;
  }
  visibleInlineCompletion = null;
  setTabArmedInlineCompletion(null);
  clearTypeMateGhostSuggestion();
  return null;
}

function completionMatchesLatestSubtitleObservation(completion) {
  const sourceKey = String((completion && completion.subtitleSourceKey) || "");
  if (!sourceKey) {
    return true;
  }
  // Temporary settle/unavailable observations must not kill an already shown ghost.
  // Only a confirmed matched observation for a different media/SRT retires it.
  if (
    !latestInlineSubtitleObservation ||
    subtitleContextStatus(latestInlineSubtitleObservation) !== "matched" ||
    !hasSubtitleContextWords(latestInlineSubtitleObservation)
  ) {
    return true;
  }
  return subtitleContextSourceKey(latestInlineSubtitleObservation) === sourceKey;
}

function completionMatchesSubtitleContextCue(completion, subtitleContext) {
  const sourceKey = String((completion && completion.subtitleSourceKey) || "");
  const cueSignature = String((completion && completion.subtitleCueSignature) || "");
  return !!(
    sourceKey &&
    cueSignature &&
    subtitleContextStatus(subtitleContext) === "matched" &&
    subtitleContextSourceKey(subtitleContext) === sourceKey &&
    subtitleCueSignature(subtitleContext) === cueSignature
  );
}

function resolveCurrentSubtitleCueCompletion(document, position, completion) {
  const context = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus();
  const words = context?.activeCueWords;
  if (!words?.length || !completionMatchesSubtitleContextCue(completion, context)) {
    return "";
  }
  const lineText = document.lineAt(position.line).text;
  const speakerNames = readInlineParticipantNames();
  const prefix = prepareSubtitleLinePrefix(lineText.slice(0, position.character), speakerNames);
  const typed = getTypedSubtitleContext(prefix.textPrefix);
  const offered = `${typed.currentWord}${completion.insertText}`
    .match(FIRST_OFFERED_WORD)?.[0];
  const key = normalizeWord(offered);
  const first = findFirstContentWordIndexForSpeaker(words, speakerNames);
  if (!key || first < 0) {
    return "";
  }
  let index = -1;
  let bestScore = -1;
  for (let candidate = first; candidate < words.length; candidate += 1) {
    if (words[candidate].norm !== key) {
      continue;
    }
    let score = 0;
    while (candidate - 1 - score >= first && score < typed.completedWords.length
      && words[candidate - 1 - score].norm === typed.completedWords[typed.completedWords.length - 1 - score]) {
      score += 1;
    }
    if (score > bestScore) {
      bestScore = score;
      index = candidate;
    } else if (score === bestScore) {
      index = -1;
    }
  }
  if (index < 0) {
    return "";
  }
  // The explicit whole-cue action starts from the source, including a comma that the word offer hid.
  const primary = words[index].after?.trim() === "," && !/,\s*$/u.test(completion.insertText)
    ? completion.insertText.trimEnd() + ", "
    : completion.insertText;
  const tail = words.slice(index + 1).map((word) => `${word.before || ""}${word.text}${word.after || ""}`).join("");
  return normalizeCompletionText(primary + tail).trimEnd();
}

function completionMatchesAcceptedSubtitleObservation(document, completion, subtitleContext) {
  const observation = observeInlineSubtitleContext(document, subtitleContext);
  return observation.accepted && completionMatchesSubtitleContextCue(completion, subtitleContext);
}

function rebaseVisibleInlineCompletion(visible, document, position, linePrefix, speakerNames = readInlineParticipantNames()) {
  const documentVersion = typeof document.version === "number" ? document.version : -1;

  // Selection often updates before document.version. Prefer word-based and
  // prefix-append rebase so ordinary typing never blinks the ghost away.
  if (
    isHangingNextWordVisibleState(visible) &&
    isLineStartLabelExpansionTriggerPrefix(linePrefix)
  ) {
    // Transient М/Р/И or participant digit/-/= before label expansion must not
    // be treated as mid-word divergence from the hanging next-word offer.
    return hangingNextWordCompletionFromState(visible);
  }

  const current = currentInlineWord(linePrefix);
  if (
    visible.completionText &&
    Number.isInteger(visible.wordStart) &&
    current.word &&
    current.start === visible.wordStart &&
    current.before === visible.lineBeforeWord
  ) {
    if (!completionsStartWithSameText(visible.completionText, current.word)) {
      // Soft diverge (1B): drop the wrong hang so sync can offer another SRT
      // prefix match for what the user is actually typing. Garbage mid-word
      // input still stays silent until the word boundary.
      return retireVisibleInlineCompletion({ suppressUntilBoundary: true });
    }
    const insertText = remainderAfterMatchingPrefix(visible.completionText, current.word);
    if (!insertText) {
      return null;
    }
    visible.documentVersion = Math.max(visible.documentVersion, documentVersion);
    visible.character = position.character;
    visible.linePrefix = linePrefix;
    visible.typedWord = current.word;
    visible.insertText = insertText;
    visible.ghostPrimaryText = insertText;
    visible.prefix = current.word;
    visible.cachedAt = Date.now();
    return visibleInlineCompletionSnapshot(visible);
  }

  if (position.character > visible.character && linePrefix.startsWith(visible.linePrefix)) {
    const appendedText = linePrefix.slice(visible.linePrefix.length);
    if (
      appendedText &&
      position.character === visible.character + appendedText.length &&
      isHangingNextWordVisibleState(visible) &&
      isStructuralOnlyInlinePrefix(linePrefix, speakerNames) &&
      isInlineWordBoundaryPrefix(linePrefix)
    ) {
      // Enter → blank line, or blank → "Респондент: ": keep the same next-word hang.
      reanchorHangingNextWordState(visible, document, position, linePrefix);
      return visibleInlineCompletionSnapshot(visible);
    }
    if (
      appendedText &&
      position.character === visible.character + appendedText.length &&
      !completionsStartWithSameText(visible.insertText, appendedText) &&
      !/^\s/u.test(appendedText)
    ) {
      return retireVisibleInlineCompletion({ suppressUntilBoundary: true });
    }
    if (
      appendedText &&
      position.character === visible.character + appendedText.length &&
      completionsStartWithSameText(visible.insertText, appendedText)
    ) {
      const insertText = remainderAfterMatchingPrefix(visible.insertText, appendedText);
      if (!insertText) {
        return null;
      }
      const rebasedWord = currentInlineWord(linePrefix);
      visible.documentVersion = Math.max(visible.documentVersion, documentVersion);
      visible.character = position.character;
      visible.linePrefix = linePrefix;
      visible.wordStart = rebasedWord.start;
      visible.lineBeforeWord = rebasedWord.before;
      visible.typedWord = rebasedWord.word;
      visible.insertText = insertText;
      visible.ghostPrimaryText = insertText;
      visible.prefix = rebasedWord.word || visible.prefix;
      visible.cachedAt = Date.now();
      return visibleInlineCompletionSnapshot(visible);
    }
  }

  return undefined;
}

function getVisibleInlineCompletionIfValid(document, position) {
  const visible = visibleInlineCompletion;
  if (!visible) {
    return null;
  }
  if (!completionMatchesLatestSubtitleObservation(visible)) {
    return retireVisibleInlineCompletion();
  }
  if (visible.documentKey !== documentInlineCompletionCacheKey(document)) {
    return retireVisibleInlineCompletion();
  }

  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  if (isPendingLineStartLabel(linePrefix)) {
    return null;
  }
  const speakerNames = readInlineParticipantNames();
  if (visible.line !== position.line) {
    // Keep the same presented insertText across Enter/label — never swap in stable peek.
    if (isHangingNextWordVisibleState(visible) && hangingMatchesLiveCue(visible)) {
      if (
        isStructuralOnlyInlinePrefix(linePrefix, speakerNames) &&
        isInlineWordBoundaryPrefix(linePrefix)
      ) {
        reanchorHangingNextWordState(visible, document, position, linePrefix);
        if (tabArmedInlineCompletion && tabArmedInlineCompletion.documentKey === visible.documentKey) {
          reanchorHangingNextWordState(tabArmedInlineCompletion, document, position, linePrefix);
          tabArmedInlineCompletion.insertText = visible.insertText;
          tabArmedInlineCompletion.completionText = visible.completionText;
          tabArmedInlineCompletion.prefix = "";
          tabArmedInlineCompletion.ghostPrimaryText = visible.ghostPrimaryText || visible.insertText;
        }
        return visibleInlineCompletionSnapshot(visible);
      }
      // Mid label-expansion trigger (М/Р/И/digit): keep the presented hang without retiring.
      if (isLineStartLabelExpansionTriggerPrefix(linePrefix)) {
        return visibleInlineCompletionSnapshot(visible);
      }
    }
    return retireVisibleInlineCompletion();
  }

  if (Date.now() - visible.cachedAt > INLINE_COMPLETION_CONTEXT_CACHE_MS) {
    // End-of-document trailing spaces should keep a relevant hanging offer alive.
    if (!shouldKeepTrailingBoundaryGhost(document, position, linePrefix)) {
      return retireVisibleInlineCompletion();
    }
    visible.cachedAt = Date.now();
  }

  const hasExactSnapshot = position.character === visible.character && linePrefix === visible.linePrefix;
  if (hasExactSnapshot) {
    // Keep the same offer alive while the cursor idles after Space / Tab.
    visible.cachedAt = Date.now();
    return visibleInlineCompletionSnapshot(visible);
  }

  const rebased = rebaseVisibleInlineCompletion(visible, document, position, linePrefix, speakerNames);
  if (rebased) {
    return rebased;
  }
  if (rebased === null) {
    return retireVisibleInlineCompletion();
  }

  const carried = tryReanchorHangingNextWordCompletion(document, position, linePrefix, speakerNames);
  if (
    carried &&
    carried.insertText &&
    String(carried.insertText) === String(visible.insertText || "")
  ) {
    return carried;
  }
  if (
    isHangingNextWordVisibleState(visible) &&
    hangingMatchesLiveCue(visible) &&
    isLineStartLabelExpansionTriggerPrefix(linePrefix)
  ) {
    return hangingNextWordCompletionFromState(visible);
  }

  return retireVisibleInlineCompletion();
}

function reconcileVisibleInlineCompletionForSelection(event) {
  if (!visibleInlineCompletion) {
    return false;
  }

  const editor = event && event.textEditor;
  let selections = [];
  if (Array.isArray(event && event.selections)) {
    selections = event.selections;
  } else if (Array.isArray(editor && editor.selections)) {
    selections = editor.selections;
  } else if (editor && editor.selection) {
    selections = [editor.selection];
  }
  const selection = selections.length === 1 ? selections[0] : null;
  if (!editor || !selection || selection.isEmpty !== true || !selection.active) {
    retireVisibleInlineCompletion();
    clearInlineCompletionSignal();
    return false;
  }

  const completion = getVisibleInlineCompletionIfValid(editor.document, selection.active);
  if (!completion) {
    clearInlineCompletionSignal();
    return false;
  }

  publishInlineCompletionSignal(completion);
  return true;
}

function remainderAfterMatchingPrefix(completionText, typedPrefix) {
  const full = String(completionText || "");
  const typed = String(typedPrefix || "");
  if (!typed) {
    return full;
  }
  if (!completionsStartWithSameText(full, typed)) {
    return "";
  }
  return Array.from(full).slice(Array.from(typed).length).join("");
}

function stableSubtitleCompletionForPrefix(document, position, linePrefix) {
  const stable = stableInlineSubtitleCompletion;
  if (!stable) {
    return null;
  }
  if (Date.now() - stable.cachedAt > INLINE_COMPLETION_CONTEXT_CACHE_MS) {
    const speakerNamesForHang = readInlineParticipantNames();
    const keepHanging =
      (stable.kind === "nextWord" &&
        (String(linePrefix || "") === String(stable.linePrefix || "") ||
          isStructuralOnlyInlinePrefix(linePrefix, speakerNamesForHang))) ||
      (stable.kind === "prefix" &&
        (() => {
          const current = currentInlineWord(linePrefix);
          return (
            !!current.word &&
            current.start === stable.wordStart &&
            current.before === stable.lineBeforeWord &&
            completionsStartWithSameText(stable.completionText, current.word)
          );
        })());
    if (!keepHanging) {
      stableInlineSubtitleCompletion = null;
      return null;
    }
    stable.cachedAt = Date.now();
  }
  if (!completionMatchesLatestSubtitleObservation(stable)) {
    stableInlineSubtitleCompletion = null;
    return null;
  }
  if (stable.documentKey !== documentInlineCompletionCacheKey(document)) {
    return null;
  }

  const speakerNames = readInlineParticipantNames();
  if (stable.kind === "nextWord") {
    if (stable.line !== position.line || String(linePrefix || "") !== String(stable.linePrefix || "")) {
      const carried = tryReanchorHangingNextWordCompletion(document, position, linePrefix, speakerNames);
      if (!carried) {
        return null;
      }
      return carried;
    }
    const insertText = String(stable.insertText || stable.completionText || "");
    if (!insertText) {
      return null;
    }
    stable.cachedAt = Date.now();
    return tagInlineCompletionMetadata(
      {
        insertText,
        prefix: "",
        completionText: insertText,
        ghost: {
          primaryText: insertText,
          secondaryText: String(stable.ghostSecondaryText || ""),
        },
      },
      {
        subtitleSourceKey: stable.subtitleSourceKey,
        subtitleCueSignature: stable.subtitleCueSignature,
        subtitleContextSignature: stable.subtitleContextSignature,
        subtitleObservationRevision: stable.subtitleObservationRevision,
      },
    );
  }

  if (stable.line !== position.line) {
    return null;
  }

  const current = currentInlineWord(linePrefix);
  if (!current.word || current.start !== stable.wordStart || current.before !== stable.lineBeforeWord) {
    return null;
  }
  if (!completionsStartWithSameText(stable.completionText, current.word)) {
    return null;
  }

  const insertText = remainderAfterMatchingPrefix(stable.completionText, current.word);
  if (!insertText) {
    return null;
  }
  stable.cachedAt = Date.now();
  return tagInlineCompletionMetadata(
    {
      insertText,
      prefix: current.word,
      completionText: stable.completionText,
      ghost: {
        primaryText: insertText,
        secondaryText: String(stable.ghostSecondaryText || ""),
      },
    },
    {
      subtitleSourceKey: stable.subtitleSourceKey,
      subtitleCueSignature: stable.subtitleCueSignature,
      subtitleContextSignature: stable.subtitleContextSignature,
      subtitleObservationRevision: stable.subtitleObservationRevision,
    },
  );
}

function computeSubtitleCompletionForContexts(
  triggerKind,
  document,
  position,
  linePrefix,
  participantNames,
  config,
  cachedSubtitleContext,
  usableHotSubtitleContext,
) {
  for (const { subtitleContext, remember } of orderedSubtitleContexts(
    cachedSubtitleContext,
    usableHotSubtitleContext,
  )) {
    if (remember) {
      rememberInlineSubtitleContext(document, subtitleContext);
    }
    const subtitleCompletion = createSubtitleInlineCompletionFromContext(
      triggerKind,
      subtitleContext,
      document,
      position,
      linePrefix,
      participantNames,
      config,
    );
    if (subtitleCompletion.insertText) {
      return subtitleCompletion;
    }
  }
  return null;
}

function maybeSwapHangingNextWordForLiveCue(
  document,
  position,
  linePrefix,
  participantNames,
  config,
  triggerKind,
  cachedSubtitleContext,
  usableHotSubtitleContext,
  stableCompletion,
) {
  if (!stableCompletion || !stableInlineSubtitleCompletion || stableInlineSubtitleCompletion.kind !== "nextWord") {
    return null;
  }
  if (!isInlineWordBoundaryPrefix(linePrefix)) {
    return null;
  }
  // Once the user has typed/accepted words on this line, keep the fragment chain
  // even if VLC drifts to an adjacent cue or pause-backsteps slightly.
  const prepared = prepareSubtitleLinePrefix(linePrefix, participantNames);
  const typed = getTypedSubtitleContext(prepared.textPrefix);
  if (Array.isArray(typed.completedWords) && typed.completedWords.length > 0) {
    return null;
  }
  const liveCue =
    subtitleCueSignature(usableHotSubtitleContext) ||
    subtitleCueSignature(cachedSubtitleContext) ||
    lastInlineCompletionCueSignature;
  const liveContextSignature =
    inlineSubtitleContextSignature(usableHotSubtitleContext) ||
    inlineSubtitleContextSignature(cachedSubtitleContext) ||
    lastInlineCompletionContextSignature;
  const stableCue = String(stableInlineSubtitleCompletion.subtitleCueSignature || "");
  const stableContextSignature = String(stableInlineSubtitleCompletion.subtitleContextSignature || "");
  // Same SRT cue can still advance word-by-word ("или будет" → "или просто").
  if (
    (!liveCue || !stableCue || liveCue === stableCue) &&
    (!liveContextSignature || !stableContextSignature || liveContextSignature === stableContextSignature)
  ) {
    return null;
  }

  const refreshed = computeSubtitleCompletionForContexts(
    triggerKind,
    document,
    position,
    linePrefix,
    participantNames,
    config,
    cachedSubtitleContext,
    usableHotSubtitleContext,
  );
  if (!refreshed || !refreshed.insertText) {
    return null;
  }
  if (String(refreshed.insertText) === String(stableCompletion.insertText || "")) {
    stableInlineSubtitleCompletion.subtitleCueSignature = String(refreshed.subtitleCueSignature || liveCue);
    stableInlineSubtitleCompletion.subtitleContextSignature = String(
      refreshed.subtitleContextSignature || liveContextSignature,
    );
    stableInlineSubtitleCompletion.cachedAt = Date.now();
    return stableCompletion;
  }

  // Update stable only. Visible/Tab arm stay on the currently presented ghost until
  // provide() publishes the replacement item — so Tab never inserts an unseen word.
  rememberStableSubtitleCompletion(document, position, linePrefix, refreshed);
  return refreshed;
}

function refreshHangingBoundaryOfferInPlace(editor) {
  if (!editor || !editor.document || !editor.selection || !editor.selection.isEmpty) {
    return false;
  }
  if (suppressInlineCompletionUntilWordBoundary) {
    return false;
  }
  if (stableInlineSubtitleCompletion && stableInlineSubtitleCompletion.kind === "prefix") {
    return false;
  }

  const document = editor.document;
  const position = editor.selection.active;
  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  const lineSuffix = lineText.slice(position.character);
  if (String(lineSuffix || "").trim() !== "" || !isInlineWordBoundaryPrefix(linePrefix)) {
    return false;
  }

  const config = vscode.workspace.getConfiguration("typemate");
  const participantNames =
    typeof providerConfig.readParticipantNames === "function" ? providerConfig.readParticipantNames() : [];
  const triggerKind = getInlineCompletionTriggerKind(linePrefix, participantNames, lineSuffix);
  if (triggerKind === "none") {
    return false;
  }

  const hotSubtitleContext = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus();
  const hotObservation = observeInlineSubtitleContext(document, hotSubtitleContext, {
    rememberMatchedContext: false,
  });
  const usableHotSubtitleContext =
    hotObservation.accepted || !isAuthoritativeSubtitleContext(hotSubtitleContext) ? hotSubtitleContext : null;
  const cachedSubtitleContext = getCachedInlineSubtitleContext(document);
  const stableCompletion = stableSubtitleCompletionForPrefix(document, position, linePrefix);
  const swapped = maybeSwapHangingNextWordForLiveCue(
    document,
    position,
    linePrefix,
    participantNames,
    config,
    triggerKind,
    cachedSubtitleContext,
    usableHotSubtitleContext,
    stableCompletion,
  );
  if (swapped && swapped.insertText) {
    // Trigger provide so the editor ghost and Tab arm update together.
    scheduleInlineCompletionTrigger(document);
    return true;
  }

  if (stableCompletion && stableCompletion.insertText) {
    return false;
  }

  const computed = computeSubtitleCompletionForContexts(
    triggerKind,
    document,
    position,
    linePrefix,
    participantNames,
    config,
    cachedSubtitleContext,
    usableHotSubtitleContext,
  );
  if (!computed || !computed.insertText) {
    return false;
  }
  rememberStableSubtitleCompletion(document, position, linePrefix, computed);
  scheduleInlineCompletionTrigger(document);
  return true;
}

function emptyPreferredCompletion(triggerKind = "none") {
  return {
    triggerKind,
    completion: { insertText: "", prefix: "", completionText: "" },
  };
}

function prearmNextVisibleInlineCompletionAfterAccept(document, position, config = null, participantNames = null) {
  if (!document || !position) {
    return false;
  }
  const resolvedConfig =
    config ||
    (vscode.workspace && typeof vscode.workspace.getConfiguration === "function"
      ? vscode.workspace.getConfiguration("typemate")
      : { get: (_key, fallback) => fallback });
  if (!resolvedConfig.get("inlineAutocompleteEnabled", true)) {
    return false;
  }
  const names = Array.isArray(participantNames)
    ? participantNames
    : typeof providerConfig.readParticipantNames === "function"
      ? providerConfig.readParticipantNames()
      : [];
  const result = createPreferredTypeMateCompletionSync(document, position, resolvedConfig, names);
  if (!result || !result.completion || !result.completion.insertText) {
    return false;
  }
  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  rememberStableSubtitleCompletion(document, position, linePrefix, result.completion);
  return true;
}

function participantCompletionForPrefix(linePrefix, participantNames, config) {
  const completion = providerConfig.createParticipantNameCompletion(linePrefix, participantNames, config,
    (word) => config.get("hotstringExpansionEnabled", true) &&
      isHotstringAbbreviation(word, providerConfig.readEnabledHotstringAbbreviations()));
  return completion.insertText ? withGhostPreview(completion, completion.insertText) : null;
}

function createPreferredTypeMateCompletionSync(document, position, config, participantNames) {
  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  const lineSuffix = lineText.slice(position.character);
  const triggerKind = getInlineCompletionTriggerKind(linePrefix, participantNames, lineSuffix);
  if (triggerKind === "none") {
    return emptyPreferredCompletion(triggerKind);
  }
  clearInlineCompletionSuppressionIfAtBoundary(linePrefix);
  // After rejecting a hanging next-word, do not reuse that hang mid-word. Still allow a
  // fresh prefix match for what the user is actually typing ("допо" → "лнительный").
  const suppressRejectedHang = suppressInlineCompletionUntilWordBoundary && !isInlineWordBoundaryPrefix(linePrefix);
  const nameCompletion = triggerKind === "text" ? participantCompletionForPrefix(linePrefix, participantNames, config) : null;
  if (nameCompletion?.overlapsHotstring) {
    suppressInlineCompletionUntilWordBoundary = false;
    return { triggerKind, completion: nameCompletion };
  }
  const preparedPrefix = prepareSubtitleLinePrefix(linePrefix, participantNames);
  // After "Модератор: " prefer a fresh live first-word ("Давайте") over a stale hang ("С...").
  const afterSpeakerEmpty =
    preparedPrefix.afterSpeakerLabel && String(preparedPrefix.textPrefix || "").trim() === "";
  if (!suppressRejectedHang && !afterSpeakerEmpty) {
    const carriedHang = tryReanchorHangingNextWordCompletion(document, position, linePrefix, participantNames);
    if (carriedHang && carriedHang.insertText) {
      return { triggerKind, completion: carriedHang };
    }
    // М/Р/И or participant 1-9/0/-/= on a blank line is only a label-expansion trigger.
    // Keep the previous next-word hang armed; do not recompute a competing ghost.
    if (isLineStartLabelExpansionTriggerPrefix(linePrefix) && hasCarriableHangingNextWord(document)) {
      return emptyPreferredCompletion(triggerKind);
    }
  }
  if (nameCompletion) {
    if (suppressRejectedHang) {
      suppressInlineCompletionUntilWordBoundary = false;
    }
    return { triggerKind, completion: nameCompletion };
  }
  // Mid-word typing usually reuses stable memory, but if the live playhead already
  // matches a different stem for the typed letters, drop sticky and re-latch now.
  const hotSubtitleContext = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus();
  const hotObservation = observeInlineSubtitleContext(document, hotSubtitleContext, {
    rememberMatchedContext: false,
  });
  const usableHotSubtitleContext =
    hotObservation.accepted || !isAuthoritativeSubtitleContext(hotSubtitleContext) ? hotSubtitleContext : null;
  const cachedSubtitleContext = getCachedInlineSubtitleContext(document);
  if (!suppressRejectedHang && !afterSpeakerEmpty && !isInlineWordBoundaryPrefix(linePrefix)) {
    const stableEarly = stableSubtitleCompletionForPrefix(document, position, linePrefix);
    if (stableEarly && stableEarly.insertText) {
      const liveForSticky = usableHotSubtitleContext || cachedSubtitleContext;
      if (!livePlayheadPrefixShouldReplaceStable(stableEarly, linePrefix, liveForSticky, participantNames)) {
        return { triggerKind, completion: stableEarly };
      }
      stableInlineSubtitleCompletion = null;
    }
  }
  if (!suppressRejectedHang && afterSpeakerEmpty) {
    const liveAfterLabel = computeSubtitleCompletionForContexts(
      triggerKind,
      document,
      position,
      linePrefix,
      participantNames,
      config,
      cachedSubtitleContext,
      usableHotSubtitleContext,
    );
    if (liveAfterLabel && liveAfterLabel.insertText) {
      if (suppressRejectedHang) {
        suppressInlineCompletionUntilWordBoundary = false;
      }
      rememberStableSubtitleCompletion(document, position, linePrefix, liveAfterLabel);
      return { triggerKind, completion: liveAfterLabel };
    }
    // Do not resurrect a previous-cue hang once the playhead is already on a new cue.
    const liveCue = liveCueSignatureForHangGuard();
    if (!liveCue) {
      const carriedHang = tryReanchorHangingNextWordCompletion(document, position, linePrefix, participantNames);
      if (carriedHang && carriedHang.insertText) {
        return { triggerKind, completion: carriedHang };
      }
    }
  }
  if (!suppressRejectedHang) {
    const stableCompletion = stableSubtitleCompletionForPrefix(document, position, linePrefix);
    const swapped = maybeSwapHangingNextWordForLiveCue(
      document,
      position,
      linePrefix,
      participantNames,
      config,
      triggerKind,
      cachedSubtitleContext,
      usableHotSubtitleContext,
      stableCompletion,
    );
    if (swapped && swapped.insertText) {
      return { triggerKind, completion: swapped };
    }
    if (stableCompletion) {
      return { triggerKind, completion: stableCompletion };
    }
  }
  const subtitleCompletion = computeSubtitleCompletionForContexts(
    triggerKind,
    document,
    position,
    linePrefix,
    participantNames,
    config,
    cachedSubtitleContext,
    usableHotSubtitleContext,
  );
  if (subtitleCompletion && subtitleCompletion.insertText) {
    if (suppressRejectedHang) {
      suppressInlineCompletionUntilWordBoundary = false;
    }
    rememberStableSubtitleCompletion(document, position, linePrefix, subtitleCompletion);
    return { triggerKind, completion: subtitleCompletion };
  }
  if (triggerKind === "blank") {
    const documentCompletion = createBlankLineInlineCompletion(
      document,
      position,
      linePrefix,
      participantNames,
      config,
      null,
    );
    if (documentCompletion.insertText) {
      return { triggerKind, completion: documentCompletion };
    }
  }
  return emptyPreferredCompletion(triggerKind);
}

async function createPreferredTypeMateCompletion(document, position, config, participantNames, token) {
  const contextGeneration = inlineSubtitleContextGeneration;
  const documentVersion = typeof document.version === "number" ? document.version : -1;
  const lineText = document.lineAt(position.line).text;
  const linePrefix = lineText.slice(0, position.character);
  const lineSuffix = lineText.slice(position.character);
  const triggerKind = getInlineCompletionTriggerKind(linePrefix, participantNames, lineSuffix);
  clearInlineCompletionSuppressionIfAtBoundary(linePrefix);
  const suppressRejectedHang = suppressInlineCompletionUntilWordBoundary && !isInlineWordBoundaryPrefix(linePrefix);
  // At a word boundary, prefer sync so a live cue can seamlessly swap the hanging
  // next-word without going blank. Mid-word keeps the visible rebased ghost first,
  // unless the user already rejected that hang by typing a mismatch.
  if (triggerKind !== "none" && isInlineWordBoundaryPrefix(linePrefix)) {
    const immediateBoundary = createPreferredTypeMateCompletionSync(document, position, config, participantNames);
    if (immediateBoundary.completion.insertText) {
      return immediateBoundary;
    }
    const hangingBoundary = getVisibleInlineCompletionIfValid(document, position);
    if (hangingBoundary && hangingBoundary.insertText) {
      return { triggerKind, completion: hangingBoundary };
    }
  } else if (triggerKind !== "none" && !suppressRejectedHang) {
    const visibleCompletion = getVisibleInlineCompletionIfValid(document, position);
    if (visibleCompletion) {
      const name = triggerKind === "text" ? participantCompletionForPrefix(linePrefix, participantNames, config) : null;
      if (name?.overlapsHotstring) return { triggerKind, completion: name };
      return { triggerKind, completion: visibleCompletion };
    }
  }
  const immediate = createPreferredTypeMateCompletionSync(document, position, config, participantNames);
  // Prefetch keeps the cache warm. Never block ordinary typing on a forced VLC
  // round-trip when a local candidate is already available.
  if (immediate.triggerKind === "none" || immediate.completion.insertText) {
    return immediate;
  }
  const hangingAfterSync = getVisibleInlineCompletionIfValid(document, position);
  if (hangingAfterSync && hangingAfterSync.insertText) {
    return { triggerKind: immediate.triggerKind, completion: hangingAfterSync };
  }
  let subtitleContext;
  try {
    subtitleContext = await providerConfig.getCurrentSubtitleContextForAutocomplete(config, token);
  } catch {
    invalidateInlineSubtitleObservationAfterError(document, contextGeneration);
    return emptyPreferredCompletion(immediate.triggerKind);
  }
  if (inlineSubtitleContextGeneration !== contextGeneration || (token && token.isCancellationRequested)) {
    return emptyPreferredCompletion(immediate.triggerKind);
  }
  if (typeof document.version === "number" && documentVersion >= 0 && document.version !== documentVersion) {
    return emptyPreferredCompletion(immediate.triggerKind);
  }
  const observation = observeInlineSubtitleContext(document, subtitleContext);
  if (
    !observation.accepted ||
    subtitleContextStatus(subtitleContext) !== "matched" ||
    subtitleContext.words.length === 0
  ) {
    if (immediate.triggerKind === "blank") {
      const documentCompletion = createBlankLineInlineCompletion(
        document,
        position,
        linePrefix,
        participantNames,
        config,
        null,
      );
      if (documentCompletion.insertText) {
        return { triggerKind: immediate.triggerKind, completion: documentCompletion };
      }
    }
    return emptyPreferredCompletion(immediate.triggerKind);
  }
  const completion = createSubtitleInlineCompletionFromContext(
    immediate.triggerKind,
    subtitleContext,
    document,
    position,
    linePrefix,
    participantNames,
    config,
  );
  if (completion.insertText) {
    rememberStableSubtitleCompletion(document, position, linePrefix, completion);
  }
  return {
    triggerKind: immediate.triggerKind,
    completion,
  };
}

function emptyInlineCompletionList() {
  // Keep the suggest widget suppressed while TypeMate owns inline completions so
  // document/word-based ghosts cannot flash through SuggestWidgetAdapter.
  return { items: [], suppressSuggestions: true };
}

const TYPEMATE_INLINE_OFFER_MAX_CHARS = 48;

function clampInlineCompletionToSingleOffer(completion, triggerKind) {
  if (!completion || !completion.insertText) {
    return null;
  }

  const insertText =
    triggerKind === "blank"
      ? limitBlankLineInlineCompletion(completion.insertText)
      : limitSubtitleCompletionToSingleWord(completion.insertText);
  if (!insertText) {
    return null;
  }

  // Hard reject anything that still looks like a paragraph / document ghost.
  if (/[\r\n\u2028\u2029]/u.test(insertText)) {
    return null;
  }
  if (insertText.length > TYPEMATE_INLINE_OFFER_MAX_CHARS) {
    return null;
  }
  const lexicalWords = insertText.match(INLINE_COMPLETION_WORDS) || [];
  const maxWords = triggerKind === "blank" ? 2 : 1;
  if (lexicalWords.length === 0 || lexicalWords.length > maxWords) {
    return null;
  }
  if (
    triggerKind === "blank" &&
    lexicalWords.length === 2 &&
    !/^\s*[\p{L}\p{N}_]+(?:[’'`-][\p{L}\p{N}_]+)*:\s+/u.test(insertText)
  ) {
    return null;
  }

  const previousPrimary = String((completion.ghost && completion.ghost.primaryText) || completion.insertText || "");
  const secondaryText =
    insertText === previousPrimary || insertText === String(completion.insertText || "")
      ? String((completion.ghost && completion.ghost.secondaryText) || "")
      : "";

  return tagInlineCompletionMetadata({
    ...completion,
    insertText,
    completionText: insertText === completion.insertText
      ? completion.completionText
      : (completion.prefix ? `${completion.prefix}${insertText}` : insertText),
    ghost: {
      primaryText: insertText,
      secondaryText,
    },
  }, {
    subtitleSourceKey: completion.subtitleSourceKey,
    subtitleCueSignature: completion.subtitleCueSignature,
    subtitleContextSignature: completion.subtitleContextSignature,
    subtitleObservationRevision: completion.subtitleObservationRevision,
  });
}

async function provideSubtitleInlineCompletionItems(document, position, inlineContext, token) {
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("inlineAutocompleteEnabled", true)) {
    clearVisibleInlineCompletion();
    hideStaleInlineSuggestion();
    return emptyInlineCompletionList();
  }
  if (token && token.isCancellationRequested) {
    return emptyInlineCompletionList();
  }
  const currentPrefix = document.lineAt(position.line).text.slice(0, position.character);
  if (isPendingLineStartLabel(currentPrefix, config)) {
    clearInlineCompletionSignal();
    return emptyInlineCompletionList();
  }
  const documentVersion = typeof document.version === "number" ? document.version : -1;
  const activeEditor = vscode.window.activeTextEditor;
  const followsActiveCaret = activeEditor?.document === document &&
    activeEditor.selection?.active.line === position.line && activeEditor.selection.active.character === position.character;
  const participantNames = providerConfig.readParticipantNames();
  const result = await createPreferredTypeMateCompletion(document, position, config, participantNames, token);
  if (result.triggerKind === "text" && !result.completion.insertText && !token?.isCancellationRequested) {
    const suffix = await completeSubtitleWordAfterDifferentPrefix(document, position);
    if (suffix && completionMatchesLatestSubtitleObservation(suffix) &&
        !isHotstringAbbreviation(suffix.prefix, providerConfig.readEnabledHotstringAbbreviations())) {
      result.completion = withGhostPreview(suffix, suffix.insertText);
    }
  }
  if (token && token.isCancellationRequested) {
    return emptyInlineCompletionList();
  }
  if (typeof document.version === "number" && documentVersion >= 0 && document.version !== documentVersion) {
    return emptyInlineCompletionList();
  }
  if (followsActiveCaret && (vscode.window.activeTextEditor !== activeEditor ||
    activeEditor.selection?.active.line !== position.line || activeEditor.selection.active.character !== position.character)) {
    return emptyInlineCompletionList();
  }
  if (result.triggerKind === "none") {
    clearInlineCompletionSignal();
    clearVisibleInlineCompletion({ hideSuggestion: false });
    return emptyInlineCompletionList();
  }
  const hangingVisible = getVisibleInlineCompletionIfValid(document, position);
  const linePrefix = document.lineAt(position.line).text.slice(0, position.character);
  const completion = clampInlineCompletionToSingleOffer(result.completion, result.triggerKind);
  if (!completion || !completion.insertText) {
    // Playback / empty recompute must never blank a hanging Tab-armed offer.
    if (hangingVisible && hangingVisible.insertText) {
      return presentTypeMateInlineOffer(document, position, linePrefix, hangingVisible);
    }
    clearInlineCompletionSignal();
    clearVisibleInlineCompletion({ hideSuggestion: false });
    return emptyInlineCompletionList();
  }
  // Absolute last gate: never publish a multi-word / multi-line InlineCompletionItem.
  const offeredText =
    result.triggerKind === "blank"
      ? limitBlankLineInlineCompletion(completion.insertText)
      : limitSubtitleCompletionToSingleWord(completion.insertText);
  if (!offeredText) {
    if (hangingVisible && hangingVisible.insertText) {
      return presentTypeMateInlineOffer(document, position, linePrefix, hangingVisible);
    }
    clearInlineCompletionSignal();
    clearVisibleInlineCompletion({ hideSuggestion: false });
    return emptyInlineCompletionList();
  }
  if (offeredText !== completion.insertText) {
    const previousPrimary = String(completion.insertText || "");
    completion.insertText = offeredText;
    completion.completionText = completion.prefix ? `${completion.prefix}${offeredText}` : offeredText;
    completion.ghost = {
      primaryText: offeredText,
      secondaryText:
        offeredText === previousPrimary ? String((completion.ghost && completion.ghost.secondaryText) || "") : "",
    };
  }
  return presentTypeMateInlineOffer(document, position, linePrefix, completion);
}

function presentTypeMateInlineOffer(document, position, linePrefix, completion) {
  const item = createTypeMateInlineCompletionItem(document, position, linePrefix, completion);
  if (!item) {
    clearInlineCompletionSignal();
    clearVisibleInlineCompletion({ hideSuggestion: false });
    return emptyInlineCompletionList();
  }
  rememberVisibleInlineCompletion(document, position, linePrefix, completion);
  const observation = latestInlineSubtitleObservation;
  const job = subtitleContextStatus(observation) === "matched" &&
    completion.subtitleSourceKey === subtitleContextSourceKey(observation) ? observation.job : null;
  providerConfig.rememberSubtitleCorrectionOffer(document, visibleInlineCompletion, job);
  armTabInlineCompletion(document, position, linePrefix, completion);
  publishInlineCompletionSignal(completion);
  // Native editor ghost (default grey). Custom green/grey decorations fought Tab
  // accept and painted a second layer over InlineCompletionItem.
  return { items: [item], suppressSuggestions: true };
}

function onAcceptedSubtitleCompletion(offer) {
  const editor = vscode.window.activeTextEditor;
  if (
    !editor ||
    !offer ||
    editor.document.uri.scheme !== "file" ||
    editor.selections.length !== 1 ||
    !editor.selection.isEmpty ||
    editor.document.version !== offer.documentVersion + 1 ||
    documentInlineCompletionCacheKey(editor.document) !== offer.documentKey
  ) {
    return false;
  }

  const end = editor.selection.active;
  if (end.line !== offer.line || end.character !== offer.character + offer.insertText.length) {
    return false;
  }

  const start = new vscode.Position(offer.line, offer.character);
  if (editor.document.getText(new vscode.Range(start, end)) !== offer.insertText) {
    return false;
  }

  // Acceptance is final. The current VLC state only affects the next offer.
  const context = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus() || latestInlineSubtitleObservation;
  if (rememberPausedSubtitleChain(editor.document, end, offer, context)) {
    stableInlineSubtitleCompletion = null;
  }
  require("./editor-event-handlers").revealTranscriptCaret(editor);
  clearVisibleInlineCompletion({ hideSuggestion: false });
  scheduleInlineCompletionTrigger(editor.document, { immediate: true });
  return true;
}

async function validateVisibleInlineCompletionForCurrentMedia(document, position, completion) {
  if (!completion || !completion.insertText) {
    return false;
  }
  if (!completion.subtitleSourceKey) {
    return true;
  }
  // Explicit TypeMate shortcuts check the source before they edit the document.
  const hotContext = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus();
  if (subtitleContextStatus(hotContext) === "matched") {
    return completionMatchesSubtitleContextCue(completion, hotContext);
  }
  const contextGeneration = inlineSubtitleContextGeneration;
  try {
    const config = vscode.workspace.getConfiguration("typemate");
    const subtitleContext = await providerConfig.getCurrentSubtitleContextForAutocomplete(config, null);
    if (inlineSubtitleContextGeneration !== contextGeneration) {
      return true;
    }
    if (subtitleContextStatus(subtitleContext) !== "matched") {
      return true;
    }
    return completionMatchesAcceptedSubtitleObservation(document, completion, subtitleContext);
  } catch {
    return true;
  }
}

function hideStaleInlineSuggestion() {
  try {
    const hide = vscode.commands.executeCommand("editor.action.inlineSuggest.hide");
    if (hide && typeof hide.catch === "function") {
      hide.catch(() => {});
    }
  } catch {
    // Older editors may not expose the hide command.
  }
}

function createTypeMateInlineCompletionItem(document, position, linePrefix, completion) {
  const remainder = String((completion && completion.insertText) || "");
  if (!remainder || !document || !position) {
    return null;
  }

  const current = currentInlineWord(linePrefix);
  const fullText = String(
    (completion && completion.completionText) || (current.word ? `${current.word}${remainder}` : remainder),
  );
  // Cover the typed prefix so the editor keeps one stable ghost while the word grows,
  // instead of destroying a zero-width remainder ghost on every keystroke.
  const useWordRange =
    !completion.appendOnly &&
    !!current.word &&
    Number.isInteger(current.start) &&
    current.start >= 0 &&
    !!fullText &&
    completionsStartWithSameText(fullText, current.word);
  const range = useWordRange
    ? new vscode.Range(new vscode.Position(position.line, current.start), position)
    : new vscode.Range(position, position);
  const offered = useWordRange ? fullText : remainder;
  const insertText = completion.subtitleSourceKey
    ? normalizeSubtitleSuggestionSpacing(offered, linePrefix.slice(0, range.start.character),
       document.lineAt(position.line).text.slice(position.character), { keepTrailingComma: true })
    : offered;
  if (!insertText.trim()) return null;
  const item = new vscode.InlineCompletionItem(insertText, range);
  if (completion.subtitleSourceKey) {
    item.command = {
      command: "typemate.onAcceptedSubtitleCompletion",
      title: "Continue TypeMate subtitle completion",
      arguments: [
        {
          documentKey: documentInlineCompletionCacheKey(document),
          documentVersion: document.version,
          line: position.line,
          character: useWordRange ? current.start : position.character,
          insertText,
          subtitleSourceKey: completion.subtitleSourceKey,
        },
      ],
    };
  }
  return item;
}

function updateTypeMateGhostSuggestion() {
  if (ghostSuggestionRefreshBlock) {
    return;
  }
  // Ghost text comes from InlineCompletionItem; no custom decoration layer.
  clearTypeMateGhostSuggestion();
}

function clearTypeMateGhostSuggestion() {}

function hasPotentialTypeMateSubtitleContext(document) {
  const hotContext = providerConfig.getCurrentSubtitleContextFromCachedVlcStatus();
  observeInlineSubtitleContext(document, hotContext);
  return !!getCachedInlineSubtitleContext(document);
}

module.exports = {
  INLINE_COMPLETION_CONTEXT_CACHE_MS,
  INLINE_COMPLETION_PREFETCH_INTERVAL_MS,
  INLINE_COMPLETION_PREFETCH_PAUSED_MS,
  INLINE_COMPLETION_PREFETCH_UNAVAILABLE_MS,
  INLINE_COMPLETION_PREFETCH_UNFOCUSED_MS,
  INLINE_COMPLETION_TRIGGER_DEBOUNCE_MS,
  INLINE_COMPLETION_TRIGGER_MIN_INTERVAL_MS,
  configureInlineCompletionProvider,
  disposeInlineCompletionProvider,
  clearInlineSubtitleContext,
  clearInlineCompletionCaches,
  clearVisibleInlineCompletion,
  registerTypeMateInlineCompletionProvider,
  startInlineCompletionPrefetch,
  updateInlineCompletionPrefetch,
  scheduleInlineCompletionTrigger,
  inlineEditorTextSnapshot,
  shouldTriggerInlineCompletionForEditor,
  inlineSubtitleContextSignature,
  subtitleCueSignature,
  hasSubtitleContextWords,
  isLiveSubtitleContextNewer,
  orderedSubtitleContexts,
  subtitleContextStatus,
  subtitleContextMediaIdentity,
  subtitleContextSourceKey,
  subtitleContextObservationRevision,
  isAuthoritativeSubtitleContext,
  observeInlineSubtitleContext,
  invalidateInlineSubtitleObservationAfterError,
  completionMatchesSubtitleContextCue,
  completionMatchesAcceptedSubtitleObservation,
  shouldTriggerTypeMateInlineCompletion,
  hasImmediateTypeMateInlineCompletion,
  documentInlineCompletionCacheKey,
  rememberInlineSubtitleContext,
  getCachedInlineSubtitleContext,
  createSubtitleInlineCompletionFromContext,
  tagSubtitleCompletion,
  currentInlineWord,
  stableSubtitleCompletionForPrefix,
  rememberVisibleInlineCompletion,
  armTabInlineCompletion,
  getTabArmedInlineCompletionIfValid,
  getVisibleInlineCompletionIfValid,
  resolveCurrentSubtitleCueCompletion,
  getSubtitleTypoCorrectionPlan,
  reconcileVisibleInlineCompletionForSelection,
  completionMatchesLatestSubtitleObservation,
  remainderAfterMatchingPrefix,
  emptyPreferredCompletion,
  prearmNextVisibleInlineCompletionAfterAccept,
  createPreferredTypeMateCompletionSync,
  createPreferredTypeMateCompletion,
  provideSubtitleInlineCompletionItems,
  createTypeMateInlineCompletionItem,
  onAcceptedSubtitleCompletion,
  validateVisibleInlineCompletionForCurrentMedia,
  updateTypeMateGhostSuggestion,
  clearTypeMateGhostSuggestion,
  blockTypeMateGhostSuggestionRefresh,
  unblockTypeMateGhostSuggestionRefresh,
  hasPotentialTypeMateSubtitleContext,
};
