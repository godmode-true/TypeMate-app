const vscode = require("vscode");
const { createProblemRange, formatProblemSummary } = require("./problems");
const { filterVisibleDocumentProblems } = require("./paragraph-punctuation-problems");

let diagnosticCollection = null;

function createProblemDiagnostic(problem) {
  const range = createProblemRange(problem);
  const message = formatProblemSummary(problem);
  const diagnostic = new vscode.Diagnostic(range, message, vscode.DiagnosticSeverity.Warning);
  diagnostic.source = "TypeMate";
  diagnostic.code = String((problem && problem.kind) || "typemate");
  return diagnostic;
}

function registerProblemDiagnostics(context) {
  if (!context) {
    return null;
  }
  if (!diagnosticCollection) {
    diagnosticCollection = vscode.languages.createDiagnosticCollection("typemate");
    context.subscriptions.push(diagnosticCollection);
  }
  return diagnosticCollection;
}

function syncProblemDiagnostics(document, problems) {
  if (!diagnosticCollection || !document || document.isClosed) {
    return;
  }
  const items = visibleDiagnosticProblems(document, problems);
  const diagnostics = items.map((problem) => createProblemDiagnostic(problem));
  diagnosticCollection.set(document.uri, diagnostics);
}

function visibleDiagnosticProblems(document, problems) {
  const items = Array.isArray(problems) ? problems : [];
  const editor = vscode.window && vscode.window.activeTextEditor;
  if (!editor || editor.document !== document) {
    return items;
  }
  return filterVisibleDocumentProblems(items, editor);
}

function clearProblemDiagnostics(document) {
  if (!diagnosticCollection || !document) {
    return;
  }
  diagnosticCollection.delete(document.uri);
}

function disposeProblemDiagnostics() {
  if (diagnosticCollection) {
    diagnosticCollection.dispose();
    diagnosticCollection = null;
  }
}

module.exports = {
  registerProblemDiagnostics,
  syncProblemDiagnostics,
  clearProblemDiagnostics,
  disposeProblemDiagnostics,
  createProblemDiagnostic,
  visibleDiagnosticProblems,
};
