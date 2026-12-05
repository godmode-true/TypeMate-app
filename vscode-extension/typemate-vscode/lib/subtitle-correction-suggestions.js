const crypto = require("node:crypto");
const fs = require("node:fs/promises");
const path = require("node:path");
const { getTypeMateDataDir } = require("./typemate-paths");
const { russianWordForms, wordKey } = require("./russian-word-forms");

const WORD = /^\p{L}{4,32}$/u;
const OFFERED_WORD = /^\s*[«„“"]?(\p{L}{4,32})(?![\p{L}\p{N}_-])/u;
const WORD_END = /^(?:[ \t,.!?;:…»)]|\r?\n)$/u;
const RUSSIAN_WORD = /^[а-яё]{4,32}$/u;
const TYPED_RUSSIAN_WORD = /^[А-ЯЁ]?[а-яё]{3,31}$/u;
const RUSSIAN_KEY_ROWS = ["йцукенгшщзхъ", "фывапролджэ", "ячсмитьбю"];
const OFFER_MAX_AGE_MS = 10000;
const MIN_SHARED_STEM_LENGTH = 4;
const MAX_DIFFERING_PREFIX_LENGTH = 5;
const DOCUMENT_TYPES = new Set(["file", "untitled"]);
const untitledKeys = new WeakMap();

let currentOffer = null;
const knownWordForOffer = new WeakMap();

function subtitleOfferedWord(text) {
  return OFFERED_WORD.exec(text || "")?.[1]?.toLowerCase() || "";
}

function subtitleWordEdit(source, typed) {
  const a = Array.from(source);
  const b = Array.from(typed);
  if (Math.abs(a.length - b.length) > 1) return null;
  let first = 0;
  while (first < a.length && first < b.length && a[first] === b[first]) first++;
  const restMatches = (fromA, fromB) => a.slice(fromA).join("") === b.slice(fromB).join("");
  if (a.length < b.length) return restMatches(first, first + 1) ? { kind: "insert", first } : null;
  if (a.length > b.length) return restMatches(first + 1, first) ? { kind: "delete", first } : null;
  if (first === a.length) return null;
  if (restMatches(first + 1, first + 1)) return { kind: "substitute", first };
  return a[first] === b[first + 1] && a[first + 1] === b[first] && restMatches(first + 2, first + 2)
    ? { kind: "transpose", first } : null;
}

function areNeighboringRussianKeys(left, right) {
  if (!left || !right) return false;
  const row = RUSSIAN_KEY_ROWS.findIndex((keys) => keys.includes(left));
  const otherRow = RUSSIAN_KEY_ROWS.findIndex((keys) => keys.includes(right));
  if (row < 0 || otherRow < 0 || Math.abs(row - otherRow) > 1) return false;
  return Math.abs(RUSSIAN_KEY_ROWS[row].indexOf(left) - RUSSIAN_KEY_ROWS[otherRow].indexOf(right)) <= 1;
}

function isAutomaticTypoShape(source, typed, { kind, first }) {
  if (kind === "transpose") return first > 0 || source.length >= 5;
  if (kind === "delete") return first > 0 && first < source.length - 1 && (first >= 2 || source.length >= 5);
  if (kind === "insert" && (typed[first] === typed[first - 1] || typed[first] === typed[first + 1])) {
    return true;
  }
  // For a wrong or stray key, require matching letters at both ends.
  if (source.length < 5 || first < 2 || first >= source.length) return false;
  if (kind === "insert") {
    return areNeighboringRussianKeys(typed[first], source[first]) ||
      areNeighboringRussianKeys(typed[first], source[first - 1]);
  }
  return first < source.length - 1 && areNeighboringRussianKeys(typed[first], source[first]);
}

function currentOfferWordMatches(offer) {
  const { document, line, start, character, typed, separator } = offer;
  if (line >= document.lineCount) return false;
  const text = document.lineAt(line).text;
  if (/[\p{L}\p{N}_-]/u.test(text[start - 1] || "") || text.slice(start, character) !== typed) return false;
  return separator.endsWith("\n") ? text.length === character && line + 1 < document.lineCount
    : text.startsWith(separator, character);
}

function checkTypedWord(offer, isKnown) {
  if (!knownWordForOffer.has(offer)) {
    knownWordForOffer.set(offer, isKnown(offer.replacement));
  }
  return knownWordForOffer.get(offer);
}

