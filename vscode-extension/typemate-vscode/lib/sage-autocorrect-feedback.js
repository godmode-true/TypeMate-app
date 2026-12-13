const vscode = require("vscode");
const { sanitizeStatusBarText, truncateStatusBarText } = require("./hotstring-hints");
const { sendEditorReplacementFeedback } = require("./editor-status-bar");
const { getProblemReviewOutcome } = require("./problem-navigation-shared");
const {
  documentProblemDocumentId,
  documentLineText,
} = require("./problem-shared");

// Rendered as a dashed underline (no background
// fill, no overview ruler). Slightly thicker and lower than the squiggle, and a
// thicker dashed line also yields larger gaps between the dashes (Chromium scales
// dash + gap length with the decoration thickness).
const AUTOCORRECT_UNDERLINE_COLOR = "#8fd694";
const AUTOCORRECT_UNDERLINE_THICKNESS = "2px";
const AUTOCORRECT_UNDERLINE_OFFSET = "0.32em";
// The underline is a transient hint: it disappears on its own after this delay,
// while the status-bar entry keeps showing the last autocorrection.
const AUTOCORRECT_HIGHLIGHT_DURATION_MS = 3000;

let decorationType = null;
let lastAutocorrect = null;
let highlightClearTimer = null;
let correctionOriginalItem = null;
let correctionMessageItem = null;
let correctionMessageTimer = null;
let correctionMessageGeneration = 0;
let correctionSequence = 0;
let transientTarget;
const REVEAL_CORRECTION = "typemate.revealCorrection";

function correctionAccentColor() {
  const theme = vscode.window.activeColorTheme?.kind;
  return theme && (theme === vscode.ColorThemeKind?.Light || theme === vscode.ColorThemeKind?.HighContrastLight)
    ? "#765100" : "#f8cf6d";
}

function registerCorrectionMessages(context) {
  if (correctionMessageItem || typeof vscode.window.createStatusBarItem !== "function") {
    return;
  }
  correctionOriginalItem = vscode.window.createStatusBarItem("typemate.correctionOriginal", vscode.StatusBarAlignment.Left, 4.1);
  correctionOriginalItem.name = "TypeMate · Текст до исправления";
  correctionMessageItem = vscode.window.createStatusBarItem("typemate.correctionMessage", vscode.StatusBarAlignment.Left, 4);
  correctionMessageItem.name = "TypeMate · Последнее исправление";
  context.subscriptions.push(correctionOriginalItem, correctionMessageItem);
  if (typeof vscode.commands.registerCommand === "function") {
    context.subscriptions.push(vscode.commands.registerCommand(REVEAL_CORRECTION, revealCorrection));
  }
  if (typeof vscode.window.onDidChangeActiveTextEditor === "function") {
    context.subscriptions.push(vscode.window.onDidChangeActiveTextEditor(hideCorrectionMessages));
  }
}

function hideCorrectionMessages() {
  correctionMessageGeneration += 1;
  transientTarget = undefined;
  correctionOriginalItem?.hide();
  correctionMessageItem?.hide();
}

function correctionReplacementFeedback(before, after, fallback, location) {
  const oldText = sanitizeStatusBarText(before).replace(/\s+/gu, " ");
  const newText = sanitizeStatusBarText(after).replace(/\s+/gu, " ");
  if (!oldText || !newText || oldText === newText) {
    return fallback;
  }
  return {
    originalText: `${truncateStatusBarText(oldText, 28)} →`,
    correctedText: truncateStatusBarText(newText, 28),
    description: formatAutocorrectLabel(oldText, newText),
    target: location && { ...location, id: ++correctionSequence, replacement: after },
  };
}

function currentTarget(target, editor) {
  return target && editor && target.editor === editor && !editor.document.isClosed &&
    editor.document.version === target.version;
}

function revealCorrection(id) {
  const editor = vscode.window.activeTextEditor;
  if (!editor || !Number.isSafeInteger(id)) return false;
  const review = getProblemReviewOutcome(editor)?.feedback?.target;
  const target = review?.id === id ? review : transientTarget;
  if (target?.id !== id || !currentTarget(target, editor)) return false;

  // Work from the actual edit, never from the ellipsized label or a text search.
  const { document } = editor;
  const eol = document.eol === vscode.EndOfLine.CRLF ? "\r\n" : "\n";
  const replacement = target.replacement.replace(/\r\n?|\n/gu, eol);
  const start = document.offsetAt(new vscode.Position(target.start.line, target.start.character));
  const range = new vscode.Range(document.positionAt(start), document.positionAt(start + replacement.length));
  const result = replacement.trim();
  if (!result || document.getText(range) !== replacement) return false;
  const first = start + replacement.length - replacement.trimStart().length;
  editor.selection = new vscode.Selection(document.positionAt(first), document.positionAt(first + result.length));
  editor.revealRange(editor.selection, vscode.TextEditorRevealType.InCenterIfOutsideViewport);
  return true;
}

