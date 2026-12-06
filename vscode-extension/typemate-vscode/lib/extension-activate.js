const { registerTranscriptViewState, flushTranscriptViewState } = require("./transcript-view-state");
const { registerWordExport } = require("./word-export");

let extensionContext = null;
let deps = {};

function configureExtensionActivate(config = {}) {
  deps = { ...deps, ...config };
}

async function applyTypeMateEditorDefaults(vscode) {
  if (!vscode || !vscode.workspace || typeof vscode.workspace.getConfiguration !== "function") {
    return;
  }

  const target = vscode.ConfigurationTarget.Global;
  const updates = [
    ["editor", "wordBasedSuggestions", "off"],
    ["editor", "suggest.showWords", false],
    ["editor", "suggest.preview", false],
    ["editor", "suggest.localityBonus", false],
    ["editor", "suggest.selectionMode", "never"],
    ["editor", "snippetSuggestions", "none"],
    ["editor", "inlineSuggest.enabled", true],
    ["editor", "inlineSuggest.suppressSuggestions", true],
    ["editor", "inlineSuggest.edits.enabled", false],
    ["editor", "inlineSuggest.syntaxHighlightingEnabled", false],
    ["chat", "disableAIFeatures", true],
  ];

  for (const [section, key, value] of updates) {
    try {
      const config = vscode.workspace.getConfiguration(section);
      const existing = config.inspect(key);
      if (existing && [existing.globalValue, existing.workspaceValue, existing.workspaceFolderValue].some(
        (setting) => setting !== undefined,
      )) {
        continue;
      }
      if (JSON.stringify(config.get(key)) === JSON.stringify(value)) {
        continue;
      }
      await config.update(key, value, target);
    } catch {
      // Setting may be missing or locked by policy; TypeMate still clamps ghosts in code.
    }
  }

}

