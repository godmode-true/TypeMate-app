const { normalizeWord } = require("./text-normalize");
const { getCurrentWordPrefix, normalizeMinPrefixLength } = require("./subtitle-autocomplete");
const { OUTER_OPEN: RUSSIAN_OPENING_QUOTE, OUTER_CLOSE: RUSSIAN_CLOSING_QUOTE } = require("./russian-quotes");

const HOTSTRING_HINT_MIN_PREFIX_LENGTH = 1;
const HOTSTRING_HINT_MAX_MATCHES = 8;
const HOTSTRING_HINT_BADGE_DEFAULT_MAX_MATCHES = 2;
const HOTSTRING_HINT_BADGE_MIN_MATCHES = 1;
const HOTSTRING_HINT_BADGE_MAX_MATCHES = 6;
const HOTSTRING_SUFFIX_VARIANTS = ["а", "у", "е", "ом", "ам", "ами", "ах"];
const HOTSTRING_HINT_BADGE_INTERPUNCT_SURROUND = "\u2009";
const HOTSTRING_HINT_BADGE_ARROW_SURROUND = "\u2009";
const HOTSTRING_HINT_BADGE_SEPARATOR_CHAR = "·";
const HOTSTRING_HINT_BADGE_ARROW = "→";
const HOTSTRING_HINT_BADGE_SEPARATOR = `${HOTSTRING_HINT_BADGE_INTERPUNCT_SURROUND}${HOTSTRING_HINT_BADGE_SEPARATOR_CHAR}${HOTSTRING_HINT_BADGE_INTERPUNCT_SURROUND}`;
const HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH = 8;
const HOTSTRING_HINT_BADGE_REPLACEMENT_MAX_LENGTH = 14;
const HOTSTRING_HINT_BADGE_EXACT_REPLACEMENT_MAX_LENGTH = 48;
const HOTSTRING_HINT_BADGE_MIN_REPLACEMENT_LENGTH = 2;

function isExactHotstringHint(hint) {
  const match = hotstringHintMatches(hint)[0];
  return Boolean(match && match.exact);
}
function findHotstringHintForLinePrefix(linePrefix, lineSuffix, suggestions, options = {}) {
  if (String(lineSuffix || "").trim() !== "") {
    return null;
  }

  const currentWord = getCurrentWordPrefix(linePrefix);
  if (!currentWord || !suggestions) {
    return null;
  }

  const matches = findHotstringSuggestionMatches(currentWord, suggestions, {
    minPrefixLength: options.minPrefixLength,
  });
  if (!matches.length) {
    return null;
  }

  const suggestion = matches[0];
  return {
    ...suggestion,
    matches,
    typed: currentWord,
  };
}

function findHotstringSuggestionMatches(currentWord, suggestions, options = {}) {
  const normalizedPrefix = normalizeWord(currentWord);
  const minPrefixLength = normalizeMinPrefixLength(options.minPrefixLength ?? HOTSTRING_HINT_MIN_PREFIX_LENGTH);
  if (Array.from(normalizedPrefix).length < minPrefixLength || !suggestions) {
    return [];
  }

  const matches = [];
  for (const [key, suggestion] of suggestions.entries()) {
    if (!key.startsWith(normalizedPrefix) || !suggestion || !suggestion.replacement) {
      continue;
    }

    matches.push({
      ...suggestion,
      normalizedAbbr: key,
      exact: key === normalizedPrefix,
    });
  }

  if (!suggestions.has(normalizedPrefix)) {
    const generatedKeys = new Set();
    for (const [key, suggestion] of suggestions.entries()) {
      const variant = createHotstringSuffixVariantSuggestion(normalizedPrefix, key, suggestion);
      if (!variant || generatedKeys.has(variant.normalizedAbbr)) {
        continue;
      }

      generatedKeys.add(variant.normalizedAbbr);
      matches.push(variant);
    }
  }

  return matches.sort(compareHotstringSuggestionMatches).slice(0, HOTSTRING_HINT_MAX_MATCHES);
}

