const vscode = require("vscode");
const { findProseSpacingIssues } = require("./punctuation-spacing");
const {
  PROBLEM_KIND_REPEATED_WORD,
  PROBLEM_KIND_DUPLICATE_SPEAKER,
  PROBLEM_KIND_MISSING_SPEAKER_LABEL,
  PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_UNKNOWN_SPEAKER_NAME,
  PROBLEM_KIND_SINGLE_LETTER_WORD,
  PROBLEM_KIND_TEXT_CORRECTION,
  PROBLEM_SQUIGGLE_UNDERLINE_OFFSET,
  comparePositions,
  positionsEqual,
  pluralRu,
  stableStringHash,
  shouldScanDocument,
  documentLineText,
  documentProblemDocumentId,
  problemRangesIntersect,
  positionIsInsideProblem,
} = require("./problem-shared");
const {
  createRepeatedWordIgnoreSet,
  createRepeatedWordHoverDetails,
  createRepeatedWordPairText,
  findRepeatedWordRanges,
  normalizeRepeatedWord,
} = require("./repeated-word-problems");
const {
  normalizeSpeakerName,
  findDuplicateSpeakerLineRanges,
  createDuplicateSpeakerHoverDetails,
} = require("./duplicate-speaker-problems");
const {
  findParagraphPunctuationIssues,
  createParagraphPunctuationHoverDetails,
} = require("./paragraph-punctuation-problems");
const {
  findMissingSpeakerLabelLineRanges,
  createMissingSpeakerLabelHoverDetails,
} = require("./speaker-markup-problems");
const {
  createKnownSpeakerNameCandidates,
  createKnownSpeakerNameKeySet,
  createSingleLetterWordExceptionSet,
  createSingleLetterWordHoverDetails,
  createUnknownSpeakerNameHoverDetails,
  findSingleLetterWordRanges,
  findUnknownSpeakerNameRanges,
  speakerNameCandidateFromLabel,
} = require("./local-text-problems");

const PARAGRAPH_PUNCTUATION_PROBLEM_COLOR = "rgba(68, 132, 255, 0.95)";
const PARAGRAPH_PUNCTUATION_PROBLEM_BACKGROUND_COLOR = "rgba(68, 132, 255, 0.14)";
const PROBLEM_STATUS_NO_ERRORS_TEXT = "$(check) Замечаний нет";
const PROBLEM_STATUS_NO_ERRORS_TOOLTIP =
  "В этом файле нет открытых замечаний TypeMate.";
const PROBLEM_STATUS_KIND_COLOR = "editor.foreground";
const PROBLEM_STATUS_FRAGMENT_COLOR = "charts.red";
const DISMISSED_PROBLEMS_STORAGE_PREFIX = "typemate.dismissedProblems.v1.";
const DISMISSED_PROBLEMS_MAX_PER_DOCUMENT = 1000;

let problemCollectionConfig = {
  readParticipantNames: () => [],
  readSpeakerLabelExceptionKeys: () => new Set(),
  getSageCorrectionProblems: () => [],
};

function configureProblemCollection(config = {}) {
  problemCollectionConfig = { ...problemCollectionConfig, ...config };
}

function formatProblemStatusBarText(problems, selectedIndex = -1) {
  const count = Array.isArray(problems) ? problems.length : 0;
  if (count <= 0) {
    return "";
  }

  if (selectedIndex >= 0 && selectedIndex < count) {
    return `${selectedIndex + 1}/${count}`;
  }

  return `${count}`;
}

function formatProblemStatusBarTooltip(problems, selectedIndex = -1) {
  const items = Array.isArray(problems) ? problems : [];
  const count = items.length;
  return [
    `${count} ${pluralRu(count, "замечание", "замечания", "замечаний")} в текущем файле.`,
  ].join("\n");
}

function formatNoProblemStatusBarText() {
  return PROBLEM_STATUS_NO_ERRORS_TEXT;
}

function formatNoProblemStatusBarTooltip() {
  return PROBLEM_STATUS_NO_ERRORS_TOOLTIP;
}

function formatProblemResolveTooltip(problem, config) {
  return require("./problem-keybindings").formatProblemResolveTooltip(problem, config);
}

function formatProblemFixTooltip(problem, config) {
  return require("./problem-keybindings").formatProblemFixTooltip(problem, config);
}

function formatProblemNavigatePrevTooltip(config) {
  return require("./problem-keybindings").formatProblemNavigatePrevTooltip(config);
}

function formatProblemNavigateNextTooltip(config) {
  return require("./problem-keybindings").formatProblemNavigateNextTooltip(config);
}