function activate(context) {
  const d = deps;
  d.configureHotstringCatalog({
    getDataDir: d.getTypeMateDataDir,
    getRuntimeDir: d.getTypeMateRuntimeDir,
    getBundledCatalogPath: () => d.path.resolve(d.extensionRoot, "..", "..", "resources", "hotstrings_catalog.txt"),
    subscriptions: context.subscriptions,
    onCatalogChanged: d.scheduleHotstringHintUpdate,
  });
  d.configureHyphenResources({
    getRuntimeDir: d.getTypeMateRuntimeDir,
    getBundledResourcePath: (fileName) => d.path.resolve(d.extensionRoot, "..", "..", "resources", fileName),
  });
  // Warm disk caches off the first keystroke path.
  try {
    d.readHyphenEngine();
  } catch {
    // Best-effort; first Space can still load lazily.
  }
  try {
    d.readEnabledHotstringSuggestions();
  } catch {
    // Best-effort; first Space can still load lazily.
  }
  d.configureExtensionContext({
    isAtExpandableLineStart: d.isAtExpandableLineStart,
  });
  d.configureTypingCorrectionHandlers({
    readParticipantNames: d.readParticipantNames,
    getSubtitleTypoCorrectionPlan: d.getSubtitleTypoCorrectionPlan,
    readEnabledHotstringAbbreviations: d.readEnabledHotstringAbbreviations,
    clearInlineCompletionSignal: d.clearInlineCompletionSignal,
    clearTypeMateGhostSuggestion: d.clearTypeMateGhostSuggestion,
    clearVisibleInlineCompletion: d.clearVisibleInlineCompletion,
    updateHotstringHintUi: d.updateHotstringHintUi,
    scheduleInlineCompletionTrigger: d.scheduleInlineCompletionTrigger,
  });
  d.configureInlineCompletionActions({
    getVisibleInlineCompletionIfValid: d.getVisibleInlineCompletionIfValid,
    resolveCurrentSubtitleCueCompletion: d.resolveCurrentSubtitleCueCompletion,
    getTabArmedInlineCompletionIfValid: d.getTabArmedInlineCompletionIfValid,
    clearVisibleInlineCompletion: d.clearVisibleInlineCompletion,
    publishInlineCompletionSignal: d.publishInlineCompletionSignal,
    clearInlineCompletionSignal: d.clearInlineCompletionSignal,
    clearTypeMateGhostSuggestion: d.clearTypeMateGhostSuggestion,
    blockTypeMateGhostSuggestionRefresh: d.blockTypeMateGhostSuggestionRefresh,
    unblockTypeMateGhostSuggestionRefresh: d.unblockTypeMateGhostSuggestionRefresh,
    scheduleInlineCompletionTrigger: d.scheduleInlineCompletionTrigger,
    prearmNextVisibleInlineCompletionAfterAccept: d.prearmNextVisibleInlineCompletionAfterAccept,
  });
  d.configureTypingCorrections({
    isSingleTypingChange: d.isSingleTypingChange,
    handlers: d.createTypingCorrectionHandlerMap(),
  });
  d.configureInlineCompletionIpc({
    getDataDir: d.getTypeMateDataDir,
    getActiveEditor: () => d.vscode.window.activeTextEditor,
    getCurrentWordPrefix: d.getCurrentWordPrefix,
    clearScheduledTimer: d.clearScheduledTimer,
  });
  // Drop any leftover AHK post-undo Space claim from a previous build.
  d.clearLeftoverPostUndoHotstringSignal();
  d.configureDocumentDecorations({
    clearScheduledTimer: d.clearScheduledTimer,
    getDocumentProblems: d.getDocumentProblems,
    onDecorationsUpdated: d.updateProblemStatusBars,
  });
  d.configureSageCorrectionProblems({
    scheduleDocumentDecorationsUpdate: d.scheduleDocumentDecorationsUpdate,
    updateProblemStatusBars: d.updateProblemStatusBars,
    readParticipantNames: d.readParticipantNames,
    readEnabledHotstringAbbreviations: d.readEnabledHotstringAbbreviations,
    readEnabledHotstringTitleWords: d.readEnabledHotstringTitleWords,
  });
  d.configureProblemCollection({
    readParticipantNames: d.readParticipantNames,
    readSpeakerLabelExceptionKeys: d.readSpeakerLabelExceptionKeySet,
    getSageCorrectionProblems: d.getSageCorrectionProblems,
  });
  d.configureHotstringHintUi({
    clearScheduledTimer: d.clearScheduledTimer,
    documentDecorationCacheKey: d.documentDecorationCacheKey,
    shouldHideTypeMateAuxiliaryStatus: d.shouldHideTypeMateAuxiliaryStatus,
    readEnabledHotstringSuggestions: d.readEnabledHotstringSuggestions,
    readParticipantNames: d.readParticipantNames,
  });
  d.configureLineStartActions({
    readParticipantNames: d.readParticipantNames,
    scheduleInlineCompletionTrigger: d.scheduleInlineCompletionTrigger,
  });
  d.configureSpeakerParagraphHandlers({
    readParticipantNames: d.readParticipantNames,
  });
  d.registerSpeakerDraftBackspace(context);
  d.configureLineStartInsert({
    clearScheduledTimer: d.clearScheduledTimer,
    getRequestPath: () => d.path.join(d.getTypeMateDataDir(), d.LINE_START_INSERT_REQUEST_FILE),
    replaceLineStartWithText: d.replaceLineStartWithText,
  });
  d.configureSubtitleReload({
    clearScheduledTimer: d.clearScheduledTimer,
    getRequestPath: () => d.path.join(d.getTypeMateDataDir(), d.SUBTITLE_RELOAD_REQUEST_FILE),
    getAllowedSubtitlePaths: () =>
      d
        .getStateJobs(d.readTypeMateState())
        .map((job) => String((job && job.subtitlePath) || "").trim())
        .filter(Boolean),
    clearInlineSubtitleContext: d.clearInlineSubtitleContext,
    clearVlcSubtitleFileCaches: d.clearVlcSubtitleFileCaches,
    clearInlineCompletionCaches: d.clearInlineCompletionCaches,
    updateInlineCompletionPrefetch: d.updateInlineCompletionPrefetch,
    scheduleInlineCompletionTrigger: d.scheduleInlineCompletionTrigger,
  });
  d.configureQuickFixRequest({
    clearScheduledTimer: d.clearScheduledTimer,
    getRequestPath: () => d.path.join(d.getTypeMateDataDir(), d.QUICK_FIX_REQUEST_FILE),
    applyPreferredQuickFix: d.applyPreferredQuickFix,
  });
  d.configureEditorCommandRequest({
    clearScheduledTimer: d.clearScheduledTimer,
    getRequestPath: () => d.path.join(d.getTypeMateDataDir(), d.EDITOR_COMMAND_REQUEST_FILE),
    runEditorCommand: async (command) => {
      if (command === "typemate.acceptInlineCompletionWithComma") {
        await d.queueAcceptInlineCompletionWithComma();
        return true;
      }
      if (command === "typemate.acceptSkippedWordInlineCompletion") {
        await d.queueAcceptSkippedWordInlineCompletion();
        return true;
      }
      if (command === "typemate.rearmInlineCompletion") {
        d.scheduleInlineCompletionTrigger(undefined, { immediate: true });
        return true;
      }
      if (command === "typemate.restartSageDocumentScan") {
        return d.restartCurrentSageDocumentScan();
      }
      if (command === "typemate.processSubtitleReload") {
        await d.processSubtitleReloadRequest();
        return true;
      }
      return false;
    },
  });
  d.configureParticipantNamesActions({
    clearScheduledTimer: d.clearScheduledTimer,
    updateParticipantNamesStatusBar: d.updateParticipantNamesStatusBar,
    onParticipantNamesChanged: () => {
      d.refreshSageProtectedTermsForOpenDocuments();
      d.scheduleDocumentDecorationsUpdate();
      d.updateHotstringHintStatusBar();
      d.updateTypeMateGhostSuggestion();
    },
    openTextDocument: d.openTextDocument,
    pathExists: d.pathExists,
    fileNameFromPath: d.fileNameFromPath,
    getDefaultNamesPath: d.getDefaultNamesPath,
    expandPath: d.expandPath,
  });
  d.configureTypeMateAppLifecycle({
    readTypeMateState: d.readTypeMateState,
    getExtensionContext: () => extensionContext,
    onAppRunningChanged: () => {
      d.updateParticipantNamesStatusBar();
      d.updateHotstringHintUi();
      d.updateProblemStatusBars();
    },
  });
  d.configureSpeakerSidecars({
    dominantSpeakerIdForWords: d.dominantSpeakerIdForWords,
  });
  d.configureTypeMateStatusBar({
    clearScheduledTimer: d.clearScheduledTimer,
    registerProblemStatusBars: d.registerProblemStatusBars,
    updateProblemStatusBars: d.updateProblemStatusBars,
    shouldHideTypeMateAuxiliaryStatus: d.shouldHideTypeMateAuxiliaryStatus,
    readParticipantNames: d.readParticipantNames,
    participantNameStatusEntries: d.participantNameStatusEntries,
    participantStatusBarPriority: d.PARTICIPANT_STATUS_BAR_PRIORITY,
    isTypeMateAppRunning: d.isTypeMateAppRunning,
    getCachedTypeMateAppRunning: d.getCachedTypeMateAppRunning,
    clearTypeMateAppRunningCache: d.clearTypeMateAppRunningCache,
    readTypeMateState: d.readTypeMateState,
    readVlcStatus: d.readVlcStatus,
    resolveStatusBarJob: d.resolveStatusBarJob,
    resolveStatusBarDisplayJob: d.resolveStatusBarDisplayJob,
    getRunningJob: d.getRunningJob,
    getActiveStateJob: d.getActiveStateJob,
    hasJobSubtitle: d.hasJobSubtitle,
    isAutocompleteReadyJob: d.isAutocompleteReadyJob,
    isJobPolishInProgress: d.isJobPolishInProgress,
    isJobPolishPaused: d.isJobPolishPaused,
    statusBarTooltip: d.statusBarTooltip,
    resolveStatusBarPrimaryJobAction: d.resolveStatusBarPrimaryJobAction,
    statusBarProgressText: d.statusBarProgressText,
    statusBarJobText: d.statusBarJobText,
    formatTypeMateAppStatusText: d.formatTypeMateAppStatusText,
    formatTypeMateAppStatusTooltip: d.formatTypeMateAppStatusTooltip,
    jobDisplayName: d.jobDisplayName,
    fileNameFromPath: d.fileNameFromPath,
    findTypeMateLaunchCommand: d.findTypeMateLaunchCommand,
    stopTypeMateApp: d.stopTypeMateApp,
    requestTypeMateJobAction: d.requestTypeMateJobAction,
  });
  d.configureProblemNavigation({
    shouldHideTypeMateAuxiliaryStatus: d.shouldHideTypeMateAuxiliaryStatus,
    readParticipantNames: d.readParticipantNames,
    scheduleDocumentDecorationsUpdate: d.scheduleDocumentDecorationsUpdate,
    scheduleRepeatedWordDecorationsUpdate: d.scheduleRepeatedWordDecorationsUpdate,
    getExtensionContext: () => extensionContext,
    createStatusBarItem: d.createStatusBarItem,
  });
  d.wireInlineCompletionProvider();
  d.russianQuotes.configureRussianQuotes({});
  d.subtitleAutocomplete.configureSubtitleAutocomplete({ builtinParticipantDefaults: () => d.DEFAULT_NAMES });
  extensionContext = context;
  d.resetLabelAndTimecodeDecorationTypes();
  d.updateExtensionContexts();
  d.scheduleCenteredLayoutOnStartup(context);
  registerTranscriptViewState(context);
  d.registerTypeMateStatusBar(context);
  d.registerTranscriptRewards(context);
  d.registerHotstringHintStatusBar(context);
  registerWordExport(context);
  d.registerTypeMateInlineCompletionProvider(context);
  d.registerVlcTimecodeLinkProvider(context);
  d.registerVlcSelectionSeekStatusBar(context);
  d.startInlineCompletionPrefetch(context);
  d.startLineStartInsertRequestWatcher(context);
  d.startSubtitleReloadRequestWatcher(context);
  d.startQuickFixRequestWatcher(context);
  d.startEditorCommandRequestWatcher(context);
  d.registerProblemHoverProvider(context);
  d.registerRepeatedWordCodeActionProvider(context);
  void d.isTypeMateAppRunning();
  d.configureEditorEventHandlers({
    updateActiveLineStartContext: d.updateActiveLineStartContext,
    updateTypeMateGhostSuggestion: d.updateTypeMateGhostSuggestion,
    resetProblemNavigationIfDocumentChanged: d.resetProblemNavigationIfDocumentChanged,
    handleProblemNavigationSelectionChange: d.handleProblemNavigationSelectionChange,
    updateHotstringHintUi: d.updateHotstringHintUi,
    updateProblemStatusBars: d.updateProblemStatusBars,
    scheduleDocumentDecorationsUpdate: d.scheduleDocumentDecorationsUpdate,
    pruneDismissedProblemsForDocumentChange: d.pruneDismissedProblemsForDocumentChange,
    syncSageProblemsForDocumentChange: d.syncSageProblemsForDocumentChange,
    isUndoChange: d.isUndoChange,
    observeTypingCorrectionChange: d.observeTypingCorrectionChange,
    clearSubtitleCorrectionOffer: d.clearSubtitleCorrectionOffer,
    reconcileSubtitleCorrectionSelection: d.reconcileSubtitleCorrectionSelection,
    captureSubtitleCorrection: d.captureSubtitleCorrection,
    saveSubtitleCorrection: d.saveSubtitleCorrection,
    clearInlineCompletionSignal: d.clearInlineCompletionSignal,
    clearVisibleInlineCompletion: d.clearVisibleInlineCompletion,
    reconcileVisibleInlineCompletionForSelection: d.reconcileVisibleInlineCompletionForSelection,
    handleVlcTimecodeMouseSelection: d.handleVlcTimecodeMouseSelection,
    scheduleVlcSelectionSeekStatusBarUpdate: d.scheduleVlcSelectionSeekStatusBarUpdate,
    updateInlineCompletionPrefetch: d.updateInlineCompletionPrefetch,
    scheduleHotstringHintUpdate: d.scheduleHotstringHintUpdate,
    scheduleInlineCompletionTrigger: d.scheduleInlineCompletionTrigger,
    runTypingCorrectionsOnDocumentChange: d.runTypingCorrectionsOnDocumentChange,
    updateSpeakerRolesEnabledContext: d.updateSpeakerRolesEnabledContext,
    clearVlcSubtitleFileCaches: d.clearVlcSubtitleFileCaches,
    clearVlcStatusCache: d.clearVlcStatusCache,
    clearInlineSubtitleContext: d.clearInlineSubtitleContext,
    clearParticipantNamesCache: d.clearParticipantNamesCache,
    updateParticipantNamesStatusBar: d.updateParticipantNamesStatusBar,
    updateWorkbenchNavStatusBar: d.updateWorkbenchNavStatusBar,
    resetLabelAndTimecodeDecorationTypes: d.resetLabelAndTimecodeDecorationTypes,
    resetDuplicateSpeakerDecorationType: d.resetDuplicateSpeakerDecorationType,
    refreshRussianKeyboardLayoutCache: d.refreshRussianKeyboardLayoutCache,
    readParticipantNames: d.readParticipantNames,
    shouldNormalizeRussianQuotesOnSave: () =>
      d.vscode.workspace.getConfiguration("typemate").get("russianQuoteCorrectionEnabled", true),
    shouldNormalizeCapitalizationOnSave: () => {
      const config = d.vscode.workspace.getConfiguration("typemate");
      return (
        config.get("capitalizationCorrectionEnabled", true) &&
        config.get("capitalizationCorrectionSentenceStartsEnabled", true)
      );
    },
  });
  d.configureExtensionCommandHandlers({
    MODERATOR_LABEL: d.MODERATOR_LABEL,
    RESPONDENT_LABEL: d.RESPONDENT_LABEL,
    INTERVIEWER_LABEL: d.INTERVIEWER_LABEL,
    handleSpeakerRole: d.handleSpeakerRole,
    reloadParticipantNames: d.reloadParticipantNames,
    rescanCurrentDocument: d.rescanCurrentDocument,
    restartSageDocumentScan: d.restartCurrentSageDocumentScan,
    clearCurrentSageProblems: d.clearCurrentSageProblems,
    scheduleDocumentDecorationsUpdate: d.scheduleDocumentDecorationsUpdate,
    updateProblemStatusBars: d.updateProblemStatusBars,
    handleOpenCurrentJobActions: d.handleOpenCurrentJobActions,
    handleParticipantNamesActions: d.handleParticipantNamesActions,
    addParticipantNamesFromDocument: d.addParticipantNamesFromDocument,
    openParticipantNamesFile: d.openParticipantNamesFile,
    importParticipantNames: d.importParticipantNames,
    exportParticipantNames: d.exportParticipantNames,
    resetParticipantNames: d.resetParticipantNames,
    handleClearSpeakerParagraph: d.handleClearSpeakerParagraph,
    handleDeleteSpeakerParagraph: d.handleDeleteSpeakerParagraph,
    handleSpeakerDraftBackspace: d.handleSpeakerDraftBackspace,
    queueAcceptPreferredInlineCompletion: d.queueAcceptPreferredInlineCompletion,
    queueAcceptInlineCompletionWithComma: d.queueAcceptInlineCompletionWithComma,
    queueAcceptSkippedWordInlineCompletion: d.queueAcceptSkippedWordInlineCompletion,
    queueAcceptCurrentSubtitleCue: d.queueAcceptCurrentSubtitleCue,
    navigateToNextProblem: d.navigateToNextProblem,
    navigateToPrevProblem: d.navigateToPrevProblem,
    selectDisplayProblem: d.selectDisplayProblem,
    showCurrentProblemActions: d.showCurrentProblemActions,
    showProblemStatusMenu: d.showProblemStatusMenu,
    fixCurrentProblem: d.fixCurrentProblem,
    handleQuickFixTap: d.handleQuickFixTap,
    fixProblem: d.fixProblem,
    addWordToDictionary: d.addWordToDictionary,
    openAcceptedWordsFile: d.openAcceptedWordsFile,
    addSpeakerNameToDictionary: d.addSpeakerNameToDictionary,
    addSpeakerLabelToExceptions: d.addSpeakerLabelToExceptions,
    addSageCorrectionToExceptions: d.addSageCorrectionToExceptions,
    openSpeakerLabelExceptionsFile: d.openSpeakerLabelExceptionsFile,
    dismissCurrentProblem: d.dismissCurrentProblem,
    dismissProblem: d.dismissProblem,
    restoreDismissedProblemsForActiveDocument: d.restoreDismissedProblemsForActiveDocument,
    showWorkbenchNavMenu: d.showWorkbenchNavMenu,
    handleVlcTimecodeLink: d.handleVlcTimecodeLink,
    insertVlcTimecode: d.insertVlcTimecode,
    handleSeekVlcToSelection: d.handleSeekVlcToSelection,
    handleParticipantDigit: d.handleParticipantDigit,
  });
  d.registerEditorEventHandlers(context);
  d.transcriberEditorProfile.registerProfileSaveActions(context, {
    rememberSaveNormalization: d.rememberSaveNormalization,
    createSaveLineNormalizer: d.createSaveLineNormalizer,
  });
  d.registerTypeMateCommands(context, d.createTypeMateCommandHandlers());
  d.startParticipantNamesRefreshWatcher(context);
  d.registerParticipantNamesPrompt(context);
  d.scheduleDocumentDecorationsUpdate();
  d.scheduleDocumentDecorationsStartupRetries(context);
  d.updateProblemStatusBars();
  void d.transcriberEditorProfile.migrateTranscriberEditorProfile().catch((error) => {
    console.warn("TypeMate: failed to update Transcriber editor settings", error);
  }).then(() => applyTypeMateEditorDefaults(d.vscode));
}

function deactivate() {
  const d = deps;
  const savedView = flushTranscriptViewState();
  d.disposeLineStartInsertRequestWatcher();
  d.disposeQuickFixRequestWatcher();
  d.disposeEditorCommandRequestWatcher();
  d.disposeParticipantNamesRefreshWatcher();
  d.disposeSageCorrectionService();
  d.disposeTypeMateStatusBar();
  d.disposeProblemNavigation();
  d.disposeHotstringHintUi();
  d.disposeDocumentDecorations();
  d.disposeProblemDiagnostics();
  d.disposeInlineCompletionProvider();
  d.disposeInlineCompletionIpc();
  if (typeof d.disposeSageCorrectionService === "function") {
    d.disposeSageCorrectionService();
  }
  d.clearTypeMateGhostSuggestion();
  d.clearDocumentDecorations();
  d.clearCapitalizationCorrectionSuppressions();
  extensionContext = null;
  return savedView;
}

module.exports = {
  configureExtensionActivate,
  activate,
  deactivate,
};
