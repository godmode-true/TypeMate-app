const crypto = require("node:crypto");
const vscode = require("vscode");
const { correctionReplacementFeedback, showCorrectionMessage } = require("./sage-autocorrect-feedback");
const { sendManualCorrectionSound } = require("./editor-status-bar");
const {
  PROBLEM_KIND_TEXT_CORRECTION,
  comparePositions,
  documentLineText,
  documentProblemDocumentId,
  shouldScanDocument,
  stableStringHash,
} = require("./problem-shared");
const {
  classifyCorrectionCategory,
  correctionCategoryTitle,
  CORRECTION_CATEGORY_PUNCTUATION,
} = require("./sage-correction-categories");
const {
  buildWordDiffSuggestions,
  refineSageSpan,
  stripSageCorrectionArtifacts,
} = require("./sage-correction-filters");
const {
  collectDocumentSageTargets,
  DEFAULT_SAGE_TARGET_SCOPE,
  mapSageLocalOffsetToDocument,
  normalizeSageTargetScope,
  sageTargetSignature,
  sageTargetStateKey,
  sageTargetTextMatchesDocument,
} = require("./sage-correction-targets");
const {
  configureSageCorrectionService,
  ensureSageCorrectionService,
  getSageRequestTimeoutMs,
  getSageBatchSize,
  requestSageCorrections,
  bounceSharedSageServerAfterStuckRequest,
} = require("./sage-correction-service");
const {
  createSageCorrectionIgnoreKeySet,
  sageCorrectionTextMatchesIgnore,
} = require("./sage-correction-exceptions");
const { readAcceptedWords } = require("./accepted-words");
const { setEditorBackgroundTask } = require("./background-tasks");

const SAGE_PROBLEM_SOURCE = "Sage";
const SAGE_BATCH_CHAR_BUDGET = 2000;

let sageProblemsConfig = {
  scheduleDocumentDecorationsUpdate: () => {},
  updateSageScanStatusBar: () => {},
  readParticipantNames: () => [],
  readEnabledHotstringAbbreviations: () => new Set(),
  readEnabledHotstringTitleWords: () => new Set(),
};

const sageDocumentStates = new WeakMap();
const sageListeners = new WeakMap();

function onDidChangeSageProblems(document, listener) {
  const listeners = sageListeners.get(document) || new Set();
  listeners.add(listener);
  sageListeners.set(document, listeners);
  return { dispose: () => listeners.delete(listener) };
}

function configureSageCorrectionProblems(config = {}) {
  sageProblemsConfig = { ...sageProblemsConfig, ...config };
}

function configGet(config, key, fallback) {
  if (config && typeof config.get === "function") {
    return config.get(key, fallback);
  }
  if (config && Object.prototype.hasOwnProperty.call(config, key)) {
    return config[key];
  }
  return fallback;
}

function readSageTargetOptions(config) {
  return {
    scope: normalizeSageTargetScope(configGet(config, "sageCheckScope", DEFAULT_SAGE_TARGET_SCOPE)),
  };
}

function isSageCorrectionEnabled(config) {
  return configGet(config, "sageCorrectionEnabled", true) !== false;
}

function readWorkspaceConfig() {
  try {
    if (vscode.workspace && typeof vscode.workspace.getConfiguration === "function") {
      return vscode.workspace.getConfiguration("typemate");
    }
  } catch {
    // ignore unavailable VS Code workspace config in tests
  }
  return null;
}

function valuesFromSetOrArray(value, minKeyLength = 1) {
  const result = [];
  const values = value instanceof Set ? Array.from(value) : Array.isArray(value) ? value : [];
  for (const item of values) {
    const text = String(item || "").trim();
    if (text.length >= minKeyLength) {
      result.push(text);
    }
  }
  return result;
}

function readSageProtectedDictionaryEntries() {
  const entries = readAcceptedWords();
  try {
    entries.push(...valuesFromSetOrArray(sageProblemsConfig.readParticipantNames(), 2));
  } catch {
    // ignore stale participant dictionary reads
  }
  try {
    entries.push(...valuesFromSetOrArray(sageProblemsConfig.readEnabledHotstringAbbreviations(), 2));
  } catch {
    // ignore stale hotstring dictionary reads
  }
  try {
    entries.push(...valuesFromSetOrArray(sageProblemsConfig.readEnabledHotstringTitleWords(), 2));
  } catch {
    // ignore stale hotstring title word reads
  }
  return entries;
}

function createSageProblemIgnoreKeys(config) {
  return createSageCorrectionIgnoreKeySet(config, readSageProtectedDictionaryEntries());
}

function shouldIgnoreSageCorrection(refined, ignoreKeys) {
  if (!refined) {
    return true;
  }
  return (
    sageCorrectionTextMatchesIgnore(refined.fragment, ignoreKeys) ||
    sageCorrectionTextMatchesIgnore(refined.replacement, ignoreKeys)
  );
}

