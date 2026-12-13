const vscode = require("vscode");
const { rejectSpeakerInput } = require("./speaker-input-guard");
const { placeCaretAfterEdit } = require("./transcript-view-state");
const { logAutocompleteDebug } = require("./autocomplete-debug");
const { normalizeSubtitleSuggestionSpacing } = require("./punctuation-spacing");
const { INLINE_WORD_AT_CARET } = require("./text-normalize");

let actionsConfig = {
  getTabArmedInlineCompletionIfValid: () => null,
  getVisibleInlineCompletionIfValid: () => null,
  resolveCurrentSubtitleCueCompletion: () => "",
  clearVisibleInlineCompletion: () => {},
  publishInlineCompletionSignal: () => {},
  clearInlineCompletionSignal: () => {},
  clearTypeMateGhostSuggestion: () => {},
  blockTypeMateGhostSuggestionRefresh: () => {},
  unblockTypeMateGhostSuggestionRefresh: () => {},
  scheduleInlineCompletionTrigger: () => {},
  prearmNextVisibleInlineCompletionAfterAccept: () => false,
};

let pendingTypeMateInlineActionPromise = Promise.resolve();

function configureInlineCompletionActions(config = {}) {
  actionsConfig = { ...actionsConfig, ...config };
}

function queueAcceptPreferredInlineCompletion() {
  return handleAcceptPreferredInlineCompletion();
}

function queueAcceptSkippedWordInlineCompletion() {
  if (rejectSpeakerInput()) return;
  pendingTypeMateInlineActionPromise = pendingTypeMateInlineActionPromise
    .catch(() => {})
    .then(() => handleAcceptSkippedWordInlineCompletion());
  return pendingTypeMateInlineActionPromise;
}

function handleAcceptPreferredInlineCompletion() {
  if (rejectSpeakerInput()) return;
  // Keep the command for custom bindings. The default Tab is handled directly by VS Code.
  return vscode.commands.executeCommand("editor.action.inlineSuggest.commit");
}

function queueAcceptCurrentSubtitleCue() {
  if (rejectSpeakerInput()) return;
  pendingTypeMateInlineActionPromise = pendingTypeMateInlineActionPromise.catch(() => {}).then(async () => {
    const editor = vscode.window.activeTextEditor;
    if (editor?.document.uri.scheme === "file" && editor.selections.length === 1 && editor.selection.isEmpty
      && vscode.workspace.getConfiguration("typemate").get("inlineAutocompleteEnabled", true)) {
      const position = editor.selection.active;
      const visible = actionsConfig.getVisibleInlineCompletionIfValid(editor.document, position);
      const text = visible && actionsConfig.resolveCurrentSubtitleCueCompletion(editor.document, position, visible);
      if (text && await insertInlineCompletionText(editor, text, { undoStopBefore: true })) {
        return;
      }
    }
    await performDefaultShiftTab();
  });
  return pendingTypeMateInlineActionPromise;
}

async function handleAcceptSkippedWordInlineCompletion() {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.uri.scheme !== "file" || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return;
  }
  // Space+Tab may leave a typed tab before the IPC command runs; drop it first.
  let position = await removeTrailingTabCharacter(editor, editor.selection.active);
  const config = vscode.workspace.getConfiguration("typemate");
  if (config.get("inlineAutocompleteEnabled", true)) {
    try {
      const presented = actionsConfig.getVisibleInlineCompletionIfValid(editor.document, position);
      const armed = actionsConfig.getTabArmedInlineCompletionIfValid(editor.document, position);
      const visibleCompletion = presented || armed;
      const skipped = resolveSkippedWordInlineCompletion(editor.document, position, visibleCompletion);
      if (skipped && (await acceptSkippedWordInlineCompletion(editor, position, skipped))) {
        logAutocompleteDebug("acceptSkipWord", {
          source: presented ? "visible" : "armed",
          insertText: String(skipped.insertText || ""),
        });
        return;
      }
    } catch {
      // No fallback key action: skip-next-word is opt-in and must not outdent/indent.
    }
  }
  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
}

async function removeTrailingTabCharacter(editor, position) {
  if (!editor || !position || position.character <= 0) {
    return position;
  }
  const lineText = editor.document.lineAt(position.line).text;
  if (lineText.charAt(position.character - 1) !== "\t") {
    return position;
  }
  const from = position.translate(0, -1);
  const deleted = await editor.edit(
    (editBuilder) => {
      editBuilder.delete(new vscode.Range(from, position));
    },
    {
      undoStopBefore: false,
      undoStopAfter: false,
    },
  );
  if (!deleted || !editorStillAtPosition(editor, from)) {
    return editor.selection.active;
  }
  return from;
}

function currentInlineWordAt(linePrefix) {
  const text = String(linePrefix || "");
  const match = INLINE_WORD_AT_CARET.exec(text);
  const word = match ? match[0] : "";
  return {
    word,
    start: text.length - word.length,
  };
}

