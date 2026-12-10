const vscode = require("vscode");
const {
  PROBLEM_KIND_REPEATED_WORD,
  PROBLEM_KIND_TEXT_CORRECTION,
  PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_SINGLE_LETTER_WORD,
  comparePositions,
  documentLineText,
  positionIsInsideProblem,
} = require("./problem-shared");
const { createRepeatedWordFixPlan } = require("./repeated-word-problems");
const { createSingleLetterWordFixPlan } = require("./local-text-problems");
const { findProblemAtPosition } = require("./problem-collection");
const { findMisplacedTerminalSeparator } = require("./punctuation-spacing");
const { RUSSIAN_SPELLING_SOURCE, russianSpellingSuggestions } = require("./russian-spelling-problems");

function createDeleteFragmentFixPlan(document, problem) {
  if (!document || !problem || !problem.start || !problem.end) {
    return null;
  }
  if (problem.start.line !== problem.end.line) {
    return null;
  }
  const line = Number(problem.start.line);
  const startCharacter = Number(problem.start.character);
  const endCharacter = Number(problem.end.character);
  if (!Number.isInteger(line) || !Number.isInteger(startCharacter) || !Number.isInteger(endCharacter)) {
    return null;
  }
  if (endCharacter <= startCharacter) {
    return null;
  }

  const lineText = documentLineText(document, line);
  let deleteStart = startCharacter;
  let deleteEnd = endCharacter;
  if (deleteStart > 0 && /\s/u.test(lineText[deleteStart - 1] || "")) {
    while (deleteStart > 0 && /\s/u.test(lineText[deleteStart - 1] || "")) {
      deleteStart -= 1;
    }
  } else {
    while (deleteEnd < lineText.length && /\s/u.test(lineText[deleteEnd] || "")) {
      deleteEnd += 1;
    }
  }

  return {
    start: { line, character: deleteStart },
    end: { line, character: deleteEnd },
    replacement: "",
  };
}

function buildRepeatedWordSuggestions(document, problem) {
  const plan = createRepeatedWordFixPlan(document, problem);
  if (!plan) {
    return [];
  }
  return [
    {
      id: "remove-duplicate",
      label: "Удалить повторное слово",
      replacement: plan.replacement,
      range: new vscode.Range(
        new vscode.Position(plan.start.line, plan.start.character),
        new vscode.Position(plan.end.line, plan.end.character),
      ),
      isPreferred: true,
    },
  ];
}

function buildSingleLetterWordSuggestions(document, problem) {
  const plan = createSingleLetterWordFixPlan(document, problem);
  if (!plan) {
    return [];
  }
  const fragment = String((problem && (problem.fragment || problem.word)) || "").trim() || "букву";
  return [
    {
      id: "delete-single-letter",
      label: `Удалить «${fragment}»`,
      replacement: plan.replacement,
      range: new vscode.Range(
        new vscode.Position(plan.start.line, plan.start.character),
        new vscode.Position(plan.end.line, plan.end.character),
      ),
      isPreferred: true,
    },
  ];
}

function resolveTextCorrectionFixRange(problem, item) {
  const start = (item && item.start) || (problem && problem.start);
  const end = (item && item.end) || (problem && problem.end) || start;
  if (!start || !end || !Number.isInteger(start.line) || !Number.isInteger(start.character)) {
    return null;
  }
  if (!Number.isInteger(end.line) || !Number.isInteger(end.character)) {
    return null;
  }
  try {
    return new vscode.Range(
      new vscode.Position(start.line, start.character),
      new vscode.Position(end.line, end.character),
    );
  } catch {
    return null;
  }
}

