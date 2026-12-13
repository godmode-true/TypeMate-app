const { findSubtitleBlockIndex } = require("./srt-parse");

const SUBTITLE_MAX_CONTEXT_WORDS = 64;
const SUBTITLE_MAX_LOOKAHEAD_SECONDS = 18;
const SUBTITLE_PARAGRAPH_GAP_SECONDS = 2;
const SUBTITLE_CONTEXT_LOOKBEHIND_WORDS = 12;

function getFirstSubtitleBlockWords(words) {
  if (!Array.isArray(words) || words.length === 0) {
    return [];
  }

  const first = words[0];
  const firstBlockIndex = Number(first && first.subtitleBlockIndex);
  const firstRelativeBlockIndex = Number(first && first.subtitleRelativeBlockIndex);
  if (!Number.isFinite(firstBlockIndex) && !Number.isFinite(firstRelativeBlockIndex)) {
    return words;
  }

  return words.filter((word) => {
    if (Number.isFinite(firstBlockIndex)) {
      return Number(word && word.subtitleBlockIndex) === firstBlockIndex;
    }

    return Number(word && word.subtitleRelativeBlockIndex) === firstRelativeBlockIndex;
  });
}

function subtitleIntervalForWords(currentTime, words) {
  const blockWords = getFirstSubtitleBlockWords(words);
  if (blockWords.length === 0) {
    return Number.isFinite(Number(currentTime)) ? { start: Number(currentTime), end: Number(currentTime) + 0.8 } : null;
  }

  const start = Number(blockWords[0] && blockWords[0].subtitleBlockStart);
  const end = Number(blockWords[0] && blockWords[0].subtitleBlockEnd);
  if (Number.isFinite(start) && Number.isFinite(end) && end > start) {
    return { start, end };
  }

  return Number.isFinite(Number(currentTime)) ? { start: Number(currentTime), end: Number(currentTime) + 0.8 } : null;
}

function dominantSpeakerIdForWords(segments, currentTime, words) {
  const interval = subtitleIntervalForWords(currentTime, words);
  if (!interval) {
    return "";
  }

  const scores = new Map();
  for (const segment of segments) {
    const overlap = Math.min(interval.end, segment.end) - Math.max(interval.start, segment.start);
    if (overlap <= 0) {
      continue;
    }

    scores.set(segment.speakerId, (scores.get(segment.speakerId) || 0) + overlap);
  }

  let bestSpeakerId = "";
  let bestScore = 0;
  let totalScore = 0;
  for (const [speakerId, score] of scores.entries()) {
    totalScore += score;
    if (score > bestScore) {
      bestScore = score;
      bestSpeakerId = speakerId;
    }
  }

  const duration = Math.max(0.1, interval.end - interval.start);
  if (!bestSpeakerId || bestScore < 0.35 || bestScore / duration < 0.25 || bestScore / totalScore < 0.6) {
    return "";
  }

  return bestSpeakerId;
}

function estimateCurrentBlockWordIndex(block, currentTime) {
  const duration = block.end - block.start;
  const wordCount = block.words.length;
  if (duration <= 0 || wordCount <= 1 || currentTime <= block.start) {
    return 0;
  }

  const progress = Math.max(0, Math.min(0.999, (currentTime - block.start) / duration));
  return Math.max(0, Math.min(wordCount - 1, Math.floor(progress * wordCount)));
}

function addSpaceBeforeSubtitleBlock(words) {
  if (words.length === 0) {
    return;
  }

  const last = words[words.length - 1];
  if (!/\s$/u.test(last.after || "")) {
    words[words.length - 1] = { ...last, after: `${last.after || ""} ` };
  }
}

