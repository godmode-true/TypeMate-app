"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");

const setupSource = fs.readFileSync(
  path.resolve(__dirname, "../includes/vscode_extension_setup.ahk"),
  "utf8",
);

test("VS Code extension health checks do not force-reinstall an unchanged profile", () => {
  assert.doesNotMatch(
    setupSource,
    /InstallIntoProfilesIfNeeded\(editor\.path\s*,\s*true\)/u,
  );
  assert.match(
    setupSource,
    /if \(lastFingerprint = fingerprint\)\s*\r?\n\s*return false/u,
  );
});

test("a profile install cannot leave stale VSIX files over the source install", () => {
  const restoreCalls = setupSource.match(
    /this\.RestoreSourceInstallAfterProfileUpdate\(sourceDir, installTargets, profilesChanged\)/gu,
  );

  assert.equal(restoreCalls && restoreCalls.length, 2);
  assert.match(
    setupSource,
    /static RestoreSourceInstallAfterProfileUpdate\(sourceDir, installTargets, profilesChanged\)[\s\S]*?if !profilesChanged \|\| sourceDir = ""[\s\S]*?this\.InstallFromSource\(sourceDir, targetDir\)[\s\S]*?ExtensionInstallLooksComplete\(targetDir\)/u,
  );
});
