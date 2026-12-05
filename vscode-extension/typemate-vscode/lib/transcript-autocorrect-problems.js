const fs = require("fs");
const path = require("path");
const { PROBLEM_KIND_TEXT_CORRECTION, documentLineText, documentProblemDocumentId } = require("./problem-shared");
const { extractSpeakerSpeech } = require("./sage-correction-filters");
const { getTypeMateDataDir } = require("./typemate-paths");

let rulesCache = { path: "", mtimeMs: -1, rules: [] };

function normalizeYo(value) {
  return String(value || "").toLowerCase().replace(/ё/gu, "е");
}

function matchWordCase(source, replacement) {
  const text = String(replacement || "");
  const letters = String(source || "").replace(/[^А-Яа-яЁёA-Za-z]/gu, "");
  if (letters && !/[а-яёa-z]/u.test(letters)) {
    return text.toUpperCase();
  }
  if (!/^[А-ЯЁA-Z]/u.test(source)) {
    return text;
  }
  return text.replace(/^(.*?)(\p{L})(.*)$/u, (_, prefix, letter, rest) => `${prefix}${letter.toUpperCase()}${rest}`);
}

function isAutocorrectTitleCaseToken(token) {
  return /^\p{Lu}\p{Ll}+(?:[-'’]\p{Lu}?\p{Ll}+)*$/u.test(String(token || ""));
}

function normalizeAutocorrectTokenCase(token) {
  const text = String(token || "");
  if (!text) {
    return text;
  }
  if (!/\p{Ll}/u.test(text) || !/\p{Lu}/u.test(text) || isAutocorrectTitleCaseToken(text)) {
    return text;
  }
  return text.toLocaleLowerCase("ru-RU");
}

function normalizeAutocorrectLetterCase(value) {
  return String(value || "").replace(/[\p{L}]+(?:[-'’][\p{L}]+)*/gu, (word) => normalizeAutocorrectTokenCase(word));
}

function capitalizeAutocorrectStart(value) {
  const text = String(value || "").trim();
  const first = text.slice(0, 1);
  if (/^[а-яё]$/u.test(first)) {
    return first.toLocaleUpperCase("ru-RU") + text.slice(1);
  }
  return text;
}

function normalizeAutocorrectReplacementQuotes(value) {
  const text = String(value || "").trim();
  const asciiMatch = text.match(/^["“”]([^"“”]+)["“”]$/u);
  const guillemetMatch = text.match(/^«([^»]+)»$/u);
  const innerRaw = asciiMatch ? asciiMatch[1].trim() : guillemetMatch ? guillemetMatch[1].trim() : "";
  if (!innerRaw || !/[А-Яа-яЁё]/u.test(innerRaw)) {
    return text;
  }
  return `«${capitalizeAutocorrectStart(normalizeAutocorrectLetterCase(innerRaw))}»`;
}

function normalizeAutocorrectReplacement(value) {
  const text = String(value || "")
    .trim()
    .replace(/\s+/gu, " ")
    .trim();
  const quoted = normalizeAutocorrectReplacementQuotes(text);
  if (quoted !== text) {
    return quoted;
  }
  return normalizeAutocorrectLetterCase(text);
}

function escapeRegExp(value) {
  return String(value || "").replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
}

function parseRuleLine(rawLine) {
  const line = String(rawLine || "")
    .replace(/^\uFEFF/u, "")
    .trim();
  if (!line || line.startsWith(";")) {
    return null;
  }
  const delimiter = line.includes("=>") ? "=>" : line.includes("|") ? "|" : "";
  if (!delimiter) {
    return null;
  }
  const splitIndex = line.indexOf(delimiter);
  const sourceRaw = line.slice(0, splitIndex).trim();
  const replacement = normalizeAutocorrectReplacement(line.slice(splitIndex + delimiter.length).trim());
  if (!sourceRaw || !replacement) {
    return null;
  }
  const regex = sourceRaw.includes("(") || sourceRaw.includes("\\");
  const source = regex
    ? sourceRaw
    : normalizeAutocorrectLetterCase(
        sourceRaw.replace(/^[\s,.;:!?…]+|[\s,.;:!?…]+$/gu, "").replace(/\s+/gu, " ").trim(),
      );
  return {
    source,
    replacement,
    wholeWord: !source.includes("(") && !source.includes("\\"),
    regex,
  };
}

function readTranscriptAutocorrectRules(env = process.env, homeDir = require("os").homedir()) {
  const filePath = path.join(getTypeMateDataDir(env, homeDir), "transcript_autocorrect_rules.txt");
  try {
    const stat = fs.statSync(filePath);
    if (rulesCache.path === filePath && rulesCache.mtimeMs === stat.mtimeMs) {
      return rulesCache.rules;
    }
    const content = fs.readFileSync(filePath, "utf8");
    const parsed = [];
    const seen = new Set();
    for (const rawLine of content.split(/\r?\n/u)) {
      const rule = parseRuleLine(rawLine);
      if (!rule) {
        continue;
      }
      const key = `${rule.source}\u0000${rule.replacement}`;
      if (seen.has(key)) {
        continue;
      }
      seen.add(key);
      parsed.push(rule);
    }
    rulesCache = { path: filePath, mtimeMs: stat.mtimeMs, rules: parsed };
    return parsed;
  } catch {
    rulesCache = { path: filePath, mtimeMs: -1, rules: [] };
    return [];
  }
}

function findAutocorrectIssues(text, rules) {
  const source = String(text || "");
  const issues = [];
  for (const rule of rules || []) {
    if (!rule || !rule.source || rule.replacement === undefined) {
      continue;
    }
    if (rule.regex) {
      let pattern;
      try {
        pattern = new RegExp(rule.source, "giu");
      } catch {
        continue;
      }
      let match = pattern.exec(source);
      while (match) {
        const fragment = match[0];
        const replacement = String(rule.replacement).replace(/\$(\d+)/gu, (_, index) => match[Number(index)] || "");
        if (replacement && replacement !== fragment) {
          issues.push({
            start: match.index,
            end: match.index + fragment.length,
            fragment,
            replacement: matchWordCase(fragment, replacement),
          });
        }
        match = pattern.exec(source);
      }
      continue;
    }

    const pattern = new RegExp(
      rule.wholeWord === false
        ? rule.source
        : `(?<![А-Яа-яЁёA-Za-z0-9_])(${escapeRegExp(rule.source)})(?![А-Яа-яЁёA-Za-z0-9_])`,
      "giu",
    );
    let match = pattern.exec(source);
    while (match) {
      const fragment = match[1] || match[0];
      const start = match.index + (match[1] ? match[0].indexOf(match[1]) : 0);
      const replacement = matchWordCase(fragment, rule.replacement);
      if (normalizeYo(replacement) !== normalizeYo(fragment)) {
        issues.push({
          start,
          end: start + fragment.length,
          fragment,
          replacement,
        });
      }
      match = pattern.exec(source);
    }
  }
  return issues;
}

function createAutocorrectProblem(document, line, lineText, issue, baseOffset = 0) {
  const start = baseOffset + issue.start;
  const end = baseOffset + issue.end;
  return {
    kind: PROBLEM_KIND_TEXT_CORRECTION,
    start: { line, character: start },
    end: { line, character: end },
    title: "Опечатка",
    details: `Правило автозамены: «${issue.fragment}».`,
    fragment: issue.fragment,
    rankedFixes: [
      {
        id: "primary",
        label: issue.replacement,
        replacement: issue.replacement,
        start: { line, character: start },
        end: { line, character: end },
        isPreferred: true,
      },
    ],
    documentId: documentProblemDocumentId(document),
    key: [
      PROBLEM_KIND_TEXT_CORRECTION,
      "autocorrect",
      `${line}:${start}-${line}:${end}`,
      issue.fragment,
    ].join("|"),
  };
}

function collectLineTranscriptAutocorrectProblems(document, line, lineText, rules = readTranscriptAutocorrectRules()) {
  if (!rules.length) {
    return [];
  }
  const speech = extractSpeakerSpeech(lineText);
  const problems = [];
  for (const issue of findAutocorrectIssues(speech.text, rules)) {
    problems.push(createAutocorrectProblem(document, line, lineText, issue, speech.offset));
  }
  return problems;
}

function collectDocumentTranscriptAutocorrectProblems(document, rules = readTranscriptAutocorrectRules()) {
  if (!document || typeof document.lineCount !== "number" || !rules.length) {
    return [];
  }
  const problems = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    problems.push(...collectLineTranscriptAutocorrectProblems(document, line, documentLineText(document, line), rules));
  }
  return problems;
}

module.exports = {
  readTranscriptAutocorrectRules,
  findAutocorrectIssues,
  collectLineTranscriptAutocorrectProblems,
  collectDocumentTranscriptAutocorrectProblems,
  createAutocorrectProblem,
  matchWordCase,
  normalizeAutocorrectReplacementQuotes,
  normalizeAutocorrectReplacement,
  normalizeAutocorrectLetterCase,
};