function buildTextCorrectionSuggestions(problem, document) {
  const ranked = Array.isArray(problem && problem.rankedFixes) ? problem.rankedFixes : [];
  if (problem?.source === RUSSIAN_SPELLING_SOURCE) {
    const { start, end } = problem;
    if (document && documentLineText(document, start.line).slice(start.character, end.character) !== problem.fragment) {
      return [];
    }
    if (!ranked.length) {
      const range = new vscode.Range(start.line, start.character, end.line, end.character);
      return russianSpellingSuggestions(problem.fragment).map((fix) => ({
        ...fix,
        id: `spelling:${fix.replacement}`,
        label: fix.replacement,
        range,
      }));
    }
  }
  const suggestions = [];
  const seen = new Set();
  if (ranked.length) {
    ranked.forEach((item, index) => {
      const range = resolveTextCorrectionFixRange(problem, item);
      if (!range) {
        return;
      }
      if (typeof item.replacement !== "string") {
        return;
      }
      const replacement = item.replacement;
      const label = String(item.label || replacement || "").trim();
      const dedupeKey = `${range.start.line}:${range.start.character}:${range.end.character}:${replacement}`;
      if (seen.has(dedupeKey)) {
        return;
      }
      seen.add(dedupeKey);
      suggestions.push({
        id: item.id || `fix-${index}`,
        label: label || (replacement ? replacement : "удалить"),
        replacement,
        range,
        isPreferred: item.isPreferred === true || index === 0,
      });
    });
  } else {
    const legacy = Array.isArray(problem && problem.suggestions) ? problem.suggestions : [];
    legacy.forEach((item, index) => {
      if (!item || !item.range || item.replacement === undefined || item.replacement === null) {
        return;
      }
      suggestions.push({
        id: item.id || `suggestion-${index}`,
        label: item.label || item.replacement || "",
        replacement: item.replacement,
        range: item.range,
        isPreferred: index === 0,
      });
    });
  }

  if (document && !suggestions.some((item) => item.replacement === "")) {
    const plan = createDeleteFragmentFixPlan(document, problem);
    const fragment = String((problem && problem.fragment) || "").trim();
    // Delete is useful for repeats / stray letters; don't clutter every Sage fix menu.
    const allowDelete =
      problem &&
      (problem.kind === PROBLEM_KIND_REPEATED_WORD ||
        problem.kind === PROBLEM_KIND_SINGLE_LETTER_WORD ||
        looksLikeDeletableNoiseFragment(fragment, problem));
    if (plan && fragment && allowDelete) {
      suggestions.push({
        id: "delete-word",
        label: `Удалить «${fragment}»`,
        replacement: "",
        range: new vscode.Range(
          new vscode.Position(plan.start.line, plan.start.character),
          new vscode.Position(plan.end.line, plan.end.character),
        ),
        isPreferred: false,
      });
    }
  }
  return suggestions.filter((item) => item && item.label && item.replacement !== undefined && item.replacement !== null && item.range);
}

function looksLikeDeletableNoiseFragment(fragment, problem) {
  const text = String(fragment || "").trim();
  if (!text) {
    return false;
  }
  // Single-letter junk already has its own suggestion path; keep a narrow fallback.
  if ([...text].length === 1 && /[A-Za-zА-Яа-яЁё]/u.test(text)) {
    return true;
  }
  const replacement = String((problem && problem.replacement) || "").trim();
  if (!replacement && problem && problem.kind === PROBLEM_KIND_TEXT_CORRECTION) {
    return true;
  }
  return false;
}

