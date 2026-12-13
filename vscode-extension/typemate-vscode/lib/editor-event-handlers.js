const vscode = require("vscode");
const fs = require("node:fs/promises");
const path = require("node:path");
const { problemNavigationConfigurationAffects } = require("./problem-keybindings");
const { normalizeRussianQuotesInText } = require("./russian-quotes");
const { normalizeSentenceInitialCapitalizationInText } = require("./capitalization-word-rules");
const { buildEllipsisNormalizationTextEdits } = require("./ellipsis-correction");
const { persistProblemReviewProgress } = require("./problem-review-state");
const { shouldScanDocument } = require("./problem-shared");
const { isSingleTypingChange } = require("./text-char-utils");
const { getTypeMateDataDir } = require("./typemate-paths");
const { interruptTypingSpaceSequence } = require("./typing-corrections");

const TYPING_SELECTION_DEDUP_MS = 100;
const VLC_EDITOR_OVERLAY_CACHE_MS = 180;
const savedDocuments = new WeakSet();
const editedSaveLines = new WeakMap();
const editsAwaitingDirtyState = new WeakMap();
const saveNormalizationPlans = new WeakMap();
const recentSaveNormalization = new WeakMap();
const editorSelections = new WeakMap();

let handlersConfig = {
  updateActiveLineStartContext: () => {},
  updateTypeMateGhostSuggestion: () => {},
  resetProblemNavigationIfDocumentChanged: () => {},
  handleProblemNavigationSelectionChange: () => {},
  updateHotstringHintUi: () => {},
  updateProblemStatusBars: () => {},
  scheduleDocumentDecorationsUpdate: () => {},
  pruneDismissedProblemsForDocumentChange: async () => {},
  syncSageProblemsForDocumentChange: () => {},
  isUndoChange: () => false,
  observeTypingCorrectionChange: () => false,
  clearSubtitleCorrectionOffer: () => {},
  reconcileSubtitleCorrectionSelection: () => {},
  captureSubtitleCorrection: () => null,
  saveSubtitleCorrection: () => {},
  clearInlineCompletionSignal: () => {},
  clearVisibleInlineCompletion: () => {},
  reconcileVisibleInlineCompletionForSelection: () => false,
  updateInlineCompletionPrefetch: () => {},
  scheduleHotstringHintUpdate: () => {},
  scheduleInlineCompletionTrigger: () => {},
  runTypingCorrectionsOnDocumentChange: () => {},
  scheduleSageCorrectionCheck: () => {},
  handleSageDocumentChange: () => {},
  updateSpeakerRolesEnabledContext: () => {},
  clearVlcSubtitleFileCaches: () => {},
  clearVlcStatusCache: () => {},
  clearInlineSubtitleContext: () => {},
  clearParticipantNamesCache: () => {},
  updateParticipantNamesStatusBar: () => {},
  updateWorkbenchNavStatusBar: () => {},
  resetLabelAndTimecodeDecorationTypes: () => {},
  resetDuplicateSpeakerDecorationType: () => {},
  refreshRussianKeyboardLayoutCache: () => {},
  handleVlcTimecodeMouseSelection: () => false,
  scheduleVlcSelectionSeekStatusBarUpdate: () => {},
  readParticipantNames: () => [],
  shouldNormalizeRussianQuotesOnSave: () => true,
  shouldNormalizeCapitalizationOnSave: () => true,
};

let lastTypingCaret = null;
let lastWindowFocus;
let overlayCheck;
let overlayCheckedAt = 0;
let caretRevealRequest = 0;

function configureEditorEventHandlers(config = {}) {
  handlersConfig = { ...handlersConfig, ...config };
}

function runDocumentChangeTask(label, task) {
  try {
    const result = task();
    if (result && typeof result.then === "function") {
      result.catch((error) => {
        console.warn(`TypeMate: failed to ${label}`, error);
      });
    }
  } catch (error) {
    console.warn(`TypeMate: failed to ${label}`, error);
  }
}

