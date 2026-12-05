const { extractSpeakerSpeech, splitCheckSentences } = require("./sage-correction-filters");
const { documentLineText, stableStringHash } = require("./problem-shared");

const SAGE_MIN_LINE_LENGTH = 3;
const SAGE_MIN_WORD_LENGTH = 4;
const SAGE_MIN_SENTENCE_CHARS = 3;
const SAGE_TARGET_SCOPE_SENTENCE = "sentence";
const SAGE_TARGET_SCOPE_SPEAKER_TURN = "speakerTurn";
const SAGE_TARGET_SCOPE_PARAGRAPH = "paragraph";
const DEFAULT_SAGE_TARGET_SCOPE = SAGE_TARGET_SCOPE_PARAGRAPH;
// Soft hint only: paragraphs are never split for progress counting. Very long
// replies are still one target; the model truncates input tokens itself.
const SAGE_MAX_SPEAKER_TURN_TARGET_CHARS = 4000;

function normalizeSageTargetScope(scope) {
  if (scope === SAGE_TARGET_SCOPE_SENTENCE) {
    return SAGE_TARGET_SCOPE_SENTENCE;
  }
  // speakerTurn is kept as a compatibility alias for paragraph mode.
  return SAGE_TARGET_SCOPE_PARAGRAPH;
}

function normalizeSageTargetOptions(options = {}) {
  return {
    scope: normalizeSageTargetScope(options.scope),
    maxTargetChars: Math.max(200, Number(options.maxTargetChars) || SAGE_MAX_SPEAKER_TURN_TARGET_CHARS),
  };
}

function speechTargetBase(lineText) {
  const trimmed = String(lineText || "").trim();
  if (trimmed.length < SAGE_MIN_LINE_LENGTH) {
    return null;
  }

  const speech = extractSpeakerSpeech(lineText);
  const rawText = String(speech.text || "");
  const leading = rawText.length - rawText.trimStart().length;
  const text = rawText.trim();
  if (text.length < SAGE_MIN_LINE_LENGTH) {
    return null;
  }

  return {
    text,
    offset: speech.offset + leading,
  };
}

function collectLineSentenceTargets(lineText, minSentenceChars = SAGE_MIN_SENTENCE_CHARS) {
  const base = speechTargetBase(lineText);
  if (!base) {
    return [];
  }

  const sentences = splitCheckSentences(base.text, minSentenceChars);
  if (!sentences.length) {
    return [];
  }

  return sentences.map((sentence) => ({
    text: sentence.text,
    offset: base.offset + sentence.offset,
    scope: SAGE_TARGET_SCOPE_SENTENCE,
  }));
}

function collectLineSpeakerTurnTargets(lineText, options = {}) {
  void options;
  const base = speechTargetBase(lineText);
  if (!base) {
    return [];
  }
  // One paragraph / speaker reply = one Sage target. Do not carve into opaque
  // 600-char fragments — that made progress look stuck and meaningless.
  return [
    {
      text: base.text,
      offset: base.offset,
      scope: SAGE_TARGET_SCOPE_PARAGRAPH,
    },
  ];
}

function collectLineSageTargets(lineText, options = {}) {
  const { scope } = normalizeSageTargetOptions(options);
  if (scope === SAGE_TARGET_SCOPE_SENTENCE) {
    return collectLineSentenceTargets(lineText);
  }
  return collectLineSpeakerTurnTargets(lineText, options);
}

function collectLineCheckTargets(lineText, options = {}) {
  return collectLineSageTargets(lineText, options);
}

function collectDocumentSentenceTargets(document) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const targets = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    for (const target of collectLineSentenceTargets(lineText)) {
      targets.push({ line, ...target });
    }
  }
  return targets;
}

function buildPlainParagraphSource(entries) {
  const spans = [];
  let text = "";
  for (const entry of entries || []) {
    const speech = extractSpeakerSpeech(entry.lineText);
    if (speech.hasSpeaker) {
      continue;
    }
    const raw = String(speech.text || "");
    const leading = raw.length - raw.trimStart().length;
    const trimmed = raw.trim();
    if (!trimmed) {
      continue;
    }
    if (text.length) {
      text += " ";
    }
    const joinedStart = text.length;
    text += trimmed;
    spans.push({
      line: entry.line,
      character: speech.offset + leading,
      length: trimmed.length,
      joinedStart,
    });
  }
  return { text, spans };
}

function clipSourceSpans(paragraphSpans, targetOffset, targetLength) {
  const targetEnd = targetOffset + targetLength;
  const clipped = [];
  for (const span of paragraphSpans || []) {
    const spanEnd = span.joinedStart + span.length;
    if (spanEnd <= targetOffset || span.joinedStart >= targetEnd) {
      continue;
    }
    const overlapStart = Math.max(span.joinedStart, targetOffset);
    const overlapEnd = Math.min(spanEnd, targetEnd);
    clipped.push({
      line: span.line,
      character: span.character + (overlapStart - span.joinedStart),
      length: overlapEnd - overlapStart,
      localStart: overlapStart - targetOffset,
    });
  }
  return clipped;
}

function mapSageLocalOffsetToDocument(sourceSpans, localOffset) {
  const spans = Array.isArray(sourceSpans) ? sourceSpans : [];
  if (!spans.length) {
    return null;
  }
  const offset = Math.max(0, Number(localOffset) || 0);
  for (let index = 0; index < spans.length; index += 1) {
    const span = spans[index];
    const spanEnd = span.localStart + span.length;
    if (offset < span.localStart) {
      if (index === 0) {
        return { line: span.line, character: span.character };
      }
      const previous = spans[index - 1];
      return { line: previous.line, character: previous.character + previous.length };
    }
    if (offset <= spanEnd) {
      return { line: span.line, character: span.character + (offset - span.localStart) };
    }
  }
  const last = spans[spans.length - 1];
  return { line: last.line, character: last.character + last.length };
}

