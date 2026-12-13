const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("node:child_process");

function read(relativePath) {
  return fs.readFileSync(path.resolve(__dirname, "..", relativePath), "utf8");
}

test("the installed editor reads hyphen rules from the active managed runtime", (t) => {
  const { getTypeMateRuntimeDir } = require("../vscode-extension/typemate-vscode/lib/typemate-paths");
  const { configureHyphenResources, readHyphenEngine } = require("../vscode-extension/typemate-vscode/lib/hyphen-resources");
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-managed-runtime-"));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const root = path.join(temporary, "TypeMate", "Runtime");
  const release = path.join(root, "releases", "1.2.3");
  fs.mkdirSync(release, { recursive: true });
  const marker = path.join(root, "current-release.txt");
  const env = { LOCALAPPDATA: temporary };
  assert.equal(getTypeMateRuntimeDir(env), root);

  fs.writeFileSync(marker, "1.2.3\n");
  fs.writeFileSync(path.join(release, "hyphen_instant_words.tsv"), "чтото\tчто-то\n");
  configureHyphenResources({
    getRuntimeDir: () => getTypeMateRuntimeDir(env),
    getBundledResourcePath: (name) => path.join(temporary, name),
  });
  assert.equal(readHyphenEngine().instantWords.чтото, "что-то");

  for (const selection of ["shared", "1.2.4", "..\\..\\unrelated"]) {
    fs.writeFileSync(marker, selection);
    assert.equal(getTypeMateRuntimeDir(env), root);
  }
});

test("compiled AppAssets FileInstall ships the full Sage runtime script set", () => {
  const source = read("includes/app_assets.ahk");
  for (const fileName of [
    "sage-correction-server.py",
    "sage_correction_lib.py",
    "sage-correction-client.py",
    "sage-correction-cli.py",
    "sage-download-model.py",
    "russian_morph_lib.py",
    "russian-morph-cli.py",
    "install-sage-deps.ps1",
  ]) {
    const escaped = fileName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    assert.match(source, new RegExp(`InstallLiteralAsset\\("scripts\\\\${escaped}"`, "u"));
    assert.match(source, new RegExp(`FileInstall "scripts\\\\${escaped}"`, "u"));
  }

  assert.match(source, /resources\\win11-context-menu\\TypeMateContextMenu\.dll/u);
  assert.match(source, /resources\\win11-context-menu\\TypeMate\.ContextMenu\.msix/u);
  assert.match(source, /scripts\\register-win11-context-menu\.ps1/u);
});

test("Sage runtime script discovery does not depend only on repo dist sibling paths", () => {
  const source = read("includes/sage_setup.ahk");
  assert.match(source, /static FindRuntimeScriptSource\(fileName\)/u);
  assert.match(source, /AppPaths\.RuntimeFile\("scripts\\" fileName\)/u);
  assert.match(source, /static EnsureInstallerScriptBom\(scriptPath\)/u);
  assert.match(source, /AppPaths\.RussianWordFormsPath\(\)/u);
  assert.match(source, /A_ScriptDir "\\scripts\\" fileName/u);
});

test("HiddenProcess RunWait supports installer timeouts", () => {
  const source = read("includes/hidden_process.ahk");
  assert.match(source, /static RunWait\(command, workingDir := "", timeoutMs := 0\)/u);
  assert.match(source, /waitResult != 258/u);
  assert.match(source, /WaitForSingleObject[\s\S]*?"UInt", 50/u);
  assert.match(source, /Sleep\(10\)/u);
  assert.match(source, /TerminateProcess/u);

  const vlc = read("includes/vlc_setup.ahk");
  assert.match(vlc, /HiddenProcess\.RunWait\([\s\S]*?\/S[\s\S]*?900000\)/u);

  const webview = read("includes/webview2_runtime.ahk");
  assert.match(webview, /HiddenProcess\.RunWait\([\s\S]*?\/silent \/install[\s\S]*?900000\)/u);
  assert.match(webview, /Для рабочей панели TypeMate нужен Microsoft Edge WebView2 Runtime/u);
});

