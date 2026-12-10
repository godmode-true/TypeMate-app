"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const setupSource = fs.readFileSync(
  path.resolve(__dirname, "../includes/vscode_extension_setup.ahk"),
  "utf8",
);

test("an inactive extension host does not delete another host's activation record", (t) => {
  const appData = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-active-host-"));
  t.after(() => fs.rmSync(appData, { recursive: true, force: true }));
  const env = { APPDATA: appData };
  const { writeExtensionActiveMarker, clearExtensionActiveMarker, getExtensionActiveMarkerPath } =
    require("../vscode-extension/typemate-vscode/lib/typemate-paths");
  writeExtensionActiveMarker("0.1.0", env);
  const markerPath = getExtensionActiveMarkerPath(env);
  const marker = JSON.parse(fs.readFileSync(markerPath, "utf8"));
  fs.writeFileSync(markerPath, JSON.stringify({ ...marker, pid: process.pid + 1 }), "utf8");
  clearExtensionActiveMarker(env);
  assert.equal(JSON.parse(fs.readFileSync(markerPath, "utf8")).pid, process.pid + 1);
  writeExtensionActiveMarker("0.1.1", env);
  clearExtensionActiveMarker(env);
  assert.equal(fs.existsSync(markerPath), false);
});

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