function formatProblemSummary(problem) {
  return `${problem.title} - «${String((problem && problem.fragment) || "")}»`;
}

function formatProblemStatusTitle(problem) {
  const fragment = String((problem && problem.fragment) || "").trim();
  return fragment ? `${problem.title}: ${fragment}` : String((problem && problem.title) || "");
}

function formatProblemStatusBarKind(problem) {
  return String((problem && problem.title) || "");
}

function formatProblemStatusBarFragment(problem) {
  return String((problem && problem.fragment) || "").trim();
}

function createProblemHoverMessage(problem) {
  const fragment = formatProblemStatusBarFragment(problem);
  if (fragment) {
    return `«${fragment}»: ${formatProblemStatusBarKind(problem)}.`;
  }

  return `${formatProblemStatusBarKind(problem)}.`;
}

function findNextProblemAfterPosition(problems, position) {
  const items = sortDocumentProblems(problems || []);
  if (!items.length) {
    return null;
  }

  const next = items.find((problem) => comparePositions(problem.start, position) > 0);
  return next || items[0];
}

function createDocumentProblemOptions(config) {
  const speakerNameCheckEnabled = !config || config.get("speakerNameCheckEnabled", true);
  const singleLetterWordCheckEnabled = !config || config.get("singleLetterWordCheckEnabled", true);
  return {
    repeatedWordHighlightEnabled: !config || config.get("repeatedWordHighlightEnabled", true),
    duplicateSpeakerHighlightEnabled: !config || config.get("duplicateSpeakerHighlightEnabled", true),
    paragraphPunctuationCheckEnabled: !config || config.get("paragraphPunctuationCheckEnabled", true),
    speakerNameCheckEnabled,
    singleLetterWordCheckEnabled,
    participantNames: speakerNameCheckEnabled ? safeReadParticipantNames() : [],
    speakerLabelExceptionKeys: speakerNameCheckEnabled ? safeReadSpeakerLabelExceptionKeys() : new Set(),
    singleLetterWordExceptions: config ? config.get("singleLetterWordExceptions", []) : [],
    sageCorrectionEnabled: !config || config.get("sageCorrectionEnabled", true),
    ignorePairs: config
      ? createRepeatedWordIgnoreSet(config.get("repeatedWordIgnorePairs", []))
      : createRepeatedWordIgnoreSet([]),
  };
}

function safeReadParticipantNames() {
  try {
    const names = problemCollectionConfig.readParticipantNames();
    return Array.isArray(names) ? names : [];
  } catch {
    return [];
  }
}

function safeReadSpeakerLabelExceptionKeys() {
  try {
    const keys = problemCollectionConfig.readSpeakerLabelExceptionKeys();
    return keys instanceof Set ? keys : new Set(keys || []);
  } catch {
    return new Set();
  }
}