function showCorrectionReplacement(originalItem, correctedItem, feedback) {
  const title = "Перейти к исправлению и выделить текст";
  const command = currentTarget(feedback.target, vscode.window.activeTextEditor)
    ? { command: REVEAL_CORRECTION, title, arguments: [feedback.target.id] }
    : undefined;
  const tooltip = command ? `${feedback.description}\n${title}` : feedback.description;
  originalItem.command = command;
  correctedItem.command = command;
  originalItem.text = feedback.originalText;
  originalItem.tooltip = tooltip;
  originalItem.color = undefined;
  correctedItem.text = feedback.correctedText;
  correctedItem.tooltip = tooltip;
  correctedItem.color = correctionAccentColor();
  originalItem.show();
  correctedItem.show();
}

function showCorrectionMessage(document, message, duration = 2000) {
  if (vscode.window?.activeTextEditor?.document !== document) {
    return;
  }
  const textOnly = typeof message === "string";
  const generation = ++correctionMessageGeneration;
  transientTarget = undefined;
  const nativeFeedback = textOnly ? null : sendEditorReplacementFeedback(document, message);
  if (nativeFeedback) {
    clearTimeout(correctionMessageTimer);
    correctionMessageTimer = null;
    correctionOriginalItem?.hide();
    correctionMessageItem?.hide();
    void nativeFeedback.then((consumed) => {
      if (!consumed && generation === correctionMessageGeneration && vscode.window.state?.focused &&
          vscode.window.activeTextEditor?.document === document) {
        showCorrectionStatusMessage(message, duration);
      }
    });
    return;
  }
  showCorrectionStatusMessage(message, duration);
}

function showCorrectionStatusMessage(message, duration) {
  const textOnly = typeof message === "string";
  if (!correctionMessageItem) {
    vscode.window.setStatusBarMessage?.(textOnly ? message : message.description, duration);
    return;
  }
  if (correctionMessageTimer) {
    clearTimeout(correctionMessageTimer);
  }
  if (textOnly) {
    correctionOriginalItem.hide();
    correctionMessageItem.command = undefined;
    correctionMessageItem.text = `$(check) ${sanitizeStatusBarText(message)}`;
    correctionMessageItem.tooltip = message;
    correctionMessageItem.color = correctionAccentColor();
    correctionMessageItem.show();
  } else {
    transientTarget = message.target;
    showCorrectionReplacement(correctionOriginalItem, correctionMessageItem, message);
  }
  correctionMessageTimer = setTimeout(() => {
    correctionMessageTimer = null;
    hideCorrectionMessages();
  }, duration);
}

function formatAutocorrectLabel(from, to) {
  return `${from} → ${to}`;
}

function resolveReplacementRange(document, line, expectedStart, replacement) {
  const lineText = documentLineText(document, line);
  const value = String(replacement || "");
  if (!value) {
    return null;
  }
  const directEnd = expectedStart + value.length;
  if (lineText.slice(expectedStart, directEnd) === value) {
    return { start: expectedStart, end: directEnd };
  }
  const nearby = lineText.indexOf(value, Math.max(0, expectedStart - 4));
  if (nearby >= 0) {
    return { start: nearby, end: nearby + value.length };
  }
  return null;
}

function recordSageAutocorrect(document, line, confirmed) {
  if (!document || !Array.isArray(confirmed) || !confirmed.length) {
    return;
  }
  const last = confirmed[confirmed.length - 1];
  const range = resolveReplacementRange(document, line, last.start, last.replacement);
  if (!range) {
    return;
  }
  const statusText = confirmed.map((item) => formatAutocorrectLabel(item.fragment, item.replacement)).join(", ");
  lastAutocorrect = {
    documentId: documentProblemDocumentId(document),
    line,
    start: range.start,
    end: range.end,
    from: last.fragment,
    to: last.replacement,
    statusText,
    highlightValid: true,
  };
  startHighlightClearTimer();
}