function refreshSageProtectedTermsForOpenDocuments(config = readWorkspaceConfig()) {
  if (!isSageCorrectionEnabled(config)) {
    return 0;
  }
  const ignoreKeys = createSageProblemIgnoreKeys(config);
  const documents = new Map();
  for (const document of vscode.workspace.textDocuments || []) {
    if (document && !document.isClosed) {
      documents.set(documentProblemDocumentId(document), document);
    }
  }
  for (const editor of vscode.window.visibleTextEditors || []) {
    if (editor && editor.document && !editor.document.isClosed) {
      documents.set(documentProblemDocumentId(editor.document), editor.document);
    }
  }

  let removed = 0;
  for (const document of documents.values()) {
    const state = getSageDocumentState(document, false);
    if (!state || !Array.isArray(state.problems) || !state.problems.length) {
      continue;
    }
    const nextProblems = state.problems.filter((problem) => {
      const refined = {
        fragment: problem && (problem.ignoreFragment || problem.fragment),
        replacement: problem && problem.replacement,
      };
      if (!shouldIgnoreSageCorrection(refined, ignoreKeys)) {
        return true;
      }
      removed += 1;
      return false;
    });
    if (nextProblems.length === state.problems.length) {
      continue;
    }
    state.problems = nextProblems;
    publishSageStateChanged(document);
  }
  return removed;
}

function getSageDocumentState(document, create = false) {
  let state = sageDocumentStates.get(document);
  if (!state && create) {
    state = {
      generation: 0,
      active: false,
      paused: false,
      completed: false,
      processingIndex: -1,
      waitingSince: 0,
      stallHint: false,
      error: "",
      problems: [],
      targets: [],
      targetSignatures: new Map(),
    };
    sageDocumentStates.set(document, state);
  }
  return state || null;
}

function readSageProblemLiveText(document, problem) {
  if (!document || !problem || !problem.start || !problem.end) {
    return null;
  }
  if (problem.start.line !== problem.end.line) {
    return null;
  }
  const lineText = documentLineText(document, problem.start.line);
  if (problem.start.character < 0 || problem.end.character > lineText.length || problem.end.character < problem.start.character) {
    return null;
  }
  return lineText.slice(problem.start.character, problem.end.character);
}

function sageProblemLiveRangeIsValid(document, problem) {
  return readSageProblemLiveText(document, problem) !== null;
}

function sageProblemIsResolvedByReplacement(document, problem) {
  const liveText = readSageProblemLiveText(document, problem);
  if (liveText === null) {
    return false;
  }
  return liveText === String(problem.replacement ?? "");
}

function sageProblemIsDestroyed(document, problem) {
  const liveText = readSageProblemLiveText(document, problem);
  if (liveText === null) {
    return true;
  }
  if (String(problem.replacement ?? "") === "") {
    return false;
  }
  return liveText.length === 0;
}

function contentChangeRange(change) {
  if (!change || !change.range) {
    return null;
  }
  const start = change.range.start || {};
  const end = change.range.end || start;
  return {
    start: { line: Number(start.line) || 0, character: Number(start.character) || 0 },
    end: { line: Number(end.line) || 0, character: Number(end.character) || 0 },
    text: String(change.text || ""),
  };
}

function contentChangeInsertsNewline(change) {
  return String(change && change.text || "").includes("\n");
}

function stickyRemapSameLineRange(startChar, endChar, changeStart, changeEnd, insertText) {
  const deleteLen = Math.max(0, changeEnd - changeStart);
  const insertLen = String(insertText || "").length;
  const delta = insertLen - deleteLen;

  // Entirely before the live span (or insert glued to the left edge → expand).
  if (changeEnd < startChar) {
    return { start: startChar + delta, end: endChar + delta };
  }
  if (changeEnd === startChar) {
    if (insertLen > 0 && deleteLen === 0) {
      return { start: startChar, end: endChar + insertLen };
    }
    return { start: startChar + delta, end: endChar + delta };
  }

  // Entirely after the live span (or insert glued to the right edge → expand).
  if (changeStart > endChar) {
    return { start: startChar, end: endChar };
  }
  if (changeStart === endChar) {
    if (insertLen > 0 && deleteLen === 0) {
      return { start: startChar, end: endChar + insertLen };
    }
    return { start: startChar, end: endChar };
  }

  // Overwrites the whole span.
  if (deleteLen > 0 && changeStart <= startChar && changeEnd >= endChar) {
    return null;
  }

  // Overlaps the left edge.
  if (changeStart <= startChar) {
    return {
      start: changeStart,
      end: changeStart + insertLen + Math.max(0, endChar - changeEnd),
    };
  }

  // Starts inside the span (including mid-word typing).
  return {
    start: startChar,
    end: changeStart + insertLen + Math.max(0, endChar - changeEnd),
  };
}

// All ranges refer to the same pre-edit document. Apply the rightmost
// changes first so earlier replacements cannot shift the later ranges.
function orderedSageEdits(changes) {
  return (Array.isArray(changes) ? changes : []).map(contentChangeRange).filter(Boolean)
    .sort((a, b) => comparePositions(b.start, a.start) || comparePositions(b.end, a.end));
}

function remapSageProblemThroughChanges(problem, changes) {
  return remapSageProblem(problem, orderedSageEdits(changes));
}

