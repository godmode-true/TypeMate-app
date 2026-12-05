import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const extRoot = path.join(repoRoot, "vscode-extension/typemate-vscode");
const libDir = path.join(extRoot, "lib");
const require = createRequire(import.meta.url);
const { withMockVscode } = require("../tests/mock-vscode.js");

const BUILTINS = new Set([
  "console", "Math", "Date", "JSON", "Object", "Array", "String", "Number", "Boolean", "RegExp", "Error",
  "Map", "Set", "Promise", "parseInt", "parseFloat", "isNaN", "isFinite", "encodeURIComponent",
  "decodeURIComponent", "encodeURI", "decodeURI", "setTimeout", "clearTimeout", "setInterval", "clearInterval",
  "Buffer", "process", "require", "module", "exports", "global", "globalThis", "undefined", "NaN", "Infinity",
  "Symbol", "URL", "Intl", "BigInt", "Proxy", "Reflect", "WeakMap", "WeakSet",
]);

const METHOD_NAMES = new Set([
  "call", "apply", "bind", "toString", "valueOf", "hasOwnProperty", "trim", "trimStart", "trimEnd",
  "slice", "split", "join", "map", "filter", "find", "findIndex", "some", "every", "forEach", "reduce",
  "includes", "startsWith", "endsWith", "replace", "match", "matchAll", "test", "exec", "push", "pop",
  "shift", "sort", "localeCompare", "toLocaleLowerCase", "toLocaleUpperCase", "toLowerCase", "toUpperCase",
  "charCodeAt", "from", "fromEntries", "keys", "values", "entries", "set", "get", "has", "add", "delete",
  "isArray", "isInteger", "now", "floor", "ceil", "round", "max", "min", "abs", "imul", "normalize",
  "readFileSync", "writeFileSync", "readdirSync", "existsSync", "statSync", "mkdirSync", "unlinkSync",
  "basename", "dirname", "join", "resolve", "homedir", "parse", "stringify", "then", "catch", "finally",
  "dispose", "edit", "hide", "show", "warn", "log", "error", "lineAt", "text", "start", "end", "name",
  "title", "id", "handler", "afterApplied", "setApplyingFlag", "formatAdjacentTimecodes", "dominantSpeakerIdForWords",
  "rgba", "createTextEditorDecorationType", "getConfiguration", "setDecorations", "revealRange",
  "Position", "Range", "Selection", "ThemeColor", "InlineCompletionItem", "async", "await", "if", "for",
  "while", "switch", "return", "throw", "new", "typeof", "instanceof", "delete", "void", "in", "of",
  "clearFunction", "reset", "on", "destroy", "finish", "setEncoding", "readFile", "stat", "writeFile",
]);

function listJsFiles(dir) {
  return fs.readdirSync(dir).filter((name) => name.endsWith(".js")).map((name) => path.join(dir, name));
}

