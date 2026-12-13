const fs = require("node:fs");
const path = require("node:path");

const PUNCTUATION_SPACING_MARKS = new Set(["?", ".", ",", "!", ":", ";"]);
const CYRILLIC_LETTER = /^\p{Script=Cyrillic}$/u;
const PROSE_MARK = /^(?:[,;…]|\.{3}|[?!]+(?:\.\.)?)$/u;
const MISPLACED_TERMINAL_SEPARATOR = /(?<=[\p{L}\p{N}»”"\)\]])([ \t]*[,;:](?:[ \t]*[,;:])*[ \t]*)([.!?…]+)(?=[ \t]*(?:[»”"\)\]]+[ \t]*)?$)/u;
const SPEAKER_PREFIX = /^\s*(?:модератор|интервьюер|респондент|участник|гость)(?:[ \t]+[0-9]+)?:$/iu;
const SENTENCE_SPACE_ABBREVIATIONS = new Set(
  ["акад", "бул", "г", "гг", "гр", "д", "доц", "им", "инд", "кв", "коп", "корп", "л", "м", "млрд",
    "млн", "наб", "обл", "оф", "п", "пос", "пр", "проф", "р", "р-н", "рис", "руб", "с", "сек",
    "см", "ст", "стр", "т", "тыс", "ул", "ч", "шт", "экз"],
);
const CYRILLIC_DOMAIN_ENDINGS = new Set(["рф", "рус", "москва", "онлайн", "сайт", "орг", "ком", "укр", "бел"]);

// These patterns are also bundled into TypeMate.exe for subtitle preparation.
const PURPOSE_RULES = Object.fromEntries(fs.readFileSync(
  path.join(__dirname, "../dictionaries/purpose-clause-rules.txt"), "utf8",
).trimEnd().split(/\r?\n/u).map((line) => {
  const [name, pattern] = line.split("\t", 2);
  return [name, new RegExp(pattern, "iu")];
}));

