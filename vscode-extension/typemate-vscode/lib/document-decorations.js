const vscode = require("vscode");
const {
  PROBLEM_KIND_REPEATED_WORD,
  PROBLEM_KIND_UNKNOWN_SPEAKER_NAME,
  PROBLEM_KIND_SINGLE_LETTER_WORD,
  PROBLEM_KIND_DUPLICATE_SPEAKER,
  PROBLEM_KIND_MISSING_SPEAKER_LABEL,
  PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
  PROBLEM_KIND_TEXT_CORRECTION,
  CORRECTION_CATEGORY_SPELLING,
  CORRECTION_CATEGORY_PUNCTUATION,
  CORRECTION_CATEGORY_AGREEMENT,
  REPEATED_WORD_PROBLEM_COLOR,
  REPEATED_WORD_PROBLEM_BACKGROUND_COLOR,
  PARAGRAPH_PUNCTUATION_PROBLEM_COLOR,
  PARAGRAPH_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
  SPELLING_PROBLEM_COLOR,
  SPELLING_PROBLEM_BACKGROUND_COLOR,
  SAGE_PUNCTUATION_PROBLEM_COLOR,
  SAGE_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
  AGREEMENT_PROBLEM_COLOR,
  AGREEMENT_PROBLEM_BACKGROUND_COLOR,
  DEFAULT_STAFF_SPEAKER_LABEL_COLOR,
  DEFAULT_RESPONDENT_SPEAKER_LABEL_COLOR,
  DEFAULT_TIMECODE_HIGHLIGHT_COLOR,
  DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR,
  findTimecodeHighlightRanges,
  findSpeakerLabelHighlightRanges,
  normalizeHighlightColor,
  getTranscriptHighlightColors,
  getDuplicateSpeakerParagraphFillColor,
  getDuplicateSpeakerHighlightStyle,
  createProblemSquiggleTextDecoration,
  shouldScanDocument,
  filterParagraphPunctuationProblemsForEditor,
  documentDecorationCacheKey,
  createProblemDecorationOptions,
  createParagraphPunctuationDecorationOptions,
  createTimecodeDecorationOptions,
  createSpeakerLabelDecorationOptions,
  problemCorrectionCategory,
} = require("./problems");

const REPEATED_WORD_DECORATION_UPDATE_DELAY_MS = 350;

function resolveDecoratedEditors(document) {
  const visible = (vscode.window.visibleTextEditors || []).filter(
    (editor) => editor && editor.document && (!document || editor.document === document),
  );
  if (visible.length) {
    return visible;
  }
  const active = vscode.window.activeTextEditor;
  if (active && active.document && (!document || active.document === document)) {
    return [active];
  }
  return [];
}

let decorationConfig = {
  clearScheduledTimer: (timer, clearFunction = clearTimeout) => {
    if (timer) {
      clearFunction(timer);
    }
    return null;
  },
  getDocumentProblems: () => [],
  onDecorationsUpdated: () => {},
};

let pendingDocumentDecorationUpdate;
let repeatedWordDecorationType = null;
let duplicateSpeakerDecorationType = null;
let cachedDuplicateSpeakerParagraphFillColor = "";
let paragraphPunctuationDecorationType = null;
let spellingCorrectionDecorationType = null;
let sagePunctuationCorrectionDecorationType = null;
let agreementCorrectionDecorationType = null;
let timecodeSingleDecorationType = null;
let timecodeIntervalDecorationType = null;
let staffSpeakerLabelDecorationType = null;
let respondentSpeakerLabelDecorationType = null;
let cachedStaffSpeakerLabelColor = "";
let cachedRespondentSpeakerLabelColor = "";
let cachedTimecodeHighlightColor = "";
// Overview-ruler (scrollbar) marks are split off from the in-editor squiggles so
// the same error position can be drawn in a different ruler lane depending on how
// many other-coloured errors sit next to it. Keyed by `${color}|${laneToken}`.
const overviewRulerDecorationTypes = new Map();

const OVERVIEW_RULER_LANE_FULL = "full";
const OVERVIEW_RULER_LANE_LEFT = "left";
const OVERVIEW_RULER_LANE_CENTER = "center";
const OVERVIEW_RULER_LANE_RIGHT = "right";
const OVERVIEW_RULER_SPREAD_LANES = [OVERVIEW_RULER_LANE_LEFT, OVERVIEW_RULER_LANE_CENTER, OVERVIEW_RULER_LANE_RIGHT];
// Roughly how much of the document a single overview-ruler pixel covers: two marks
// closer than (lineCount * ratio) lines visually collide in the scrollbar. Capped
// so huge files never treat distant errors as neighbours.
const OVERVIEW_RULER_COLLISION_RATIO = 0.006;
const OVERVIEW_RULER_MAX_PROXIMITY_LINES = 25;