function remapSageProblem(problem, edits) {
  if (!problem || !problem.start || !problem.end) {
    return null;
  }
  if (problem.start.line !== problem.end.line) {
    return null;
  }

  if (!edits.length) {
    return problem;
  }

  let start = { ...problem.start };
  let end = { ...problem.end };

  for (const change of edits) {
    if (contentChangeInsertsNewline(change) || change.start.line !== change.end.line) {
      if (change.start.line === end.line && change.start.character >= end.character) {
        continue;
      }
      if (change.start.line <= start.line && change.end.line >= start.line) {
        return null;
      }
    }

    if (change.end.line < start.line || change.start.line > start.line) {
      const lineDelta = String(change.text || "").split("\n").length - 1 - (change.end.line - change.start.line);
      if (change.end.line < start.line) {
        start = { line: start.line + lineDelta, character: start.character };
        end = { line: end.line + lineDelta, character: end.character };
      }
      continue;
    }

    if (change.start.line !== start.line || change.end.line !== start.line) {
      return null;
    }

    const next = stickyRemapSameLineRange(
      start.character,
      end.character,
      change.start.character,
      change.end.character,
      change.text,
    );
    if (!next || next.end < next.start) {
      return null;
    }
    start = { line: start.line, character: next.start };
    end = { line: end.line, character: next.end };
  }

  const next = {
    ...problem,
    start,
    end,
    line: start.line,
  };
  return next;
}

function refreshSageProblemLiveFields(document, problem) {
  const liveText = readSageProblemLiveText(document, problem);
  if (liveText === null) {
    return null;
  }
  const originalFragment = String(problem.originalFragment || problem.fragment || "");
  return {
    ...problem,
    originalFragment,
    fragment: liveText,
    rankedFixes: (Array.isArray(problem.rankedFixes) ? problem.rankedFixes : []).map((fix) => ({
      ...fix,
      fragment: liveText,
      start: problem.start,
      end: problem.end,
    })),
    details: String(problem.replacement ?? "")
      ? `ИИ-проверка предлагает заменить «${liveText || originalFragment}» на «${problem.replacement}».`
      : `ИИ-проверка предлагает удалить «${liveText || originalFragment}».`,
  };
}

function reviewTextHash(document) {
  return crypto.createHash("sha256").update(document.getText()).digest("hex");
}

// Keep only the affected suggestions, in memory for this scan. Undo can
// coalesce adjacent replacements, so match the restored document, not the
// shape or order of VS Code's inverse edits.
async function applyProblemReviewEdit(document, edit, plans) {
  const state = getSageDocumentState(document);
  const affected = state?.problems.filter((problem) => plans.some(({ range }) =>
    comparePositions(problem.start, range.end) < 0 && comparePositions(range.start, problem.end) < 0));
  if (!affected?.length) return vscode.workspace.applyEdit(edit);
  const generation = state.generation;
  const before = reviewTextHash(document);
  if (!await vscode.workspace.applyEdit(edit)) return false;
  if (state.generation === generation && !document.isClosed) {
    state.reviewHistory ??= new Map();
    state.reviewHistory.set(before, affected);
  }
  return true;
}

function undoneSageProblems(state, event) {
  if (!state.reviewHistory?.size || event.reason !== vscode.TextDocumentChangeReason.Undo) return [];
  const previous = state.reviewHistory.get(reviewTextHash(event.document));
  if (!previous) return [];
  const ignore = createSageProblemIgnoreKeys(readWorkspaceConfig());
  return previous.filter((problem) =>
    readSageProblemLiveText(event.document, problem) === problem.originalFragment &&
    !shouldIgnoreSageCorrection({ fragment: problem.ignoreFragment || problem.fragment, replacement: problem.replacement }, ignore));
}

function syncSageProblemsForDocumentChange(event) {
  if (!event || !event.document || !Array.isArray(event.contentChanges) || event.contentChanges.length === 0) {
    return false;
  }
  const state = getSageDocumentState(event.document, false);
  if (!state) return false;
  const restored = undoneSageProblems(state, event);
  if (state.completed && !state.targets.length && !state.problems.length && !restored.length && !state.reviewHistory?.size) {
    clearSageDocumentProblems(event.document);
    return true;
  }
  if (!state.problems.length && !restored.length) return false;

  const edits = orderedSageEdits(event.contentChanges);
  const nextProblems = [];
  const resolvedCorrections = [];
  let destroyed = false;
  for (const problem of state.problems) {
    const remapped = remapSageProblem(problem, edits);
    if (!remapped) {
      destroyed = true;
      continue;
    }
    const live = refreshSageProblemLiveFields(event.document, remapped);
    if (!live) {
      destroyed = true;
      continue;
    }
    if (sageProblemIsResolvedByReplacement(event.document, live)) {
      resolvedCorrections.push(live);
      continue;
    }
    if (sageProblemIsDestroyed(event.document, live)) {
      destroyed = true;
      continue;
    }
    nextProblems.push(live);
  }

  if (restored.length) {
    const keys = new Set(nextProblems.map((problem) => problem.key));
    nextProblems.push(...restored.filter((problem) => !keys.has(problem.key)));
  }
  const before = state.problems;
  const changed =
    destroyed ||
    resolvedCorrections.length > 0 ||
    nextProblems.length !== before.length ||
    nextProblems.some((problem, index) => {
      const previous = before[index];
      return (
        !previous ||
        previous.start.line !== problem.start.line ||
        previous.start.character !== problem.start.character ||
        previous.end.character !== problem.end.character ||
        previous.fragment !== problem.fragment
      );
    });
  if (!changed) {
    return false;
  }
  state.problems = sortSageProblems(nextProblems);
  publishSageStateChanged(event.document);
  if (resolvedCorrections.length === 1) {
    const { originalFragment, replacement, start } = resolvedCorrections[0];
    showCorrectionMessage(event.document, correctionReplacementFeedback(originalFragment, replacement,
      "Замечание ИИ-проверки снято.", { editor: vscode.window.activeTextEditor, start, version: event.document.version }));
  }
  return true;
}

