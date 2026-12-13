function createMockVscode(options = {}) {
  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
    with(line = this.line, character = this.character) {
      return new Position(line, character);
    }
  }

  class Range {
    constructor(start, end, endLine, endCharacter) {
      if (arguments.length === 4) {
        this.start = new Position(start, end);
        this.end = new Position(endLine, endCharacter);
      } else {
        this.start = start;
        this.end = end;
      }
    }
  }

  const minimal = options.minimal === true;

  if (minimal) {
    return { Position, Range };
  }

  return {
    Position,
    Range,
    ThemeColor: class {},
    Diagnostic: class {
      constructor(range, message, severity) {
        this.range = range;
        this.message = message;
        this.severity = severity;
      }
    },
    DiagnosticSeverity: { Error: 0, Warning: 1, Information: 2, Hint: 3 },
    Uri: { file: (p) => ({ fsPath: p, toString: () => p }) },
    workspace: {
      getConfiguration: () => ({ get: (_key, fallback) => fallback }),
      workspaceFolders: [],
    },
    window: options.window || {
      activeTextEditor: null,
      visibleTextEditors: [],
      createTextEditorDecorationType: () => ({ dispose: () => {} }),
      state: { focused: true },
    },
    commands: {},
    languages: {},
    TextDocumentChangeReason: { Undo: 1, Redo: 2 },
    TextEditorSelectionChangeKind: { Keyboard: 1, Mouse: 2, Command: 3 },
    DecorationRangeBehavior: { ClosedClosed: 0, ClosedOpen: 3 },
    OverviewRulerLane: { Left: 1, Center: 2, Right: 4, Full: 7 },
    TextEditorRevealType: { Default: 0, InCenterIfOutsideViewport: 2 },
    EndOfLine: { LF: 1, CRLF: 2 },
    Selection: class {
      constructor(anchor, active) {
        this.anchor = anchor;
        this.active = active;
      }
    },
    InlineCompletionItem: class {
      constructor(insertText, range) {
        this.insertText = insertText;
        this.range = range;
      }
    },
    QuickPickItemKind: { Default: 0, Separator: -1 },
    StatusBarAlignment: { Left: 1, Right: 2 },
  };
}

function withMockVscode(loadFn, options = {}) {
  const Module = require("node:module");
  const originalLoad = Module._load;
  Module._load = function loadWithMock(request, parent, isMain) {
    if (request === "vscode") {
      return createMockVscode(options);
    }
    return originalLoad.call(this, request, parent, isMain);
  };
  try {
    return loadFn();
  } finally {
    Module._load = originalLoad;
  }
}

module.exports = {
  createMockVscode,
  withMockVscode,
};
