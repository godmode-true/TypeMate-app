const http = require("http");
const https = require("https");
const vscode = require("vscode");
const { RIGHT_STATUS_PRIORITY } = require("./status-bar-order");
const { parseSrtTime, isSubtitleGapPlaceholderText, stripSubtitleMarkup } = require("./srt-parse");
const { hasExactVlcMediaIdentity, mediaIdentityForVlcStatus } = require("./typemate-status");
const { exactSelectedProblem } = require("./problem-document-problems");
const { readTypeMateState } = require("./typemate-job-actions");

const VLC_TIMECODE_LINK_COMMAND = "typemate.seekVlcToTimecode";
const VLC_SELECTION_SEEK_COMMAND = "typemate.seekVlcToSelection";
const VLC_TIMECODE_SEEK_BACK_SECONDS = 0.5;
const UNCLEAR_MARK_LEAD_SECONDS = 2;
const VLC_TIMECODE_PATTERN = /(?<![\d:])(\d{2}):(\d{2}):(\d{2})(?![\d:])/gu;
const SRT_CUE_TIMING_LINE =
  /^(\d{2}:\d{2}:\d{2}[,.]\d{1,3})\s*-->\s*(\d{2}:\d{2}:\d{2}[,.]\d{1,3})\s*$/u;
const DEFAULT_VLC_STATUS_URL = "http://127.0.0.1:8080/requests/status.xml";
const DEFAULT_VLC_AUTH_HEADER = "Basic OjAwMDA=";
const VLC_COMMAND_TIMEOUT_MS = 450;
const VLC_TIMECODE_MOUSE_DEDUP_MS = 250;
const VLC_SELECTION_SEEK_STATUS_BAR_PRIORITY = RIGHT_STATUS_PRIORITY.vlcSeek;
const VLC_SELECTION_SEEK_MIN_CHARS = 2;
const VLC_SELECTION_SEEK_UPDATE_DEBOUNCE_MS = 50;
const VLC_SELECTION_SEEK_PARTIAL_MIN_WORDS = 3;
const VLC_SELECTION_SEEK_MAX_CHARS = 3600;
const VLC_SELECTION_SEEK_MAX_WORDS = 180;
const VLC_SELECTION_SEEK_MAX_CUE_GAP = 3;
const VLC_SELECTION_SPEAKER_PREFIX =
  /^(?:модератор|респондент|интервьюер|доктор|пациент|\p{Lu}[\p{L}\p{M}'’.-]*(?:[ \t]+\p{Lu}[\p{L}\p{M}'’.-]*){0,2})(?:[ \t]+\d{1,3})?[ \t]*:[ \t]*/u;

let linkConfig = {
  readVlcStatus: async () => ({ time: -1, filename: "", state: "" }),
  sendVlcCommand: sendVlcCommandRequest,
  shouldHideTypeMateAuxiliaryStatus: () => false,
  getSubtitleSeekCorpus: () => ({ blocks: [], preferredTime: null, subtitlePath: "" }),
};
let lastMouseSelection = { key: "", tick: 0 };
let vlcSelectionSeekStatusBar = null;
let pendingVlcSelectionSeekStatusBarTimer = null;
let selectionSeekRevision = 0;
const indexedSubtitleBlocks = new WeakMap();
const cachedPlaybackMarks = new WeakMap();
let listeningToNextMark = false;

function configureVlcTimecodeLinks(config = {}) {
  linkConfig = { ...linkConfig, ...config };
}

function formatSecondsAsVlcTimecode(seconds) {
  const total = Math.max(0, Math.floor(Number(seconds) || 0));
  const hours = String(Math.floor(total / 3600)).padStart(2, "0");
  const minutes = String(Math.floor((total % 3600) / 60)).padStart(2, "0");
  const secs = String(total % 60).padStart(2, "0");
  return `${hours}:${minutes}:${secs}`;
}

function parseSrtCueStartSeconds(lineText) {
  const match = String(lineText || "").trim().match(SRT_CUE_TIMING_LINE);
  if (!match) {
    return null;
  }
  const seconds = parseSrtTime(match[1]);
  if (!Number.isFinite(seconds) || seconds < 0) {
    return null;
  }
  return {
    seconds,
    timecode: formatSecondsAsVlcTimecode(seconds),
    rawStart: match[1],
  };
}

function findNearestPrecedingSrtCueTime(document, position, lookback = Infinity) {
  if (!document || !position || typeof position.line !== "number" || typeof document.lineCount !== "number") {
    return null;
  }
  if (position.line < 0 || position.line >= document.lineCount) {
    return null;
  }

  for (let line = position.line; line >= Math.max(0, position.line - lookback); line -= 1) {
    let lineText = "";
    try {
      lineText = document.lineAt(line).text;
    } catch {
      continue;
    }
    const cue = parseSrtCueStartSeconds(lineText);
    if (cue) {
      return { ...cue, line, source: "srt" };
    }
  }
  return null;
}