function computeOverviewRulerProximityLines(lineCount) {
  const scaled = Math.round((Number(lineCount) || 0) * OVERVIEW_RULER_COLLISION_RATIO);
  return Math.min(OVERVIEW_RULER_MAX_PROXIMITY_LINES, Math.max(1, scaled));
}

// Spread overview-ruler marks that pile up at the same scrollbar position across
// the Left/Center/Right lanes so every differently-coloured error stays visible.
// A mark that has no nearby neighbour of another colour keeps the full ruler width.
function assignOverviewRulerLanes(items, proximityLines) {
  const sorted = (items || []).slice().sort((a, b) => a.line - b.line || a.character - b.character);
  const assignments = [];
  let cluster = [];
  let clusterMaxLine = -Infinity;
  const flushCluster = () => {
    if (!cluster.length) {
      return;
    }
    const colorOrder = [];
    for (const item of cluster) {
      if (!colorOrder.includes(item.color)) {
        colorOrder.push(item.color);
      }
    }
    const laneByColor = new Map();
    if (colorOrder.length === 1) {
      // One colour in the cluster: keep full width unless several marks share the
      // same line — then fan them across left/center/right so density stays visible.
      const byLine = new Map();
      for (const item of cluster) {
        const list = byLine.get(item.line) || [];
        list.push(item);
        byLine.set(item.line, list);
      }
      for (const item of cluster) {
        const peers = byLine.get(item.line) || [item];
        if (peers.length === 1) {
          assignments.push({ item, lane: OVERVIEW_RULER_LANE_FULL });
          continue;
        }
        const index = peers.indexOf(item);
        assignments.push({
          item,
          lane: OVERVIEW_RULER_SPREAD_LANES[index % OVERVIEW_RULER_SPREAD_LANES.length],
        });
      }
      cluster = [];
      clusterMaxLine = -Infinity;
      return;
    }
    if (colorOrder.length === 2) {
      laneByColor.set(colorOrder[0], OVERVIEW_RULER_LANE_LEFT);
      laneByColor.set(colorOrder[1], OVERVIEW_RULER_LANE_RIGHT);
    } else {
      colorOrder.forEach((color, index) => {
        laneByColor.set(color, OVERVIEW_RULER_SPREAD_LANES[index % OVERVIEW_RULER_SPREAD_LANES.length]);
      });
    }
    for (const item of cluster) {
      assignments.push({ item, lane: laneByColor.get(item.color) || OVERVIEW_RULER_LANE_FULL });
    }
    cluster = [];
    clusterMaxLine = -Infinity;
  };
  for (const item of sorted) {
    if (cluster.length && item.line - clusterMaxLine > proximityLines) {
      flushCluster();
    }
    cluster.push(item);
    clusterMaxLine = Math.max(clusterMaxLine, item.line);
  }
  flushCluster();
  return assignments;
}

function overviewRulerLaneToVscode(lane) {
  switch (lane) {
    case OVERVIEW_RULER_LANE_LEFT:
      return vscode.OverviewRulerLane.Left;
    case OVERVIEW_RULER_LANE_CENTER:
      return vscode.OverviewRulerLane.Center;
    case OVERVIEW_RULER_LANE_RIGHT:
      return vscode.OverviewRulerLane.Right;
    default:
      return vscode.OverviewRulerLane.Full;
  }
}

function ensureOverviewRulerDecorationType(color, lane) {
  const cacheKey = `${color}|${lane}`;
  let decorationType = overviewRulerDecorationTypes.get(cacheKey);
  if (!decorationType) {
    decorationType = vscode.window.createTextEditorDecorationType({
      overviewRulerColor: color,
      overviewRulerLane: overviewRulerLaneToVscode(lane),
    });
    overviewRulerDecorationTypes.set(cacheKey, decorationType);
  }
  return decorationType;
}

function collectOverviewRulerMarkItems(groups) {
  const items = [];
  for (const group of groups) {
    if (!group || !group.color) {
      continue;
    }
    for (const problem of group.problems || []) {
      items.push({
        line: problem.start.line,
        character: problem.start.character,
        color: group.color,
        range: new vscode.Range(problem.start.line, problem.start.character, problem.end.line, problem.end.character),
      });
    }
  }
  return items;
}

