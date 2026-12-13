const vscode = require("vscode");
const {
  isTypingCorrectionBusy,
  isTypingCorrectionFlagActive,
  getSingleInsertChangeEditorContext,
  applyDocumentReplacePlan,
  createTypingCorrectionFlagSetter,
  typingChangeTime,
  typingSpaceInput,
  isUndoChange,
  isRestoredWordAtBoundary,
  enqueueTypingCorrectionTask,
} = require("./typing-corrections");
const { createLineStartSpeakerRoleExpansionPlan } = require("./speaker-role-expansion");
const {
  createRussianQuoteCorrectionPlan,
  createRussianInnerQuoteNormalizationPlan,
  shouldApplyRussianQuoteCorrection,
} = require("./russian-quotes");
const { createAdjacentTimecodeIntervalPlan } = require("./adjacent-timecodes");
const {
  createDoubleSpaceCommaPlan,
  createDoubleSpaceCommaCandidateAfterHotstringExpansion,
  isMatchingDoubleSpaceCommaCandidate,
} = require("./double-space-comma");
const { readEnabledHotstringSuggestions, readEnabledHotstringTitleWords } = require("./hotstring-catalog");
const {
  findExactHotstringSuggestionForWord,
  formatHotstringExpansionReplacement,
  canExpandHotstringBeforeWord,
  createHotstringExpansionPlan,
} = require("./hotstring-expansion");
const {
  createCapitalizationCorrectionPlan,
  capitalizationCorrectionOptions,
  createCapitalizationExceptionMap,
} = require("./capitalization-correction");
const { correctSentenceInitialWord } = require("./capitalization-word-rules");
const {
  capitalizationDocumentKey,
  isCapitalizationCorrectionSuppressed,
  rememberCapitalizationCorrectionSuppression,
} = require("./capitalization-suppressions");
const { participantSuggestionNames, getCurrentWordPrefix } = require("./subtitle-autocomplete");
const { createEmDashCorrectionPlan } = require("./em-dash-correction");
const { createParagraphEndPeriodPlan } = require("./paragraph-punctuation-problems");
const { createEllipsisCorrectionPlan } = require("./ellipsis-correction");
const {
  createHyphenCorrectionPlan,
  isHyphenCorrectionFeatureEnabled,
  prepareHyphenCorrectionPlanForCurrentDocument,
} = require("./hyphen-correction");
const { createPunctuationSpacingCorrectionPlan, createTypedPunctuationPlan } = require("./punctuation-spacing");
const {
  readHyphenSuffixRulesFromDisk,
  readHyphenWordsFromDisk,
  readHyphenInstantWordsFromDisk,
  readProtectedInstantHyphenPrefixes,
} = require("./hyphen-resources");
const { isWordCharacter } = require("./text-char-utils");
const { createWrongLayoutCorrectionPlan, wrongLayoutCandidateAtBoundary } = require("./wrong-layout-correction");
const { createRememberedSpellingPlan, createUniqueRussianSpellingPlan } = require("./russian-spelling-problems");
const { readSpellingReplacements } = require("./spelling-replacements");
const { correctionReplacementFeedback, showCorrectionMessage } = require("./sage-autocorrect-feedback");

const DOUBLE_SPACE_COMMA_TIMEOUT_MS = 650;
const HYPHEN_INSTANT_APPLY_DELAY_MS = 35;
const previousLayoutCorrectionByDocument = new WeakMap();

let handlersConfig = {
  readParticipantNames: () => [],
  readEnabledHotstringAbbreviations: () => [],
  clearInlineCompletionSignal: () => {},
  clearTypeMateGhostSuggestion: () => {},
  clearVisibleInlineCompletion: () => {},
  updateHotstringHintUi: () => {},
  scheduleInlineCompletionTrigger: () => {},
  getSubtitleTypoCorrectionPlan: () => null,
};

let isFormattingTimecodeInterval = false;
let doubleSpaceCommaCandidate = null;
let hyphenCorrectionGeneration = 0;
let pendingHyphenDeferTimer = null;

function configureTypingCorrectionHandlers(config = {}) {
  handlersConfig = { ...handlersConfig, ...config };
}

function clearPendingHyphenDeferTimer() {
  if (pendingHyphenDeferTimer) {
    clearTimeout(pendingHyphenDeferTimer);
    pendingHyphenDeferTimer = null;
  }
}