function findNearestPrecedingEditorialTimecode(document, position, lookback = Infinity) {
  if (!document || !position || typeof position.line !== "number" || typeof document.lineCount !== "number") {
    return null;
  }
  if (position.line < 0 || position.line >= document.lineCount) {
    return null;
  }

  for (let line = position.line; line >= Math.max(0, position.line - lookback); line -= 1) {
    let lineText = "";
    try {
      lineText = document.lineAt(line).text;
    } catch {
      continue;
    }
    const ranges = findVlcTimecodeLinkRangesInText(lineText);
    if (!ranges.length) {
      continue;
    }
    const maxCharacter = line === position.line ? position.character : Number.POSITIVE_INFINITY;
    let best = null;
    for (const range of ranges) {
      if (range.end > maxCharacter) {
        continue;
      }
      best = range;
    }
    if (best) {
      return {
        seconds: best.seconds,
        timecode: best.timecode,
        line,
        source: "editorial",
      };
    }
  }
  return null;
}

function resolveVlcSeekTargetForDocumentPosition(document, position) {
  return (
    findNearestPrecedingSrtCueTime(document, position) ||
    findNearestPrecedingEditorialTimecode(document, position) ||
    null
  );
}

function normalizeVlcSeekSearchText(text) {
  return String(text || "")
    .normalize("NFC")
    .toLocaleLowerCase("ru-RU")
    .replace(/ё/gu, "е");
}

function stripVlcSeekSpeakerPrefix(text) {
  return String(text || "")
    .trimStart()
    .replace(VLC_SELECTION_SPEAKER_PREFIX, "")
    .replace(/\s+/gu, " ")
    .trim();
}

function extractVlcSeekWords(text) {
  const speech = String(text || "").split(/\r?\n/u).map(stripVlcSeekSpeakerPrefix).join(" ");
  return normalizeVlcSeekSearchText(speech).match(/[\p{L}\p{N}]+/gu) || [];
}

function subtitleBlockPlainText(block) {
  if (!block) {
    return "";
  }
  if (typeof block.text === "string" && block.text.trim()) {
    return block.text;
  }
  if (!Array.isArray(block.words) || !block.words.length) {
    return "";
  }

  const withSeparators = block.words
    .map((word) => {
      const before = word && word.before ? String(word.before) : "";
      const text = word && word.text ? String(word.text) : "";
      const after = word && word.after ? String(word.after) : "";
      return `${before}${text}${after}`;
    })
    .join("");
  if (/\s/u.test(withSeparators)) {
    return withSeparators.replace(/\s+/gu, " ").trim();
  }

  return block.words
    .map((word) => String((word && word.text) || "").trim())
    .filter(Boolean)
    .join(" ");
}

function parseSrtCuesForSeek(content) {
  const cues = [];
  const entries = String(content || "").split(/\r?\n\s*\r?\n/u);
  for (const entry of entries) {
    const lines = entry
      .split(/\r?\n/u)
      .map((line) => line.trim())
      .filter(Boolean);
    const timeLineIndex = lines.findIndex((line) => line.includes("-->"));
    if (timeLineIndex < 0) {
      continue;
    }
    const timeMatch = lines[timeLineIndex].match(
      /(\d{2}:\d{2}:\d{2}[,.]\d{1,3})\s*-->\s*(\d{2}:\d{2}:\d{2}[,.]\d{1,3})/u,
    );
    if (!timeMatch) {
      continue;
    }
    const text = stripSubtitleMarkup(lines.slice(timeLineIndex + 1).join(" "));
    if (isSubtitleGapPlaceholderText(text)) {
      continue;
    }
    const seconds = parseSrtTime(timeMatch[1]);
    if (!Number.isFinite(seconds) || seconds < 0) {
      continue;
    }
    cues.push({
      start: seconds,
      end: parseSrtTime(timeMatch[2]),
      text,
    });
  }
  return cues;
}

function indexVlcSeekWords(blocks) {
  const previous = indexedSubtitleBlocks.get(blocks);
  if (previous) {
    return previous;
  }

  const words = [];
  const offsetsByPair = new Map();
  let previousEnd = -Infinity;
  let segment = 0;
  for (const block of blocks) {
    const seconds = Number(block && block.start);
    if (!Number.isFinite(seconds) || seconds < 0) {
      continue;
    }
    const cueWords = extractVlcSeekWords(subtitleBlockPlainText(block));
    if (!cueWords.length) {
      continue;
    }
    if (seconds - previousEnd > VLC_SELECTION_SEEK_MAX_CUE_GAP) {
      segment += 1;
    }
    for (const text of cueWords) {
      const preceding = words.at(-1);
      if (preceding?.segment === segment) {
        const pair = preceding.text + " " + text;
        if (!offsetsByPair.has(pair)) {
          offsetsByPair.set(pair, []);
        }
        offsetsByPair.get(pair).push(words.length - 1);
      }
      words.push({ text, seconds, segment });
    }
    previousEnd = Math.max(seconds, Number(block.end) || seconds);
  }
  const index = { words, offsetsByPair };
  indexedSubtitleBlocks.set(blocks, index);
  return index;
}

