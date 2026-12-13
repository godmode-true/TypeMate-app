const crypto = require("node:crypto");
const vscode = require("vscode");
const { documentProblemDocumentId, PROBLEM_KIND_PARAGRAPH_PUNCTUATION } = require("./problem-shared");
const { getNavigationConfig } = require("./problem-navigation-shared");
const { RUSSIAN_SPELLING_SOURCE } = require("./russian-spelling-problems");

const EMPTY_HIDDEN_SIGNATURES = Object.freeze([]);
const hiddenDrafts = new WeakMap();
const reviewOffsets = new WeakMap();
const skipUndoHistory = new WeakMap();
let undoContext;

function hash(value) {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function reviewStorage(document, field) {
  if (document.uri?.scheme !== "file") {
    return null;
  }
  const storage = getNavigationConfig().getExtensionContext()?.globalState;
  return storage && { storage, key: `typemate.problemReview.${field}.${hash(documentProblemDocumentId(document))}` };
}

function problemReviewSignature(document, problem) {
  const normalize = (text) => String(text ?? "").normalize("NFC").trim().replace(/\s+/gu, " ").toLowerCase();
  return hash(JSON.stringify([
    problem.kind,
    problem.source,
    problem.correctionCategory,
    normalize(problem.ignoreFragment || problem.fragment),
    problem.kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION ? normalize(document.lineAt(problem.end.line).text) : "",
    problem.source === RUSSIAN_SPELLING_SOURCE ? "" : problem.replacement,
  ]));
}

function readHiddenProblemSignatures(document) {
  const entry = reviewStorage(document, "hidden");
  const stored = entry ? entry.storage.get(entry.key) : hiddenDrafts.get(document);
  return Array.isArray(stored) ? stored : EMPTY_HIDDEN_SIGNATURES;
}

function getLastProblemSkipSignature(document) {
  return readHiddenProblemSignatures(document).at(-1);
}

async function setProblemSignatureHidden(document, signature, hidden) {
  const entry = reviewStorage(document, "hidden");
  const signatures = new Set(readHiddenProblemSignatures(document));
  if (signatures.has(signature) === hidden) {
    return false;
  }
  if (hidden) {
    signatures.add(signature);
  } else {
    signatures.delete(signature);
  }
  const values = signatures.size ? [...signatures] : undefined;
  if (entry) {
    await entry.storage.update(entry.key, values);
  } else {
    hiddenDrafts.set(document, values);
  }
  return true;
}

async function restoreHiddenProblemSignatures(document) {
  const entry = reviewStorage(document, "hidden");
  if (entry && readHiddenProblemSignatures(document).length) {
    await entry.storage.update(entry.key, undefined);
  }
  hiddenDrafts.delete(document);
  skipUndoHistory.delete(document);
  updateReviewUndoContext();
}

function getProblemReviewOffset(document) {
  if (!reviewOffsets.has(document)) {
    const entry = reviewStorage(document, "offset");
    const stored = entry?.storage.get(entry.key);
    reviewOffsets.set(document, Number.isSafeInteger(stored) && stored >= 0 ? stored : null);
  }
  return reviewOffsets.get(document);
}

function persistProblemReviewProgress(document) {
  const offset = reviewOffsets.get(document);
  const entry = offset != null && reviewStorage(document, "offset");
  if (entry && entry.storage.get(entry.key) !== offset) {
    void Promise.resolve(entry.storage.update(entry.key, offset)).catch((error) => {
      console.warn("TypeMate: unable to save the review position", error);
    });
  }
}

function rememberProblemReviewPosition(document, position) {
  const offset = document.offsetAt(new vscode.Position(position.line, position.character));
  reviewOffsets.set(document, offset);
  persistProblemReviewProgress(document);
  return offset;
}

function trackProblemReviewEdit(event) {
  if (!event?.document || !event.contentChanges?.length) {
    return;
  }
  const { document, contentChanges } = event;
  const offset = getProblemReviewOffset(document);
  if (offset !== null) {
    let current = offset;
    for (const change of [...contentChanges].sort((left, right) => right.rangeOffset - left.rangeOffset)) {
      const end = change.rangeOffset + change.rangeLength;
      if (end <= offset) {
        current += change.text.length - change.rangeLength;
      } else if (change.rangeOffset <= offset) {
        current = change.rangeOffset;
      }
    }
    reviewOffsets.set(document, Math.max(0, current));
  }
  if (skipUndoHistory.delete(document)) {
    updateReviewUndoContext();
  }
}

async function hideProblemInDocument(document, problem) {
  const signature = problemReviewSignature(document, problem);
  const version = document.version;
  const offset = document.offsetAt(new vscode.Position(problem.start.line, problem.start.character));
  if (!await setProblemSignatureHidden(document, signature, true)) return false;
  recordProblemSkipUndo(document, signature, offset, version);
  return true;
}

async function restoreProblemSkip(document, signature, step) {
  if (!await setProblemSignatureHidden(document, signature, false)) return false;
  if (step?.signature === signature) consumeProblemSkipUndo(document, step);
  return true;
}

function recordProblemSkipUndo(document, signature, offset, version) {
  if (document.version !== version) {
    return;
  }
  const steps = skipUndoHistory.get(document) ?? [];
  steps.push({ signature, offset, version });
  skipUndoHistory.set(document, steps);
  updateReviewUndoContext();
}

function getProblemSkipUndo(document) {
  const step = skipUndoHistory.get(document)?.at(-1);
  return step && step.version === document.version ? step : null;
}

function consumeProblemSkipUndo(document, step) {
  const steps = skipUndoHistory.get(document);
  if (steps?.at(-1) === step) {
    steps.pop();
  }
  updateReviewUndoContext();
}

function updateReviewUndoContext() {
  const enabled = Boolean(getProblemSkipUndo(vscode.window.activeTextEditor?.document));
  if (enabled !== undoContext) {
    undoContext = enabled;
    void vscode.commands?.executeCommand?.("setContext", "typemate.canUndoProblemSkip", enabled);
  }
}

module.exports = {
  problemReviewSignature,
  readHiddenProblemSignatures,
  getLastProblemSkipSignature,
  setProblemSignatureHidden,
  restoreHiddenProblemSignatures,
  getProblemReviewOffset,
  persistProblemReviewProgress,
  rememberProblemReviewPosition,
  trackProblemReviewEdit,
  hideProblemInDocument,
  restoreProblemSkip,
  recordProblemSkipUndo,
  getProblemSkipUndo,
  consumeProblemSkipUndo,
  updateReviewUndoContext,
};
