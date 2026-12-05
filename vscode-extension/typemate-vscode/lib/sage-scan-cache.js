const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const { getTypeMateDataDir, readSageServerEndpoint } = require("./typemate-paths");
const { acceptedWordsVersion } = require("./accepted-words");
const { documentProblemDocumentId, stableStringHash, documentLineText, PROBLEM_KIND_TEXT_CORRECTION } = require("./problem-shared");
const { collectDocumentSentenceTargets, sentenceCheckSignature, sentenceStateKey } = require("./sage-correction-targets");

// Bump whenever the on-disk shape OR the detection logic changes so stale caches
// from older builds are discarded instead of permanently masking real errors.
const CACHE_VERSION = 12;
const CACHE_DIR_NAME = "sage-scan-cache";

const saveTimers = new Map();

// The accurate (background-scan) model that produced a cache. Detections differ
// per model, so a cache built by another model must not be trusted.
function currentSageModelId() {
  try {
    const endpoint = readSageServerEndpoint();
    return endpoint && endpoint.model ? String(endpoint.model) : "";
  } catch {
    return "";
  }
}

function cacheDirectory() {
  return path.join(getTypeMateDataDir(), CACHE_DIR_NAME);
}

function cacheFilePath(document) {
  const id = document && document.uri ? document.uri.fsPath || document.uri.toString() : "";
  const hash = crypto.createHash("sha256").update(id).digest("hex").slice(0, 20);
  return path.join(cacheDirectory(), `${hash}.json`);
}

function canPersistDocument(document) {
  return !!(document && document.uri && document.uri.scheme === "file" && document.uri.fsPath);
}

function documentFingerprint(document) {
  const sentences = collectDocumentSentenceTargets(document);
  if (!sentences.length) {
    return "";
  }
  return stableStringHash(
    sentences.map((item) => sentenceCheckSignature(item.line, item)).join("\u0002"),
  );
}

function serializeProblem(problem, sentenceOffset) {
  const problemStart = Number(problem && problem.start && problem.start.character) || 0;
  const problemEnd = Number(problem && problem.end && problem.end.character) || problemStart;
  const rankedFixes = (Array.isArray(problem.rankedFixes) ? problem.rankedFixes : []).map((fix) => {
    const fixStart = fix && fix.start && Number.isInteger(fix.start.character) ? fix.start.character : problemStart;
    const fixEnd = fix && fix.end && Number.isInteger(fix.end.character) ? fix.end.character : problemEnd;
    return {
      id: fix.id,
      label: fix.label,
      replacement: fix.replacement,
      isPreferred: fix.isPreferred,
      relStart: fixStart - sentenceOffset,
      relEnd: fixEnd - sentenceOffset,
    };
  });
  return {
    kind: problem.kind,
    correctionCategory: problem.correctionCategory,
    relStart: problemStart - sentenceOffset,
    relEnd: problemEnd - sentenceOffset,
    title: problem.title,
    details: problem.details,
    fragment: problem.fragment,
    rankedFixes,
  };
}

function deserializeProblem(document, line, sentenceOffset, item) {
  const relStart = Math.max(0, Number(item.relStart) || 0);
  const relEndRaw = Number(item.relEnd);
  const relEnd = Number.isFinite(relEndRaw) ? Math.max(relStart, relEndRaw) : relStart;
  const startCharacter = sentenceOffset + relStart;
  const endCharacter = sentenceOffset + relEnd;
  const fragment = item.fragment || "";
  const category = item.correctionCategory || "";
  const lineText = documentLineText(document, line);
  const keyParts = [
    item.kind || PROBLEM_KIND_TEXT_CORRECTION,
    category,
    `${line}:${startCharacter}-${line}:${endCharacter}`,
    String(fragment).trim().toLowerCase(),
    stableStringHash(lineText),
  ];
  const rankedFixes = (Array.isArray(item.rankedFixes) ? item.rankedFixes : []).map((fix) => ({
    id: fix.id,
    label: fix.label,
    replacement: fix.replacement,
    isPreferred: fix.isPreferred,
    start: { line, character: sentenceOffset + (Number(fix.relStart) || 0) },
    end: { line, character: sentenceOffset + (Number(fix.relEnd) || 0) },
  }));
  return {
    kind: item.kind,
    correctionCategory: category,
    start: { line, character: startCharacter },
    end: { line, character: endCharacter },
    title: item.title,
    details: item.details,
    fragment,
    rankedFixes,
    documentId: documentProblemDocumentId(document),
    key: keyParts.join("|"),
  };
}

function collectSentenceProblems(state, line, target) {
  const start = target.offset;
  const end = target.offset + target.text.length;
  return state.problems.filter(
    (problem) =>
      problem.start.line === line &&
      problem.start.character >= start &&
      problem.end.character <= end,
  );
}