function buildParagraphPunctuationSuggestions(document, problem) {
  if (!document || !problem || problem.kind !== PROBLEM_KIND_PARAGRAPH_PUNCTUATION) {
    return [];
  }
  const line = Number(problem.start && problem.start.line);
  if (!Number.isInteger(line)) {
    return [];
  }
  const lineText = documentLineText(document, line);
  const trimmedEnd = lineText.replace(/\s+$/u, "");
  if (!trimmedEnd) {
    return [];
  }
  const misplaced = findMisplacedTerminalSeparator(lineText);
  if (misplaced) {
    return [{
      id: "remove-terminal-separator",
      label: "Убрать лишний знак перед концом абзаца",
      replacement: "",
      range: new vscode.Range(new vscode.Position(line, misplaced.start), new vscode.Position(line, misplaced.separatorEnd)),
      isPreferred: true,
    }];
  }
  const lastChar = trimmedEnd.slice(-1);
  if (/[.!?…]/u.test(lastChar)) {
    return [];
  }
  const end = new vscode.Position(line, trimmedEnd.length);
  const trailingSeparators = /[,:;]+$/u.exec(trimmedEnd);
  const start = trailingSeparators ? new vscode.Position(line, trailingSeparators.index) : end;
  const keepExistingEnd = trailingSeparators && /[.!?…]$/u.test(trimmedEnd.slice(0, trailingSeparators.index));
  return [
    {
      id: keepExistingEnd ? "remove-trailing-separator" : "append-period",
      label: keepExistingEnd ? "Убрать лишний знак в конце абзаца" : "Поставить точку в конце абзаца",
      replacement: keepExistingEnd ? "" : ".",
      range: new vscode.Range(start, end),
      isPreferred: true,
    },
  ];
}

function buildProblemSuggestions(document, problem) {
  if (!problem) {
    return [];
  }
  if (problem.kind === PROBLEM_KIND_REPEATED_WORD) {
    return buildRepeatedWordSuggestions(document, problem);
  }
  if (problem.kind === PROBLEM_KIND_SINGLE_LETTER_WORD) {
    return buildSingleLetterWordSuggestions(document, problem);
  }
  if (problem.kind === PROBLEM_KIND_TEXT_CORRECTION) {
    return buildTextCorrectionSuggestions(problem, document);
  }
  if (problem.kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION) {
    return buildParagraphPunctuationSuggestions(document, problem);
  }
  return [];
}

function canFixProblemWithSuggestions(document, problem) {
  return buildProblemSuggestions(document, problem).length > 0;
}

function getPreferredProblemSuggestion(problem) {
  const suggestions = Array.isArray(problem && problem.suggestions) ? problem.suggestions : [];
  if (suggestions.length) {
    return suggestions.find((item) => item.isPreferred) || suggestions[0] || null;
  }
  const built = buildTextCorrectionSuggestions(problem);
  return built.find((item) => item.isPreferred) || built[0] || null;
}

async function applyProblemSuggestion(editor, problem, suggestionId) {
  if (!editor || !problem) {
    return false;
  }
  const suggestions = buildProblemSuggestions(editor.document, problem);
  const suggestion = suggestionId
    ? suggestions.find((item) => item.id === suggestionId)
    : getPreferredProblemSuggestion({ suggestions });
  if (!suggestion || !suggestion.range) {
    return false;
  }
  return editor.edit((editBuilder) => {
    editBuilder.replace(suggestion.range, suggestion.replacement);
  });
}

function problemWithinParagraph(problem, paragraph) {
  if (!problem || !paragraph) {
    return false;
  }
  return problem.start.line >= paragraph.startLine && problem.end.line <= paragraph.endLine;
}

function isQuickFixCandidateLeftOfCaret(problem, caret) {
  if (!problem || !caret) {
    return false;
  }
  if (positionIsInsideProblem(caret, problem)) {
    return true;
  }
  return comparePositions(problem.end, caret) <= 0;
}

function isSpellCheckCandidateAtCaret(problem, caret) {
  return isQuickFixCandidateLeftOfCaret(problem, caret);
}

function isQuickFixKind(problem) {
  return (
    problem &&
    (problem.kind === PROBLEM_KIND_TEXT_CORRECTION ||
      problem.kind === PROBLEM_KIND_REPEATED_WORD ||
      problem.kind === PROBLEM_KIND_SINGLE_LETTER_WORD ||
      problem.kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION)
  );
}

function findNearestProblemLeftOfCaret(problems, caret, paragraph, options = {}) {
  const { kinds = null, document = null, fixableOnly = false } = options;
  let best = null;
  for (const problem of problems || []) {
    if (kinds && !kinds.includes(problem.kind)) {
      continue;
    }
    if (paragraph && !problemWithinParagraph(problem, paragraph)) {
      continue;
    }
    if (!isQuickFixCandidateLeftOfCaret(problem, caret)) {
      continue;
    }
    if (fixableOnly && document && !canFixProblemWithSuggestions(document, problem)) {
      continue;
    }
    if (!best || comparePositions(problem.start, best.start) > 0) {
      best = problem;
    }
  }
  return best;
}