function resetDoubleSpaceCommaCandidate() {
  doubleSpaceCommaCandidate = null;
}

function rememberDoubleSpaceCommaCandidate(document, change, candidate) {
  doubleSpaceCommaCandidate = candidate ? { ...candidate, document, generation: typingSpaceInput(change)?.generation } : null;
}

function rebaseDoubleSpaceCommaCandidate(document, line, oldSpace, newSpace, lineText) {
  const candidate = doubleSpaceCommaCandidate;
  if (
    !candidate || candidate.line !== line || candidate.spaceStartCharacter !== oldSpace ||
    candidate.document !== document
  ) {
    return;
  }
  if (lineText[newSpace] !== " ") {
    doubleSpaceCommaCandidate = null;
    return;
  }
  doubleSpaceCommaCandidate = {
    ...candidate,
    character: candidate.character + newSpace - oldSpace,
    spaceStartCharacter: newSpace,
    contextBeforeSpace: lineText.slice(0, newSpace),
  };
}

function armDoubleSpaceCommaAfterWordCorrection(document, change, plan, config) {
  if (change.text !== " " || !config.get("doubleSpaceCommaEnabled", true)) {
    resetDoubleSpaceCommaCandidate();
    return;
  }
  const { line, character } = change.range.start;
  const space = character + plan.replacement.length - (plan.end.character - plan.start.character);
  const arm = createDoubleSpaceCommaPlan(document,
    { ...change, range: { start: { line, character: space } } }, null, typingChangeTime(change));
  rememberDoubleSpaceCommaCandidate(document, change, arm?.candidate);
}