function isTypingDrivenSelectionChange(event) {
  if (!event || !lastTypingCaret || (event.kind !== undefined && event.kind !== vscode.TextEditorSelectionChangeKind.Keyboard &&
      !(event.kind === vscode.TextEditorSelectionChangeKind.Command && lastTypingCaret.scroll))) {
    return false;
  }
  if (!event.selections || event.selections.length !== 1 || !event.selections[0].isEmpty) {
    return false;
  }
  const caret = event.selections[0].active;
  return event.textEditor.document === lastTypingCaret.document && caret.line === lastTypingCaret.line
    && event.textEditor.document.version === lastTypingCaret.version
    && caret.character === lastTypingCaret.character && Date.now() - lastTypingCaret.at <= TYPING_SELECTION_DEDUP_MS;
}

function scrollAfterTyping(editor) {
  if (!lastTypingCaret?.scroll) return;
  lastTypingCaret.scroll = false;
  revealTranscriptCaret(editor, { enteredNewLine: lastTypingCaret.enteredNewLine });
}

function readVlcEditorOverlay() {
  if (process.platform !== "win32") return false;
  const now = Date.now();
  if (!overlayCheck || now - overlayCheckedAt >= VLC_EDITOR_OVERLAY_CACHE_MS) {
    overlayCheckedAt = now;
    overlayCheck = fs.readFile(path.join(getTypeMateDataDir(), "vlc-editor-overlay.pid"), "utf8")
      .then((text) => {
        const pid = Number(text.trim());
        if (!Number.isInteger(pid) || pid < 1 || pid > 0x7fffffff) return false;
        process.kill(pid, 0);
        return true;
      })
      .catch(() => false);
  }
  return overlayCheck;
}

function revealTranscriptCaret(editor, { navigation = false, enteredNewLine = false } = {}) {
  if (editor !== vscode.window.activeTextEditor || vscode.window.state?.focused === false ||
      !isTranscriptDocument(editor.document)) return;
  const { document } = editor;
  const position = editor.selection.active;
  if (!navigation && !enteredNewLine && editor.visibleRanges?.some((range) => range.contains(position))) return;
  const { line, character } = position;
  const version = document.version;
  const request = ++caretRevealRequest;
  runDocumentChangeTask("reveal transcript caret", async () => {
    const vlcOverlaysEditor = await readVlcEditorOverlay();
    const caret = editor.selection.active;
    if (request !== caretRevealRequest || editor !== vscode.window.activeTextEditor ||
        vscode.window.state?.focused === false || document.version !== version ||
        caret.line !== line || caret.character !== character) return;
    if (vlcOverlaysEditor) {
      // The workbench viewport also includes the part behind VLC.
      await vscode.commands.executeCommand("revealLine", { lineNumber: line, at: "bottom" });
    } else if (!navigation) {
      revealCaretInEditor(editor, document, caret, enteredNewLine);
    }
  });
}

function revealCaretInEditor(editor, document, caret, enteredNewLine) {
  const config = vscode.workspace.getConfiguration("typemate", document);
  if (!enteredNewLine || !config.get("typewriterScrollEnabled", false)) {
    if (editor.visibleRanges?.length && !editor.visibleRanges.some((range) => range.contains(caret))) {
      editor.revealRange(new vscode.Range(caret, caret), vscode.TextEditorRevealType.Default);
    }
    return;
  }
  const offset = Math.trunc(config.get("typewriterScrollOffset", 0));
  const line = Math.min(document.lineCount - 1, Math.max(0, caret.line + offset));
  const character = Math.min(caret.character, document.lineAt(line).text.length);
  const position = new vscode.Position(line, character);
  editor.revealRange(new vscode.Range(position, position), vscode.TextEditorRevealType.InCenter);
}

function shouldRefreshDecorationsImmediately(event) {
  const { document, contentChanges } = event;
  if (vscode.window.activeTextEditor?.document !== document || !shouldScanDocument(document)) return false;
  // Coalesce letters of a word in progress. Speaker expansion, deletion,
  // replacement, undo and word boundaries should paint on the next turn.
  if (event.reason !== undefined || contentChanges.length !== 1) return true;
  const { text, rangeLength } = contentChanges[0];
  return rangeLength > 0 || !/^[\p{L}\p{M}\p{N}]$/u.test(text);
}

function rememberSaveNormalization(document, edits) {
  const original = document.getText();
  const changes = edits.map(({ range, newText }) => ({
    start: document.offsetAt(range.start),
    end: document.offsetAt(range.end),
    text: newText,
  })).sort((left, right) => left.start - right.start);
  const parts = [];
  let cursor = 0;
  for (const { start, end, text } of changes) {
    parts.push(original.slice(cursor, start), text);
    cursor = end;
  }
  parts.push(original.slice(cursor));
  saveNormalizationPlans.set(document, {
    version: document.version,
    text: parts.join(""),
  });
}