// Drop the underline after a few seconds without touching the status-bar entry.
function startHighlightClearTimer() {
  if (highlightClearTimer) {
    clearTimeout(highlightClearTimer);
  }
  highlightClearTimer = setTimeout(() => {
    highlightClearTimer = null;
    if (lastAutocorrect) {
      lastAutocorrect.highlightValid = false;
    }
    applySageAutocorrectHighlight();
  }, AUTOCORRECT_HIGHLIGHT_DURATION_MS);
}

function getLastSageAutocorrectStatus() {
  if (!lastAutocorrect || !lastAutocorrect.statusText) {
    return null;
  }
  return {
    text: lastAutocorrect.statusText,
    tooltip: `Последняя автозамена TypeMate: ${lastAutocorrect.statusText}`,
    color: correctionAccentColor(),
  };
}

function shiftSageAutocorrectForChange(change) {
  if (!lastAutocorrect || !lastAutocorrect.highlightValid) {
    return;
  }
  const line = change.range.start.line;
  const endLine = change.range.end.line;
  if (endLine !== line || line !== lastAutocorrect.line) {
    if (line <= lastAutocorrect.line && endLine >= lastAutocorrect.line) {
      lastAutocorrect.highlightValid = false;
    }
    return;
  }

  const editStart = change.range.start.character;
  const editEnd = change.range.end.character;
  const delta = String(change.text || "").length - (editEnd - editStart);
  const highlightStart = lastAutocorrect.start;
  const highlightEnd = lastAutocorrect.end;

  if (editEnd <= highlightStart) {
    lastAutocorrect.start += delta;
    lastAutocorrect.end += delta;
    return;
  }
  if (editStart >= highlightEnd) {
    return;
  }
  lastAutocorrect.highlightValid = false;
}

function ensureDecorationType() {
  if (!decorationType) {
    decorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: [
        `underline dashed ${AUTOCORRECT_UNDERLINE_COLOR}`,
        `text-decoration-thickness: ${AUTOCORRECT_UNDERLINE_THICKNESS}`,
        `text-underline-offset: ${AUTOCORRECT_UNDERLINE_OFFSET}`,
        "text-decoration-skip-ink: none",
      ].join("; "),
    });
  }
  return decorationType;
}

function applySageAutocorrectHighlight(editors = vscode.window.visibleTextEditors || []) {
  const type = ensureDecorationType();
  if (!lastAutocorrect || !lastAutocorrect.highlightValid) {
    for (const editor of editors) {
      editor.setDecorations(type, []);
    }
    return;
  }

  for (const editor of editors) {
    if (!editor || !editor.document || documentProblemDocumentId(editor.document) !== lastAutocorrect.documentId) {
      editor.setDecorations(type, []);
      continue;
    }
    const { line, start, end, to } = lastAutocorrect;
    if (line < 0 || line >= editor.document.lineCount) {
      editor.setDecorations(type, []);
      continue;
    }
    const actual = editor.document.lineAt(line).text.slice(start, end);
    if (actual !== to) {
      editor.setDecorations(type, []);
      continue;
    }
    editor.setDecorations(type, [new vscode.Range(line, start, line, end)]);
  }
}

function clearSageAutocorrectHighlight(editors = vscode.window.visibleTextEditors || []) {
  if (!decorationType) {
    return;
  }
  for (const editor of editors) {
    editor.setDecorations(decorationType, []);
  }
}

function disposeSageAutocorrectFeedback() {
  transientTarget = undefined;
  if (correctionMessageTimer) {
    clearTimeout(correctionMessageTimer);
    correctionMessageTimer = null;
  }
  correctionOriginalItem?.dispose();
  correctionOriginalItem = null;
  correctionMessageItem?.dispose();
  correctionMessageItem = null;
  if (highlightClearTimer) {
    clearTimeout(highlightClearTimer);
    highlightClearTimer = null;
  }
  clearSageAutocorrectHighlight();
  if (decorationType) {
    decorationType.dispose();
    decorationType = null;
  }
  lastAutocorrect = null;
}

module.exports = {
  correctionAccentColor,
  correctionReplacementFeedback,
  registerCorrectionMessages,
  showCorrectionMessage,
  showCorrectionReplacement,
  recordSageAutocorrect,
  getLastSageAutocorrectStatus,
  shiftSageAutocorrectForChange,
  applySageAutocorrectHighlight,
  clearSageAutocorrectHighlight,
  disposeSageAutocorrectFeedback,
};