function withSentenceInitialCapitalization(document, plan, config = vscode.workspace.getConfiguration("typemate")) {
  if (!document || !plan || !plan.replacement || !plan.start || !plan.end || plan.start.line !== plan.end.line) {
    return plan;
  }
  if (!config.get("capitalizationCorrectionEnabled", true)) {
    return plan;
  }
  if (capitalizationCorrectionOptions(config).sentenceStarts === false) {
    return plan;
  }
  const match = String(plan.replacement || "").match(/^([\p{L}]+(?:[’'`-][\p{L}]+)*)([\s\S]*)$/u);
  if (!match) {
    return plan;
  }
  const lineText = String(document.lineAt(plan.start.line).text || "");
  const prefix = lineText.slice(0, plan.start.character);
  const correctedWord = correctSentenceInitialWord(match[1], prefix, handlersConfig.readParticipantNames());
  if (correctedWord === match[1]) {
    return plan;
  }
  return {
    ...plan,
    replacement: `${correctedWord}${match[2] || ""}`,
  };
}

function isHotstringExpansionEnabled(config = vscode.workspace.getConfiguration("typemate")) {
  return config.get("hotstringExpansionEnabled", true);
}

function buildHotstringExpansionCapitalizationOptions(config = vscode.workspace.getConfiguration("typemate")) {
  const participantNames = handlersConfig.readParticipantNames();
  return {
    capitalizationCorrectionEnabled: config.get("capitalizationCorrectionEnabled", true),
    capitalizationCorrectionOptions: capitalizationCorrectionOptions(config),
    capitalizationExceptions: createCapitalizationExceptionMap(config.get("capitalizationExceptions", [])),
    speakerNames: participantNames,
    nameCandidates: participantSuggestionNames(participantNames),
  };
}

function afterHotstringExpansionApplied(editor, plan, spaceChange) {
  afterTypingTextMutation(editor);
  handlersConfig.updateHotstringHintUi();
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("doubleSpaceCommaEnabled", true)) {
    return;
  }
  if (!spaceChange) return;
  const typedSpaceAt = typingChangeTime(spaceChange);
  const candidate = createDoubleSpaceCommaCandidateAfterHotstringExpansion(editor.document, plan, typedSpaceAt);
  if (candidate) rememberDoubleSpaceCommaCandidate(editor.document, spaceChange, candidate);
}

function afterTypingTextMutation(editor) {
  handlersConfig.clearInlineCompletionSignal();
  handlersConfig.clearVisibleInlineCompletion();
  handlersConfig.clearTypeMateGhostSuggestion();
  if (editor && editor.document) {
    handlersConfig.scheduleInlineCompletionTrigger(editor.document, { immediate: true });
  }
}

async function applySubtitleTypoCorrection(event, subtitleCorrection) {
  if (!subtitleCorrection?.automaticTypo || isTypingCorrectionBusy() || isUndoChange(event)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const { document, change, editor } = context;
  const config = vscode.workspace.getConfiguration("typemate", document);
  if (!config.get("russianSpellingEnabled", true)) return false;
  const plan = withSentenceInitialCapitalization(document,
    await handlersConfig.getSubtitleTypoCorrectionPlan(subtitleCorrection), config);
  if (!plan || getSingleInsertChangeEditorContext(event)?.editor !== context.editor || isTypingCorrectionBusy()) {
    return false;
  }
  return applyDocumentReplacePlan(editor, plan, {
    wordCorrection: true,
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: false,
    afterApplied: () => {
      armDoubleSpaceCommaAfterWordCorrection(document, change, plan, config);
      const feedback = correctionReplacementFeedback(subtitleCorrection.typed, plan.replacement, undefined,
        { editor, start: plan.start, version: document.version });
      if (feedback) showCorrectionMessage(document, feedback);
      afterTypingTextMutation(editor);
    },
  });
}

async function applyRememberedSpellingCorrection(event) {
  if (event?.reason !== undefined || isTypingCorrectionBusy()) return false;
  const context = getSingleInsertChangeEditorContext(event);
  if (!context || !/^(?:[ .,!…?;]|\r?\n[ \t]*)$/u.test(context.change.text)) return false;
  const { document, change, editor } = context;
  const { line, character } = change.range.start;
  const config = vscode.workspace.getConfiguration("typemate");
  const plan = withSentenceInitialCapitalization(document,
    createRememberedSpellingPlan(document, line, character, change.text, readSpellingReplacements()), config);
  if (!plan) return false;
  return applyDocumentReplacePlan(editor, plan, {
    wordCorrection: true,
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: false,
    afterApplied: () => {
      armDoubleSpaceCommaAfterWordCorrection(document, change, plan, config);
      afterTypingTextMutation(editor);
    },
  });
}

async function applyUniqueSpellingCorrection(event) {
  if (event?.reason !== undefined || isTypingCorrectionBusy()) return false;
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) return false;
  const { document, change, editor } = context;
  const config = vscode.workspace.getConfiguration("typemate", document);
  if (!config.get("russianSpellingEnabled", true)) return false;
  const { line, character } = change.range.start;
  const plan = withSentenceInitialCapitalization(document,
    createUniqueRussianSpellingPlan(document, line, character, change.text), config);
  if (!plan) return false;
  return applyDocumentReplacePlan(editor, plan, {
    wordCorrection: true,
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: false,
    afterApplied: () => {
      armDoubleSpaceCommaAfterWordCorrection(document, change, plan, config);
      const feedback = correctionReplacementFeedback(plan.original, plan.replacement, undefined,
        { editor, start: plan.start, version: document.version });
      if (feedback) showCorrectionMessage(document, feedback);
      afterTypingTextMutation(editor);
    },
  });
}

async function applyWrongLayoutCorrection(event, _subtitleCorrection, candidate) {
  if (!candidate || isTypingCorrectionBusy() ||
      !vscode.workspace.getConfiguration("typemate").get("wrongLayoutCorrectionEnabled", true)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context || isRestoredWordAtBoundary(context.document, { line: candidate.line, character: candidate.end })) {
    return false;
  }
  const { document, editor } = context;
  const plan = createWrongLayoutCorrectionPlan(document, candidate, previousLayoutCorrectionByDocument.get(document), {
    isCatalogTitleWord: (word) => readEnabledHotstringTitleWords().has(word),
  });
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(editor, plan, {
    wordCorrection: true,
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: false,
    afterApplied: () => {
      if (candidate.delimiter === " ") {
        const { line, character } = candidate;
        rebaseDoubleSpaceCommaCandidate(document, line, character, character, document.lineAt(line).text);
      }
      previousLayoutCorrectionByDocument.set(document, { line: candidate.line, character: candidate.start, word: candidate.replacement });
      afterTypingTextMutation(editor);
    },
  });
}

async function applyLineStartSpeakerRoleExpansion(event) {
  if (isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  if (isUndoChange(event)) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("expandSpeakerRolesOnBlankLine", true)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const plan = createLineStartSpeakerRoleExpansionPlan(context.document, context.change);
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    wordCorrection: true,
    undoStopBefore: true,
    undoStopAfter: true,
    revealCursor: true,
    afterApplied: (editor) => {
      afterTypingTextMutation(editor);
    },
  });
}

async function applyRussianQuoteCorrection(event) {
  if (isTypingCorrectionBusy("russianQuoteInner") || isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("russianQuoteCorrectionEnabled", true)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const plan = createRussianQuoteCorrectionPlan(context.document, context.change);
  if (!plan || !shouldApplyRussianQuoteCorrection()) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    setApplyingFlag: createTypingCorrectionFlagSetter("russianQuote"),
    afterApplied: afterTypingTextMutation,
  });
}

async function applyRussianInnerQuoteNormalization(event) {
  if (isTypingCorrectionBusy("russianQuoteInner") || isTypingCorrectionBusy("russianQuote") || !event || isUndoChange(event)) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("russianQuoteCorrectionEnabled", true)) {
    return false;
  }
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document !== event.document) {
    return false;
  }

  const lineNumbers = new Set();
  for (const change of event.contentChanges) {
    if (!change || !change.range) {
      continue;
    }
    lineNumbers.add(change.range.start.line);
    lineNumbers.add(change.range.end.line);
  }

  let changed = false;
  for (const lineNumber of lineNumbers) {
    const plan = createRussianInnerQuoteNormalizationPlan(editor.document, lineNumber);
    if (!plan) {
      continue;
    }
    if (!shouldApplyRussianQuoteCorrection()) {
      return changed;
    }
    const cursor = editor.selection.active;
    const keepCursor =
      cursor.line === lineNumber
        ? {
            line: cursor.line,
            character: cursor.character,
          }
        : null;
    const applied = await applyDocumentReplacePlan(editor, plan, {
      setApplyingFlag: createTypingCorrectionFlagSetter("russianQuoteInner"),
      moveCursor: Boolean(keepCursor),
      cursor: keepCursor,
      afterApplied: afterTypingTextMutation,
    });
    changed = changed || applied;
  }
  return changed;
}

