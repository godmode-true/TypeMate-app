const { getCurrentWordPrefix } = require("./subtitle-autocomplete");
const {
  findExactHotstringSuggestionForWord,
  normalizeHotstringQuotedReplacement,
  resolveHotstringExpansionReplacement,
} = require("./hotstring-expansion");

const DOUBLE_SPACE_COMMA_SPACE = " ";

function textDocumentKey(document) {
  if (!document || !document.uri || typeof document.uri.toString !== "function") {
    return "";
  }
  return document.uri.toString();
}

function createDoubleSpaceCommaPlan(
  document,
  change,
  previousCandidate = null,
  now = Date.now(),
  timeoutMs = 650,
  options = {},
) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  if (!isDoubleSpaceCommaSpaceInsert(change)) {
    if (shouldKeepDoubleSpaceCommaCandidate(document, change, previousCandidate, now, timeoutMs)) {
      return { kind: "keep" };
    }
    return null;
  }
  const hotstringSuggestions = doubleSpaceCommaHotstringSuggestions(options);
  const syntheticTrailingSpace = doubleSpaceCommaSyntheticTrailingSpace(options);
  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  const endCharacter = start.character + 1;
  if (endCharacter > lineText.length) {
    return null;
  }
  const linePrefix = lineText.slice(0, endCharacter);
  const exactReplacementRange = doubleSpaceCommaExactSpaceRange(linePrefix, 2);
  const replacementRange = doubleSpaceCommaSpaceRange(linePrefix, 2);
  // A synthetic separator (invented by a correction) must not participate in
  // double-space comma: leave the user's Space in the buffer and drop the marker.
  if (
    (exactReplacementRange &&
      isSyntheticTrailingSpaceInRange(document, start.line, exactReplacementRange, syntheticTrailingSpace)) ||
    (replacementRange &&
      isMatchingDoubleSpaceCommaCandidate(document, start, previousCandidate, now, timeoutMs) &&
      isSyntheticTrailingSpaceInRange(document, start.line, replacementRange, syntheticTrailingSpace))
  ) {
    return { kind: "clear-synthetic" };
  }
  const expandedHotstringPlan = createExpandedDoubleSpaceCommaHotstringPlan(
    document,
    linePrefix,
    exactReplacementRange,
    start.line,
    endCharacter,
    previousCandidate,
    now,
    timeoutMs,
  );
  if (expandedHotstringPlan) {
    return expandedHotstringPlan;
  }
  // Exact "abbr  ": expand + comma even when the first space was consumed by
  // hotstring expansion (no arm) or the armed candidate points at post-expansion
  // coordinates while the document still shows the abbreviation (race).
  if (exactReplacementRange) {
    const exactHotstringPlan = createDoubleSpaceCommaHotstringPlan(
      linePrefix,
      exactReplacementRange,
      start.line,
      endCharacter,
      hotstringSuggestions,
    );
    if (exactHotstringPlan && shouldApplyExactDoubleSpaceCommaHotstringPlan(document, start, previousCandidate, now, timeoutMs)) {
      return exactHotstringPlan;
    }
  }
  if (isMatchingDoubleSpaceCommaCandidate(document, start, previousCandidate, now, timeoutMs) && replacementRange) {
    if (!isDoubleSpaceCommaCandidateContextMatch(previousCandidate, linePrefix, replacementRange)) {
      return null;
    }
    const hotstringPlan = createDoubleSpaceCommaHotstringPlan(
      linePrefix,
      replacementRange,
      start.line,
      endCharacter,
      hotstringSuggestions,
    );
    if (hotstringPlan) {
      return hotstringPlan;
    }
    const contextBeforeSpaces = linePrefix.slice(0, replacementRange.startCharacter);
    const replacement = doubleSpaceCommaReplacementForContext(contextBeforeSpaces);
    return {
      kind: "replace",
      start: {
        line: start.line,
        character: replacementRange.startCharacter,
      },
      end: {
        line: start.line,
        character: endCharacter,
      },
      replacement,
      cursor: {
        line: start.line,
        character: replacementRange.startCharacter + replacement.length,
      },
    };
  }
  if (isSameDoubleSpaceCommaCandidateInsertion(document, start, previousCandidate)) {
    return null;
  }
  // No live arm (first Space dropped while another correction was busy, etc.):
  // still turn an exact "word  " into ", " on this second Space insert.
  if (!previousCandidate && exactReplacementRange) {
    const contextBeforeSpaces = linePrefix.slice(0, exactReplacementRange.startCharacter);
    if (
      endsWithDoubleSpaceCommaContext(contextBeforeSpaces) &&
      !isBlockedDoubleSpaceCommaContext(contextBeforeSpaces)
    ) {
      const replacement = doubleSpaceCommaReplacementForContext(contextBeforeSpaces);
      return {
        kind: "replace",
        start: {
          line: start.line,
          character: exactReplacementRange.startCharacter,
        },
        end: {
          line: start.line,
          character: endCharacter,
        },
        replacement,
        cursor: {
          line: start.line,
          character: exactReplacementRange.startCharacter + replacement.length,
        },
      };
    }
  }
  const armRange = doubleSpaceCommaSpaceRange(linePrefix, 1);
  if (!armRange) {
    return null;
  }
  const hotstringCandidate = createDoubleSpaceCommaHotstringCandidate(linePrefix, armRange, hotstringSuggestions);
  return {
    kind: "arm",
    candidate: {
      documentKey: textDocumentKey(document),
      line: start.line,
      character: endCharacter,
      tick: now,
      spaceStartCharacter: armRange.startCharacter,
      contextBeforeSpace: linePrefix.slice(0, armRange.startCharacter),
      ...(hotstringCandidate || {}),
    },
  };
}

