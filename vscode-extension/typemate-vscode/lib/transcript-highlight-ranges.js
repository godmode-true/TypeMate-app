const vscode = require("vscode");
const {
  documentLineText,
  colonStartsTimecode,
  hexColorToRgba,
  normalizeHighlightColor,
} = require("./problem-shared");
const { normalizeSpeakerName } = require("./duplicate-speaker-problems");

const DUPLICATE_SPEAKER_PARAGRAPH_FILL_ALPHA = 0.16;
const DUPLICATE_SPEAKER_OVERVIEW_RULER_ALPHA = 0.95;
const DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR = "#E848C8";
const DEFAULT_STAFF_SPEAKER_LABEL_COLOR = "#b8a4ee";
const DEFAULT_RESPONDENT_SPEAKER_LABEL_COLOR = "#9c7cf5";
const DEFAULT_TIMECODE_HIGHLIGHT_COLOR = "#f8cf6d";
const STAFF_SPEAKER_LABEL_KEYS = new Set(["модератор", "интервьюер"]);
const SPEAKER_LABEL_PREFIX_CAPTURE_PATTERN = /^(\s*(?:.+?):)(\s*)/u;
const TIMECODE_TOKEN_PATTERN = /\d{2}:\d{2}:\d{2}/gu;
const TIMECODE_INTERVAL_IN_BRACKETS_PATTERN =
  /[\(\[][^\n\)\]]*?\d{2}:\d{2}:\d{2}\s*[-–—]\s*\d{2}:\d{2}:\d{2}[^\n\(\[]*?[\)\]]/gu;
const TIMECODE_BRACKETED_SINGLE_PATTERN = /[\(\[][^\n\)\]]*?\d{2}:\d{2}:\d{2}[^\n\(\[]*?[\)\]]/gu;
const TIMECODE_BARE_PATTERN = /(?<![\d:])(\d{2}:\d{2}:\d{2})(?![\d:])/gu;

function isValidTimecodeToken(token) {
  const match = String(token || "").match(/^(\d{2}):(\d{2}):(\d{2})$/u);
  if (!match) {
    return false;
  }

  const minutes = Number(match[2]);
  const seconds = Number(match[3]);
  return minutes >= 0 && minutes <= 59 && seconds >= 0 && seconds <= 59;
}

function collectTimecodeTokens(text) {
  const tokens = [];
  const pattern = new RegExp(TIMECODE_TOKEN_PATTERN.source, TIMECODE_TOKEN_PATTERN.flags);
  let match;

  while ((match = pattern.exec(String(text || ""))) !== null) {
    const token = match[0];
    if (isValidTimecodeToken(token)) {
      tokens.push({
        start: match.index,
        end: match.index + token.length,
        token,
      });
    }
  }

  return tokens;
}

function offsetTimecodeTokenRanges(tokens, baseStart) {
  return tokens.map((token) => ({
    start: baseStart + token.start,
    end: baseStart + token.end,
    token: token.token,
  }));
}

function markCoveredRange(covered, start, end) {
  for (let index = start; index < end; index += 1) {
    covered[index] = true;
  }
}

function isRangeAvailable(covered, start, end) {
  for (let index = start; index < end; index += 1) {
    if (covered[index]) {
      return false;
    }
  }

  return true;
}

function findTimecodeHighlightRangesInText(text) {
  const source = String(text || "");
  const covered = new Array(source.length).fill(false);
  const intervals = [];
  const singles = [];

  const intervalPattern = new RegExp(
    TIMECODE_INTERVAL_IN_BRACKETS_PATTERN.source,
    TIMECODE_INTERVAL_IN_BRACKETS_PATTERN.flags,
  );
  let intervalMatch;
  while ((intervalMatch = intervalPattern.exec(source)) !== null) {
    const start = intervalMatch.index;
    const end = start + intervalMatch[0].length;
    const tokens = collectTimecodeTokens(intervalMatch[0]);
    if (tokens.length < 2) {
      continue;
    }

    intervals.push({ start, end, kind: "interval", tokens: offsetTimecodeTokenRanges(tokens, start) });
    markCoveredRange(covered, start, end);
  }

  const bracketedSinglePattern = new RegExp(
    TIMECODE_BRACKETED_SINGLE_PATTERN.source,
    TIMECODE_BRACKETED_SINGLE_PATTERN.flags,
  );
  let bracketedMatch;
  while ((bracketedMatch = bracketedSinglePattern.exec(source)) !== null) {
    const start = bracketedMatch.index;
    const end = start + bracketedMatch[0].length;
    if (!isRangeAvailable(covered, start, end)) {
      continue;
    }

    const tokens = collectTimecodeTokens(bracketedMatch[0]);
    if (tokens.length !== 1) {
      continue;
    }

    singles.push({ start, end, kind: "single", tokens: offsetTimecodeTokenRanges(tokens, start) });
    markCoveredRange(covered, start, end);
  }

  const barePattern = new RegExp(TIMECODE_BARE_PATTERN.source, TIMECODE_BARE_PATTERN.flags);
  let bareMatch;
  while ((bareMatch = barePattern.exec(source)) !== null) {
    const token = bareMatch[1] || bareMatch[0];
    if (!isValidTimecodeToken(token)) {
      continue;
    }

    const start = bareMatch.index;
    const end = start + token.length;
    if (!isRangeAvailable(covered, start, end)) {
      continue;
    }

    singles.push({ start, end, kind: "single", tokens: [{ start, end, token }] });
    markCoveredRange(covered, start, end);
  }

  return { intervals, singles };
}

