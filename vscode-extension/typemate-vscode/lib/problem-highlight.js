const vscode = require("vscode");
const { createProblemRange } = require("./problems");
const { PROBLEM_KIND_PARAGRAPH_PUNCTUATION, lineTrimEndIndex } = require("./problem-shared");

let currentProblemDecorationType = null;

function createNavigationHighlightRange(document, problem) {
  const range = createProblemRange(problem);
  if (!document || !problem || problem.kind !== PROBLEM_KIND_PARAGRAPH_PUNCTUATION) {
    return range;
  }

  const line = problem.start.line;
  const lineText = document.lineAt(line).text;
  const trimmedEnd = lineTrimEndIndex(lineText);
  if (trimmedEnd <= problem.start.character) {
    return range;
  }

  return new vscode.Range(
    new vscode.Position(line, problem.start.character),
    new vscode.Position(line, trimmedEnd),
  );
}

function setCurrentProblemHighlight(editor, problem) {
  if (!editor || !problem) {
    clearCurrentProblemHighlight();
    return;
  }
  const decorationType = ensureCurrentProblemDecorationType();
  const range = createNavigationHighlightRange(editor.document, problem);
  for (const visibleEditor of vscode.window.visibleTextEditors || []) {
    visibleEditor.setDecorations(decorationType, visibleEditor === editor ? [range] : []);
  }
}

function ensureCurrentProblemDecorationType() {
  if (!currentProblemDecorationType) {
    currentProblemDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      backgroundColor: "rgba(255, 208, 56, 0.52)",
      border: "2px solid rgba(255, 208, 56, 0.98)",
      borderRadius: "2px",
      overviewRulerColor: "rgba(255, 208, 56, 0.98)",
      overviewRulerLane: vscode.OverviewRulerLane.Center,
    });
  }
  return currentProblemDecorationType;
}

function clearCurrentProblemHighlight(editors = vscode.window.visibleTextEditors || []) {
  if (!currentProblemDecorationType) {
    return;
  }
  for (const editor of editors) {
    editor.setDecorations(currentProblemDecorationType, []);
  }
}

function disposeProblemHighlight() {
  clearCurrentProblemHighlight();
  if (currentProblemDecorationType) {
    currentProblemDecorationType.dispose();
    currentProblemDecorationType = null;
  }
}

module.exports = {
  setCurrentProblemHighlight,
  clearCurrentProblemHighlight,
  disposeProblemHighlight,
  createNavigationHighlightRange,
};
