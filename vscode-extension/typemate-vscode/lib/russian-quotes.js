const { isRussianKeyboardLayoutActive, shouldApplyRussianQuoteCorrectionSync, configureKeyboardLayout, refreshRussianKeyboardLayoutCache } = require("./keyboard-layout");

const OUTER_OPEN = "«";
const OUTER_CLOSE = "»";
const ENGLISH_DOUBLE_QUOTE = '"';
const CURLY_OPENING_DOUBLE_QUOTE = "\u201c";
const CURLY_CLOSING_DOUBLE_QUOTE = "\u201d";
const INNER_OPEN = "\u201e";
const INNER_CLOSE = CURLY_CLOSING_DOUBLE_QUOTE;

const RUSSIAN_INNER_OPENING_QUOTE = INNER_OPEN;
const RUSSIAN_INNER_CLOSING_QUOTE = INNER_CLOSE;

const TYPED_DOUBLE_QUOTE_CHARACTERS = new Set([
  ENGLISH_DOUBLE_QUOTE,
  CURLY_OPENING_DOUBLE_QUOTE,
  CURLY_CLOSING_DOUBLE_QUOTE,
]);

const STRAIGHT_INNER_QUOTE_CHARACTERS = new Set([
  ENGLISH_DOUBLE_QUOTE,
  CURLY_OPENING_DOUBLE_QUOTE,
  CURLY_CLOSING_DOUBLE_QUOTE,
]);

const OPEN_BEFORE_PATTERN = /(?:^|[\s([{«—\-:;,])$/u;
const CLOSE_AFTER_CHAR_PATTERN = /^[\s.,;:!?…)\]»—\-]/u;
const LETTER_DESIGNATION_BOUNDARY = /^(?:[ \t.,!?;:…)\]]|\r?\n)$/u;
const LETTER_DESIGNATION_LABEL = /(?:^|[^\p{L}\p{M}\p{N}_])(?:букв(?:а|ы|е|у|ой)|(?:под)?пункт(?:а|е|у|ом)?|вариант(?:а|е|у|ом)?|концепци(?:я|и|ю|ей))[ \t]+$/iu;
const CHOOSING_WORD = /^(?:выбра(?:л(?:а|и)?|ть)|выбер(?:ем|ете|ут)|выбира(?:л(?:а|и)?|ют|ть)|предпоч(?:ёл|ла|ли))$/iu;

function isCloseAfterChar(nextChar) {
  return !nextChar || CLOSE_AFTER_CHAR_PATTERN.test(nextChar);
}

function configureRussianQuotes(options = {}) {
  configureKeyboardLayout(options);
  refreshRussianKeyboardLayoutCache();
}

function isTypedDoubleQuoteCharacter(text) {
  return TYPED_DOUBLE_QUOTE_CHARACTERS.has(String(text || ""));
}

function analyzeRussianQuoteNesting(prefix) {
  const text = String(prefix || "");
  let outerDepth = 0;
  let innerQuoteCount = 0;
  let straightOuterOpen = false;
  let outerContentStart = -1;

  for (let index = 0; index < text.length; index += 1) {
    const char = text[index];

    if (char === OUTER_OPEN) {
      outerDepth += 1;
      innerQuoteCount = 0;
      straightOuterOpen = false;
      outerContentStart = index + 1;
      continue;
    }

    if (char === OUTER_CLOSE) {
      outerDepth = Math.max(0, outerDepth - 1);
      innerQuoteCount = 0;
      if (outerDepth === 0) {
        outerContentStart = -1;
      }
      continue;
    }

    if (outerDepth > 0) {
      if (char === INNER_OPEN) {
        innerQuoteCount += 1;
        continue;
      }
      if (char === INNER_CLOSE) {
        innerQuoteCount = Math.max(0, innerQuoteCount - 1);
        continue;
      }
      if (STRAIGHT_INNER_QUOTE_CHARACTERS.has(char)) {
        innerQuoteCount += 1;
      }
      continue;
    }

    if (char === ENGLISH_DOUBLE_QUOTE || char === CURLY_OPENING_DOUBLE_QUOTE) {
      straightOuterOpen = !straightOuterOpen;
    }
  }

  const outerContent =
    outerDepth > 0 && outerContentStart >= 0 ? text.slice(outerContentStart) : "";

  return {
    outerOpen: outerDepth > 0,
    outerDepth,
    innerOpen: outerDepth > 0 && innerQuoteCount % 2 === 1,
    straightOuterOpen,
    outerContent,
    innerQuoteCount,
    hasInnerQuotes: innerQuoteCount > 0,
    hasCommaInOuter: /,/u.test(outerContent),
  };
}