async function createSubtitleTypoCorrectionPlan(offer, isProtectedWord, isKnown = russianWordForms.isKnown) {
  if (!offer?.automaticTypo || !currentOfferWordMatches(offer) || isProtectedWord(offer.typed)) return null;
  // The offer supplies the correction. Check only the user's spelling so we
  // do not swap two valid words or require a specialist term in the lexicon.
  if (await checkTypedWord(offer, isKnown) !== false || !currentOfferWordMatches(offer)) {
    return null;
  }
  const { line, start, character, source, typed } = offer;
  return {
    start: { line, character: start },
    end: { line, character },
    replacement: typed[0] === typed[0].toLowerCase() ? source : source[0].toUpperCase() + source.slice(1),
  };
}

function clearSubtitleCorrectionOffer(document) {
  if (!document || currentOffer?.document === document) currentOffer = null;
}

async function completeSubtitleWordAfterDifferentPrefix(document, position, isKnown = russianWordForms.isKnown) {
  const offer = currentOffer;
  if (!offer || offer.document !== document || offer.line !== position.line || offer.character !== position.character ||
      offer.version !== document.version || Date.now() - offer.at > OFFER_MAX_AGE_MS ||
      !RUSSIAN_WORD.test(offer.source) || !TYPED_RUSSIAN_WORD.test(offer.typed)) {
    return null;
  }

  const { source, typed, version } = offer;
  const line = document.lineAt(position.line).text;
  if (line.slice(offer.start, position.character) !== typed || line.slice(position.character).trim()) return null;
  const sourceKey = wordKey(source);
  const typedKey = wordKey(typed);
  if (sourceKey.startsWith(typedKey)) return null;

  for (let headLength = 1; headLength <= MAX_DIFFERING_PREFIX_LENGTH; headLength++) {
    const sharedStem = typedKey.slice(headLength);
    if (sharedStem.length < MIN_SHARED_STEM_LENGTH) break;
    const sourceStart = sourceKey.indexOf(sharedStem);
    if (sourceStart < 1 || sourceStart > MAX_DIFFERING_PREFIX_LENGTH) continue;
    const sourceEnd = sourceStart + sharedStem.length;
    if (sourceEnd >= source.length || sourceKey.indexOf(sharedStem, sourceStart + 1) !== -1) return null;

    const insertText = source.slice(sourceEnd);
    const completionText = typed + insertText;
    const known = await isKnown(completionText);
    if (known === true && currentOffer === offer && document.version === version) {
      return { insertText, prefix: typed, completionText, appendOnly: true, subtitleSourceKey: offer.subtitleSourceKey };
    }
    return null;
  }
  return null;
}

function rememberSubtitleCorrectionOffer(document, visible, job) {
  if (visible?.appendOnly) return;
  const source = subtitleOfferedWord(visible?.completionText);
  const typed = visible?.typedWord || "";
  if (!source || !visible?.subtitleSourceKey || !DOCUMENT_TYPES.has(document.uri.scheme) ||
      !wordKey(source).startsWith(wordKey(typed)) || typed.length >= source.length) {
    // Another type of suggestion can appear while completing this same word.
    // It must not discard the subtitle word that was already offered here.
    if (visible?.subtitleSourceKey || currentOffer?.document !== document || currentOffer.version !== document.version ||
        currentOffer.line !== visible?.line || currentOffer.start !== visible.wordStart ||
        currentOffer.character !== visible.character || currentOffer.typed !== typed) {
      clearSubtitleCorrectionOffer(document);
    }
    return;
  }
  currentOffer = {
    document, source, typed, version: document.version, at: Date.now(),
    line: visible.line, start: visible.wordStart, character: visible.character,
    subtitleSourceKey: visible.subtitleSourceKey,
    jobId: typeof job?.id === "string" ? job.id : "",
    subtitlePath: typeof job?.subtitlePath === "string" ? job.subtitlePath : "",
  };
  if (RUSSIAN_WORD.test(source)) void russianWordForms.prepare();
}