function collectDocumentProblems(document, options = {}) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const problems = [];
  if (!shouldScanDocument(document)) {
    return problems;
  }

  // The caller keeps one version of each line for the same dictionary and
  // rule settings. Match by index as well as text because ranges are absolute.
  const { lineCache } = options;
  if (lineCache) {
    lineCache.length = document.lineCount;
    for (let line = 0; line < document.lineCount; line += 1) {
      const text = documentLineText(document, line);
      if (lineCache[line]?.text !== text) lineCache[line] = { text };
    }
  }

  if (options.repeatedWordHighlightEnabled !== false) {
    const ignorePairs =
      options.ignorePairs instanceof Set ? options.ignorePairs : createRepeatedWordIgnoreSet(options.ignorePairs || []);
    findRepeatedWordRanges(document, { ignorePairs, lineCache }).forEach((match) => {
      problems.push(createRepeatedWordProblem(match, document));
    });
  }

  if (options.duplicateSpeakerHighlightEnabled !== false) {
    findDuplicateSpeakerLineRanges(document).forEach((match) => {
      problems.push(createDuplicateSpeakerProblem(match, document));
    });
    findMissingSpeakerLabelLineRanges(document).forEach((match) => {
      problems.push(createMissingSpeakerLabelProblem(match, document));
    });
  }

  if (options.paragraphPunctuationCheckEnabled !== false) {
    findParagraphPunctuationIssues(document).forEach((match) => {
      problems.push(createParagraphPunctuationProblem(match, document));
    });
    for (let line = 0; line < document.lineCount; line += 1) {
      const cached = lineCache?.[line];
      const text = cached?.text ?? documentLineText(document, line);
      const spacing = cached?.spacing ?? findProseSpacingIssues(text);
      if (cached) cached.spacing = spacing;
      for (const issue of spacing) {
        const start = { line, character: issue.start };
        const end = { line, character: issue.end };
        const fragment = text.slice(issue.start, issue.end);
        const match = { start, end, fragment, replacement: issue.replacement };
        problems.push({
          ...match,
          kind: PROBLEM_KIND_TEXT_CORRECTION,
          source: "Пунктуация TypeMate",
          title: issue.title,
          details: issue.title,
          documentId: documentProblemDocumentId(document),
          key: createProblemKey(PROBLEM_KIND_TEXT_CORRECTION, match, document),
          suggestions: [{
            id: "fix-prose-spacing",
            label: issue.label,
            replacement: issue.replacement,
            range: new vscode.Range(new vscode.Position(line, issue.start), new vscode.Position(line, issue.end)),
            isPreferred: true,
          }],
        });
      }
    }
  }

  if (options.speakerNameCheckEnabled === true) {
    const knownNameKeys =
      options.knownNameKeys instanceof Set
        ? options.knownNameKeys
        : createKnownSpeakerNameKeySet(options.participantNames || []);
    const knownNameCandidates = Array.isArray(options.knownNameCandidates)
      ? options.knownNameCandidates
      : createKnownSpeakerNameCandidates(options.participantNames || []);
    findUnknownSpeakerNameRanges(document, {
      knownNameKeys,
      knownNameCandidates,
      participantNames: options.participantNames || [],
      speakerLabelExceptionKeys: options.speakerLabelExceptionKeys,
      speakerLabelExceptions: options.speakerLabelExceptions || [],
    }).forEach((match) => {
      problems.push(createUnknownSpeakerNameProblem(match, document));
    });
  }

  if (options.singleLetterWordCheckEnabled !== false) {
    const allowedWords =
      options.singleLetterWordAllowedWords instanceof Set
        ? options.singleLetterWordAllowedWords
        : createSingleLetterWordExceptionSet(options.singleLetterWordExceptions || []);
    findSingleLetterWordRanges(document, { allowedWords, lineCache }).forEach((match) => {
      problems.push(createSingleLetterWordProblem(match, document));
    });
  }

  if (options.sageCorrectionEnabled !== false) {
    const sageProblems = safeGetSageCorrectionProblems(document, options);
    if (sageProblems.length) {
      problems.push(...sageProblems);
    }
  }

  return sortDocumentProblems(problems);
}

function safeGetSageCorrectionProblems(document, options) {
  try {
    const problems = problemCollectionConfig.getSageCorrectionProblems(document, options);
    return Array.isArray(problems) ? problems : [];
  } catch {
    return [];
  }
}

function createRepeatedWordProblem(match, document) {
  return {
    ...match,
    kind: PROBLEM_KIND_REPEATED_WORD,
    title: "Возможный повтор слов",
    details: createRepeatedWordHoverDetails(match),
    fragment: createRepeatedWordPairText(match),
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_REPEATED_WORD, match, document),
  };
}

function createDuplicateSpeakerProblem(match, document) {
  const speakerName = String((match && match.speakerName) || "").trim();
  return {
    ...match,
    kind: PROBLEM_KIND_DUPLICATE_SPEAKER,
    title: "Повтор имени говорящего",
    details: createDuplicateSpeakerHoverDetails(match),
    fragment: speakerName,
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_DUPLICATE_SPEAKER, match, document),
  };
}

function createMissingSpeakerLabelProblem(match, document) {
  const preview = String((match && match.preview) || "").trim();
  return {
    ...match,
    kind: PROBLEM_KIND_MISSING_SPEAKER_LABEL,
    title: "Нет имени в начале абзаца",
    details: createMissingSpeakerLabelHoverDetails(match),
    fragment: preview,
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_MISSING_SPEAKER_LABEL, match, document),
  };
}

function createParagraphPunctuationProblem(match, document) {
  const word = String((match && match.word) || "").trim();
  return {
    ...match,
    kind: PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
    title: "Абзац заканчивается некорректно",
    details: createParagraphPunctuationHoverDetails(match),
    fragment: word,
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_PARAGRAPH_PUNCTUATION, match, document),
  };
}

function createUnknownSpeakerNameProblem(match, document) {
  const name = String((match && (match.nameCandidate || match.labelName)) || "").trim();
  return {
    ...match,
    kind: PROBLEM_KIND_UNKNOWN_SPEAKER_NAME,
    title: "Проверьте имя участника",
    details: createUnknownSpeakerNameHoverDetails(match),
    fragment: name,
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_UNKNOWN_SPEAKER_NAME, match, document),
  };
}