function bestVlcSeekOccurrence(seconds, preferredTime) {
  const times = [...seconds].sort((left, right) => left - right);
  if (!times.length || times.at(-1) - times[0] <= VLC_SELECTION_SEEK_MAX_CUE_GAP) {
    return times[0];
  }
  if (!Number.isFinite(preferredTime) || preferredTime < 0) {
    return undefined;
  }
  times.sort((left, right) => Math.abs(left - preferredTime) - Math.abs(right - preferredTime));
  const nearest = times[0];
  const nearestDistance = Math.abs(nearest - preferredTime);
  const rival = times.find((time) => Math.abs(time - nearest) > VLC_SELECTION_SEEK_MAX_CUE_GAP);
  return nearestDistance <= 60 && Math.abs(rival - preferredTime) >= nearestDistance + 5
    ? nearest
    : undefined;
}

function findBestCueForSelectedText(blocks, selectedText, preferredTime = null) {
  if (!Array.isArray(blocks) || !blocks.length) {
    return null;
  }
  const query = extractVlcSeekWords(String(selectedText || "").slice(0, VLC_SELECTION_SEEK_MAX_CHARS))
    .slice(0, VLC_SELECTION_SEEK_MAX_WORDS);
  if (!query.length || (query.length === 1 && query[0].length < 5)) {
    return null;
  }

  const index = indexVlcSeekWords(blocks);
  let bestOffset = 0;
  let bestLength = 0;
  const times = new Set();
  if (query.length === 1) {
    bestLength = 1;
    for (const word of index.words) {
      if (word.text === query[0]) {
        times.add(word.seconds);
      }
    }
  } else {
    const minimum = Math.min(query.length, VLC_SELECTION_SEEK_PARTIAL_MIN_WORDS);
    for (let offset = 0; offset + minimum <= query.length; offset += 1) {
      const starts = index.offsetsByPair.get(query[offset] + " " + query[offset + 1]) || [];
      for (const start of starts) {
        const { seconds, segment } = index.words[start];
        let length = 2;
        while (offset + length < query.length) {
          const word = index.words[start + length];
          if (word?.segment !== segment || word.text !== query[offset + length]) {
            break;
          }
          length += 1;
        }
        if (length < minimum || length < bestLength) {
          continue;
        }
        if (length > bestLength) {
          bestOffset = offset;
          bestLength = length;
          times.clear();
        }
        if (offset === bestOffset) {
          times.add(seconds);
        }
      }
      if (bestLength >= query.length - offset) {
        break;
      }
    }
  }

  const seconds = bestVlcSeekOccurrence(times, preferredTime);
  return seconds === undefined ? null : {
    seconds,
    timecode: formatSecondsAsVlcTimecode(seconds),
    source: bestLength === query.length ? "subtitle-text" : "subtitle-text-partial",
    matchWords: bestLength,
    matchChars: query.slice(bestOffset, bestOffset + bestLength).join(" ").length,
  };
}

function readSubtitleSeekCorpus(document, status) {
  try {
    return linkConfig.getSubtitleSeekCorpus(document, status) || {};
  } catch {
    return {};
  }
}

function resolveVlcSeekTargetFromSubtitleText(selectedText, document, status) {
  const corpus = readSubtitleSeekCorpus(document, status);
  return findBestCueForSelectedText(corpus.blocks, selectedText, corpus.preferredTime);
}

function selectionTextForVlcSeek(document, selection) {
  if (!document || !selection || isEmptySelection(selection)) {
    return "";
  }
  try {
    let range = selection;
    if (typeof document.offsetAt === "function" && typeof document.positionAt === "function") {
      const start = document.offsetAt(selection.start);
      if (document.offsetAt(selection.end) - start > VLC_SELECTION_SEEK_MAX_CHARS) {
        range = new vscode.Range(selection.start, document.positionAt(start + VLC_SELECTION_SEEK_MAX_CHARS));
      }
    }
    return String(document.getText(range) || "").slice(0, VLC_SELECTION_SEEK_MAX_CHARS).trim();
  } catch {
    return "";
  }
}

function resolveVlcSeekTargetForSelection(document, selection, status) {
  const selectedText = selectionTextForVlcSeek(document, selection);
  if (selectedText.length < VLC_SELECTION_SEEK_MIN_CHARS) {
    return null;
  }
  const corpus = readSubtitleSeekCorpus(document, status);
  if (corpus.blocked) {
    return null;
  }
  const position = selection.start || selection.anchor;
  const cue = corpus.allowPositional === false ? null : findNearestPrecedingSrtCueTime(document, position, 5);
  const target = cue
    || findBestCueForSelectedText(corpus.blocks, selectedText, corpus.preferredTime)
    || (corpus.allowPositional === false ? null : findNearestPrecedingEditorialTimecode(document, position, 4));
  if (!target) {
    return null;
  }
  return {
    ...target,
    selectedText,
    seekSeconds: vlcTimecodeSeekTargetSeconds(target.seconds),
    openJobId: corpus.openJobId || "",
  };
}

function parseVlcTimecodeToSeconds(value) {
  const match = String(value || "").match(/^(\d{2}):(\d{2}):(\d{2})$/u);
  if (!match) {
    return null;
  }

  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  const seconds = Number(match[3]);
  if (minutes > 59 || seconds > 59) {
    return null;
  }

  return hours * 3600 + minutes * 60 + seconds;
}