function scanRussianQuoteState(prefix) {
  const nesting = analyzeRussianQuoteNesting(prefix);
  return {
    outerDepth: nesting.outerDepth,
    innerOpen: nesting.innerOpen,
  };
}

function resolveRussianQuoteReplacement(prefix, suffix = "", insertedChar = "") {
  if (!isTypedDoubleQuoteCharacter(insertedChar)) {
    return null;
  }

  const textPrefix = String(prefix || "");
  const textSuffix = String(suffix || "");
  const nesting = analyzeRussianQuoteNesting(textPrefix);

  if (nesting.outerOpen) {
    return resolveInsideOuterQuote(textPrefix, textSuffix, nesting);
  }

  if (nesting.straightOuterOpen) {
    return shouldCloseStraightOuterQuote(textPrefix, textSuffix) ? OUTER_CLOSE : null;
  }

  return resolveWordOuterGuillemet(textPrefix, textSuffix);
}

function isInnerQuoteOpenerBefore(charBefore) {
  return /\s/u.test(charBefore) || /[,;:(\[]/u.test(charBefore) || charBefore === OUTER_OPEN;
}

function resolveInsideOuterQuote(prefix, suffix, nesting) {
  if (shouldSkipReplacementInsideOuter(prefix, suffix, nesting)) {
    return null;
  }

  const charBefore = String(prefix || "").slice(-1);
  const hasInnerQuoteOpenerBefore = isInnerQuoteOpenerBefore(charBefore);

  if (hasInnerQuoteOpenerBefore) {
    return INNER_OPEN;
  }

  if (nesting.innerOpen) {
    return INNER_CLOSE;
  }

  if (charBefore === INNER_CLOSE || charBefore === ENGLISH_DOUBLE_QUOTE) {
    return OUTER_CLOSE;
  }

  if (shouldCloseOuterGuillemet(prefix, suffix, nesting)) {
    return OUTER_CLOSE;
  }

  return null;
}

function resolveWordOuterGuillemet(prefix, suffix) {
  const textPrefix = String(prefix || "");
  const trimmedPrefix = textPrefix.replace(/\s+$/u, "");
  const hasTrailingWhitespace = /\s$/u.test(textPrefix);
  const nextChar = String(suffix || "").slice(0, 1);

  if (!hasTrailingWhitespace && /[\p{L}\p{N}]$/u.test(trimmedPrefix) && isCloseAfterChar(nextChar)) {
    return OUTER_CLOSE;
  }

  if (!trimmedPrefix || OPEN_BEFORE_PATTERN.test(trimmedPrefix) || /[\p{L}\p{N}]\s+$/u.test(textPrefix)) {
    return OUTER_OPEN;
  }

  if (!hasTrailingWhitespace && /[\p{L}\p{N}]$/u.test(trimmedPrefix)) {
    return isCloseAfterChar(nextChar) ? OUTER_CLOSE : OUTER_OPEN;
  }

  return OUTER_OPEN;
}

function isCompleteShortOuterPhrase(content) {
  const trimmed = String(content || "").trim();
  if (!trimmed || /\s/u.test(trimmed) || /,/u.test(trimmed)) {
    return false;
  }
  return trimmed.length >= 3;
}

function hasBalancedInnerTypographyInOuterContent(content) {
  const text = String(content || "");
  if (!text) {
    return false;
  }

  if (text.includes(INNER_OPEN) || text.includes(INNER_CLOSE)) {
    let innerOpen = false;
    let sawInner = false;
    for (const char of text) {
      if (char === INNER_OPEN) {
        innerOpen = true;
        sawInner = true;
        continue;
      }
      if (char === INNER_CLOSE) {
        innerOpen = false;
        sawInner = true;
        continue;
      }
    }
    return sawInner && !innerOpen;
  }

  const straightQuotes = text.match(/["“”]/gu);
  return Array.isArray(straightQuotes) && straightQuotes.length >= 2 && straightQuotes.length % 2 === 0;
}

function shouldCloseOuterGuillemet(prefix, suffix, nesting) {
  if (!nesting.outerOpen) {
    return false;
  }

  const content = String(nesting.outerContent || "");
  const trimmedContent = content.trim();
  if (!trimmedContent) {
    return false;
  }

  const textSuffix = String(suffix || "");
  if (!textSuffix) {
    if (/\s$/u.test(content)) {
      return false;
    }
    if (isCompleteShortOuterPhrase(trimmedContent)) {
      return true;
    }
    if (/[\p{L}\p{N}]$/u.test(trimmedContent)) {
      if (/,/u.test(trimmedContent) && trimmedContent.length < 20) {
        return false;
      }
      if (hasBalancedInnerTypographyInOuterContent(content)) {
        return !/\s$/u.test(content);
      }
      return true;
    }
    return nesting.hasInnerQuotes || /[!?.…]$/.test(trimmedContent);
  }

  if (/^[\s,.;:!?…)\]—\-»]/.test(textSuffix)) {
    return true;
  }

  if (/^\p{Ll}/u.test(textSuffix.trimStart())) {
    return false;
  }

  return /[!?.…]$/.test(trimmedContent);
}

function shouldCloseStraightOuterQuote(prefix, suffix) {
  const trimmedPrefix = String(prefix || "").replace(/\s+$/u, "");
  if (!trimmedPrefix) {
    return false;
  }
  const nextChar = String(suffix || "").slice(0, 1);
  return isCloseAfterChar(nextChar);
}

function shouldSkipReplacementInsideOuter(prefix, suffix, nesting) {
  const content = String(nesting.outerContent || "");
  const trimmedContent = content.trimEnd();
  const textSuffix = String(suffix || "").trimStart();

  if (textSuffix && /^\p{Ll}/u.test(textSuffix)) {
    return true;
  }

  if (!textSuffix && trimmedContent && !/\s|,/u.test(content) && trimmedContent.length <= 2) {
    if (hasBalancedInnerTypographyInOuterContent(content)) {
      return false;
    }
    return true;
  }

  return false;
}

function normalizeInnerRussianQuotesInText(text) {
  return normalizeRussianQuotesInText(text);
}

function isQuoteLikeCharacter(char) {
  return (
    char === ENGLISH_DOUBLE_QUOTE ||
    char === CURLY_OPENING_DOUBLE_QUOTE ||
    char === CURLY_CLOSING_DOUBLE_QUOTE ||
    char === OUTER_OPEN ||
    char === OUTER_CLOSE ||
    char === INNER_OPEN ||
    char === INNER_CLOSE
  );
}

function forcedQuoteRole(char) {
  if (char === OUTER_OPEN || char === INNER_OPEN || char === CURLY_OPENING_DOUBLE_QUOTE) {
    return "open";
  }
  if (char === OUTER_CLOSE || char === INNER_CLOSE || char === CURLY_CLOSING_DOUBLE_QUOTE) {
    return "close";
  }
  return null;
}

function decideAmbiguousQuoteRole(before, after, depth) {
  const previous = String(before || "");
  const next = String(after || "");
  const trimmedPrevious = previous.replace(/\s+$/u, "");
  const nextChar = next.slice(0, 1);

  if (depth > 0) {
    if (/[\p{L}\p{N}]$/u.test(trimmedPrevious) && isCloseAfterChar(nextChar)) {
      return "close";
    }
    if (/[\p{L}\p{N}]$/u.test(trimmedPrevious) && (!next || /^[\s.,;:!?…)\]»”’„—\-]/u.test(next))) {
      return "close";
    }
  }

  if (!trimmedPrevious || OPEN_BEFORE_PATTERN.test(trimmedPrevious) || /[\p{L}\p{N}]\s+$/u.test(previous)) {
    return "open";
  }

  if (/[\p{L}\p{N}]$/u.test(trimmedPrevious) && isCloseAfterChar(nextChar)) {
    return "close";
  }

  return depth > 0 ? "close" : "open";
}

