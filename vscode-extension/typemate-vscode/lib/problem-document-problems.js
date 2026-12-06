const vscode = require("vscode");
const {
  DISMISSED_PROBLEMS_STORAGE_PREFIX,
  collectDocumentProblems,
  createDocumentProblemOptions,
  filterDismissedProblems,
  findProblemAtPosition,
  findProblemForRange,
  pruneDismissedProblemKeysForChanges,
  sortDocumentProblems,
  stableStringHash,
  documentProblemDocumentId,
} = require("./problems");
const { filterVisibleDocumentProblems, filterNavigableDocumentProblems } = require("./paragraph-punctuation-problems");
const { getNavigationConfig, getProblemNavigationState, clearProblemNavigationKey } = require("./problem-navigation-shared");
const { comparePositions } = require("./problem-shared");
const { readHiddenProblemSignatures, problemReviewSignature } = require("./problem-review-state");
const { getSageCorrectionProblems, getSageProblemsRevision } = require("./sage-correction-problems");
const { collectDocumentTranscriptAutocorrectProblems, transcriptAutocorrectRulesRevision } = require("./transcript-autocorrect-problems");
const { attachSuggestionsToProblems } = require("./problem-fix-utils");
const { russianSpellingRevision, collectRussianSpellingProblems } = require("./russian-spelling-problems");

let documentProblemsCache;
const localProblemsByDocument = new WeakMap();
const navigableProblemsByList = new WeakMap();

function clearDocumentProblemsCache() {
  documentProblemsCache = undefined;
}

function mergeProblemsByKey(...groups) {
  const merged = new Map();
  for (const group of groups) {
    if (!group || typeof group[Symbol.iterator] !== "function") {
      continue;
    }
    for (const problem of group) {
      if (problem && problem.key) {
        merged.set(problem.key, problem);
      }
    }
  }
  return [...merged.values()];
}

function readDismissedProblemKeys(document) {
  const extensionContext = getNavigationConfig().getExtensionContext();
  if (!extensionContext || !extensionContext.workspaceState) {
    return new Set();
  }
  const stored = extensionContext.workspaceState.get(dismissedProblemsStorageKey(document), []);
  return new Set(Array.isArray(stored) ? stored.filter((value) => typeof value === "string" && value.trim()) : []);
}

function dismissedProblemsStorageKey(document) {
  return `${DISMISSED_PROBLEMS_STORAGE_PREFIX}${stableStringHash(documentProblemDocumentId(document))}`;
}

function collectOptionalDocumentProblems(document, config) {
  if (!config) {
    return [];
  }

  const optionalGroups = [];
  if (config.get("sageCorrectionEnabled", true)) {
    optionalGroups.push(getSageCorrectionProblems(document, config));
  }
  if (config.get("transcriptAutocorrectRulesEnabled", false)) {
    optionalGroups.push(collectDocumentTranscriptAutocorrectProblems(document));
  }
  if (!optionalGroups.length) {
    return [];
  }
  return optionalGroups.flat();
}

function documentProblemsConfigToken(config) {
  if (!config || typeof config.get !== "function") {
    return "cfg";
  }
  return [
    config.get("repeatedWordHighlightEnabled", true),
    config.get("speakerNameCheckEnabled", true),
    config.get("singleLetterWordCheckEnabled", true),
    config.get("duplicateSpeakerHighlightEnabled", true),
    config.get("paragraphPunctuationCheckEnabled", true),
    JSON.stringify(config.get("repeatedWordIgnorePairs", [])),
    JSON.stringify(config.get("singleLetterWordExceptions", [])),
    config.get("sageCorrectionEnabled", true),
    config.get("transcriptAutocorrectRulesEnabled", false),
  ].join("|");
}

function documentProblemsCacheKey(document, config, spellingRevision) {
  return [
    document.version,
    documentProblemsConfigToken(config),
    getSageProblemsRevision(document, config),
    config?.get("transcriptAutocorrectRulesEnabled", false) ? transcriptAutocorrectRulesRevision() : "",
    spellingRevision,
  ].join("::");
}

function buildDocumentProblems(document, config, spellingRevision) {
  const localOptions = createDocumentProblemOptions(config);
  const localKey = JSON.stringify([
    document.version,
    localOptions.repeatedWordHighlightEnabled,
    localOptions.duplicateSpeakerHighlightEnabled,
    localOptions.paragraphPunctuationCheckEnabled,
    localOptions.speakerNameCheckEnabled,
    localOptions.singleLetterWordCheckEnabled,
    localOptions.participantNames,
    [...localOptions.speakerLabelExceptionKeys],
    localOptions.singleLetterWordExceptions,
    [...localOptions.ignorePairs],
  ]);
  const cachedLocal = localProblemsByDocument.get(document);
  let syncProblems = cachedLocal?.key === localKey ? cachedLocal.problems : null;
  if (!syncProblems) {
    syncProblems = collectDocumentProblems(document, { ...localOptions, sageCorrectionEnabled: false });
    if (Number.isInteger(document.version)) {
      localProblemsByDocument.set(document, { key: localKey, problems: syncProblems });
    }
  }
  const optionalProblems = collectOptionalDocumentProblems(document, config);
  const mergedProblems = optionalProblems.length
    ? sortDocumentProblems(mergeProblemsByKey(syncProblems, optionalProblems))
    : syncProblems;
  const problemsWithSuggestions = optionalProblems.length
    ? attachSuggestionsToProblems(document, mergedProblems)
    : mergedProblems;
  const spellingProblems = collectRussianSpellingProblems(document, spellingRevision, mergedProblems);
  return spellingProblems.length
    ? sortDocumentProblems([...problemsWithSuggestions, ...spellingProblems])
    : problemsWithSuggestions;
}

