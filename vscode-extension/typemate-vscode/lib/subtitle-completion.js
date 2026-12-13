const {
  prepareSubtitleLinePrefix,
  getTypedSubtitleContext,
  findFirstContentWordIndexForSpeaker,
} = require("./subtitle-line-context");
const {
  findNextWordCompletion,
  findPrefixCompletion,
  completionForWord,
  isHotstringAbbreviation,
  normalizeMinPrefixLength,
} = require("./subtitle-chain-matching");
const { withGhostPreview } = require("./subtitle-ghost-preview");
const { INLINE_COMPLETION_WORD_SOURCE } = require("./text-normalize");

const TYPEMATE_SINGLE_WORD_MAX_CHARS = 48;
const FIRST_INLINE_WORD = new RegExp(
  "^(" + /[^\p{L}\p{N}_]*/u.source + "(?:" + INLINE_COMPLETION_WORD_SOURCE + "))" + /([^\p{L}\p{N}_]*)/u.source,
  "u",
);

function limitSubtitleCompletionToSingleWord(value) {
  // Collapse newlines first: the old `$`-anchored regex failed open on multi-line
  // cues and returned the entire remaining paragraph as a "single" completion.
  const text = String(value || "").replace(/[\r\n\u2028\u2029]+/gu, " ");
  if (!text) {
    return "";
  }

  const match = FIRST_INLINE_WORD.exec(text);
  if (match) {
    // First lexical word + its trailing separator only (stops before the next word).
    const offer = `${match[1]}${match[2] || ""}`;
    return offer.length > TYPEMATE_SINGLE_WORD_MAX_CHARS ? "" : offer;
  }

  // Punctuation-only offers such as ": " or "— ".
  const punctOnly = /^[^\p{L}\p{N}_]+/u.exec(text);
  if (!punctOnly) {
    return "";
  }
  return punctOnly[0].length > TYPEMATE_SINGLE_WORD_MAX_CHARS ? "" : punctOnly[0];
}

function limitBlankLineInlineCompletion(value) {
  const text = String(value || "").replace(/[\r\n\u2028\u2029]+/gu, " ");
  const labeled = /^([^\p{L}\p{N}_]*[\p{L}\p{N}_]+(?:[’'`-][\p{L}\p{N}_]+)*:\s*)([\s\S]*)$/u.exec(text);
  if (labeled) {
    return `${labeled[1]}${limitSubtitleCompletionToSingleWord(labeled[2])}`;
  }
  return limitSubtitleCompletionToSingleWord(text);
}

function createSubtitleCompletion(linePrefix, words, config, options = {}) {
  const prepared = prepareSubtitleLinePrefix(linePrefix, options.speakerNames);
  const context = getTypedSubtitleContext(prepared.textPrefix);
  const speakerNames = options.speakerNames || [];

  if (!context.currentWord) {
    if (context.afterWhitespace && context.completedWords.length > 0) {
      return {
        insertText: limitSubtitleCompletionToSingleWord(
          findNextWordCompletion(words, context.completedWords, {
            speakerNames,
            hotstringTitleWords: options.hotstringTitleWords,
            activeSpeakerKey: prepared.speakerKey,
            afterSpeakerLabel: prepared.afterSpeakerLabel,
            linePrefix: prepared.textPrefix,
            acceptedWord: options.acceptedWord,
          joinDashWithWord: options.joinDashWithWord,
            previousLineWords: options.previousLineWords,
            verifiedCommasOnly: options.verifiedCommasOnly,
          }),
        ),
        prefix: "",
        completionText: "",
      };
    }

    if (prepared.afterSpeakerLabel && prepared.textPrefix.trim() === "") {
      const startIndex = findFirstContentWordIndexForSpeaker(words, speakerNames, prepared.speakerKey);
      if (startIndex < 0) {
        return { insertText: "", prefix: "", completionText: "" };
      }

      return {
        insertText: limitSubtitleCompletionToSingleWord(completionForWord(words[startIndex], 0, {
          verifiedCommasOnly: options.verifiedCommasOnly,
        })),
        prefix: "",
        completionText: "",
      };
    }

    return { insertText: "", prefix: "", completionText: "" };
  }

  // Exact hotstring abbreviations only compete with SRT ghosts when the inline
  // editor badge is enabled. Status-bar-only hints must not hide autocomplete.
  if (
    config.get("hotstringHintEditorBadgeEnabled", false) &&
    isHotstringAbbreviation(context.currentWord, options.hotstringAbbreviations)
  ) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const minPrefixLength = normalizeMinPrefixLength(config.get("minAutocompletePrefixLength", 1));
  if (context.currentWord.length < minPrefixLength) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const insertText = limitSubtitleCompletionToSingleWord(
    findPrefixCompletion(words, context.currentWord, context.completedWords, {
      speakerNames,
      hotstringTitleWords: options.hotstringTitleWords,
      activeSpeakerKey: prepared.speakerKey,
      afterSpeakerLabel: prepared.afterSpeakerLabel,
      strongPrefixLength: minPrefixLength,
      joinDashWithWord: options.joinDashWithWord,
      allowWeakBlockStartPrefix: !!options.allowWeakBlockStartPrefix,
      allowWeakInterruptedPrefix: !!options.allowWeakInterruptedPrefix,
      allowPlayheadPrefixRecovery: options.allowPlayheadPrefixRecovery !== false,
      previousLineWords: options.previousLineWords,
      verifiedCommasOnly: options.verifiedCommasOnly,
      linePrefix: prepared.textPrefix,
    }),
  );
  return {
    insertText,
    prefix: insertText ? context.currentWord : "",
    completionText: insertText ? `${context.currentWord}${insertText}` : "",
  };
}

function createSubtitleCompletionText(linePrefix, words, config, options = {}) {
  return createSubtitleCompletion(linePrefix, words, config, options).insertText;
}

function withSubtitleGhostPreview(completion, linePrefix, words, config, options = {}) {
  const primaryText = completion && completion.insertText ? completion.insertText : "";
  if (!primaryText) {
    return completion;
  }

  // Optional next-word preview metadata; the editor shows only the primary offer.
  const secondary = createSubtitleCompletion(`${String(linePrefix || "")}${primaryText}`, words, config, options);
  return withGhostPreview(completion, primaryText, secondary.insertText || "");
}

module.exports = {
  limitSubtitleCompletionToSingleWord,
  limitBlankLineInlineCompletion,
  createSubtitleCompletion,
  createSubtitleCompletionText,
  withSubtitleGhostPreview,
};