async function formatAdjacentTimecodes(event) {
  if (isFormattingTimecodeInterval || !event || event.contentChanges.length !== 1 || isUndoChange(event)) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("formatAdjacentTimecodes", true)) {
    return false;
  }
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document !== event.document) {
    return false;
  }
  const change = event.contentChanges[0];
  if (!change.text || !change.text.endsWith(")") || change.text.includes("\n") || change.text.includes("\r")) {
    return false;
  }
  const endLine = change.range.start.line;
  const endCharacter = change.range.start.character + change.text.length;
  const linePrefix = event.document.lineAt(endLine).text.slice(0, endCharacter);
  const plan = createAdjacentTimecodeIntervalPlan(linePrefix, endLine, endCharacter);
  if (!plan) {
    return false;
  }
  isFormattingTimecodeInterval = true;
  try {
    return await applyDocumentReplacePlan(editor, plan, {
      undoStopBefore: false,
      undoStopAfter: true,
      revealCursor: true,
    });
  } finally {
    isFormattingTimecodeInterval = false;
  }
}

async function applyDoubleSpaceComma(event) {
  // Never gate on other corrections' busy flags — that drops the first Space arm
  // while hyphen/hotstring edits finish and makes comma "randomly" stop working.
  if (isTypingCorrectionFlagActive("doubleSpaceComma")) {
    return false;
  }
  if (!event || event.contentChanges.length !== 1 || event.reason !== undefined) {
    resetDoubleSpaceCommaCandidate();
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const commaEnabled = config.get("doubleSpaceCommaEnabled", true);
  const context = getSingleInsertChangeEditorContext(event);
  const change = (context && context.change) || event.contentChanges[0];
  const document = (context && context.document) || event.document;
  if (!change || !document) {
    resetDoubleSpaceCommaCandidate();
    return false;
  }
  const now = typingChangeTime(change);
  const spaceInput = typingSpaceInput(change);
  const candidate = doubleSpaceCommaCandidate;
  const previousCandidate = candidate?.document === document && candidate.generation === spaceInput?.generation
    ? candidate : null;
  const { line: spaceLine, character: spaceCharacter } = change.range.start;
  const restoredWord = change.text === " " && isRestoredWordAtBoundary(document, change.range.start);
  const rememberedPlan = !restoredWord && change.text === " " && spaceCharacter > 0 &&
    document.lineAt(spaceLine).text.slice(spaceCharacter - 1, spaceCharacter + 1) === "  "
    ? withSentenceInitialCapitalization(document,
      createRememberedSpellingPlan(document, spaceLine, spaceCharacter - 1, " ", readSpellingReplacements()), config)
    : null;
  const suggestions = restoredWord || rememberedPlan ? null : readEnabledHotstringSuggestions();
  // Hotstring expansion (and other multi-char edits) must not wipe the
  // candidate armed by afterHotstringExpansionApplied — otherwise the next
  // quick space only re-arms instead of inserting ", ".
  if (!context || change.text !== " ") {
    const keepPlan = createDoubleSpaceCommaPlan(
      document,
      change,
      previousCandidate,
      now,
      DOUBLE_SPACE_COMMA_TIMEOUT_MS,
      {
        hotstringSuggestions: suggestions,
      },
    );
    if (keepPlan && keepPlan.kind === "keep") {
      return false;
    }
    resetDoubleSpaceCommaCandidate();
    return false;
  }
  const plan = createDoubleSpaceCommaPlan(
    document,
    change,
    previousCandidate,
    now,
    DOUBLE_SPACE_COMMA_TIMEOUT_MS,
    {
      hotstringSuggestions: suggestions,
      allowComma: commaEnabled,
      followingSpacesAtInput: spaceInput?.followingSpaces,
    },
  );
  if (!plan) {
    resetDoubleSpaceCommaCandidate();
    return false;
  }
  if (plan.kind === "arm") {
    rememberDoubleSpaceCommaCandidate(document, change, plan.candidate);
    return false;
  }
  if (plan.kind === "keep") {
    return false;
  }
  if (!context || !context.editor) {
    // Keep the armed/replace intent; a transient non-empty selection must not
    // permanently kill double-space comma for the rest of the session.
    return false;
  }
  // If the first edit lost a race with typing, apply the word and comma together.
  // Hotstring expansion owns its own replacement range.
  const { line, character } = plan.start;
  let layoutCandidate;
  let layoutPlan;
  if (!restoredWord && !rememberedPlan && plan.replacement === ", " && change.range.start.character === character + 1 &&
      config.get("wrongLayoutCorrectionEnabled", true)) {
    layoutCandidate = wrongLayoutCandidateAtBoundary(document, line, character, " ");
    layoutPlan = createWrongLayoutCorrectionPlan(document, layoutCandidate, previousLayoutCorrectionByDocument.get(document), {
      isCatalogTitleWord: (word) => readEnabledHotstringTitleWords().has(word),
      allowStandaloneUp: isMatchingDoubleSpaceCommaCandidate(
        document, change.range.start, previousCandidate, now, DOUBLE_SPACE_COMMA_TIMEOUT_MS,
      ),
    });
  }
  const wordPlan = plan.replacement === ", " ? rememberedPlan || layoutPlan : null;
  const replacementPlan = wordPlan ? {
    ...plan,
    start: wordPlan.start,
    replacement: wordPlan.replacement + document.lineAt(line).text.slice(wordPlan.end.character, character) + plan.replacement,
    cursor: { ...plan.cursor, character: plan.cursor.character + wordPlan.replacement.length - (wordPlan.end.character - wordPlan.start.character) },
  } : plan;
  // If this collapse races with the next key, the original space run still exists.
  rememberDoubleSpaceCommaCandidate(document, change, plan.candidate && { ...plan.candidate, character: spaceCharacter + 1 });
  // Stale hanging ghosts / Tab-arm ranges from before the comma replace can yank
  // the caret back to the previous word start on the next keystroke.
  handlersConfig.clearInlineCompletionSignal();
  handlersConfig.clearVisibleInlineCompletion();
  handlersConfig.clearTypeMateGhostSuggestion();
  return applyDocumentReplacePlan(context.editor, replacementPlan, {
    wordCorrection: true,
    setApplyingFlag: createTypingCorrectionFlagSetter("doubleSpaceComma"),
    // Fast typing after the second Space must not be yanked back to the ", " landing spot.
    preserveCaretIfAhead: true,
    afterApplied: (editor) => {
      if (plan.candidate) rememberDoubleSpaceCommaCandidate(document, change, plan.candidate);
      if (layoutPlan) {
        previousLayoutCorrectionByDocument.set(document, {
          line: layoutCandidate.line, character: layoutCandidate.start, word: layoutCandidate.replacement,
        });
      }
      handlersConfig.scheduleInlineCompletionTrigger(editor.document, { immediate: true });
    },
  });
}

async function applyPunctuationSpacingCorrection(event) {
  if (isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  if (isUndoChange(event)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const plan = createPunctuationSpacingCorrectionPlan(context.document, context.change, {
    repairSentenceEnd: event.reason === undefined && isLivePunctuationEnabled(context.document),
  });
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    setApplyingFlag: createTypingCorrectionFlagSetter("punctuationSpacing"),
    afterApplied: afterTypingTextMutation,
  });
}

async function applyEllipsisCorrection(event) {
  if (isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  if (isUndoChange(event)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const plan = createEllipsisCorrectionPlan(context.document, context.change,
    event.reason === undefined && isLivePunctuationEnabled(context.document));
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    setApplyingFlag: createTypingCorrectionFlagSetter("ellipsis"),
    afterApplied: afterTypingTextMutation,
  });
}

function isLivePunctuationEnabled(document) {
  return (document.languageId === "plaintext" || document.languageId === "srt") &&
    vscode.workspace.getConfiguration("typemate", document).get("typingPunctuationEnabled", true);
}

async function applyTypedPunctuation(event) {
  if (!event || event.reason !== undefined || isTypingCorrectionBusy()) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event, { requireSingleCharInsert: true });
  if (!context || !isLivePunctuationEnabled(context.document)) {
    return false;
  }
  const { editor, document, change } = context;
  const plan = createTypedPunctuationPlan(document, change);
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(editor, plan, {
    setApplyingFlag: createTypingCorrectionFlagSetter("punctuationSpacing"),
    moveCursor: false,
    afterApplied: afterTypingTextMutation,
  });
}