function getDocumentProblems(document, config, options = {}) {
  if (!document) {
    return [];
  }
  const spellingRevision = russianSpellingRevision(document, config);
  const key = documentProblemsCacheKey(document, config, spellingRevision);
  if (documentProblemsCache?.document !== document || documentProblemsCache.key !== key) {
    documentProblemsCache = {
      document,
      key,
      all: buildDocumentProblems(document, config, spellingRevision),
      signatures: new WeakMap(),
    };
  }
  const cache = documentProblemsCache;
  if (options.includeDismissed) {
    return cache.all;
  }
  const dismissed = readDismissedProblemKeys(document);
  const dismissedToken = stableStringHash([...dismissed].sort().join("|"));
  const hidden = readHiddenProblemSignatures(document);
  if (cache.filtered?.dismissedToken === dismissedToken && cache.filtered.hidden === hidden) {
    return cache.filtered.problems;
  }
  let problems = filterDismissedProblems(cache.all, dismissed);
  if (hidden?.length) {
    const signatures = new Set(hidden);
    problems = problems.filter((problem) => {
      let signature = cache.signatures.get(problem);
      if (signature === undefined) {
        signature = problemReviewSignature(document, problem);
        cache.signatures.set(problem, signature);
      }
      return !signatures.has(signature);
    });
  }
  cache.filtered = { dismissedToken, hidden, problems };
  return problems;
}

function getVisibleDocumentProblems(document, editor, config, options = {}) {
  return filterVisibleDocumentProblems(getDocumentProblems(document, config, options), editor);
}

function getNavigableDocumentProblems(document, _editor, config, options = {}) {
  const problems = getDocumentProblems(document, config, options);
  let navigable = navigableProblemsByList.get(problems);
  if (!navigable) {
    navigable = filterNavigableDocumentProblems(problems);
    navigableProblemsByList.set(problems, navigable);
  }
  return navigable;
}

function exactSelectedProblem(editor, problems) {
  const selection = editor?.selection;
  if (!selection?.start || !selection.end || editor.selections?.length > 1 || comparePositions(selection.start, selection.end) === 0) {
    return null;
  }
  const items = problems ?? getNavigableDocumentProblems(editor.document, editor, vscode.workspace.getConfiguration("typemate"));
  return items.find((problem) => comparePositions(problem.start, selection.start) === 0 &&
    comparePositions(problem.end, selection.end) === 0) || null;
}

function findDocumentProblemByKey(document, problemKey, config) {
  if (!document || !problemKey) {
    return null;
  }
  return getDocumentProblems(document, config).find((problem) => problem.key === problemKey) || null;
}

function findDocumentProblemAtPosition(document, position, config, editor) {
  const problems = editor
    ? getVisibleDocumentProblems(document, editor, config)
    : getDocumentProblems(document, config);
  return findProblemAtPosition(problems, position);
}

function findDocumentProblemForRange(document, range, config, editor) {
  const problems = editor
    ? getVisibleDocumentProblems(document, editor, config)
    : getDocumentProblems(document, config);
  return findProblemForRange(problems, range);
}

async function pruneDismissedProblemsForDocumentChange(event, updateProblemStatusBars) {
  const extensionContext = getNavigationConfig().getExtensionContext();
  if (
    !event ||
    !event.document ||
    !extensionContext ||
    !extensionContext.workspaceState ||
    !Array.isArray(event.contentChanges) ||
    event.contentChanges.length === 0
  ) {
    return false;
  }
  const storageKey = dismissedProblemsStorageKey(event.document);
  const stored = extensionContext.workspaceState.get(storageKey, []);
  const next = pruneDismissedProblemKeysForChanges(stored, event.contentChanges);
  if (next.length === (Array.isArray(stored) ? stored.length : 0)) {
    return false;
  }
  await extensionContext.workspaceState.update(storageKey, next.length ? next : undefined);
  clearDocumentProblemsCache();
  if (getProblemNavigationState().documentId === documentProblemDocumentId(event.document)) {
    clearProblemNavigationKey();
  }
  getNavigationConfig().scheduleRepeatedWordDecorationsUpdate(event.document);
  if (typeof updateProblemStatusBars === "function") {
    updateProblemStatusBars();
  }
  return true;
}

module.exports = {
  readDismissedProblemKeys,
  dismissedProblemsStorageKey,
  clearDocumentProblemsCache,
  getDocumentProblems,
  getVisibleDocumentProblems,
  getNavigableDocumentProblems,
  exactSelectedProblem,
  findDocumentProblemAtPosition,
  findDocumentProblemForRange,
  findDocumentProblemByKey,
  pruneDismissedProblemsForDocumentChange,
};
