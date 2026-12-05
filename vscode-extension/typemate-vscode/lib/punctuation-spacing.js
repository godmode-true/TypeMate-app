const PUNCTUATION_SPACING_MARKS = new Set(["?", ".", ",", "!", ":", ";"]);
const CYRILLIC_LETTER = /^\p{Script=Cyrillic}$/u;
const PROSE_MARK = /^(?:[,;…]|[?!]+(?:\.\.)?)$/u;
const MISPLACED_TERMINAL_SEPARATOR = /(?<=[\p{L}\p{N}»”"\)\]])([ \t]*[,;:](?:[ \t]*[,;:])*[ \t]*)([.!?…]+)(?=[ \t]*(?:[»”"\)\]]+[ \t]*)?$)/u;
const SPEAKER_PREFIX = /^\s*(?:модератор|интервьюер|респондент|участник|гость)(?:[ \t]+[0-9]+)?:$/iu;
const RECALLED_OPINION = /(?:^\s*|[.!?…][ \t]+|^\s*(?:модератор|интервьюер|респондент)(?:[ \t]+[0-9]+)?:[ \t]+)(?:помните|помнишь),[ \t]+по[-‐‑]моему([ \t]+)(?:говорили|говорил|говорила|говорят|говорите|говоришь|обсуждали|обсуждал|обсуждала)$/iu;
const NEXT_CLAUSE_WORD = "(?:это|он|она|оно|мы|вы|они|я|ты|можно|нужно|надо|будет|будут|был[аои]?)";
const REPORTING_VERB = "(?:дума(?:ю|ешь|ет|ем|ете|ют|л[аио]?)|счита(?:ю|ешь|ет|ем|ете|ют|л[аио]?)|понима(?:ю|ешь|ет|ем|ете|ют|л[аио]?)|зна(?:ю|ешь|ет|ем|ете|ют|л[аио]?)|уверен[аы]?|сказал[аи]?|кажется)";
const PURPOSE_VERB = "(?:хоч(?:у|ешь|ет|ется)|хот(?:им|ите|ят|ел[аи]?)|просил[аи]?|попросил[аи]?|позвони(?:л[аи]?|те|ть)?|прошу|(?:можно|надо|нужно)[ \t]+(?:сделать|добавить|показать|изменить)(?:[ \t]+[а-яё-]+){0,6})";
const COMPLETED_CLAUSE = new RegExp(
  `(?<![\\p{L}\\p{N}_-])(?:${REPORTING_VERB}([ \\t]+)(что)[ \\t]+${NEXT_CLAUSE_WORD}` +
  `|${PURPOSE_VERB}([ \\t]+)(чтобы)[ \\t]+(?:${NEXT_CLAUSE_WORD}|[а-яё]{2,}(?:ть|ти|чь)(?:ся|сь)?|узнаваемо)),?$`,
  "iu",
);

function createPunctuationSpacingCorrectionPlan(document, change, { repairSentenceEnd = false } = {}) {
  if (!document || !change || !change.range || !change.range.start) {
    return null;
  }
  if (typeof change.rangeLength === "number" && change.rangeLength !== 0) {
    return null;
  }

  const inserted = String(change.text || "");
  if (repairSentenceEnd && /^[.!?…]$/u.test(inserted)) {
    const { line, character } = change.range.start;
    const source = String(document.lineAt(line).text || "");
    const ending = findMisplacedTerminalSeparator(source);
    if (ending && source[character] === inserted && character >= ending.separatorEnd && character < ending.end) {
      return {
        kind: "replace",
        start: { line, character: ending.start },
        end: { line, character: ending.separatorEnd },
        replacement: "",
        cursor: { line, character: character + inserted.length - (ending.separatorEnd - ending.start) },
      };
    }
  }
  if (!PUNCTUATION_SPACING_MARKS.has(inserted)) {
    return null;
  }
  return createInsertedPunctuationSpacingPlan(document, change, inserted);
}