function parseRequires(source) {
  const names = new Set();
  const patterns = [
    /(?:const|let|var)\s+\{([^}]+)\}\s*=\s*require\((["'])([^"']+)\2\)/g,
    /(?:const|let|var)\s+(\w+)\s*=\s*require\((["'])([^"']+)\2\)/g,
  ];
  for (const pattern of patterns) {
    let match;
    while ((match = pattern.exec(source)) !== null) {
      if (match[1] && match[1].includes("{")) {
        match[1].split(",").forEach((part) => {
          const trimmed = part.trim();
          if (!trimmed) return;
          const alias = trimmed.split(/\s+as\s+/u);
          names.add((alias[1] || alias[0]).trim());
        });
      } else if (match[1]) {
        names.add(match[1]);
      }
    }
  }
  return names;
}

function parseLocalFunctions(source) {
  const names = new Set();
  const fnRe = /function\s+([A-Za-z_$][\w$]*)\s*\(/g;
  let match;
  while ((match = fnRe.exec(source)) !== null) {
    names.add(match[1]);
  }
  const constFnRe = /(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?\([^)]*\)\s*=>/g;
  while ((match = constFnRe.exec(source)) !== null) {
    names.add(match[1]);
  }
  const exportRe = /module\.exports\s*=\s*\{([\s\S]*?)\};/m;
  const exportMatch = exportRe.exec(source);
  if (exportMatch) {
    exportMatch[1].split(",").map((p) => p.trim()).filter(Boolean).forEach((part) => {
      names.add(part.replace(/\s:.*/u, "").trim());
    });
  }
  return names;
}

function findSuspiciousCalls(filePath) {
  const source = fs.readFileSync(filePath, "utf8");
  const local = parseLocalFunctions(source);
  const imported = parseRequires(source);
  const allowed = new Set([...local, ...imported, ...BUILTINS, ...METHOD_NAMES]);
  const suspicious = new Set();
  const callRe = /\b([A-Z_a-z][\w$]*)\s*\(/g;
  let match;
  while ((match = callRe.exec(source)) !== null) {
    const name = match[1];
    if (!allowed.has(name) && /^[a-z]/u.test(name) && name.length > 2) {
      suspicious.add(name);
    }
  }
  return [...suspicious].sort();
}

function loadModule(modulePath) {
  return withMockVscode(() => {
    delete require.cache[require.resolve(modulePath)];
    return require(modulePath);
  });
}

function exerciseModuleExports(mod, name) {
  const failures = [];
  for (const [key, value] of Object.entries(mod)) {
    if (typeof value !== "function") continue;
    if (!/^create.*DecorationOptions$/u.test(key) && !/^create.*Range$/u.test(key)) continue;
    try {
      if (key === "createProblemDecorationOptions") {
        value([{ start: { line: 0, character: 0 }, end: { line: 0, character: 1 } }]);
      } else if (key === "createTimecodeDecorationOptions" || key === "createSpeakerLabelDecorationOptions") {
        value([{ start: { line: 0, character: 0 }, end: { line: 0, character: 3 } }]);
      } else if (key === "createParagraphPunctuationDecorationOptions") {
        value([]);
      } else if (key === "createRepeatedWordRange" || key === "createProblemRange") {
        value({ start: { line: 0, character: 0 }, end: { line: 0, character: 1 } });
      }
    } catch (error) {
      failures.push(`${name}.${key}: ${error.message}`);
    }
  }
  return failures;
}

console.log("=== Suspicious unresolved function calls (lib/*.js) ===\n");
const staticIssues = [];
for (const filePath of listJsFiles(libDir).sort()) {
  const suspicious = findSuspiciousCalls(filePath);
  if (suspicious.length) {
    staticIssues.push({ file: path.relative(repoRoot, filePath), suspicious });
    console.log(`${path.relative(repoRoot, filePath)}: ${suspicious.join(", ")}`);
  }
}
if (!staticIssues.length) console.log("None found.");

console.log("\n=== Module load + decoration helper smoke test ===\n");
const loadFailures = [];
const exerciseFailures = [];
for (const filePath of listJsFiles(libDir).sort()) {
  const rel = path.relative(repoRoot, filePath);
  try {
    const mod = loadModule(filePath);
    const fails = exerciseModuleExports(mod, rel);
    if (fails.length) {
      exerciseFailures.push(...fails.map((f) => `${rel}: ${f}`));
      console.log(`WARN ${rel}: ${fails.join("; ")}`);
    } else {
      console.log(`OK   ${rel}`);
    }
  } catch (error) {
    loadFailures.push(`${rel}: ${error.message}`);
    console.log(`FAIL ${rel}: ${error.message}`);
  }
}

console.log("\n=== extension.js load ===\n");
let extensionMod;
try {
  extensionMod = loadModule(path.join(extRoot, "extension.js"));
  console.log("OK   extension.js");
} catch (error) {
  loadFailures.push(`extension.js: ${error.message}`);
  console.log(`FAIL extension.js: ${error.message}`);
}

console.log("\n=== Configure wiring checks ===\n");
const wiringIssues = [];
if (extensionMod) {
  const privateApi = extensionMod._private;
  const requiredDecorations = ["getDocumentProblems"];
  privateApi.configureDocumentDecorations({
    clearScheduledTimer: () => null,
    getDocumentProblems: () => [],
    onDecorationsUpdated: () => {},
  });
  const doc = {
    lineCount: 3,
    isClosed: false,
    uri: { toString: () => "file:///audit.txt" },
    version: 1,
    lineAt: (line) => ({ text: ["Карлыгаш: да.", "Нурсулу: нет.", "Интервьюер: ок."][line] || "" }),
  };
  try {
    privateApi.configureDocumentDecorations({
      clearScheduledTimer: () => null,
      getDocumentProblems: () => [
        {
          kind: "repeatedWord",
          start: { line: 0, character: 10 },
          end: { line: 0, character: 12 },
        },
      ],
      onDecorationsUpdated: () => {},
    });
    const opts = privateApi.createProblemDecorationOptions([
      { start: { line: 0, character: 10 }, end: { line: 0, character: 12 } },
    ]);
    if (!opts[0]?.range?.start) {
      wiringIssues.push("createProblemDecorationOptions returned invalid range");
    }
  } catch (error) {
    wiringIssues.push(`createProblemDecorationOptions: ${error.message}`);
  }
  try {
    const problems = privateApi.collectDocumentProblems(doc, privateApi.createDocumentProblemOptions({ get: (_k, fb) => fb }));
    if (!Array.isArray(problems)) {
      wiringIssues.push("collectDocumentProblems did not return array");
    }
  } catch (error) {
    wiringIssues.push(`collectDocumentProblems: ${error.message}`);
  }
}
if (wiringIssues.length) {
  wiringIssues.forEach((issue) => console.log(`FAIL ${issue}`));
} else {
  console.log("OK   decoration/problem pipeline smoke checks");
}

console.log("\n=== Summary ===");
console.log(`Static suspicious calls: ${staticIssues.length}`);
console.log(`Load failures: ${loadFailures.length}`);
console.log(`Exercise failures: ${exerciseFailures.length}`);
console.log(`Wiring failures: ${wiringIssues.length}`);

process.exit(loadFailures.length || exerciseFailures.length || wiringIssues.length ? 1 : 0);