async function applyHotstringExpansion(event) {
  if (isTypingCorrectionBusy("hotstring") || !event || event.contentChanges.length !== 1) {
    return false;
  }
  if (isUndoChange(event)) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!isHotstringExpansionEnabled(config)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context || !context.change.text) {
    return false;
  }
  const plan = createHotstringExpansionPlan(
    context.document,
    context.change,
    readEnabledHotstringSuggestions(),
    buildHotstringExpansionCapitalizationOptions(config),
  );
  if (!plan) {
    return false;
  }
  const planLineText = String(context.document.lineAt(plan.start.line).text || "");
  const originalText = planLineText.slice(plan.start.character, plan.end.character);
  if (plan.expectedOriginal && originalText !== plan.expectedOriginal) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    wordCorrection: true,
    setApplyingFlag: createTypingCorrectionFlagSetter("hotstring"),
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: plan.cursor.line === plan.start.line,
    revealCursor: true,
    afterApplied: (editor) => afterHotstringExpansionApplied(
      editor, plan, context.change.text === " " ? context.change : undefined,
    ),
  });
}

async function applyHotstringExpansionAtPosition(editor, position) {
  if (!editor || !position) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!isHotstringExpansionEnabled(config)) {
    return false;
  }
  const lineText = editor.document.lineAt(position.line).text;
  const prefixBeforeBoundary = lineText.slice(0, position.character);
  const typed = getCurrentWordPrefix(prefixBeforeBoundary);
  if (!typed) {
    return false;
  }
  const suggestions = readEnabledHotstringSuggestions();
  const suggestion = findExactHotstringSuggestionForWord(typed, suggestions);
  if (!suggestion || !suggestion.replacement) {
    return false;
  }
  if (!canExpandHotstringBeforeWord(prefixBeforeBoundary, typed, suggestion)) {
    return false;
  }
  const abbrStart = prefixBeforeBoundary.length - typed.length;
  const capitalizationOptions = buildHotstringExpansionCapitalizationOptions(config);
  const replacement = formatHotstringExpansionReplacement(suggestion, " ", {
    ...capitalizationOptions,
    prefixBeforeAbbr: prefixBeforeBoundary.slice(0, abbrStart),
    typed,
  });
  return applyDocumentReplacePlan(
    editor,
    {
      start: { line: position.line, character: abbrStart },
      end: { line: position.line, character: position.character },
      replacement,
      typed,
      cursor: { line: position.line, character: abbrStart + replacement.length },
    },
    {
      setApplyingFlag: createTypingCorrectionFlagSetter("hotstring"),
      undoStopBefore: true,
      undoStopAfter: true,
      revealCursor: true,
      afterApplied: afterHotstringExpansionApplied,
    },
  );
}