test("background workers have no visible console and preserve PowerShell output and exit code", {
  skip: process.platform !== "win32",
}, t => {
  const ahk = path.join(process.env.ProgramFiles, "AutoHotkey/v2/AutoHotkey64.exe");
  if (!fs.existsSync(ahk)) return t.skip("AutoHotkey v2 unavailable");
  const parent = fs.realpathSync(os.tmpdir());
  const dir = fs.mkdtempSync(path.join(parent, "TypeMate background "));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(dir)), parent);
    fs.rmSync(dir, { recursive: true, force: true, maxRetries: 10 });
  });
  fs.writeFileSync(path.join(dir, "worker.ps1"), String.raw`
$ErrorActionPreference = "Stop"
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WindowState {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr handle);
}
'@
if ([WindowState]::IsWindowVisible([WindowState]::GetConsoleWindow())) { exit 12 }
[Console]::WriteLine("worker-ready")
exit 17
`);
  const harness = path.join(dir, "hidden.ahk");
  fs.writeFileSync(harness, String.raw`
#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, StdOut
#Include @HIDDEN@
try {
    command := '"' A_WinDir '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File worker.ps1'
    ExitApp(HiddenProcess.RunWithOutputWait(command, A_ScriptDir, A_ScriptDir "\out", A_ScriptDir "\err", 15000))
} catch as err {
    FileAppend(err.Message " " err.Stack, "**")
    ExitApp(1)
}
`.replace("@HIDDEN@", path.resolve(__dirname, "../includes/hidden_process.ahk")));
  const result = spawnSync(ahk, ["/ErrorStdOut=UTF-8", harness], {
    cwd: dir, windowsHide: true, encoding: "utf8", timeout: 20000,
  });
  assert.ifError(result.error);
  assert.equal(result.status, 17, result.stderr || result.stdout || fs.readFileSync(path.join(dir, "err"), "utf8"));
  assert.equal(fs.readFileSync(path.join(dir, "out"), "utf8").trim(), "worker-ready");
});

test("startup keeps autostart enabled by default and repairs registry paths", () => {
  const startup = read("includes/startup_settings.ahk");
  assert.match(startup, /static enabled := true/u);
  assert.match(startup, /if \(value = "__missing__"\) \{\s*\r?\n\s*this\.enabled := true/u);

  const launch = read("includes/app_launch.ahk");
  assert.match(launch, /StartupSettings\.Apply/u);
  assert.match(launch, /ShellContextMenu\.Init/u);
  const shell = read("includes/shell_context_menu.ahk");
  assert.match(shell, /SetTimer\(ObjBindMethod\(this, "ApplyWin11ContextMenu", offerPublisherTrust\), -\d+\)/u);
  assert.match(launch, /NotifyFirstRunReadiness/u);
});

test("delete-job signals reject expired files and accept extension three-part tokens", () => {
  const launch = read("includes/app_launch.ahk");
  assert.match(launch, /SignalFileIsExpired\(signalPath/u);
  assert.match(launch, /Legacy extension tokens used Date\.now\(\)\.pid/u);

  const jobActions = read("vscode-extension/typemate-vscode/lib/typemate-job-actions.js");
  assert.match(jobActions, /\$\{Date\.now\(\)\}\.\$\{Date\.now\(\)\}\.\$\{process\.pid\}/u);
});

test("dependency panel includes WebView2 and AppUtil quotes Win32-style", () => {
  const panels = read("includes/dashboard_panels.ahk");
  assert.match(panels, /statuses\["webview2"\] := DashboardPanels\.WebView2DependencyStatus\(\)/u);
  assert.match(panels, /installWebView2/u);

  const bridge = read("includes/dashboard_bridge.ahk");
  assert.match(bridge, /static InstallWebView2Dependency\(\)/u);
  assert.match(bridge, /"installWebView2"/u);

  const util = read("includes/app_util.ahk");
  const quoteArg = util.match(/static QuoteArg\(value\) \{[\s\S]*?\n    \}/u);
  assert.ok(quoteArg, "QuoteArg method missing");
  assert.match(quoteArg[0], /SubStr\(value, 1, 1\) = '"'/u);
  assert.match(quoteArg[0], /StrReplace\(value, '"', '""'\)/u);
});

test("release kit packaging script and install guide exist", () => {
  const pack = read("scripts/pack-release.ps1");
  assert.match(pack, /TypeMate-win64\.zip/u);
  assert.match(pack, /INSTALL\.txt/u);
  const pinnedVlc = read("includes/vlc_setup.ahk").match(/static requiredVersion := "([^"]+)"/u);
  const installer = read("scripts/install-release.ps1");
  assert.ok(pinnedVlc && installer.includes("vlc-" + pinnedVlc[1] + "-win64.zip"));
  const pinnedVibe = read("includes/vibe_setup.ahk").match(/static installerVersion := "([^"]+)"/u);
  assert.ok(pinnedVibe && installer.includes("vibe_" + pinnedVibe[1] + "_x64-setup.exe"));

  const install = read("docs/INSTALL.txt");
  assert.match(install, /Windows 10 или Windows 11/u);
  assert.match(install, /TypeMate\.exe/u);
  assert.match(install, /%APPDATA%\\TypeMate/u);

  const profile = JSON.parse(read("resources/vscode/transcriber-profile.json"));
  assert.ok(profile.extensions.every((extension) =>
    !/^(alexandretoubiana\.vscode-world-clock|taptic\.live-word-count)(?:@|$)/iu.test(extension)));
  assert.equal(profile.settings["workbench.notifications.position"], "top-right");
  assert.equal(profile.settings["workbench.notifications.showInTitleBar"], false);
  assert.ok(!profile.typingGuards.blocked.includes("alt+up"));
  assert.ok(!profile.typingGuards.blocked.includes("alt+down"));
  assert.ok(profile.typingGuards.blocked.includes("shift+alt+up"));
});