function vlcTimecodeSeekTargetSeconds(seconds, backstepSeconds = VLC_TIMECODE_SEEK_BACK_SECONDS) {
  const source = Number(seconds);
  if (!Number.isFinite(source) || source < 0) {
    return null;
  }

  const backstep = Number(backstepSeconds);
  return Math.max(0, source - (Number.isFinite(backstep) && backstep > 0 ? backstep : 0));
}

function findVlcTimecodeLinkRangesInText(text) {
  const source = String(text || "");
  const pattern = new RegExp(VLC_TIMECODE_PATTERN.source, VLC_TIMECODE_PATTERN.flags);
  const ranges = [];
  let match;

  while ((match = pattern.exec(source)) !== null) {
    const timecode = match[0];
    const seconds = parseVlcTimecodeToSeconds(timecode);
    if (seconds === null) {
      continue;
    }

    ranges.push({
      start: match.index,
      end: match.index + timecode.length,
      timecode,
      seconds,
      seekSeconds: vlcTimecodeSeekTargetSeconds(seconds),
    });
  }

  return ranges;
}

function findVlcTimecodeLinkRanges(document) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const ranges = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    const lineText = document.lineAt(line).text;
    for (const range of findVlcTimecodeLinkRangesInText(lineText)) {
      ranges.push({ ...range, line });
    }
  }
  return ranges;
}

function findTranscriptPlaybackMarks(document) {
  const cached = cachedPlaybackMarks.get(document);
  if (cached && cached.version === document.version) {
    return cached.entries;
  }
  const entries = [];
  const pattern = /\((?:(НРЗБ|неразборчиво)\s+)?(\d{2}:\d{2}:\d{2})(?:\s*[-–—]\s*(\d{2}:\d{2}:\d{2}))?\)/giu;
  for (let line = 0; line < document.lineCount; line += 1) {
    const text = document.lineAt(line).text;
    for (const match of text.matchAll(pattern)) {
      const [, unclear, start, end] = match;
      const seconds = parseVlcTimecodeToSeconds(start);
      if (seconds === null || (!unclear && !end) || (end && parseVlcTimecodeToSeconds(end) === null)) {
        continue;
      }
      entries.push({
        label: `${start}${end ? ` – ${end}` : ""}${unclear ? " · НРЗБ" : ""}`,
        description: `Строка ${line + 1}`,
        detail: (text.slice(0, match.index) + text.slice(match.index + match[0].length)).trim().slice(0, 100),
        timecode: start, seconds, line, start: match.index, end: match.index + match[0].length,
        unclear: Boolean(unclear),
      });
    }
  }
  cachedPlaybackMarks.set(document, { version: document.version, entries });
  return entries;
}

function findNextUnclearMark(marks, position) {
  const unclear = marks.filter((mark) => mark.unclear);
  if (!unclear.length) {
    return null;
  }
  const next = unclear.findIndex((mark) => mark.line > position.line ||
    (mark.line === position.line && mark.end > position.character));
  const index = next >= 0 ? next : 0;
  return { mark: unclear[index], number: index + 1, total: unclear.length, wrapped: next < 0 };
}

async function listenToNextUnclearMark() {
  const editor = vscode.window.activeTextEditor;
  const document = editor?.document;
  if (listeningToNextMark || document?.uri?.scheme !== "file" || !/\.txt$/iu.test(document.uri.fsPath)) {
    return false;
  }
  const { selection } = editor;
  const next = findNextUnclearMark(findTranscriptPlaybackMarks(document), selection.active);
  if (!next) {
    vscode.window.setStatusBarMessage("В этом TXT нет меток НРЗБ.", 2400);
    return false;
  }
  const version = document.version;
  const isCurrent = () => vscode.window.activeTextEditor === editor && document.version === version &&
    editor.selection.isEqual(selection);
  listeningToNextMark = true;
  try {
    const { resolveTranscriptMedia, isTranscriptMediaOpen } = require("./typemate-status-bar");
    const media = await resolveTranscriptMedia(document.uri.fsPath, readTypeMateState());
    if (!isCurrent()) return false;

    const { config } = getVlcConfig();
    let status = await linkConfig.readVlcStatus(config, { forceRefresh: true });
    if (!isCurrent()) return false;
    if (!isTranscriptMediaOpen(media, status)) {
      if (!media.paths.length) {
        vscode.window.setStatusBarMessage("Для этого TXT не найдена запись.", 2800);
        return false;
      }
      const connect = "Открыть запись и прослушать";
      if (await vscode.window.showInformationMessage("Запись для этой расшифровки ещё не открыта в VLC.", connect) !== connect || !isCurrent() ||
          !await vscode.commands.executeCommand("typemate.openTranscriptMediaInVlc")) {
        return false;
      }
      const deadline = Date.now() + 3500;
      while (isCurrent() && Date.now() < deadline) {
        await new Promise((resolve) => setTimeout(resolve, 200));
        if (!isCurrent()) return false;
        status = await linkConfig.readVlcStatus(config, { forceRefresh: true });
        if (isTranscriptMediaOpen(media, status)) break;
      }
    }
    if (!isCurrent()) return false;
    if (!isTranscriptMediaOpen(media, status) || !await handleVlcTimecodeLink(next.mark, mediaIdentityForVlcStatus(status), {
      backstepSeconds: UNCLEAR_MARK_LEAD_SECONDS, isCurrent,
    })) {
      if (isCurrent()) vscode.window.setStatusBarMessage("VLC не перешёл к метке. Проверьте запись.", 2800);
      return false;
    }
    if (isCurrent()) {
      const { line, start, end, timecode } = next.mark;
      editor.selection = new vscode.Selection(line, start, line, end);
      editor.revealRange(editor.selection, vscode.TextEditorRevealType.InCenterIfOutsideViewport);
      vscode.window.setStatusBarMessage(`НРЗБ ${next.number}/${next.total} · ${timecode}${next.wrapped ? " · с начала текста" : ""}`, 2800);
    }
    return true;
  } finally {
    listeningToNextMark = false;
  }
}