function resolveSkippedWordInlineCompletion(document, position, completion) {
  if (!completion || !document || !position) {
    return null;
  }
  const secondaryText = String((completion.ghost && completion.ghost.secondaryText) || "");
  if (!secondaryText) {
    return null;
  }

  const linePrefix = document.lineAt(position.line).text.slice(0, position.character);
  const current = currentInlineWordAt(linePrefix);
  const replaceFrom = current.word ? new vscode.Position(position.line, current.start) : null;

  return {
    insertText: secondaryText,
    replaceFrom,
    completion: {
      ...completion,
      insertText: secondaryText,
      prefix: "",
      completionText: secondaryText,
      ghost: {
        primaryText: secondaryText,
        secondaryText: "",
      },
    },
  };
}

async function acceptSkippedWordInlineCompletion(editor, position, skipped) {
  if (!skipped || !skipped.insertText || !editorStillAtPosition(editor, position)) {
    return false;
  }

  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
  actionsConfig.publishInlineCompletionSignal(skipped.completion);
  return insertInlineCompletionText(editor, skipped.insertText, {
    replaceFrom: skipped.replaceFrom,
  });
}

function editorStillAtPosition(editor, position) {
  return (
    vscode.window.activeTextEditor === editor &&
    editor.selection.active.line === position.line &&
    editor.selection.active.character === position.character
  );
}

async function performDefaultShiftTab() {
  const editor = vscode.window.activeTextEditor;
  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
  const before = editor ? editorSnapshot(editor) : null;
  if (await tryEditorCommandChanged("editor.action.outdentLines", editor, before)) {
    return;
  }
  try {
    await vscode.commands.executeCommand("outdent");
  } catch {
    // Keep Shift+Tab best-effort when the editor cannot outdent.
  }
}

async function tryEditorCommandChanged(command, editor, before) {
  try {
    await vscode.commands.executeCommand(command);
  } catch {
    return false;
  }
  if (!editor || !before) {
    return true;
  }
  return editorChangedSince(editor, before);
}

function editorSnapshot(editor) {
  return {
    document: editor.document,
    version: editor.document.version,
    selections: editor.selections.map((selection) => ({
      anchorLine: selection.anchor.line,
      anchorCharacter: selection.anchor.character,
      activeLine: selection.active.line,
      activeCharacter: selection.active.character,
      isEmpty: selection.isEmpty,
    })),
  };
}

function editorChangedSince(editor, snapshot) {
  if (
    !snapshot ||
    vscode.window.activeTextEditor !== editor ||
    editor.document !== snapshot.document ||
    editor.document.version !== snapshot.version ||
    editor.selections.length !== snapshot.selections.length
  ) {
    return true;
  }
  return editor.selections.some((selection, index) => {
    const previous = snapshot.selections[index];
    return (
      selection.anchor.line !== previous.anchorLine ||
      selection.anchor.character !== previous.anchorCharacter ||
      selection.active.line !== previous.activeLine ||
      selection.active.character !== previous.activeCharacter ||
      selection.isEmpty !== previous.isEmpty
    );
  });
}

async function insertInlineCompletionText(editor, offer, options = {}) {
  const originalPosition = editor.selection.active;
  const replaceFrom = options.replaceFrom || null;
  const source = editor.document.lineAt(originalPosition.line).text;
  const insertText = normalizeSubtitleSuggestionSpacing(offer,
    source.slice(0, (replaceFrom || originalPosition).character), source.slice(originalPosition.character),
    { keepSourceCommas: true });
  if (!insertText.trim()) return false;
  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
  actionsConfig.blockTypeMateGhostSuggestionRefresh();
  try {
    const changed = await editor.edit(
      (editBuilder) => {
        if (replaceFrom) {
          editBuilder.replace(new vscode.Range(replaceFrom, originalPosition), insertText);
        } else {
          editBuilder.insert(originalPosition, insertText);
        }
      },
      {
        undoStopBefore: options.undoStopBefore === true,
        undoStopAfter: true,
      },
    );
    if (!changed) {
      return false;
    }
    const anchor = replaceFrom || originalPosition;
    const cursor = positionAfterInsertedText(anchor, insertText);
    placeCaretAfterEdit(editor, cursor);
    // Prime the next offer from the warm subtitle context before asking the editor to display it.
    try {
      actionsConfig.prearmNextVisibleInlineCompletionAfterAccept(editor.document, cursor);
    } catch {
      // Trigger below still recovers; never block the accepted insert.
    }
    return true;
  } finally {
    actionsConfig.unblockTypeMateGhostSuggestionRefresh();
    actionsConfig.scheduleInlineCompletionTrigger(editor.document, { immediate: true });
  }
}

function positionAfterInsertedText(position, insertText) {
  const lines = String(insertText || "").split(/\r\n|\r|\n/u);
  if (lines.length === 1) {
    return position.translate(0, lines[0].length);
  }
  return new vscode.Position(position.line + lines.length - 1, lines[lines.length - 1].length);
}

module.exports = {
  configureInlineCompletionActions,
  queueAcceptPreferredInlineCompletion,
  queueAcceptSkippedWordInlineCompletion,
  queueAcceptCurrentSubtitleCue,
  handleAcceptPreferredInlineCompletion,
  handleAcceptSkippedWordInlineCompletion,
  removeTrailingTabCharacter,
  resolveSkippedWordInlineCompletion,
  performDefaultShiftTab,
  tryEditorCommandChanged,
  editorSnapshot,
  editorChangedSince,
  acceptSkippedWordInlineCompletion,
  editorStillAtPosition,
  insertInlineCompletionText,
  positionAfterInsertedText,
};