function applyOverviewRulerMarks(editor, markItems) {
  const proximityLines = computeOverviewRulerProximityLines(editor.document.lineCount);
  const assignments = assignOverviewRulerLanes(markItems, proximityLines);
  const rangesByKey = new Map();
  for (const { item, lane } of assignments) {
    ensureOverviewRulerDecorationType(item.color, lane);
    const cacheKey = `${item.color}|${lane}`;
    let ranges = rangesByKey.get(cacheKey);
    if (!ranges) {
      ranges = [];
      rangesByKey.set(cacheKey, ranges);
    }
    ranges.push(item.range);
  }
  // Set ranges on every known ruler type so lanes that are no longer used clear.
  for (const [cacheKey, decorationType] of overviewRulerDecorationTypes) {
    editor.setDecorations(decorationType, rangesByKey.get(cacheKey) || []);
  }
}

function clearOverviewRulerDecorations(editors) {
  for (const [, decorationType] of overviewRulerDecorationTypes) {
    editors.forEach((editor) => editor.setDecorations(decorationType, []));
  }
}

function disposeOverviewRulerDecorationTypes(editors = vscode.window.visibleTextEditors || []) {
  for (const [, decorationType] of overviewRulerDecorationTypes) {
    editors.forEach((editor) => editor.setDecorations(decorationType, []));
    if (decorationType && typeof decorationType.dispose === "function") {
      decorationType.dispose();
    }
  }
  overviewRulerDecorationTypes.clear();
}

function configureDocumentDecorations(config = {}) {
  decorationConfig = { ...decorationConfig, ...config };
}

function disposeDocumentDecorations() {
  decorationConfig.clearScheduledTimer(pendingDocumentDecorationUpdate?.timer);
  pendingDocumentDecorationUpdate = undefined;
  clearDocumentDecorations();
}

function scheduleDocumentDecorationsUpdate(document, { immediate = false } = {}) {
  const pending = pendingDocumentDecorationUpdate;
  if (pending) {
    if (pending.document !== document) {
      pending.document = undefined;
    }
    // Keep a word-boundary refresh due even if the next letter is already typed.
    if (pending.immediate) {
      return;
    }
    document = pending.document;
    decorationConfig.clearScheduledTimer(pending.timer);
  }

  const update = { document, immediate };
  pendingDocumentDecorationUpdate = update;
  update.timer = setTimeout(() => {
    pendingDocumentDecorationUpdate = undefined;
    refreshDocumentDecorationsNow(update.document);
  }, immediate ? 0 : REPEATED_WORD_DECORATION_UPDATE_DELAY_MS);
}

function refreshDocumentDecorationsNow(document) {
  try {
    updateDocumentDecorations(document);
  } catch (error) {
    console.warn("TypeMate: failed to update document decorations", error);
  }
}

function scheduleRepeatedWordDecorationsUpdate(document) {
  scheduleDocumentDecorationsUpdate(document);
}

