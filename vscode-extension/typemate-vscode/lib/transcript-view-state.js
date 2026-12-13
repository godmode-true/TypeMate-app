const { createHash } = require("node:crypto");
const vscode = require("vscode");

const STORAGE_KEY = "typemate.transcriptViewStates";
const MAX_VIEWS = 32;
let flushActiveViewState;

function point(position) {
  return [position.line, position.character];
}

function isTranscriptEditor(editor) {
  const uri = editor?.document?.uri;
  return uri?.scheme === "file" && /\.(?:txt|srt)$/iu.test(uri.fsPath);
}

function viewSignature(document, view) {
  if (!Array.isArray(view?.selections) || !view.selections.length) return "";
  const points = [view.top, ...view.selections.flatMap((selection) => [selection?.anchor, selection?.active])];
  const lines = new Map();
  for (const position of points) {
    if (!Array.isArray(position) || position.length !== 2) return "";
    const [line, character] = position;
    if (!Number.isSafeInteger(line) || line < 0 || line >= document.lineCount ||
        !Number.isSafeInteger(character) || character < 0) return "";
    if (!lines.has(line)) lines.set(line, document.lineAt(line).text);
    if (character > lines.get(line).length) return "";
  }
  const hash = createHash("sha256").update(String(document.lineCount));
  for (const [line, text] of lines) {
    hash.update(`\n${line}:`).update(text);
  }
  return hash.digest("hex");
}

function captureTranscriptView(editor) {
  const first = editor.visibleRanges?.[0];
  if (!isTranscriptEditor(editor) || !first || !editor.selections?.length) return null;
  return {
    top: point(first.start),
    selections: editor.selections.map(({ anchor, active }) => ({ anchor: point(anchor), active: point(active) })),
  };
}

function restoreTranscriptView(editor, current, saved) {
  // Let the workbench keep its own restored viewport, and only repair a cold open at the origin.
  if (!saved?.signature || current.top.some(Boolean) || current.selections.length !== 1 || current.selections[0].anchor.some(Boolean) ||
      current.selections[0].active.some(Boolean) || viewSignature(editor.document, saved) !== saved.signature) {
    return false;
  }
  const position = ([line, character]) => new vscode.Position(line, character);
  const top = position(saved.top);
  editor.selections = saved.selections.map(({ anchor, active }) => new vscode.Selection(position(anchor), position(active)));
  editor.revealRange(new vscode.Range(top, top), vscode.TextEditorRevealType.AtTop);
  return true;
}

function registerTranscriptViewState(context) {
  const { window } = vscode;
  if (!context.globalState || !window?.onDidChangeTextEditorVisibleRanges || !window.onDidChangeTextEditorSelection) return;
  const considered = new WeakSet();
  const pending = new Map();
  let write = Promise.resolve();
  let timer;

  function flush() {
    clearTimeout(timer);
    timer = undefined;
    if (!pending.size) return write;
    const views = Array.from(pending, ([key, { document, view }]) => [key, {
      ...view, signature: viewSignature(document, view), savedAt: Date.now(),
    }]);
    pending.clear();
    write = write.then(async () => {
      const all = { ...context.globalState.get(STORAGE_KEY, {}) };
      let changed = false;
      for (const [key, view] of views) {
        if (!view.signature) continue;
        const previous = all[key];
        if (previous?.signature === view.signature && JSON.stringify(previous.top) === JSON.stringify(view.top) &&
            JSON.stringify(previous.selections) === JSON.stringify(view.selections)) continue;
        all[key] = view;
        changed = true;
      }
      if (!changed) return;
      const recent = Object.entries(all)
        .filter(([, view]) => Number.isFinite(view?.savedAt))
        .sort(([, left], [, right]) => right.savedAt - left.savedAt)
        .slice(0, MAX_VIEWS);
      await context.globalState.update(STORAGE_KEY, Object.fromEntries(recent));
    }).catch((error) => console.warn("TypeMate: could not save the transcript viewport", error));
    return write;
  }

  function observe(editor, userMoved = false) {
    if (editor !== window.activeTextEditor || !isTranscriptEditor(editor)) return;
    const { document } = editor;
    if (userMoved) considered.add(document);
    const view = captureTranscriptView(editor);
    if (!view) return;
    const key = document.uri.toString();
    if (!considered.has(document)) {
      considered.add(document);
      const saved = context.globalState.get(STORAGE_KEY)?.[key];
      if (restoreTranscriptView(editor, view, saved)) return;
    }
    pending.set(key, { document, view });
    clearTimeout(timer);
    timer = setTimeout(flush, 450);
  }

  flushActiveViewState = flush;
  context.subscriptions.push(
    window.onDidChangeActiveTextEditor((editor) => { void flush(); observe(editor); }),
    window.onDidChangeTextEditorSelection((event) => observe(event.textEditor,
      event.kind === vscode.TextEditorSelectionChangeKind.Keyboard || event.kind === vscode.TextEditorSelectionChangeKind.Mouse)),
    window.onDidChangeTextEditorVisibleRanges((event) => observe(event.textEditor)),
    window.onDidChangeWindowState(({ focused }) => { if (!focused) void flush(); }),
    { dispose: () => { void flush(); } },
  );
  observe(window.activeTextEditor);
}

// A redundant reveal can move a visible line when scrolling margins are configured.
function placeCaretAfterEdit(editor, cursor) {
  if (editor !== vscode.window.activeTextEditor || editor.document.isClosed) return;
  const caret = new vscode.Selection(cursor, cursor);
  if (!editor.selection?.isEqual?.(caret)) editor.selection = caret;
  if (!editor.visibleRanges?.some((view) => view.contains(cursor))) {
    editor.revealRange(new vscode.Range(cursor, cursor), vscode.TextEditorRevealType.Default);
  }
}

function flushTranscriptViewState() {
  return flushActiveViewState?.();
}

module.exports = { placeCaretAfterEdit, registerTranscriptViewState, flushTranscriptViewState, captureTranscriptView, restoreTranscriptView, viewSignature };
