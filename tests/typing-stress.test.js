const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const Module = require("node:module");

const typingLibDir = path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib");

function clearLibModule(name) {
  const resolved = require.resolve(path.join(typingLibDir, `${name}.js`));
  delete require.cache[resolved];
}

test("typing stress burst keeps every space and never drops bare spaces under hyphen defer", async () => {
  const originalLoad = Module._load;
  const originalSetTimeout = global.setTimeout;
  const runtimeDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-typing-stress-"));
  const lines = [""];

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

  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-typing-stress.txt" },
  };

  const editor = {
    document,
    selections: [],
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      if (this._selection && this._selection.active.line === edit.range.start.line) {
        const cursorCharacter =
          this._selection.active.character +
          (edit.replacement.length - (edit.range.end.character - edit.range.start.character));
        this.selection = new Selection(new Position(0, cursorCharacter), new Position(0, cursorCharacter));
      }
      return true;
    },
  };
  editor.selection = new Selection(new Position(0, 0), new Position(0, 0));

  Module._load = function loadWithTypingStressMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: {
          get activeTextEditor() {
            return editor;
          },
        },
        workspace: {
          getConfiguration() {
            return { get: (_key, fallback) => fallback };
          },
        },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    for (const name of [
      "typing-correction-handlers",
      "typing-corrections",
      "hyphen-correction",
      "hyphen-resources",
      "hotstring-catalog",
      "double-space-comma",
    ]) {
      clearLibModule(name);
    }

    const typingCorrections = require(path.join(typingLibDir, "typing-corrections.js"));
    const { createTypingCorrectionHandlerMap } = require(path.join(typingLibDir, "typing-correction-handlers.js"));
    const { configureHyphenResources } = require(path.join(typingLibDir, "hyphen-resources.js"));
    const { configureHotstringCatalog } = require(path.join(typingLibDir, "hotstring-catalog.js"));
    const { isSingleTypingChange } = require(path.join(typingLibDir, "text-char-utils.js"));

    configureHotstringCatalog({
      getDataDir: () => runtimeDir,
      getRuntimeDir: () => runtimeDir,
      getBundledCatalogPath: () => path.join(runtimeDir, "missing-hotstrings.txt"),
    });
    configureHyphenResources({
      getRuntimeDir: () => runtimeDir,
      getBundledResourcePath: (fileName) => path.resolve(__dirname, "../resources", fileName),
    });
    typingCorrections.configureTypingCorrections({
      isSingleTypingChange,
      handlers: createTypingCorrectionHandlerMap(),
    });

    const words = ["слово", "чтото", "просто", "текст", "еще", "раз"];
    const queued = [];
    for (const word of words) {
      for (const ch of word) {
        const start = lines[0].length;
        lines[0] += ch;
        editor.selection = new Selection(new Position(0, lines[0].length), new Position(0, lines[0].length));
        queued.push(
          typingCorrections.runTypingCorrectionsOnDocumentChange({
            document,
            contentChanges: [
              {
                text: ch,
                rangeLength: 0,
                range: { start: new Position(0, start), end: new Position(0, start) },
              },
            ],
          }),
        );
      }
      const spaceAt = lines[0].length;
      lines[0] += " ";
      editor.selection = new Selection(new Position(0, lines[0].length), new Position(0, lines[0].length));
      queued.push(
        typingCorrections.runTypingCorrectionsOnDocumentChange({
          document,
          contentChanges: [
            {
              text: " ",
              rangeLength: 0,
              range: { start: new Position(0, spaceAt), end: new Position(0, spaceAt) },
            },
          ],
        }),
      );
    }

    await Promise.all(queued);
    await new Promise((resolve) => originalSetTimeout(resolve, 80));
    await typingCorrections.flushTypingCorrectionChain();

    const finalLine = lines[0];
    const spaceCount = (finalLine.match(/ /gu) || []).length;
    assert.equal(spaceCount, words.length, `expected ${words.length} spaces, got ${spaceCount} in "${finalLine}"`);
    assert.match(finalLine, /что-то /iu, `hyphen should expand compact word: "${finalLine}"`);
    assert.doesNotMatch(finalLine, /чтото/iu, `compact typo should not remain: "${finalLine}"`);
    // Bare spaces between ordinary words must remain (no accidental commas from single spaces).
    assert.match(finalLine, /слово /iu);
    assert.match(finalLine, /просто /iu);
  } finally {
    Module._load = originalLoad;
    global.setTimeout = originalSetTimeout;
    try {
      fs.rmSync(runtimeDir, { recursive: true, force: true });
    } catch {
      // ignore cleanup failures
    }
  }
});

