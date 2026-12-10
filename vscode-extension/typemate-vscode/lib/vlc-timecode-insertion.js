const fs = require("node:fs");
const path = require("node:path");
const vscode = require("vscode");
const { getTypeMateDataDir } = require("./typemate-paths");
const { takeNextRequest } = require("./request-mailbox");
const { createVlcTimecodeInsertionPlan } = require("./adjacent-timecodes");
const { applyDocumentReplacePlan, enqueueTypingCorrectionTask } = require("./typing-corrections");

const TIMECODE_INSERT_REQUEST_MAX_AGE_MS = 1500;

function readTimecodeRequest(file) {
  try {
    const [requestedAt, timecode] = fs.readFileSync(file, "utf8").replace(/^\uFEFF/u, "").trim().split("|");
    const age = Date.now() - Number(requestedAt);
    return age >= 0 && age <= TIMECODE_INSERT_REQUEST_MAX_AGE_MS && timecode ? timecode : null;
  } catch {
    return null;
  }
}

async function insertVlcTimecode() {
  const editor = vscode.window.activeTextEditor;
  const requestPath = path.join(getTypeMateDataDir(), "vscode-timecode-insert.txt");
  const timecode = takeNextRequest(requestPath, readTimecodeRequest);
  if (!timecode) return false;

  const applied = await enqueueTypingCorrectionTask(() => applyVlcTimecode(editor, timecode));
  if (!applied && editor && editor === vscode.window.activeTextEditor) {
    vscode.window.setStatusBarMessage("TypeMate: поставьте курсор в рабочий текст и повторите вставку таймкода.", 3000);
  }
  return applied;
}

async function applyVlcTimecode(editor, timecode) {
  if (!editor || editor !== vscode.window.activeTextEditor || vscode.window.state?.focused === false ||
      editor.selections.length !== 1 || !editor.selection.isSingleLine) {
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
