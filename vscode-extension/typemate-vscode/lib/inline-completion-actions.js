const vscode = require("vscode");
const { logAutocompleteDebug } = require("./autocomplete-debug");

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

function queueAcceptInlineCompletionWithComma() {
  pendingTypeMateInlineActionPromise = pendingTypeMateInlineActionPromise
    .catch(() => {})
    .then(() => handleAcceptInlineCompletionWithComma());
  return pendingTypeMateInlineActionPromise;
}

function queueAcceptSkippedWordInlineCompletion() {
  pendingTypeMateInlineActionPromise = pendingTypeMateInlineActionPromise
    .catch(() => {})
    .then(() => handleAcceptSkippedWordInlineCompletion());
  return pendingTypeMateInlineActionPromise;
}

function handleAcceptPreferredInlineCompletion() {
  // Keep the command for custom bindings. The default Tab is handled directly by VS Code.
  return vscode.commands.executeCommand("editor.action.inlineSuggest.commit");
}

function queueAcceptCurrentSubtitleCue() {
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

async function handleAcceptInlineCompletionWithComma() {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.uri.scheme !== "file" || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return;
  }
  const position = editor.selection.active;
  const config = vscode.workspace.getConfiguration("typemate");
  if (config.get("inlineAutocompleteEnabled", true)) {
    try {
      const presented = actionsConfig.getVisibleInlineCompletionIfValid(editor.document, position);
      const armed = actionsConfig.getTabArmedInlineCompletionIfValid(editor.document, position);
      const visibleCompletion = presented || armed;
      const plan = createCommaPrefixedInlineCompletionPlan(editor.document, position, visibleCompletion);
      if (plan && (await acceptCommaPrefixedInlineCompletion(editor, position, visibleCompletion, plan))) {
        logAutocompleteDebug("acceptWithComma", {
          source: presented ? "visible" : "armed",
          insertText: String(visibleCompletion.insertText || ""),
        });
        return;
      }
    } catch {
      // This action is opt-in: an invalid/stale ghost must not type punctuation by itself.
    }
  }
  // Keep the visible ghost intact so the user can still accept it with ordinary Tab.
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
  const match = /[\p{L}\p{N}_-]*$/u.exec(text);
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

function resolveCommaPrefixedInlineCompletion(linePrefix, completion) {
  if (!completion || !completion.insertText || String(completion.prefix || "")) {
    return null;
  }
  const prefix = String(linePrefix || "");
  const completionText = String(completion.insertText).replace(/^[ \t\u00a0\u202f]+/u, "");
  if (!prefix || !completionText) {
    return null;
  }

  const trailingWhitespace = /[ \t\u00a0\u202f]*$/u.exec(prefix)?.[0] || "";
  const replaceStartCharacter = prefix.length - trailingWhitespace.length;
  const textBeforeWhitespace = prefix.slice(0, replaceStartCharacter);
  if (!textBeforeWhitespace) {
    return null;
  }
  if (textBeforeWhitespace.endsWith(",")) {
    return {
      replaceStartCharacter,
      insertText: ` ${completionText}`,
    };
  }
  if (!/[\p{L}\p{N}%»”’"')\]}]$/u.test(textBeforeWhitespace)) {
    return null;
  }
  return {
    replaceStartCharacter,
    insertText: `, ${completionText}`,
  };
}

function createCommaPrefixedInlineCompletionPlan(document, position, completion) {
  if (!document || !position || !completion) {
    return null;
  }
  const linePrefix = document.lineAt(position.line).text.slice(0, position.character);
  const resolved = resolveCommaPrefixedInlineCompletion(linePrefix, completion);
  if (!resolved) {
    return null;
  }
  return {
    insertText: resolved.insertText,
    replaceFrom: new vscode.Position(position.line, resolved.replaceStartCharacter),
  };
}

async function acceptCommaPrefixedInlineCompletion(editor, position, completion, plan) {
  if (!completion || !plan || !editorStillAtPosition(editor, position)) {
    return false;
  }
  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
  actionsConfig.publishInlineCompletionSignal(completion);
  return insertInlineCompletionText(editor, plan.insertText, {
    replaceFrom: plan.replaceFrom,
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

async function insertInlineCompletionText(editor, insertText, options = {}) {
  actionsConfig.clearInlineCompletionSignal();
  actionsConfig.clearVisibleInlineCompletion();
  actionsConfig.clearTypeMateGhostSuggestion();
  actionsConfig.blockTypeMateGhostSuggestionRefresh();
  const originalPosition = editor.selection.active;
  const replaceFrom = options.replaceFrom || null;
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
    editor.selection = new vscode.Selection(cursor, cursor);
    editor.revealRange(new vscode.Range(cursor, cursor), vscode.TextEditorRevealType.Default);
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
  queueAcceptInlineCompletionWithComma,
  queueAcceptSkippedWordInlineCompletion,
  queueAcceptCurrentSubtitleCue,
  handleAcceptPreferredInlineCompletion,
  handleAcceptInlineCompletionWithComma,
  handleAcceptSkippedWordInlineCompletion,
  removeTrailingTabCharacter,
  resolveSkippedWordInlineCompletion,
  performDefaultShiftTab,
  tryEditorCommandChanged,
  editorSnapshot,
  editorChangedSince,
  resolveCommaPrefixedInlineCompletion,
  createCommaPrefixedInlineCompletionPlan,
  acceptCommaPrefixedInlineCompletion,
  acceptSkippedWordInlineCompletion,
  editorStillAtPosition,
  insertInlineCompletionText,
  positionAfterInsertedText,
};
