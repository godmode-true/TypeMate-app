#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const extRoot = path.resolve(__dirname, "../vscode-extension/typemate-vscode");
const pkg = JSON.parse(fs.readFileSync(path.join(extRoot, "package.json"), "utf8"));
const cmds = (pkg.contributes.commands || []).map((c) => c.command);
const pkgCounts = new Map();
for (const command of cmds) {
  pkgCounts.set(command, (pkgCounts.get(command) || 0) + 1);
}
const pkgDups = [...pkgCounts].filter(([, n]) => n > 1);

const src = fs.readFileSync(path.join(extRoot, "lib/extension-commands.js"), "utf8");
const regs = [...src.matchAll(/command:\s*"([^"]+)"/g)].map((m) => m[1]);
const regCounts = new Map();
for (const command of regs) {
  regCounts.set(command, (regCounts.get(command) || 0) + 1);
}
const regDups = [...regCounts].filter(([, n]) => n > 1);

console.log("package.json dups:", pkgDups.length ? pkgDups : "none");
console.log("extension-commands.js dups:", regDups.length ? regDups : "none");
if (pkgDups.length || regDups.length) {
  process.exitCode = 1;
}
