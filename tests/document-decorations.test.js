const { test } = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");
const { withMockVscode } = require("./mock-vscode");

const originalLoad = Module._load;
const documentDecorationsPath = path.resolve(
  __dirname,
  "../vscode-extension/typemate-vscode/lib/document-decorations.js",
);

function buildVscodeMock(decorationCalls) {
  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }

  class Range {
    constructor(start, end) {
      this.start = start;
      this.end = end;
    }
  }

  return {
    Position,
    Range,
    ThemeColor: class {},
    workspace: {
      getConfiguration: () => ({
        get: (_key, fallback) => fallback,
      }),
    },
    window: {
      visibleTextEditors: [
        {
          document: {
            lineCount: 2,
            isClosed: false,
            uri: { toString: () => "file:///test.txt" },
            version: 1,
            lineAt: (line) => ({
              text: line === 0 ? "Карлыгаш: Нет." : "Интервьюер: Да.",
            }),
          },
          setDecorations: (type, options) => {
            decorationCalls.push({ type, options });
          },
        },
      ],
      createTextEditorDecorationType: (options) => ({ options, dispose: () => {} }),
    },
    DecorationRangeBehavior: { ClosedClosed: 0, ClosedOpen: 3 },
    OverviewRulerLane: { Left: 1, Center: 2, Right: 4, Full: 7 },
  };
}

function withVscodeMock(decorationCalls, run) {
  Module._load = function loadWithVscodeMock(request, parent, isMain) {
    if (request === "vscode") {
      return buildVscodeMock(decorationCalls);
    }
    return originalLoad.call(this, request, parent, isMain);
  };
  try {
    return run();
  } finally {
    Module._load = originalLoad;
  }
}

function loadDocumentDecorationsModule() {
  return withVscodeMock([], () => {
    require("../vscode-extension/typemate-vscode/lib/sage-autocorrect-feedback");
    delete require.cache[documentDecorationsPath];
    return require(documentDecorationsPath);
  });
}

test("a word-boundary refresh runs asynchronously without waiting for subsequent typing to stop", (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const decorations = loadDocumentDecorationsModule();
  const delay = decorations.REPEATED_WORD_DECORATION_UPDATE_DELAY_MS;
  let updates = 0;
  decorations.configureDocumentDecorations({ onDecorationsUpdated: () => { updates += 1; } });

  decorations.scheduleDocumentDecorationsUpdate();
  t.mock.timers.tick(Math.floor(delay / 2));
  assert.equal(updates, 0);

  decorations.scheduleDocumentDecorationsUpdate(undefined, { immediate: true });
  decorations.scheduleDocumentDecorationsUpdate();
  assert.equal(updates, 0);
  t.mock.timers.tick(1);
  assert.equal(updates, 1);
  t.mock.timers.tick(delay);
  assert.equal(updates, 1);

  decorations.scheduleDocumentDecorationsUpdate();
  t.mock.timers.tick(delay);
  assert.equal(updates, 2);
  decorations.scheduleDocumentDecorationsUpdate(undefined, { immediate: true });
  decorations.disposeDocumentDecorations();
  t.mock.timers.tick(delay);
  assert.equal(updates, 2);
});