function createHotstringSuffixVariantSuggestion(normalizedPrefix, normalizedAbbr, suggestion) {
  if (
    !suggestion ||
    !suggestion.replacement ||
    !normalizedAbbr ||
    normalizedPrefix === normalizedAbbr ||
    !normalizedPrefix.startsWith(normalizedAbbr)
  ) {
    return null;
  }

  const suffix = normalizedPrefix.slice(normalizedAbbr.length);
  if (!HOTSTRING_SUFFIX_VARIANTS.includes(suffix)) {
    return null;
  }

  const word = singleQuotedHotstringWord(suggestion.rawReplacement || "");
  if (!word || !isHardCyrillicConsonantWord(word)) {
    return null;
  }

  return {
    ...suggestion,
    abbr: `${suggestion.abbr}${suffix}`,
    replacement: quoteHotstringWordLike(suggestion.rawReplacement || "", `${word}${suffix}`),
    rawReplacement: quoteHotstringWordLike(suggestion.rawReplacement || "", `${word}${suffix}`),
    normalizedAbbr: normalizedPrefix,
    exact: true,
    generated: true,
  };
}

function compareHotstringSuggestionMatches(left, right) {
  // Exact Space-expandable matches always outrank incomplete prefix discovery.
  const leftExact = left && left.exact ? 1 : 0;
  const rightExact = right && right.exact ? 1 : 0;
  if (leftExact !== rightExact) {
    return rightExact - leftExact;
  }
  const byAbbr = String(left.normalizedAbbr || normalizeWord(left.abbr)).localeCompare(
    String(right.normalizedAbbr || normalizeWord(right.abbr)),
    "ru",
  );
  if (byAbbr !== 0) {
    return byAbbr;
  }

  return String(left.replacement || "").localeCompare(String(right.replacement || ""), "ru");
}

function hotstringHintBadgeSeparatorText() {
  return HOTSTRING_HINT_BADGE_SEPARATOR_CHAR;
}

function buildHotstringHintBadgeParts(hint, options = {}) {
  const matches = hotstringHintMatches(hint);
  if (!matches.length) {
    return [];
  }

  const maxMatches = normalizeHotstringHintBadgeMaxMatches(options.maxMatches);
  const typedPrefix = hint.typed || hint.abbr;
  const firstReplacementMaxLength = resolveHotstringHintBadgeReplacementMaxLength(matches[0], typedPrefix, {
    displayBudget: options.displayBudget,
    maxAbbrLength: HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH,
    maxReplacementLength:
      matches[0] && matches[0].exact
        ? HOTSTRING_HINT_BADGE_EXACT_REPLACEMENT_MAX_LENGTH
        : HOTSTRING_HINT_BADGE_REPLACEMENT_MAX_LENGTH,
  });
  const parts = [
    ...formatHotstringHintCompactMatchParts(
      matches[0],
      HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH,
      firstReplacementMaxLength,
      typedPrefix,
      true,
    ),
  ];
  const otherMatches = matches.slice(1, maxMatches);

  for (const match of otherMatches) {
    parts.push({ kind: "separator", text: hotstringHintBadgeSeparatorText() });
    parts.push(
      ...formatHotstringHintCompactMatchParts(
        match,
        HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH,
        HOTSTRING_HINT_BADGE_REPLACEMENT_MAX_LENGTH,
        typedPrefix,
        false,
      ),
    );
  }

  const hiddenCount = Math.max(0, matches.length - Math.min(maxMatches, matches.length));
  if (hiddenCount > 0) {
    parts.push({ kind: "separator", text: hotstringHintBadgeSeparatorText() });
    parts.push({ kind: "secondary", text: `+${hiddenCount}` });
  }

  return annotateHotstringHintBadgePartPositions(parts);
}