function doubleSpaceCommaHotstringSuggestions(options) {
  if (options instanceof Map) {
    return options;
  }
  return options && options.hotstringSuggestions instanceof Map ? options.hotstringSuggestions : null;
}

function doubleSpaceCommaSyntheticTrailingSpace(options) {
  if (!options || options instanceof Map) {
    return null;
  }
  return options.syntheticTrailingSpace || null;
}

function createSyntheticTrailingSpaceMarker(document, line, startCharacter, endCharacter, now = Date.now()) {
  if (!document || !Number.isInteger(line) || !Number.isInteger(startCharacter) || !Number.isInteger(endCharacter)) {
    return null;
  }
  if (endCharacter <= startCharacter) {
    return null;
  }
  return {
    documentKey: textDocumentKey(document),
    line,
    startCharacter,
    endCharacter,
    tick: now,
  };
}

function isSyntheticTrailingSpaceInRange(document, line, spaceRange, syntheticTrailingSpace) {
  if (!document || !spaceRange || !syntheticTrailingSpace) {
    return false;
  }
  return (
    syntheticTrailingSpace.documentKey === textDocumentKey(document) &&
    syntheticTrailingSpace.line === line &&
    syntheticTrailingSpace.startCharacter === spaceRange.startCharacter &&
    syntheticTrailingSpace.endCharacter > spaceRange.startCharacter &&
    syntheticTrailingSpace.endCharacter <= spaceRange.endCharacter
  );
}