function createSingleLetterWordProblem(match, document) {
  const word = String((match && match.word) || "").trim();
  return {
    ...match,
    kind: PROBLEM_KIND_SINGLE_LETTER_WORD,
    title: "Лишняя одиночная буква",
    details: createSingleLetterWordHoverDetails(match),
    fragment: word,
    documentId: documentProblemDocumentId(document),
    key: createProblemKey(PROBLEM_KIND_SINGLE_LETTER_WORD, match, document),
  };
}

function createProblemKey(kind, match, document) {
  const start = match && match.start ? match.start : { line: 0, character: 0 };
  const end = match && match.end ? match.end : start;
  const lineText = documentLineText(document, start.line);
  let identity = "";

  if (kind === PROBLEM_KIND_REPEATED_WORD) {
    identity = [
      normalizeRepeatedWord((match && match.previousWord) || ""),
      normalizeRepeatedWord((match && match.word) || ""),
    ].join(" ");
  } else if (kind === PROBLEM_KIND_DUPLICATE_SPEAKER) {
    identity = normalizeSpeakerName((match && match.speakerName) || "");
  } else if (kind === PROBLEM_KIND_MISSING_SPEAKER_LABEL) {
    identity = normalizeRepeatedWord((match && (match.preview || match.lineText)) || "");
  } else if (kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION) {
    identity = normalizeRepeatedWord((match && match.word) || "");
  } else if (kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    const speakerName = match && (match.nameCandidate || match.labelName);
    identity = normalizeSpeakerName(speakerNameCandidateFromLabel(speakerName || ""));
  } else if (kind === PROBLEM_KIND_SINGLE_LETTER_WORD) {
    identity = normalizeRepeatedWord((match && match.word) || "");
  } else if (kind === PROBLEM_KIND_TEXT_CORRECTION) {
    identity = normalizeRepeatedWord((match && (match.fragment || match.replacement)) || "");
  }

  return [
    kind,
    `${start.line}:${start.character}-${end.line}:${end.character}`,
    identity,
    stableStringHash(lineText),
  ].join("|");
}

function sortDocumentProblems(problems) {
  return (problems || []).slice().sort((left, right) => comparePositions(left.start, right.start));
}

function filterDismissedProblems(problems, dismissedKeys) {
  const dismissed = dismissedKeys instanceof Set ? dismissedKeys : new Set(dismissedKeys || []);
  return (problems || []).filter((problem) => !dismissed.has(problem.key) && !dismissed.has(problem.legacyKey));
}

function findProblemAtPosition(problems, position) {
  return findProblemForRange(problems, position);
}

function findProblemForRange(problems, range) {
  let match = null;
  for (const problem of problems || []) {
    if (!problemIntersectsRange(problem, range)) {
      continue;
    }
    if (!match || (comparePositions(problem.start, match.start) >= 0 &&
        comparePositions(problem.end, match.end) <= 0 &&
        (!positionsEqual(problem.start, match.start) || !positionsEqual(problem.end, match.end)))) {
      match = problem;
    }
  }
  return match;
}

function findNextDisplayProblem(problems, editor, position) {
  return findNextProblemAfterPosition(problems, position);
}

function resolveDisplayProblem(problems, editor, navigationState = { documentId: "", problemKey: "" }) {
  const items = Array.isArray(problems) ? problems : [];
  if (!items.length || !editor) {
    return null;
  }

  const documentId = documentProblemDocumentId(editor.document);
  if (
    navigationState.navigationHighlightActive &&
    navigationState.documentId === documentId &&
    navigationState.problemKey
  ) {
    const fromState = items.find((problem) => problem.key === navigationState.problemKey);
    if (fromState) {
      return fromState;
    }
  }

  const atCursor = findProblemForRange(items, editor.selection);
  if (atCursor) {
    return atCursor;
  }

  const position = editor.selection && editor.selection.active ? editor.selection.active : { line: 0, character: 0 };
  return findNextDisplayProblem(items, editor, position);
}

function problemIntersectsRange(problem, range) {
  if (!range || !problem || !problem.start || !problem.end) {
    return false;
  }

  const start = range.start || range;
  const end = range.end || start;
  if (positionsEqual(start, end)) {
    return positionIsInsideProblem(start, problem);
  }

  return comparePositions(start, problem.end) < 0 && comparePositions(end, problem.start) > 0;
}

