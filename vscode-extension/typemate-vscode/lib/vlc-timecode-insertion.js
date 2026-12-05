const fs = require("node:fs");
const path = require("node:path");
const vscode = require("vscode");
const { getTypeMateDataDir } = require("./typemate-paths");
const { takeRequestFile } = require("./request-mailbox");
const { createVlcTimecodeInsertionPlan } = require("./adjacent-timecodes");
const { applyDocumentReplacePlan } = require("./typing-corrections");

const TIMECODE_INSERT_REQUEST_MAX_AGE_MS = 1500;

async function insertVlcTimecode() {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.selections.length !== 1 || !editor.selection.isSingleLine) {
    return false;
  }
  const requestPath = path.join(getTypeMateDataDir(), "vscode-timecode-insert.txt");
  const request = takeRequestFile(requestPath, (file) => fs.readFileSync(file, "utf8").replace(/^\uFEFF/u, "").trim());
  if (!request) {
    return false;
  }
  const [requestedAt, timecode] = request.split("|");
  const age = Date.now() - Number(requestedAt);
  if (!Number.isFinite(age) || age < 0 || age > TIMECODE_INSERT_REQUEST_MAX_AGE_MS || !timecode) {
    return false;
  }

  const { document, selection } = editor;
  const { line, character } = selection.start;
  const mergeAdjacent = vscode.workspace.getConfiguration("typemate").get("formatAdjacentTimecodes", true);
  const plan = createVlcTimecodeInsertionPlan(document.lineAt(line).text, line, character, selection.end.character, timecode, mergeAdjacent);
  if (!plan) {
    return false;
  }
  if (!plan.start) {
    const { line: cursorLine, character: cursorCharacter } = plan.cursor;
    editor.selection = new vscode.Selection(cursorLine, cursorCharacter, cursorLine, cursorCharacter);
    return true;
  }

  const version = document.version;
  return applyDocumentReplacePlan(editor, plan, {
    undoStopBefore: true,
    undoStopAfter: true,
    moveCursor: false,
    afterApplied() {
      if (document.version !== version + 1 || vscode.window.activeTextEditor !== editor) {
        return;
      }
      const target = plan.selection || { start: plan.cursor, end: plan.cursor };
      editor.selection = new vscode.Selection(target.start.line, target.start.character, target.end.line, target.end.character);
    },
  });
}

module.exports = { insertVlcTimecode };