function endsSentenceAfterWord(word) {
  return /[.!?…]+(?:["')\]}»“”]*)\s*$/u.test(String((word && word.after) || ""));
}

function subtitleWordBlockIndex(word) {
  const blockIndex = Number(word && word.subtitleBlockIndex);
  if (Number.isFinite(blockIndex)) {
    return blockIndex;
  }

  const relativeBlockIndex = Number(word && word.subtitleRelativeBlockIndex);
  return Number.isFinite(relativeBlockIndex) ? relativeBlockIndex : NaN;
}

function isUnfinishedSubtitleBlockContinuation(word, previousWord) {
  const currentBlock = subtitleWordBlockIndex(word);
  const previousBlock = subtitleWordBlockIndex(previousWord);
  return (
    Number.isFinite(currentBlock) &&
    Number.isFinite(previousBlock) &&
    currentBlock !== previousBlock &&
    !endsSentenceAfterWord(previousWord)
  );
}

function subtitleBlockWordsForContext(block, blockIndex, relativeBlockIndex, currentTime, options = {}) {
  if (!block || !Array.isArray(block.words) || block.words.length === 0) {
    return [];
  }

  const wordStart = Math.max(
    0,
    Math.min(block.words.length, Number.isFinite(Number(options.wordStart)) ? Number(options.wordStart) : 0),
  );
  const estimatedWordIndex = estimateCurrentBlockWordIndex(block, currentTime);
  return block.words.slice(wordStart).map((word, offset) => ({
    ...word,
    subtitleBlockIndex: blockIndex,
    subtitleRelativeBlockIndex: relativeBlockIndex,
    subtitleBlockStart: block.start,
    subtitleBlockEnd: block.end,
    subtitleWordIndex: wordStart + offset,
    subtitleEstimatedWordIndex: estimatedWordIndex,
    subtitleLookbehindBlock: !!options.lookbehindBlock,
  }));
}

// The index selects the first cue ending after the playhead, even minutes ahead.
// Keep the existing short lead-in, but never start a chain across a long break.
function isSubtitleGap(blocks, blockIndex, currentTime) {
  if (!blocks?.length || !Number.isFinite(currentTime) || currentTime < 0) {
    return false;
  }
  return blockIndex < 0
    ? currentTime - blocks[blocks.length - 1].end > SUBTITLE_PARAGRAPH_GAP_SECONDS
    : blocks[blockIndex].start - currentTime > SUBTITLE_PARAGRAPH_GAP_SECONDS;
}

function getSubtitleWordsNearTime(blocks, currentTime) {
  const blockIndex = findSubtitleBlockIndex(blocks, currentTime);
  if (blockIndex < 0 || isSubtitleGap(blocks, blockIndex, currentTime)) {
    return [];
  }

  const words = [];
  let previousEnd = null;

  for (let index = blockIndex; index < blocks.length; index += 1) {
    const block = blocks[index];
    if (!block || block.end <= currentTime || block.start > currentTime + SUBTITLE_MAX_LOOKAHEAD_SECONDS) {
      break;
    }

    if (words.length > 0 && previousEnd !== null && block.start - previousEnd > SUBTITLE_PARAGRAPH_GAP_SECONDS) {
      break;
    }

    const estimatedWordIndex = block.start < currentTime ? estimateCurrentBlockWordIndex(block, currentTime) : 0;
    const blockWords = block.words.map((word, wordIndex) => ({
      ...word,
      subtitleBlockIndex: index,
      subtitleRelativeBlockIndex: index - blockIndex,
      subtitleBlockStart: block.start,
      subtitleBlockEnd: block.end,
      subtitleWordIndex: wordIndex,
      subtitleEstimatedWordIndex: estimatedWordIndex,
    }));
    if (blockWords.length === 0) {
      previousEnd = block.end;
      continue;
    }

    addSpaceBeforeSubtitleBlock(words);

    for (const word of blockWords) {
      words.push(word);
      if (words.length >= SUBTITLE_MAX_CONTEXT_WORDS) {
        return words;
      }
    }

    previousEnd = block.end;
    if (endsSentenceAfterWord(words[words.length - 1])) {
      return words;
    }
  }

  return words;
}

function shouldIncludeAdjacentSubtitleBlock(previousBlock, nextBlock) {
  return (
    !!previousBlock &&
    !!nextBlock &&
    nextBlock.start - previousBlock.end <= SUBTITLE_PARAGRAPH_GAP_SECONDS
  );
}

function getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, currentTime) {
  const blockIndex = findSubtitleBlockIndex(blocks, currentTime);
  if (blockIndex < 0 || isSubtitleGap(blocks, blockIndex, currentTime)) {
    return [];
  }

  const blockIndices = [];
  const currentBlock = blocks[blockIndex];

  if (blockIndex > 0) {
    const previousBlock = blocks[blockIndex - 1];
    if (shouldIncludeAdjacentSubtitleBlock(previousBlock, currentBlock)) {
      blockIndices.push(blockIndex - 1);
    }
  }

  blockIndices.push(blockIndex);

  if (blockIndex + 1 < blocks.length) {
    const nextBlock = blocks[blockIndex + 1];
    if (shouldIncludeAdjacentSubtitleBlock(currentBlock, nextBlock)) {
      blockIndices.push(blockIndex + 1);
    }
  }

  const words = [];
  for (const index of blockIndices) {
    const block = blocks[index];
    if (!block || !Array.isArray(block.words) || block.words.length === 0) {
      continue;
    }

    const relativeBlockIndex = index - blockIndex;
    const timeForBlock =
      index === blockIndex
        ? currentTime
        : index < blockIndex
          ? Math.max(block.start, block.end - 0.001)
          : block.start;
    const blockWords = subtitleBlockWordsForContext(block, index, relativeBlockIndex, timeForBlock, {
      lookbehindBlock: index < blockIndex,
    });
    if (blockWords.length === 0) {
      continue;
    }

    addSpaceBeforeSubtitleBlock(words);
    for (const word of blockWords) {
      words.push(word);
      if (words.length >= SUBTITLE_MAX_CONTEXT_WORDS) {
        return words;
      }
    }
  }

  return words;
}

// A two- or three-word tail can hide the beginning of the phrase just typed.
// Only borrow enough history to identify that phrase. Never displace live words.
function pausedPhraseContext(blocks, currentTime, words, typed) {
  if (!Array.isArray(blocks) || !Number.isFinite(currentTime) || words.length >= SUBTITLE_MAX_CONTEXT_WORDS ||
      typed.length < 2 || words[0]?.subtitleRelativeBlockIndex !== -1) {
    return words;
  }
  const index = words[0].subtitleBlockIndex;
  const earlier = blocks[index - 1];
  const previous = blocks[index];
  const current = blocks[index + 1];
  if (!earlier?.words?.length || !previous?.words?.length || !current || previous.words.length > 3 ||
      currentTime - current.start > 2 || currentTime - earlier.end > 6 ||
      previous.start - earlier.end > 0.15 || current.start - previous.end > 0.15 ||
      endsSentenceAfterWord(earlier.words.at(-1))) {
    return words;
  }
  const limit = Math.min(3, SUBTITLE_MAX_CONTEXT_WORDS - words.length);
  let start = earlier.words.length - 1;
  while (start > 0 && earlier.words.length - start < limit && !endsSentenceAfterWord(earlier.words[start - 1])) {
    start--;
  }
  const tail = earlier.words.slice(start);
  const phrase = tail.concat(previous.words);
  // A suffix match in the existing context alone must not bring back an older turn.
  const matches = tail.some((_, i) => {
    for (let n = 2; n <= typed.length && i + n <= phrase.length; n++) {
      if (phrase.slice(i, i + n).every((word, j) => word.norm === typed[typed.length - n + j])) return true;
    }
    return false;
  });
  if (!matches) return words;
  const extra = subtitleBlockWordsForContext(earlier, index - 1, -2, earlier.end - 0.001, {
    lookbehindBlock: true, wordStart: start,
  });
  addSpaceBeforeSubtitleBlock(extra);
  return extra.concat(words);
}

function appendFollowingSubtitleBlocksForChain(blocks, currentTime, words) {
  if (!Array.isArray(blocks) || !Array.isArray(words) || words.length === 0) {
    return Array.isArray(words) ? words : [];
  }

  const output = words.slice(0, SUBTITLE_MAX_CONTEXT_WORDS);
  if (output.length === SUBTITLE_MAX_CONTEXT_WORDS) {
    return output;
  }

  const lastWord = output[output.length - 1];
  const lastBlockIndex = subtitleWordBlockIndex(lastWord);
  if (!Number.isFinite(lastBlockIndex) || lastBlockIndex < 0 || lastBlockIndex >= blocks.length - 1) {
    return output;
  }

  let previousEnd = Number(blocks[lastBlockIndex] && blocks[lastBlockIndex].end);
  let relativeBlockIndex = output.reduce((maxValue, word) => {
    const value = Number(word && word.subtitleRelativeBlockIndex);
    return Number.isFinite(value) ? Math.max(maxValue, value) : maxValue;
  }, Number.NEGATIVE_INFINITY);
  if (!Number.isFinite(relativeBlockIndex)) {
    relativeBlockIndex = 0;
  }

  for (let index = lastBlockIndex + 1; index < blocks.length; index += 1) {
    const block = blocks[index];
    if (!block || !Array.isArray(block.words) || block.words.length === 0) {
      continue;
    }

    if (block.start > currentTime + SUBTITLE_MAX_LOOKAHEAD_SECONDS) {
      break;
    }

    if (Number.isFinite(previousEnd) && block.start - previousEnd > SUBTITLE_PARAGRAPH_GAP_SECONDS) {
      break;
    }

    relativeBlockIndex += 1;
    const blockWords = subtitleBlockWordsForContext(block, index, relativeBlockIndex, block.start);
    if (blockWords.length === 0) {
      previousEnd = block.end;
      continue;
    }

    addSpaceBeforeSubtitleBlock(output);
    for (const word of blockWords) {
      output.push(word);
      if (output.length >= SUBTITLE_MAX_CONTEXT_WORDS) {
        return output;
      }
    }

    previousEnd = block.end;
  }

  return output;
}

function getSubtitleWordsAtAcceptedWord(blocks, anchor) {
  if (!Array.isArray(blocks) || !anchor) {
    return [];
  }
  const { subtitleBlockIndex, subtitleWordIndex, norm } = anchor;
  const block = blocks[subtitleBlockIndex];
  if (!norm || block?.words?.[subtitleWordIndex]?.norm !== norm) {
    return [];
  }
  const words = subtitleBlockWordsForContext(block, subtitleBlockIndex, 0, block.start, {
    wordStart: Math.max(0, subtitleWordIndex - SUBTITLE_CONTEXT_LOOKBEHIND_WORDS),
  });
  return appendFollowingSubtitleBlocksForChain(blocks, block.start, words);
}

function findUniqueAcceptedSubtitleWord(words, completedWords) {
  const tail = completedWords.slice(-4);
  if (tail.length < 2) {
    return null;
  }
  let match = null;
  for (let index = tail.length - 1; index < words.length; index += 1) {
    if (!tail.every((norm, offset) => words[index - tail.length + 1 + offset].norm === norm)) {
      continue;
    }
    if (match) {
      return null;
    }
    match = words[index];
  }
  return match;
}

function getSubtitleWordsNearTimeWithPreviousContext(blocks, currentTime) {
  const blockIndex = findSubtitleBlockIndex(blocks, currentTime);
  const words = getSubtitleWordsNearTime(blocks, currentTime);
  if (blockIndex <= 0 || words.length === 0) {
    return appendFollowingSubtitleBlocksForChain(blocks, currentTime, words);
  }

  const previousBlock = blocks[blockIndex - 1];
  const currentBlock = blocks[blockIndex];
  if (!previousBlock || !currentBlock || currentBlock.start - previousBlock.end > SUBTITLE_PARAGRAPH_GAP_SECONDS) {
    return appendFollowingSubtitleBlocksForChain(blocks, currentTime, words);
  }

  const previousWords = subtitleBlockWordsForContext(
    previousBlock,
    blockIndex - 1,
    0,
    Math.max(previousBlock.start, previousBlock.end - 0.001),
    {
      lookbehindBlock: true,
      wordStart: Math.max(0, previousBlock.words.length - SUBTITLE_CONTEXT_LOOKBEHIND_WORDS),
    },
  );
  if (previousWords.length === 0) {
    return words;
  }

  const chainWords = previousWords.slice();
  addSpaceBeforeSubtitleBlock(chainWords);

  for (const word of words) {
    chainWords.push({
      ...word,
      subtitleRelativeBlockIndex: Math.max(1, Number(word.subtitleBlockIndex) - blockIndex + 1),
    });
    if (chainWords.length >= SUBTITLE_MAX_CONTEXT_WORDS) {
      return chainWords;
    }
  }

  return appendFollowingSubtitleBlocksForChain(blocks, currentTime, chainWords);
}

module.exports = {
  SUBTITLE_MAX_CONTEXT_WORDS,
  SUBTITLE_MAX_LOOKAHEAD_SECONDS,
  SUBTITLE_PARAGRAPH_GAP_SECONDS,
  SUBTITLE_CONTEXT_LOOKBEHIND_WORDS,
  isSubtitleGap,
  getSubtitleWordsNearTime,
  getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
  getSubtitleWordsNearTimeWithPreviousContext,
  getSubtitleWordsAtAcceptedWord,
  findUniqueAcceptedSubtitleWord,
  pausedPhraseContext,
  appendFollowingSubtitleBlocksForChain,
  shouldIncludeAdjacentSubtitleBlock,
  dominantSpeakerIdForWords,
  subtitleIntervalForWords,
  subtitleBlockWordsForContext,
  estimateCurrentBlockWordIndex,
  addSpaceBeforeSubtitleBlock,
  endsSentenceAfterWord,
  isUnfinishedSubtitleBlockContinuation,
  subtitleWordBlockIndex,
  getFirstSubtitleBlockWords,
};
