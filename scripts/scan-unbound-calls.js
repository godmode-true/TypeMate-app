#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const libDir = path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib");
const builtins = new Set([
  "require",
  "module",
  "exports",
  "console",
  "process",
  "Buffer",
  "setTimeout",
  "clearTimeout",
  "setInterval",
  "clearInterval",
  "parseInt",
  "parseFloat",
  "isNaN",
  "isFinite",
  "JSON",
  "Math",
  "Date",
  "Object",
  "Array",
  "Map",
  "Set",
  "WeakMap",
  "WeakSet",
  "Promise",
  "Error",
  "TypeError",
  "ReferenceError",
  "SyntaxError",
  "RegExp",
  "String",
  "Number",
  "Boolean",
  "Symbol",
  "BigInt",
  "encodeURIComponent",
  "decodeURIComponent",
  "undefined",
  "NaN",
  "Infinity",
  "arguments",
  "global",
  "globalThis",
  "__dirname",
  "__filename",
  "Uint8Array",
  "Int32Array",
]);

const keywords = new Set([
  "if",
  "for",
  "while",
  "switch",
  "catch",
  "function",
  "return",
  "typeof",
  "new",
  "await",
  "void",
  "throw",
  "with",
  "do",
  "else",
  "try",
  "finally",
  "class",
  "extends",
  "super",
  "yield",
  "import",
  "export",
  "default",
  "from",
  "of",
  "in",
  "case",
  "break",
  "continue",
  "debugger",
  "delete",
  "instanceof",
]);

function stripNoise(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, " ")
    .replace(/\/\/.*$/gm, " ")
    .replace(/`(?:\\.|[^\\`])*`/g, ' "" ')
    .replace(/'(?:\\.|[^\\'])*'/g, ' "" ')
    .replace(/"(?:\\.|[^\\"])*"/g, ' "" ');
}

const issues = [];
for (const file of fs.readdirSync(libDir).filter((name) => name.endsWith(".js"))) {
  const cleaned = stripNoise(fs.readFileSync(path.join(libDir, file), "utf8"));
  const declared = new Set(builtins);
  let match;
  const declRe = /(?:function\s+|class\s+|const\s+|let\s+|var\s+)([A-Za-z_][A-Za-z0-9_]*)/g;
  while ((match = declRe.exec(cleaned))) {
    declared.add(match[1]);
  }
  const destRe = /(?:const|let|var)\s*\{([^}]+)\}/g;
  while ((match = destRe.exec(cleaned))) {
    for (const part of match[1].split(",")) {
      const trimmed = part.trim();
      if (!trimmed) {
        continue;
      }
      const renamed = trimmed.match(/:\s*([A-Za-z_][A-Za-z0-9_]*)$/);
      declared.add(renamed ? renamed[1] : trimmed.split("=")[0].trim());
    }
  }

  const callRe = /(?<![\w.$])([A-Za-z_][A-Za-z0-9_]*)\s*\(/g;
  const seen = new Set();
  while ((match = callRe.exec(cleaned))) {
    const name = match[1];
    if (declared.has(name) || keywords.has(name) || seen.has(name)) {
      continue;
    }
    seen.add(name);
    issues.push(`${file}: ${name}()`);
  }
}

if (!issues.length) {
  console.log("No unbound call sites found");
} else {
  console.log(issues.join("\n"));
  process.exitCode = 1;
}