async function applyCapitalizationCorrection(event) {
  if (isTypingCorrectionBusy("capitalization") || !event || event.contentChanges.length !== 1) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("capitalizationCorrectionEnabled", true)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event, { requireSingleCharInsert: true });
  if (!context) {
    return false;
  }
  const participantNames = handlersConfig.readParticipantNames();
  const plan = createCapitalizationCorrectionPlan(context.document, context.change, {
    speakerNames: participantNames,
    nameCandidates: participantSuggestionNames(participantNames),
    correctionOptions: capitalizationCorrectionOptions(config),
    capitalizationExceptions: createCapitalizationExceptionMap(config.get("capitalizationExceptions", [])),
    hotstringAbbreviations: handlersConfig.readEnabledHotstringAbbreviations(),
  });
  if (!plan) {
    return false;
  }
  const planLineText = String(context.document.lineAt(plan.start.line).text || "");
  const originalText = planLineText.slice(plan.start.character, plan.end.character);
  const documentKey = capitalizationDocumentKey(context.document);
  if (isCapitalizationCorrectionSuppressed(documentKey, plan, originalText, planLineText)) {
    return false;
  }
  const currentLineText = String(context.editor.document.lineAt(plan.start.line).text || "");
  const currentOriginal = currentLineText.slice(plan.start.character, plan.end.character);
  if (plan.expectedOriginal && currentOriginal !== plan.expectedOriginal) {
    return false;
  }
  const setCapitalizationApplying = createTypingCorrectionFlagSetter("capitalization");
  setCapitalizationApplying(true);
  try {
    const changed = await applyDocumentReplacePlan(context.editor, plan, {
      wordCorrection: true,
      moveCursor: false,
      afterApplied: afterTypingTextMutation,
    });
    if (changed) {
      rememberCapitalizationCorrectionSuppression(documentKey, plan, originalText, planLineText);
    }
    return changed;
  } finally {
    setCapitalizationApplying(false);
  }
}