test("AHK no longer hooks bare Space for skip-word or post-undo", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  const guardSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_guard.ahk"), "utf8");
  assert.match(hotkeysSource, /defaultBinding: "\^\+Space"/u);
  assert.doesNotMatch(hotkeysSource, /RegisterCustomComboPrefix|PrefixKeySender|\$Space/u);
  assert.match(hotkeysSource, /IsTypingPrefixCombo/u);
  assert.doesNotMatch(guardSource, /Hotkey\("Space"/u);
});

test("hyphen defer claims event but does not block the typing correction chain", async () => {
  const originalLoad = Module._load;
  const originalSetTimeout = global.setTimeout;
  const runtimeDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-hyphen-chain-"));
  const lines = ["чтот"];
  let chainTurn = 0;
  let secondStartedBeforeFlush = false;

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
  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-hyphen-chain.txt" },
  };
  const editor = {
    document,
    selections: [],
    _selection: new Selection(new Position(0, 4), new Position(0, 4)),
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      return true;
    },
  };

  Module._load = function loadMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: { get activeTextEditor() { return editor; } },
        workspace: { getConfiguration() { return { get: (_k, f) => f }; } },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    for (const name of ["typing-correction-handlers", "typing-corrections", "hyphen-correction", "hyphen-resources", "hotstring-catalog"]) {
      clearLibModule(name);
    }
    const typingCorrections = require(path.join(typingLibDir, "typing-corrections.js"));
    const handlers = require(path.join(typingLibDir, "typing-correction-handlers.js"));
    const { configureHyphenResources } = require(path.join(typingLibDir, "hyphen-resources.js"));
    const { configureHotstringCatalog } = require(path.join(typingLibDir, "hotstring-catalog.js"));
    const { isSingleTypingChange } = require(path.join(typingLibDir, "text-char-utils.js"));
    configureHotstringCatalog({
      getDataDir: () => runtimeDir,
      getRuntimeDir: () => runtimeDir,
      getBundledCatalogPath: () => path.join(runtimeDir, "missing-hotstrings.txt"),
    });
    configureHyphenResources({
      getRuntimeDir: () => runtimeDir,
      getBundledResourcePath: (fileName) => path.resolve(__dirname, "../resources", fileName),
    });

    const map = handlers.createTypingCorrectionHandlerMap();
    const wrapped = {
      ...map,
      applyHyphenCorrection: async (event) => {
        chainTurn += 1;
        const turn = chainTurn;
        const result = await map.applyHyphenCorrection(event);
        if (turn === 1) {
          // First turn should finish before the deferred flush joins the chain.
          assert.equal(result, true);
        }
        return result;
      },
      applyDoubleSpaceComma: async (event) => {
        if (chainTurn === 1) {
          secondStartedBeforeFlush = true;
        }
        return map.applyDoubleSpaceComma(event);
      },
    };
    typingCorrections.configureTypingCorrections({
      isSingleTypingChange,
      handlers: wrapped,
    });

    lines[0] = "чтото";
    editor.selection = new Selection(new Position(0, 5), new Position(0, 5));
    const first = typingCorrections.runTypingCorrectionsOnDocumentChange({
      document,
      contentChanges: [
        {
          text: "о",
          rangeLength: 0,
          range: { start: new Position(0, 4), end: new Position(0, 4) },
        },
      ],
    });

    const spaceAt = lines[0].length;
    lines[0] += " ";
    editor.selection = new Selection(new Position(0, spaceAt + 1), new Position(0, spaceAt + 1));
    const second = typingCorrections.runTypingCorrectionsOnDocumentChange({
      document,
      contentChanges: [
        {
          text: " ",
          rangeLength: 0,
          range: { start: new Position(0, spaceAt), end: new Position(0, spaceAt) },
        },
      ],
    });

    await first;
    await second;
    assert.equal(secondStartedBeforeFlush, true, "space correction turn must start before deferred hyphen flush");
    await new Promise((resolve) => originalSetTimeout(resolve, 50));
    await typingCorrections.flushTypingCorrectionChain();
    assert.match(lines[0], /что-то /iu);
  } finally {
    Module._load = originalLoad;
    global.setTimeout = originalSetTimeout;
    try {
      fs.rmSync(runtimeDir, { recursive: true, force: true });
    } catch {
      // ignore
    }
  }
});