function resolveHotstringHintBadgeReplacementMaxLength(match, typedPrefix = "", options = {}) {
  const baseMaxLength = normalizePositiveInteger(
    options.maxReplacementLength,
    HOTSTRING_HINT_BADGE_REPLACEMENT_MAX_LENGTH,
  );
  const displayBudget = normalizePositiveInteger(options.displayBudget, 0);
  if (displayBudget <= 0) {
    return baseMaxLength;
  }

  const reservedLength = estimateHotstringHintBadgeReplacementReservedLength(
    match,
    typedPrefix,
    normalizePositiveInteger(options.maxAbbrLength, HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH),
  );
  const availableLength = displayBudget - reservedLength;
  return Math.max(
    HOTSTRING_HINT_BADGE_MIN_REPLACEMENT_LENGTH,
    Math.min(baseMaxLength, availableLength),
  );
}

function estimateHotstringHintBadgeReplacementReservedLength(match, typedPrefix, maxAbbrLength) {
  if (match && match.exact) {
    return HOTSTRING_HINT_BADGE_ARROW.length;
  }

  const abbr = truncateStatusBarText(
    sanitizeStatusBarText(formatHotstringAbbrRemainder(match, typedPrefix)),
    maxAbbrLength,
  );
  return abbr.length + HOTSTRING_HINT_BADGE_ARROW.length;
}

function annotateHotstringHintBadgePartPositions(parts) {
  if (!parts.length) {
    return parts;
  }

  const hasMultipleSegments = parts.length > 1;

  return parts.map((part, index) => {
    if (part.kind === "separator") {
      return { ...part, position: "separator" };
    }

    if (!hasMultipleSegments) {
      return { ...part, position: "solo" };
    }

    if (index === 0) {
      return { ...part, position: "first" };
    }

    if (index === parts.length - 1) {
      return { ...part, position: part.kind === "primary" ? "primaryLast" : "last" };
    }

    if (part.kind === "primary") {
      return { ...part, position: "primaryAfterLead" };
    }

    return {
      ...part,
      position: "middle",
    };
  });
}

function formatHotstringHintCompactMatchParts(
  match,
  maxAbbrLength,
  maxReplacementLength,
  typedPrefix = "",
  highlightFirst = false,
) {
  const replacement = truncateStatusBarText(
    formatHotstringReplacementForDisplay(match.replacement),
    maxReplacementLength,
  );
  const highlightKind = highlightFirst ? "primary" : "secondary";

  if (match && match.exact) {
    return [
      { kind: highlightKind, text: HOTSTRING_HINT_BADGE_ARROW },
      { kind: highlightKind, text: replacement },
    ];
  }

  const abbr = truncateStatusBarText(
    sanitizeStatusBarText(formatHotstringAbbrRemainder(match, typedPrefix)),
    maxAbbrLength,
  );

  return [
    { kind: "secondary", text: abbr },
    { kind: highlightKind, text: HOTSTRING_HINT_BADGE_ARROW },
    { kind: highlightKind, text: replacement },
  ];
}

function formatHotstringHintBadgeSegments(hint, options = {}) {
  const parts = buildHotstringHintBadgeParts(hint, options);
  const firstSeparatorIndex = parts.findIndex((part) => part.kind === "separator");
  const primaryParts = firstSeparatorIndex === -1 ? parts : parts.slice(0, firstSeparatorIndex);
  const secondaryParts = firstSeparatorIndex === -1 ? [] : parts.slice(firstSeparatorIndex);
  const primaryText = formatHotstringHintBadgePartsText(primaryParts);
  const secondaryText = formatHotstringHintBadgePartsText(secondaryParts);

  return {
    primary: primaryText,
    secondary: secondaryText,
    parts,
  };
}

function buildHotstringHintBadgeDecorationParts(badgeSegments) {
  return Array.isArray(badgeSegments && badgeSegments.parts) ? badgeSegments.parts : [];
}

function hotstringHintBadgePartSignature(parts) {
  return parts.map((part) => `${part.position}:${part.text}`).join("|");
}