function buildCachePayload(document, state) {
  const sentences = collectDocumentSentenceTargets(document);
  const entries = [];
  for (const item of sentences) {
    const signature = sentenceCheckSignature(item.line, item);
    const key = sentenceStateKey(item.line, item);
    if (state.sentenceHashes.get(key) !== signature) {
      continue;
    }
    const problems = collectSentenceProblems(state, item.line, item);
    entries.push({
      signature,
      problems: problems.map((problem) => serializeProblem(problem, item.offset)),
    });
  }
  return {
    version: CACHE_VERSION,
    modelId: currentSageModelId(),
    acceptedWordsVersion: acceptedWordsVersion(),
    documentPath: document.uri.fsPath,
    fingerprint: documentFingerprint(document),
    initialScanComplete: !!state.initialScanComplete,
    entries,
    savedAt: new Date().toISOString(),
  };
}

function restoreSageScanCache(document, state) {
  if (!canPersistDocument(document) || !state || state.cacheRestored) {
    return false;
  }
  state.cacheRestored = true;

  const filePath = cacheFilePath(document);
  if (!fs.existsSync(filePath)) {
    return false;
  }

  let payload;
  try {
    payload = JSON.parse(fs.readFileSync(filePath, "utf8"));
  } catch {
    return false;
  }

  if (!payload || payload.version !== CACHE_VERSION) {
    return false;
  }

  // A cache built by a different accurate model would surface a different set of
  // errors, so discard it and let the current model rescan. When we cannot read
  // the running model yet (endpoint not up), skip the check rather than wrongly
  // throwing away a valid cache.
  const liveModel = currentSageModelId();
  if (liveModel && payload.modelId && payload.modelId !== liveModel) {
    return false;
  }

  if (payload.acceptedWordsVersion !== acceptedWordsVersion()) {
    return false;
  }

  const bySignature = new Map();
  for (const entry of payload.entries || []) {
    if (entry && entry.signature) {
      bySignature.set(entry.signature, entry);
    }
  }

  // Restore per sentence: every sentence whose text is byte-for-byte what it was
  // when cached gets its problems + "already scanned" hash back instantly. This
  // makes editing one sentence rescan ONLY that sentence (the rest stay cached)
  // instead of forcing a whole-document rescan.
  const restoredProblems = [];
  const seenKeys = new Set();
  let totalSentences = 0;
  let matchedSentences = 0;
  for (const item of collectDocumentSentenceTargets(document)) {
    totalSentences += 1;
    const signature = sentenceCheckSignature(item.line, item);
    const cached = bySignature.get(signature);
    if (!cached) {
      continue;
    }
    matchedSentences += 1;
    const key = sentenceStateKey(item.line, item);
    state.sentenceHashes.set(key, signature);
    for (const problemItem of cached.problems || []) {
      const problem = deserializeProblem(document, item.line, item.offset, problemItem);
      if (!seenKeys.has(problem.key)) {
        seenKeys.add(problem.key);
        restoredProblems.push(problem);
      }
    }
  }

  if (matchedSentences === 0) {
    return false;
  }

  state.problems = restoredProblems;
  // Only treat the document as fully scanned (and therefore skip the background
  // scan) when EVERY current sentence was restored from a cache that itself
  // finished scanning. Otherwise leave it incomplete so the scan resumes and
  // fills in just the changed/new sentences (cached ones are skipped by hash).
  const allMatched = totalSentences > 0 && matchedSentences === totalSentences;
  state.initialScanComplete = allMatched && !!payload.initialScanComplete;
  return true;
}

function saveSageScanCacheNow(document, state) {
  if (!canPersistDocument(document) || !state) {
    return;
  }
  const payload = buildCachePayload(document, state);
  if (!payload.entries.length && !payload.initialScanComplete) {
    return;
  }
  try {
    fs.mkdirSync(cacheDirectory(), { recursive: true });
    const filePath = cacheFilePath(document);
    const tempPath = `${filePath}.tmp`;
    fs.writeFileSync(tempPath, JSON.stringify(payload), "utf8");
    fs.renameSync(tempPath, filePath);
  } catch {
    // Cache must never break scanning.
  }
}

function scheduleSaveSageScanCache(document, state, delayMs = 400) {
  if (!canPersistDocument(document) || !state) {
    return;
  }
  const key = document.uri.fsPath;
  const existing = saveTimers.get(key);
  if (existing) {
    clearTimeout(existing);
  }
  saveTimers.set(
    key,
    setTimeout(() => {
      saveTimers.delete(key);
      saveSageScanCacheNow(document, state);
    }, Math.max(50, Number(delayMs) || 400)),
  );
}

function clearSageScanCache(document) {
  if (!canPersistDocument(document)) {
    return;
  }
  const key = document.uri.fsPath;
  const timer = saveTimers.get(key);
  if (timer) {
    clearTimeout(timer);
    saveTimers.delete(key);
  }
  try {
    fs.unlinkSync(cacheFilePath(document));
  } catch {
    // ignore
  }
}

module.exports = {
  restoreSageScanCache,
  saveSageScanCacheNow,
  scheduleSaveSageScanCache,
  clearSageScanCache,
};
