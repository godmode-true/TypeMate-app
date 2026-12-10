const vscode = require("vscode");
const { correctionReplacementFeedback, showCorrectionMessage } = require("./sage-autocorrect-feedback");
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
  buildSageInferencePayload,
  buildWordDiffSuggestions,
  refineSageSpan,
  stripSageCorrectionArtifacts,
  stripSageInferencePrefix,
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
const SAGE_SCAN_COMPLETE_MESSAGE_MS = 1800;

let sageProblemsConfig = {
  scheduleDocumentDecorationsUpdate: () => {},
  updateProblemStatusBars: () => {},
  readParticipantNames: () => [],
  readEnabledHotstringAbbreviations: () => new Set(),
  readEnabledHotstringTitleWords: () => new Set(),
};

const sageDocumentStates = new WeakMap();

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
      scanned: 0,
      total: 0,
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

function remapSageProblemThroughChanges(problem, changes) {
  if (!problem || !problem.start || !problem.end) {
    return null;
  }
  if (problem.start.line !== problem.end.line) {
    return null;
  }

  const edits = (Array.isArray(changes) ? changes : []).map(contentChangeRange).filter(Boolean);
  if (!edits.length) {
    return problem;
  }

  let start = { ...problem.start };
  let end = { ...problem.end };

  for (let index = edits.length - 1; index >= 0; index -= 1) {
    const change = edits[index];
    if (contentChangeInsertsNewline(change) || change.start.line !== change.end.line) {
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

function syncSageProblemsForDocumentChange(event) {
  if (!event || !event.document || !Array.isArray(event.contentChanges) || event.contentChanges.length === 0) {
    return false;
  }
  const state = getSageDocumentState(event.document, false);
  if (!state || !Array.isArray(state.problems) || state.problems.length === 0) {
    return false;
  }

  const nextProblems = [];
  const resolvedCorrections = [];
  let destroyed = false;
  for (const problem of state.problems) {
    const remapped = remapSageProblemThroughChanges(problem, event.contentChanges);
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
  if (resolvedCorrections.length) {
    const { originalFragment, replacement } = resolvedCorrections[0];
    showCorrectionMessage(event.document, correctionReplacementFeedback(originalFragment, replacement, "Замечание ИИ-проверки снято."));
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

// Backward-compatible alias used by older tests/callers.
function sageProblemFragmentMatchesDocument(document, problem) {
  return sageProblemLiveRangeIsValid(document, problem);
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
  const total = Math.max(0, Number(state.total) || 0);
  const scanned = Math.max(0, Number(state.scanned) || 0);
  const started = state.active === true || state.paused === true || state.completed === true || total > 0 || scanned > 0;
  const visibleProblems = getSageCorrectionProblems(document, config);
  return {
    visible: true,
    started,
    active: state.active === true,
    paused: state.paused === true,
    completed: state.completed === true,
    scanned,
    total,
    processingIndex: Number.isFinite(Number(state.processingIndex)) ? Number(state.processingIndex) : -1,
    waitingSince: Number(state.waitingSince) || 0,
    stallHint: state.stallHint === true,
    percent: total > 0 ? Math.min(100, Math.round((scanned / total) * 100)) : 0,
    error: state.error || "",
    problemCount: visibleProblems.length,
  };
}

function canContinueSageDocumentScan(state) {
  if (!state || state.active) {
    return false;
  }
  if (state.paused) {
    return true;
  }
  if (!state.completed) {
    return false;
  }
  const signatures =
    state.targetSignatures instanceof Map ? state.targetSignatures.size : 0;
  return signatures > 0 || Number(state.scanned) > 0;
}

async function toggleSageDocumentScan(document, config) {
  const targetDocument = document || (vscode.window && vscode.window.activeTextEditor?.document);
  if (!targetDocument) {
    safeStatusBarMessage("Нет открытого документа для проверки Sage.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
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
    safeStatusBarMessage("Нет открытого документа для проверки Sage.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  return toggleSageDocumentScan(editor.document, config);
}

async function restartCurrentSageDocumentScan() {
  const editor = vscode.window && vscode.window.activeTextEditor;
  if (!editor) {
    safeStatusBarMessage("Нет открытого документа для проверки Sage.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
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

async function rescanSageDocument(document, config) {
  if (!document || !isSageCorrectionEnabled(config) || !shouldScanDocument(document)) {
    return false;
  }
  configureSageCorrectionService({
    modelId: configGet(config, "sageModelId", undefined),
    batchSize: configGet(config, "sageBatchSize", undefined),
    threads: configGet(config, "sageThreads", undefined),
    processPriority: configGet(config, "sageProcessPriority", undefined),
  });

  const targets = collectDocumentSageTargets(document, readSageTargetOptions(config));
  const state = getSageDocumentState(document, true);
  state.generation += 1;
  state.active = true;
  state.paused = false;
  state.completed = false;
  state.error = "";
  state.scanned = 0;
  state.total = targets.length;
  state.processingIndex = -1;
  state.waitingSince = Date.now();
  state.stallHint = false;
  state.problems = [];
  state.targets = targets;
  state.targetSignatures = new Map();
  publishSageStateChanged(document);

  if (!targets.length) {
    state.active = false;
    state.completed = true;
    publishSageStateChanged(document);
    safeStatusBarMessage("Sage: в документе нет подходящих абзацев для проверки.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
    return true;
  }

  startSageDocumentScan(document, config, state);
  return true;
}

async function resumeSageDocumentScan(document, config) {
  if (!document || !isSageCorrectionEnabled(config) || !shouldScanDocument(document)) {
    return false;
  }
  const state = getSageDocumentState(document, false);
  if (!canContinueSageDocumentScan(state)) {
    return rescanSageDocument(document, config);
  }

  const continuingAfterPause = state.paused === true;
  configureSageCorrectionService({
    modelId: configGet(config, "sageModelId", undefined),
    batchSize: configGet(config, "sageBatchSize", undefined),
    threads: configGet(config, "sageThreads", undefined),
    processPriority: configGet(config, "sageProcessPriority", undefined),
  });

  const targets = collectDocumentSageTargets(document, readSageTargetOptions(config));
  const previousSignatures = state.targetSignatures instanceof Map ? state.targetSignatures : new Map();
  const nextSignatures = new Map();
  let resumedIndex = 0;
  for (let index = 0; index < targets.length; index += 1) {
    const target = targets[index];
    const key = sageTargetStateKey(target.line, target);
    const signature = sageTargetSignature(target.line, target);
    if (previousSignatures.get(key) !== signature) {
      break;
    }
    nextSignatures.set(key, signature);
    resumedIndex = index + 1;
  }
  state.generation += 1;
  state.active = true;
  state.paused = false;
  state.completed = false;
  state.error = "";
  state.targets = targets;
  state.targetSignatures = nextSignatures;
  state.total = targets.length;
  state.scanned = Math.max(0, Math.min(resumedIndex, targets.length));
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.problems = state.problems.filter((problem) => sageProblemFragmentMatchesDocument(document, problem));
  publishSageStateChanged(document);

  if (!targets.length || state.scanned >= targets.length) {
    state.active = false;
    state.completed = true;
    publishSageStateChanged(document);
    safeStatusBarMessage(`Sage: проверка завершена, замечаний: ${state.problems.length}.`, SAGE_SCAN_COMPLETE_MESSAGE_MS);
    return true;
  }

  startSageDocumentScan(document, config, state);
  safeStatusBarMessage(
    continuingAfterPause
      ? "Sage: проверка продолжена с места паузы."
      : "Sage: проверка продолжена с места остановки.",
    SAGE_SCAN_COMPLETE_MESSAGE_MS,
  );
  return true;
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
  // Keep the shared Sage process warm so resume does not reload 1–3GB again.
  safeStatusBarMessage("Sage: проверка поставлена на паузу.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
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
  state.scanned = 0;
  state.total = 0;
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.error = "";
  state.problems = [];
  state.targets = [];
  state.targetSignatures = new Map();
  publishSageStateChanged(document);
  safeStatusBarMessage("Sage: подчеркивания очищены.", SAGE_SCAN_COMPLETE_MESSAGE_MS);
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

function remapRankedFixesThroughChange(problem, change) {
  if (!problem || !Array.isArray(problem.rankedFixes)) {
    return problem;
  }
  const nextFixes = problem.rankedFixes.map((fix) => {
    if (!fix || !fix.start || !fix.end) {
      return {
        ...fix,
        start: problem.start,
        end: problem.end,
      };
    }
    const remapped = remapSageProblemThroughChanges(
      { start: fix.start, end: fix.end },
      [change],
    );
    if (!remapped) {
      return {
        ...fix,
        start: problem.start,
        end: problem.end,
      };
    }
    return {
      ...fix,
      start: remapped.start,
      end: remapped.end,
    };
  });
  return {
    ...problem,
    rankedFixes: nextFixes,
  };
}

function applySingleLineSageChange(state, document, change) {
  if (!state || !Array.isArray(state.problems) || !change) {
    return [];
  }
  const nextProblems = [];
  for (const problem of state.problems) {
    const remapped = remapSageProblemThroughChanges(problem, [change]);
    if (!remapped) {
      continue;
    }
    const withFixes = remapRankedFixesThroughChange(remapped, change);
    const live = document ? refreshSageProblemLiveFields(document, withFixes) : withFixes;
    if (!live) {
      continue;
    }
    if (document && sageProblemIsResolvedByReplacement(document, live)) {
      continue;
    }
    nextProblems.push(live);
  }
  state.problems = nextProblems;
  return nextProblems;
}

function applyMultilineSageChange(state, document, change) {
  if (!state || !Array.isArray(state.problems) || !change || !change.range) {
    return [];
  }
  const insertText = String(change.text || "");
  const lineDelta = insertText.split("\n").length - 1 - (change.range.end.line - change.range.start.line);
  const isPureInsert =
    change.range.start.line === change.range.end.line &&
    change.range.start.character === change.range.end.character;
  const affected = [];
  const nextProblems = [];

  for (const problem of state.problems) {
    if (
      isPureInsert &&
      insertText.includes("\n") &&
      change.range.start.line === problem.start.line &&
      change.range.start.character >= problem.end.character
    ) {
      nextProblems.push(remapRankedFixesThroughChange(problem, change));
      continue;
    }
    if (isPureInsert && insertText.includes("\n") && change.range.start.line < problem.start.line) {
      const shifted = {
        ...problem,
        start: { line: problem.start.line + lineDelta, character: problem.start.character },
        end: { line: problem.end.line + lineDelta, character: problem.end.character },
        line: problem.start.line + lineDelta,
        rankedFixes: (Array.isArray(problem.rankedFixes) ? problem.rankedFixes : []).map((fix) => {
          if (!fix || !fix.start || !fix.end) {
            return {
              ...fix,
              start: { line: problem.start.line + lineDelta, character: problem.start.character },
              end: { line: problem.end.line + lineDelta, character: problem.end.character },
            };
          }
          return {
            ...fix,
            start: { line: fix.start.line + lineDelta, character: fix.start.character },
            end: { line: fix.end.line + lineDelta, character: fix.end.character },
          };
        }),
      };
      nextProblems.push(shifted);
      continue;
    }

    const remapped = remapSageProblemThroughChanges(problem, [change]);
    if (!remapped) {
      affected.push(problem);
      continue;
    }
    nextProblems.push(remapRankedFixesThroughChange(remapped, change));
  }

  if (state.sentenceHashes instanceof Map && lineDelta !== 0) {
    const nextHashes = new Map();
    for (const [key, signature] of state.sentenceHashes.entries()) {
      const colon = String(key).indexOf(":");
      if (colon <= 0) {
        nextHashes.set(key, signature);
        continue;
      }
      const line = Number(String(key).slice(0, colon));
      if (!Number.isFinite(line)) {
        nextHashes.set(key, signature);
        continue;
      }
      if (change.range.end.line < line) {
        nextHashes.set(`${line + lineDelta}${String(key).slice(colon)}`, signature);
        continue;
      }
      nextHashes.set(key, signature);
    }
    state.sentenceHashes = nextHashes;
  }

  state.problems = nextProblems;
  return affected;
}

function failSageDocumentScan(document, state, message) {
  state.active = false;
  state.completed = true;
  state.processingIndex = -1;
  state.waitingSince = 0;
  state.stallHint = false;
  state.error = message;
  publishSageStateChanged(document);
  safeStatusBarMessage(message, 3500);
}

function startSageDocumentScan(document, config, state) {
  const { generation, targets, scanned } = state;
  void runSageDocumentScan(document, config, targets, generation, scanned).catch((error) => {
    if (isCurrentSageGeneration(document, generation)) {
      console.warn("TypeMate: Sage document check failed", error);
      failSageDocumentScan(document, state, "Не удалось завершить ИИ-проверку.");
    }
  });
}

async function runSageDocumentScan(document, config, targets, generation, startIndex = 0) {
  const state = getSageDocumentState(document, false);
  if (!state || state.generation !== generation) {
    return false;
  }

  state.waitingSince = state.waitingSince || Date.now();
  publishSageStateChanged(document);
  let loadTickTimer = null;
  try {
    loadTickTimer = setInterval(() => {
      if (!isCurrentSageGeneration(document, generation)) {
        return;
      }
      publishSageStateChanged(document);
    }, 1000);
    const ready = await ensureSageCorrectionService();
    if (!isCurrentSageGeneration(document, generation)) {
      return false;
    }
    if (!ready) {
      failSageDocumentScan(document, state, "Локальная ИИ-проверка недоступна. Проверьте компонент Sage в TypeMate.");
      return false;
    }
  } finally {
    if (loadTickTimer) {
      clearInterval(loadTickTimer);
      loadTickTimer = null;
    }
  }

  const timeoutMs = getSageRequestTimeoutMs(config);
  const firstIndex = Math.max(0, Math.min(Number(startIndex) || 0, targets.length));
  let failedBatches = 0;
  // One paragraph at a time so the counter always means "абзац N" and a stall
  // can skip a single unit instead of freezing a multi-fragment batch.
  for (let index = firstIndex; index < targets.length; index += 1) {
    if (!isCurrentSageGeneration(document, generation)) {
      return false;
    }
    state.processingIndex = index;
    state.waitingSince = Date.now();
    state.stallHint = false;
    publishSageStateChanged(document);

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
          publishSageStateChanged(document);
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
        scanSageTargetBatch(document, [targets[index]], generation, timeoutMs).then((ok) => ({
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

    const ok = race && race.kind === "result" && race.ok;
    if (race && race.kind === "stall") {
      failedBatches += 1;
      state.error = "Sage: абзац завис — сервис перезапущен, идём дальше.";
      safeStatusBarMessage("Sage: зависание, перезапуск и пропуск абзаца.", 2500);
      await ensureSageCorrectionService();
    } else if (!ok) {
      failedBatches += 1;
      state.error = state.error || "Sage: часть запросов не выполнена.";
      await ensureSageCorrectionService();
    }

    if (!isCurrentSageGeneration(document, generation)) {
      return false;
    }
    state.processingIndex = -1;
    state.stallHint = false;
    state.waitingSince = 0;
    state.scanned = Math.min(targets.length, index + 1);
    publishSageStateChanged(document);
    await yieldToExtensionHost();
  }

  if (!isCurrentSageGeneration(document, generation)) {
    return false;
  }
  state.active = false;
  state.paused = false;
  state.completed = true;
  if (failedBatches > 0) {
    state.error = state.error || "Часть абзацев не удалось проверить.";
    safeStatusBarMessage("ИИ-проверка завершена частично. Нажмите на статус, чтобы продолжить.", 4000);
  } else {
    state.error = "";
    safeStatusBarMessage(`Sage: проверка завершена, замечаний: ${state.problems.length}.`, SAGE_SCAN_COMPLETE_MESSAGE_MS);
  }
  publishSageStateChanged(document);
  return failedBatches === 0;
}

function yieldToExtensionHost() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

async function scanSageTargetBatch(document, targets, generation, timeoutMs) {
  const items = [];
  for (const target of targets || []) {
    if (!sageTargetTextMatchesDocument(document, target)) {
      continue;
    }
    const lineText = documentLineText(document, target.line);
    const signature = sageTargetSignature(target.line, target);
    items.push({
      target,
      signature,
      payload: buildSageInferencePayload(lineText, target.text),
    });
  }

  if (!items.length) {
    return false;
  }

  let responses;
  try {
    responses = await requestSageCorrections(
      items.map((item) => item.payload.requestText),
      timeoutMs,
    );
  } catch (error) {
    const state = getSageDocumentState(document, false);
    if (state && state.generation === generation) {
      state.error = error && error.message ? error.message : String(error || "");
    }
    return false;
  }

  if (!isCurrentSageGeneration(document, generation)) {
    return false;
  }

  if (!Array.isArray(responses) || responses.length !== items.length) {
    const state = getSageDocumentState(document, false);
    if (state && state.generation === generation) {
      state.error = "Sage: неполный ответ сервиса.";
    }
    return false;
  }

  let okCount = 0;
  let createdProblems = 0;
  for (let index = 0; index < items.length; index += 1) {
    const item = items[index];
    const response = responses[index];
    if (!response?.ok || !sageTargetTextMatchesDocument(document, item.target)) {
      continue;
    }
    okCount += 1;
    const currentLineText = documentLineText(document, item.target.line);
    const problems = createProblemsFromSageResult(
      document,
      currentLineText,
      item.target,
      item.signature,
      response,
      item.payload,
    );
    createdProblems += problems.length;
    replaceSentenceSageProblems(document, item.target, item.signature, problems, generation);
  }
  if (createdProblems > 0) {
    publishSageStateChanged(document);
  }
  return okCount === items.length;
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
  const corrected = stripSageCorrectionArtifacts(
    stripSageInferencePrefix(String(response.corrected || ""), payload.prefixLength || 0),
  );
  const hasModelChange = response.changed !== false && corrected && corrected !== target.text;
  // Empty suggestions from Python are authoritative (known→known swaps already filtered).
  // Keep going only when the server sent suggestions and/or a usable corrected text.
  if (!hasModelChange && !rawSuggestions.length) {
    return [];
  }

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

  for (const suggestion of rawSuggestions) {
    pushSuggestionProblem(suggestion);
  }
  // Only recover word-level fixes when the server sent suggestions but they were too
  // coarse/noisy to map. Empty suggestions mean Python already filtered everything.
  if (!problems.length && hasModelChange && rawSuggestions.length) {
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

function replaceSentenceSageProblems(document, target, signature, problems, generation) {
  const state = getSageDocumentState(document, false);
  if (!state || state.generation !== generation) {
    return false;
  }
  const key = sageTargetStateKey(target.line, target);
  state.problems = [
    ...state.problems.filter((problem) => problem.sentenceKey !== key),
    ...problems,
  ];
  state.problems = sortSageProblems(state.problems);
  state.targetSignatures.set(key, signature);
  return true;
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
    removeSageProblemByKey(editor.document, problem.key);
    showCorrectionMessage(editor.document, correctionReplacementFeedback(before, fix.replacement, "Замечание ИИ-проверки снято."));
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

function publishSageStateChanged(document) {
  const state = getSageDocumentState(document, false);
  if (state?.active && !state.paused && !document.isClosed) {
    const percent = state.total > 0 ? Math.floor((state.scanned * 100) / state.total) : undefined;
    setEditorBackgroundTask(document, {
      title: "ИИ-проверка",
      text: document.fileName || document.uri?.fsPath,
      percent,
    });
  } else {
    setEditorBackgroundTask(document);
  }
  try {
    const { clearDocumentProblemsCache } = require("./problem-document-problems");
    clearDocumentProblemsCache();
  } catch {
    // ignore cache clear failures
  }
  try {
    // Status bars refresh via onDecorationsUpdated after this debounce — avoid a
    // second full getDocumentProblems pass on every Sage remap/keystroke.
    sageProblemsConfig.scheduleDocumentDecorationsUpdate(document);
  } catch {
    // ignore UI refresh failures
  }
}

function clearDocumentSageState(document) {
  if (!document) {
    return false;
  }
  setEditorBackgroundTask(document);
  return sageDocumentStates.delete(document);
}

function safeStatusBarMessage(message, timeoutMs) {
  try {
    if (vscode.window && typeof vscode.window.setStatusBarMessage === "function") {
      vscode.window.setStatusBarMessage(message, timeoutMs);
    }
  } catch {
    // ignore status bar failures
  }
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
  applySingleLineSageChange,
  applyMultilineSageChange,
  createProblemsFromSageResult,
  syncSageProblemsForDocumentChange,
  remapSageProblemThroughChanges,
  sageProblemFragmentMatchesDocument,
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