function isSaveNormalizationChange(event) {
  const plan = saveNormalizationPlans.get(event.document);
  if (!plan) {
    return false;
  }
  saveNormalizationPlans.delete(event.document);
  // VS Code can coalesce adjacent edits. Match the committed document instead.
  return event.document.version === plan.version + 1 && event.document.getText() === plan.text;
}

function isSaveNormalizationSelection(event) {
  const { document } = event.textEditor;
  const recent = recentSaveNormalization.get(document);
  return recent?.version === document.version && Date.now() - recent.at < 150 &&
    (event.kind === undefined || event.kind === vscode.TextEditorSelectionChangeKind.Command);
}

function handleDocumentChange(event) {
  const document = event?.document;
  const pending = document && editsAwaitingDirtyState.get(document);
  if (pending) {
    editsAwaitingDirtyState.delete(document);
    if (document.isDirty && document.version === pending.version && !event.contentChanges.length) {
      applyTypingCorrectionsAndRefresh(pending.event, pending.subtitleCorrection, pending.immediateDecorations);
    }
  }
  if (!event?.contentChanges?.length) {
    return;
  }
  const selfEdit = handlersConfig.observeTypingCorrectionChange(event);
  trackEditedSaveLines(event);
  const saveNormalization = isSaveNormalizationChange(event);
  lastTypingCaret = null;
  if (!saveNormalization && event.contentChanges.length === 1) {
    const { range, text } = event.contentChanges[0];
    const lines = text.split(/\r\n|[\r\n]/u);
    lastTypingCaret = {
      document,
      version: document.version,
      line: range.start.line + lines.length - 1,
      enteredNewLine: lines.length > 1,
      character: (lines.length === 1 ? range.start.character : 0) + lines[lines.length - 1].length,
      at: Date.now(),
      scroll: event.reason === undefined && (isSingleTypingChange(text) || text === "" || /^\r?\n[ \t]*$/u.test(text)),
    };
  }
  handlersConfig.updateActiveLineStartContext();
  handlersConfig.pruneDismissedProblemsForDocumentChange(event).catch((error) => {
    console.warn("TypeMate: failed to refresh skipped problems after edit", error);
  });
  runDocumentChangeTask("sync Sage problems after edit", () => {
    handlersConfig.syncSageProblemsForDocumentChange(event);
  });
  if (saveNormalization) {
    recentSaveNormalization.set(document, { version: document.version, at: Date.now() });
    handlersConfig.scheduleDocumentDecorationsUpdate(document);
    return;
  }
  if (handlersConfig.isUndoChange(event)) {
    handlersConfig.clearInlineCompletionSignal();
  }

  // TypeMate's own correction edits must not re-enter the full typing/decoration
  // storm; afterApplied handlers already re-arm ghosts when needed.
  if (selfEdit) {
    if (lastTypingCaret) {
      lastTypingCaret.scroll = false;
    }
    handlersConfig.clearSubtitleCorrectionOffer(event.document);
    return;
  }
  const immediateDecorations = shouldRefreshDecorationsImmediately(event);
  runDocumentChangeTask("schedule document decorations update", () => {
    handlersConfig.scheduleDocumentDecorationsUpdate(document, { immediate: immediateDecorations });
  });
  const subtitleCorrection = handlersConfig.captureSubtitleCorrection(event);

  // Prefetch stays on its own timer / focus / editor-switch paths. Re-fetching VLC
  // on every keystroke only added queue pressure without changing ghost logic.
  runDocumentChangeTask("update ghost suggestion", () => {
    handlersConfig.updateTypeMateGhostSuggestion();
  });
  runDocumentChangeTask("schedule hotstring hint update", () => {
    handlersConfig.scheduleHotstringHintUpdate();
  });
  // VS Code may deliver the first text edit of a saved file before it publishes
  // the dirty-state change. Wait for that change so a clean reload stays read-only.
  if (supportsTranscriptEditing(document) && !document.isDirty &&
      vscode.window.activeTextEditor?.document === document) {
    editsAwaitingDirtyState.set(document, { event, subtitleCorrection, immediateDecorations, version: document.version });
  } else {
    applyTypingCorrectionsAndRefresh(event, subtitleCorrection, immediateDecorations);
  }
}

