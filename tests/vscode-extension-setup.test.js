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

test("overlapping focus and save actions never apply offsets from an earlier transcript", async (t) => {
  const vscode = require("./mock-vscode").createMockVscode();
  const Module = require("node:module");
  const originalLoad = Module._load;
  const loader = t.mock.method(Module, "_load", function (request, ...args) {
    return request === "vscode" ? vscode : originalLoad.call(this, request, ...args);
  });
  const { registerProfileSaveActions } = require("../vscode-extension/typemate-vscode/lib/transcriber-editor-profile");
  loader.mock.restore();
  let text = "привет  мир..";
  const document = { version: 1, getText: () => text, positionAt: (offset) => new vscode.Position(0, offset) };
  const commands = new Map();
  const providers = new Map();
  vscode.commands.registerCommand = (id, run) => commands.set(id, run);
  vscode.languages.registerCodeActionsProvider = ({ language }, provider) => providers.set(language, provider);
  vscode.CodeActionKind = { Source: { append: (kind) => ({ value: "source." + kind }) } };
  vscode.CodeAction = class { constructor(title) { this.title = title; } };
  vscode.TextEdit = { replace: (range, newText) => ({ range, newText }) };
  const { findInCurrentFile } = require("../resources/vscode/transcriber-profile.json").settings;
  vscode.workspace.getConfiguration = () => ({ get: (key) => findInCurrentFile[key] });
  vscode.workspace.textDocuments = [document];
  vscode.window.visibleTextEditors = [{
    document,
    async edit(build) {
      const changes = [];
      build({ replace: (range, value) => changes.push({ range, value }) });
      await Promise.resolve();
      for (const { range, value } of changes.reverse()) {
        text = text.slice(0, range.start.character) + value + text.slice(range.end.character);
      }
      document.version++;
      return true;
    },
  }];
  registerProfileSaveActions({ subscriptions: [] }, {
    rememberSaveNormalization() {},
    createSaveLineNormalizer: () => undefined,
  });
  const request = () => providers.get("plaintext").provideCodeActions(document, null,
    { only: { value: "source.typemateTextNormalize" } }, { isCancellationRequested: false })[0];
  const run = ({ command }) => commands.get(command.command)(...command.arguments);
  const focus = request();
  text += ".";
  document.version++;
  const save = request();
  await run(focus);
  assert.equal(text, "привет  мир...");
  await Promise.all([run(save), run(request())]);
  assert.equal(text, "Привет мир…");
});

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

  const packageVersions = ["typemate.typemate-vscode@1.2.3", "beardedbear.beardedtheme@1.0.0", "taptic.live-word-count@1.0.0"];
  for (const entry of packageVersions) {
    const packageDirectory = path.join(extensions, entry.replace("@", "-"));
    fs.mkdirSync(packageDirectory, { recursive: true });
    fs.writeFileSync(path.join(packageDirectory, "package.json"), "{}");
  }
  const extension = path.join(extensions, "typemate.typemate-vscode-1.2.3");
  for (const name of ["extension.js", "lib/document-decorations.js", "media/problem-review.js", "dictionaries/ru_RU.bin", "tenge.woff"]) {
    const file = path.join(extension, name);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, "fixture");
  }
  const codeCli = path.join(root, "code.cmd");
  fs.writeFileSync(codeCli, '@echo off\r\necho %* >> "%~dp0calls.txt"\r\n' + packageVersions.map((entry) => `echo ${entry}\r\n`).join(""));
  const vsix = path.join(root, "typemate.vsix");
  fs.writeFileSync(vsix, "");
  const repair = () => spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File",
    path.resolve(__dirname, "../scripts/setup-transcriber-profile.ps1"),
    "-CodeCli", codeCli, "-VsixPath", vsix, "-ProfilePath",
    path.resolve(__dirname, "../resources/vscode/transcriber-profile.json"),
    "-UserDataDir", userData, "-ExtensionsDir", extensions, "-ManagedRepair", "-ExtensionVersion", "1.2.3",
  ], { encoding: "utf8", timeout: 30_000, windowsHide: true });
  const result = repair();
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
  assert.equal(fs.readFileSync(globalSettings, "utf8"), globalPreferences);
  assert.equal(fs.readFileSync(profileSettings, "utf8"), profilePreferences);
  const preferences = (legacy) => [
    "{",
    '  // "inlineChat.lineNaturalLanguageHint": false,',
    ...(legacy ? ['  "editor.inlineSuggest.edits.enabled": false,'] : []),
    '  "[markdown]": { "editor.inlineSuggest.edits.enabled": false },',
    '  "typemate.sageBatchSize": 6' + (legacy ? "," : ""),
    ...(legacy ? ['  "inlineChat.lineNaturalLanguageHint": false'] : []),
    "}",
  ].join("\r\n");
  fs.writeFileSync(profileSettings, preferences(true));
  const upgrade = repair();
  assert.equal(upgrade.status, 0, upgrade.stderr || upgrade.stdout);
  assert.equal(fs.readFileSync(profileSettings, "utf8"), preferences(false));
  assert.doesNotMatch(fs.readFileSync(path.join(root, "calls.txt"), "utf8"), /--(?:un)?install-extension/u);

  // The CLI can return success while the registered folder is still incomplete.
  fs.unlinkSync(path.join(extension, "media/problem-review.js"));
  const broken = repair();
  assert.ifError(broken.error);
  assert.equal(broken.status, 1);
  assert.match(fs.readFileSync(path.join(root, "calls.txt"), "utf8"), /--install-extension .*typemate\.vsix/u);
  assert.equal(fs.readFileSync(profileSettings, "utf8"), preferences(false));
});