async function listenToTranscriptMarks() {
  const document = vscode.window.activeTextEditor?.document;
  if (document?.uri?.scheme !== "file" || !/\.txt$/iu.test(document.uri.fsPath)) {
    return false;
  }
  const marks = findTranscriptPlaybackMarks(document);
  if (!marks.length) {
    vscode.window.setStatusBarMessage("В расшифровке пока нет меток НРЗБ и интервалов.", 2400);
    return false;
  }
  const version = document.version;
  const mark = await vscode.window.showQuickPick(marks, { title: "Выберите метку НРЗБ или интервал", matchOnDetail: true });
  if (!mark || vscode.window.activeTextEditor?.document !== document || document.version !== version) {
    return false;
  }
  const { resolveTranscriptMedia, isTranscriptMediaOpen } = require("./typemate-status-bar");
  const media = await resolveTranscriptMedia(document.uri.fsPath, readTypeMateState());
  const status = await linkConfig.readVlcStatus(getVlcConfig().config, { forceRefresh: true });
  if (vscode.window.activeTextEditor?.document !== document || document.version !== version) {
    return false;
  }
  if (!isTranscriptMediaOpen(media, status)) {
    const open = "Открыть запись в VLC";
    if (media.paths.length && await vscode.window.showInformationMessage("Запись для этой расшифровки ещё не открыта в VLC.", open) === open &&
        vscode.window.activeTextEditor?.document === document) {
      await vscode.commands.executeCommand("typemate.openTranscriptMediaInVlc");
    }
    return false;
  }
  return handleVlcTimecodeLink(mark, mediaIdentityForVlcStatus(status));
}

function findVlcTimecodeAtPosition(document, position) {
  if (!document || !position || typeof position.line !== "number" || typeof position.character !== "number") {
    return null;
  }
  if (typeof document.lineCount === "number" && (position.line < 0 || position.line >= document.lineCount)) {
    return null;
  }

  let lineText = "";
  try {
    lineText = document.lineAt(position.line).text;
  } catch {
    return null;
  }

  return (
    findVlcTimecodeLinkRangesInText(lineText)
      .find((range) => position.character >= range.start && position.character < range.end) || null
  );
}

function createVlcTimecodeCommandUri(range, document) {
  const args = encodeURIComponent(JSON.stringify([{
    timecode: range.timecode, seconds: range.seconds, documentUri: documentIdentity(document),
  }]));
  return vscode.Uri.parse(`command:${VLC_TIMECODE_LINK_COMMAND}?${args}`);
}

function createVlcTimecodeDocumentLinks(document) {
  return findVlcTimecodeLinkRanges(document).map((range) => {
    const documentRange = new vscode.Range(
      new vscode.Position(range.line, range.start),
      new vscode.Position(range.line, range.end),
    );
    const link = new vscode.DocumentLink(documentRange, createVlcTimecodeCommandUri(range, document));
    link.tooltip = `VLC: seek to ${range.timecode}`;
    return link;
  });
}

function registerVlcTimecodeLinkProvider(context) {
  const selector = [{ scheme: "file" }, { scheme: "untitled" }];
  const provider = {
    provideDocumentLinks(document) {
      return createVlcTimecodeDocumentLinks(document);
    },
  };
  context.subscriptions.push(vscode.languages.registerDocumentLinkProvider(selector, provider));
}

function handleVlcTimecodeMouseSelection(event) {
  if (!isMouseSelectionEvent(event)) {
    return false;
  }

  const editor = event.textEditor;
  const selection = event.selections && event.selections.length === 1 ? event.selections[0] : null;
  if (!editor || !editor.document || !selection || !isEmptySelection(selection)) {
    return false;
  }

  const range = findVlcTimecodeAtPosition(editor.document, selection.active);
  if (!range) {
    return false;
  }

  const key = `${documentIdentity(editor.document)}:${selection.active.line}:${range.start}:${range.timecode}`;
  const now = Date.now();
  if (lastMouseSelection.key === key && now - lastMouseSelection.tick < VLC_TIMECODE_MOUSE_DEDUP_MS) {
    return false;
  }

  lastMouseSelection = { key, tick: now };
  return handleVlcTimecodeLink({
    timecode: range.timecode, seconds: range.seconds, documentUri: documentIdentity(editor.document),
  });
}

function isMouseSelectionEvent(event) {
  if (!event || typeof event.kind === "undefined") {
    return false;
  }

  const mouseKind = vscode.TextEditorSelectionChangeKind && vscode.TextEditorSelectionChangeKind.Mouse;
  return typeof mouseKind === "undefined" ? false : event.kind === mouseKind;
}

