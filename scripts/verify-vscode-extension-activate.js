#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");
const os = require("node:os");
const Module = require("module");

const repoRoot = path.resolve(__dirname, "..");
const extRoot = path.join(repoRoot, "vscode-extension", "typemate-vscode");
const libDir = path.join(extRoot, "lib");

function createMockVscode() {
  const noop = () => {};
  const asyncNoop = async () => undefined;
  const disposable = { dispose: noop };
  const statusBarItem = () => ({
    text: "",
    tooltip: "",
    color: undefined,
    backgroundColor: undefined,
    command: undefined,
    show: noop,
    hide: noop,
    dispose: noop,
  });
  const outputChannel = () => ({
    appendLine: noop,
    show: noop,
    dispose: noop,
    clear: noop,
  });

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
  class Selection extends Range {}
  class ThemeColor {
    constructor(id) {
      this.id = id;
    }
  }
  class MarkdownString {
    constructor(value = "") {
      this.value = value;
    }
    appendMarkdown(value) {
      this.value += value;
      return this;
    }
  }
  class Diagnostic {
    constructor(range, message, severity) {
      this.range = range;
      this.message = message;
      this.severity = severity;
    }
  }
  class Hover {
    constructor(contents) {
      this.contents = contents;
    }
  }
  class CodeAction {
    constructor(title, kind) {
      this.title = title;
      this.kind = kind;
    }
  }
  class InlineCompletionItem {
    constructor(insertText, range) {
      this.insertText = insertText;
      this.range = range;
    }
  }
  class EventEmitter {
    constructor() {
      this._listeners = [];
      this.event = (listener) => {
        this._listeners.push(listener);
        return { dispose: () => {} };
      };
    }
    fire(value) {
      for (const listener of this._listeners) {
        listener(value);
      }
    }
  }

  const configuration = {
    get: (_key, fallback) => fallback,
    update: asyncNoop,
    inspect: () => ({}),
  };

  return {
    Position,
    Range,
    Selection,
    ThemeColor,
    MarkdownString,
    Diagnostic,
    Hover,
    CodeAction,
    InlineCompletionItem,
    EventEmitter,
    Uri: {
      file: (filePath) => ({
        fsPath: filePath,
        scheme: "file",
        toString: () => `file://${filePath.replace(/\\/g, "/")}`,
      }),
      parse: (value) => ({
        fsPath: String(value).replace(/^file:\/\//, ""),
        scheme: "file",
        toString: () => String(value),
      }),
    },
    workspace: {
      getConfiguration: () => configuration,
      workspaceFolders: [],
      textDocuments: [],
      onDidChangeConfiguration: () => disposable,
      onDidChangeTextDocument: () => disposable,
      onDidSaveTextDocument: () => disposable,
      onWillSaveTextDocument: () => disposable,
      onDidOpenTextDocument: () => disposable,
      onDidCloseTextDocument: () => disposable,
      openTextDocument: asyncNoop,
      fs: {
        readFile: async () => Buffer.from(""),
        writeFile: asyncNoop,
        stat: async () => ({ type: 1, ctime: 0, mtime: 0, size: 0 }),
      },
    },
    window: {
      activeTextEditor: null,
      visibleTextEditors: [],
      state: { focused: true },
      createStatusBarItem: () => statusBarItem(),
      createOutputChannel: () => outputChannel(),
      createTextEditorDecorationType: () => disposable,
      showErrorMessage: asyncNoop,
      showInformationMessage: asyncNoop,
      showWarningMessage: asyncNoop,
      showQuickPick: asyncNoop,
      setStatusBarMessage: () => disposable,
      onDidChangeActiveTextEditor: () => disposable,
      onDidChangeVisibleTextEditors: () => disposable,
      onDidChangeTextEditorSelection: () => disposable,
      onDidChangeWindowState: () => disposable,
    },
    commands: {
      executeCommand: asyncNoop,
      registerCommand: () => disposable,
    },
    languages: {
      registerHoverProvider: () => disposable,
      registerCodeActionsProvider: () => disposable,
      registerCompletionItemProvider: () => disposable,
      registerInlineCompletionItemProvider: () => disposable,
      registerDocumentLinkProvider: () => disposable,
      createDiagnosticCollection: () => ({
        set: noop,
        delete: noop,
        clear: noop,
        dispose: noop,
      }),
    },
    DiagnosticSeverity: { Error: 0, Warning: 1, Information: 2, Hint: 3 },
    StatusBarAlignment: { Left: 1, Right: 2 },
    ConfigurationTarget: { Global: 1, Workspace: 2, WorkspaceFolder: 3 },
    TextDocumentChangeReason: { Undo: 1 },
    TextEditorSelectionChangeKind: { Keyboard: 1, Mouse: 2, Command: 3 },
    DecorationRangeBehavior: { ClosedClosed: 0, ClosedOpen: 3 },
    OverviewRulerLane: { Left: 1, Center: 2, Right: 4, Full: 7 },
    TextEditorRevealType: { Default: 0 },
    CodeActionKind: class CodeActionKind {
      static QuickFix = new CodeActionKind("quickfix");
      static Source = new CodeActionKind("source");

      constructor(value) {
        this.value = value;
      }

      append(part) {
        return new this.constructor(`${this.value}.${part}`);
      }
    },
    ProgressLocation: { Notification: 15 },
    ExtensionMode: { Production: 1, Development: 2, Test: 3 },
  };
}

function withMockVscode(loadFn) {
  const originalLoad = Module._load;
  const mock = createMockVscode();
  const failures = [];
  const originalShowError = mock.window.showErrorMessage;
  mock.window.showErrorMessage = async (...args) => {
    failures.push(String(args[0] || ""));
    return originalShowError(...args);
  };
  Module._load = function loadWithMock(request, parent, isMain) {
    if (request === "vscode") {
      return mock;
    }
    return originalLoad.call(this, request, parent, isMain);
  };
  try {
    return { result: loadFn(mock), mock, failures };
  } finally {
    Module._load = originalLoad;
  }
}

function clearExtensionCache() {
  for (const key of Object.keys(require.cache)) {
    if (key.replace(/\\/g, "/").includes("/typemate-vscode/")) {
      delete require.cache[key];
    }
  }
}

function parseCheckAllModules() {
  const fails = [];
  for (const file of fs.readdirSync(libDir).filter((name) => name.endsWith(".js"))) {
    try {
      new vm.Script(fs.readFileSync(path.join(libDir, file), "utf8"), { filename: file });
    } catch (error) {
      fails.push(`${file}: ${error.message}`);
    }
  }
  return fails;
}

function findDuplicateDestructuredImports() {
  const dups = [];
  for (const file of fs.readdirSync(libDir).filter((name) => name.endsWith(".js"))) {
    const src = fs.readFileSync(path.join(libDir, file), "utf8");
    const re = /(?:const|let|var)\s*\{([^}]+)\}\s*=\s*require\([^)]+\)/g;
    let match;
    while ((match = re.exec(src))) {
      const names = match[1]
        .split(",")
        .map((part) => part.trim().split(/\s*:\s*|\s+as\s+/)[0].trim())
        .filter(Boolean);
      const counts = new Map();
      for (const name of names) {
        counts.set(name, (counts.get(name) || 0) + 1);
      }
      for (const [name, count] of counts) {
        if (count > 1) {
          dups.push(`${file}: ${name} x${count}`);
        }
      }
    }
    // Also catch same binding imported twice across sibling requires in file top-level.
    const topBindings = [];
    const topRe = /^(?:const|let|var)\s*(?:\{([^}]+)\}|([A-Za-z_][A-Za-z0-9_]*))\s*=/gm;
    let topMatch;
    while ((topMatch = topRe.exec(src))) {
      if (topMatch[1]) {
        for (const part of topMatch[1].split(",")) {
          const name = part.trim().split(/\s*:\s*/)[0].trim().split(/\s+as\s+/).pop();
          if (name) {
            topBindings.push(name);
          }
        }
      } else if (topMatch[2]) {
        topBindings.push(topMatch[2]);
      }
    }
    const seen = new Map();
    for (const name of topBindings) {
      seen.set(name, (seen.get(name) || 0) + 1);
    }
    for (const [name, count] of seen) {
      if (count > 1) {
        dups.push(`${file}: top-level '${name}' x${count}`);
      }
    }
  }
  return dups;
}

