let wiringConfig = {
  clearScheduledTimer: (timer, clearFunction = clearTimeout) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  configureHotstringHintUi: () => {},
  documentDecorationCacheKey: () => "",
  shouldHideTypeMateAuxiliaryStatus: () => false,
  readEnabledHotstringSuggestions: () => [],
  readParticipantNames: () => [],
  configureVlcSubtitleContext: () => {},
  getDefaultStatePath: () => "",
  expandPath: (value) => String(value || ""),
  resolveAutocompleteJob: () => null,
  getActiveStateJob: () => null,
  getSubtitleWordsNearTime: () => [],
  getSubtitleWordsNearTimeWithAdjacentBlocksOnPause: () => [],
  getSubtitleWordsNearTimeWithPreviousContext: () => [],
  parseSrt: () => [],
  configureInlineCompletionProvider: () => {},
  rememberSubtitleCorrectionOffer: () => {},
  clearSubtitleCorrectionOffer: () => {},
  readParticipantNames: () => [],
  createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
  speakerLabelFromJobSidecars: () => "",
  readEnabledHotstringAbbreviations: () => new Set(),
  readEnabledHotstringTitleWords: () => new Set(),
  getCurrentSubtitleContextForAutocomplete: async () => ({ words: [], job: null, currentTime: -1 }),
  getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], job: null, currentTime: -1 }),
  scheduleDocumentDecorationsUpdate: () => {},
};

function configureExtensionWiring(config = {}) {
  wiringConfig = { ...wiringConfig, ...config };
}

function clearScheduledTimer(timer, clearFunction = clearTimeout) {
  return wiringConfig.clearScheduledTimer(timer, clearFunction);
}

function wireHotstringHintUi() {
  wiringConfig.configureHotstringHintUi({
    clearScheduledTimer,
    documentDecorationCacheKey: wiringConfig.documentDecorationCacheKey,
    shouldHideTypeMateAuxiliaryStatus: wiringConfig.shouldHideTypeMateAuxiliaryStatus,
    readEnabledHotstringSuggestions: wiringConfig.readEnabledHotstringSuggestions,
    readParticipantNames: wiringConfig.readParticipantNames,
  });
}

function wireVlcSubtitleContext() {
  wiringConfig.configureVlcSubtitleContext({
    getDefaultStatePath: wiringConfig.getDefaultStatePath,
    expandPath: wiringConfig.expandPath,
    resolveAutocompleteJob: wiringConfig.resolveAutocompleteJob,
    getActiveStateJob: wiringConfig.getActiveStateJob,
    getSubtitleWordsNearTime: wiringConfig.getSubtitleWordsNearTime,
    getSubtitleWordsNearTimeWithAdjacentBlocksOnPause: wiringConfig.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
    getSubtitleWordsNearTimeWithPreviousContext: wiringConfig.getSubtitleWordsNearTimeWithPreviousContext,
    parseSrt: wiringConfig.parseSrt,
  });
}

function wireInlineCompletionProvider() {
  wiringConfig.configureInlineCompletionProvider({
    clearScheduledTimer,
    readParticipantNames: wiringConfig.readParticipantNames,
    createParticipantNameCompletion: wiringConfig.createParticipantNameCompletion,
    speakerLabelFromJobSidecars: wiringConfig.speakerLabelFromJobSidecars,
    readEnabledHotstringAbbreviations: wiringConfig.readEnabledHotstringAbbreviations,
    readEnabledHotstringTitleWords: wiringConfig.readEnabledHotstringTitleWords,
    getCurrentSubtitleContextForAutocomplete: wiringConfig.getCurrentSubtitleContextForAutocomplete,
    getCurrentSubtitleContextFromCachedVlcStatus: wiringConfig.getCurrentSubtitleContextFromCachedVlcStatus,
    rememberSubtitleCorrectionOffer: wiringConfig.rememberSubtitleCorrectionOffer,
    clearSubtitleCorrectionOffer: wiringConfig.clearSubtitleCorrectionOffer,
  });
}

function scheduleDocumentDecorationsStartupRetries(context) {
  for (const delayMs of [250, 1000]) {
    const timer = setTimeout(() => {
      wiringConfig.scheduleDocumentDecorationsUpdate();
    }, delayMs);
    context.subscriptions.push({
      dispose: () => clearTimeout(timer),
    });
  }
}

module.exports = {
  configureExtensionWiring,
  clearScheduledTimer,
  wireHotstringHintUi,
  wireVlcSubtitleContext,
  wireInlineCompletionProvider,
  scheduleDocumentDecorationsStartupRetries,
};