function updateDocumentDecorations(document) {
  const editors = resolveDecoratedEditors(document);
  if (!editors.length) {
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const repeatedWordEnabled = config.get("repeatedWordHighlightEnabled", true);
  const speakerNameCheckEnabled = config.get("speakerNameCheckEnabled", true);
  const singleLetterWordCheckEnabled = config.get("singleLetterWordCheckEnabled", true);
  const duplicateSpeakerEnabled = config.get("duplicateSpeakerHighlightEnabled", true);
  const paragraphPunctuationEnabled = config.get("paragraphPunctuationCheckEnabled", true);
  const sageCorrectionEnabled = config.get("sageCorrectionEnabled", true);
  const spellingEnabled = sageCorrectionEnabled || config.get("russianSpellingEnabled", true);
  const timecodeHighlightEnabled = config.get("timecodeHighlightEnabled", true);
  const speakerLabelHighlightEnabled = config.get("speakerLabelHighlightEnabled", true);
  if (
    !repeatedWordEnabled &&
    !speakerNameCheckEnabled &&
    !singleLetterWordCheckEnabled &&
    !duplicateSpeakerEnabled &&
    !paragraphPunctuationEnabled &&
    !spellingEnabled &&
    !timecodeHighlightEnabled &&
    !speakerLabelHighlightEnabled
  ) {
    clearDocumentDecorations(editors);
    decorationConfig.onDecorationsUpdated();
    const { applySageAutocorrectHighlight } = require("./sage-autocorrect-feedback");
    applySageAutocorrectHighlight(editors);
    return;
  }
  if (!sageCorrectionEnabled) {
    clearSageCorrectionDecorations(editors, spellingEnabled);
  }
  const repeatedWordDecoration =
    repeatedWordEnabled || speakerNameCheckEnabled || singleLetterWordCheckEnabled
      ? ensureRepeatedWordDecorationType()
      : null;
  const duplicateSpeakerDecoration = duplicateSpeakerEnabled
    ? ensureDuplicateSpeakerDecorationType(getDuplicateSpeakerParagraphFillColor(config))
    : null;
  const paragraphPunctuationDecoration = paragraphPunctuationEnabled
    ? ensureParagraphPunctuationDecorationType()
    : null;
  const spellingCorrectionDecoration = spellingEnabled ? ensureSpellingCorrectionDecorationType() : null;
  const sagePunctuationCorrectionDecoration = sageCorrectionEnabled
    ? ensureSagePunctuationCorrectionDecorationType()
    : null;
  const agreementCorrectionDecoration = spellingEnabled ? ensureAgreementCorrectionDecorationType() : null;
  const highlightColors = getTranscriptHighlightColors(config);
  const timecodeSingleDecoration = timecodeHighlightEnabled
    ? ensureTimecodeSingleDecorationType(highlightColors.timecode)
    : null;
  const timecodeIntervalDecoration = timecodeHighlightEnabled
    ? ensureTimecodeIntervalDecorationType(highlightColors.timecode)
    : null;
  const staffSpeakerLabelDecoration = speakerLabelHighlightEnabled
    ? ensureStaffSpeakerLabelDecorationType(highlightColors.staffSpeakerLabel)
    : null;
  const respondentSpeakerLabelDecoration = speakerLabelHighlightEnabled
    ? ensureRespondentSpeakerLabelDecorationType(highlightColors.respondentSpeakerLabel)
    : null;
  const problemsByDocument = new Map();
  const timecodesByDocument = new Map();
  const speakerLabelsByDocument = new Map();
  editors.forEach((editor) => {
    if (!shouldScanDocument(editor.document)) {
      clearEditorTranscriptDecorations(editor, {
        staffSpeakerLabelDecoration,
        respondentSpeakerLabelDecoration,
        timecodeSingleDecoration,
        timecodeIntervalDecoration,
        repeatedWordDecoration,
        duplicateSpeakerDecoration,
        paragraphPunctuationDecoration,
        spellingCorrectionDecoration,
        sagePunctuationCorrectionDecoration,
        agreementCorrectionDecoration,
      });
      return;
    }
    const key = documentDecorationCacheKey(editor.document);
    applyTranscriptDecorationsForEditor(editor, key, {
      staffSpeakerLabelDecoration,
      respondentSpeakerLabelDecoration,
      timecodeSingleDecoration,
      timecodeIntervalDecoration,
      speakerLabelsByDocument,
      timecodesByDocument,
    });
    applyProblemDecorationsForEditor(editor, key, config, {
      repeatedWordDecoration,
      duplicateSpeakerDecoration,
      paragraphPunctuationDecoration,
      spellingCorrectionDecoration,
      sagePunctuationCorrectionDecoration,
      agreementCorrectionDecoration,
      problemsByDocument,
    });
  });
  decorationConfig.onDecorationsUpdated();
  const { applySageAutocorrectHighlight } = require("./sage-autocorrect-feedback");
  applySageAutocorrectHighlight(editors);
}

function clearEditorTranscriptDecorations(
  editor,
  {
    staffSpeakerLabelDecoration,
    respondentSpeakerLabelDecoration,
    timecodeSingleDecoration,
    timecodeIntervalDecoration,
    repeatedWordDecoration,
    duplicateSpeakerDecoration,
    paragraphPunctuationDecoration,
    spellingCorrectionDecoration,
    sagePunctuationCorrectionDecoration,
    agreementCorrectionDecoration,
  },
) {
  if (repeatedWordDecoration) {
    editor.setDecorations(repeatedWordDecoration, []);
  }
  if (duplicateSpeakerDecoration) {
    editor.setDecorations(duplicateSpeakerDecoration, []);
  }
  if (paragraphPunctuationDecoration) {
    editor.setDecorations(paragraphPunctuationDecoration, []);
  }
  if (spellingCorrectionDecoration) {
    editor.setDecorations(spellingCorrectionDecoration, []);
  }
  if (sagePunctuationCorrectionDecoration) {
    editor.setDecorations(sagePunctuationCorrectionDecoration, []);
  }
  if (agreementCorrectionDecoration) {
    editor.setDecorations(agreementCorrectionDecoration, []);
  }
  if (timecodeSingleDecoration) {
    editor.setDecorations(timecodeSingleDecoration, []);
  }
  if (timecodeIntervalDecoration) {
    editor.setDecorations(timecodeIntervalDecoration, []);
  }
  if (staffSpeakerLabelDecoration) {
    editor.setDecorations(staffSpeakerLabelDecoration, []);
  }
  if (respondentSpeakerLabelDecoration) {
    editor.setDecorations(respondentSpeakerLabelDecoration, []);
  }
  clearOverviewRulerDecorations([editor]);
}

function applyTranscriptDecorationsForEditor(
  editor,
  key,
  {
    staffSpeakerLabelDecoration,
    respondentSpeakerLabelDecoration,
    timecodeSingleDecoration,
    timecodeIntervalDecoration,
    speakerLabelsByDocument,
    timecodesByDocument,
  },
) {
  try {
    if (staffSpeakerLabelDecoration || respondentSpeakerLabelDecoration) {
      let speakerLabels = speakerLabelsByDocument.get(key);
      if (!speakerLabels) {
        speakerLabels = findSpeakerLabelHighlightRanges(editor.document);
        speakerLabelsByDocument.set(key, speakerLabels);
      }
      if (staffSpeakerLabelDecoration) {
        editor.setDecorations(
          staffSpeakerLabelDecoration,
          createSpeakerLabelDecorationOptions(speakerLabels.staff).map(({ range }) => range),
        );
      }
      if (respondentSpeakerLabelDecoration) {
        editor.setDecorations(
          respondentSpeakerLabelDecoration,
          createSpeakerLabelDecorationOptions(speakerLabels.respondents).map(({ range }) => range),
        );
      }
    }
    if (timecodeSingleDecoration || timecodeIntervalDecoration) {
      let timecodes = timecodesByDocument.get(key);
      if (!timecodes) {
        timecodes = findTimecodeHighlightRanges(editor.document);
        timecodesByDocument.set(key, timecodes);
      }
      if (timecodeSingleDecoration) {
        editor.setDecorations(timecodeSingleDecoration, createTimecodeDecorationOptions(timecodes.singles));
      }
      if (timecodeIntervalDecoration) {
        editor.setDecorations(timecodeIntervalDecoration, createTimecodeDecorationOptions(timecodes.intervals));
      }
    }
  } catch (error) {
    console.warn("TypeMate: failed to apply transcript decorations", error);
  }
}

function applyProblemDecorationsForEditor(
  editor,
  key,
  config,
  {
    repeatedWordDecoration,
    duplicateSpeakerDecoration,
    paragraphPunctuationDecoration,
    spellingCorrectionDecoration,
    sagePunctuationCorrectionDecoration,
    agreementCorrectionDecoration,
    problemsByDocument,
  },
) {
  try {
    const problems = decorationConfig.getDocumentProblems(editor.document, config);
    // Squiggles are drawn without overview-ruler marks; those are collected into
    // rulerGroups and rendered by applyOverviewRulerMarks so nearby differently
    // coloured errors spread across Left/Center/Right lanes instead of stacking
    // as full-width blocks that hide each other.
    const rulerGroups = [];
    const redLocalProblems = problems.filter((problem) => isRedLocalProblemKind(problem.kind));
    if (repeatedWordDecoration) {
      editor.setDecorations(repeatedWordDecoration, createProblemDecorationOptions(redLocalProblems));
    }
    if (redLocalProblems.length) {
      rulerGroups.push({
        problems: redLocalProblems,
        color: REPEATED_WORD_PROBLEM_COLOR,
      });
    }
    if (duplicateSpeakerDecoration) {
      const speakerMarkupProblems = problems.filter(
        (problem) =>
          problem.kind === PROBLEM_KIND_DUPLICATE_SPEAKER ||
          problem.kind === PROBLEM_KIND_MISSING_SPEAKER_LABEL,
      );
      editor.setDecorations(duplicateSpeakerDecoration, createProblemDecorationOptions(speakerMarkupProblems));
      if (speakerMarkupProblems.length) {
        const highlightStyle = getDuplicateSpeakerHighlightStyle(config);
        rulerGroups.push({
          problems: speakerMarkupProblems,
          color: highlightStyle.overviewRulerColor,
        });
      }
    }
    if (paragraphPunctuationDecoration) {
      const paragraphPunctuationProblems = problems.filter(
        (problem) => problem.kind === PROBLEM_KIND_PARAGRAPH_PUNCTUATION,
      );
      const displayedParagraphPunctuation = filterParagraphPunctuationProblemsForEditor(
        paragraphPunctuationProblems,
        editor,
        problems,
      );
      editor.setDecorations(
        paragraphPunctuationDecoration,
        createParagraphPunctuationDecorationOptions(displayedParagraphPunctuation),
      );
      if (displayedParagraphPunctuation.length) {
        rulerGroups.push({
          problems: displayedParagraphPunctuation,
          color: PARAGRAPH_PUNCTUATION_PROBLEM_COLOR,
        });
      }
    }
    const sageProblems = (problems || []).filter((problem) => problem.kind === PROBLEM_KIND_TEXT_CORRECTION);
    const sageSpelling = sageProblems.filter(
      (problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_SPELLING,
    );
    const sagePunctuation = sageProblems.filter(
      (problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_PUNCTUATION,
    );
    const sageAgreement = sageProblems.filter(
      (problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_AGREEMENT,
    );
    applySageCorrectionDecorations(editor, problems, {
      spellingCorrectionDecoration,
      sagePunctuationCorrectionDecoration,
      agreementCorrectionDecoration,
      sageSpelling,
      sagePunctuation,
      sageAgreement,
    });
    if (sageSpelling.length) {
      rulerGroups.push({ problems: sageSpelling, color: SPELLING_PROBLEM_COLOR });
    }
    if (sagePunctuation.length) {
      rulerGroups.push({ problems: sagePunctuation, color: SAGE_PUNCTUATION_PROBLEM_COLOR });
    }
    if (sageAgreement.length) {
      rulerGroups.push({ problems: sageAgreement, color: AGREEMENT_PROBLEM_COLOR });
    }
    applyOverviewRulerMarks(editor, collectOverviewRulerMarkItems(rulerGroups));
  } catch (error) {
    console.warn("TypeMate: failed to apply problem decorations", error);
  }
}

function applySageCorrectionDecorations(
  editor,
  problems,
  {
    spellingCorrectionDecoration,
    sagePunctuationCorrectionDecoration,
    agreementCorrectionDecoration,
    sageSpelling,
    sagePunctuation,
    sageAgreement,
  },
) {
  const allSage = (problems || []).filter((problem) => problem.kind === PROBLEM_KIND_TEXT_CORRECTION);
  const spelling =
    sageSpelling || allSage.filter((problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_SPELLING);
  const punctuation =
    sagePunctuation ||
    allSage.filter((problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_PUNCTUATION);
  const agreement =
    sageAgreement || allSage.filter((problem) => problemCorrectionCategory(problem) === CORRECTION_CATEGORY_AGREEMENT);
  if (spellingCorrectionDecoration) {
    editor.setDecorations(spellingCorrectionDecoration, createProblemDecorationOptions(spelling));
  }
  if (sagePunctuationCorrectionDecoration) {
    editor.setDecorations(sagePunctuationCorrectionDecoration, createProblemDecorationOptions(punctuation));
  }
  if (agreementCorrectionDecoration) {
    editor.setDecorations(agreementCorrectionDecoration, createProblemDecorationOptions(agreement));
  }
}

function isRedLocalProblemKind(kind) {
  return (
    kind === PROBLEM_KIND_REPEATED_WORD ||
    kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME ||
    kind === PROBLEM_KIND_SINGLE_LETTER_WORD
  );
}

function updateRepeatedWordDecorations(document) {
  updateDocumentDecorations(document);
}

function ensureRepeatedWordDecorationType() {
  if (!repeatedWordDecorationType) {
    repeatedWordDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: createProblemSquiggleTextDecoration(REPEATED_WORD_PROBLEM_COLOR),
      backgroundColor: REPEATED_WORD_PROBLEM_BACKGROUND_COLOR,
    });
  }
  return repeatedWordDecorationType;
}

function resetDuplicateSpeakerDecorationType() {
  if (duplicateSpeakerDecorationType) {
    duplicateSpeakerDecorationType.dispose();
    duplicateSpeakerDecorationType = null;
  }
  cachedDuplicateSpeakerParagraphFillColor = "";
}

function ensureDuplicateSpeakerDecorationType(fillColor) {
  const resolvedFillColor = normalizeHighlightColor(fillColor, DEFAULT_DUPLICATE_SPEAKER_PARAGRAPH_FILL_COLOR);
  if (!duplicateSpeakerDecorationType || cachedDuplicateSpeakerParagraphFillColor !== resolvedFillColor) {
    resetDuplicateSpeakerDecorationType();
    cachedDuplicateSpeakerParagraphFillColor = resolvedFillColor;
    const highlightStyle = getDuplicateSpeakerHighlightStyle(configFromHighlightColor(resolvedFillColor));
    duplicateSpeakerDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      backgroundColor: highlightStyle.backgroundColor,
    });
  }
  return duplicateSpeakerDecorationType;
}

function configFromHighlightColor(fillColor) {
  return {
    get(key, fallback) {
      if (key === "duplicateSpeakerParagraphFillColor") {
        return fillColor;
      }
      return fallback;
    },
  };
}

function ensureSpellingCorrectionDecorationType() {
  if (!spellingCorrectionDecorationType) {
    spellingCorrectionDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: createProblemSquiggleTextDecoration(SPELLING_PROBLEM_COLOR),
      backgroundColor: SPELLING_PROBLEM_BACKGROUND_COLOR,
    });
  }
  return spellingCorrectionDecorationType;
}

