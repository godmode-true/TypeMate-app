const { normalizeCompletionText, normalizeWord } = require("./text-normalize");
const {
  speakerLabelKeySet,
  isSpeakerLabelWord,
  nearestSpeakerKeyBefore,
  participantSuggestionNames,
  firstNaturalNameWord,
} = require("./subtitle-speaker-labels");
const {
  SUBTITLE_CONTEXT_LOOKBEHIND_WORDS,
  isUnfinishedSubtitleBlockContinuation,
} = require("./subtitle-word-timing");
const { trailingBoundaryAfterLastLineWord, findFirstContentWordIndexForSpeaker } = require("./subtitle-line-context");

const NATURAL_WORD_PATTERN = /^[\p{L}]+(?:[’'`-][\p{L}]+)*$/u;
const SUBTITLE_STRONG_PREFIX_LENGTH = 3;
const SUBTITLE_SPEAKER_MATCH_BONUS = 50;
const SUBTITLE_CONTEXT_WORD_SCORE = 30;
const SUBTITLE_ASR_NEAR_MATCH_MIN_LENGTH = 6;
const SUBTITLE_ASR_NEAR_MATCH_MIN_PREFIX = 3;
const SUBTITLE_ASR_NEAR_MATCH_MAX_DISTANCE = 2;
const SUBTITLE_ASR_NEAR_MATCH_SCORE_PENALTY = 18;
const TIMED_NEXT_WORD_BRIDGE_WORDS = new Set(["да", "ну", "ага", "угу"]);

function subtitleWordEditDistance(left, right) {
  const a = String(left || "");
  const b = String(right || "");
  if (a === b) {
    return 0;
  }
  if (!a) {
    return b.length;
  }
  if (!b) {
    return a.length;
  }

  const previous = Array.from({ length: b.length + 1 }, (_, index) => index);
  for (let leftIndex = 1; leftIndex <= a.length; leftIndex += 1) {
    const current = [leftIndex];
    for (let rightIndex = 1; rightIndex <= b.length; rightIndex += 1) {
      const substitutionCost = a[leftIndex - 1] === b[rightIndex - 1] ? 0 : 1;
      current.push(
        Math.min(
          previous[rightIndex] + 1,
          current[rightIndex - 1] + 1,
          previous[rightIndex - 1] + substitutionCost,
        ),
      );
    }
    previous.splice(0, previous.length, ...current);
  }
  return previous[b.length];
}

function commonNormalizedPrefixLength(left, right) {
  const limit = Math.min(left.length, right.length);
  let index = 0;
  while (index < limit && left[index] === right[index]) {
    index += 1;
  }
  return index;
}

function areAsrNearMatchWords(typedWord, subtitleWord) {
  const typed = normalizeWord(typedWord);
  const subtitle = normalizeWord(subtitleWord);
  if (!typed || !subtitle || typed === subtitle) {
    return false;
  }

  const typedLength = Array.from(typed).length;
  const subtitleLength = Array.from(subtitle).length;
  if (
    typedLength < SUBTITLE_ASR_NEAR_MATCH_MIN_LENGTH ||
    subtitleLength < SUBTITLE_ASR_NEAR_MATCH_MIN_LENGTH ||
    Math.abs(typedLength - subtitleLength) > 1
  ) {
    return false;
  }

  if (commonNormalizedPrefixLength(typed, subtitle) < SUBTITLE_ASR_NEAR_MATCH_MIN_PREFIX) {
    return false;
  }

  return subtitleWordEditDistance(typed, subtitle) <= SUBTITLE_ASR_NEAR_MATCH_MAX_DISTANCE;
}

function normalizeMinPrefixLength(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return 1;
  }

  return Math.max(1, Math.min(8, Math.round(parsed)));
}

function isKnownCompletionNameWord(word, names) {
  const normalized = normalizeWord(word);
  if (!normalized) {
    return false;
  }

  return participantSuggestionNames(names).some((name) => {
    const candidate = firstNaturalNameWord(name);
    return candidate && normalizeWord(candidate) === normalized;
  });
}

function isKnownCompletionHotstringTitleWord(word, titleWords) {
  const normalized = normalizeWord(word);
  if (!normalized || !titleWords) {
    return false;
  }

  if (titleWords instanceof Set) {
    return titleWords.has(normalized);
  }

  if (Array.isArray(titleWords)) {
    return titleWords.some((candidate) => normalizeWord(candidate) === normalized);
  }

  return false;
}

function isCasedLetter(char) {
  const value = String(char || "");
  return /^\p{L}$/u.test(value) && value.toLocaleLowerCase() !== value.toLocaleUpperCase();
}

function isLowercaseLetter(char) {
  const value = String(char || "");
  return isCasedLetter(value) && value === value.toLocaleLowerCase();
}

function isUppercaseLetter(char) {
  const value = String(char || "");
  return isCasedLetter(value) && value === value.toLocaleUpperCase();
}

function isHotstringAbbreviation(currentWord, hotstringAbbreviations) {
  if (!currentWord || !hotstringAbbreviations) {
    return false;
  }

  const normalized = normalizeWord(currentWord);
  if (hotstringAbbreviations instanceof Set) {
    return hotstringAbbreviations.has(normalized);
  }

  if (Array.isArray(hotstringAbbreviations)) {
    return hotstringAbbreviations.some((abbr) => normalizeWord(abbr) === normalized);
  }

  return false;
}

function isSingleQuotedSubtitleTitleWord(word) {
  const text = String((word && word.text) || "");
  if (!NATURAL_WORD_PATTERN.test(text)) {
    return false;
  }

  const before = String((word && word.before) || "");
  const after = String((word && word.after) || "");
  if (!/^["«“„]$/u.test(before)) {
    return false;
  }

  if (before === "«") {
    return after.startsWith("»");
  }

  if (before === "„") {
    return after.startsWith("“") || after.startsWith("”");
  }

  if (before === "“") {
    return after.startsWith("”");
  }

  return /^["”]/u.test(after);
}

function applyCompletionInitialCasePreference(wordText, preference, options = {}) {
  const text = String(wordText || "");
  if (!NATURAL_WORD_PATTERN.test(text)) {
    return text;
  }

  const chars = Array.from(text);
  if (!chars.length) {
    return text;
  }

  if (preference === "lower") {
    if (!isUppercaseLetter(chars[0]) || chars.slice(1).some(isUppercaseLetter)) {
      return text;
    }

    if (
      options.quotedTitle ||
      isKnownCompletionNameWord(text, options.names || []) ||
      isKnownCompletionHotstringTitleWord(text, options.hotstringTitleWords)
    ) {
      return text;
    }

    const firstLower = chars[0].toLocaleLowerCase();
    const corrected = `${firstLower}${text.slice(chars[0].length)}`;
    return Array.from(firstLower).length === 1 && corrected.length === text.length ? corrected : text;
  }

  if (preference === "upper") {
    if (!isLowercaseLetter(chars[0]) || chars.slice(1).some(isUppercaseLetter)) {
      return text;
    }

    const firstUpper = chars[0].toLocaleUpperCase();
    const corrected = `${firstUpper}${text.slice(chars[0].length)}`;
    return Array.from(firstUpper).length === 1 && corrected.length === text.length ? corrected : text;
  }

  return text;
}

function subtitleBoundaryCasePreference(value) {
  const text = String(value || "").trimEnd();
  if (!text) {
    return "";
  }

  if (/[.!?…](?:["')\]}»“”’]*)$/u.test(text)) {
    return "upper";
  }

  if (/[,;:](?:["')\]}»“”’]*)$/u.test(text)) {
    return "lower";
  }

  return "";
}

function completionWordTextForTypedBoundary(word, previousWord, options = {}) {
  if (!word) {
    return "";
  }

  // A lone word wrapped in quotes is a title/proper noun — never suggest lowercase.
  if (isSingleQuotedSubtitleTitleWord(word)) {
    return applyCompletionInitialCasePreference(word.text, "upper", { quotedTitle: true });
  }

  if (!previousWord) {
    return word.text || "";
  }

  const caseOptions = {
    names: options.speakerNames || [],
    hotstringTitleWords: options.hotstringTitleWords,
  };

  const typedPreference = subtitleBoundaryCasePreference(trailingBoundaryAfterLastLineWord(options.linePrefix));
  if (!typedPreference) {
    if (!isUnfinishedSubtitleBlockContinuation(word, previousWord)) {
      return word.text || "";
    }

    return applyCompletionInitialCasePreference(word.text, "lower", caseOptions);
  }

  const sourcePreference = subtitleBoundaryCasePreference(previousWord.after);
  if (typedPreference === sourcePreference) {
    return word.text || "";
  }

  return applyCompletionInitialCasePreference(word.text, typedPreference, caseOptions);
}

function startsWithStandaloneDashSeparator(value) {
  return /^\s*[-‐‑‒–—](?:\s|$)/u.test(String(value || ""));
}

function remainingDashSeparatorCompletion(separator, linePrefix) {
  const source = normalizeCompletionText(separator);
  const typed = normalizeCompletionText(trailingBoundaryAfterLastLineWord(linePrefix));
  if (!source || !typed || !source.startsWith(typed) || source.length <= typed.length) {
    return "";
  }

  const remaining = source.slice(typed.length);
  if (!startsWithStandaloneDashSeparator(remaining)) {
    return "";
  }

  const match = remaining.match(/^\s*[\-‐‑‒–—]\s*/u);
  return match ? normalizeCompletionText(match[0]) : "";
}

function ensureCompletionSpacing(text) {
  const value = String(text || "");
  return /[,.!?;:…]$/u.test(value) ? `${value} ` : value;
}

function stripRedundantLeadingOpeningQuote(completion, linePrefix) {
  const text = String(completion || "");
  const typedQuote = /(["«“„])\s*$/u.exec(String(linePrefix || ""));
  if (!text || !typedQuote) {
    return text;
  }

  const escaped = typedQuote[1].replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
  return text.replace(new RegExp(`^\\s*${escaped}`, "u"), "");
}

function completionPrefixForWord(word, typedLength, options = {}) {
  const before = String((word && word.before) || "");
  if (!before || typedLength > 0) {
    return "";
  }

  const linePrefix = String((options && options.linePrefix) || "");
  return linePrefix.endsWith(before) ? "" : before;
}

function trailingCompletionSeparator(word, options) {
  const separator = word.after || " ";
  return options.verifiedCommasOnly && !word.verifiedCommaAfter && /^,\s*$/u.test(separator) ? " " : separator;
}

function completionForWord(word, typedLength, options = {}) {
  if (!word) {
    return "";
  }

  const after = startsWithStandaloneDashSeparator(word.after) ? " " : trailingCompletionSeparator(word, options);
  const before = completionPrefixForWord(word, typedLength, options);
  const wordText = Object.prototype.hasOwnProperty.call(options, "wordText")
    ? String(options.wordText || "")
    : String(word.text || "");
  return stripRedundantLeadingOpeningQuote(
    normalizeCompletionText(ensureCompletionSpacing(`${before}${wordText.slice(typedLength)}${after}`)),
    options.linePrefix,
  );
}

function completionAfterExactWord(words, index, labels, options = {}) {
  const current = words[index];
  const next = words[index + 1];
  if (!options.joinDashWithWord && startsWithStandaloneDashSeparator(current && current.after)) {
    return "";
  }

  let completion = current.after ? trailingCompletionSeparator(current, options) : "";
  if (next && !isSpeakerLabelWord(words, index + 1, labels)) {
    const nextPrefix = completionPrefixForWord(next, 0, options);
    if (nextPrefix && !(options.joinDashWithWord && startsWithStandaloneDashSeparator(completion))) {
      return stripRedundantLeadingOpeningQuote(
        normalizeCompletionText(ensureCompletionSpacing(completion)),
        options.linePrefix,
      );
    }

    completion += nextPrefix + completionWordTextForTypedBoundary(next, current, options);
    completion += trailingCompletionSeparator(next, options);
  }

  return stripRedundantLeadingOpeningQuote(
    normalizeCompletionText(ensureCompletionSpacing(completion)),
    options.linePrefix,
  );
}

function scoreContextBefore(words, candidateIndex, completedWords, labels) {
  if (!Array.isArray(completedWords) || completedWords.length === 0) {
    return 0;
  }

  const maxLookBehind = Math.min(completedWords.length, candidateIndex, SUBTITLE_CONTEXT_LOOKBEHIND_WORDS);
  let score = 0;

  for (let offset = 1; offset <= maxLookBehind; offset += 1) {
    const typedWord = completedWords[completedWords.length - offset];
    const subtitleWord = words[candidateIndex - offset];
    if (isSpeakerLabelWord(words, candidateIndex - offset, labels)) {
      break;
    }

    if (!subtitleWord || subtitleWord.norm !== typedWord) {
      break;
    }

    score += 1;
  }

  return score;
}

function isFirstContentWordInSubtitleBlock(words, candidateIndex, labels) {
  if (!Array.isArray(words) || candidateIndex < 0 || candidateIndex >= words.length) {
    return false;
  }

  const candidate = words[candidateIndex];
  if (!candidate || candidate.subtitleLookbehindBlock) {
    return false;
  }

  const candidateBlockIndex = Number(candidate.subtitleBlockIndex);
  for (let index = candidateIndex - 1; index >= 0; index -= 1) {
    const word = words[index];
    if (!word) {
      continue;
    }

    if (Number.isFinite(candidateBlockIndex) && Number(word.subtitleBlockIndex) !== candidateBlockIndex) {
      break;
    }

    if (!isSpeakerLabelWord(words, index, labels)) {
      return false;
    }
  }

  return true;
}

function previousContentWordInSameSubtitleBlock(words, candidateIndex, labels) {
  const candidate = words[candidateIndex];
  const candidateBlockIndex = Number(candidate && candidate.subtitleBlockIndex);

  for (let index = candidateIndex - 1; index >= 0; index -= 1) {
    const word = words[index];
    if (!word) {
      continue;
    }

    if (Number.isFinite(candidateBlockIndex) && Number(word.subtitleBlockIndex) !== candidateBlockIndex) {
      break;
    }

    if (!isSpeakerLabelWord(words, index, labels)) {
      return index;
    }
  }

  return -1;
}

function isInterruptedSubtitleChainRestart(words, candidateIndex, context, contextScore) {
  if (
    contextScore > 0 ||
    !Array.isArray(words) ||
    !Array.isArray(context && context.completedWords) ||
    context.completedWords.length === 0 ||
    candidateIndex <= 0 ||
    candidateIndex >= words.length
  ) {
    return false;
  }

  const candidate = words[candidateIndex];
  if (!candidate || candidate.subtitleLookbehindBlock) {
    return false;
  }

  const previousIndex = previousContentWordInSameSubtitleBlock(words, candidateIndex, context.labels);
  if (previousIndex < 0) {
    return false;
  }

  const previousWord = words[previousIndex];
  const lastTypedWord = context.completedWords[context.completedWords.length - 1];
  return !!previousWord && previousWord.norm !== lastTypedWord;
}

function isPlayheadPrefixRecoveryCandidate(words, candidateIndex, context) {
  // After a broken chain (garbage / VLC ahead), re-latch onto the live cue from the
  // first typed letter — do not wait for a 3-char strong prefix or clean left-context.
  if (context.allowPlayheadPrefixRecovery === false) {
    return false;
  }
  const currentWordLength = String(context.currentWord || "").length;
  if (currentWordLength < 1) {
    return false;
  }
  const labels = context.labels;
  const timedOptions = { activeSpeakerKey: context.activeSpeakerKey || "" };
  if (!isTimedSubtitleContentWord(words, candidateIndex, labels, timedOptions)) {
    return false;
  }

  if (Array.isArray(context.completedWords) && context.completedWords.length > 0) {
    const lastTyped = normalizeWord(context.completedWords[context.completedWords.length - 1]);
    if (!lastTyped) {
      return false;
    }
    // Short restart tokens ("и ", "а ") after a finished sentence are intentional —
    // stay silent unless interrupted-prefix restart is explicitly enabled.
    if (Array.from(lastTyped).length <= 2 && !context.allowWeakInterruptedPrefix) {
      return false;
    }
    // Last typed token still appears in the live cue: ordinary ranking owns the match.
    if (typedBridgeWordExistsInLiveCue(words, lastTyped, labels)) {
      return false;
    }
  }

  const timedIndex = findTimedContentWordIndex(words, {
    speakerNames: context.speakerNames,
    activeSpeakerKey: context.activeSpeakerKey || "",
  });
  if (timedIndex < 0 || candidateIndex < timedIndex || candidateIndex > timedIndex + 2) {
    return false;
  }

  const timed = words[timedIndex];
  const candidate = words[candidateIndex];
  if (!timed || !candidate) {
    return false;
  }
  if (
    Number.isFinite(Number(timed.subtitleBlockIndex)) &&
    Number.isFinite(Number(candidate.subtitleBlockIndex)) &&
    Number(timed.subtitleBlockIndex) !== Number(candidate.subtitleBlockIndex)
  ) {
    return false;
  }
  return true;
}

function subtitleTimingPenalty(word, fallbackIndex) {
  if (!word) {
    return 0;
  }

  const wordIndex = Number.isFinite(Number(word.subtitleWordIndex)) ? Number(word.subtitleWordIndex) : fallbackIndex;
  const estimatedIndex = Number.isFinite(Number(word.subtitleEstimatedWordIndex))
    ? Number(word.subtitleEstimatedWordIndex)
    : 0;
  const blockIndex = Number.isFinite(Number(word.subtitleBlockIndex)) ? Number(word.subtitleBlockIndex) : 0;
  const relativeBlockIndex = Number.isFinite(Number(word.subtitleRelativeBlockIndex))
    ? Number(word.subtitleRelativeBlockIndex)
    : blockIndex;
  const relativePenalty = Math.min(12, Math.max(0, relativeBlockIndex) * 3);
  // Lookbehind cue words only anchor typed context; keep a mild bias toward the live cue.
  const lookbehindPenalty = word.subtitleLookbehindBlock ? 4 : 0;

  return Math.min(24, Math.abs(wordIndex - estimatedIndex)) + relativePenalty + lookbehindPenalty;
}

function isTimedSubtitleContentWord(words, index, labels, options = {}) {
  if (!Array.isArray(words) || index < 0 || index >= words.length) {
    return false;
  }

  const word = words[index];
  if (!word || word.subtitleLookbehindBlock || isSpeakerLabelWord(words, index, labels)) {
    return false;
  }

  const relativeBlockIndex = Number(word.subtitleRelativeBlockIndex);
  if (Number.isFinite(relativeBlockIndex) && relativeBlockIndex < 0) {
    return false;
  }

  const speakerKey = nearestSpeakerKeyBefore(words, index, labels);
  return !(options.activeSpeakerKey && speakerKey && speakerKey !== options.activeSpeakerKey);
}

function compareTimedSubtitleWord(left, right) {
  if (left.penalty !== right.penalty) {
    return right.penalty - left.penalty;
  }

  if (left.relativeBlockIndex !== right.relativeBlockIndex) {
    return right.relativeBlockIndex - left.relativeBlockIndex;
  }

  return right.index - left.index;
}

function findTimedContentWordIndex(words, options = {}) {
  const labels = speakerLabelKeySet(options.speakerNames);
  let best = null;

  for (let index = 0; index < words.length; index += 1) {
    if (!isTimedSubtitleContentWord(words, index, labels, options)) {
      continue;
    }

    const word = words[index];
    const rank = {
      index,
      penalty: subtitleTimingPenalty(word, index),
      relativeBlockIndex: Number.isFinite(Number(word.subtitleRelativeBlockIndex))
        ? Number(word.subtitleRelativeBlockIndex)
        : 0,
    };
    if (!best || compareTimedSubtitleWord(rank, best) > 0) {
      best = rank;
    }
  }

  return best ? best.index : -1;
}

function nextTimedContentWordIndex(words, index, labels, options = {}) {
  for (let nextIndex = index + 1; nextIndex < words.length; nextIndex += 1) {
    if (isTimedSubtitleContentWord(words, nextIndex, labels, options)) {
      return nextIndex;
    }
  }

  return -1;
}

function shouldSkipTimedWordAfterManualInput(candidate, completedWords) {
  if (!candidate || !Array.isArray(completedWords) || completedWords.length === 0) {
    return false;
  }

  const lastTypedWord = completedWords[completedWords.length - 1];
  return (
    !!lastTypedWord &&
    lastTypedWord.length >= 3 &&
    candidate.norm !== lastTypedWord &&
    (candidate.norm.startsWith(lastTypedWord) || areAsrNearMatchWords(lastTypedWord, candidate.norm))
  );
}

function timedNextWordFallbackBridgeWord(completedWords) {
  if (!Array.isArray(completedWords) || completedWords.length === 0) {
    return "";
  }

  return normalizeWord(completedWords[completedWords.length - 1]);
}

function typedBridgeWordExistsInLiveCue(words, word, labels) {
  if (!word || !Array.isArray(words)) {
    return false;
  }
  for (let index = 0; index < words.length; index += 1) {
    const candidate = words[index];
    if (
      candidate &&
      candidate.norm === word &&
      !candidate.subtitleLookbehindBlock &&
      !isSpeakerLabelWord(words, index, labels)
    ) {
      return true;
    }
  }
  return false;
}

function canUseTimedNextWordFallback(words, completedWords, options = {}) {
  const word = timedNextWordFallbackBridgeWord(completedWords);
  if (!word) {
    return false;
  }

  if (completedWords.length <= 2 && (Array.from(word).length <= 2 || TIMED_NEXT_WORD_BRIDGE_WORDS.has(word))) {
    return true;
  }

  const labels = speakerLabelKeySet(options.speakerNames);
  // Single garbage bridge not present in the live cue — snap to the playhead word.
  // Longer unmatched left-context stays silent (do not invent a hang from timing alone).
  if (completedWords.length === 1 && !typedBridgeWordExistsInLiveCue(words, word, labels)) {
    return true;
  }

  const index = findTimedContentWordIndex(words, options);
  if (index < 0) {
    return false;
  }

  if (isFirstContentWordInSubtitleBlock(words, index, labels)) {
    return true;
  }

  return shouldSkipTimedWordAfterManualInput(words[index], completedWords);
}

function findTimedNextWordCompletion(words, completedWords, options = {}) {
  if (!Array.isArray(completedWords) || completedWords.length === 0) {
    return "";
  }

  const labels = speakerLabelKeySet(options.speakerNames);
  let index = findTimedContentWordIndex(words, options);
  if (index < 0) {
    return "";
  }

  if (shouldSkipTimedWordAfterManualInput(words[index], completedWords)) {
    index = nextTimedContentWordIndex(words, index, labels, options);
    if (index < 0) {
      return "";
    }
  }

  const previousIndex = previousContentWordInSameSubtitleBlock(words, index, labels);
  const previousWord = previousIndex >= 0 ? words[previousIndex] : null;
  return completionForWord(words[index], 0, {
    ...options,
    wordText: completionWordTextForTypedBoundary(words[index], previousWord, options),
  });
}

function rankSubtitleCandidate(words, candidateIndex, context) {
  const contextScore = scoreContextBefore(words, candidateIndex, context.completedWords, context.labels);
  const speakerKey = nearestSpeakerKeyBefore(words, candidateIndex, context.labels);
  const hasExplicitSpeaker = speakerKey !== "";
  const activeSpeakerKey = context.activeSpeakerKey || "";
  // After an editorial speaker label, do not block the cue's content just because
  // SRT diarization named a different speaker. Still refuse to cross into another
  // explicit label token via isSpeakerLabelWord on the offer index.
  const speakerMismatch =
    activeSpeakerKey &&
    hasExplicitSpeaker &&
    speakerKey !== activeSpeakerKey &&
    !context.afterSpeakerLabel;
  const speakerMatch = activeSpeakerKey && hasExplicitSpeaker && speakerKey === activeSpeakerKey;
  const currentWordLength = String(context.currentWord || "").length;
  const strongPrefixLength = normalizeMinPrefixLength(context.strongPrefixLength || SUBTITLE_STRONG_PREFIX_LENGTH);
  const hasNoTypedContext = !Array.isArray(context.completedWords) || context.completedWords.length === 0;
  const hasStrongPrefix = hasNoTypedContext && currentWordLength >= strongPrefixLength;
  const hasContext = contextScore > 0 || !!context.exactWordContext;
  const afterSpeakerStart = !!context.afterSpeakerLabel && !hasExplicitSpeaker;
  const weakBlockStartPrefix =
    !!context.allowWeakBlockStartPrefix &&
    currentWordLength > 0 &&
    isFirstContentWordInSubtitleBlock(words, candidateIndex, context.labels);
  const weakInterruptedPrefix =
    !!context.allowWeakInterruptedPrefix &&
    currentWordLength > 0 &&
    isInterruptedSubtitleChainRestart(words, candidateIndex, context, contextScore);
  const playheadPrefixRecovery = isPlayheadPrefixRecoveryCandidate(words, candidateIndex, context);
  const allowed =
    !speakerMismatch &&
    (hasContext ||
      speakerMatch ||
      afterSpeakerStart ||
      hasStrongPrefix ||
      weakBlockStartPrefix ||
      weakInterruptedPrefix ||
      playheadPrefixRecovery);
  const rawTimePenalty = subtitleTimingPenalty(words[candidateIndex], candidateIndex);
  // Mid-word typing should stick to the nearest spoken/upcoming word, not a same-prefix earlier hit.
  const timePenalty = currentWordLength > 0 ? rawTimePenalty * 2 : rawTimePenalty;

  return {
    allowed,
    contextScore,
    speakerMatch,
    score:
      contextScore * SUBTITLE_CONTEXT_WORD_SCORE +
      (speakerMatch ? SUBTITLE_SPEAKER_MATCH_BONUS : 0) +
      (weakInterruptedPrefix ? SUBTITLE_CONTEXT_WORD_SCORE : 0) +
      (weakBlockStartPrefix ? SUBTITLE_CONTEXT_WORD_SCORE : 0) +
      (playheadPrefixRecovery ? SUBTITLE_CONTEXT_WORD_SCORE * 2 : 0) +
      Math.min(currentWordLength, 8) -
      timePenalty,
    timePenalty,
    candidateIndex,
  };
}

function compareSubtitleCandidateRanks(left, right) {
  if (left.score !== right.score) {
    return left.score - right.score;
  }

  if (left.contextScore !== right.contextScore) {
    return left.contextScore - right.contextScore;
  }

  if (left.timePenalty !== right.timePenalty) {
    return right.timePenalty - left.timePenalty;
  }

  // Equal context: prefer the later stem so "в тот вечер тот " → человек, not вечер again.
  return left.candidateIndex - right.candidateIndex;
}

function rankExactCompletedContextWord(words, index, completedWords, options, labels) {
  const rank = rankSubtitleCandidate(words, index, {
    completedWords: completedWords.slice(0, -1),
    exactWordContext: true,
    labels,
    activeSpeakerKey: options.activeSpeakerKey || "",
    afterSpeakerLabel: !!options.afterSpeakerLabel,
  });
  rank.contextScore += 1;
  rank.score += SUBTITLE_CONTEXT_WORD_SCORE;
  // Repeated stems like "объем … объем …" must prefer the live playhead occurrence.
  const timedIndex = findTimedContentWordIndex(words, {
    speakerNames: options.speakerNames,
    activeSpeakerKey: options.activeSpeakerKey || "",
  });
  if (timedIndex >= 0) {
    rank.score -= Math.min(24, Math.abs(index - timedIndex) * 4);
  }
  return rank;
}

function canAcceptAsrNearMatchContext(rank, words, index, options, labels) {
  if (!rank || !rank.allowed) {
    return false;
  }

  // Exact preceding anchors only; the corrected last token itself is not counted here.
  const precedingExact = Math.max(0, rank.contextScore - 1);
  if (precedingExact >= 2) {
    return true;
  }

  if (precedingExact < 1) {
    return false;
  }

  const timedIndex = findTimedContentWordIndex(words, {
    speakerNames: options.speakerNames,
    activeSpeakerKey: options.activeSpeakerKey || "",
  });
  return timedIndex === index && isTimedSubtitleContentWord(words, index, labels, options);
}

function findBestExactContextWordIndex(words, completedWords, options, labels) {
  const lastWord = completedWords[completedWords.length - 1];
  let bestIndex = -1;
  let bestRank = null;

  for (let index = 0; index < words.length; index += 1) {
    if (isSpeakerLabelWord(words, index, labels) || words[index].norm !== lastWord) {
      continue;
    }

    const rank = rankExactCompletedContextWord(words, index, completedWords, options, labels);
    if (!rank.allowed) {
      continue;
    }

    if (!bestRank || compareSubtitleCandidateRanks(rank, bestRank) > 0) {
      bestRank = rank;
      bestIndex = index;
    }
  }

  return bestIndex;
}

function findBestAsrNearMatchContextWordIndex(words, completedWords, options, labels) {
  const lastWord = completedWords[completedWords.length - 1];
  let bestIndex = -1;
  let bestRank = null;
  let tied = false;

  for (let index = 0; index < words.length; index += 1) {
    const candidate = words[index];
    if (
      isSpeakerLabelWord(words, index, labels) ||
      !candidate ||
      candidate.norm === lastWord ||
      !areAsrNearMatchWords(lastWord, candidate.norm)
    ) {
      continue;
    }

    const rank = rankExactCompletedContextWord(words, index, completedWords, options, labels);
    rank.score -= SUBTITLE_ASR_NEAR_MATCH_SCORE_PENALTY;
    if (!canAcceptAsrNearMatchContext(rank, words, index, options, labels)) {
      continue;
    }

    if (!bestRank || compareSubtitleCandidateRanks(rank, bestRank) > 0) {
      bestRank = rank;
      bestIndex = index;
      tied = false;
      continue;
    }

    if (compareSubtitleCandidateRanks(rank, bestRank) === 0) {
      tied = true;
    }
  }

  return tied ? -1 : bestIndex;
}

function findBestContextWordIndex(words, completedWords, options = {}) {
  if (!Array.isArray(words) || !words.length || !Array.isArray(completedWords) || !completedWords.length) {
    return -1;
  }

  const labels = speakerLabelKeySet(options.speakerNames);
  const exactIndex = findBestExactContextWordIndex(words, completedWords, options, labels);
  if (exactIndex >= 0) {
    return exactIndex;
  }

  // One-token ASR substitution only after exact alignment fails.
  return findBestAsrNearMatchContextWordIndex(words, completedWords, options, labels);
}

function findAnchoredManualSkipNextWordCompletion(words, completedWords, options = {}) {
  if (!Array.isArray(words) || !Array.isArray(completedWords) || completedWords.length < 2) {
    return "";
  }

  const labels = speakerLabelKeySet(options.speakerNames);
  const lastTyped = completedWords[completedWords.length - 1];
  const preceding = completedWords.slice(0, -1);

  // Longest preceding suffix first: keep the chain only when earlier words still anchor in SRT.
  for (let start = 0; start < preceding.length; start += 1) {
    const anchorWords = preceding.slice(start);
    if (anchorWords.length === 0) {
      continue;
    }

    const match = findBestContextWordIndex(words, anchorWords, options);
    if (match < 0 || match >= words.length - 1) {
      continue;
    }

    const skippedIndex = match + 1;
    if (isSpeakerLabelWord(words, skippedIndex, labels)) {
      continue;
    }

    const skipped = words[skippedIndex];
    if (
      !skipped ||
      skipped.norm === lastTyped ||
      areAsrNearMatchWords(lastTyped, skipped.norm) ||
      skipped.norm.startsWith(lastTyped) ||
      lastTyped.startsWith(skipped.norm)
    ) {
      // Primary matcher / timed-skip paths should own near and prefix cases.
      continue;
    }

    const offerIndex = skippedIndex + 1;
    if (offerIndex >= words.length || isSpeakerLabelWord(words, offerIndex, labels)) {
      return "";
    }

    return completionForWord(words[offerIndex], 0, {
      ...options,
      wordText: completionWordTextForTypedBoundary(words[offerIndex], words[skippedIndex], options),
    });
  }

  return "";
}

function isWeakAfterSpeakerRestartContext(completedWords, options = {}) {
  if (!options.afterSpeakerLabel) {
    return false;
  }
  if (!Array.isArray(completedWords) || completedWords.length === 0) {
    return true;
  }
  if (completedWords.length > 1) {
    return false;
  }
  const last = String(completedWords[0] || "");
  // Affirmations like "да " are intentional timed bridges, not false lookbehind restarts.
  if (TIMED_NEXT_WORD_BRIDGE_WORDS.has(last)) {
    return false;
  }
  // One short token after a fresh editorial label is usually a false lookbehind
  // re-anchor ("Модератор: У " → previous "У этих…") rather than catch-up typing.
  return Array.from(last).length <= 2;
}

function preferPlayheadOccurrenceOfLastCompletedWord(words, match, completedWords, options, labels) {
  if (match < 0 || !Array.isArray(words) || !Array.isArray(completedWords) || completedWords.length === 0) {
    return match;
  }

  const lastWord = completedWords[completedWords.length - 1];
  const timedIndex = findTimedContentWordIndex(words, options);
  if (!lastWord || timedIndex < 0) {
    return match;
  }

  // Lookbehind tokens only anchor catch-up typing ("Первый блок " → "целиком").
  // Do not yank that chain onto a later live repeat of the same word — unless this
  // is a weak restart right after an editorial speaker label.
  if (
    words[match] &&
    words[match].subtitleLookbehindBlock &&
    !isWeakAfterSpeakerRestartContext(completedWords, options)
  ) {
    return match;
  }

  // Live cue is already on a later repeat of the same token ("или будет" … "или просто").
  // Stay on the early hit when typed left-context is strictly stronger there
  // ("в тот " must keep "вечер", not jump to the later "тот самый").
  if (
    timedIndex !== match &&
    words[timedIndex] &&
    words[timedIndex].norm === lastWord &&
    !isSpeakerLabelWord(words, timedIndex, labels)
  ) {
    const earlyRank = rankExactCompletedContextWord(words, match, completedWords, options, labels);
    const liveRank = rankExactCompletedContextWord(words, timedIndex, completedWords, options, labels);
    if (earlyRank.contextScore > liveRank.contextScore) {
      return match;
    }
    if (liveRank.allowed) {
      return timedIndex;
    }
  }

  if (timedIndex <= match) {
    return match;
  }

  // Playhead moved past the early hit: lock onto the latest same token at/before it,
  // but never prefer a later stem with weaker typed left-context.
  const earlyRank = rankExactCompletedContextWord(words, match, completedWords, options, labels);
  let liveMatch = match;
  for (let index = match + 1; index <= timedIndex; index += 1) {
    if (isSpeakerLabelWord(words, index, labels) || !words[index] || words[index].norm !== lastWord) {
      continue;
    }
    const rank = rankExactCompletedContextWord(words, index, completedWords, options, labels);
    if (rank.allowed && rank.contextScore >= earlyRank.contextScore) {
      liveMatch = index;
    }
  }
  return liveMatch;
}

function findWeakAfterSpeakerLiveRestartCompletion(words, completedWords, options = {}) {
  if (!isWeakAfterSpeakerRestartContext(completedWords, options)) {
    return "";
  }

  const startIndex = findFirstContentWordIndexForSpeaker(words, options.speakerNames || []);
  if (startIndex < 0 || startIndex >= words.length) {
    return "";
  }

  const labels = speakerLabelKeySet(options.speakerNames);
  if (!Array.isArray(completedWords) || completedWords.length === 0) {
    return completionForWord(words[startIndex], 0, options);
  }

  const typed = String(completedWords[0] || "");
  const live = words[startIndex];
  if (!live || !live.norm) {
    return "";
  }

  if (live.norm === typed) {
    const nextIndex = startIndex + 1;
    if (nextIndex >= words.length || isSpeakerLabelWord(words, nextIndex, labels) || live.subtitleLookbehindBlock) {
      return "";
    }
    if (words[nextIndex].subtitleLookbehindBlock) {
      return "";
    }
    return completionForWord(words[nextIndex], 0, {
      ...options,
      wordText: completionWordTextForTypedBoundary(words[nextIndex], live, options),
    });
  }

  if (live.norm.startsWith(typed)) {
    return completionForWord(words[startIndex], typed.length, options);
  }

  // Typed short token does not belong to the live cue start — stay silent rather
  // than resurrecting the previous cue ("У " → "этих") or a mid-cue timed word.
  return "";
}

function matchingPreviousLineInLiveCue(words, start, typedWord, previousLineWords, labels) {
  const minimumContext = 3;
  if ((previousLineWords?.length ?? 0) < minimumContext) {
    return -1;
  }
  const block = words[start].subtitleBlockIndex;
  let bestIndex = -1;
  let bestScore = minimumContext - 1;
  for (let index = start; index < words.length && words[index].subtitleBlockIndex === block; index += 1) {
    if (words[index].norm !== typedWord || isSpeakerLabelWord(words, index, labels)) {
      continue;
    }
    let contextEnd = index;
    while (contextEnd > 0 && isSpeakerLabelWord(words, contextEnd - 1, labels)) {
      contextEnd -= 1;
    }
    const score = scoreContextBefore(words, contextEnd, previousLineWords, labels);
    if (score > bestScore) {
      bestIndex = index;
      bestScore = score;
    } else if (score === bestScore) {
      bestIndex = -1;
    }
  }
  return bestIndex;
}

function matchingSpeakerCueStart(words, typedWord, options, labels, allowPrefix = false) {
  if (!options.afterSpeakerLabel) {
    return -1;
  }
  const index = findFirstContentWordIndexForSpeaker(words, options.speakerNames);
  if (index < 0) {
    return -1;
  }
  const fromPreviousLine = matchingPreviousLineInLiveCue(words, index, typedWord, options.previousLineWords, labels);
  if (fromPreviousLine >= 0) {
    return fromPreviousLine;
  }
  const first = words[index];
  // Typing the first letters of a fresh reply should keep its live opening
  // word, even when a neighbour scores higher by playback time alone.
  if (allowPrefix && typedWord && first.norm.length > typedWord.length && first.norm.startsWith(typedWord)) {
    return index;
  }
  const next = words[index + 1];
  // At the start of a turn an exact cue-opening word anchors its continuation,
  // even when VLC's estimated position is already on a later repeat in that cue.
  return first.norm === typedWord && next && first.subtitleBlockIndex === next.subtitleBlockIndex ? index : -1;
}

function findNextWordCompletion(words, completedWords, options = {}) {
  const { acceptedWord } = options;
  const labels = speakerLabelKeySet(options.speakerNames);
  const acceptedIndex = acceptedWord && acceptedWord.norm === completedWords.at(-1) ? words.findIndex((word) =>
    word.subtitleBlockIndex === acceptedWord.subtitleBlockIndex && word.subtitleWordIndex === acceptedWord.subtitleWordIndex) : -1;
  const speakerStart = acceptedIndex < 0 && completedWords.length === 1
    ? matchingSpeakerCueStart(words, completedWords[0], options, labels) : -1;
  let match = Math.max(acceptedIndex, speakerStart);
  if (match < 0) {
    match = findBestContextWordIndex(words, completedWords, options);
  }
  if (
    match >= 0 &&
    isWeakAfterSpeakerRestartContext(completedWords, options) &&
    words[match] &&
    words[match].subtitleLookbehindBlock
  ) {
    // Fresh "Модератор: У " must not lock onto the previous cue's "У этих…".
    match = -1;
  }
  if (match < 0) {
    const liveRestart = findWeakAfterSpeakerLiveRestartCompletion(words, completedWords, options);
    if (liveRestart || isWeakAfterSpeakerRestartContext(completedWords, options)) {
      return liveRestart;
    }
    const anchoredSkip = findAnchoredManualSkipNextWordCompletion(words, completedWords, options);
    if (anchoredSkip) {
      return anchoredSkip;
    }
    return canUseTimedNextWordFallback(words, completedWords, options)
      ? findTimedNextWordCompletion(words, completedWords, options)
      : "";
  }

  if (acceptedIndex < 0 && speakerStart < 0) {
    match = preferPlayheadOccurrenceOfLastCompletedWord(words, match, completedWords, options, labels);
  }
  if (match >= words.length - 1) {
    return "";
  }

  let offerIndex = match + 1;
  if (isSpeakerLabelWord(words, offerIndex, labels)) {
    return "";
  }

  // Once the typed word matched inside the current cue, follow its next word.
  // The playhead may be ahead of typing without indicating a skipped word.
  const timedIndex = findTimedContentWordIndex(words, options);
  const pinnedContext = scoreContextBefore(words, match, completedWords.slice(0, -1), labels);
  if (
    acceptedIndex < 0 && speakerStart < 0 && pinnedContext < 1 &&
    timedIndex > offerIndex &&
    words[match].subtitleBlockIndex !== words[timedIndex].subtitleBlockIndex &&
    isTimedSubtitleContentWord(words, timedIndex, labels, options) &&
    subtitleTimingPenalty(words[offerIndex], offerIndex) - subtitleTimingPenalty(words[timedIndex], timedIndex) >= 2
  ) {
    const offerWord = words[offerIndex];
    const lookbehindContinuation = !!(offerWord && offerWord.subtitleLookbehindBlock);
    if (!lookbehindContinuation || isWeakAfterSpeakerRestartContext(completedWords, options)) {
      offerIndex = timedIndex;
    }
  }

  const separatorCompletion = offerIndex === match + 1
    ? remainingDashSeparatorCompletion(words[match].after, options.linePrefix) : "";
  if (separatorCompletion && !options.joinDashWithWord) {
    return separatorCompletion;
  }

  const boundaryWord = offerIndex > 0 ? words[offerIndex - 1] : words[match];
  return separatorCompletion + completionForWord(words[offerIndex], 0, {
    ...options,
    wordText: completionWordTextForTypedBoundary(words[offerIndex], boundaryWord, options),
  });
}

function findPrefixCompletion(words, currentWord, completedWords = [], options = {}) {
  const normalizedCurrent = normalizeWord(currentWord);
  const labels = speakerLabelKeySet(options.speakerNames);
  const speakerStart = completedWords.length === 0 ? matchingSpeakerCueStart(words, normalizedCurrent, options, labels, true) : -1;
  let bestIndex = speakerStart;
  let bestRank = null;

  for (let index = 0; speakerStart < 0 && index < words.length; index += 1) {
    const candidate = words[index];
    if (isSpeakerLabelWord(words, index, labels) || !candidate.norm.startsWith(normalizedCurrent)) {
      continue;
    }

    const rank = rankSubtitleCandidate(words, index, {
      completedWords,
      currentWord: normalizedCurrent,
      strongPrefixLength: options.strongPrefixLength,
      labels,
      speakerNames: options.speakerNames,
      activeSpeakerKey: options.activeSpeakerKey || "",
      afterSpeakerLabel: !!options.afterSpeakerLabel,
      allowWeakBlockStartPrefix: !!options.allowWeakBlockStartPrefix,
      allowWeakInterruptedPrefix: !!options.allowWeakInterruptedPrefix,
      allowPlayheadPrefixRecovery: options.allowPlayheadPrefixRecovery !== false,
    });
    if (!rank.allowed) {
      continue;
    }

    if (!bestRank || compareSubtitleCandidateRanks(rank, bestRank) > 0) {
      bestRank = rank;
      bestIndex = index;
    }
  }

  if (bestIndex < 0) {
    return "";
  }

  const candidate = words[bestIndex];
  if (candidate.norm.length > normalizedCurrent.length) {
    return completionForWord(candidate, currentWord.length, {
      ...options,
      wordText: isSingleQuotedSubtitleTitleWord(candidate)
        ? applyCompletionInitialCasePreference(candidate.text, "upper", { quotedTitle: true })
        : candidate.text,
    });
  }

  if (bestIndex < words.length - 1) {
    return completionAfterExactWord(words, bestIndex, labels, options);
  }

  if (startsWithStandaloneDashSeparator(candidate.after)) {
    return "";
  }

  return candidate.after || "";
}

module.exports = {
  SUBTITLE_STRONG_PREFIX_LENGTH,
  SUBTITLE_SPEAKER_MATCH_BONUS,
  SUBTITLE_CONTEXT_WORD_SCORE,
  SUBTITLE_ASR_NEAR_MATCH_MIN_LENGTH,
  findNextWordCompletion,
  findAnchoredManualSkipNextWordCompletion,
  findPrefixCompletion,
  findBestContextWordIndex,
  rankSubtitleCandidate,
  compareSubtitleCandidateRanks,
  subtitleTimingPenalty,
  isFirstContentWordInSubtitleBlock,
  isInterruptedSubtitleChainRestart,
  previousContentWordInSameSubtitleBlock,
  findTimedContentWordIndex,
  findTimedNextWordCompletion,
  nextTimedContentWordIndex,
  shouldSkipTimedWordAfterManualInput,
  areAsrNearMatchWords,
  scoreContextBefore,
  completionForWord,
  completionPrefixForWord,
  completionAfterExactWord,
  ensureCompletionSpacing,
  startsWithStandaloneDashSeparator,
  remainingDashSeparatorCompletion,
  applyCompletionInitialCasePreference,
  completionWordTextForTypedBoundary,
  subtitleBoundaryCasePreference,
  isSingleQuotedSubtitleTitleWord,
  isKnownCompletionNameWord,
  isKnownCompletionHotstringTitleWord,
  isCasedLetter,
  isLowercaseLetter,
  isUppercaseLetter,
  isHotstringAbbreviation,
  normalizeMinPrefixLength,
  isWeakAfterSpeakerRestartContext,
};