function applyTypingCorrectionsAndRefresh(event, subtitleCorrection, immediateDecorations) {
  // Arm ghosts after corrections so Tab cannot accept text from the old buffer.
  runDocumentChangeTask("apply typing corrections then trigger inline", async () => {
    const document = event.document;
    const applied = document?.isDirty && supportsTranscriptEditing(document)
      && (await handlersConfig.runTypingCorrectionsOnDocumentChange(event, subtitleCorrection));
    if (applied && immediateDecorations) {
      handlersConfig.scheduleDocumentDecorationsUpdate(document, { immediate: true });
    }
    handlersConfig.scheduleInlineCompletionTrigger(event && event.document, {
      immediate: !!applied,
    });
    if (subtitleCorrection) {
      runDocumentChangeTask("save subtitle correction suggestion", () => {
        return handlersConfig.saveSubtitleCorrection(subtitleCorrection);
      });
    }
  });
}

function trackEditedSaveLines({ document, contentChanges }) {
  if (!supportsTranscriptEditing(document) || !savedDocuments.has(document)) {
    return;
  }

  let lines = editedSaveLines.get(document) ?? new Set();
  // Changes address the previous document. Apply line shifts from bottom to top.
  const changes = [...contentChanges].sort((left, right) =>
    right.rangeOffset - left.rangeOffset);
  for (const { range, text } of changes) {
    const first = range.start.line;
    const last = range.end.line;
    const newLast = first + (text.match(/\r\n|[\r\n]/gu)?.length ?? 0);
    const shift = newLast - last;
    if (shift !== 0) {
      const shiftedLines = new Set();
      for (const line of lines) {
        if (line < first) {
          shiftedLines.add(line);
        } else if (line > last) {
          shiftedLines.add(line + shift);
        }
      }
      lines = shiftedLines;
    }
    for (let line = first; line <= newLast; line += 1) {
      lines.add(line);
    }
  }
  editedSaveLines.set(document, lines);
}