function installSageDocumentProblemsForTests(document, problems) {
  const state = getSageDocumentState(document, true);
  state.problems = sortSageProblems(
    (Array.isArray(problems) ? problems : []).map((problem) => ({
      ...problem,
      originalFragment: problem.originalFragment || problem.fragment,
    })),
  );
  state.completed = true;
  state.active = false;
  state.paused = false;
  return state.problems;
}

function getSageCorrectionProblems(document, config) {
  if (!document || !isSageCorrectionEnabled(config)) {
    return [];
  }
  const state = getSageDocumentState(document, false);
  if (!state || !Array.isArray(state.problems)) {
    return [];
  }
  return sortSageProblems(
    state.problems.filter((problem) => sageProblemLiveRangeIsValid(document, problem) && !sageProblemIsResolvedByReplacement(document, problem)),
  );
}

function getSageProblemsRevision(document, config) {
  if (!document || !isSageCorrectionEnabled(config)) {
    return "sage-off";
  }
  const state = getSageDocumentState(document, false);
  if (!state) {
    return "sage-none";
  }
  const count = Array.isArray(state.problems) ? state.problems.length : 0;
  return `${Number(state.generation) || 0}:${count}`;
}

function getSageScanProgress(document, config) {
  if (!document || !isSageCorrectionEnabled(config)) {
    return { visible: false, started: false, active: false, paused: false, completed: false, scanned: 0, total: 0, percent: 0 };
  }
  const state = getSageDocumentState(document, false);
  if (!state) {
    return { visible: true, started: false, active: false, paused: false, completed: false, scanned: 0, total: 0, percent: 0 };
  }
  const total = state.targets.length;
  const scanned = state.targetSignatures.size;
  const started = state.active || state.paused || state.completed;
  const visibleProblems = getSageCorrectionProblems(document, config);
  return {
    visible: true,
    started,
    active: state.active === true,
    paused: state.paused === true,
    completed: state.completed === true,
    scanned,
    total,
    scope: state.targets[0]?.scope,
    processingIndex: state.processingIndex,
    waitingSince: state.waitingSince,
    stallHint: state.stallHint === true,
    percent: total > 0 ? Math.floor((scanned * 100) / total) : 0,
    error: state.error || "",
    problemCount: visibleProblems.length,
  };
}

function canContinueSageDocumentScan(state) {
  return !!state && !state.active && (state.paused || (state.completed && state.targetSignatures.size > 0));
}

async function toggleSageDocumentScan(document, config) {
  const targetDocument = document || (vscode.window && vscode.window.activeTextEditor?.document);
  if (!targetDocument) {
    reportMissingSageDocument();
    return false;
  }

  const state = getSageDocumentState(targetDocument, false);
  if (state && state.active) {
    return pauseSageDocumentScan(targetDocument);
  }
  if (canContinueSageDocumentScan(state)) {
    return resumeSageDocumentScan(targetDocument, config);
  }
  return rescanSageDocument(targetDocument, config);
}