function pruneDismissedProblemKeysForChanges(keys, changes) {
  const values = Array.isArray(keys) ? keys.filter((value) => typeof value === "string" && value.trim()) : [];
  if (!values.length || !Array.isArray(changes) || !changes.length) {
    return values;
  }

  return values.filter((key) => {
    const range = parseProblemKeyRange(key);
    if (!range) {
      return true;
    }

    return !changes.some((change) => problemKeyRangeTouchesChange(range, change));
  });
}

function parseProblemKeyRange(key) {
  const parts = String(key || "").split("|");
  if (parts.length < 2) {
    return null;
  }

  const match = parts[1].match(/^(\d+):(\d+)-(\d+):(\d+)$/u);
  if (!match) {
    return null;
  }

  return {
    start: { line: Number(match[1]), character: Number(match[2]) },
    end: { line: Number(match[3]), character: Number(match[4]) },
  };
}

function problemKeyRangeTouchesChange(problemRange, change) {
  if (!problemRange || !change || !change.range) {
    return false;
  }

  const changeStart = change.range.start || {};
  const changeEnd = change.range.end || changeStart;
  const touchedStartLine = Math.min(Number(changeStart.line) || 0, Number(changeEnd.line) || 0);
  const touchedEndLine = Math.max(Number(changeStart.line) || 0, Number(changeEnd.line) || 0);

  return problemRange.start.line <= touchedEndLine && problemRange.end.line >= touchedStartLine;
}

function createProblemSquiggleTextDecoration(color, underlineOffset = PROBLEM_SQUIGGLE_UNDERLINE_OFFSET) {
  return [
    `underline wavy ${color}`,
    `text-underline-offset: ${underlineOffset}`,
    "text-decoration-skip-ink: none",
  ].join("; ");
}

function createProblemRange(problem) {
  return new vscode.Range(
    new vscode.Position(problem.start.line, problem.start.character),
    new vscode.Position(problem.end.line, problem.end.character),
  );
}

function createProblemDecorationOptions(matches) {
  return (matches || []).map((match) => ({
    range: createProblemRange(match),
  }));
}

function createParagraphPunctuationDecorationOptions(paragraphProblems) {
  return createProblemDecorationOptions(paragraphProblems);
}

function splitProblemRangeHalves(problem) {
  const start = problem && problem.start;
  const end = (problem && problem.end) || start;
  if (!start || !end || start.line !== end.line) {
    return { canSplit: false, left: problem, right: problem };
  }

  const length = end.character - start.character;
  if (length <= 1) {
    return { canSplit: false, left: problem, right: problem };
  }

  const midCharacter = start.character + Math.floor(length / 2);
  return {
    canSplit: true,
    left: {
      start,
      end: { line: start.line, character: midCharacter },
    },
    right: {
      start: { line: start.line, character: midCharacter },
      end,
    },
  };
}

module.exports = {
  PARAGRAPH_PUNCTUATION_PROBLEM_COLOR,
  PARAGRAPH_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
  PROBLEM_STATUS_NO_ERRORS_TEXT,
  PROBLEM_STATUS_NO_ERRORS_TOOLTIP,
  PROBLEM_STATUS_KIND_COLOR,
  PROBLEM_STATUS_FRAGMENT_COLOR,
  DISMISSED_PROBLEMS_STORAGE_PREFIX,
  DISMISSED_PROBLEMS_MAX_PER_DOCUMENT,
  configureProblemCollection,
  formatProblemStatusBarText,
  formatProblemStatusBarTooltip,
  formatNoProblemStatusBarText,
  formatNoProblemStatusBarTooltip,
  formatProblemResolveTooltip,
  formatProblemFixTooltip,
  formatProblemNavigatePrevTooltip,
  formatProblemNavigateNextTooltip,
  formatProblemSummary,
  formatProblemStatusTitle,
  formatProblemStatusBarKind,
  formatProblemStatusBarFragment,
  createProblemHoverMessage,
  findNextProblemAfterPosition,
  createDocumentProblemOptions,
  collectDocumentProblems,
  createUnknownSpeakerNameProblem,
  createSingleLetterWordProblem,
  safeGetSageCorrectionProblems,
  createProblemKey,
  sortDocumentProblems,
  filterDismissedProblems,
  findProblemAtPosition,
  findProblemForRange,
  resolveDisplayProblem,
  problemIntersectsRange,
  positionIsInsideProblem,
  pruneDismissedProblemKeysForChanges,
  createProblemSquiggleTextDecoration,
  createProblemRange,
  createProblemDecorationOptions,
  createParagraphPunctuationDecorationOptions,
  splitProblemRangeHalves,
  problemRangesIntersect,
};