function quoteGlyphForRole(role, depthBefore) {
  if (role === "open") {
    return depthBefore === 0 ? OUTER_OPEN : INNER_OPEN;
  }
  return depthBefore <= 1 ? OUTER_CLOSE : INNER_CLOSE;
}

function normalizeRussianQuotesInText(text) {
  const source = String(text || "");
  if (!source) {
    return null;
  }

  const chars = Array.from(source);
  let depth = 0;
  let changed = false;
  const output = [];

  for (let index = 0; index < chars.length; index += 1) {
    const char = chars[index];
    if (!isQuoteLikeCharacter(char)) {
      output.push(char);
      continue;
    }

    const before = output.join("");
    const after = chars.slice(index + 1).join("");
    let role = forcedQuoteRole(char);

    if (role === "close" && depth === 0) {
      // Orphan closer — keep as a proper outer closer for titles like "слово».
      if (char === OUTER_CLOSE) {
        output.push(OUTER_CLOSE);
        continue;
      }
      role = decideAmbiguousQuoteRole(before, after, depth);
    }

    if (!role) {
      role = decideAmbiguousQuoteRole(before, after, depth);
    }

    if (role === "close" && depth === 0) {
      const nextChar = after.slice(0, 1);
      const followsWord = /[\p{L}\p{N}]$/u.test(before);
      if (char === OUTER_CLOSE || (followsWord && isCloseAfterChar(nextChar))) {
        if (char !== OUTER_CLOSE) {
          changed = true;
        }
        output.push(OUTER_CLOSE);
        continue;
      }
      // Still nothing to close and no word on the left: pasted/broken pair start.
      role = "open";
    }

    const glyph = quoteGlyphForRole(role, depth);
    if (char !== glyph) {
      changed = true;
    }
    output.push(glyph);

    if (role === "open") {
      depth += 1;
    } else {
      depth = Math.max(0, depth - 1);
    }
  }

  if (!changed) {
    return null;
  }
  return output.join("");
}