function createSyntheticTrailingSpaceCollapsePlan(line, spaceRange, endCharacter) {
  // Kept for tests/callers; prefer kind "clear-synthetic" so the typed Space stays.
  return {
    kind: "clear-synthetic",
    start: {
      line,
      character: spaceRange.startCharacter,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement: DOUBLE_SPACE_COMMA_SPACE,
    cursor: {
      line,
      character: spaceRange.startCharacter + 1,
    },
    clearSyntheticTrailingSpace: true,
  };
}

function isDoubleSpaceCommaSpaceInsert(change) {
  return (
    String(change && change.text) === DOUBLE_SPACE_COMMA_SPACE &&
    (typeof change.rangeLength !== "number" || change.rangeLength === 0)
  );
}

function shouldKeepDoubleSpaceCommaCandidate(document, change, candidate, now, timeoutMs) {
  const start = change && change.range && change.range.start;
  return (
    !!candidate &&
    !!candidate.hotstringReplacement &&
    !!start &&
    candidate.documentKey === textDocumentKey(document) &&
    candidate.line === start.line &&
    isWithinDoubleSpaceCommaTimeout(candidate, now, timeoutMs)
  );
}

function createDoubleSpaceCommaHotstringCandidate(linePrefix, spaceRange, suggestions) {
  const match = findDoubleSpaceCommaHotstringBeforeSpaces(linePrefix, spaceRange, suggestions);
  if (!match) {
    return null;
  }
  const replacement = resolveDoubleSpaceCommaHotstringReplacement(linePrefix, match);
  if (!replacement) {
    return null;
  }
  return {
    hotstringStartCharacter: match.startCharacter,
    hotstringTyped: match.typed,
    hotstringReplacement: replacement,
  };
}

function createDoubleSpaceCommaHotstringPlan(linePrefix, spaceRange, line, endCharacter, suggestions) {
  const match = findDoubleSpaceCommaHotstringBeforeSpaces(linePrefix, spaceRange, suggestions);
  if (!match) {
    return null;
  }
  const replacement = doubleSpaceCommaExpandedText(resolveDoubleSpaceCommaHotstringReplacement(linePrefix, match));
  if (!replacement) {
    return null;
  }
  return {
    kind: "replace",
    start: {
      line,
      character: match.startCharacter,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line,
      character: match.startCharacter + replacement.length,
    },
  };
}

function resolveDoubleSpaceCommaHotstringReplacement(linePrefix, match) {
  if (!match || !match.suggestion) {
    return "";
  }
  return resolveHotstringExpansionReplacement(match.suggestion, {
    capitalizationCorrectionOptions: { sentenceStarts: false },
    prefixBeforeAbbr: String(linePrefix || "").slice(0, match.startCharacter),
    typed: match.typed,
  });
}

function createExpandedDoubleSpaceCommaHotstringPlan(
  document,
  linePrefix,
  spaceRange,
  line,
  endCharacter,
  candidate,
  now,
  timeoutMs,
) {
  if (
    !candidate ||
    !candidate.hotstringReplacement ||
    !spaceRange ||
    candidate.documentKey !== textDocumentKey(document) ||
    candidate.line !== line ||
    !isWithinDoubleSpaceCommaTimeout(candidate, now, timeoutMs)
  ) {
    return null;
  }
  const expandedText = String(candidate.hotstringReplacement || "").trimEnd();
  const beforeSpaces = String(linePrefix || "").slice(0, spaceRange.startCharacter);
  if (!expandedText || !beforeSpaces.endsWith(expandedText)) {
    return null;
  }
  if (!isLegacyHotstringCommaCandidate(candidate)) {
    if (candidate.character !== endCharacter - 1) {
      return null;
    }
    if (!isDoubleSpaceCommaCandidateContextMatch(candidate, linePrefix, spaceRange)) {
      return null;
    }
  }
  const replacement = doubleSpaceCommaSuffixForText(expandedText);
  return {
    kind: "replace",
    start: {
      line,
      character: spaceRange.startCharacter,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line,
      character: spaceRange.startCharacter + replacement.length,
    },
  };
}

function findDoubleSpaceCommaHotstringBeforeSpaces(linePrefix, spaceRange, suggestions) {
  if (!spaceRange || !suggestions) {
    return null;
  }
  const beforeSpaces = String(linePrefix || "").slice(0, spaceRange.startCharacter);
  const typed = getCurrentWordPrefix(beforeSpaces);
  if (!typed) {
    return null;
  }
  const suggestion = findExactHotstringSuggestionForWord(typed, suggestions);
  if (!suggestion || !suggestion.replacement) {
    return null;
  }
  return {
    startCharacter: spaceRange.startCharacter - typed.length,
    typed,
    suggestion,
  };
}

function doubleSpaceCommaExpandedText(value) {
  const text = normalizeHotstringQuotedReplacement(String(value || "").trimEnd());
  return text ? `${text}${doubleSpaceCommaSuffixForText(text)}` : "";
}

function doubleSpaceCommaReplacementForContext() {
  return ", ";
}

function doubleSpaceCommaSuffixForText(value) {
  const text = String(value || "").trimEnd();
  return /[,.!?;:…](?:[)"\]\}»”’]+)?$/u.test(text) ? " " : ", ";
}

function isMatchingDoubleSpaceCommaCandidate(document, start, candidate, now, timeoutMs) {
  return (
    isSameDoubleSpaceCommaCandidateInsertion(document, start, candidate) &&
    isWithinDoubleSpaceCommaTimeout(candidate, now, timeoutMs)
  );
}

function isSameDoubleSpaceCommaCandidateInsertion(document, start, candidate) {
  return (
    !!candidate &&
    candidate.documentKey === textDocumentKey(document) &&
    candidate.line === start.line &&
    candidate.character === start.character
  );
}

function doubleSpaceCommaSpaceRange(linePrefix, minSpaces) {
  const range = doubleSpaceCommaTrailingSpaceRunRange(linePrefix, minSpaces);
  if (!range) {
    return null;
  }
  if (
    !endsWithDoubleSpaceCommaContext(range.contextBeforeSpaces) ||
    isBlockedDoubleSpaceCommaContext(range.contextBeforeSpaces)
  ) {
    return null;
  }
  return range;
}

function doubleSpaceCommaTrailingSpaceRunRange(linePrefix, minSpaces) {
  const prefix = String(linePrefix || "");
  const spaceCount = Math.max(1, Number(minSpaces) || 1);
  const match = prefix.match(/ +$/u);
  if (!match || match[0].length < spaceCount) {
    return null;
  }
  const startCharacter = prefix.length - match[0].length;
  const contextBeforeSpaces = prefix.slice(0, startCharacter);
  return {
    startCharacter,
    endCharacter: prefix.length,
    spaceCount: match[0].length,
    contextBeforeSpaces,
  };
}

function doubleSpaceCommaExactSpaceRange(linePrefix, minSpaces) {
  const prefix = String(linePrefix || "");
  const spaceCount = Math.max(1, Number(minSpaces) || 1);
  const expectedSpaces = DOUBLE_SPACE_COMMA_SPACE.repeat(spaceCount);
  if (!prefix.endsWith(expectedSpaces)) {
    return null;
  }
  const startCharacter = prefix.length - spaceCount;
  if (startCharacter > 0 && /\s/u.test(prefix[startCharacter - 1])) {
    return null;
  }
  const contextBeforeSpaces = prefix.slice(0, startCharacter);
  return {
    startCharacter,
    endCharacter: prefix.length,
    spaceCount,
    contextBeforeSpaces,
  };
}

function endsWithDoubleSpaceCommaContext(value) {
  return /(?:[\p{L}\p{N}](?:[)"\]\}»”’„]+)?|\p{N}[ \u00a0\u202f]*%(?:[)"\]\}»”’„]+)?|[.!?…](?:[)"\]\}»”’„]+)+)$/u.test(
    String(value || ""),
  );
}

