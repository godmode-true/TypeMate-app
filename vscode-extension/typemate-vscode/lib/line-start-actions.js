const vscode = require("vscode");
const { rejectSpeakerInput } = require("./speaker-input-guard");
const { placeCaretAfterEdit } = require("./transcript-view-state");
const { DEFAULT_NAMES, PARTICIPANT_KEYS } = require("./participant-names");
const { createLineStartReplacementPlan, isAtExpandableLineStart } = require("./line-start-utils");

let actionsConfig = {
  readParticipantNames: () => DEFAULT_NAMES.slice(),
  scheduleInlineCompletionTrigger: () => {},
};

function configureLineStartActions(config = {}) {
  actionsConfig = { ...actionsConfig, ...config };
}

async function typeText(text) {
  if (rejectSpeakerInput()) return;
  await vscode.commands.executeCommand("default:type", { text });
}

async function replaceLineStartWithText(text) {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return false;
  }
  const position = editor.selection.active;
  const line = editor.document.lineAt(position.line);
  const plan = createLineStartReplacementPlan(line.text, position.character, text, position.line);
  if (!plan) {
    return false;
  }
  const start = new vscode.Position(plan.start.line, plan.start.character);
  const end = new vscode.Position(plan.end.line, plan.end.character);
  const cursor = new vscode.Position(plan.cursor.line, plan.cursor.character);
  const replaced = await editor.edit(
    (editBuilder) => {
      editBuilder.replace(new vscode.Range(start, end), plan.replacement);
    },
    {
      undoStopBefore: true,
      undoStopAfter: true,
    },
  );
  if (!replaced) {
    return false;
  }
  placeCaretAfterEdit(editor, cursor);
  actionsConfig.scheduleInlineCompletionTrigger(editor.document, { immediate: true });
  return true;
}

async function handleParticipantDigit(index) {
  const typedKey = PARTICIPANT_KEYS[index - 1] || String(index);
  const config = vscode.workspace.getConfiguration("typemate");
  const enabled = config.get("expandParticipantDigitsOnBlankLine", true);
  const editor = vscode.window.activeTextEditor;
  const position = editor?.selection?.active;
  if (!enabled || !position || !editor.selection.isEmpty || editor.selections.length !== 1 ||
      !isAtExpandableLineStart(editor.document.lineAt(position.line).text, position.character)) {
    await typeText(typedKey);
    return;
  }
  const names = actionsConfig.readParticipantNames();
  const text = `${names[index - 1] || DEFAULT_NAMES[index - 1]}: `;
  const replaced = await replaceLineStartWithText(text);
  if (!replaced) {
    await typeText(typedKey);
  }
}

async function handleSpeakerRole(label, typedText = "") {
  const config = vscode.workspace.getConfiguration("typemate");
  if (config.get("expandSpeakerRolesOnBlankLine", true) && await replaceLineStartWithText(`${label}: `)) {
    return;
  }
  if (typedText && vscode.window.activeTextEditor) {
    await typeText(typedText);
  }
}

module.exports = {
  configureLineStartActions,
  typeText,
  replaceLineStartWithText,
  handleParticipantDigit,
  handleSpeakerRole,
};
