const speakerLabels = require("./subtitle-speaker-labels");
const wordTiming = require("./subtitle-word-timing");
const ghostPreview = require("./subtitle-ghost-preview");
const lineContext = require("./subtitle-line-context");
const chainMatching = require("./subtitle-chain-matching");
const blankLine = require("./subtitle-blank-line");
const completion = require("./subtitle-completion");

function configureSubtitleAutocomplete(options = {}) {
  speakerLabels.configureBuiltinParticipantDefaults(options);
}

module.exports = {
  configureSubtitleAutocomplete,
  SUBTITLE_MAX_CONTEXT_WORDS: wordTiming.SUBTITLE_MAX_CONTEXT_WORDS,
  SUBTITLE_MAX_LOOKAHEAD_SECONDS: wordTiming.SUBTITLE_MAX_LOOKAHEAD_SECONDS,
  SUBTITLE_PARAGRAPH_GAP_SECONDS: wordTiming.SUBTITLE_PARAGRAPH_GAP_SECONDS,
  SUBTITLE_CONTEXT_LOOKBEHIND_WORDS: wordTiming.SUBTITLE_CONTEXT_LOOKBEHIND_WORDS,
  SUBTITLE_STRONG_PREFIX_LENGTH: chainMatching.SUBTITLE_STRONG_PREFIX_LENGTH,
  SUBTITLE_SPEAKER_MATCH_BONUS: chainMatching.SUBTITLE_SPEAKER_MATCH_BONUS,
  SUBTITLE_CONTEXT_WORD_SCORE: chainMatching.SUBTITLE_CONTEXT_WORD_SCORE,
  TYPEMATE_GHOST_TOTAL_MAX_CHARS: ghostPreview.TYPEMATE_GHOST_TOTAL_MAX_CHARS,
  TYPEMATE_GHOST_PRIMARY_MAX_CHARS: ghostPreview.TYPEMATE_GHOST_PRIMARY_MAX_CHARS,
  TYPEMATE_GHOST_SECONDARY_MAX_CHARS: ghostPreview.TYPEMATE_GHOST_SECONDARY_MAX_CHARS,
  TYPEMATE_GHOST_MIN_RENDER_CHARS: ghostPreview.TYPEMATE_GHOST_MIN_RENDER_CHARS,
  TYPEMATE_GHOST_BASE_FONT_SIZE: ghostPreview.TYPEMATE_GHOST_BASE_FONT_SIZE,
  TYPEMATE_GHOST_BASE_WRAP_COLUMNS: ghostPreview.TYPEMATE_GHOST_BASE_WRAP_COLUMNS,
  TYPEMATE_GHOST_MIN_WRAP_COLUMNS: ghostPreview.TYPEMATE_GHOST_MIN_WRAP_COLUMNS,
  TYPEMATE_GHOST_LINE_END_PADDING_CHARS: ghostPreview.TYPEMATE_GHOST_LINE_END_PADDING_CHARS,
  isQuotedDirectSpeechPrefix: lineContext.isQuotedDirectSpeechPrefix,
  getInlineCompletionTriggerKind: lineContext.getInlineCompletionTriggerKind,
  buildSpeakerLabels: speakerLabels.buildSpeakerLabels,
  createSpeakerLabelMatcher: speakerLabels.createSpeakerLabelMatcher,
  withSubtitleGhostPreview: completion.withSubtitleGhostPreview,
  withGhostPreview: ghostPreview.withGhostPreview,
  estimateGhostPreviewBudget: ghostPreview.estimateGhostPreviewBudget,
  estimateGhostWrapColumn: ghostPreview.estimateGhostWrapColumn,
  estimateTextColumn: ghostPreview.estimateTextColumn,
  normalizePositiveInteger: ghostPreview.normalizePositiveInteger,
  compactGhostPreview: ghostPreview.compactGhostPreview,
  compactGhostPreviewForDisplay: ghostPreview.compactGhostPreviewForDisplay,
  limitSubtitleCompletionToSingleWord: completion.limitSubtitleCompletionToSingleWord,
  limitBlankLineInlineCompletion: completion.limitBlankLineInlineCompletion,
  createSubtitleCompletionText: completion.createSubtitleCompletionText,
  createSubtitleCompletion: completion.createSubtitleCompletion,
  createBlankLineSubtitleCompletion: blankLine.createBlankLineSubtitleCompletion,
  findQuestionAddresseeFromDocument: blankLine.findQuestionAddresseeFromDocument,
  normalizeMinPrefixLength: chainMatching.normalizeMinPrefixLength,
  findTimedContentWordIndex: chainMatching.findTimedContentWordIndex,
  findTimedNextWordCompletion: chainMatching.findTimedNextWordCompletion,
  shouldSkipTimedWordAfterManualInput: chainMatching.shouldSkipTimedWordAfterManualInput,
  dominantSpeakerIdForWords: wordTiming.dominantSpeakerIdForWords,
  getSubtitleWordsNearTime: wordTiming.getSubtitleWordsNearTime,
  getSubtitleWordsNearTimeWithAdjacentBlocksOnPause: wordTiming.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
  getSubtitleWordsNearTimeWithPreviousContext: wordTiming.getSubtitleWordsNearTimeWithPreviousContext,
  appendFollowingSubtitleBlocksForChain: wordTiming.appendFollowingSubtitleBlocksForChain,
  participantSuggestionNames: speakerLabels.participantSuggestionNames,
  activeParticipantSuggestionNames: speakerLabels.activeParticipantSuggestionNames,
  dictionarySuggestionNames: speakerLabels.dictionarySuggestionNames,
  firstNaturalNameWord: speakerLabels.firstNaturalNameWord,
  startsWithUppercaseLetter: lineContext.startsWithUppercaseLetter,
  getCurrentWordPrefix: lineContext.getCurrentWordPrefix,
  getPreviousWordWhenAfterWhitespace: lineContext.getPreviousWordWhenAfterWhitespace,
};