test("speaker expansion, clearing the draft and replacing words repaint on the next turn", (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const lines = ["Респондент: Да.", ""];
  const document = {
    lineCount: lines.length, version: 1, languageId: "plaintext", isDirty: true,
    uri: { scheme: "file", toString: () => "file:///draft.txt" },
    lineAt: (line) => ({ text: lines[line] }),
  };
  const painted = new Map();
  const editor = { document, setDecorations: (type, ranges) => painted.set(type, ranges) };
  const window = {
    activeTextEditor: editor, visibleTextEditors: [editor], state: { focused: true },
    createTextEditorDecorationType: (options) => ({ ...options, dispose() {} }),
  };
  withMockVscode(() => {
    const { collectDocumentProblems, getDuplicateSpeakerHighlightStyle } = require("../vscode-extension/typemate-vscode/lib/problems");
    const handlers = require("../vscode-extension/typemate-vscode/lib/editor-event-handlers");
    delete require.cache[documentDecorationsPath];
    const decorations = require(documentDecorationsPath);
    decorations.configureDocumentDecorations({ getDocumentProblems: (doc) => collectDocumentProblems(doc) });
    handlers.configureEditorEventHandlers({ scheduleDocumentDecorationsUpdate: decorations.scheduleDocumentDecorationsUpdate });
    function replace(text) {
      const rangeLength = lines[1].length;
      lines[1] = text;
      document.version++;
      handlers.handleDocumentChange({ document, contentChanges: [{ text, rangeLength, range: { start: { line: 1, character: 0 } } }] });
      t.mock.timers.tick(1);
    }
    const duplicates = () => [...painted].find(([type]) =>
      type.backgroundColor === getDuplicateSpeakerHighlightStyle().backgroundColor)?.[1];
    replace("Респондент: ");
    assert.deepEqual(duplicates().map(({ range }) => range.start.line), [0, 1]);
    replace("");
    assert.deepEqual(duplicates(), []);
    replace("Модератор: слово слово ");
    assert.ok([...painted].some(([type, ranges]) => type.textDecoration?.includes("underline") &&
      ranges.some(({ range }) => range.start.line === 1 && range.start.character === 17)));
    decorations.disposeDocumentDecorations();
  }, { window });
});

test("incremental checks agree with a fresh scan across blank lines, shifted text and rule changes", () => {
  withMockVscode(() => {
    const { getDocumentProblems } = require("../vscode-extension/typemate-vscode/lib/problem-document-problems");
    const lines = ["слово", "   ", "слово", "Модератор: Это б тест,да.", "Респондент: Да."];
    const document = {
      get lineCount() { return lines.length; }, version: 1, languageId: "plaintext",
      uri: { scheme: "file", toString: () => "file:///checks.txt" },
      lineAt: (line) => ({ text: lines[line] }),
    };
    const settings = { sageCorrectionEnabled: false, russianSpellingEnabled: false };
    const config = { get: (key, fallback) => settings[key] ?? fallback };
    function check() {
      document.version++;
      const actual = getDocumentProblems(document, config);
      assert.deepEqual(actual, getDocumentProblems({ ...document }, config));
      return actual;
    }
    assert.ok(check().some((p) => p.kind === "repeatedWord"));
    lines[0] += ".";
    assert.ok(!check().some((p) => p.kind === "repeatedWord"));
    lines[0] = "слово";
    lines.splice(1, 0, "");
    check();
    settings.repeatedWordIgnorePairs = ["слово слово"];
    settings.singleLetterWordExceptions = ["б"];
    check();
    lines.splice(0, 1);
    check();
    lines[3] = "Модератор: Это тест, да.";
    check();
  });
});

function loadDocumentDecorationsWithMock(overrides = {}) {
  const decorationCalls = [];
  const documentLines = overrides.documentLines || ["Карлыгаш: Нет.", "Интервьюер: Да."];

  Module._load = function loadWithVscodeMock(request, parent, isMain) {
    if (request === "vscode") {
      class Position {
        constructor(line, character) {
          this.line = line;
          this.character = character;
        }
      }

      class Range {
        constructor(start, end) {
          this.start = start;
          this.end = end;
        }
      }

      return {
        Position,
        Range,
        ThemeColor: class {},
        workspace: {
          getConfiguration: () => ({
            get: (key, fallback) => overrides.settings?.[key] ?? fallback,
          }),
        },
        window: {
          visibleTextEditors: [
            {
              document: {
                lineCount: documentLines.length,
                isClosed: false,
                uri: { toString: () => "file:///test.txt" },
                version: 1,
                lineAt: (line) => ({
                  text: documentLines[line],
                }),
              },
              setDecorations: (type, options) => {
                decorationCalls.push({ type, options });
              },
            },
          ],
          createTextEditorDecorationType: (options) => ({ options, dispose() { this.disposed = true; } }),
        },
        DecorationRangeBehavior: { ClosedClosed: 0, ClosedOpen: 3 },
        OverviewRulerLane: { Full: 4 },
      };
    }

    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    const modulePath = path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/document-decorations.js");
    delete require.cache[modulePath];
    const documentDecorations = require(modulePath);
    documentDecorations.configureDocumentDecorations({
      clearScheduledTimer: (timer) => timer,
      getDocumentProblems:
        overrides.getDocumentProblems ||
        (() => {
          throw new Error("problem scan failed");
        }),
      onDecorationsUpdated: () => {},
    });
    decorationCalls.length = 0;
    documentDecorations.refreshDocumentDecorationsNow();
    overrides.afterRefresh?.(decorationCalls, documentDecorations);
    return decorationCalls;
  } finally {
    Module._load = originalLoad;
  }
}