test("a fresh Transcriber profile gets defaults even if VS Code initialized its files first", {
  skip: process.platform !== "win32",
}, (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-new-profile-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 }));
  const profile = path.join(root, "User", "profiles", "created");
  const extensions = path.join(root, "extensions", "typemate.typemate-vscode-1.2.3");
  fs.mkdirSync(extensions, { recursive: true });
  fs.writeFileSync(path.join(extensions, "package.json"), "{}");
  fs.writeFileSync(path.join(root, "code.cmd"), "@echo off\r\necho typemate.typemate-vscode@1.2.3\r\n");
  const { settings } = require("../resources/vscode/transcriber-profile.json");
  const template = {
    name: "Transcriber", extensions: [],
    settings,
    keybindings: [{ key: "alt+down", command: "my.command" }],
  };
  fs.writeFileSync(path.join(root, "profile.json"), JSON.stringify(template));
  const simulate = path.join(root, "create.ps1");
  fs.writeFileSync(simulate, String.raw`param([string]$Setup)
function Start-Process {
    param($FilePath, $ArgumentList, $WindowStyle)
    $dir = "$PSScriptRoot\User\profiles\created"
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    [IO.Directory]::CreateDirectory("$PSScriptRoot\User\globalStorage") | Out-Null
    [IO.File]::WriteAllText("$PSScriptRoot\User\globalStorage\storage.json", '{"userDataProfiles":[{"name":"Transcriber","location":"created"}]}')
    [IO.File]::WriteAllText("$dir\settings.json", '{"editor.fontSize":24,"editor.suggest.showWords":false}')
    [IO.File]::WriteAllText("$dir\keybindings.json", '[]')
}
& $Setup -UserDataDir $PSScriptRoot -ExtensionsDir "$PSScriptRoot\extensions" -CodeCli "$PSScriptRoot\code.cmd" -VsixPath "$PSScriptRoot\test.vsix" -ProfilePath "$PSScriptRoot\profile.json" -ManagedRepair
`);
  const result = spawnSync("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
    "-File", simulate, path.resolve(__dirname, "../scripts/setup-transcriber-profile.ps1")],
  { encoding: "utf8", timeout: 15_000, windowsHide: true });
  assert.equal(result.status, 0, result.stderr || result.stdout);
  const installed = JSON.parse(fs.readFileSync(path.join(profile, "settings.json"), "utf8"));
  const padding = installed["editor.padding.top"];
  assert.ok(padding >= 16 && padding <= 1000);
  assert.deepEqual(installed, {
    ...template.settings, "editor.fontSize": 24, "editor.suggest.showWords": false, "editor.padding.top": padding,
  });
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(profile, "keybindings.json"), "utf8")), template.keybindings);
});