function ensureSagePunctuationCorrectionDecorationType() {
  if (!sagePunctuationCorrectionDecorationType) {
    sagePunctuationCorrectionDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: createProblemSquiggleTextDecoration(SAGE_PUNCTUATION_PROBLEM_COLOR),
      backgroundColor: SAGE_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
    });
  }
  return sagePunctuationCorrectionDecorationType;
}

function ensureAgreementCorrectionDecorationType() {
  if (!agreementCorrectionDecorationType) {
    agreementCorrectionDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: createProblemSquiggleTextDecoration(AGREEMENT_PROBLEM_COLOR),
      backgroundColor: AGREEMENT_PROBLEM_BACKGROUND_COLOR,
    });
  }
  return agreementCorrectionDecorationType;
}

function ensureParagraphPunctuationDecorationType() {
  if (!paragraphPunctuationDecorationType) {
    paragraphPunctuationDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      textDecoration: createProblemSquiggleTextDecoration(PARAGRAPH_PUNCTUATION_PROBLEM_COLOR),
      backgroundColor: PARAGRAPH_PUNCTUATION_PROBLEM_BACKGROUND_COLOR,
    });
  }
  return paragraphPunctuationDecorationType;
}

function resetLabelAndTimecodeDecorationTypes() {
  if (timecodeSingleDecorationType) {
    timecodeSingleDecorationType.dispose();
    timecodeSingleDecorationType = null;
  }
  if (timecodeIntervalDecorationType) {
    timecodeIntervalDecorationType.dispose();
    timecodeIntervalDecorationType = null;
  }
  if (staffSpeakerLabelDecorationType) {
    staffSpeakerLabelDecorationType.dispose();
    staffSpeakerLabelDecorationType = null;
  }
  if (respondentSpeakerLabelDecorationType) {
    respondentSpeakerLabelDecorationType.dispose();
    respondentSpeakerLabelDecorationType = null;
  }
  cachedStaffSpeakerLabelColor = "";
  cachedRespondentSpeakerLabelColor = "";
  cachedTimecodeHighlightColor = "";
}

