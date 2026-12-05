const TEST_EXPORT_SPREAD_MODULE_KEYS = [
  "hyphenLogic",
  "centeredLayout",
  "typemateAppLifecycle",
  "editorEventHandlers",
  "extensionContext",
  "participantNameCompletion",
  "lineStartUtils",
  "capitalizationSuppressions",
  "inlineCompletionActions",
  "speakerParagraph",
  "speakerParagraphHandlers",
  "lineStartActions",
  "lineStartInsert",
  "extensionWiring",
  "extensionCommandHandlers",
  "extensionActivate",
  "problemNavigation",
  "adjacentTimecodes",
  "hyphenResources",
  "hyphenCorrection",
  "textCharUtils",
  "emDashCorrection",
  "ellipsisCorrection",
  "typingCorrections",
  "inlineCompletionIpc",
  "documentDecorations",
  "inlineCompletionProvider",
  "vlcSubtitleContext",
  "punctuationSpacing",
  "doubleSpaceComma",
  "hotstringCatalog",
  "hotstringExpansion",
  "capitalizationCorrection",
  "russianQuotes",
  "speakerRoleExpansion",
  "hotstringHints",
  "hotstringHintUi",
  "subtitleAutocomplete",
  "problems",
  "participantNames",
  "participantNamesActions",
  "typemateStatusBar",
  "typemateStatus",
  "typemateProcess",
  "vlcTimecodeLinks",
  "speakerSidecars",
];

const TEST_EXPORT_NAMED_BINDINGS = [
  ["isExactHotstringHint", "hotstringHints"],
  ["isHotstringExpansionEnabled", "typingCorrectionHandlers"],
  ["createPreferredTypeMateCompletionSync", "inlineCompletionProvider"],
  ["prearmNextVisibleInlineCompletionAfterAccept", "inlineCompletionProvider"],
  ["armTabInlineCompletion", "inlineCompletionProvider"],
  ["getTabArmedInlineCompletionIfValid", "inlineCompletionProvider"],
  ["findSubtitleBlockIndex", "srtParse"],
  ["getNamesPath", "participantNamesActions"],
  ["getStatePath", "vlcSubtitleContext"],
  ["parseSrt", "srtParse"],
  ["parseSrtTime", "srtParse"],
  ["readParticipantNames", "participantNamesActions"],
  ["isAtExpandableLineStart", "lineStartUtils"],
  ["isCapitalizationCorrectionSuppressed", "capitalizationSuppressions"],
  ["rememberCapitalizationCorrectionSuppression", "capitalizationSuppressions"],
  ["speakerLabelFromJobSidecars", "speakerSidecars"],
  ["shouldTriggerTypeMateInlineCompletion", "inlineCompletionProvider"],
  ["shouldRequestCenteredLayoutOnStartup", "centeredLayout"],
  ["createParagraphPunctuationDecorationOptions", "problems"],
];

function createExtensionTestExports(byCamel) {
  const exports = {};

  for (const moduleKey of TEST_EXPORT_SPREAD_MODULE_KEYS) {
    const loadedModule = byCamel[moduleKey];
    if (loadedModule && typeof loadedModule === "object") {
      Object.assign(exports, loadedModule);
    }
  }

  for (const [exportName, moduleKey] of TEST_EXPORT_NAMED_BINDINGS) {
    const loadedModule = byCamel[moduleKey];
    if (loadedModule && Object.prototype.hasOwnProperty.call(loadedModule, exportName)) {
      exports[exportName] = loadedModule[exportName];
    }
  }

  return exports;
}

module.exports = {
  TEST_EXPORT_SPREAD_MODULE_KEYS,
  TEST_EXPORT_NAMED_BINDINGS,
  createExtensionTestExports,
};