function isEmptySelection(selection) {
  if (typeof selection.isEmpty === "boolean") {
    return selection.isEmpty;
  }
  if (!selection.anchor || !selection.active) {
    return false;
  }
  return selection.anchor.line === selection.active.line && selection.anchor.character === selection.active.character;
}

function documentIdentity(document) {
  return document.uri && typeof document.uri.toString === "function" ? document.uri.toString() : "";
}

function normalizeVlcTimecodePayload(payload) {
  const timecode = String(payload?.timecode || "");
  const seconds = Number(payload?.seconds);
  if (Number.isFinite(seconds) && seconds >= 0) {
    return { timecode, seconds };
  }

  const parsedSeconds = parseVlcTimecodeToSeconds(timecode);
  if (parsedSeconds === null) {
    return null;
  }

  return { timecode, seconds: parsedSeconds };
}

function getVlcConfig() {
  const config = vscode.workspace.getConfiguration("typemate");
  return {
    config,
    statusUrl: config.get("vlcStatusUrl", DEFAULT_VLC_STATUS_URL),
    authHeader: config.get("vlcHttpAuthHeader", DEFAULT_VLC_AUTH_HEADER),
  };
}

function isVlcStatusAvailable(status) {
  if (!status || status.available === false || status.observationCurrent === false) {
    return false;
  }

  const time = Number(status.time);
  return (Number.isFinite(time) && time >= 0) || Boolean(status.filename) || Boolean(status.state);
}

async function handleVlcTimecodeLink(payload, expectedMediaIdentity = "", {
  backstepSeconds = VLC_TIMECODE_SEEK_BACK_SECONDS,
  isCurrent = () => true,
} = {}) {
  const normalized = normalizeVlcTimecodePayload(payload);
  if (!normalized) {
    return false;
  }

  const seekSeconds = vlcTimecodeSeekTargetSeconds(normalized.seconds, backstepSeconds);
  if (seekSeconds === null) {
    return false;
  }

  const vlcConfig = getVlcConfig();
  const document = vscode.window.activeTextEditor?.document;
  const documentUri = document ? documentIdentity(document) : "";
  if (payload.documentUri && documentUri && payload.documentUri !== documentUri) return false;

  const status = await linkConfig.readVlcStatus(vlcConfig.config, { forceRefresh: true });
  if (!isCurrent() || (document && vscode.window.activeTextEditor?.document !== document)) return false;
  const noMedia = !isVlcStatusAvailable(status) || (!status.filename && !hasExactVlcMediaIdentity(status) &&
    (!status.state || /^(stopped|ended)$/iu.test(status.state)));
  if (!expectedMediaIdentity && noMedia && document?.uri?.scheme === "file" &&
      /\.(?:txt|srt)$/iu.test(document.uri.fsPath)) {
    return Boolean(await vscode.commands.executeCommand("typemate.openTranscriptMediaInVlc", {
      documentUri, startSecond: seekSeconds,
    }));
  }
  if (!isVlcStatusAvailable(status) || (expectedMediaIdentity && (!hasExactVlcMediaIdentity(status) ||
      mediaIdentityForVlcStatus(status) !== expectedMediaIdentity))) {
    return false;
  }

  const didSeek = await linkConfig.sendVlcCommand(vlcConfig.statusUrl, vlcConfig.authHeader, "seek", {
    val: formatVlcSeconds(seekSeconds),
  });
  if (!didSeek) {
    return false;
  }
  if (expectedMediaIdentity) {
    const current = await linkConfig.readVlcStatus(vlcConfig.config, { forceRefresh: true });
    if (!isCurrent() || !hasExactVlcMediaIdentity(current) || mediaIdentityForVlcStatus(current) !== expectedMediaIdentity) {
      return false;
    }
  }

  return linkConfig.sendVlcCommand(vlcConfig.statusUrl, vlcConfig.authHeader, "pl_forceresume");
}

function getVlcTextSelection(editor) {
  const document = editor?.document;
  if (!document || (document.languageId !== "plaintext"
    && !/(?:srt|subrip)$/iu.test(document.languageId || "")
    && !/\.srt$/iu.test(document.uri?.fsPath || ""))) {
    return null;
  }
  if (editor.selections?.length !== 1 || isEmptySelection(editor.selections[0])) {
    return null;
  }
  return editor.selections[0];
}

function vlcSelectionKey(document, selection) {
  const { start, end } = selection;
  return [documentIdentity(document), document.version, start.line, start.character, end.line, end.character].join("\n");
}

function playbackSelectionStillCurrent(editor, key) {
  const selection = getVlcTextSelection(editor);
  return editor === vscode.window.activeTextEditor && selection && vlcSelectionKey(editor.document, selection) === key;
}

