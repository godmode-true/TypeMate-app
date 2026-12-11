"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const { spawnSync } = require("node:child_process");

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

test("a managed extension update preserves existing VS Code profile preferences", {
  skip: process.platform !== "win32",
}, (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-profile-update-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 }));
  const userData = path.join(root, "Code");
  const profile = path.join(userData, "User", "profiles", "existing");
  const storage = path.join(userData, "User", "globalStorage");
  const extensions = path.join(root, "extensions");
  fs.mkdirSync(profile, { recursive: true });
  fs.mkdirSync(storage, { recursive: true });
  fs.writeFileSync(path.join(storage, "storage.json"), JSON.stringify({
    userDataProfiles: [{ name: "Transcriber", location: "existing" }],
  }));
  const globalSettings = path.join(userData, "User", "settings.json");
  const profileSettings = path.join(profile, "settings.json");
  const globalPreferences = '{"window.newWindowProfile":"Default","files.autoSave":"afterDelay"}';
  const profilePreferences = '{"editor.padding.top":700,"workbench.colorTheme":"Bearded Theme Black & Gold"}';
  fs.writeFileSync(globalSettings, globalPreferences);
  fs.writeFileSync(profileSettings, profilePreferences);
  fs.writeFileSync(path.join(profile, "keybindings.json"), "[]");

  const packageVersions = ["typemate.typemate-vscode@1.2.3", "beardedbear.beardedtheme@1.0.0"];
  for (const entry of packageVersions) {
    const packageDirectory = path.join(extensions, entry.replace("@", "-"));
    fs.mkdirSync(packageDirectory, { recursive: true });
    fs.writeFileSync(path.join(packageDirectory, "package.json"), "{}");
  }
  const codeCli = path.join(root, "code.cmd");
  fs.writeFileSync(codeCli, "@echo off\r\n" + packageVersions.map((entry) => `echo ${entry}\r\n`).join(""));
  const vsix = path.join(root, "typemate.vsix");
  fs.writeFileSync(vsix, "");
  const result = spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File",
    path.resolve(__dirname, "../scripts/setup-transcriber-profile.ps1"),
    "-CodeCli", codeCli, "-VsixPath", vsix, "-ProfilePath",
    path.resolve(__dirname, "../resources/vscode/transcriber-profile.json"),
    "-UserDataDir", userData, "-ExtensionsDir", extensions, "-ManagedRepair", "-ExtensionVersion", "1.2.3",
  ], { encoding: "utf8", timeout: 30_000, windowsHide: true });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
  assert.equal(fs.readFileSync(globalSettings, "utf8"), globalPreferences);
  assert.equal(fs.readFileSync(profileSettings, "utf8"), profilePreferences);
});