function formatHotstringHintBadgeText(hint, options = {}) {
  const { primary, secondary } = formatHotstringHintBadgeSegments(hint, options);
  return `${primary}${secondary}`;
}

function formatHotstringHintBadgePartsText(parts) {
  let text = "";
  let previousWasSeparator = false;

  for (const part of parts || []) {
    if (!part || !part.text) {
      continue;
    }

    if (part.kind === "separator") {
      text += HOTSTRING_HINT_BADGE_SEPARATOR;
      previousWasSeparator = true;
      continue;
    }

    if (text && !previousWasSeparator) {
      text += HOTSTRING_HINT_BADGE_ARROW_SURROUND;
    }

    text += part.text;
    previousWasSeparator = false;
  }

  return text;
}

function normalizeHotstringHintBadgeMaxMatches(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return HOTSTRING_HINT_BADGE_DEFAULT_MAX_MATCHES;
  }

  return Math.max(HOTSTRING_HINT_BADGE_MIN_MATCHES, Math.min(HOTSTRING_HINT_BADGE_MAX_MATCHES, Math.round(parsed)));
}

function normalizePositiveInteger(value, fallback) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed <= 0) {
    return fallback;
  }

  return Math.floor(parsed);
}

function hotstringHintMatches(hint) {
  if (hint && Array.isArray(hint.matches) && hint.matches.length > 0) {
    return hint.matches;
  }

  return hint ? [hint] : [];
}

function formatHotstringHintMatch(match, maxAbbrLength, maxReplacementLength, typedPrefix = "") {
  const replacement = truncateStatusBarText(
    formatHotstringReplacementForDisplay(match.replacement),
    maxReplacementLength,
  );
  if (match && match.exact) {
    return `→ ${replacement}`;
  }

  const abbr = truncateStatusBarText(
    sanitizeStatusBarText(formatHotstringAbbrRemainder(match, typedPrefix)),
    maxAbbrLength,
  );
  return `${abbr} → ${replacement}`;
}

function formatHotstringHintCompactMatch(match, maxAbbrLength, maxReplacementLength, typedPrefix = "") {
  const replacement = truncateStatusBarText(
    formatHotstringReplacementForDisplay(match.replacement),
    maxReplacementLength,
  );
  if (match && match.exact) {
    return `${HOTSTRING_HINT_BADGE_ARROW_SURROUND}${HOTSTRING_HINT_BADGE_ARROW}${HOTSTRING_HINT_BADGE_ARROW_SURROUND}${replacement}`;
  }

  const abbr = truncateStatusBarText(
    sanitizeStatusBarText(formatHotstringAbbrRemainder(match, typedPrefix)),
    maxAbbrLength,
  );
  return `${abbr}${HOTSTRING_HINT_BADGE_ARROW_SURROUND}${HOTSTRING_HINT_BADGE_ARROW}${HOTSTRING_HINT_BADGE_ARROW_SURROUND}${replacement}`;
}

function formatHotstringAbbrRemainder(match, typedPrefix = "") {
  const abbr = String((match && match.abbr) || "");
  const typed = String(typedPrefix || (match && match.typed) || "");
  if (!typed) {
    return abbr;
  }

  const normalizedAbbr = normalizeWord(abbr);
  const normalizedTyped = normalizeWord(typed);
  if (!normalizedTyped || !normalizedAbbr.startsWith(normalizedTyped)) {
    return abbr;
  }

  let prefixLength = 0;
  const maxLength = Math.min(abbr.length, typed.length);
  for (let index = 0; index < maxLength; index += 1) {
    if (normalizeWord(abbr[index]) !== normalizeWord(typed[index])) {
      break;
    }
    prefixLength += 1;
  }

  const remainder = abbr.slice(prefixLength);
  return remainder || abbr;
}