async function handleSeekVlcToSelection(offer) {
  const editor = vscode.window.activeTextEditor;
  const selection = getVlcTextSelection(editor);
  if (!selection) {
    vscode.window.setStatusBarMessage("TypeMate: выделите фрагмент рабочего текста", 2500);
    return false;
  }

  const key = vlcSelectionKey(editor.document, selection);
  const vlc = getVlcConfig();
  const status = await linkConfig.readVlcStatus(vlc.config, { forceRefresh: true });
  if (!playbackSelectionStillCurrent(editor, key) || (offer && offer.key !== key)) {
    vscode.window.setStatusBarMessage("TypeMate: проверьте выделение и открытую запись в VLC", 2800);
    return false;
  }

  const target = resolveVlcSeekTargetForSelection(editor.document, selection, status);
  if (!target || (offer && offer.seconds !== target.seconds)) {
    vscode.window.setStatusBarMessage("TypeMate: для выделения нет однозначного места в записи", 2500);
    return false;
  }

  const identity = !target.openJobId && hasExactVlcMediaIdentity(status) ? mediaIdentityForVlcStatus(status) : "";
  if (offer && (offer.jobId ? offer.jobId !== target.openJobId : offer.identity !== identity)) {
    scheduleVlcSelectionSeekStatusBarUpdate(editor);
    return false;
  }
  if (target.openJobId) {
    return Boolean(await vscode.commands.executeCommand("typemate.openTranscriptMediaInVlc", {
      documentUri: documentIdentity(editor.document),
      startSecond: target.seekSeconds,
      jobId: target.openJobId,
    }));
  }
  if (!identity) {
    vscode.window.setStatusBarMessage("TypeMate: проверьте открытую запись в VLC", 2800);
    return false;
  }

  const didSeek = await linkConfig.sendVlcCommand(vlc.statusUrl, vlc.authHeader, "seek", {
    val: formatVlcSeconds(target.seekSeconds),
  });
  if (didSeek) {
    const after = await linkConfig.readVlcStatus(vlc.config, { forceRefresh: true });
    if (hasExactVlcMediaIdentity(after) && mediaIdentityForVlcStatus(after) === identity
      && playbackSelectionStillCurrent(editor, key)
      && await linkConfig.sendVlcCommand(vlc.statusUrl, vlc.authHeader, "pl_forceresume")) {
      vscode.window.setStatusBarMessage("TypeMate: VLC → " + target.timecode, 1800);
      return true;
    }
  }
  vscode.window.setStatusBarMessage("TypeMate: не удалось воспроизвести фрагмент в VLC", 2800);
  return false;
}

function clearVlcSelectionSeekStatusBarTimer() {
  if (!pendingVlcSelectionSeekStatusBarTimer) {
    return;
  }
  clearTimeout(pendingVlcSelectionSeekStatusBarTimer);
  pendingVlcSelectionSeekStatusBarTimer = null;
}

function hideVlcSelectionSeekStatusBar() {
  if (vlcSelectionSeekStatusBar) {
    vlcSelectionSeekStatusBar.hide();
  }
}

function isProblemReviewSelection(editor) {
  return vscode.workspace.getConfiguration("typemate").get("problemStatusBarEnabled", true) &&
    Boolean(exactSelectedProblem(editor));
}

function updateVlcSelectionSeekStatusBar(editor, status) {
  if (!vlcSelectionSeekStatusBar) {
    return;
  }
  if (typeof linkConfig.shouldHideTypeMateAuxiliaryStatus === "function" && linkConfig.shouldHideTypeMateAuxiliaryStatus()) {
    hideVlcSelectionSeekStatusBar();
    return;
  }

  const selection = getVlcTextSelection(editor);
  if (!selection || editor !== vscode.window.activeTextEditor || isProblemReviewSelection(editor)) {
    hideVlcSelectionSeekStatusBar();
    return;
  }

  const target = resolveVlcSeekTargetForSelection(editor.document, selection, status);
  if (!target || target.seekSeconds === null || (!target.openJobId && !hasExactVlcMediaIdentity(status))) {
    hideVlcSelectionSeekStatusBar();
    return;
  }

  const action = target.openJobId ? "Открыть" : "Воспроизвести";
  vlcSelectionSeekStatusBar.text = `$(play) ${action} в VLC с ${target.timecode}`;
  vlcSelectionSeekStatusBar.tooltip = target.source === "subtitle-text-partial" || target.source === "editorial"
    ? `Ближайший найденный фрагмент записи · ${target.timecode}`
    : `${action} запись с ${target.timecode}`;
  vlcSelectionSeekStatusBar.command = {
    command: VLC_SELECTION_SEEK_COMMAND,
    title: "Воспроизвести выделение в VLC",
    arguments: [{
      key: vlcSelectionKey(editor.document, selection),
      identity: target.openJobId ? "" : mediaIdentityForVlcStatus(status),
      jobId: target.openJobId,
      seconds: target.seconds,
    }],
  };
  // Soft amber — stands out without harsh neon on dark status bars.
  vlcSelectionSeekStatusBar.color = new vscode.ThemeColor("charts.yellow");
  vlcSelectionSeekStatusBar.show();
}

