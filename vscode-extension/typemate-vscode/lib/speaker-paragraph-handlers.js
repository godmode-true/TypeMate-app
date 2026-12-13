const vscode = require("vscode");
const { placeCaretAfterEdit } = require("./transcript-view-state");
const { updateSpeakerInputGuard, clearSpeakerInputGuard } = require("./speaker-input-guard");
const {
  createClearSpeakerParagraphPlan,
  createDeleteSpeakerParagraphPlan,
  createSpeakerDraftBackspacePlan,
  isRepeatedSpeakerDraft,
} = require("./speaker-paragraph");

let handlersConfig = {
  readParticipantNames: () => [],
};
let draft = null;
let draftContext = null;

function configureSpeakerParagraphHandlers(config = {}) {
  handlersConfig = { ...handlersConfig, ...config };
}

function activeDraftPlan(editor = vscode.window.activeTextEditor) {
  if (!editor || editor.selections.length !== 1 || !editor.selection.isEmpty) return null;
  const { document } = editor;
  if (document.languageId !== "plaintext" || !["file", "untitled"].includes(document.uri.scheme)) return null;

  const caret = editor.selection.active;
  if (document.isClosed || caret.line >= document.lineCount) return null;
  const allowRepeatedSpeaker = draft?.document === document && draft.line === caret.line;
  if (!allowRepeatedSpeaker && !/:\s*$/u.test(document.lineAt(caret.line).text)) return null;
  return createSpeakerDraftBackspacePlan(document, caret, handlersConfig.readParticipantNames(), { allowRepeatedSpeaker });
}

function updateDraftContext() {
  const editor = vscode.window.activeTextEditor;
  const plan = activeDraftPlan(editor);
  const enabled = Boolean(plan);
  const blocked = enabled && isRepeatedSpeakerDraft(editor.document, plan) &&
    vscode.workspace.getConfiguration("typemate", editor.document.uri).get("blockRepeatedSpeakerInput", true);
  updateSpeakerInputGuard(blocked && vscode.window.state.focused ? editor : null);
  if (draftContext !== enabled) {
    draftContext = enabled;
    void vscode.commands.executeCommand("setContext", "typemate.speakerDraftBackspace", enabled);
  }
}

function trackSpeakerDraft(event) {
  const { document, contentChanges, reason } = event;
  if (vscode.window.activeTextEditor?.document !== document || document.languageId !== "plaintext" ||
      !["file", "untitled"].includes(document.uri.scheme) || !contentChanges.length) return;
  const change = contentChanges[0];
  if (reason !== undefined || contentChanges.length !== 1) {
    draft = null;
  } else if (change.rangeLength === 0 && /^\r?\n[ \t]*$/u.test(change.text) &&
      document.lineAt(change.range.start.line + 1).text.trim() === "") {
    draft = { document, line: change.range.start.line + 1 };
  } else if (!/[\r\n]/u.test(change.text) && change.range.start.line === change.range.end.line) {
    if (change.rangeLength === 0 && change.range.start.character === 0 && change.text &&
        document.lineAt(change.range.start.line).text === change.text) {
      draft = { document, line: change.range.start.line };
    }
  } else {
    draft = null;
  }
  updateDraftContext();
}

function registerSpeakerDraftBackspace(context) {
  draft = null;
  draftContext = null;
  updateDraftContext();
  context.subscriptions.push(
    { dispose: clearSpeakerInputGuard },
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (event.affectsConfiguration("typemate.blockRepeatedSpeakerInput")) updateDraftContext();
    }),
    vscode.window.onDidChangeWindowState(updateDraftContext),
    vscode.workspace.onDidChangeTextDocument(trackSpeakerDraft),
    vscode.window.onDidChangeTextEditorSelection((event) => {
      if (event.textEditor !== vscode.window.activeTextEditor) return;
      if (draft && event.textEditor.selection.active.line === draft.line) {
        draft.visited = true;
      } else if (draft?.visited) {
        draft = null;
      }
      updateDraftContext();
    }),
    vscode.window.onDidChangeActiveTextEditor(() => {
      draft = null;
      updateDraftContext();
    }),
  );
}

async function applySpeakerParagraphEdit(createPlan) {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return;
  }
  const names = handlersConfig.readParticipantNames();
  const plan = createPlan(editor.document, editor.selection.active.line, names);
  if (!plan) {
    return;
  }
  const start = new vscode.Position(plan.start.line, plan.start.character);
  const end = new vscode.Position(plan.end.line, plan.end.character);
  const cursor = new vscode.Position(plan.cursor.line, plan.cursor.character);
  if (start.isEqual(end)) {
    editor.selection = new vscode.Selection(cursor, cursor);
    return;
  }
  const changed = await editor.edit(
    (editBuilder) => {
      editBuilder.delete(new vscode.Range(start, end));
    },
    {
      undoStopBefore: true,
      undoStopAfter: true,
    },
  );
  if (!changed) {
    return;
  }
  placeCaretAfterEdit(editor, cursor);
}

async function handleClearSpeakerParagraph() {
  await applySpeakerParagraphEdit(createClearSpeakerParagraphPlan);
}

async function handleDeleteSpeakerParagraph() {
  await applySpeakerParagraphEdit(createDeleteSpeakerParagraphPlan);
}

async function handleSpeakerDraftBackspace() {
  const plan = activeDraftPlan();
  if (plan) {
    await applySpeakerParagraphEdit(() => plan);
  } else {
    await vscode.commands.executeCommand("deleteWordLeft");
  }
}

module.exports = {
  configureSpeakerParagraphHandlers,
  registerSpeakerDraftBackspace,
  handleSpeakerDraftBackspace,
  handleClearSpeakerParagraph,
  handleDeleteSpeakerParagraph,
};