async function applyEmDashCorrection(event) {
  if (isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("emDashCorrectionEnabled", true)) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const plan = createEmDashCorrectionPlan(context.document, context.change);
  if (!plan) {
    return false;
  }
  return applyDocumentReplacePlan(context.editor, plan, {
    setApplyingFlag: createTypingCorrectionFlagSetter("emDash"),
    afterApplied: afterTypingTextMutation,
  });
}

async function applyParagraphEndPeriod(event, lineEdited) {
  const context = getSingleInsertChangeEditorContext(event);
  if (!context || !vscode.workspace.getConfiguration("typemate").get("paragraphEndPeriodOnEnterEnabled", true)) {
    return false;
  }
  if (event.reason === vscode.TextDocumentChangeReason?.Redo && event.reason !== undefined) {
    return false;
  }
  const plan = createParagraphEndPeriodPlan(context.document, context.change, { lineEdited });
  return plan ? applyDocumentReplacePlan(context.editor, plan, {
    moveCursor: false,
    afterApplied: afterTypingTextMutation,
  }) : false;
}

async function flushHyphenCorrectionPlan(context, plan, config, hyphenGeneration) {
  if (hyphenGeneration !== hyphenCorrectionGeneration || vscode.window.activeTextEditor !== context.editor) {
    return false;
  }
  const { document, editor } = context;
  const currentPlan = prepareHyphenCorrectionPlanForCurrentDocument(document, plan);
  if (!currentPlan) {
    return false;
  }
  const replacementPlan = withSentenceInitialCapitalization(document, currentPlan, config);
  const { line, character } = plan.end;
  const selection = editor.selection;
  // When completing a word in the middle of an existing line, keep the usual
  // continuation after its whitespace if the caret is still at the word end.
  const followingWhitespace = plan.deferForTrailingInput && editor.selections.length === 1 && selection.isEmpty &&
    selection.active.line === line && selection.active.character === character
    ? /^[ \t]+/u.exec(document.lineAt(line).text.slice(character))?.[0]
    : null;
  return applyDocumentReplacePlan(editor, replacementPlan, {
    wordCorrection: true,
    setApplyingFlag: createTypingCorrectionFlagSetter("hyphen"),
    moveCursor: false,
    afterApplied: () => {
      const wordEnd = plan.start.character + replacementPlan.replacement.length;
      const lineText = line < document.lineCount ? document.lineAt(line).text : "";
      if (lineText.slice(plan.start.character, wordEnd) === replacementPlan.replacement) {
        const currentSelection = editor.selection;
        if (
          followingWhitespace && vscode.window.activeTextEditor === editor && editor.selections.length === 1 &&
          currentSelection.isEmpty && currentSelection.active.line === line &&
          currentSelection.active.character === wordEnd && lineText.startsWith(followingWhitespace, wordEnd)
        ) {
          const next = new vscode.Position(line, wordEnd + followingWhitespace.length);
          editor.selection = new vscode.Selection(next, next);
        }
        rebaseDoubleSpaceCommaCandidate(document, line, plan.end.character, wordEnd, lineText);
      }
      afterTypingTextMutation(editor);
    },
  });
}