test("transcript decorations still apply when problem scan fails", () => {
  const decorationCalls = loadDocumentDecorationsWithMock();
  assert.ok(decorationCalls.length > 0, "expected setDecorations calls");
  const speakerCalls = decorationCalls.filter((call) => call.options.length > 0);
  assert.ok(speakerCalls.length >= 2, "expected staff and respondent speaker label decorations");
  const decoratedLines = speakerCalls.map((call) => call.options[0].start.line).sort((a, b) => a - b);
  assert.deepEqual(decoratedLines, [0, 1]);
});

test("problem decorations apply when problem scan succeeds", () => {
  const decorationCalls = loadDocumentDecorationsWithMock({
    getDocumentProblems: () => [
      {
        kind: "repeatedWord",
        start: { line: 0, character: 10 },
        end: { line: 0, character: 13 },
      },
      {
        kind: "duplicateSpeaker",
        start: { line: 0, character: 0 },
        end: { line: 0, character: 8 },
      },
    ],
  });
  const nonEmptyCalls = decorationCalls.filter((call) => call.options.length > 0);
  assert.ok(nonEmptyCalls.length >= 3, "expected speaker labels plus problem decorations");
  const problemCalls = decorationCalls.filter(
    (call) =>
      call.type &&
      call.type.options &&
      (call.type.options.textDecoration || call.type.options.backgroundColor === "rgba(156, 124, 245, 0.16)"),
  );
  assert.ok(problemCalls.some((call) => call.options.length > 0), "expected repeated word or duplicate speaker decorations");
});

test("missing speaker labels use the same paragraph fill as duplicate speakers", () => {
  const decorationCalls = loadDocumentDecorationsWithMock({
    documentLines: ["Модератор: Вопрос?", "Я думала, наоборот, в госах запрещают."],
    getDocumentProblems: () => [
      {
        kind: "missingSpeakerLabel",
        start: { line: 1, character: 0 },
        end: { line: 1, character: 39 },
      },
    ],
  });
  const paragraphFillCall = decorationCalls.find(
    (call) =>
      call.type &&
      call.type.options &&
      call.type.options.backgroundColor === "rgba(232, 72, 200, 0.16)" &&
      call.options.length > 0,
  );

  assert.ok(paragraphFillCall, "expected missing speaker paragraph fill");
  assert.equal(paragraphFillCall.options[0].range.start.line, 1);
});

test("timecode decorations use pointer cursor and cover only timecode tokens", () => {
  const line = "Айдана: SKU (00:07:45), затем [00:08:40].";
  const decorationCalls = loadDocumentDecorationsWithMock({ documentLines: [line] });
  const timecodeCalls = decorationCalls.filter((call) => call.type && call.type.options && call.type.options.cursor === "pointer");
  assert.ok(timecodeCalls.length > 0, "expected pointer cursor timecode decoration");

  const decoratedTokens = timecodeCalls
    .flatMap((call) => call.options)
    .map((option) => line.slice(option.range.start.character, option.range.end.character));
  assert.deepEqual(decoratedTokens, ["00:07:45", "00:08:40"]);
});