function findNearestFixableProblemLeftOfCaret(document, problems, caret, paragraph) {
  return findNearestProblemLeftOfCaret(problems, caret, paragraph, {
    document,
    fixableOnly: true,
  });
}

function findNearestFixableProblemForCaret(document, problems, caret) {
  if (!caret) {
    return null;
  }
  let problem = findProblemAtPosition(problems, caret);
  if (!problem && caret.character > 0) {
    problem = findProblemAtPosition(problems, {
      line: caret.line,
      character: caret.character - 1,
    });
  }
  if (problem && document && canFixProblemWithSuggestions(document, problem)) {
    return problem;
  }
  return findNearestProblemLeftOfCaret(problems, caret, null, {
    document,
    fixableOnly: true,
  });
}

// Resolve the problem a "quick fix" invocation should act on: the nearest
// fixable error the caret sits on or to its left. When the caret is before every
// error (nothing to the left) we wrap to the last fixable error in the document
// so the command is never a no-op while errors exist.
function findQuickFixTarget(document, problems, caret) {
  const nearest = findNearestFixableProblemForCaret(document, problems, caret);
  if (nearest) {
    return nearest;
  }
  let lastFixable = null;
  for (const problem of problems || []) {
    if (document && !canFixProblemWithSuggestions(document, problem)) {
      continue;
    }
    if (!lastFixable || comparePositions(problem.start, lastFixable.start) > 0) {
      lastFixable = problem;
    }
  }
  return lastFixable;
}

function findNearestSpellCheckProblemLeftOfCaret(problems, caret, paragraph) {
  return findNearestProblemLeftOfCaret(problems, caret, paragraph, {
    kinds: [PROBLEM_KIND_TEXT_CORRECTION],
  });
}

function restoreEditorSelectionAfterFix(editor, selectionBefore, editRange, replacementText) {
  if (!editor || !selectionBefore || !editRange) {
    return;
  }
  const removedChars =
    editRange.end.line === editRange.start.line
      ? editRange.end.character - editRange.start.character
      : 0;
  const delta = String(replacementText ?? "").length - removedChars;
  const active = selectionBefore.active;
  const anchor = selectionBefore.anchor;
  const adjust = (position) => {
    if (!position) {
      return position;
    }
    if (editRange.end.line < position.line) {
      return position;
    }
    if (editRange.end.line > position.line) {
      return position;
    }
    if (editRange.end.character > position.character) {
      return position.character <= editRange.start.character ? position : position.with(
        undefined,
        Math.min(position.character, editRange.start.character + String(replacementText ?? "").length),
      );
    }
    return position.with(undefined, position.character + delta);
  };
  editor.selection = new vscode.Selection(adjust(anchor), adjust(active));
}

function attachSuggestionsToProblems(document, problems) {
  return (problems || []).map((problem) => ({
    ...problem,
    suggestions: buildProblemSuggestions(document, problem),
  }));
}

module.exports = {
  buildProblemSuggestions,
  buildRepeatedWordSuggestions,
  buildSingleLetterWordSuggestions,
  buildTextCorrectionSuggestions,
  buildParagraphPunctuationSuggestions,
  createDeleteFragmentFixPlan,
  canFixProblemWithSuggestions,
  getPreferredProblemSuggestion,
  applyProblemSuggestion,
  attachSuggestionsToProblems,
  isQuickFixCandidateLeftOfCaret,
  isQuickFixKind,
  findNearestProblemLeftOfCaret,
  findNearestFixableProblemLeftOfCaret,
  findNearestFixableProblemForCaret,
  findQuickFixTarget,
  findNearestSpellCheckProblemLeftOfCaret,
  restoreEditorSelectionAfterFix,
};