async function applyHyphenCorrection(event) {
  if (isTypingCorrectionBusy() || !event || event.contentChanges.length !== 1) {
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  if (!config.get("hyphenCorrectionEnabled", true) || !isHyphenCorrectionFeatureEnabled()) {
    return false;
  }
  const context = getSingleInsertChangeEditorContext(event);
  if (!context) {
    return false;
  }
  const insertedText = String(context.change.text || "");
  if (insertedText.length !== 1 && insertedText !== "\r\n") {
    return false;
  }
  const wordInput = isWordCharacter(insertedText);
  const suffixRules = readHyphenSuffixRulesFromDisk();
  const wordEntries = readHyphenWordsFromDisk();
  const plan = createHyphenCorrectionPlan(context.document, context.change, {
    suffixRules,
    words: wordInput ? undefined : wordEntries,
    instantWords: wordInput ? readHyphenInstantWordsFromDisk() : undefined,
    wordContinuations: wordInput ? wordEntries : undefined,
    protectedInstantPrefixes: wordInput ? readProtectedInstantHyphenPrefixes() : undefined,
  });
  if (!plan) {
    return false;
  }

  // Instant letter matches wait off-chain so later keystrokes are not stalled,
  // but still claim this event so capitalization/hotstring do not race the flush.
  if (plan.deferForTrailingInput) {
    const hyphenGeneration = ++hyphenCorrectionGeneration;
    clearPendingHyphenDeferTimer();
    pendingHyphenDeferTimer = setTimeout(() => {
      pendingHyphenDeferTimer = null;
      if (hyphenGeneration !== hyphenCorrectionGeneration) {
        return;
      }
      enqueueTypingCorrectionTask(() => flushHyphenCorrectionPlan(context, plan, config, hyphenGeneration));
    }, HYPHEN_INSTANT_APPLY_DELAY_MS);
    return true;
  }

  const hyphenGeneration = ++hyphenCorrectionGeneration;
  clearPendingHyphenDeferTimer();
  return flushHyphenCorrectionPlan(context, plan, config, hyphenGeneration);
}

function createTypingCorrectionHandlerMap() {
  return {
    applyDoubleSpaceComma,
    applyPunctuationSpacingCorrection,
    applyTypedPunctuation,
    applyEllipsisCorrection,
    applyHotstringExpansion,
    applyRememberedSpellingCorrection,
    applyUniqueSpellingCorrection,
    applySubtitleTypoCorrection,
    applyWrongLayoutCorrection,
    applyCapitalizationCorrection,
    applyHyphenCorrection,
    applyEmDashCorrection,
    applyParagraphEndPeriod,
    applyLineStartSpeakerRoleExpansion,
    applyRussianQuoteCorrection,
    applyRussianInnerQuoteNormalization,
    formatAdjacentTimecodes,
  };
}

module.exports = {
  configureTypingCorrectionHandlers,
  createTypingCorrectionHandlerMap,
  applyHotstringExpansionAtPosition,
  isHotstringExpansionEnabled,
  resetDoubleSpaceCommaCandidate,
};
