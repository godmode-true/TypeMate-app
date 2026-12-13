const vscode = require("vscode");
const { captureWrongLayoutCandidate } = require("./wrong-layout-correction");

const TYPING_CORRECTION_FLAG_NAMES = [
  "hotstring",
  "punctuationSpacing",
  "doubleSpaceComma",
  "capitalization",
  "hyphen",
  "emDash",
  "ellipsis",
  "russianQuote",
  "russianQuoteInner",
];

const TYPING_CORRECTION_PIPELINE = [
  "applyRussianQuoteCorrection",
  "applyDoubleSpaceComma",
  "applyRememberedSpellingCorrection",
  "applyHotstringExpansion",
  "applySubtitleTypoCorrection",
  "applyPunctuationSpacingCorrection",
  "applyEllipsisCorrection",
  "applyHyphenCorrection",
  "applyLineStartSpeakerRoleExpansion",
  "applyWrongLayoutCorrection",
  "applyUniqueSpellingCorrection",
  "applyCapitalizationCorrection",
  "applyEmDashCorrection",
];

const APPLYING_FLAG_STALE_MS = 2000;
const DOCUMENT_EDIT_TIMEOUT_MS = 1500;

const applyingFlags = Object.fromEntries(TYPING_CORRECTION_FLAG_NAMES.map((name) => [name, false]));
const applyingFlagSince = Object.fromEntries(TYPING_CORRECTION_FLAG_NAMES.map((name) => [name, 0]));