function createInsertedPunctuationSpacingPlan(document, change, inserted) {
  const start = change.range.start;
  const lineText = String(document.lineAt(start.line).text || "");
  const endCharacter = start.character + inserted.length;
  if (endCharacter > lineText.length) {
    return null;
  }
  if (startsWithWordCharacter(lineText.slice(endCharacter))) {
    return null;
  }

  const beforePunctuation = lineText.slice(0, start.character);
  const spacing = trailingHorizontalSpacing(beforePunctuation);
  if (!spacing) {
    return null;
  }

  const spaceStart = start.character - spacing.length;
  if (!hasNonWhitespaceBefore(lineText, spaceStart)) {
    return null;
  }

  return {
    kind: "replace",
    start: { line: start.line, character: spaceStart },
    end: { line: start.line, character: endCharacter },
    replacement: `${inserted} `,
    cursor: { line: start.line, character: spaceStart + inserted.length + 1 },
  };
}

function trailingHorizontalSpacing(value) {
  const match = String(value || "").match(/[^\S\r\n]+$/u);
  return match ? match[0] : "";
}

function hasNonWhitespaceBefore(lineText, character) {
  return /\S/u.test(String(lineText || "").slice(0, character));
}

function startsWithWordCharacter(value) {
  return /^[\p{L}\p{N}_]/u.test(String(value || ""));
}

function hasTechnicalPunctuationContext(prefix) {
  const token = /[^\s«„“"'(\[]+$/u.exec(prefix)?.[0] || "";
  return /[\\/@#%&=_]|\./u.test(token);
}

function findMisplacedTerminalSeparator(lineText) {
  const text = String(lineText || "");
  const match = MISPLACED_TERMINAL_SEPARATOR.exec(text);
  if (!match || hasTechnicalPunctuationContext(text.slice(0, match.index))) {
    return null;
  }
  return {
    start: match.index,
    separatorEnd: match.index + match[1].length,
    end: match.index + match[0].length,
  };
}

function createTypedPunctuationPlan(document, change) {
  const { text: inserted, range, rangeLength } = change || {};
  if (!range?.start || rangeLength !== 0 || (inserted !== " " && !CYRILLIC_LETTER.test(inserted || ""))) {
    return null;
  }
  const { line, character } = range.start;
  const source = document.lineAt(line).text;
  const actual = source[character];
  if (actual?.toLowerCase() !== inserted.toLowerCase()) {
    return null;
  }
  const prefix = source.slice(0, character);
  if (inserted === " ") {
    // Leave a pending double Space to its own handler. It may already have
    // produced a comma followed by this space when the typing burst is queued.
    if (source[character + 1] === " ") {
      return null;
    }
    const recalledOpinion = /[«»"„“”]/u.test(source) ? null : RECALLED_OPINION.exec(prefix);
    if (recalledOpinion) {
      const separator = recalledOpinion[1];
      const start = recalledOpinion.index + recalledOpinion[0].lastIndexOf(separator);
      return {
        start: { line, character: start },
        end: { line, character: start + separator.length },
        replacement: ", ",
      };
    }
    const clause = COMPLETED_CLAUSE.exec(prefix.slice(-160));
    const separator = clause?.[1] ?? clause?.[3];
    const connector = clause?.[2] ?? clause?.[4];
    if (!separator || !connector || connector !== connector.toLowerCase()) {
      return null;
    }
    const matchStart = prefix.length - clause[0].length;
    const start = matchStart + clause[0].lastIndexOf(separator + connector);
    if (hasTechnicalPunctuationContext(prefix.slice(0, start))) {
      return null;
    }
    return {
      start: { line, character: start },
      end: { line, character: start + separator.length },
      replacement: ", ",
    };
  }
  const mark = /[,;!?….:—]+$/u.exec(prefix);
  if (!mark) {
    return null;
  }
  const beforeMark = prefix.slice(0, mark.index);
  const dash = mark[0] === "—" && (beforeMark === "" || /[ \t]$/u.test(beforeMark));
  if (!dash && !SPEAKER_PREFIX.test(prefix) &&
      (!PROSE_MARK.test(mark[0]) || !/[\p{Script=Cyrillic}»”)]$/u.test(beforeMark) ||
       hasTechnicalPunctuationContext(beforeMark))) {
    return null;
  }
  return {
    start: { line, character },
    end: { line, character },
    replacement: " ",
  };
}

module.exports = {
  PUNCTUATION_SPACING_MARKS,
  createPunctuationSpacingCorrectionPlan,
  createInsertedPunctuationSpacingPlan,
  trailingHorizontalSpacing,
  hasNonWhitespaceBefore,
  startsWithWordCharacter,
  hasTechnicalPunctuationContext,
  findMisplacedTerminalSeparator,
  createTypedPunctuationPlan,
};