function reconstructSageTargetText(document, target) {
  if (!target) {
    return "";
  }
  if (!Array.isArray(target.sourceSpans) || !target.sourceSpans.length) {
    const lineText = documentLineText(document, target.line);
    return lineText.slice(target.offset, target.offset + String(target.text || "").length);
  }
  let rebuilt = "";
  for (let index = 0; index < target.sourceSpans.length; index += 1) {
    const span = target.sourceSpans[index];
    const lineText = documentLineText(document, span.line);
    const piece = lineText.slice(span.character, span.character + span.length);
    if (index > 0) {
      rebuilt += " ";
    }
    rebuilt += piece;
  }
  return rebuilt;
}

function sageTargetTextMatchesDocument(document, target) {
  return reconstructSageTargetText(document, target) === String((target && target.text) || "");
}

function plainLineHasRussianSpeech(lineText) {
  return /[А-Яа-яЁё]/u.test(String(lineText || ""));
}

function plainLineLooksSoftWrapped(lineText) {
  const trimmed = String(lineText || "").trim();
  if (!trimmed || !plainLineHasRussianSpeech(trimmed)) {
    return false;
  }
  const core = trimmed.replace(/[»"'\)\]]+$/u, "");
  return !/[.!?…:;]$/u.test(core);
}

function pushDocumentTargetsFromParagraph(targets, entries, options) {
  const paragraph = buildPlainParagraphSource(entries);
  if (paragraph.text.length < SAGE_MIN_LINE_LENGTH || !plainLineHasRussianSpeech(paragraph.text)) {
    return;
  }

  const lineTargets = collectLineSageTargets(paragraph.text, options);
  for (const target of lineTargets) {
    const sourceSpans = clipSourceSpans(paragraph.spans, target.offset, target.text.length);
    if (!sourceSpans.length) {
      continue;
    }
    const anchor = sourceSpans[0];
    targets.push({
      line: anchor.line,
      offset: anchor.character,
      text: target.text,
      scope: target.scope,
      sourceSpans,
    });
  }
}

function collectDocumentSageTargets(document, options = {}) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const targets = [];
  let plainEntries = [];

  const flushPlain = () => {
    if (!plainEntries.length) {
      return;
    }
    pushDocumentTargetsFromParagraph(targets, plainEntries, options);
    plainEntries = [];
  };

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    if (!String(lineText || "").trim()) {
      flushPlain();
      continue;
    }
    const speech = extractSpeakerSpeech(lineText);
    if (speech.hasSpeaker) {
      flushPlain();
      for (const target of collectLineSageTargets(lineText, options)) {
        targets.push({ line, ...target });
      }
      continue;
    }
    if (plainEntries.length) {
      const previous = plainEntries[plainEntries.length - 1];
      if (!plainLineLooksSoftWrapped(previous.lineText) || !plainLineHasRussianSpeech(lineText)) {
        flushPlain();
      }
    }
    plainEntries.push({ line, lineText });
  }
  flushPlain();
  return targets;
}

function findSentenceAtCursor(document, position) {
  if (!document || !position || typeof document.lineAt !== "function") {
    return null;
  }

  const line = Number(position.line) || 0;
  if (line < 0 || line >= document.lineCount) {
    return null;
  }

  const lineText = documentLineText(document, line);
  const targets = collectLineSentenceTargets(lineText);
  if (!targets.length) {
    return null;
  }

  const cursor = Number(position.character) || 0;
  let containing = null;
  let lastBefore = null;

  for (const target of targets) {
    const start = target.offset;
    const end = target.offset + target.text.length;
    if (cursor >= start && cursor <= end) {
      containing = { line, ...target };
    }
    if (end <= cursor) {
      lastBefore = { line, ...target };
    }
  }

  return containing || lastBefore;
}

function sentenceCheckSignature(line, target) {
  return sageTargetSignature(line, target);
}

function sentenceStateKey(line, target) {
  return sageTargetStateKey(line, target);
}

function sageTargetSignature(line, target) {
  return stableStringHash(`${line}\u0001${target.scope || ""}\u0001${target.offset}\u0001${target.text}`);
}

function sageTargetStateKey(line, target) {
  return `${line}:${target.offset}`;
}

function lineCheckSignature(lineText, options = {}) {
  return stableStringHash(
    `${lineText}\u0001${collectLineSageTargets(lineText, options)
      .map((target) => `${target.scope}:${target.offset}:${target.text}`)
      .join("|")}`,
  );
}

module.exports = {
  SAGE_MIN_LINE_LENGTH,
  SAGE_MIN_WORD_LENGTH,
  SAGE_MIN_SENTENCE_CHARS,
  SAGE_TARGET_SCOPE_SENTENCE,
  SAGE_TARGET_SCOPE_SPEAKER_TURN,
  SAGE_TARGET_SCOPE_PARAGRAPH,
  DEFAULT_SAGE_TARGET_SCOPE,
  SAGE_MAX_SPEAKER_TURN_TARGET_CHARS,
  normalizeSageTargetScope,
  collectLineSentenceTargets,
  collectLineSpeakerTurnTargets,
  collectLineSageTargets,
  collectLineCheckTargets,
  collectDocumentSentenceTargets,
  collectDocumentSageTargets,
  mapSageLocalOffsetToDocument,
  reconstructSageTargetText,
  sageTargetTextMatchesDocument,
  findSentenceAtCursor,
  sentenceCheckSignature,
  sentenceStateKey,
  sageTargetSignature,
  sageTargetStateKey,
  lineCheckSignature,
};