function isWithinDoubleSpaceCommaTimeout(candidate, now, timeoutMs) {
  const elapsed = Number(now) - Number(candidate && candidate.tick);
  return Number.isFinite(elapsed) && elapsed >= 0 && elapsed <= Number(timeoutMs);
}

function isDoubleSpaceCommaCandidateContextMatch(candidate, linePrefix, spaceRange) {
  if (!candidate || !spaceRange) {
    return false;
  }
  if (
    typeof candidate.spaceStartCharacter === "number" &&
    candidate.spaceStartCharacter !== spaceRange.startCharacter
  ) {
    return false;
  }
  if (typeof candidate.contextBeforeSpace !== "string") {
    return true;
  }
  return String(linePrefix || "").slice(0, spaceRange.startCharacter) === candidate.contextBeforeSpace;
}

function shouldApplyExactDoubleSpaceCommaHotstringPlan(document, start, previousCandidate, now, timeoutMs) {
  if (!previousCandidate) {
    return true;
  }
  if (previousCandidate.documentKey !== textDocumentKey(document) || previousCandidate.line !== start.line) {
    return false;
  }
  if (!isWithinDoubleSpaceCommaTimeout(previousCandidate, now, timeoutMs)) {
    return false;
  }
  return true;
}

function isLegacyHotstringCommaCandidate(candidate) {
  return Boolean(candidate && candidate.hotstringReplacement && candidate.hotstringTyped);
}

function trailingNonWhitespaceToken(value) {
  const match = String(value || "")
    .trimEnd()
    .match(/\S+$/u);
  return match ? match[0] : "";
}