function handleConfigurationChange(event) {
  if (event.affectsConfiguration("typemate.expandSpeakerRolesOnBlankLine")) {
    handlersConfig.updateSpeakerRolesEnabledContext();
  }
  if (event.affectsConfiguration("typemate.statePath")) {
    handlersConfig.clearVlcSubtitleFileCaches();
    handlersConfig.clearInlineSubtitleContext();
    handlersConfig.updateTypeMateGhostSuggestion();
  }
  if (
    event.affectsConfiguration("typemate.vlcStatusUrl") ||
    event.affectsConfiguration("typemate.vlcHttpAuthHeader") ||
    event.affectsConfiguration("typemate.inlineAutocompleteEnabled") ||
    event.affectsConfiguration("typemate.participantDictionaryAutocompleteEnabled")
  ) {
    if (
      event.affectsConfiguration("typemate.vlcStatusUrl") ||
      event.affectsConfiguration("typemate.vlcHttpAuthHeader")
    ) {
      handlersConfig.clearVlcStatusCache();
    }
    handlersConfig.clearInlineSubtitleContext();
    handlersConfig.updateTypeMateGhostSuggestion();
    handlersConfig.updateInlineCompletionPrefetch({ forceRefresh: true });
  }
  if (event.affectsConfiguration("typemate.namesPath")) {
    handlersConfig.clearParticipantNamesCache();
    handlersConfig.updateParticipantNamesStatusBar();
    handlersConfig.updateTypeMateGhostSuggestion();
  }
  if (
    event.affectsConfiguration("typemate.hotstringHintStatusBarEnabled") ||
    event.affectsConfiguration("typemate.hotstringExpansionEnabled") ||
    event.affectsConfiguration("typemate.hotstringHintEditorBadgeEnabled") ||
    event.affectsConfiguration("typemate.hotstringHintMinPrefixLength") ||
    event.affectsConfiguration("typemate.hotstringHintBadgeMaxMatches")
  ) {
    handlersConfig.updateHotstringHintUi();
  }
  if (
    event.affectsConfiguration("typemate.workbenchNavMenuEnabled") ||
    event.affectsConfiguration("typemate.workbenchNavMenuItems")
  ) {
    handlersConfig.updateWorkbenchNavStatusBar();
  }
  if (
    event.affectsConfiguration("typemate.repeatedWordHighlightEnabled") ||
    event.affectsConfiguration("typemate.speakerNameCheckEnabled") ||
    event.affectsConfiguration("typemate.singleLetterWordCheckEnabled") ||
    event.affectsConfiguration("typemate.repeatedWordIgnorePairs") ||
    event.affectsConfiguration("typemate.duplicateSpeakerHighlightEnabled") ||
    event.affectsConfiguration("typemate.paragraphPunctuationCheckEnabled") ||
    event.affectsConfiguration("typemate.sageCorrectionEnabled") ||
    event.affectsConfiguration("typemate.russianSpellingEnabled") ||
    event.affectsConfiguration("typemate.transcriptAutocorrectRulesEnabled") ||
    event.affectsConfiguration("typemate.sageCorrectionDebounceMs") ||
    event.affectsConfiguration("typemate.sageCorrectionTimeoutMs") ||
    event.affectsConfiguration("typemate.sageModelId") ||
    event.affectsConfiguration("typemate.timecodeHighlightEnabled") ||
    event.affectsConfiguration("typemate.speakerLabelHighlightEnabled") ||
    event.affectsConfiguration("typemate.staffSpeakerLabelColor") ||
    event.affectsConfiguration("typemate.respondentSpeakerLabelColor") ||
    event.affectsConfiguration("typemate.timecodeHighlightColor") ||
    event.affectsConfiguration("typemate.duplicateSpeakerParagraphFillColor") ||
    event.affectsConfiguration("typemate.problemStatusBarEnabled") ||
    problemNavigationConfigurationAffects(event)
  ) {
    if (
      event.affectsConfiguration("typemate.staffSpeakerLabelColor") ||
      event.affectsConfiguration("typemate.respondentSpeakerLabelColor") ||
      event.affectsConfiguration("typemate.timecodeHighlightColor")
    ) {
      handlersConfig.resetLabelAndTimecodeDecorationTypes();
    }
    if (event.affectsConfiguration("typemate.duplicateSpeakerParagraphFillColor")) {
      handlersConfig.resetDuplicateSpeakerDecorationType();
    }
    handlersConfig.updateProblemStatusBars();
    handlersConfig.scheduleDocumentDecorationsUpdate();
  }
}

function handleWindowStateChange(event) {
  interruptTypingSpaceSequence();
  if (typeof event?.focused === "boolean") {
    if (event.focused === lastWindowFocus) {
      return;
    }
    lastWindowFocus = event.focused;
    if (lastTypingCaret) {
      lastTypingCaret.scroll = false;
    }
  }
  // Focus changes are common while typing. Keep the current ghost/cache and only
  // refresh the keyboard layout; a soft VLC prefetch on focus-in is enough.
  handlersConfig.refreshRussianKeyboardLayoutCache();
  // Re-assert line-start keybinding context after focus flips — lost setContext
  // during blur/focus is a common reason digits stop expanding until restart.
  handlersConfig.updateActiveLineStartContext({ force: true });
  handlersConfig.updateSpeakerRolesEnabledContext({ force: true });
  handlersConfig.updateHotstringHintUi();
  if (!event || event.focused !== false) {
    handlersConfig.updateInlineCompletionPrefetch();
    // Native Inline Suggest dismisses on blur (Google window). Re-trigger so the
    // ghost returns when focus comes back without clearing the completion cache.
    handlersConfig.scheduleInlineCompletionTrigger(undefined, { immediate: true });
  }
}