function formatHotstringReplacementForDisplay(value) {
  const text = sanitizeStatusBarText(value);
  const match = text.match(/^(?:"([^"]+)"|«([^»]+)»)$/u);
  return match ? sanitizeStatusBarText(match[1] || match[2] || "") : text;
}

function sanitizeStatusBarText(value) {
  return String(value || "")
    .replace(/[\r\n]+/gu, " ")
    .replace(/\$\(/gu, "$ (")
    .trim();
}

function truncateStatusBarText(value, maxLength) {
  const text = String(value || "").trim();
  if (text.length <= maxLength) {
    return text;
  }
  if (maxLength <= 1) {
    return text.slice(0, maxLength);
  }
  return `${text.slice(0, maxLength - 1)}…`;
}
function singleQuotedHotstringWord(value) {
  const text = String(value || "").trim();
  const match = text.match(/^(?:"([^"]+)"|«([^»]+)»)$/u);
  if (!match) {
    return "";
  }

  const word = match[1] || match[2] || "";
  return /^[\u0400-\u04FF]+$/u.test(word) ? word : "";
}

function quoteHotstringWordLike(source, word) {
  const text = String(source || "").trim();
  if (/^"[^"]+"$/u.test(text) && /^[\u0400-\u04FF]/u.test(word)) {
    return `${RUSSIAN_OPENING_QUOTE}${word}${RUSSIAN_CLOSING_QUOTE}`;
  }

  const match = text.match(/^("|«).*(?:"|»)$/u);
  if (!match) {
    return word;
  }

  const open = match[1];
  const close = open === "«" ? "»" : open;
  return `${open}${word}${close}`;
}

function isHardCyrillicConsonantWord(value) {
  return /^[\u0400-\u04FF]*[бвгджзклмнпрстфхцчшщ]$/u.test(String(value || "").toLocaleLowerCase("ru-RU"));
}
module.exports = {
  HOTSTRING_HINT_MIN_PREFIX_LENGTH,
  HOTSTRING_HINT_MAX_MATCHES,
  HOTSTRING_HINT_BADGE_DEFAULT_MAX_MATCHES,
  HOTSTRING_HINT_BADGE_MIN_MATCHES,
  HOTSTRING_HINT_BADGE_MAX_MATCHES,
  HOTSTRING_SUFFIX_VARIANTS,
  HOTSTRING_HINT_BADGE_ARROW,
  HOTSTRING_HINT_BADGE_ARROW_SURROUND,
  HOTSTRING_HINT_BADGE_SEPARATOR,
  HOTSTRING_HINT_BADGE_SEPARATOR_CHAR,
  HOTSTRING_HINT_BADGE_ABBR_MAX_LENGTH,
  HOTSTRING_HINT_BADGE_REPLACEMENT_MAX_LENGTH,
  HOTSTRING_HINT_BADGE_EXACT_REPLACEMENT_MAX_LENGTH,
  findHotstringHintForLinePrefix,
  findHotstringSuggestionMatches,
  createHotstringSuffixVariantSuggestion,
  compareHotstringSuggestionMatches,
  buildHotstringHintBadgeParts,
  resolveHotstringHintBadgeReplacementMaxLength,
  estimateHotstringHintBadgeReplacementReservedLength,
  annotateHotstringHintBadgePartPositions,
  formatHotstringHintCompactMatchParts,
  formatHotstringHintBadgeSegments,
  buildHotstringHintBadgeDecorationParts,
  hotstringHintBadgePartSignature,
  formatHotstringHintBadgeText,
  formatHotstringHintBadgePartsText,
  normalizeHotstringHintBadgeMaxMatches,
  hotstringHintMatches,
  formatHotstringHintMatch,
  formatHotstringHintCompactMatch,
  formatHotstringAbbrRemainder,
  formatHotstringReplacementForDisplay,
  sanitizeStatusBarText,
  truncateStatusBarText,
  isExactHotstringHint,
  singleQuotedHotstringWord,
  quoteHotstringWordLike,
  isHardCyrillicConsonantWord,
};