async function rescanCurrentDocument() {
  const editor = vscode.window && vscode.window.activeTextEditor;
  if (!editor) {
    reportMissingSageDocument();
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  return toggleSageDocumentScan(editor.document, config);
}

async function restartCurrentSageDocumentScan() {
  const editor = vscode.window && vscode.window.activeTextEditor;
  if (!editor) {
    reportMissingSageDocument();
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  return rescanSageDocument(editor.document, config);
}

async function clearCurrentSageProblems() {
  const editor = vscode.window && vscode.window.activeTextEditor;
  if (!editor) {
    return false;
  }
  return clearSageDocumentProblems(editor.document);
}

function configureSageForScan(config) {
  configureSageCorrectionService({
    modelId: configGet(config, "sageModelId", undefined),
    batchSize: configGet(config, "sageBatchSize", undefined),
    threads: configGet(config, "sageThreads", undefined),
    processPriority: configGet(config, "sageProcessPriority", undefined),
  });
}

async function rescanSageDocument(document, config) {
  if (!document || !isSageCorrectionEnabled(config) || !shouldScanDocument(document)) {
    return false;
  }
  configureSageForScan(config);

  const targets = collectDocumentSageTargets(document, readSageTargetOptions(config));
  const state = getSageDocumentState(document, true);
  state.problems = [];
  state.targetSignatures = new Map();
  return startSageDocumentScan(document, config, state, targets);
}

async function resumeSageDocumentScan(document, config) {
  if (!document || !isSageCorrectionEnabled(config) || !shouldScanDocument(document)) {
    return false;
  }
  const state = getSageDocumentState(document, false);
  if (!canContinueSageDocumentScan(state)) {
    return rescanSageDocument(document, config);
  }

  configureSageForScan(config);

  const targets = collectDocumentSageTargets(document, readSageTargetOptions(config));
  const previousSignatures = state.targetSignatures;
  const nextSignatures = new Map();
  for (let index = 0; index < targets.length; index += 1) {
    const target = targets[index];
    const key = sageTargetStateKey(target.line, target);
    const signature = sageTargetSignature(target.line, target);
    if (previousSignatures.get(key) !== signature) {
      break;
    }
    nextSignatures.set(key, signature);
  }
  state.targetSignatures = nextSignatures;
  // Remapped underlines may still carry their old line keys. Only keep
  // results from the unchanged prefix, even when an edit shifted a whole turn.
  state.problems = state.problems.filter((problem) =>
    nextSignatures.has(problem.sentenceKey) &&
    nextSignatures.get(problem.sentenceKey) === problem.sentenceSignature &&
    sageProblemLiveRangeIsValid(document, problem),
  );
  return startSageDocumentScan(document, config, state, targets);
}

function pauseSageDocumentScan(document) {
  const state = getSageDocumentState(document, false);
  if (!state || (!state.active && !state.paused)) {
    return false;
  }
  state.generation += 1;
  state.active = false;
  state.paused = true;
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.error = "";
  publishSageStateChanged(document);
  // Keep the shared Sage process warm for resume.
  return true;
}

function clearSageDocumentProblems(document) {
  const state = getSageDocumentState(document, false);
  if (!state) {
    return { ok: false, cleared: 0 };
  }
  const cleared = Array.isArray(state.problems) ? state.problems.length : 0;
  state.generation += 1;
  state.active = false;
  state.paused = false;
  state.completed = false;
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.error = "";
  state.problems = [];
  state.targets = [];
  state.reviewHistory = undefined;
  state.targetSignatures = new Map();
  publishSageStateChanged(document);
  return { ok: true, cleared };
}

function removeProtectedSageProblems(document, state, terms) {
  const { isProtectedTermText } = require("./protected-transcript-terms");
  if (!state || !Array.isArray(state.problems)) {
    return 0;
  }
  let removed = 0;
  state.problems = state.problems.filter((problem) => {
    if (isProtectedTermText(problem && problem.fragment, terms)) {
      removed += 1;
      return false;
    }
    return true;
  });
  if (removed && document) {
    publishSageStateChanged(document);
  }
  return removed;
}

function failSageDocumentScan(document, state, message) {
  state.active = false;
  state.completed = true;
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.error = message;
  publishSageStateChanged(document);
}

function startSageDocumentScan(document, config, state, targets) {
  const scanned = state.targetSignatures.size;
  const generation = ++state.generation;
  state.reviewHistory = undefined;
  state.targets = targets;
  state.active = scanned < targets.length;
  state.paused = false;
  state.completed = !state.active;
  state.processingIndex = -1;
  state.waitingSince = state.active ? Date.now() : 0;
  state.stallHint = false;
  state.error = "";
  publishSageStateChanged(document);
  if (!state.active) return true;

  void runSageDocumentScan(document, config, targets, generation, scanned).catch((error) => {
    if (isCurrentSageGeneration(document, generation)) {
      console.warn("TypeMate: Sage document check failed", error);
      failSageDocumentScan(document, state, "Не удалось завершить ИИ-проверку.");
    }
  });
  return true;
}

async function runSageDocumentScan(document, config, targets, generation, startIndex = 0) {
  const state = getSageDocumentState(document, false);
  if (!state || state.generation !== generation) {
    return false;
  }

  const ready = await ensureSageCorrectionService();
  if (!isCurrentSageGeneration(document, generation)) return false;
  if (!ready) {
    failSageDocumentScan(document, state, "Локальная ИИ-проверка недоступна. Проверьте компонент Sage в TypeMate.");
    return false;
  }

  const timeoutMs = getSageRequestTimeoutMs(config);
  const firstIndex = Math.max(0, Math.min(Number(startIndex) || 0, targets.length));
  let failedBatches = 0;
  const batchSize = getSageBatchSize(config);
  for (let index = firstIndex; index < targets.length;) {
    if (!isCurrentSageGeneration(document, generation)) {
      return false;
    }
    // Bound the work covered by one timeout without splitting a reply in the editor.
    let end = index + 1;
    let chars = targets[index].text.length;
    while (end < targets.length && end - index < batchSize && chars + targets[end].text.length <= SAGE_BATCH_CHAR_BUDGET) {
      chars += targets[end].text.length;
      end += 1;
    }
    const batch = targets.slice(index, end);
    state.processingIndex = index;
    state.waitingSince = Date.now();
    state.stallHint = false;
    if (index === firstIndex) publishSageScanProgress(document, state);

    const hardDeadlineMs = Math.max(20000, timeoutMs + 10000);
    let stallTimer = null;
    const stallPromise = new Promise((resolve) => {
      stallTimer = setInterval(() => {
        if (!isCurrentSageGeneration(document, generation)) {
          clearInterval(stallTimer);
          stallTimer = null;
          resolve({ kind: "cancelled" });
          return;
        }
        const waited = Date.now() - (state.waitingSince || Date.now());
        if (waited >= 15000 && !state.stallHint) {
          state.stallHint = true;
          publishSageScanProgress(document, state);
        }
        if (waited >= hardDeadlineMs) {
          clearInterval(stallTimer);
          stallTimer = null;
          bounceSharedSageServerAfterStuckRequest();
          resolve({ kind: "stall" });
        }
      }, 2000);
    });

    let race;
    try {
      race = await Promise.race([
        scanSageTargetBatch(document, batch, generation, timeoutMs).then((ok) => ({
          kind: "result",
          ok: !!ok,
        })),
        stallPromise,
      ]);
    } finally {
      if (stallTimer) {
        clearInterval(stallTimer);
        stallTimer = null;
      }
    }
    if (!isCurrentSageGeneration(document, generation)) {
      return false;
    }

    // Late replies must no longer be able to commit during service recovery.
    state.processingIndex = -1;
    state.stallHint = false;
    if (race.kind !== "result" || !race.ok) {
      failedBatches += 1;
      if (race.kind === "stall") {
        state.error = batch.length === 1
          ? "Sage: абзац завис — сервис перезапущен."
          : "Sage: время ожидания группы истекло. Сервис перезапущен.";
      } else {
        state.error = state.error || "Sage: часть запросов не выполнена.";
      }
      state.waitingSince = Date.now();
      publishSageScanProgress(document, state);
      await ensureSageCorrectionService();
      if (!isCurrentSageGeneration(document, generation)) return false;
    }
    state.waitingSince = 0;
    index = end;
    if (index < targets.length) {
      publishSageStateChanged(document);
      await yieldToExtensionHost();
    }
  }

  if (!isCurrentSageGeneration(document, generation)) return false;
  state.active = false;
  state.completed = true;
  if (!failedBatches) state.error = "";
  publishSageStateChanged(document);
  return failedBatches === 0;
}

function yieldToExtensionHost() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

async function scanSageTargetBatch(document, targets, generation, timeoutMs) {
  const items = targets.filter((target) => sageTargetTextMatchesDocument(document, target));
  if (!items.length) {
    return false;
  }

  const processingIndex = getSageDocumentState(document, false)?.processingIndex;
  let responses;
  try {
    responses = await requestSageCorrections(items.map((target) => target.text), timeoutMs);
  } catch (error) {
    const state = getSageDocumentState(document, false);
    if (state?.generation === generation && state.processingIndex === processingIndex) {
      state.error = error && error.message ? error.message : String(error || "");
    }
    return false;
  }

  if (!isCurrentSageGeneration(document, generation)) {
    return false;
  }

  const state = getSageDocumentState(document, false);
  if (!state || state.processingIndex !== processingIndex) return false;
  if (!Array.isArray(responses) || responses.length !== items.length) {
    state.error = "Sage: неполный ответ сервиса.";
    return false;
  }

  const completed = new Map();
  const additions = [];
  let ignoreKeys;
  for (let index = 0; index < items.length; index += 1) {
    const target = items[index];
    const response = responses[index];
    if (!response?.ok || response.original !== target.text || !sageTargetTextMatchesDocument(document, target)) {
      continue;
    }
    const signature = sageTargetSignature(target.line, target);
    completed.set(sageTargetStateKey(target.line, target), signature);
    if (!response.suggestions?.length) continue;
    ignoreKeys ??= createSageProblemIgnoreKeys(readWorkspaceConfig());
    additions.push(...createProblemsFromSageResult(
      document, documentLineText(document, target.line), target, signature, response, { ignoreKeys },
    ));
  }
  // Commit once per batch. A failed or stale reply stays eligible for resume.
  for (const [key, signature] of completed) state.targetSignatures.set(key, signature);
  const kept = state.problems.filter((problem) => !completed.has(problem.sentenceKey));
  state.problems = additions.length ? sortSageProblems(kept.concat(additions)) : kept;
  return completed.size === targets.length;
}

function resolveSageSuggestionDocumentSpan(document, target, fallbackLineText, localStart, localEnd) {
  if (Array.isArray(target.sourceSpans) && target.sourceSpans.length) {
    const startPos = mapSageLocalOffsetToDocument(target.sourceSpans, localStart);
    const endPos = mapSageLocalOffsetToDocument(target.sourceSpans, localEnd);
    if (!startPos || !endPos || startPos.line !== endPos.line) {
      return null;
    }
    return {
      line: startPos.line,
      start: startPos.character,
      end: endPos.character,
      lineText: documentLineText(document, startPos.line),
    };
  }
  return {
    line: target.line,
    start: target.offset + localStart,
    end: target.offset + localEnd,
    lineText: fallbackLineText,
  };
}

function createProblemsFromSageResult(document, lineText, target, signature, response, payload = {}) {
  if (!response || !response.ok) {
    return [];
  }
  const rawSuggestions = Array.isArray(response.suggestions) ? response.suggestions : [];
  if (!rawSuggestions.length) return [];
  const corrected = stripSageCorrectionArtifacts(String(response.corrected || ""));
  const hasModelChange = response.changed !== false && corrected && corrected !== target.text;

  const seen = new Set();
  const problems = [];
  const ignoreKeys = Object.prototype.hasOwnProperty.call(payload, "ignoreKeys")
    ? payload.ignoreKeys
    : createSageProblemIgnoreKeys(readWorkspaceConfig());

  const pushSuggestionProblem = (suggestion, { requireReplacement = false } = {}) => {
    const localStart = Math.max(0, Number(suggestion.start) || 0);
    const localEnd = Math.max(localStart, Number(suggestion.end) || localStart);
    const fragment = String(suggestion.fragment || target.text.slice(localStart, localEnd)).trim();
    const replacement = String(suggestion.replacement ?? suggestion.label ?? "").trim();
    const isPunctuationDelete =
      !replacement &&
      suggestion.tag === "delete" &&
      (suggestion.category === CORRECTION_CATEGORY_PUNCTUATION || /^[\s.,;:!?…«»“”"'()[\]{}\-–—]+$/u.test(fragment));
    if (!replacement && (requireReplacement || !isPunctuationDelete)) {
      return;
    }
    const mapped = resolveSageSuggestionDocumentSpan(document, target, lineText, localStart, localEnd);
    if (!mapped) {
      return;
    }
    const refined = refineSageSpan(mapped.lineText, mapped.start, mapped.end, fragment, replacement);
    if (!refined || !refined.fragment || refined.fragment === refined.replacement) {
      return;
    }
    refined.line = mapped.line;
    if (shouldIgnoreSageCorrection(refined, ignoreKeys)) {
      return;
    }
    const category =
      suggestion.category || classifyCorrectionCategory(refined.fragment, refined.replacement);
    if (hasMoreCompleteReplacementProblem(problems, refined)) {
      return;
    }
    const dedupeKey = `${mapped.line}:${refined.start}:${refined.end}:${refined.replacement}:${category}`;
    if (seen.has(dedupeKey)) {
      return;
    }
    seen.add(dedupeKey);
    problems.push(createSageCorrectionProblem(document, target, signature, refined, category, response));
  };

  // Python indexes Unicode code points. VS Code measures UTF-16 code units.
  // Suggestions derived by JS below already use the editor's coordinates.
  const offsets = [0];
  if (/[\u{10000}-\u{10ffff}]/u.test(target.text)) {
    for (const char of target.text) offsets.push(offsets.at(-1) + char.length);
  }
  for (const suggestion of rawSuggestions) {
    if (offsets.length === 1) {
      pushSuggestionProblem(suggestion);
    } else if (offsets[suggestion.start] != null && offsets[suggestion.end] != null) {
      pushSuggestionProblem({ ...suggestion, start: offsets[suggestion.start], end: offsets[suggestion.end] });
    }
  }
  // Only recover word-level fixes when the server sent suggestions but they were too
  // coarse/noisy to map. Empty suggestions mean Python already filtered everything.
  if (!problems.length && hasModelChange) {
    for (const suggestion of buildWordDiffSuggestions(target.text, corrected)) {
      pushSuggestionProblem(suggestion, { requireReplacement: true });
    }
  }
  return sortSageProblems(problems);
}

function normalizeReplacementCoverageText(value) {
  return String(value || "")
    .replace(/\s+/gu, "")
    .trim()
    .toLowerCase()
    .replace(/ё/gu, "е");
}

function hasMoreCompleteReplacementProblem(problems, refined) {
  const replacementKey = normalizeReplacementCoverageText(refined.replacement);
  if (!replacementKey) {
    return false;
  }
  return (problems || []).some((problem) => {
    if (!problem || problem.start.line !== refined.line ||
        problem.start.character !== refined.start || problem.end.character !== refined.end) {
      return false;
    }
    const existingKey = normalizeReplacementCoverageText(problem.replacement);
    return existingKey.length > replacementKey.length && existingKey.includes(replacementKey);
  });
}

function createSageCorrectionProblem(document, target, signature, refined, category, response) {
  const originalFragment = String(refined.fragment || "");
  const replacement = String(refined.replacement ?? "");
  const problemLine = Number.isInteger(refined.line) ? refined.line : target.line;
  const start = { line: problemLine, character: refined.start };
  const end = { line: problemLine, character: refined.end };
  const fix = {
    id: stableStringHash(`${originalFragment}\u0001${replacement}\u0001${category}`),
    label: replacement || "удалить",
    replacement,
    fragment: originalFragment,
    start,
    end,
  };
  const details = replacement
    ? `Sage предлагает заменить «${originalFragment}» на «${replacement}».`
    : `Sage предлагает удалить «${originalFragment}».`;
  const legacyKey = createSageProblemKey(document, target, signature, refined, category);
  return {
    kind: PROBLEM_KIND_TEXT_CORRECTION,
    source: SAGE_PROBLEM_SOURCE,
    title: correctionCategoryTitle(category),
    details,
    fragment: originalFragment,
    originalFragment,
    ignoreFragment: refined.ignoreFragment || originalFragment,
    replacement,
    correctionCategory: category,
    isPunctuationCorrection: category === CORRECTION_CATEGORY_PUNCTUATION,
    rankedFixes: [fix],
    documentId: documentProblemDocumentId(document),
    start,
    end,
    line: problemLine,
    sentenceKey: sageTargetStateKey(target.line, target),
    sentenceSignature: signature,
    correctedText: String(response.corrected || ""),
    key: `${legacyKey}|${problemLine}:${refined.start}-${refined.end}`,
    legacyKey,
  };
}

function createSageProblemKey(document, target, signature, refined, category) {
  const originalFragment = String((refined && (refined.originalFragment || refined.fragment)) || "");
  const replacement = String((refined && refined.replacement) ?? "");
  return [
    PROBLEM_KIND_TEXT_CORRECTION,
    documentProblemDocumentId(document),
    sageTargetStateKey(target.line, target),
    stableStringHash(`${originalFragment}\u0001${replacement}\u0001${category || ""}`),
  ].join("|");
}

function removeSageProblemByKey(document, problemKey) {
  const state = getSageDocumentState(document, false);
  if (!state || !problemKey) {
    return false;
  }
  const before = state.problems.length;
  state.problems = state.problems.filter((problem) => problem.key !== problemKey);
  const changed = state.problems.length !== before;
  if (changed) {
    publishSageStateChanged(document);
  }
  return changed;
}

function resolveSageProblemFix(problem) {
  if (!problem || problem.kind !== PROBLEM_KIND_TEXT_CORRECTION) {
    return null;
  }
  const fixes = Array.isArray(problem.rankedFixes) ? problem.rankedFixes : [];
  if (!fixes.length) {
    return problem.replacement ? { replacement: problem.replacement, label: problem.replacement } : null;
  }
  if (problem.sageFixId) {
    return fixes.find((fix) => fix.id === problem.sageFixId) || fixes[0];
  }
  return fixes[0];
}

async function applySageProblemFix(editor, problem) {
  if (!editor || !problem || problem.kind !== PROBLEM_KIND_TEXT_CORRECTION) {
    return false;
  }
  const fix = resolveSageProblemFix(problem);
  if (!fix || typeof fix.replacement !== "string") {
    return false;
  }
  const before = readSageProblemLiveText(editor.document, problem);
  if (before === null) {
    removeSageProblemByKey(editor.document, problem.key);
    return false;
  }
  if (before === String(problem.replacement ?? "")) {
    removeSageProblemByKey(editor.document, problem.key);
    return true;
  }
  const version = editor.document.version;
  const applied = await editor.edit((editBuilder) => {
    editBuilder.replace(
      new vscode.Range(
        new vscode.Position(problem.start.line, problem.start.character),
        new vscode.Position(problem.end.line, problem.end.character),
      ),
      fix.replacement,
    );
  });
  if (applied) {
    void sendManualCorrectionSound(editor.document, version);
    removeSageProblemByKey(editor.document, problem.key);
    showCorrectionMessage(editor.document, correctionReplacementFeedback(before, fix.replacement,
      "Замечание ИИ-проверки снято.", { editor, start: problem.start, version: version + 1 }));
  }
  return applied;
}

function isCurrentSageGeneration(document, generation) {
  const state = getSageDocumentState(document, false);
  return !document.isClosed && !!state && state.active && !state.paused && state.generation === generation;
}

function sortSageProblems(problems) {
  return (problems || []).slice().sort((left, right) => comparePositions(left.start, right.start));
}

function publishSageScanProgress(document, state) {
  const editor = vscode.window?.activeTextEditor;
  if (editor?.document === document && shouldScanDocument(document)) {
    sageProblemsConfig.updateSageScanStatusBar(editor, readWorkspaceConfig());
  }
  if (state?.active && !document.isClosed) {
    const scanned = state.targetSignatures.size;
    setEditorBackgroundTask(document, {
      title: "ИИ-проверка в фоне",
      text: document.fileName || document.uri?.fsPath,
      stepLabel: scanned || state.processingIndex >= 0 ? `${scanned}/${state.targets.length}` : undefined,
    });
  } else {
    setEditorBackgroundTask(document);
  }
}

function publishSageStateChanged(document) {
  publishSageScanProgress(document, getSageDocumentState(document, false));
  try {
    const { clearDocumentProblemsCache } = require("./problem-document-problems");
    clearDocumentProblemsCache();
  } catch {
    // ignore cache clear failures
  }
  try {
    // Only the full problem list and decorations need the debounced refresh.
    sageProblemsConfig.scheduleDocumentDecorationsUpdate(document);
  } catch {
    // ignore UI refresh failures
  }
  for (const listener of sageListeners.get(document) || []) listener();
}

function clearDocumentSageState(document) {
  if (!document) {
    return false;
  }
  setEditorBackgroundTask(document);
  return sageDocumentStates.delete(document);
}

function reportMissingSageDocument() {
  vscode.window?.setStatusBarMessage?.("Нет открытого документа для ИИ-проверки.", 1800);
}

module.exports = {
  SAGE_PROBLEM_SOURCE,
  configureSageCorrectionProblems,
  isSageCorrectionEnabled,
  getSageCorrectionProblems,
  getSageProblemsRevision,
  getSageScanProgress,
  toggleSageDocumentScan,
  rescanCurrentDocument,
  rescanSageDocument,
  restartCurrentSageDocumentScan,
  resumeSageDocumentScan,
  pauseSageDocumentScan,
  clearCurrentSageProblems,
  clearSageDocumentProblems,
  clearDocumentSageState,
  removeSageProblemByKey,
  removeProtectedSageProblems,
  resolveSageProblemFix,
  applySageProblemFix,
  applyProblemReviewEdit,
  onDidChangeSageProblems,
  createProblemsFromSageResult,
  syncSageProblemsForDocumentChange,
  remapSageProblemThroughChanges,
  sageProblemLiveRangeIsValid,
  sageProblemIsResolvedByReplacement,
  installSageDocumentProblemsForTests,
  refreshSageProtectedTermsForOpenDocuments,
  readSageProtectedDictionaryEntries,
  createSageProblemIgnoreKeys,
  shouldIgnoreSageCorrection,
  collectLineCheckTargets: require("./sage-correction-targets").collectLineCheckTargets,
  collectDocumentSentenceTargets: require("./sage-correction-targets").collectDocumentSentenceTargets,
};