function registerEditorEventHandlers(context) {
  function rememberSelection(editor, selections = editor.selections) {
    editorSelections.set(editor, {
      version: editor.document.version,
      selection: selections?.length === 1 ? selections[0] : undefined,
    });
  }

  const activeEditor = vscode.window.activeTextEditor;
  if (activeEditor) rememberSelection(activeEditor);
  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor((editor) => {
      interruptTypingSpaceSequence();
      if (editor) rememberSelection(editor);
      handlersConfig.clearVisibleInlineCompletion();
      handlersConfig.clearInlineSubtitleContext();
      handlersConfig.updateActiveLineStartContext();
      handlersConfig.updateTypeMateGhostSuggestion();
      handlersConfig.resetProblemNavigationIfDocumentChanged();
      handlersConfig.updateHotstringHintUi();
      handlersConfig.updateProblemStatusBars();
      handlersConfig.scheduleVlcSelectionSeekStatusBarUpdate(editor);
      handlersConfig.scheduleDocumentDecorationsUpdate(undefined, { immediate: true });
      handlersConfig.updateInlineCompletionPrefetch({ forceRefresh: true });
    }),
    vscode.window.onDidChangeVisibleTextEditors(() => {
      handlersConfig.updateProblemStatusBars();
      handlersConfig.scheduleDocumentDecorationsUpdate();
    }),
    vscode.window.onDidChangeTextEditorSelection((event) => {
      const { textEditor } = event;
      const previous = editorSelections.get(textEditor);
      const previousVersion = previous?.version;
      rememberSelection(textEditor, event.selections);
      handlersConfig.reconcileSubtitleCorrectionSelection(event);
      // Preserve the exact rendered candidate while normal typing advances its
      // prefix; cursor motion, multi-cursor selection, and unrelated edits still
      // retire it inside the provider.
      handlersConfig.reconcileVisibleInlineCompletionForSelection(event);
      handlersConfig.updateActiveLineStartContext();
      // The new caret position can arrive after the document event. Refresh
      // the abbreviation preview here while skipping the heavier duplicate work.
      if (isTypingDrivenSelectionChange(event)) {
        if (textEditor === vscode.window.activeTextEditor) handlersConfig.updateHotstringHintUi();
        scrollAfterTyping(event.textEditor);
        return;
      }
      if (isSaveNormalizationSelection(event)) {
        return;
      }
      if (textEditor === vscode.window.activeTextEditor && (event.kind === vscode.TextEditorSelectionChangeKind.Mouse ||
          (event.kind === vscode.TextEditorSelectionChangeKind.Keyboard && previousVersion === textEditor.document.version))) {
        interruptTypingSpaceSequence();
      }
      if (event.kind === vscode.TextEditorSelectionChangeKind.Keyboard &&
          previousVersion === textEditor.document.version &&
          event.selections.length === 1 && event.selections[0].isEmpty) {
        revealTranscriptCaret(textEditor, { navigation: true });
      }
      handlersConfig.handleProblemNavigationSelectionChange(event);
      runDocumentChangeTask("handle VLC timecode click", () => handlersConfig.handleVlcTimecodeMouseSelection(event));
      handlersConfig.scheduleVlcSelectionSeekStatusBarUpdate(event && event.textEditor);
      handlersConfig.updateTypeMateGhostSuggestion();
      handlersConfig.updateHotstringHintUi();
      handlersConfig.updateProblemStatusBars();
      handlersConfig.scheduleDocumentDecorationsUpdate(textEditor.document, {
        immediate: event.selections.length === 1 && event.selections[0].isEmpty &&
          previous?.selection?.active.line !== event.selections[0].active.line,
      });
      // Ctrl+Right / click jumps must never partially accept a ghost. Retire the
      // old offer, then show a fresh one for the new caret (Tab-only accept).
      runDocumentChangeTask("rearm inline completion on caret move", () => {
        const document = event && event.textEditor && event.textEditor.document;
        handlersConfig.clearVisibleInlineCompletion();
        handlersConfig.scheduleInlineCompletionTrigger(document, { immediate: true });
      });
    }),
    vscode.workspace.onDidChangeTextDocument((event) => handleDocumentChange(event)),
    vscode.workspace.onWillSaveTextDocument((event) => handleWillSaveDocument(event)),
    vscode.workspace.onDidSaveTextDocument((document) => {
      if (!document.isDirty && supportsTranscriptEditing(document)) {
        savedDocuments.add(document);
        editedSaveLines.delete(document);
        persistProblemReviewProgress(document);
      }
    }),
    vscode.workspace.onDidOpenTextDocument((document) => {
      handlersConfig.scheduleDocumentDecorationsUpdate(document);
    }),
    vscode.workspace.onDidChangeConfiguration((event) => handleConfigurationChange(event)),
    vscode.window.onDidChangeWindowState(handleWindowStateChange),
  );
}