function ensureTimecodeSingleDecorationType(color) {
  const resolvedColor = normalizeHighlightColor(color, DEFAULT_TIMECODE_HIGHLIGHT_COLOR);
  if (!timecodeSingleDecorationType || cachedTimecodeHighlightColor !== resolvedColor) {
    if (timecodeSingleDecorationType) {
      timecodeSingleDecorationType.dispose();
    }
    cachedTimecodeHighlightColor = resolvedColor;
    timecodeSingleDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      color: resolvedColor,
      fontWeight: "bold",
      textDecoration: "underline",
      cursor: "pointer",
      overviewRulerColor: resolvedColor,
      overviewRulerLane: vscode.OverviewRulerLane.Full,
    });
  }
  return timecodeSingleDecorationType;
}

function ensureTimecodeIntervalDecorationType(color) {
  const resolvedColor = normalizeHighlightColor(color, DEFAULT_TIMECODE_HIGHLIGHT_COLOR);
  if (!timecodeIntervalDecorationType || cachedTimecodeHighlightColor !== resolvedColor) {
    if (timecodeIntervalDecorationType) {
      timecodeIntervalDecorationType.dispose();
    }
    cachedTimecodeHighlightColor = resolvedColor;
    timecodeIntervalDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedClosed,
      color: resolvedColor,
      fontWeight: "bold",
      textDecoration: "underline",
      cursor: "pointer",
      overviewRulerColor: resolvedColor,
      overviewRulerLane: vscode.OverviewRulerLane.Full,
    });
  }
  return timecodeIntervalDecorationType;
}