let pipelineHandlers = {};
let isSingleTypingChangeFn = (text) => Array.from(String(text || "")).length === 1;
let typingCorrectionChain = Promise.resolve();
const typingChangeInputs = new WeakMap();
let spaceSequenceGeneration = 0;
const pendingTypeMateEdits = new WeakMap();
const lastWordCorrections = new WeakMap();
const restoredWords = new WeakMap();
const WORD_CHARACTER = /[\p{L}\p{M}\p{N}_]/u;
const WORD_START = /^(?:[’'`-])?[\p{L}\p{M}\p{N}_]/u;
const WORD_END = /[\p{L}\p{M}\p{N}_](?:[’'`-])?$/u;

function beginTypeMateDocumentEdit(document, start, end, text, wordCorrection = false) {
  const edits = pendingTypeMateEdits.get(document) ?? new Set();
  const eol = vscode.EndOfLine && document.eol === vscode.EndOfLine.CRLF ? "\r\n" : "\n";
  const replacement = text.replace(/\r\n|[\r\n]/g, eol);
  const edit = { start, end, text: replacement, version: document.version };
  if (wordCorrection && start.line === end.line && typeof document.offsetAt === "function") {
    const original = document.lineAt(start.line).text.slice(start.character, end.character);
    if (original !== replacement && WORD_CHARACTER.test(original)) {
      edit.wordCorrection = { offset: document.offsetAt(start), original, replacement, undone: false };
    }
  }
  edits.add(edit);
  pendingTypeMateEdits.set(document, edits);
  return edit;
}

function endTypeMateDocumentEdit(document, edit) {
  const edits = pendingTypeMateEdits.get(document);
  edits?.delete(edit);
  if (!edits?.size) {
    pendingTypeMateEdits.delete(document);
  }
}

function findTypeMateSelfEdit(event) {
  if (event?.reason !== undefined || event?.contentChanges?.length !== 1) {
    return null;
  }
  const { document } = event;
  const { range, text } = event.contentChanges[0];
  const edits = pendingTypeMateEdits.get(document);
  // A keystroke can arrive before editor.edit resolves. Only consume the
  // change with the range and text that TypeMate actually requested.
  return edits ? [...edits].find((edit) => edit.text === text &&
    (edit.version === undefined || document.version === edit.version + 1) &&
    edit.start.line === range.start.line && edit.start.character === range.start.character &&
    edit.end.line === range.end.line && edit.end.character === range.end.character) : null;
}

function isTypeMateSelfEditEvent(event) {
  return Boolean(findTypeMateSelfEdit(event));
}

function shiftedRangeOffset(offset, length, changes) {
  let shifted = offset;
  for (const change of changes) {
    if (change.rangeOffset + change.rangeLength <= offset) {
      shifted += change.text.length - change.rangeLength;
    } else if (change.rangeOffset < offset + length) {
      return null;
    }
  }
  return shifted;
}

function trackRestoredWord(document, restored, changes) {
  const { offset, length } = restored;
  const shifted = shiftedRangeOffset(offset, length, changes);
  const extendsWord = changes.some(({ rangeOffset, rangeLength, text }) =>
    (rangeOffset === offset + length && WORD_START.test(text)) ||
    (rangeOffset + rangeLength === offset && WORD_END.test(text)));
  // A later letter can arrive before a queued punctuation correction runs.
  // Keep the restored occurrence protected while the rest of the text moves on.
  if (shifted === null || extendsWord) {
    restoredWords.delete(document);
  } else {
    restored.offset = shifted;
  }
}

// Observe the actual document events before the asynchronous typing pipeline.
// This also catches Undo issued before editor.edit finishes in the extension host.
function observeTypingCorrectionChange(event) {
  rememberTypingInput(event);
  const selfEdit = findTypeMateSelfEdit(event);
  const { document, contentChanges } = event;
  const restored = restoredWords.get(document);
  if (restored) {
    trackRestoredWord(document, restored, contentChanges);
  }

  if (selfEdit?.wordCorrection) {
    lastWordCorrections.set(document, selfEdit.wordCorrection);
  } else {
    const correction = lastWordCorrections.get(document);
    if (correction) {
      trackWordCorrectionUndo(event, correction);
    }
  }
  return Boolean(selfEdit);
}

function trackWordCorrectionUndo(event, correction) {
  const { document, contentChanges } = event;
  const undo = isUndoChange(event);
  const redo = event.reason !== undefined && event.reason === vscode.TextDocumentChangeReason?.Redo;
  const { offset, original, replacement, undone } = correction;
  const before = undone ? original : replacement;
  const after = undone ? replacement : original;
  const [change] = contentChanges;
  if (contentChanges.length === 1 && (undone ? redo : undo) &&
      change.rangeOffset === offset && change.rangeLength === before.length && change.text === after) {
    correction.undone = undo;
    if (undo) {
      const start = original.search(WORD_CHARACTER);
      const end = original.replace(/[^\p{L}\p{M}\p{N}_]+$/u, "").length;
      restoredWords.set(document, { offset: offset + start, length: end - start });
    }
    return;
  }
  const shifted = shiftedRangeOffset(offset, before.length, contentChanges);
  if (shifted === null) {
    lastWordCorrections.delete(document);
  } else {
    correction.offset = shifted;
  }
}

function isRestoredWordAtBoundary(document, position) {
  const restored = restoredWords.get(document);
  if (!restored) return false;
  const prefix = document.lineAt(position.line).text.slice(0, position.character).trimEnd();
  const wordEnd = document.offsetAt(new vscode.Position(position.line, prefix.length));
  return wordEnd === restored.offset + restored.length;
}

function configureTypingCorrections(config = {}) {
  pipelineHandlers = { ...(config.handlers || {}) };
  if (typeof config.isSingleTypingChange === "function") {
    isSingleTypingChangeFn = config.isSingleTypingChange;
  }
}

function clearStaleTypingCorrectionFlags(now = Date.now()) {
  for (const name of TYPING_CORRECTION_FLAG_NAMES) {
    if (!applyingFlags[name]) {
      continue;
    }
    const since = applyingFlagSince[name] || 0;
    if (since > 0 && now - since > APPLYING_FLAG_STALE_MS) {
      applyingFlags[name] = false;
      applyingFlagSince[name] = 0;
    }
  }
}

function isTypingCorrectionBusy(exclude = null) {
  clearStaleTypingCorrectionFlags();
  return TYPING_CORRECTION_FLAG_NAMES.some((name) => name !== exclude && applyingFlags[name]);
}

function isTypingCorrectionFlagActive(flagName) {
  clearStaleTypingCorrectionFlags();
  return Object.prototype.hasOwnProperty.call(applyingFlags, flagName) && !!applyingFlags[flagName];
}

function setTypingCorrectionApplying(flagName, value) {
  if (Object.prototype.hasOwnProperty.call(applyingFlags, flagName)) {
    applyingFlags[flagName] = Boolean(value);
    applyingFlagSince[flagName] = value ? Date.now() : 0;
  }
}

function withTimeout(promise, timeoutMs, message) {
  let timer = null;
  let settled = false;
  const source = Promise.resolve(promise).finally(() => {
    settled = true;
    if (timer) {
      clearTimeout(timer);
    }
  });
  // If the timeout wins first, keep a late edit rejection from becoming unhandled.
  source.catch(() => undefined);
  return Promise.race([
    source,
    new Promise((_, reject) => {
      timer = setTimeout(() => {
        if (!settled) {
          reject(new Error(message || "TypeMate operation timed out"));
        }
      }, timeoutMs);
    }),
  ]);
}

function createTypingCorrectionFlagSetter(flagName) {
  return (value) => setTypingCorrectionApplying(flagName, value);
}

function isUndoChange(event) {
  if (!vscode.TextDocumentChangeReason) {
    return false;
  }
  return event.reason === vscode.TextDocumentChangeReason.Undo;
}

function getSingleInsertChangeEditorContext(event, options = {}) {
  const { skipUndo = true, requireSingleCharInsert = false } = options;
  if (!event || event.contentChanges.length !== 1) {
    return null;
  }
  if (skipUndo && isUndoChange(event)) {
    return null;
  }
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document !== event.document || editor.selections.length !== 1 || !editor.selection.isEmpty) {
    return null;
  }
  const change = event.contentChanges[0];
  if (typeof change.rangeLength === "number" && change.rangeLength !== 0) {
    return null;
  }
  if (requireSingleCharInsert && !isSingleTypingChangeFn(change.text)) {
    return null;
  }
  return { editor, change, document: event.document };
}

function resolveTypingCorrectionCursorAfterApply(activePosition, plan, { preserveCaretIfAhead = false } = {}) {
  if (!plan || !plan.cursor) {
    return null;
  }
  if (
    preserveCaretIfAhead &&
    activePosition &&
    typeof activePosition.line === "number" &&
    typeof activePosition.character === "number" &&
    activePosition.line === plan.cursor.line &&
    activePosition.character > plan.cursor.character
  ) {
    // User kept typing while the async replace was in flight — do not yank the caret
    // back to the planned landing spot (start of the just-typed text).
    return {
      line: activePosition.line,
      character: activePosition.character,
    };
  }
  return {
    line: plan.cursor.line,
    character: plan.cursor.character,
  };
}

async function applyDocumentReplacePlan(
  editor,
  plan,
  {
    setApplyingFlag = null,
    undoStopBefore = false,
    undoStopAfter = false,
    moveCursor = true,
    revealCursor = false,
    preserveCaretIfAhead = false,
    afterApplied = null,
    wordCorrection = false,
  } = {},
) {
  if (!editor || !plan || !plan.start || !plan.end) {
    return false;
  }
  const start = new vscode.Position(plan.start.line, plan.start.character);
  const end = new vscode.Position(plan.end.line, plan.end.character);
  const restored = wordCorrection && restoredWords.get(editor.document);
  if (restored && editor.document.offsetAt(start) < restored.offset + restored.length &&
      editor.document.offsetAt(end) > restored.offset) {
    return false;
  }
  if (setApplyingFlag) {
    setApplyingFlag(true);
  }
  const caret = editor.selection?.active;
  const caretAhead = caret && (caret.line > end.line || (caret.line === end.line && caret.character > end.character));
  const edit = beginTypeMateDocumentEdit(editor.document, start, end, plan.replacement, wordCorrection);
  try {
    const changed = await withTimeout(
      editor.edit(
        (editBuilder) => {
          editBuilder.replace(new vscode.Range(start, end), plan.replacement);
        },
        {
          undoStopBefore,
          undoStopAfter,
        },
      ),
      DOCUMENT_EDIT_TIMEOUT_MS,
      "TypeMate document edit timed out",
    );
    if (!changed) {
      return false;
    }
    // VS Code already tracks the selection through the edit. Keep that
    // position if the user typed beyond the replacement, even on another line.
    if (moveCursor && plan.cursor && !caretAhead && !(editor.document.version > edit.version + 1)) {
      const active = editor.selection && editor.selection.active;
      const resolved = resolveTypingCorrectionCursorAfterApply(active, plan, { preserveCaretIfAhead });
      if (resolved) {
        const cursor = new vscode.Position(resolved.line, resolved.character);
        editor.selection = new vscode.Selection(cursor, cursor);
        if (revealCursor && !editor.visibleRanges?.some((range) => range.contains(cursor))) {
          editor.revealRange(new vscode.Range(cursor, cursor), vscode.TextEditorRevealType.Default);
        }
      }
    }
    if (afterApplied) {
      afterApplied(editor, plan);
    }
    return true;
  } catch (error) {
    console.warn("TypeMate: document replace failed", error);
    return false;
  } finally {
    endTypeMateDocumentEdit(editor.document, edit);
    if (setApplyingFlag) {
      setApplyingFlag(false);
    }
  }
}

async function runTypingCorrectionsPipeline(event, subtitleCorrection, wrongLayoutCandidate) {
  if (isTypeMateSelfEditEvent(event)) {
    return false;
  }
  const change = event.contentChanges[0];
  if (change && typingChangeInputs.get(change)?.version !== event.document.version) {
    // An edit queued before Backspace must never act on the new text
    // at the same offset. Space corrections rebase their own positions.
    const { line, character } = change.range.start;
    if (line >= event.document.lineCount ||
        (change.rangeLength === 0 && change.text !== " " && isSingleTypingChangeFn(change.text) &&
         !/[\r\n]/u.test(change.text) && !event.document.lineAt(line).text.startsWith(change.text, character))) {
      return false;
    }
  }
  let applied = false;
  for (const handlerName of TYPING_CORRECTION_PIPELINE) {
    const handler = pipelineHandlers[handlerName];
    if (handler && (await handler(event, subtitleCorrection, wrongLayoutCandidate))) {
      applied = true;
      break;
    }
  }
  const applyParagraphEndPeriod = pipelineHandlers.applyParagraphEndPeriod;
  if (applyParagraphEndPeriod && (await applyParagraphEndPeriod(event, applied))) {
    applied = true;
  }
  const applyTypedPunctuation = pipelineHandlers.applyTypedPunctuation;
  if (applyTypedPunctuation && (await applyTypedPunctuation(event))) {
    applied = true;
  }
  const applyRussianInnerQuoteNormalization = pipelineHandlers.applyRussianInnerQuoteNormalization;
  if (applyRussianInnerQuoteNormalization && (await applyRussianInnerQuoteNormalization(event))) {
    applied = true;
  }
  const formatAdjacentTimecodes = pipelineHandlers.formatAdjacentTimecodes;
  if (formatAdjacentTimecodes && (await formatAdjacentTimecodes(event))) {
    applied = true;
  }
  return applied;
}

function rememberTypingInput(event) {
  const change = event?.contentChanges?.[0];
  if (!change || typingChangeInputs.has(change)) return;
  const input = { at: Date.now(), version: event.document.version, generation: spaceSequenceGeneration };
  if (change.text === " " && change.rangeLength === 0) {
    const { line, character } = change.range.start;
    const text = event.document.lineAt(line).text;
    input.followingSpaces = text.slice(character + 1).match(/^ +/u)?.[0].length || 0;
  }
  typingChangeInputs.set(change, input);
}

function typingChangeTime(change) {
  return typingChangeInputs.get(change)?.at ?? Date.now();
}

function typingSpaceInput(change) {
  return typingChangeInputs.get(change);
}

function interruptTypingSpaceSequence() {
  spaceSequenceGeneration += 1;
}

function runTypingCorrectionsOnDocumentChange(event, subtitleCorrection = null) {
  if (event?.reason !== undefined) {
    interruptTypingSpaceSequence();
    return Promise.resolve(false);
  }
  rememberTypingInput(event);
  const wrongLayoutCandidate = captureWrongLayoutCandidate(event);
  const run = () => runTypingCorrectionsPipeline(event, subtitleCorrection, wrongLayoutCandidate);
  const queued = typingCorrectionChain.then(run, run);
  typingCorrectionChain = queued.then(
    () => undefined,
    () => undefined,
  );
  return queued;
}

function enqueueTypingCorrectionTask(task) {
  const run = () => Promise.resolve().then(task);
  const queued = typingCorrectionChain.then(run, run);
  typingCorrectionChain = queued.then(
    () => undefined,
    () => undefined,
  );
  return queued;
}

function flushTypingCorrectionChain() {
  const queued = typingCorrectionChain.then(
    () => undefined,
    () => undefined,
  );
  typingCorrectionChain = queued;
  return queued;
}

module.exports = {
  TYPING_CORRECTION_FLAG_NAMES,
  TYPING_CORRECTION_PIPELINE,
  configureTypingCorrections,
  isTypingCorrectionBusy,
  isTypingCorrectionFlagActive,
  setTypingCorrectionApplying,
  createTypingCorrectionFlagSetter,
  isUndoChange,
  isTypeMateSelfEditEvent,
  observeTypingCorrectionChange,
  isRestoredWordAtBoundary,
  beginTypeMateDocumentEdit,
  endTypeMateDocumentEdit,
  getSingleInsertChangeEditorContext,
  resolveTypingCorrectionCursorAfterApply,
  applyDocumentReplacePlan,
  runTypingCorrectionsOnDocumentChange,
  typingChangeTime,
  typingSpaceInput,
  interruptTypingSpaceSequence,
  enqueueTypingCorrectionTask,
  flushTypingCorrectionChain,
};