function scheduleVlcSelectionSeekStatusBarUpdate(editor = vscode.window.activeTextEditor) {
  const revision = ++selectionSeekRevision;
  clearVlcSelectionSeekStatusBarTimer();
  hideVlcSelectionSeekStatusBar();
  const selection = getVlcTextSelection(editor);
  if (!selection || !vlcSelectionSeekStatusBar || isProblemReviewSelection(editor)) {
    return;
  }
  const key = vlcSelectionKey(editor.document, selection);
  pendingVlcSelectionSeekStatusBarTimer = setTimeout(async () => {
    pendingVlcSelectionSeekStatusBarTimer = null;
    try {
      const config = vscode.workspace.getConfiguration("typemate");
      const status = await linkConfig.readVlcStatus(config);
      if (revision === selectionSeekRevision && playbackSelectionStillCurrent(editor, key)) {
        updateVlcSelectionSeekStatusBar(editor, status);
      }
    } catch {
      if (revision === selectionSeekRevision) {
        hideVlcSelectionSeekStatusBar();
      }
    }
  }, VLC_SELECTION_SEEK_UPDATE_DEBOUNCE_MS);
}

function registerVlcSelectionSeekStatusBar(context) {
  if (vlcSelectionSeekStatusBar || !context) {
    return;
  }
  vlcSelectionSeekStatusBar = vscode.window.createStatusBarItem(
    vscode.StatusBarAlignment.Right,
    VLC_SELECTION_SEEK_STATUS_BAR_PRIORITY,
  );
  vlcSelectionSeekStatusBar.name = "TypeMate VLC Selection Seek";
  context.subscriptions.push(vlcSelectionSeekStatusBar, {
    dispose: () => {
      clearVlcSelectionSeekStatusBarTimer();
      selectionSeekRevision += 1;
      vlcSelectionSeekStatusBar = null;
    },
  });
  scheduleVlcSelectionSeekStatusBarUpdate();
}

function formatVlcSeconds(seconds) {
  const value = Math.max(0, Math.floor(Number(seconds) || 0));
  return String(value);
}

function createVlcCommandUrl(statusUrl, commandName, params = {}) {
  let url;
  try {
    url = new URL(statusUrl || DEFAULT_VLC_STATUS_URL);
  } catch {
    return "";
  }

  if (url.protocol !== "http:" && url.protocol !== "https:") {
    return "";
  }

  url.search = "";
  url.searchParams.set("command", commandName);
  for (const [key, value] of Object.entries(params || {})) {
    if (value !== undefined && value !== null) {
      url.searchParams.set(key, String(value));
    }
  }

  return url.toString();
}

function sendVlcCommandRequest(statusUrl, authHeader, commandName, params = {}) {
  const commandUrl = createVlcCommandUrl(statusUrl, commandName, params);
  if (!commandUrl) {
    return Promise.resolve(false);
  }

  return new Promise((resolve) => {
    let settled = false;
    const finish = (value) => {
      if (settled) {
        return;
      }
      settled = true;
      resolve(value);
    };

    const url = new URL(commandUrl);
    const headers = {};
    if (authHeader) {
      headers.Authorization = authHeader;
    }

    const client = url.protocol === "https:" ? https : http;
    const request = client.get(
      {
        hostname: url.hostname,
        port: url.port || (url.protocol === "https:" ? 443 : 80),
        path: `${url.pathname}${url.search}`,
        headers,
        timeout: VLC_COMMAND_TIMEOUT_MS,
      },
      (response) => {
        response.resume();
        response.on("end", () => finish(response.statusCode >= 200 && response.statusCode < 300));
      },
    );
    request.on("timeout", () => {
      request.destroy();
      finish(false);
    });
    request.on("error", () => finish(false));
  });
}

module.exports = {
  hideVlcSelectionSeekStatusBar,
  VLC_TIMECODE_LINK_COMMAND,
  VLC_SELECTION_SEEK_COMMAND,
  VLC_TIMECODE_SEEK_BACK_SECONDS,
  VLC_SELECTION_SEEK_MIN_CHARS,
  DEFAULT_VLC_STATUS_URL,
  DEFAULT_VLC_AUTH_HEADER,
  configureVlcTimecodeLinks,
  parseVlcTimecodeToSeconds,
  formatSecondsAsVlcTimecode,
  vlcTimecodeSeekTargetSeconds,
  findVlcTimecodeLinkRangesInText,
  findVlcTimecodeLinkRanges,
  findTranscriptPlaybackMarks,
  findNextUnclearMark,
  listenToNextUnclearMark,
  listenToTranscriptMarks,
  findVlcTimecodeAtPosition,
  findNearestPrecedingSrtCueTime,
  findNearestPrecedingEditorialTimecode,
  resolveVlcSeekTargetForDocumentPosition,
  resolveVlcSeekTargetFromSubtitleText,
  findBestCueForSelectedText,
  extractVlcSeekWords,
  parseSrtCuesForSeek,
  resolveVlcSeekTargetForSelection,
  createVlcTimecodeDocumentLinks,
  registerVlcTimecodeLinkProvider,
  registerVlcSelectionSeekStatusBar,
  updateVlcSelectionSeekStatusBar,
  scheduleVlcSelectionSeekStatusBarUpdate,
  handleVlcTimecodeMouseSelection,
  normalizeVlcTimecodePayload,
  isVlcStatusAvailable,
  handleVlcTimecodeLink,
  handleSeekVlcToSelection,
  formatVlcSeconds,
  createVlcCommandUrl,
  sendVlcCommandRequest,
};
