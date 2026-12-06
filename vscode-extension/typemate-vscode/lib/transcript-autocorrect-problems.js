const fs = require("fs");
const path = require("path");
const { PROBLEM_KIND_TEXT_CORRECTION, documentLineText, documentProblemDocumentId } = require("./problem-shared");
const { extractSpeakerSpeech } = require("./sage-correction-filters");
const { getTypeMateDataDir } = require("./typemate-paths");

let rulesCache = { path: "", revision: "", rules: [] };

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
  const body = line.slice(splitIndex + delimiter.length);
  const options = /\t\[([a-z,]*)\](?:\ttopics=([^\t]*))?$/iu.exec(body);
  const flags = options?.[1] ? options[1].toLowerCase().split(",") : [];
  const replacementText = body.slice(0, options?.index ?? body.length).trim();
  if (!sourceRaw || options?.[2]?.trim() || (!replacementText && !options)) {
    return null;
  }
  const regex = options ? flags.includes("r") : /[()\\]/u.test(sourceRaw);
  const matchCase = flags.includes("c");
  const source = regex
    ? sourceRaw
    : normalizeAutocorrectLetterCase(
        sourceRaw.replace(/^[\s,.;:!?…]+|[\s,.;:!?…]+$/gu, "").replace(/\s+/gu, " ").trim(),
      );
  return {
    source,
    replacement: flags.includes("t") ? replacementText : normalizeAutocorrectReplacement(replacementText),
    wholeWord: flags.length ? flags.includes("w") : !regex,
    regex,
    matchCase,
    preserveCase: flags.length ? flags.includes("p") && !flags.includes("n") : true,
    needle: !regex && !/\s/u.test(source) ? normalizeYo(source) : "",
  };
}

function readTranscriptAutocorrectRules(env = process.env, homeDir = require("os").homedir()) {
  const filePath = path.join(getTypeMateDataDir(env, homeDir), "transcript_autocorrect_rules.txt");
  try {
    const stat = fs.statSync(filePath);
    const revision = `${stat.mtimeMs}:${stat.size}`;
    if (rulesCache.path === filePath && rulesCache.revision === revision) {
      return rulesCache.rules;
    }
    const content = fs.readFileSync(filePath, "utf8");
    const parsed = [];
    const seen = new Set();
    let topicScoped = false;
    for (const rawLine of content.split(/\r?\n/u)) {
      const line = rawLine.trim();
      if (line.startsWith(";#group ")) topicScoped = /\s+topics=\S/u.test(line);
      if (line === ";#endgroup") topicScoped = false;
      if (topicScoped) continue;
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
    rulesCache = { path: filePath, revision, rules: parsed };
    return parsed;
  } catch {
    rulesCache = { path: filePath, revision: "", rules: [] };
    return [];
  }
}

function transcriptAutocorrectRulesRevision() {
  readTranscriptAutocorrectRules();
  return rulesCache.revision;
}

function findAutocorrectIssues(text, rules) {
  const source = String(text || "");
  const normalizedSource = normalizeYo(source);
  const issues = [];
  for (const rule of rules || []) {
    if (!rule?.source || rule.replacement === undefined || (rule.needle && !normalizedSource.includes(rule.needle))) {
      continue;
    }
    let expression = rule.regex ? rule.source : escapeRegExp(rule.source).replace(/\s+/gu, "\\s+");
    if (!rule.regex && !rule.matchCase) expression = expression.replace(/[еёЕЁ]/gu, "[её]");
    if (rule.wholeWord !== false) expression = `(?<![\\p{L}\\p{N}_])(?:${expression})(?![\\p{L}\\p{N}_])`;
    let pattern;
    try {
      pattern = new RegExp(expression, rule.matchCase ? "gu" : "giu");
    } catch {
      continue;
    }
    for (const match of source.matchAll(pattern)) {
      const fragment = match[0];
      if (!fragment) continue;
      let replacement = rule.replacement;
      if (rule.regex) {
        replacement = replacement.replace(/\$(\$|\d+)/gu, (_, index) => index === "$" ? "$" : match[Number(index)] || "");
      }
      if (rule.preserveCase !== false) replacement = matchWordCase(fragment, replacement);
      if (replacement !== fragment) issues.push({ start: match.index, end: match.index + fragment.length, fragment, replacement });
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
  transcriptAutocorrectRulesRevision,
  findAutocorrectIssues,
  collectLineTranscriptAutocorrectProblems,
  collectDocumentTranscriptAutocorrectProblems,
  createAutocorrectProblem,
  matchWordCase,
  normalizeAutocorrectReplacementQuotes,
  normalizeAutocorrectReplacement,
  normalizeAutocorrectLetterCase,
};