async function main() {
  const parseFails = parseCheckAllModules();
  if (parseFails.length) {
    console.error("PARSE FAILURES:");
    for (const line of parseFails) {
      console.error(`  ${line}`);
    }
    process.exitCode = 1;
    return;
  }

  const dupFails = findDuplicateDestructuredImports();
  if (dupFails.length) {
    console.error("DUPLICATE IMPORT BINDINGS:");
    for (const line of dupFails) {
      console.error(`  ${line}`);
    }
    process.exitCode = 1;
    return;
  }

  // The real activation path publishes a PID and watches the request queue.
  // A mock host must never take ownership of a running editor's markers.
  const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-activation-"));
  process.env.APPDATA = path.join(tempRoot, "Roaming");
  process.env.LOCALAPPDATA = path.join(tempRoot, "Local");
  process.once("exit", () => fs.rmSync(tempRoot, { recursive: true, force: true, maxRetries: 3 }));
  clearExtensionCache();
  let activateError = null;
  process.on("unhandledRejection", (reason) => {
    activateError = reason;
  });

  const { result, failures } = withMockVscode((mock) => {
    const boot = require(path.join(extRoot, "lib", "extension-bootstrap.js"));
    const context = {
      subscriptions: [],
      extensionPath: extRoot,
      extensionUri: mock.Uri.file(extRoot),
      globalState: { get: () => undefined, update: async () => undefined },
      workspaceState: { get: () => undefined, update: async () => undefined },
      asAbsolutePath: (relativePath) => path.join(extRoot, relativePath),
    };
    boot.activate(context);
    // Exercise status-bar update path that previously crashed activate.
    if (boot._private && typeof boot._private.updateProblemStatusBars === "function") {
      boot._private.updateProblemStatusBars();
    }
    return { boot, context };
  });

  await new Promise((resolve) => setImmediate(resolve));
  await new Promise((resolve) => setTimeout(resolve, 50));

  if (failures.length) {
    console.error("ACTIVATE FAILURES:");
    for (const line of failures) {
      console.error(`  ${line}`);
    }
    process.exitCode = 1;
    return;
  }
  if (activateError) {
    console.error("UNHANDLED REJECTION:", activateError && activateError.stack ? activateError.stack : activateError);
    process.exitCode = 1;
    return;
  }

  result.boot.deactivate();
  console.log("OK: extension bootstrap + activate + deactivate completed");
  console.log(`subscriptions: ${result.context.subscriptions.length}`);
  process.exit(process.exitCode || 0);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