function stripTokenEdgePunctuation(value) {
  return String(value || "").replace(/^[("'[{«“„]+|[)"'\]}»”’„]+$/gu, "");
}

function isBlockedDoubleSpaceCommaContext(value) {
  const raw = trailingNonWhitespaceToken(value);
  // "(01:33:01)" / "слово)" — the closer means the marker is finished; double-space
  // must insert ", ". Bare video timecodes and links stay protected.
  if (/[)"\]\}»”’]$/u.test(raw)) {
    return false;
  }
  const token = stripTokenEdgePunctuation(raw);
  return isTimecodeLikeToken(token) || isUrlLikeToken(token) || isEmailLikeToken(token);
}

function isTimecodeLikeToken(value) {
  return /^\d{1,2}:\d{2}:\d{2}(?:[.,]\d{1,3})?$/u.test(String(value || ""));
}

function isUrlLikeToken(value) {
  const token = String(value || "");
  if (/^\d+\.\d+$/u.test(token)) {
    return false;
  }
  return (
    /^(?:https?:\/\/|www\.)\S+$/iu.test(token) ||
    /^[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+(?:\/\S*)?$/u.test(token)
  );
}

function isEmailLikeToken(value) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/u.test(String(value || ""));
}

function shouldConsumeTypingChangeForDoubleSpaceCommaPlan(plan) {
  return Boolean(plan && plan.kind === "replace");
}

function createDoubleSpaceCommaCandidateAfterHotstringExpansion(document, plan, now = Date.now()) {
  if (!document || !plan || !plan.typed || !plan.cursor) {
    return null;
  }
  if (!String(plan.expectedOriginal || "").endsWith(" ")) {
    return null;
  }
  const hotstringReplacement = normalizeHotstringQuotedReplacement(String(plan.replacement || "").trimEnd());
  if (!hotstringReplacement) {
    return null;
  }
  const spaceStartCharacter = Math.max(0, plan.cursor.character - 1);
  const contextBeforeSpace = String(document.lineAt(plan.cursor.line).text || "").slice(0, spaceStartCharacter);
  return {
    documentKey: textDocumentKey(document),
    line: plan.cursor.line,
    character: plan.cursor.character,
    tick: now,
    spaceStartCharacter,
    contextBeforeSpace,
    hotstringTyped: plan.typed,
    hotstringReplacement,
  };
}

module.exports = {
  createDoubleSpaceCommaPlan,
  doubleSpaceCommaHotstringSuggestions,
  doubleSpaceCommaSyntheticTrailingSpace,
  createSyntheticTrailingSpaceMarker,
  isSyntheticTrailingSpaceInRange,
  createSyntheticTrailingSpaceCollapsePlan,
  isDoubleSpaceCommaSpaceInsert,
  shouldKeepDoubleSpaceCommaCandidate,
  createDoubleSpaceCommaHotstringCandidate,
  createDoubleSpaceCommaHotstringPlan,
  resolveDoubleSpaceCommaHotstringReplacement,
  createExpandedDoubleSpaceCommaHotstringPlan,
  findDoubleSpaceCommaHotstringBeforeSpaces,
  doubleSpaceCommaExpandedText,
  doubleSpaceCommaReplacementForContext,
  doubleSpaceCommaSuffixForText,
  isMatchingDoubleSpaceCommaCandidate,
  isSameDoubleSpaceCommaCandidateInsertion,
  doubleSpaceCommaSpaceRange,
  doubleSpaceCommaTrailingSpaceRunRange,
  doubleSpaceCommaExactSpaceRange,
  endsWithDoubleSpaceCommaContext,
  isWithinDoubleSpaceCommaTimeout,
  isDoubleSpaceCommaCandidateContextMatch,
  shouldApplyExactDoubleSpaceCommaHotstringPlan,
  isLegacyHotstringCommaCandidate,
  trailingNonWhitespaceToken,
  stripTokenEdgePunctuation,
  isBlockedDoubleSpaceCommaContext,
  isTimecodeLikeToken,
  isUrlLikeToken,
  isEmailLikeToken,
  shouldConsumeTypingChangeForDoubleSpaceCommaPlan,
  createDoubleSpaceCommaCandidateAfterHotstringExpansion,
  textDocumentKey,
};