function ensureStaffSpeakerLabelDecorationType(color) {
  const resolvedColor = normalizeHighlightColor(color, DEFAULT_STAFF_SPEAKER_LABEL_COLOR);
  if (!staffSpeakerLabelDecorationType || cachedStaffSpeakerLabelColor !== resolvedColor) {
    if (staffSpeakerLabelDecorationType) {
      staffSpeakerLabelDecorationType.dispose();
    }
    cachedStaffSpeakerLabelColor = resolvedColor;
    staffSpeakerLabelDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedOpen,
      color: resolvedColor,
      fontWeight: "bold",
    });
  }
  return staffSpeakerLabelDecorationType;
}

function ensureRespondentSpeakerLabelDecorationType(color) {
  const resolvedColor = normalizeHighlightColor(color, DEFAULT_RESPONDENT_SPEAKER_LABEL_COLOR);
  if (!respondentSpeakerLabelDecorationType || cachedRespondentSpeakerLabelColor !== resolvedColor) {
    if (respondentSpeakerLabelDecorationType) {
      respondentSpeakerLabelDecorationType.dispose();
    }
    cachedRespondentSpeakerLabelColor = resolvedColor;
    respondentSpeakerLabelDecorationType = vscode.window.createTextEditorDecorationType({
      rangeBehavior: vscode.DecorationRangeBehavior.ClosedOpen,
      color: resolvedColor,
      fontWeight: "bold",
    });
  }
  return respondentSpeakerLabelDecorationType;
}

