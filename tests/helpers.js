const assert = require("node:assert/strict");
const childProcess = require("node:child_process");
const fs = require("node:fs");
const Module = require("node:module");
const os = require("node:os");
const path = require("node:path");

const originalLoad = Module._load;
let api;
const packageJson = require(path.resolve(__dirname, "../vscode-extension/typemate-vscode/package.json"));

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

    return { Position, Range };
  }

  return originalLoad.call(this, request, parent, isMain);
};

try {
  api = require(path.resolve(__dirname, "../vscode-extension/typemate-vscode/extension.js"))._private;
  if (typeof api.configureSubtitleAutocomplete === "function") {
    api.configureSubtitleAutocomplete({ builtinParticipantDefaults: () => api.DEFAULT_NAMES });
  }
  if (typeof api.configureRussianQuotes === "function") {
    api.configureRussianQuotes({ forceRussianLayout: true });
  }
} finally {
  Module._load = originalLoad;
}

function config(values = {}) {
  return {
    get(key, fallback) {
      return Object.prototype.hasOwnProperty.call(values, key) ? values[key] : fallback;
    },
  };
}

function textDocument(lines) {
  return {
    lineCount: lines.length,
    lineAt(line) {
      return { text: lines[line] };
    },
  };
}

function insertionChange(line, character, text) {
  return {
    text,
    rangeLength: 0,
    range: {
      start: {
        line,
        character,
      },
    },
  };
}

function capitalizationPlan(lineText, character, text, options = {}) {
  return api.createCapitalizationCorrectionPlan(textDocument([lineText]), insertionChange(0, character, text), options);
}

function assertCapPlan(lineText, character, text, expected, options = {}) {
  const plan = capitalizationPlan(lineText, character, text, options);
  assert.deepEqual(plan, expected);
}

function hyphenPlan(lineText, character, text, options = {}) {
  return api.createHyphenCorrectionPlan(textDocument([lineText]), insertionChange(0, character, text), options);
}

const hyphenSuffixRules = api.DEFAULT_HYPHEN_SUFFIX_RULES;

function repeatedWords(lines, options = {}) {
  return api.findRepeatedWordRanges(textDocument(lines), options);
}

function duplicates(values) {
  const seen = new Set();
  const result = new Set();

  values.forEach((value) => {
    if (seen.has(value)) {
      result.add(value);
      return;
    }

    seen.add(value);
  });

  return Array.from(result);
}

function escapeRegExp(value) {
  return String(value).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function stripJsonc(text) {
  let output = "";
  let inString = false;
  let escaped = false;
  let inLineComment = false;
  let inBlockComment = false;

  for (let index = 0; index < text.length; index += 1) {
    const char = text[index];
    const next = text[index + 1] || "";

    if (inLineComment) {
      if (char === "\n") {
        inLineComment = false;
        output += char;
      }
      continue;
    }

    if (inBlockComment) {
      if (char === "*" && next === "/") {
        inBlockComment = false;
        index += 1;
      }
      continue;
    }

    if (inString) {
      output += char;
      if (escaped) {
        escaped = false;
      } else if (char === "\\") {
        escaped = true;
      } else if (char === '"') {
        inString = false;
      }
      continue;
    }

    if (char === "/" && next === "/") {
      inLineComment = true;
      index += 1;
      continue;
    }

    if (char === "/" && next === "*") {
      inBlockComment = true;
      index += 1;
      continue;
    }

    if (char === '"') {
      inString = true;
    }
    output += char;
  }

  return output.replace(/^\uFEFF/u, "").replace(/,\s*([}\]])/gu, "$1");
}

function parseJsonc(text) {
  return JSON.parse(stripJsonc(text));
}

function sourceHasStatusBarCommand(source, variableName, command) {
  const pattern = new RegExp(
    `${escapeRegExp(variableName)}\\s*=\\s*createStatusBarItem\\(context,\\s*\\{[\\s\\S]*?command:\\s*"${escapeRegExp(command)}"`,
    "u",
  );

  return pattern.test(source);
}

module.exports = {
  api,
  packageJson,
  assert,
  childProcess,
  config,
  duplicates,
  escapeRegExp,
  fs,
  hyphenPlan,
  hyphenSuffixRules,
  os,
  parseJsonc,
  path,
  repeatedWords,
  sourceHasStatusBarCommand,
  textDocument,
  insertionChange,
  capitalizationPlan,
  assertCapPlan,
};
