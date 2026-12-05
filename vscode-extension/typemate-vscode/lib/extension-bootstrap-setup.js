function installExtensionBootstrap({ m, path, vscode }) {
  const hyphenResources = m.hyphenResources;
  const { configureHyphenResources, readHyphenEngine } = hyphenResources;
  const { parseSrt } = m.srtParse;
  const russianQuotes = m.russianQuotes;
  const problems = m.problems;
  const { configureProblemCollection, documentDecorationCacheKey } = problems;
  const sageCorrectionProblems = m.sageCorrectionProblems;
  const {
    configureSageCorrectionProblems,
    getSageCorrectionProblems,
    rescanCurrentDocument,
    restartCurrentSageDocumentScan,
    clearCurrentSageProblems,
    syncSageProblemsForDocumentChange,
    refreshSageProtectedTermsForOpenDocuments,
  } = sageCorrectionProblems;
  const sageCorrectionService = m.sageCorrectionService;
  const { disposeSageCorrectionService } = sageCorrectionService;
  const subtitleAutocomplete = m.subtitleAutocomplete;
  const {
    dominantSpeakerIdForWords,
    getSubtitleWordsNearTime,
    getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
    getSubtitleWordsNearTimeWithPreviousContext,
    getCurrentWordPrefix,
  } = subtitleAutocomplete;
  const hotstringHintUi = m.hotstringHintUi;
  const {
    configureHotstringHintUi,
    registerHotstringHintStatusBar,
    disposeHotstringHintUi,
    scheduleHotstringHintUpdate,
    updateHotstringHintUi,
    updateHotstringHintStatusBar,
  } = hotstringHintUi;
  const typemateStatus = m.typemateStatus;
  const {
    formatTypeMateAppStatusText,
    formatTypeMateAppStatusTooltip,
    statusBarProgressText,
    statusBarJobText,
    jobDisplayName,
    statusBarTooltip,
    resolveStatusBarPrimaryJobAction,
    resolveAutocompleteJob,
    resolveStatusBarJob,
    resolveStatusBarDisplayJob,
    getStateJobs,
    getRunningJob,
    getActiveStateJob,
    hasJobSubtitle,
    isAutocompleteReadyJob,
    isJobPolishInProgress,
    isJobPolishPaused,
    fileNameFromPath,
  } = typemateStatus;
  const typemateJobActions = m.typemateJobActions;
  const { requestTypeMateJobAction } = typemateJobActions;
  const vlcTimecodeLinks = m.vlcTimecodeLinks;
  const {
    configureVlcTimecodeLinks,
    registerVlcTimecodeLinkProvider,
    registerVlcSelectionSeekStatusBar,
    scheduleVlcSelectionSeekStatusBarUpdate,
    handleVlcTimecodeLink,
    handleSeekVlcToSelection,
    handleVlcTimecodeMouseSelection,
  } = vlcTimecodeLinks;
  const centeredLayout = m.centeredLayout;
  const { scheduleCenteredLayoutOnStartup } = centeredLayout;
  const typemateAppLifecycle = m.typemateAppLifecycle;
  const {
    configureTypeMateAppLifecycle,
    shouldHideTypeMateAuxiliaryStatus,
    getCachedTypeMateAppRunning,
    clearTypeMateAppRunningCache,
    isTypeMateAppRunning,
    findTypeMateLaunchCommand,
    stopTypeMateApp,
  } = typemateAppLifecycle;
  const editorEventHandlers = m.editorEventHandlers;
  const { configureEditorEventHandlers, registerEditorEventHandlers } = editorEventHandlers;
  const {
    rememberSubtitleCorrectionOffer,
    clearSubtitleCorrectionOffer,
    reconcileSubtitleCorrectionSelection,
    captureSubtitleCorrection,
    saveSubtitleCorrection,
  } = m.subtitleCorrectionSuggestions;
  const { refreshRussianKeyboardLayoutCache } = m.keyboardLayout;
  const extensionContext = m.extensionContext;
  const {
    configureExtensionContext,
    updateActiveLineStartContext,
    updateSpeakerRolesEnabledContext,
    updateExtensionContexts,
  } = extensionContext;
  const participantNameCompletion = m.participantNameCompletion;
  const { createParticipantNameCompletion } = participantNameCompletion;
  const lineStartUtils = m.lineStartUtils;
  const { isAtExpandableLineStart } = lineStartUtils;
  const capitalizationSuppressions = m.capitalizationSuppressions;
  const { clearCapitalizationCorrectionSuppressions } = capitalizationSuppressions;
  const inlineCompletionActions = m.inlineCompletionActions;
  const {
    configureInlineCompletionActions,
    queueAcceptPreferredInlineCompletion,
    queueAcceptInlineCompletionWithComma,
    queueAcceptSkippedWordInlineCompletion,
    queueAcceptCurrentSubtitleCue,
  } = inlineCompletionActions;
  const participantNames = m.participantNames;
  const {
    DEFAULT_NAMES,
    PARTICIPANT_STATUS_BAR_PRIORITY,
    participantNameStatusEntries,
    formatParticipantNamesStatusText,
  } = participantNames;
  const participantNamesActions = m.participantNamesActions;
  const {
    configureParticipantNamesActions,
    clearParticipantNamesCache,
    readParticipantNames,
    reloadParticipantNames,
    disposeParticipantNamesRefreshWatcher,
    startParticipantNamesRefreshWatcher,
    handleParticipantNamesActions,
    addParticipantNamesFromDocument,
    openParticipantNamesFile,
    importParticipantNames,
    exportParticipantNames,
    resetParticipantNames,
  } = participantNamesActions;
  const speakerLabelExceptions = m.speakerLabelExceptions;
  const { readSpeakerLabelExceptionKeySet } = speakerLabelExceptions;
  const { registerTypeMateCommands } = m.extensionCommands;
  const {
    expandPath,
    getTypeMateDataDir,
    getTypeMateRuntimeDir,
    getDefaultStatePath,
    getDefaultNamesPath,
    getSagePythonCommand,
  } = m.typematePaths;
  const speakerRoleExpansion = m.speakerRoleExpansion;
  const { MODERATOR_LABEL, RESPONDENT_LABEL, INTERVIEWER_LABEL } = speakerRoleExpansion;
  const textCharUtils = m.textCharUtils;
  const { isSingleTypingChange } = textCharUtils;
  const typingCorrectionHandlers = m.typingCorrectionHandlers;
  const {
    configureTypingCorrectionHandlers,
    createTypingCorrectionHandlerMap,
  } = typingCorrectionHandlers;
  const lineStartActions = m.lineStartActions;
  const {
    configureLineStartActions,
    replaceLineStartWithText,
    handleParticipantDigit,
    handleSpeakerRole,
  } = lineStartActions;
  const speakerParagraphHandlers = m.speakerParagraphHandlers;
  const {
    configureSpeakerParagraphHandlers,
    registerSpeakerDraftBackspace,
    handleSpeakerDraftBackspace,
    handleClearSpeakerParagraph,
    handleDeleteSpeakerParagraph,
  } = speakerParagraphHandlers;
  const extensionWiring = m.extensionWiring;
  const {
    configureExtensionWiring,
    clearScheduledTimer,
    wireHotstringHintUi,
    wireVlcSubtitleContext,
    wireInlineCompletionProvider,
    scheduleDocumentDecorationsStartupRetries,
  } = extensionWiring;
  const extensionCommandHandlers = m.extensionCommandHandlers;
  const { configureExtensionCommandHandlers, createTypeMateCommandHandlers } = extensionCommandHandlers;
  const extensionActivate = m.extensionActivate;
  const { configureExtensionActivate } = extensionActivate;
  const lineStartInsert = m.lineStartInsert;
  const {
    LINE_START_INSERT_REQUEST_FILE,
    configureLineStartInsert,
    disposeLineStartInsertRequestWatcher,
    startLineStartInsertRequestWatcher,
  } = lineStartInsert;
  const subtitleReload = m.subtitleReload;
  const {
    SUBTITLE_RELOAD_REQUEST_FILE,
    configureSubtitleReload,
    disposeSubtitleReloadRequestWatcher,
    startSubtitleReloadRequestWatcher,
    processSubtitleReloadRequest,
  } = subtitleReload;
  const typemateStatusBar = m.typemateStatusBar;
  const {
    configureTypeMateStatusBar,
    registerTypeMateStatusBar,
    createStatusBarItem,
    updateParticipantNamesStatusBar,
    updateWorkbenchNavStatusBar,
    showWorkbenchNavMenu,
    handleOpenCurrentJobActions,
    disposeTypeMateStatusBar,
    openTextDocument,
    pathExists,
  } = typemateStatusBar;
  const problemNavigation = m.problemNavigation;
  const {
    configureProblemNavigation,
    registerProblemStatusBars,
    registerProblemHoverProvider,
    registerRepeatedWordCodeActionProvider,
    disposeProblemNavigation,
    updateProblemStatusBars,
    navigateToNextProblem,
    navigateToPrevProblem,
    selectDisplayProblem,
    showCurrentProblemActions,
    showProblemStatusMenu,
    fixCurrentProblem,
    applyPreferredQuickFix,
    handleQuickFixTap,
    fixProblem,
    addWordToDictionary,
    openAcceptedWordsFile,
    addSpeakerNameToDictionary,
    addSpeakerLabelToExceptions,
    addSageCorrectionToExceptions,
    openSpeakerLabelExceptionsFile,
    dismissCurrentProblem,
    dismissProblem,
    restoreDismissedProblemsForActiveDocument,
    resetProblemNavigationIfDocumentChanged,
    handleProblemNavigationSelectionChange,
    getDocumentProblems,
    pruneDismissedProblemsForDocumentChange,
  } = problemNavigation;
  const problemDiagnostics = m.problemDiagnostics;
  const { registerProblemDiagnostics, disposeProblemDiagnostics } = problemDiagnostics;
  const speakerSidecars = m.speakerSidecars;
  const { configureSpeakerSidecars, speakerLabelFromJobSidecars } = speakerSidecars;
  const hotstringCatalog = m.hotstringCatalog;
  const {
    configureHotstringCatalog,
    readEnabledHotstringSuggestions,
    readEnabledHotstringAbbreviations,
    readEnabledHotstringTitleWords,
  } = hotstringCatalog;
  const typingCorrections = m.typingCorrections;
  const {
    configureTypingCorrections,
    isUndoChange,
    observeTypingCorrectionChange,
    runTypingCorrectionsOnDocumentChange,
  } = typingCorrections;
  const quickFixRequest = m.quickFixRequest;
  const {
    QUICK_FIX_REQUEST_FILE,
    configureQuickFixRequest,
    startQuickFixRequestWatcher,
    disposeQuickFixRequestWatcher,
  } = quickFixRequest;
  const editorCommandRequest = m.editorCommandRequest;
  const {
    EDITOR_COMMAND_REQUEST_FILE,
    configureEditorCommandRequest,
    startEditorCommandRequestWatcher,
    disposeEditorCommandRequestWatcher,
  } = editorCommandRequest;
  const inlineCompletionIpc = m.inlineCompletionIpc;
  const {
    configureInlineCompletionIpc,
    disposeInlineCompletionIpc,
    publishInlineCompletionSignal,
    clearInlineCompletionSignal,
    clearLeftoverPostUndoHotstringSignal,
  } = inlineCompletionIpc;
  const documentDecorations = m.documentDecorations;
  const {
    configureDocumentDecorations,
    disposeDocumentDecorations,
    scheduleDocumentDecorationsUpdate,
    scheduleRepeatedWordDecorationsUpdate,
    resetLabelAndTimecodeDecorationTypes,
    resetDuplicateSpeakerDecorationType,
    clearDocumentDecorations,
  } = documentDecorations;
  const inlineCompletionProvider = m.inlineCompletionProvider;
  const {
    configureInlineCompletionProvider,
    disposeInlineCompletionProvider,
    clearInlineSubtitleContext,
    registerTypeMateInlineCompletionProvider,
    startInlineCompletionPrefetch,
    updateInlineCompletionPrefetch,
    scheduleInlineCompletionTrigger,
    shouldTriggerTypeMateInlineCompletion,
    createPreferredTypeMateCompletionSync,
    createPreferredTypeMateCompletion,
    prearmNextVisibleInlineCompletionAfterAccept,
    getVisibleInlineCompletionIfValid,
    resolveCurrentSubtitleCueCompletion,
    getSubtitleTypoCorrectionPlan,
    getTabArmedInlineCompletionIfValid,
    validateVisibleInlineCompletionForCurrentMedia,
    clearVisibleInlineCompletion,
    reconcileVisibleInlineCompletionForSelection,
    emptyPreferredCompletion,
    updateTypeMateGhostSuggestion,
    clearTypeMateGhostSuggestion,
    blockTypeMateGhostSuggestionRefresh,
    unblockTypeMateGhostSuggestionRefresh,
    hasPotentialTypeMateSubtitleContext,
  } = inlineCompletionProvider;
  const vlcSubtitleContext = m.vlcSubtitleContext;
  const {
    configureVlcSubtitleContext,
    clearVlcSubtitleFileCaches,
    clearVlcStatusCache,
    getStatePath,
    readTypeMateState,
    readVlcStatus,
    peekCachedVlcStatus,
    getCurrentSubtitleContextFromCachedVlcStatus,
    getCurrentSubtitleContextForAutocomplete,
    getSubtitleSeekCorpus,
  } = vlcSubtitleContext;

  configureExtensionActivate({
    extensionRoot: path.join(__dirname, ".."),
    path,
    vscode,
    transcriberEditorProfile: m.transcriberEditorProfile,
    rememberSaveNormalization: m.editorEventHandlers.rememberSaveNormalization,
    createSaveLineNormalizer: m.editorEventHandlers.createSaveLineNormalizer,
    russianQuotes,
    subtitleAutocomplete,
    configureHotstringCatalog,
    configureHyphenResources,
    readHyphenEngine,
    getTypeMateDataDir,
    getTypeMateRuntimeDir,
    registerTranscriptRewards: m.transcriptRewards.registerTranscriptRewards,
    clearSubtitleCorrectionOffer,
    reconcileSubtitleCorrectionSelection,
    captureSubtitleCorrection,
    saveSubtitleCorrection,
    configureExtensionContext,
    isAtExpandableLineStart,
    configureTypingCorrectionHandlers,
    readParticipantNames,
    readEnabledHotstringAbbreviations,
    clearInlineCompletionSignal,
    clearTypeMateGhostSuggestion,
    blockTypeMateGhostSuggestionRefresh,
    unblockTypeMateGhostSuggestionRefresh,
    scheduleHotstringHintUpdate,
    updateHotstringHintUi,
    scheduleInlineCompletionTrigger,
    registerTypeMateInlineCompletionProvider,
    configureInlineCompletionActions,
    createPreferredTypeMateCompletionSync,
    createPreferredTypeMateCompletion,
    prearmNextVisibleInlineCompletionAfterAccept,
    getVisibleInlineCompletionIfValid,
    resolveCurrentSubtitleCueCompletion,
    getSubtitleTypoCorrectionPlan,
    getTabArmedInlineCompletionIfValid,
    validateVisibleInlineCompletionForCurrentMedia,
    clearVisibleInlineCompletion,
    reconcileVisibleInlineCompletionForSelection,
    emptyPreferredCompletion,
    getCurrentWordPrefix,
    publishInlineCompletionSignal,
    hasPotentialTypeMateSubtitleContext,
    updateInlineCompletionPrefetch,
    updateTypeMateGhostSuggestion,
    configureTypingCorrections,
    isSingleTypingChange,
    createTypingCorrectionHandlerMap,
    configureInlineCompletionIpc,
    clearScheduledTimer,
    configureDocumentDecorations,
    configureSageCorrectionProblems,
    configureProblemCollection,
    getDocumentProblems,
    getSageCorrectionProblems,
    updateProblemStatusBars,
    readSpeakerLabelExceptionKeySet,
    configureHotstringHintUi,
    registerHotstringHintStatusBar,
    documentDecorationCacheKey,
    shouldHideTypeMateAuxiliaryStatus,
    readEnabledHotstringSuggestions,
    configureLineStartActions,
    configureSpeakerParagraphHandlers,
    registerSpeakerDraftBackspace,
    handleSpeakerDraftBackspace,
    configureLineStartInsert,
    LINE_START_INSERT_REQUEST_FILE,
    replaceLineStartWithText,
    configureSubtitleReload,
    SUBTITLE_RELOAD_REQUEST_FILE,
    startSubtitleReloadRequestWatcher,
    disposeSubtitleReloadRequestWatcher,
    processSubtitleReloadRequest,
    configureParticipantNamesActions,
    openTextDocument,
    pathExists,
    fileNameFromPath,
    getDefaultNamesPath,
    expandPath,
    updateParticipantNamesStatusBar,
    configureTypeMateAppLifecycle,
    readTypeMateState,
    getStateJobs,
    configureSpeakerSidecars,
    dominantSpeakerIdForWords,
    configureTypeMateStatusBar,
    registerProblemStatusBars,
    participantNameStatusEntries,
    formatParticipantNamesStatusText,
    PARTICIPANT_STATUS_BAR_PRIORITY,
    isTypeMateAppRunning,
    getCachedTypeMateAppRunning,
    clearTypeMateAppRunningCache,
    readVlcStatus,
    resolveStatusBarJob,
    resolveStatusBarDisplayJob,
    getRunningJob,
    getActiveStateJob,
    hasJobSubtitle,
    isAutocompleteReadyJob,
    isJobPolishInProgress,
    isJobPolishPaused,
    statusBarTooltip,
    resolveStatusBarPrimaryJobAction,
    statusBarProgressText,
    statusBarJobText,
    formatTypeMateAppStatusText,
    formatTypeMateAppStatusTooltip,
    jobDisplayName,
    findTypeMateLaunchCommand,
    stopTypeMateApp,
    requestTypeMateJobAction,
    registerVlcTimecodeLinkProvider,
    registerVlcSelectionSeekStatusBar,
    scheduleVlcSelectionSeekStatusBarUpdate,
    configureProblemNavigation,
    scheduleDocumentDecorationsUpdate,
    scheduleRepeatedWordDecorationsUpdate,
    createStatusBarItem,
    wireInlineCompletionProvider,
    readEnabledHotstringTitleWords,
    DEFAULT_NAMES,
    resetLabelAndTimecodeDecorationTypes,
    updateExtensionContexts,
    scheduleCenteredLayoutOnStartup,
    registerTypeMateStatusBar,
    startInlineCompletionPrefetch,
    startLineStartInsertRequestWatcher,
    startSubtitleReloadRequestWatcher,
    startQuickFixRequestWatcher,
    configureQuickFixRequest,
    QUICK_FIX_REQUEST_FILE,
    startEditorCommandRequestWatcher,
    configureEditorCommandRequest,
    EDITOR_COMMAND_REQUEST_FILE,
    disposeSubtitleReloadRequestWatcher,
    SUBTITLE_RELOAD_REQUEST_FILE,
    registerProblemHoverProvider,
    registerRepeatedWordCodeActionProvider,
    registerProblemDiagnostics,
    configureEditorEventHandlers,
    updateActiveLineStartContext,
    clearLeftoverPostUndoHotstringSignal,
    resetProblemNavigationIfDocumentChanged,
    handleProblemNavigationSelectionChange,
    pruneDismissedProblemsForDocumentChange,
    syncSageProblemsForDocumentChange,
    isUndoChange,
    observeTypingCorrectionChange,
    handleVlcTimecodeMouseSelection,
    runTypingCorrectionsOnDocumentChange,
    refreshSageProtectedTermsForOpenDocuments,
    updateHotstringHintStatusBar,
    updateSpeakerRolesEnabledContext,
    clearVlcSubtitleFileCaches,
    clearVlcStatusCache,
    clearInlineSubtitleContext,
    clearParticipantNamesCache,
    updateWorkbenchNavStatusBar,
    resetDuplicateSpeakerDecorationType,
    refreshRussianKeyboardLayoutCache,
    configureExtensionCommandHandlers,
    MODERATOR_LABEL,
    RESPONDENT_LABEL,
    INTERVIEWER_LABEL,
    handleSpeakerRole,
    reloadParticipantNames,
    rescanCurrentDocument,
    restartCurrentSageDocumentScan,
    clearCurrentSageProblems,
    handleOpenCurrentJobActions,
    handleParticipantNamesActions,
    addParticipantNamesFromDocument,
    openParticipantNamesFile,
    importParticipantNames,
    exportParticipantNames,
    resetParticipantNames,
    handleClearSpeakerParagraph,
    handleDeleteSpeakerParagraph,
    queueAcceptPreferredInlineCompletion,
    queueAcceptInlineCompletionWithComma,
    queueAcceptSkippedWordInlineCompletion,
    queueAcceptCurrentSubtitleCue,
    navigateToNextProblem,
    navigateToPrevProblem,
    selectDisplayProblem,
    showCurrentProblemActions,
    showProblemStatusMenu,
    fixCurrentProblem,
    applyPreferredQuickFix,
    handleQuickFixTap,
    fixProblem,
    addWordToDictionary,
    openAcceptedWordsFile,
    addSpeakerNameToDictionary,
    addSpeakerLabelToExceptions,
    addSageCorrectionToExceptions,
    openSpeakerLabelExceptionsFile,
    dismissCurrentProblem,
    dismissProblem,
    restoreDismissedProblemsForActiveDocument,
    showWorkbenchNavMenu,
    handleVlcTimecodeLink,
    handleSeekVlcToSelection,
    handleParticipantDigit,
    insertVlcTimecode: m.vlcTimecodeInsertion.insertVlcTimecode,
    registerEditorEventHandlers,
    registerTypeMateCommands,
    createTypeMateCommandHandlers,
    startParticipantNamesRefreshWatcher,
    scheduleDocumentDecorationsStartupRetries,
    registerParticipantNamesPrompt: m.participantNamesPrompt.registerParticipantNamesPrompt,
    disposeLineStartInsertRequestWatcher,
    disposeQuickFixRequestWatcher,
    disposeEditorCommandRequestWatcher,
    disposeParticipantNamesRefreshWatcher,
    disposeSageCorrectionService,
    disposeTypeMateStatusBar,
    disposeProblemNavigation,
    disposeProblemDiagnostics,
    disposeHotstringHintUi,
    disposeDocumentDecorations,
    disposeInlineCompletionProvider,
    disposeInlineCompletionIpc,
    disposeSageCorrectionService,
    clearDocumentDecorations,
    clearCapitalizationCorrectionSuppressions,
  });

  configureExtensionWiring({
    configureHotstringHintUi,
    documentDecorationCacheKey,
    shouldHideTypeMateAuxiliaryStatus,
    readEnabledHotstringSuggestions,
    readParticipantNames,
    configureVlcSubtitleContext,
    getDefaultStatePath,
    expandPath,
    resolveAutocompleteJob,
    getActiveStateJob,
    getSubtitleWordsNearTime,
    getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
    getSubtitleWordsNearTimeWithPreviousContext,
    parseSrt,
    configureInlineCompletionProvider,
    rememberSubtitleCorrectionOffer,
    clearSubtitleCorrectionOffer,
    createParticipantNameCompletion,
    speakerLabelFromJobSidecars,
    readEnabledHotstringAbbreviations,
    readEnabledHotstringTitleWords,
    getCurrentSubtitleContextForAutocomplete,
    getCurrentSubtitleContextFromCachedVlcStatus,
    peekCachedVlcStatus,
    scheduleDocumentDecorationsUpdate,
  });

  wireHotstringHintUi();
  wireVlcSubtitleContext();
  configureVlcTimecodeLinks({
    readVlcStatus,
    shouldHideTypeMateAuxiliaryStatus,
    getSubtitleSeekCorpus,
  });
  wireInlineCompletionProvider();
}

module.exports = {
  installExtensionBootstrap,
};