function createRussianQuoteCorrectionPlan(document, change) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }

  const insertedText = String(change.text || "");
  if (!isTypedDoubleQuoteCharacter(insertedText)) {
    return null;
  }

  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  const quoteIndex = start.character;
  const prefix = lineText.slice(0, quoteIndex);
  const suffix = lineText.slice(quoteIndex + insertedText.length);
  const replacement = resolveRussianQuoteReplacement(prefix, suffix, insertedText);
  if (!replacement) {
    return null;
  }

  return {
    start: {
      line: start.line,
      character: quoteIndex,
    },
    end: {
      line: start.line,
      character: quoteIndex + insertedText.length,
    },
    replacement,
    cursor: {
      line: start.line,
      character: quoteIndex + replacement.length,
    },
  };
}

function createCapitalLetterQuotePlan(document, change, startsReply) {
  const delimiter = change.text;
  if (!LETTER_DESIGNATION_BOUNDARY.test(delimiter)) return null;
  const { line, character } = change.range.start;
  const text = document.lineAt(line).text;
  if (delimiter.endsWith("\n") ? text.length !== character : text[character] !== delimiter) return null;

  const prefix = text.slice(0, character);
  const suffix = text.slice(character + delimiter.length);
  const isolated = /(?:^|[\s(\[])([А-ЯЁ])$/u.exec(prefix);
  let start;
  if (isolated) {
    start = character - 1;
    const left = prefix.slice(0, start);
    const endsReply = delimiter === "." && !suffix.trim() && (!left.trim() || startsReply(left));
    const beforePunctuation = delimiter !== " " && delimiter !== "\t";
    if (!endsReply && !(beforePunctuation && LETTER_DESIGNATION_LABEL.test(left))) return null;
  } else {
    // A choice verb distinguishes «Почему А выбрали?» from ordinary speech.
    // «Я», «И» and «Б» may still be a pronoun, conjunction or particle here.
    const question = /(?:^|[^\p{L}])(?:[Пп]очему|[Зз]ачем)[ \t]+([А-ЯЁ])[ \t]+([а-яё]+)$/du.exec(prefix);
    if (!question || "ЯИБ".includes(question[1]) || !CHOOSING_WORD.test(question[2])) return null;
    start = question.indices[1][0];
  }
  const { outerOpen, straightOuterOpen } = analyzeRussianQuoteNesting(prefix.slice(0, start));
  if (outerOpen || straightOuterOpen || /^\s*["»”]/u.test(suffix)) return null;
  return {
    start: { line, character: start },
    end: { line, character: start + 1 },
    replacement: `${OUTER_OPEN}${text[start]}${OUTER_CLOSE}`,
  };
}

function createRussianInnerQuoteNormalizationPlan(document, lineNumber) {
  if (!document || typeof lineNumber !== "number" || lineNumber < 0 || lineNumber >= document.lineCount) {
    return null;
  }

  const lineText = String(document.lineAt(lineNumber).text || "");
  const normalized = normalizeRussianQuotesInText(lineText);
  if (!normalized || normalized === lineText) {
    return null;
  }

  return {
    start: {
      line: lineNumber,
      character: 0,
    },
    end: {
      line: lineNumber,
      character: lineText.length,
    },
    replacement: normalized,
  };
}

function buildRussianQuoteNormalizationTextEdits(document, TextEdit, Range) {
  if (!document || typeof document.lineCount !== "number" || !TextEdit || !Range) {
    return [];
  }

  const edits = [];
  for (let lineNumber = 0; lineNumber < document.lineCount; lineNumber += 1) {
    const lineText = String(document.lineAt(lineNumber).text || "");
    const normalized = normalizeRussianQuotesInText(lineText);
    if (!normalized || normalized === lineText) {
      continue;
    }
    edits.push(TextEdit.replace(new Range(lineNumber, 0, lineNumber, lineText.length), normalized));
  }
  return edits;
}

function hasUnclosedOuterGuillemet(text) {
  return analyzeRussianQuoteNesting(text).outerDepth > 0;
}

function endsWithClosedDirectSpeechQuote(value) {
  const text = String(value || "").trimEnd();
  if (/»$/u.test(text)) {
    return text.includes(OUTER_OPEN);
  }
  if (/["”]$/u.test(text)) {
    return !hasUnclosedOuterGuillemet(text) && /[«"“„]/u.test(text);
  }
  return false;
}

function shouldApplyRussianQuoteCorrection() {
  return shouldApplyRussianQuoteCorrectionSync();
}

module.exports = {
  configureRussianQuotes,
  OUTER_OPEN,
  OUTER_CLOSE,
  RUSSIAN_INNER_OPENING_QUOTE,
  RUSSIAN_INNER_CLOSING_QUOTE,
  CURLY_OPENING_DOUBLE_QUOTE,
  CURLY_CLOSING_DOUBLE_QUOTE,
  analyzeRussianQuoteNesting,
  scanRussianQuoteState,
  resolveRussianQuoteReplacement,
  normalizeInnerRussianQuotesInText,
  normalizeRussianQuotesInText,
  createRussianQuoteCorrectionPlan,
  createCapitalLetterQuotePlan,
  createRussianInnerQuoteNormalizationPlan,
  buildRussianQuoteNormalizationTextEdits,
  isTypedDoubleQuoteCharacter,
  hasUnclosedOuterGuillemet,
  endsWithClosedDirectSpeechQuote,
  shouldApplyRussianQuoteCorrection,
};