test("overview ruler spreads nearby multi-color marks across left/center/right", () => {
  Module._load = (request, parent, isMain) => {
    if (request === "vscode") {
      return buildVscodeMock([]);
    }
    return originalLoad(request, parent, isMain);
  };
  try {
    delete require.cache[documentDecorationsPath];
    const {
      assignOverviewRulerLanes,
      OVERVIEW_RULER_LANE_FULL,
      OVERVIEW_RULER_LANE_LEFT,
      OVERVIEW_RULER_LANE_CENTER,
      OVERVIEW_RULER_LANE_RIGHT,
    } = require(documentDecorationsPath);

    const lonely = assignOverviewRulerLanes(
      [{ line: 10, character: 0, color: "red", range: null }],
      3,
    );
    assert.equal(lonely[0].lane, OVERVIEW_RULER_LANE_FULL);

    const trio = assignOverviewRulerLanes(
      [
        { line: 1, character: 0, color: "red", range: null },
        { line: 2, character: 0, color: "orange", range: null },
        { line: 3, character: 0, color: "blue", range: null },
      ],
      5,
    );
    assert.deepEqual(
      trio.map((entry) => entry.lane),
      [OVERVIEW_RULER_LANE_LEFT, OVERVIEW_RULER_LANE_CENTER, OVERVIEW_RULER_LANE_RIGHT],
    );

    const pair = assignOverviewRulerLanes(
      [
        { line: 8, character: 0, color: "red", range: null },
        { line: 9, character: 0, color: "blue", range: null },
      ],
      5,
    );
    assert.deepEqual(
      pair.map((entry) => entry.lane),
      [OVERVIEW_RULER_LANE_LEFT, OVERVIEW_RULER_LANE_RIGHT],
    );

    const sameLine = assignOverviewRulerLanes(
      [
        { line: 4, character: 0, color: "red", range: null },
        { line: 4, character: 5, color: "red", range: null },
        { line: 4, character: 10, color: "red", range: null },
      ],
      1,
    );
    assert.deepEqual(
      sameLine.map((entry) => entry.lane),
      [OVERVIEW_RULER_LANE_LEFT, OVERVIEW_RULER_LANE_CENTER, OVERVIEW_RULER_LANE_RIGHT],
    );

    const distant = assignOverviewRulerLanes(
      [
        { line: 1, character: 0, color: "red", range: null },
        { line: 40, character: 0, color: "blue", range: null },
      ],
      3,
    );
    assert.equal(distant[0].lane, OVERVIEW_RULER_LANE_FULL);
    assert.equal(distant[1].lane, OVERVIEW_RULER_LANE_FULL);
  } finally {
    Module._load = originalLoad;
    delete require.cache[documentDecorationsPath];
  }
});

test("turning off names and timecodes clears their ranges independently and re-enabling restores them", () => {
  const settings = {};
  loadDocumentDecorationsWithMock({
    settings,
    documentLines: ["Мария: Нет. (01:00:00)", "Интервьюер: Да."],
    getDocumentProblems: () => [],
    afterRefresh(calls, decorations) {
      const painted = () => calls.filter(({ options }) => options.length);
      const initial = painted();
      assert.equal(initial.length, 3);
      const timecode = initial.find(({ options }) => options[0].range?.start.character > 0);
      const names = initial.filter((call) => call !== timecode);
      assert.ok(timecode);
      settings.speakerLabelHighlightEnabled = false;
      calls.length = 0;
      decorations.refreshDocumentDecorationsNow();
      assert.ok(names.every(({ type }) => type.disposed));
      assert.equal(painted().length, 1);
      assert.equal(painted()[0].type, timecode.type);
      settings.timecodeHighlightEnabled = false;
      settings.speakerLabelHighlightEnabled = true;
      calls.length = 0;
      decorations.refreshDocumentDecorationsNow();
      assert.ok(timecode.type.disposed);
      assert.deepEqual(painted().map(({ options }) => options[0].start.line).sort(), [0, 1]);
    },
  });
});