test("profile setup uses the VS Code exit code when Windows PowerShell receives native stderr", {
  skip: process.platform !== "win32",
}, () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "TypeMate profile test "));
  try {
    const data = path.join(root, "Code data");
    const storage = path.join(data, "User", "globalStorage");
    fs.mkdirSync(storage, { recursive: true });
    fs.writeFileSync(path.join(storage, "storage.json"), JSON.stringify({
      userDataProfiles: [{ name: "Transcriber", location: "Transcriber" }],
    }));
    const extensions = path.join(root, "Code extensions");
    const extension = path.join(extensions, "typemate.typemate-vscode-1.0.0");
    fs.mkdirSync(extension, { recursive: true });
    fs.writeFileSync(path.join(extension, "package.json"), "{}");
    const profile = path.join(root, "profile.json");
    fs.writeFileSync(profile, JSON.stringify({
      name: "Transcriber", settings: {}, keybindings: [], extensions: [],
      typingGuards: { blocked: ["alt+up", "alt+down"], requiresSelection: ["ctrl+x"] },
    }));
    const editorSettings = path.join(data, "User", "settings.json");
    fs.writeFileSync(editorSettings, `{
  // "window.newWindowProfile": "Example"
  "window.newWindowProfile": "Default",
  "window.newWindowDimensions": "default",
  "[markdown]": { "editor.wordWrap": "off" }
}`);
    const profileDir = path.join(data, "User", "profiles", "Transcriber");
    const bindingsPath = path.join(profileDir, "keybindings.json");
    const userBindings = '[\n  // My personal shortcut\n  { "key": "alt+up", "command": "my.command" }\n]\n';
    fs.mkdirSync(profileDir, { recursive: true });
    const transcriptSettings = path.join(profileDir, "settings.json");
    fs.writeFileSync(transcriptSettings, JSON.stringify({
      "editor.padding.top": 700,
      "editor.padding.bottom": 48,
      "[markdown]": { "editor.padding.top": 700 },
    }));
    fs.writeFileSync(bindingsPath, userBindings);
    const cli = path.join(root, "code.cmd");
    const cliLog = path.join(root, "code-arguments.log");
    fs.writeFileSync(cli, [
      "@echo off",
      "echo VS Code native warning 1>&2",
      '>>"%TYPEMATE_TEST_PROFILE_CLI_LOG%" echo %*',
      "if defined TYPEMATE_TEST_PROFILE_CLI_FAILURE exit /b 9",
      "echo typemate.typemate-vscode@1.0.0",
      "echo alexandretoubiana.vscode-world-clock@1.1.0",
      "echo taptic.live-word-count@1.2.0",
      "exit /b 0",
      "",
    ].join("\r\n"));
    const args = ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
      path.join(__dirname, "../scripts/setup-transcriber-profile.ps1"), "-CodeCli", cli,
      "-VsixPath", path.join(root, "TypeMate.vsix"), "-ProfilePath", profile,
      "-UserDataDir", data, "-ExtensionsDir", extensions];
    const env = { ...process.env, TYPEMATE_TEST_PROFILE_CLI_FAILURE: "", TYPEMATE_TEST_PROFILE_CLI_LOG: cliLog };
    const success = spawnSync("powershell.exe", args, { env, encoding: "utf8", windowsHide: true });
    assert.equal(success.status, 0, success.stderr);
    const appSettings = fs.readFileSync(editorSettings, "utf8");
    assert.match(appSettings, /\/\/ "window.newWindowProfile": "Example"/u);
    assert.deepEqual(JSON.parse(appSettings.replace(/^\s*\/\/.*$/gmu, "")), {
      "window.newWindowProfile": "Transcriber",
      "window.newWindowDimensions": "default",
      "[markdown]": { "editor.wordWrap": "off" },
    });
    const editor = JSON.parse(fs.readFileSync(transcriptSettings, "utf8"));
    assert.notEqual(editor["editor.padding.top"], 700);
    assert.equal(editor["editor.padding.bottom"], 48);
    assert.deepEqual(editor["[markdown]"], { "editor.padding.top": 700 });
    const bindings = fs.readFileSync(bindingsPath, "utf8");
    const updated = JSON.parse(bindings.replace(/^\s*\/\/.*$/gmu, ""));
    assert.deepEqual(updated.map((entry) => entry.key), ["alt+up", "alt+down", "ctrl+x", "alt+up"]);
    assert.match(updated[0].when, /editorTextFocus && editorLangId == plaintext/u);
    assert.match(updated[2].when, /!editorHasSelection/u);
    assert.ok(bindings.endsWith(userBindings.slice(1)));
    const removals = fs.readFileSync(cliLog, "utf8").split(/\r?\n/u)
      .filter((line) => line.includes("--uninstall-extension"));
    assert.deepEqual(removals.map((line) => line.split(" --uninstall-extension ")[1]), [
      "alexandretoubiana.vscode-world-clock",
      "taptic.live-word-count",
    ]);
    assert.ok(removals.every((line) => line.includes("--profile Transcriber")));
    const again = spawnSync("powershell.exe", args, { env, encoding: "utf8", windowsHide: true });
    assert.equal(again.status, 0, again.stderr);
    assert.equal(fs.readFileSync(bindingsPath, "utf8"), bindings);

    const upgradeProfile = JSON.parse(read("resources/vscode/transcriber-profile.json"));
    fs.writeFileSync(profile, JSON.stringify({
      name: "Transcriber", settings: {}, keybindings: [], extensions: [],
      typingGuards: upgradeProfile.typingGuards,
    }));
    const upgrade = spawnSync("powershell.exe", args, { env, encoding: "utf8", windowsHide: true });
    assert.equal(upgrade.status, 0, upgrade.stderr);
    const migrated = fs.readFileSync(bindingsPath, "utf8");
    assert.ok(migrated.endsWith(userBindings.slice(1)));
    const migratedRules = JSON.parse(migrated.replace(/^\s*\/\/.*$/gmu, ""));
    assert.deepEqual(migratedRules.filter((rule) => /^(alt\+(up|down))$/u.test(rule.key)), [
      { key: "alt+up", command: "my.command" },
    ]);
    assert.ok(migratedRules.some((rule) => rule.key === "ctrl+shift+k" && rule.command === ""));

    env.TYPEMATE_TEST_PROFILE_CLI_FAILURE = "1";
    const failure = spawnSync("powershell.exe", args, { env, encoding: "utf8", windowsHide: true });
    assert.equal(failure.status, 1);
    assert.match(failure.stderr, /VS Code native warning/u);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("VLC installer lookup prefers kit-local installers folder", () => {
  const source = read("includes/vlc_setup.ahk");
  assert.match(source, /A_ScriptDir "\\installers\\" name/u);
  assert.match(source, /candidates\.InsertAt\(1, envInstallerPath\)/u);
});
