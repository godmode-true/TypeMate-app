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
  if (lineText[start.character] !== DOUBLE_SPACE_COMMA_SPACE) return null;

  const linePrefix = lineText.slice(0, endCharacter);
  const range = doubleSpaceCommaTrailingSpaceRunRange(linePrefix, 1);
  if (!range || !/\S$/u.test(range.contextBeforeSpaces)) return null;

  const followingSpaces = lineText.slice(endCharacter).match(/^ +/u)?.[0].length || 0;
  const end = endCharacter + followingSpaces;
  const syntheticSpace = isSyntheticTrailingSpaceInRange(document, start.line, range, syntheticTrailingSpace);
  const allowComma = options.allowComma !== false;
  const canArm = allowComma && endsWithDoubleSpaceCommaContext(range.contextBeforeSpaces) &&
    !isBlockedDoubleSpaceCommaContext(range.contextBeforeSpaces);

  if (allowComma && range.spaceCount >= 2 && !syntheticSpace) {
    const expanded = createExpandedDoubleSpaceCommaHotstringPlan(
      document, linePrefix, range, start.line, endCharacter, previousCandidate, now, timeoutMs,
    );
    if (expanded) {
      expanded.end.character = end;
      return expanded;
    }
    if (canArm && isMatchingDoubleSpaceCommaCandidate(document, start, previousCandidate, now, timeoutMs) &&
        isDoubleSpaceCommaCandidateContextMatch(previousCandidate, linePrefix, range)) {
      if (/^[,.;:!?…]/u.test(lineText.slice(end))) {
        return createSpaceRunReplacement(start.line, range.startCharacter, end, "");
      }
      const hotstring = createDoubleSpaceCommaHotstringPlan(linePrefix, range, start.line, end, hotstringSuggestions);
      return hotstring || createSpaceRunReplacement(start.line, range.startCharacter, end, ", ");
    }
  }

  // Keep later Space events at their original offsets until the queue processes them.
  const laterSpace = followingSpaces > (options.followingSpacesAtInput ?? followingSpaces);
  if ((laterSpace && canArm) || end === range.startCharacter + 1) {
    if (!canArm || syntheticSpace) return null;
    const candidate = createDoubleSpaceCandidate(document, start.line, range, hotstringSuggestions, now);
    return { kind: "arm", candidate: { ...candidate, character: endCharacter } };
  }

  const collapsed = createSpaceRunReplacement(start.line, range.startCharacter, end, " ");
  if (canArm) {
    collapsed.candidate = createDoubleSpaceCandidate(document, start.line, range, hotstringSuggestions, now);
  }
  return collapsed;
}

function createDoubleSpaceCandidate(document, line, range, suggestions, now) {
  const hotstring = createDoubleSpaceCommaHotstringCandidate(range.contextBeforeSpaces + " ", range, suggestions);
  return {
    documentKey: textDocumentKey(document),
    line,
    character: range.startCharacter + 1,
    tick: now,
    spaceStartCharacter: range.startCharacter,
    contextBeforeSpace: range.contextBeforeSpaces,
    ...hotstring,
  };
}

function createSpaceRunReplacement(line, start, end, replacement) {
  return {
    kind: "replace",
    start: { line, character: start },
    end: { line, character: end },
    replacement,
    cursor: { line, character: start + replacement.length },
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
    isWithinDoubleSpaceCommaTimeout(candidate, now, timeoutMs) &&
    change.rangeLength > 0 &&
    String(change.text || "").trimEnd() === candidate.hotstringReplacement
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
  const matchesCurrent = candidate.character === endCharacter - 1 &&
    isDoubleSpaceCommaCandidateContextMatch(candidate, linePrefix, spaceRange);
  const source = candidate.contextBeforeSpace || "";
  const expandsArmedWord = Number.isInteger(candidate.hotstringStartCharacter) &&
    candidate.character + expandedText.length - candidate.hotstringTyped.length === endCharacter - 1 &&
    source === source.slice(0, candidate.hotstringStartCharacter) + candidate.hotstringTyped &&
    beforeSpaces === source.slice(0, candidate.hotstringStartCharacter) + expandedText;
  if (!matchesCurrent && !expandsArmedWord) return null;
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
  return /(?:(?:[\p{L}\p{N}](?:\+{1,2})?|\p{N}(?:[ \u00a0\u202f]*%|°))[)"\]\}»”’„]*|[.!?…][)"\]\}»”’„]+)$/u.test(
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
  return String(linePrefix || "").slice(0, spaceRange.startCharacter).toLowerCase() === candidate.contextBeforeSpace.toLowerCase();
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