function appendSameLengthLineEdits(edits, lineNumber, source, replacement, TextEdit, Range) {
  if (source === replacement || source.length !== replacement.length) {
    return;
  }

  let changeStart = -1;
  for (let index = 0; index <= source.length; index += 1) {
    const differs = index < source.length && source[index] !== replacement[index];
    if (differs && changeStart < 0) {
      changeStart = index;
      continue;
    }
    if (!differs && changeStart >= 0) {
      edits.push(
        TextEdit.replace(
          new Range(lineNumber, changeStart, lineNumber, index),
          replacement.slice(changeStart, index),
        ),
      );
      changeStart = -1;
    }
  }
}

function saveNormalizationOptions(document) {
  const normalizeCapitalization = isTranscriptDocument(document) && handlersConfig.shouldNormalizeCapitalizationOnSave();
  return {
    normalizeRussianQuotes: handlersConfig.shouldNormalizeRussianQuotesOnSave(),
    normalizeCapitalization,
    speakerNames: normalizeCapitalization ? handlersConfig.readParticipantNames() : [],
  };
}

function normalizeSaveLine(source, { normalizeRussianQuotes, normalizeCapitalization, speakerNames }) {
  let replacement = normalizeRussianQuotes ? normalizeRussianQuotesInText(source) || source : source;
  if (normalizeCapitalization) {
    replacement = normalizeSentenceInitialCapitalizationInText(replacement, speakerNames);
  }
  return source.length === replacement.length ? replacement : source;
}

function createSaveLineNormalizer(document) {
  const options = saveNormalizationOptions(document);
  if (options.normalizeRussianQuotes || options.normalizeCapitalization) {
    return (source) => normalizeSaveLine(source, options);
  }
  return undefined;
}

function buildStableSaveNormalizationTextEdits(document, TextEdit, Range, options = {}) {
  if (!document || typeof document.lineCount !== "number" || !TextEdit || !Range) {
    return [];
  }

  const edits = [];

  const lineNumbers = options.lineNumbers;
  const lineCount = lineNumbers?.length ?? document.lineCount;
  for (let index = 0; index < lineCount; index += 1) {
    const lineNumber = lineNumbers?.[index] ?? index;
    const source = String(document.lineAt(lineNumber).text || "");
    const replacement = normalizeSaveLine(source, options);

    // Save-time corrections must preserve every offset so VS Code can keep the
    // selection, viewport, and undo coordinates exactly where they were.
    appendSameLengthLineEdits(edits, lineNumber, source, replacement, TextEdit, Range);
  }

  return edits;
}

function isTranscriptDocument(document) {
  return document && (document.languageId === "plaintext" || document.languageId === "srt");
}

function supportsTranscriptEditing(document) {
  return isTranscriptDocument(document) || document?.languageId === "markdown";
}

function handleWillSaveDocument(event) {
  if (!supportsTranscriptEditing(event?.document) || event.document.uri.scheme !== "file") {
    return;
  }
  const transcriptDocument = isTranscriptDocument(event.document);
  const options = saveNormalizationOptions(event.document);
  const automaticSave = event.reason === vscode.TextDocumentSaveReason.AfterDelay
    || event.reason === vscode.TextDocumentSaveReason.FocusOut;
  const lineNumbers = automaticSave && savedDocuments.has(event.document)
    ? Array.from(editedSaveLines.get(event.document) ?? []).sort((left, right) => left - right)
    : undefined;
  const stableEdits = options.normalizeRussianQuotes || options.normalizeCapitalization
    ? buildStableSaveNormalizationTextEdits(event.document, vscode.TextEdit, vscode.Range, {
      ...options,
      lineNumbers,
    })
    : [];
  const ellipsisEdits = transcriptDocument
    ? buildEllipsisNormalizationTextEdits(event.document, vscode.TextEdit, vscode.Range, lineNumbers)
    : [];
  const edits = [...ellipsisEdits, ...stableEdits];
  if (!Array.isArray(edits) || edits.length === 0) {
    return;
  }
  rememberSaveNormalization(event.document, edits);
  event.waitUntil(Promise.resolve(edits));
}

module.exports = {
  revealTranscriptCaret,
  configureEditorEventHandlers,
  runDocumentChangeTask,
  rememberSaveNormalization,
  createSaveLineNormalizer,
  isTypingDrivenSelectionChange,
  handleDocumentChange,
  buildStableSaveNormalizationTextEdits,
  handleWillSaveDocument,
  handleConfigurationChange,
  handleWindowStateChange,
  registerEditorEventHandlers,
  TYPING_SELECTION_DEDUP_MS,
};