function mapTextHighlightRangeToDocumentRange(range, line) {
  const mapped = {
    start: { line, character: range.start },
    end: { line, character: range.end },
  };
  if (range.kind) {
    mapped.kind = range.kind;
  }
  if (Array.isArray(range.tokens) && range.tokens.length > 0) {
    mapped.tokens = range.tokens.map((token) => ({
      start: { line, character: token.start },
      end: { line, character: token.end },
      token: token.token,
    }));
  }
  return mapped;
}

function findTimecodeHighlightRanges(document) {
  if (!document || typeof document.lineCount !== "number") {
    return { intervals: [], singles: [] };
  }

  const intervals = [];
  const singles = [];

  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = documentLineText(document, line);
    const ranges = findTimecodeHighlightRangesInText(lineText);
    ranges.intervals.forEach((range) => {
      intervals.push(mapTextHighlightRangeToDocumentRange(range, line));
    });
    ranges.singles.forEach((range) => {
      singles.push(mapTextHighlightRangeToDocumentRange(range, line));
    });
  }

  return { intervals, singles };
}

function isStaffSpeakerLabel(labelName) {
  return STAFF_SPEAKER_LABEL_KEYS.has(normalizeSpeakerName(labelName));
}

function parseSpeakerLabelPrefixInLine(lineText) {
  const text = String(lineText || "");
  const match = text.match(SPEAKER_LABEL_PREFIX_CAPTURE_PATTERN);
  if (!match || !match[1] || colonStartsTimecode(text, match[1].length - 1)) {
    return null;
  }

  const prefixWithColon = match[1];
  const leadingWhitespaceLength = prefixWithColon.length - prefixWithColon.trimStart().length;
  const labelName = prefixWithColon
    .trim()
    .replace(/:+$/, "")
    .trim();
  if (!labelName) {
    return null;
  }

  return {
    labelName,
    start: leadingWhitespaceLength,
    end: prefixWithColon.length,
    isStaff: isStaffSpeakerLabel(labelName),
  };
}

function findSpeakerLabelHighlightRanges(document) {
  if (!document || typeof document.lineCount !== "number") {
    return { staff: [], respondents: [] };
  }

  const staff = [];
  const respondents = [];

  for (let line = 0; line < document.lineCount; line += 1) {
    const parsed = parseSpeakerLabelPrefixInLine(documentLineText(document, line));
    if (!parsed) {
      continue;
    }

    const range = {
      start: { line, character: parsed.start },
      end: { line, character: parsed.end },
      labelName: parsed.labelName,
    };

    if (parsed.isStaff) {
      staff.push(range);
    } else {
      respondents.push(range);
    }
  }

  return { staff, respondents };
}

function getDuplicateSpeakerParagraphFillColor(config) {
  const source = config && typeof config.get === "function" ? config : { get: (_, fallback) => fallback };
  return normalizeHighlightColor(
    source.get("duplicateSpeakerParagraphFillColor"),
    DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR,
  );
}

function getDuplicateSpeakerHighlightStyle(config) {
  const fillColor = getDuplicateSpeakerParagraphFillColor(config);
  return {
    fillColor,
    backgroundColor: hexColorToRgba(
      fillColor,
      DUPLICATE_SPEAKER_PARAGRAPH_FILL_ALPHA,
      DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR,
    ),
    overviewRulerColor: hexColorToRgba(
      fillColor,
      DUPLICATE_SPEAKER_OVERVIEW_RULER_ALPHA,
      DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR,
    ),
  };
}

function getTranscriptHighlightColors(config) {
  const source = config && typeof config.get === "function" ? config : { get: (_, fallback) => fallback };
  return {
    staffSpeakerLabel: normalizeHighlightColor(
      source.get("staffSpeakerLabelColor"),
      DEFAULT_STAFF_SPEAKER_LABEL_COLOR,
    ),
    respondentSpeakerLabel: normalizeHighlightColor(
      source.get("respondentSpeakerLabelColor"),
      DEFAULT_RESPONDENT_SPEAKER_LABEL_COLOR,
    ),
    timecode: normalizeHighlightColor(source.get("timecodeHighlightColor"), DEFAULT_TIMECODE_HIGHLIGHT_COLOR),
  };
}

function createTimecodeDecorationOptions(matches) {
  return (matches || []).flatMap((match) => {
    const ranges = Array.isArray(match.tokens) && match.tokens.length > 0 ? match.tokens : [match];
    return ranges.map((range) => ({
      range: new vscode.Range(
        new vscode.Position(range.start.line, range.start.character),
        new vscode.Position(range.end.line, range.end.character),
      ),
    }));
  });
}

function createSpeakerLabelDecorationOptions(matches) {
  return createTimecodeDecorationOptions(matches);
}

module.exports = {
  DUPLICATE_SPEAKER_PARAGRAPH_FILL_ALPHA,
  DUPLICATE_SPEAKER_OVERVIEW_RULER_ALPHA,
  DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR,
  DEFAULT_STAFF_SPEAKER_LABEL_COLOR,
  DEFAULT_RESPONDENT_SPEAKER_LABEL_COLOR,
  DEFAULT_TIMECODE_HIGHLIGHT_COLOR,
  findTimecodeHighlightRangesInText,
  findTimecodeHighlightRanges,
  parseSpeakerLabelPrefixInLine,
  isStaffSpeakerLabel,
  findSpeakerLabelHighlightRanges,
  getTranscriptHighlightColors,
  getDuplicateSpeakerParagraphFillColor,
  getDuplicateSpeakerHighlightStyle,
  createTimecodeDecorationOptions,
  createSpeakerLabelDecorationOptions,
};
