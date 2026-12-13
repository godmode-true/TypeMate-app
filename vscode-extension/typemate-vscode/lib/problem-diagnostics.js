const vscode = require("vscode");
const { createProblemRange, formatProblemSummary } = require("./problems");
function createProblemDiagnostic(problem) {
  const range = createProblemRange(problem);
  const message = formatProblemSummary(problem);
  const diagnostic = new vscode.Diagnostic(range, message, vscode.DiagnosticSeverity.Warning);
  diagnostic.source = "TypeMate";
  diagnostic.code = String((problem && problem.kind) || "typemate");
  return diagnostic;
}

module.exports = { createProblemDiagnostic };
