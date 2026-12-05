const { comparePositions, documentProblemDocumentId } = require("./problem-shared");

let navigationConfig = {
  shouldHideTypeMateAuxiliaryStatus: () => false,
  scheduleDocumentDecorationsUpdate: () => {},
  scheduleRepeatedWordDecorationsUpdate: () => {},
  readParticipantNames: () => [],
  getExtensionContext: () => null,
  createStatusBarItem: null,
};

let problemNavigationState = {
  documentId: "",
  problemKey: "",
  navigationHighlightActive: false,
};

let suppressNavigationHighlightClear = 0;

function configureProblemNavigation(config = {}) {
  navigationConfig = { ...navigationConfig, ...config };
}

function getNavigationConfig() {
  return navigationConfig;
}

function getProblemNavigationState() {
  return problemNavigationState;
}

function getNavigatedProblem(problems, editor, state = problemNavigationState) {
  if (!editor || !state.navigationHighlightActive ||
      (state.editor && state.editor !== editor) ||
      state.documentId !== documentProblemDocumentId(editor.document) || !state.problemKey) {
    return null;
  }
  return problems.find((problem) => problem.key === state.problemKey) || null;
}

function setProblemNavigationState(nextState) {
  problemNavigationState = nextState;
}

function resetProblemNavigationStateForDocument(documentId) {
  problemNavigationState = {
    documentId,
    problemKey: "",
    navigationHighlightActive: false,
  };
}

function clearProblemNavigationKey() {
  problemNavigationState.problemKey = "";
  problemNavigationState.navigationHighlightActive = false;
  problemNavigationState.outcome = undefined;
}

function setProblemReviewOutcome(editor, { anchor, feedback }) {
  problemNavigationState.outcome = {
    editor,
    version: editor.document.version,
    caret: editor.selection.active,
    anchor,
    feedback,
  };
}

function getProblemReviewOutcome(editor) {
  const outcome = problemNavigationState.outcome;
  if (!outcome || outcome.editor !== editor || outcome.version !== editor.document.version ||
      !editor.selection?.isEmpty || comparePositions(outcome.caret, editor.selection.active) !== 0) {
    return null;
  }
  return outcome;
}

function isAtProblemReviewEnd(problems, editor, outcome = getProblemReviewOutcome(editor)) {
  if (outcome?.anchor) {
    return !problems.some((problem) => comparePositions(problem.start, outcome.anchor) >= 0);
  }
  const caret = editor?.selection?.isEmpty && editor.selection.active;
  return Boolean(caret && problems.length &&
    problems.every((problem) => comparePositions(problem.end, caret) < 0) &&
    !getNavigatedProblem(problems, editor));
}

function withNavigationSelectionGuard(task) {
  suppressNavigationHighlightClear += 1;
  try {
    return task();
  } finally {
    setImmediate(() => {
      suppressNavigationHighlightClear -= 1;
    });
  }
}

function shouldClearNavigationHighlightOnSelectionChange() {
  return suppressNavigationHighlightClear <= 0;
}

function clearNavigationHighlight() {
  if (!problemNavigationState.navigationHighlightActive) {
    return false;
  }
  problemNavigationState.navigationHighlightActive = false;
  return true;
}

module.exports = {
  configureProblemNavigation,
  getNavigationConfig,
  getProblemNavigationState,
  getNavigatedProblem,
  setProblemNavigationState,
  resetProblemNavigationStateForDocument,
  clearProblemNavigationKey,
  setProblemReviewOutcome,
  getProblemReviewOutcome,
  isAtProblemReviewEnd,
  withNavigationSelectionGuard,
  shouldClearNavigationHighlightOnSelectionChange,
  clearNavigationHighlight,
};