function isClearPurposeClause(before, after, { allowFragment = false } = {}) {
  const main = before.split(/[.!?…;:\r\n]/u).at(-1).trim();
  const clause = after.split(/[.!?…;:\r\n]/u, 1)[0].trim();
  if (!/^[а-яё]/iu.test(clause) || /[«»"“”„]/u.test(main + clause) || PURPOSE_RULES.excluded.test(main)) {
    return false;
  }
  if (allowFragment && (PURPOSE_RULES.explicitTak.test(main) || PURPOSE_RULES.partialAction.test(main) ||
      PURPOSE_RULES.cuePartial.test(main))) {
    return true;
  }
  return (PURPOSE_RULES.intent.test(main) || PURPOSE_RULES.action.test(main) || PURPOSE_RULES.explicitTak.test(main)) &&
    (PURPOSE_RULES.infinitive.test(clause) || PURPOSE_RULES.predicate.test(clause));
}

function findPurposeCommaIssues(text) {
  const issues = [];
  for (const match of text.matchAll(/([ \t\u00a0\u202f]+)чтобы(?=[ \t\u00a0\u202f])/giu)) {
    if (isClearPurposeClause(text.slice(0, match.index), text.slice(match.index + match[0].length))) {
      issues.push({
        start: match.index, end: match.index + match[1].length, replacement: ", ",
        title: "Пропущена запятая перед «чтобы»", label: "Поставить запятую перед «чтобы»",
      });
    }
  }
  return issues;
}

function hasPlainTextBeforePunctuation(text) {
  return /[а-яё][»”")\]]*$/iu.test(text) && !hasTechnicalPunctuationContext(text);
}

function isMissingPunctuationSpace(line, index, mark) {
  const before = line.slice(0, index);
  const next = line.slice(index + mark.length);
  if (mark === ",") {
    // Brand and participant lists can switch alphabets on either side of a comma.
    return /\p{L}[»”")\]]*$/u.test(before) && /^[«„“"(\[]?\p{L}/u.test(next) &&
      !hasTechnicalPunctuationContext(before);
  }
  if (!hasPlainTextBeforePunctuation(before) || !/^[а-яё]/iu.test(next)) return false;
  if (mark !== ".") return PROSE_MARK.test(mark);
  const previousWord = before.match(/[а-яё-]{2,}[»”")\]]*$/iu)?.[0].replace(/[»”")\]]+$/u, "").toLowerCase();
  const nextWord = next.match(/^[А-ЯЁ][А-ЯЁа-яё-]*/u)?.[0];
  return Boolean(
    previousWord && nextWord && !SENTENCE_SPACE_ABBREVIATIONS.has(previousWord) &&
    !CYRILLIC_DOMAIN_ENDINGS.has(nextWord.toLowerCase()) &&
    (nextWord.length === 1 || /[а-яё]/u.test(nextWord)),
  );
}

function findProseSpacingIssues(line) {
  const issues = findPurposeCommaIssues(line);
  for (const match of line.matchAll(/\.{3}|[!?]+(?:\.\.)?|[.,;…]/gu)) {
    const [mark] = match;
    if (isMissingPunctuationSpace(line, match.index, mark)) {
      issues.push({
        start: match.index, end: match.index + mark.length, replacement: mark + " ",
        title: "Нет пробела после знака", label: "Добавить пробел после знака",
      });
    }
  }
  for (const match of line.matchAll(/[ \t]+([,;:!?]|\.(?!\.))/gu)) {
    const [text, mark] = match;
    if (hasPlainTextBeforePunctuation(line.slice(0, match.index))) {
      issues.push({
        start: match.index, end: match.index + text.length, replacement: mark,
        title: "Лишний пробел перед знаком", label: "Убрать пробел перед знаком",
      });
    }
  }
  for (const match of line.matchAll(/(?<=\S) {2,}(?=[а-яё])/giu)) {
    const prefix = line.slice(0, match.index);
    if (!/[а-яё][,.;:!?…»”")\]]*$/iu.test(prefix) || hasTechnicalPunctuationContext(prefix)) continue;
    if (issues.some(({ start, end }) => start < match.index + match[0].length && match.index < end)) continue;
    issues.push({
      start: match.index, end: match.index + match[0].length, replacement: " ",
      title: "Лишние пробелы между словами", label: "Оставить один пробел",
    });
  }
  return issues;
}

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

function normalizeSubtitleSuggestionSpacing(value, before, after, { keepSourceCommas = false } = {}) {
  const text = String(value || "").replace(/,/gu, (_, index, source) => {
    const left = index === 0 ? before.slice(-1) : source[index - 1];
    const right = source[index + 1] || "";
    if (/\d/u.test(left) && /\d/u.test(right)) return ",";
    const rest = source.slice(index + 1);
    const purposeClause = /^[ \t\u00a0\u202f]*чтобы[ \t\u00a0\u202f]+/iu.exec(rest);
    if (keepSourceCommas && /[\p{L}\p{N}%‰»”')\]]/u.test(left)) {
      if (/^\s*$/u.test(rest) && !/^\s*[,.;:!?…]/u.test(after)) return ",";
      if (/^\s*[\p{L}\p{N}«“"(]/u.test(rest) &&
          !(purposeClause && /(?:^|\s)не\s+то$/iu.test(before + source.slice(0, index)))) {
        return /^\s/u.test(rest) ? "," : ", ";
      }
    }
    if (index > 0 && /[а-яё]$/iu.test(source.slice(0, index)) && purposeClause &&
        isClearPurposeClause(before + source.slice(0, index), source.slice(index + 1 + purposeClause[0].length))) return /^\s/u.test(purposeClause[0]) ? "," : ", ";
    return /\S/u.test(left) && /\S/u.test(right) ? " " : "";
  }).replace(/ {2,}/gu, " ");
  const leading = !before || /[ \t\u00a0\u202f]$/u.test(before) ? text.replace(/^[ \t]+/u, "") : text;
  const separated = /[,;.!?…]$/u.test(before) && /^\p{L}/u.test(leading) ? " " + leading : leading;
  return /^[ \t\u00a0\u202f]/u.test(after) ? separated.replace(/[ \t]+$/u, "") : separated;
}

function createTypedPunctuationPlan(document, change) {
  const { text: inserted, range, rangeLength } = change || {};
  if (!range?.start || rangeLength !== 0 || !CYRILLIC_LETTER.test(inserted || "")) return null;
  const { line, character } = range.start;
  const source = document.lineAt(line).text;
  if (source[character]?.toLowerCase() !== inserted.toLowerCase()) return null;

  const prefix = source.slice(0, character);
  const mark = /[,;!?….:—]+$/u.exec(prefix);
  if (!mark) return null;
  const beforeMark = prefix.slice(0, mark.index);
  const dash = mark[0] === "—" && (beforeMark === "" || /[ \t]$/u.test(beforeMark));
  if (!dash && !SPEAKER_PREFIX.test(prefix) && !isMissingPunctuationSpace(source, mark.index, mark[0])) return null;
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
  findProseSpacingIssues,
  isClearPurposeClause,
  normalizeSubtitleSuggestionSpacing,
  createTypedPunctuationPlan,
};