function clearDocumentDecorations(editors = vscode.window.visibleTextEditors || []) {
  clearRepeatedWordDecorations(editors);
  clearDecorationType(editors, duplicateSpeakerDecorationType, () => {
    resetDuplicateSpeakerDecorationType();
  });
  clearDecorationType(editors, paragraphPunctuationDecorationType, () => {
    paragraphPunctuationDecorationType = null;
  });
  clearDecorationType(editors, spellingCorrectionDecorationType, () => {
    spellingCorrectionDecorationType = null;
  });
  clearDecorationType(editors, sagePunctuationCorrectionDecorationType, () => {
    sagePunctuationCorrectionDecorationType = null;
  });
  clearDecorationType(editors, agreementCorrectionDecorationType, () => {
    agreementCorrectionDecorationType = null;
  });
  clearDecorationType(editors, timecodeSingleDecorationType, () => {
    timecodeSingleDecorationType = null;
  });
  clearDecorationType(editors, timecodeIntervalDecorationType, () => {
    timecodeIntervalDecorationType = null;
  });
  clearDecorationType(editors, staffSpeakerLabelDecorationType, () => {
    staffSpeakerLabelDecorationType = null;
  });
  clearDecorationType(editors, respondentSpeakerLabelDecorationType, () => {
    respondentSpeakerLabelDecorationType = null;
  });
  disposeOverviewRulerDecorationTypes(editors);
}

function clearDecorationType(editors, decorationType, reset) {
  if (!decorationType) {
    return;
  }
  editors.forEach((editor) => {
    editor.setDecorations(decorationType, []);
  });
  decorationType.dispose();
  reset();
}

function clearRepeatedWordDecorations(editors = vscode.window.visibleTextEditors || []) {
  clearDecorationType(editors, repeatedWordDecorationType, () => {
    repeatedWordDecorationType = null;
  });
}

function clearSageCorrectionDecorations(editors = vscode.window.visibleTextEditors || [], keepLanguageChecks = false) {
  if (!keepLanguageChecks) {
    clearDecorationType(editors, spellingCorrectionDecorationType, () => {
      spellingCorrectionDecorationType = null;
    });
    clearDecorationType(editors, agreementCorrectionDecorationType, () => {
      agreementCorrectionDecorationType = null;
    });
  }
  clearDecorationType(editors, sagePunctuationCorrectionDecorationType, () => {
    sagePunctuationCorrectionDecorationType = null;
  });
}

module.exports = {
  REPEATED_WORD_DECORATION_UPDATE_DELAY_MS,
  configureDocumentDecorations,
  disposeDocumentDecorations,
  scheduleDocumentDecorationsUpdate,
  scheduleRepeatedWordDecorationsUpdate,
  refreshDocumentDecorationsNow,
  updateDocumentDecorations,
  updateRepeatedWordDecorations,
  resetLabelAndTimecodeDecorationTypes,
  resetDuplicateSpeakerDecorationType,
  clearDocumentDecorations,
  clearRepeatedWordDecorations,
  clearSageCorrectionDecorations,
  ensureParagraphPunctuationDecorationType,
  ensureSpellingCorrectionDecorationType,
  ensureSagePunctuationCorrectionDecorationType,
  ensureAgreementCorrectionDecorationType,
  assignOverviewRulerLanes,
  computeOverviewRulerProximityLines,
  collectOverviewRulerMarkItems,
  OVERVIEW_RULER_LANE_FULL,
  OVERVIEW_RULER_LANE_LEFT,
  OVERVIEW_RULER_LANE_CENTER,
  OVERVIEW_RULER_LANE_RIGHT,
};
