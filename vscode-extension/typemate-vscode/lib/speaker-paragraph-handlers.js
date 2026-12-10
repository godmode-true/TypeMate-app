const vscode = require("vscode");
const {
  createClearSpeakerParagraphPlan,
  createDeleteSpeakerParagraphPlan,
  createSpeakerDraftBackspacePlan,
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
  const allowRepeatedSpeaker = draft?.document === document && draft.line === caret.line;
  if (!allowRepeatedSpeaker && !/:\s*$/u.test(document.lineAt(caret.line).text)) return null;
  return createSpeakerDraftBackspacePlan(document, caret, handlersConfig.readParticipantNames(), { allowRepeatedSpeaker });
}

function updateDraftContext() {
  const enabled = Boolean(activeDraftPlan());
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
  editor.selection = new vscode.Selection(cursor, cursor);
  editor.revealRange(new vscode.Range(cursor, cursor), vscode.TextEditorRevealType.Default);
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
