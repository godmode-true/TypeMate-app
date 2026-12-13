const { normalizeWord } = require("./text-normalize");
const { getCurrentWordPrefix } = require("./subtitle-autocomplete");
const { isAtExpandableLineStart } = require("./line-start-utils");
const { OUTER_OPEN: RUSSIAN_OPENING_QUOTE, OUTER_CLOSE: RUSSIAN_CLOSING_QUOTE } = require("./russian-quotes");
const { findHotstringSuggestionMatches, singleQuotedHotstringWord } = require("./hotstring-hints");
const {
  createCapitalizationExceptionMap,
  correctKnownCapitalizationException,
  correctSentenceInitialWord,
  correctKnownNameCapitalization,
} = require("./capitalization-word-rules");
const { isCasedLetter, isLowercaseLetter, isUppercaseLetter } = require("./capitalization-text-utils");
const { isLineBreakInsertion } = require("./text-char-utils");

const NAMES_HOTSTRING_CATEGORY_ID = "imena";
const HOTSTRING_EXPANSION_FIRST_WORD_PATTERN = /^([\p{L}]+(?:['’`-][\p{L}]+)*)(.*)$/u;
const HOTSTRING_EXPANSION_QUOTED_FIRST_WORD_PATTERN = new RegExp(
  `^${RUSSIAN_OPENING_QUOTE}([\\p{L}]+(?:['’\`-][\\p{L}]+)*)(.*)$`,
  "u",
);

function isWordCharacter(char) {
  return /^[\p{L}\p{N}_]$/u.test(String(char || ""));
}

function lastCodePoint(value) {
  const chars = Array.from(String(value || ""));
  return chars.length ? chars[chars.length - 1] : "";
}

function splitHotstringCategoryOrder(value) {
  return String(value || "")
    .split("|")
    .map((categoryId) => categoryId.trim())
    .filter(isValidHotstringCategoryId);
}

function isValidHotstringCategoryId(value) {
  // Older profiles store this reserved key alongside category IDs.
  return value !== "__enabled" && /^[a-z0-9_]{1,64}$/u.test(String(value || ""));
}

function decodeHotstringCatalogField(value) {
  const text = String(value || "").replace(/\+/gu, " ");
  try {
    return decodeURIComponent(text);
  } catch {
    return text;
  }
}

function normalizeHotstringQuotedReplacement(value) {
  const word = singleQuotedHotstringWord(value);
  return word ? `${RUSSIAN_OPENING_QUOTE}${word}${RUSSIAN_CLOSING_QUOTE}` : String(value || "");
}

function isNamesHotstringCategory(categoryId) {
  return String(categoryId || "").trim().toLocaleLowerCase("ru-RU") === NAMES_HOTSTRING_CATEGORY_ID;
}

function normalizeHotstringReplacementForCategory(categoryId, value) {
  const text = String(value || "");
  if (!isNamesHotstringCategory(categoryId)) {
    return text;
  }
  return text.trim().replace(/:\s*$/u, "").trim();
}

function isNamesHotstringAtLineStart(suggestion, context = {}) {
  if (!isNamesHotstringCategory(suggestion && suggestion.categoryId)) {
    return false;
  }
  const prefix = String(context.prefixBeforeAbbr || "");
  return isAtExpandableLineStart(prefix, prefix.length);
}

function parseHotstringCatalogLine(rawLine) {
  const line = String(rawLine || "")
    .replace(/^\uFEFF/u, "")
    .trim();
  if (!line || line.startsWith(";")) {
    return null;
  }

  const parts = line.split("|");
  if (parts.length < 4) {
    return null;
  }

  const categoryId = decodeHotstringCatalogField(parts[0]);
  const options = decodeHotstringCatalogField(parts[1]);
  const abbr = decodeHotstringCatalogField(parts[2]);
  const rawReplacement = normalizeHotstringReplacementForCategory(
    categoryId,
    decodeHotstringCatalogField(parts.slice(3).join("|")),
  );
  const replacement = normalizeHotstringQuotedReplacement(rawReplacement);
  if (!categoryId || !abbr || !replacement) {
    return null;
  }

  return {
    categoryId,
    options,
    abbr,
    replacement,
    rawReplacement,
  };
}

function addHotstringSuggestion(suggestions, entry, override = false) {
  if (!suggestions || !entry || !entry.abbr || !entry.replacement) {
    return;
  }

  const key = normalizeWord(entry.abbr);
  if (!key || (!override && suggestions.has(key))) {
    return;
  }

  const rawReplacement = normalizeHotstringReplacementForCategory(
    entry.categoryId,
    entry.rawReplacement || entry.replacement,
  );
  const replacement = normalizeHotstringQuotedReplacement(
    normalizeHotstringReplacementForCategory(entry.categoryId, entry.replacement || rawReplacement),
  );
  suggestions.set(key, {
    categoryId: entry.categoryId || "",
    options: entry.options || "",
    abbr: entry.abbr,
    replacement,
    rawReplacement,
  });
}

function findExactHotstringSuggestionForWord(word, suggestions) {
  const normalized = normalizeWord(word);
  if (!normalized || !(suggestions instanceof Map)) {
    return null;
  }

  const exactSuggestion = suggestions.get(normalized);
  if (exactSuggestion && exactSuggestion.replacement) {
    return {
      ...exactSuggestion,
      normalizedAbbr: normalized,
      exact: true,
    };
  }

  return (
    findHotstringSuggestionMatches(word, suggestions).find(
      (match) => match && match.exact && match.normalizedAbbr === normalized,
    ) || null
  );
}

function hotstringOptionsInclude(suggestion, flag) {
  return String(suggestion?.options || "")
    .replace(/\s/gu, "")
    .toUpperCase()
    .includes(String(flag || "").toUpperCase());
}

function isHotstringExpansionBoundaryCharacter(text) {
  const value = String(text || "");
  if (value === "\t") {
    return false;
  }
  // Match AHK default EndChars: Space and Enter expand; Tab never does.
  if (isLineBreakInsertion(value)) {
    return true;
  }
  if (Array.from(value).length !== 1 || value.includes("\n") || value.includes("\r")) {
    return false;
  }

  return !isWordCharacter(value);
}

function normalizeHotstringExpansionBoundary(text) {
  return String(text || "");
}

function hotstringDisablesCaseConformity(suggestion) {
  const options = String(suggestion?.options || "")
    .replace(/\s/gu, "")
    .toUpperCase();
  return options.includes("C1");
}

function hotstringTypedCasePattern(typed) {
  const letters = Array.from(String(typed || "")).filter(isCasedLetter);
  if (letters.length === 0) {
    return "asDefined";
  }
  // A single uppercase letter is also the normal sentence-start form produced
  // by capitalization correction. It cannot reliably express an all-caps intent.
  if (letters.length === 1) {
    return isUppercaseLetter(letters[0]) ? "firstUpper" : "asDefined";
  }
  if (letters.every(isUppercaseLetter)) {
    return "allUpper";
  }
  if (isUppercaseLetter(letters[0]) && letters.slice(1).every(isLowercaseLetter)) {
    return "firstUpper";
  }
  return "asDefined";
}

function capitalizeHotstringCaseConformityFirstLetter(word) {
  const chars = Array.from(String(word || ""));
  for (let index = 0; index < chars.length; index += 1) {
    if (!isCasedLetter(chars[index])) {
      continue;
    }
    if (isLowercaseLetter(chars[index])) {
      chars[index] = chars[index].toLocaleUpperCase();
    }
    break;
  }
  return chars.join("");
}

function applyHotstringCaseConformityFirstUpper(text) {
  const quotedMatch = HOTSTRING_EXPANSION_QUOTED_FIRST_WORD_PATTERN.exec(text);
  if (quotedMatch) {
    const [, word, rest] = quotedMatch;
    const capitalized = capitalizeHotstringCaseConformityFirstLetter(word);
    if (capitalized === word) {
      return text;
    }
    return `${RUSSIAN_OPENING_QUOTE}${capitalized}${rest}`;
  }

  const wordMatch = HOTSTRING_EXPANSION_FIRST_WORD_PATTERN.exec(text);
  if (!wordMatch) {
    return text;
  }

  const [, word, rest] = wordMatch;
  const capitalized = capitalizeHotstringCaseConformityFirstLetter(word);
  if (capitalized === word) {
    return text;
  }
  return `${capitalized}${rest}`;
}

function applyHotstringCaseConformity(replacement, typed, suggestion) {
  if (hotstringDisablesCaseConformity(suggestion)) {
    return replacement;
  }

  const text = String(replacement || "");
  if (!text) {
    return text;
  }

  const pattern = hotstringTypedCasePattern(typed);
  if (pattern === "allUpper") {
    return text.toLocaleUpperCase("ru-RU");
  }
  if (pattern === "firstUpper") {
    return applyHotstringCaseConformityFirstUpper(text);
  }
  return text;
}

function shouldCapitalizeHotstringExpansion(options = {}) {
  const correctionOptions = options.capitalizationCorrectionOptions || {};
  return correctionOptions.sentenceStarts !== false;
}

function applyHotstringExpansionWordCapitalization(word, prefixBeforeAbbr, options = {}) {
  const exceptionMap =
    options.capitalizationExceptions instanceof Map
      ? options.capitalizationExceptions
      : createCapitalizationExceptionMap(options.capitalizationExceptions || []);

  let corrected = correctKnownCapitalizationException(word, exceptionMap);
  if (corrected === word) {
    corrected = correctSentenceInitialWord(word, prefixBeforeAbbr, options.speakerNames || []);
  }
  if (options.capitalizationCorrectionOptions?.names !== false) {
    const nameCorrected = correctKnownNameCapitalization(
      corrected,
      options.nameCandidates || options.speakerNames || [],
    );
    if (nameCorrected !== corrected) {
      corrected = nameCorrected;
    }
  }
  return corrected;
}

function capitalizeHotstringExpansionReplacement(prefixBeforeAbbr, replacement, options = {}) {
  const text = String(replacement || "");
  if (!text || !shouldCapitalizeHotstringExpansion(options)) {
    return text;
  }

  const prefix = String(prefixBeforeAbbr || "");
  const quotedMatch = HOTSTRING_EXPANSION_QUOTED_FIRST_WORD_PATTERN.exec(text);
  if (quotedMatch) {
    const [, word, rest] = quotedMatch;
    const corrected = applyHotstringExpansionWordCapitalization(word, prefix, options);
    if (corrected === word) {
      return text;
    }
    return `${RUSSIAN_OPENING_QUOTE}${corrected}${rest}`;
  }

  const wordMatch = HOTSTRING_EXPANSION_FIRST_WORD_PATTERN.exec(text);
  if (!wordMatch) {
    return text;
  }

  const [, word, rest] = wordMatch;
  const corrected = applyHotstringExpansionWordCapitalization(word, prefix, options);
  if (corrected === word) {
    return text;
  }
  return `${corrected}${rest}`;
}

function resolveHotstringExpansionReplacement(suggestion, context = {}) {
  const typed = String(context.typed || "");
  const base = normalizeHotstringQuotedReplacement(
    normalizeHotstringReplacementForCategory(
      suggestion && suggestion.categoryId,
      (suggestion && (suggestion.rawReplacement || suggestion.replacement)) || "",
    ),
  );
  let replacement = applyHotstringCaseConformity(base, typed, suggestion);
  if (hotstringTypedCasePattern(typed) === "asDefined") {
    replacement = capitalizeHotstringExpansionReplacement(context.prefixBeforeAbbr, replacement, context);
  }
  if (replacement && isNamesHotstringAtLineStart(suggestion, context)) {
    replacement = `${replacement}:`;
  }
  return replacement;
}

function formatHotstringExpansionReplacement(suggestion, boundary, context = {}) {
  const replacement = resolveHotstringExpansionReplacement(suggestion, context);
  const normalizedBoundary = String(boundary || "");
  const nameAtLineStart = replacement && isNamesHotstringAtLineStart(suggestion, context);
  if (
    nameAtLineStart &&
    !normalizedBoundary &&
    context.appendNameLabelSpaceWithoutBoundary
  ) {
    return `${replacement} `;
  }
  // A punctuation end character signals ordinary sentence use even in column
  // zero. Keep the punctuation, but do not create malformed labels such as
  // `Имя:,`; Space and instant hotstrings retain the canonical `Имя: ` form.
  if (nameAtLineStart && normalizedBoundary && normalizedBoundary !== " ") {
    return `${normalizeHotstringReplacementForCategory(suggestion.categoryId, replacement)}${normalizedBoundary}`;
  }
  return replacement + normalizedBoundary;
}

function canExpandHotstringBeforeWord(prefixBeforeBoundary, abbr, suggestion) {
  if (!abbr || !suggestion) {
    return false;
  }

  const prefix = String(prefixBeforeBoundary || "");
  const abbrStart = prefix.length - abbr.length;
  if (abbrStart < 0) {
    return false;
  }

  const options = String(suggestion.options || "");
  if (!options.includes("?") && abbrStart > 0) {
    const charBefore = lastCodePoint(prefix.slice(0, abbrStart));
    if (isWordCharacter(charBefore)) {
      return false;
    }
  }

  return true;
}

function createHotstringExpansionPlan(document, change, suggestions, options = {}) {
  if (!document || !change || !change.range || !change.range.start || !(suggestions instanceof Map)) {
    return null;
  }

  const insertedText = String(change.text || "");
  const start = change.range.start;
  const isBoundary = isHotstringExpansionBoundaryCharacter(insertedText);
  const isSingleWordChar = Array.from(insertedText).length === 1 && isWordCharacter(insertedText);
  if (!isBoundary && !isSingleWordChar) {
    return null;
  }

  // After a boundary insert the document already contains that character; for `*`
  // (AHK no-end-char) the insert itself completes the abbreviation.
  const lineText = String(document.lineAt(start.line).text || "");
  const prefixBeforeBoundary = isBoundary
    ? lineText.slice(0, start.character)
    : lineText.slice(0, start.character + insertedText.length);
  const typed = getCurrentWordPrefix(prefixBeforeBoundary);
  if (!typed) {
    return null;
  }

  const suggestion = findExactHotstringSuggestionForWord(typed, suggestions);
  if (!suggestion || !suggestion.replacement) {
    return null;
  }

  if (!isBoundary && !hotstringOptionsInclude(suggestion, "*")) {
    return null;
  }

  if (!canExpandHotstringBeforeWord(prefixBeforeBoundary, typed, suggestion)) {
    return null;
  }

  const abbrStart = prefixBeforeBoundary.length - typed.length;
  const capitalizationContext = {
    ...options,
    appendNameLabelSpaceWithoutBoundary: !isBoundary,
    prefixBeforeAbbr: prefixBeforeBoundary.slice(0, abbrStart),
    typed,
  };

  // Enter already split the line; keep `Имя:` without trailing whitespace before
  // the newline, replace only the abbreviation, and preserve the new line.
  if (isLineBreakInsertion(insertedText)) {
    const replacement = formatHotstringExpansionReplacement(suggestion, "", capitalizationContext);
    return {
      start: {
        line: start.line,
        character: abbrStart,
      },
      end: {
        line: start.line,
        character: start.character,
      },
      replacement,
      cursor: {
        line: start.line + 1,
        character: insertedText.match(/[ \t]*$/u)[0].length,
      },
      typed,
      expectedOriginal: typed,
    };
  }

  const boundary = isBoundary ? normalizeHotstringExpansionBoundary(insertedText) : "";
  const replacement = formatHotstringExpansionReplacement(suggestion, boundary, capitalizationContext);
  const endCharacter = start.character + insertedText.length;

  return {
    start: {
      line: start.line,
      character: abbrStart,
    },
    end: {
      line: start.line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line: start.line,
      character: abbrStart + replacement.length,
    },
    typed,
    expectedOriginal: isBoundary ? `${typed}${insertedText}` : typed,
  };
}

module.exports = {
  NAMES_HOTSTRING_CATEGORY_ID,
  splitHotstringCategoryOrder,
  isValidHotstringCategoryId,
  decodeHotstringCatalogField,
  normalizeHotstringQuotedReplacement,
  isNamesHotstringCategory,
  normalizeHotstringReplacementForCategory,
  isNamesHotstringAtLineStart,
  parseHotstringCatalogLine,
  addHotstringSuggestion,
  findExactHotstringSuggestionForWord,
  hotstringOptionsInclude,
  isHotstringExpansionBoundaryCharacter,
  normalizeHotstringExpansionBoundary,
  formatHotstringExpansionReplacement,
  resolveHotstringExpansionReplacement,
  applyHotstringCaseConformity,
  hotstringTypedCasePattern,
  hotstringDisablesCaseConformity,
  capitalizeHotstringExpansionReplacement,
  canExpandHotstringBeforeWord,
  createHotstringExpansionPlan,
};
