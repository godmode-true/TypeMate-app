const vscode = require("vscode");
const {
  PROBLEM_KIND_DUPLICATE_SPEAKER, PROBLEM_KIND_MISSING_SPEAKER_LABEL, PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_UNKNOWN_SPEAKER_NAME, createProblemRange, comparePositions,
} = require("./problems");
const { buildProblemSuggestions } = require("./problem-fix-utils");
const { SAGE_PROBLEM_SOURCE, resolveSageProblemFix, applyProblemReviewEdit } = require("./sage-correction-problems");

// Some diagnostics cover a paragraph. Only the label or its insertion point
// is editable, never the speech that follows it.
function reviewTargetRange(document, problem) {
  const { line } = problem.start;
  if (problem.kind === PROBLEM_KIND_MISSING_SPEAKER_LABEL) {
    return new vscode.Range(line, 0, line, 0);
  }
  if (problem.kind === PROBLEM_KIND_DUPLICATE_SPEAKER) {
    const text = document.lineAt(line).text;
    const start = text.search(/\S/u);
    const end = text.indexOf(":");
    if (start < 0 || end <= start) return new vscode.Range(line, 0, line, 0);
    return new vscode.Range(line, start, line, text.slice(0, end).trimEnd().length);
  }
  return createProblemRange(problem);
}

function reviewSuggestions(document, problem, range) {
  if (problem.source === SAGE_PROBLEM_SOURCE) {
    const fix = resolveSageProblemFix(problem);
    return fix ? [{ ...fix, range }] : [];
  }
  if (problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return [...new Set(problem.nameSuggestions || [])].map((replacement) => ({ range, replacement, requiresSelection: true }));
  }
  // Generic "delete fragment" is a menu fallback, not a proposed correction.
  return buildProblemSuggestions(document, problem).filter((fix) => fix.id !== "delete-word");
}

function inlineRange(range) {
  return range && range.start.line === range.end.line;
}

function plan(document, range, replacement) {
  return { range, replacement, original: document.getText(range) };
}

function createReviewItem(document, problem, id, dictionaryActions) {
  const target = reviewTargetRange(document, problem);
  const { start, end } = target;
  const text = document.lineAt(start.line).text;
  const left = Math.max(0, start.character - 76);
  const right = end.character + (start.character === end.character ? 150 : 76);
  const fragment = inlineRange(target) ? text.slice(start.character, end.character) : problem.fragment;
  const changed = problem.source === SAGE_PROBLEM_SOURCE && fragment !== problem.originalFragment;
  const suggestions = changed ? [] : reviewSuggestions(document, problem, target).filter((fix) =>
    inlineRange(fix.range) && typeof fix.replacement === "string" && !/[\r\n\0]/u.test(fix.replacement));
  const fixes = suggestions.map((fix) => plan(document, fix.range, fix.replacement));
  const punctuation = problem.kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION;
  const missing = problem.kind === PROBLEM_KIND_MISSING_SPEAKER_LABEL;
  const speaker = problem.kind === PROBLEM_KIND_DUPLICATE_SPEAKER || problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME;
  const customRange = punctuation ? fixes[0]?.range : target;
  const custom = !changed && inlineRange(customRange) && (missing || punctuation || fragment)
    ? plan(document, customRange) : undefined;
  const dictionaries = changed ? [] : dictionaryActions(document, problem);
  const row = {
    id, title: problem.title, line: start.line + 1, fragment, changed,
    before: (left ? "…" : "") + text.slice(left, start.character),
    after: text.slice(end.character, right) + (right < text.length ? "…" : ""),
    choices: fixes.map(({ original, replacement }) => ({ original, replacement })),
    automatic: fixes.length === 1 && !suggestions[0].requiresSelection,
    custom: custom?.original,
    customLabel: missing ? "Указать имя" : speaker ? "Изменить имя" : punctuation ? "Свой знак" : "Свой вариант",
    dictionaries: dictionaries.map(({ label, title }) => ({ label, title })),
  };
  return { problem, row, fixes, custom, dictionaries };
}

function customReplacement(item, value) {
  if (!item.custom || typeof value !== "string" || !value.trim() || /[\r\n\0]/u.test(value)) return;
  const { kind } = item.problem;
  if ([PROBLEM_KIND_MISSING_SPEAKER_LABEL, PROBLEM_KIND_DUPLICATE_SPEAKER, PROBLEM_KIND_UNKNOWN_SPEAKER_NAME].includes(kind)) {
    const name = value.trim().replace(/:+$/u, "").trim();
    if (!name || name.includes(":")) return;
    return kind === PROBLEM_KIND_MISSING_SPEAKER_LABEL ? name + ": " : name;
  }
  return value;
}

// A panel only supplies row and choice indexes. The extension owns every
// range, including the whitespace around repeats and zero-width punctuation.
async function applyReviewEdits(document, items, message) {
  const plans = [];
  for (const item of items) {
    const { row, fixes, custom } = item;
    let fix;
    if (message.action === "custom") {
      const replacement = customReplacement(item, message.text);
      if (replacement === undefined || replacement === custom.original) return "Введите свой вариант замены.";
      fix = { ...custom, replacement };
    } else {
      const choice = row.automatic ? 0 : message.choices?.[row.id];
      if (!Number.isInteger(choice) || !fixes[choice]) return `Выберите исправление в строке ${row.line}.`;
      fix = fixes[choice];
    }
    if (document.getText(fix.range) !== fix.original || fix.original === fix.replacement) {
      return "Фрагмент изменился. Проверьте его в тексте.";
    }
    plans.push(fix);
  }
  plans.sort((a, b) => comparePositions(a.range.start, b.range.start));
  const edit = new vscode.WorkspaceEdit();
  let previous;
  for (const { range, replacement } of plans) {
    if (previous && (comparePositions(range.start, previous.end) < 0 || comparePositions(range.start, previous.start) === 0)) {
      return `В строке ${range.start.line + 1} правки пересекаются. Выберите одну из них.`;
    }
    edit.replace(document.uri, range, replacement);
    previous = range;
  }
  if (!await applyProblemReviewEdit(document, edit, plans)) return "Не удалось применить правки. Проверьте доступность файла.";
  return "";
}

module.exports = { createReviewItem, applyReviewEdits, reviewTargetRange };