function reconcileSubtitleCorrectionSelection(event) {
  const offer = currentOffer;
  if (!offer || event.textEditor.document !== offer.document) return;
  const caret = event.selections.length === 1 && event.selections[0].isEmpty ? event.selections[0].active : null;
  if (caret?.line !== offer.line || caret.character !== offer.character) clearSubtitleCorrectionOffer();
}

function captureSubtitleCorrection(event) {
  const offer = currentOffer;
  if (!offer || event.document !== offer.document) return null;
  const change = event.contentChanges.length === 1 ? event.contentChanges[0] : null;
  const at = change?.range.start;
  if (event.reason !== undefined || change?.rangeLength !== 0 || at?.line !== offer.line ||
      at.character !== offer.character || event.document.version !== offer.version + 1 ||
      Date.now() - offer.at > OFFER_MAX_AGE_MS) {
    clearSubtitleCorrectionOffer();
    return null;
  }
  if (/^\p{L}$/u.test(change.text) && offer.typed.length < 32) {
    offer.typed += change.text;
    offer.character += change.text.length;
    offer.version = event.document.version;
    offer.at = Date.now();
    return null;
  }

  clearSubtitleCorrectionOffer();
  const replacement = offer.typed.toLowerCase();
  if (!WORD_END.test(change.text) || !WORD.test(replacement)) return null;
  const sourceKey = wordKey(offer.source);
  const typedKey = wordKey(replacement);
  const edit = subtitleWordEdit(sourceKey, typedKey);
  if (!edit) return null;
  const automaticTypo = RUSSIAN_WORD.test(offer.source) && TYPED_RUSSIAN_WORD.test(offer.typed) &&
    isAutomaticTypoShape(sourceKey, typedKey, edit);
  const reviewEligible = replacement.startsWith(offer.source.slice(0, 2));
  return automaticTypo || reviewEligible ? { ...offer, replacement, separator: change.text, automaticTypo, reviewEligible } : null;
}

function hash(value) {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function documentIdentity(document) {
  if (document.uri.scheme === "untitled") {
    if (!untitledKeys.has(document)) untitledKeys.set(document, crypto.randomUUID());
    return untitledKeys.get(document);
  }
  const filename = path.normalize(document.uri.fsPath);
  return process.platform === "win32" ? filename.toLowerCase() : filename;
}

async function saveSubtitleCorrection(offer, dataDir = getTypeMateDataDir(), isKnown = russianWordForms.isKnown) {
  const { document, line, start, source, replacement, jobId, subtitlePath } = offer;
  if (!offer.reviewEligible || !currentOfferWordMatches(offer)) return false;
  // A still-misspelled word is not evidence for a future transcription rule.
  if (offer.automaticTypo) {
    if (await checkTypedWord(offer, isKnown) !== true || !currentOfferWordMatches(offer)) return false;
  }

  const group = hash(JSON.stringify([documentIdentity(document), jobId, subtitlePath.toLowerCase()]));
  const occurrence = hash(JSON.stringify([source, replacement, line, start]));
  const title = path.basename(document.fileName || document.uri.fsPath || "Без имени").replace(/[\r\n\t\0]/gu, " ").slice(0, 180);
  const directory = path.join(dataDir, "subtitle-correction-suggestions");
  const file = path.join(directory, `${group}-${occurrence}.tsv`);
  const temp = `${file}.${crypto.randomUUID()}.tmp`;
  const payload = [source, replacement, title, jobId, subtitlePath].join("\t");
  await fs.mkdir(directory, { recursive: true });
  try {
    await fs.writeFile(temp, payload, { encoding: "utf8", flag: "wx" });
    // One marker per pair and writing position, including across extension hosts.
    await fs.rename(temp, file);
  } catch (error) {
    const mayBeConcurrentWrite = ["EEXIST", "EPERM", "EACCES", "EBUSY"].includes(error.code);
    const existing = mayBeConcurrentWrite ? await fs.readFile(file, "utf8").catch(() => null) : null;
    if (existing !== payload) throw error;
  } finally {
    await fs.rm(temp, { force: true });
  }
  return true;
}

module.exports = {
  createSubtitleTypoCorrectionPlan,
  completeSubtitleWordAfterDifferentPrefix,
  rememberSubtitleCorrectionOffer,
  clearSubtitleCorrectionOffer,
  reconcileSubtitleCorrectionSelection,
  captureSubtitleCorrection,
  saveSubtitleCorrection,
};
