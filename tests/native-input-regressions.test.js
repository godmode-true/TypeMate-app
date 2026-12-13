const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const test = require("node:test");
const { withMockVscode } = require("./mock-vscode");

const root = path.resolve(__dirname, "..");
const lib = "../vscode-extension/typemate-vscode/lib/";
const autoHotkey = path.join(process.env.ProgramFiles || "C:/Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");

test("the Windows sender preserves rapid requests and still speaks to a legacy extension", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-requests-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "requests.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "app_util.ahk"),
    "#Include " + path.join(root, "includes", "vscode_ipc.ahk"),
    'class AppPaths {',
    '    static PersistentUserDataDir() => A_ScriptDir',
    '}',
    'if !VscodeIpc.RequestTimecodeInsert("(00:54:48)", &legacy)',
    '    ExitApp(1)',
    'FileAppend(\'{"pid":\' A_Args[1] \',"requestQueue":true}\', A_ScriptDir "\\vscode-extension-active.json", "UTF-8-RAW")',
    'if !VscodeIpc.RequestTimecodeInsert("(00:54:49)", &first) || !VscodeIpc.RequestTimecodeInsert("(00:54:50)", &second)',
    '    ExitApp(2)',
    'if !VscodeIpc.RequestQuickFix(" ") || !VscodeIpc.RequestEditorCommand("typemate.rearmInlineCompletion")',
    '    ExitApp(3)',
    'ExitApp(0)',
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", script, String(process.pid)], { cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000 });
  assert.equal(run.status, 0, run.stdout + run.stderr);
  const { takeNextRequest } = require(lib + "request-mailbox");
  const mailbox = path.join(dir, "vscode-timecode-insert.txt");
  const foreign = path.join(mailbox + ".queue", String(Date.now()) + "-0000000000-0000000000-" + (process.pid + 1) + ".request");
  fs.writeFileSync(foreign, "2|00:00:00");
  const take = () => takeNextRequest(mailbox, (file) => fs.readFileSync(file, "utf8").split("|")[1]);
  assert.deepEqual([take(), take(), take(), take()], ["00:54:48", "00:54:49", "00:54:50", null]);
  assert.equal(fs.existsSync(foreign), true);
  for (const [mailboxName, field, value] of [
    ["vscode-quick-fix-request.json", "action", "openMenu"],
    ["vscode-editor-command-request.json", "command", "typemate.rearmInlineCompletion"],
  ]) {
    const queuePath = path.join(dir, mailboxName);
    const readJson = (file) => JSON.parse(fs.readFileSync(file, "utf8").replace(/^\uFEFF/u, ""));
    const request = takeNextRequest(queuePath, readJson);
    assert.equal(request.version, 1);
    assert.equal(request[field], value);
    assert.equal(Number(request.id.slice(0, 13)), request.requestedAt);
    assert.equal(takeNextRequest(queuePath, readJson), null);
  }
});

test("VLC launch uses native Windows paths for the recording and its explicit subtitles", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-vlc-launch-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const media = path.join(dir, "Запись №3 # проверка %.mp4");
  const subtitle = path.join(dir, "Запись №3 # проверка %.srt");
  const script = path.join(dir, "capture-launch.ahk");
  fs.writeFileSync(media, "media fixture");
  fs.writeFileSync(subtitle, "subtitle fixture");
  const controller = fs.readFileSync(path.join(root, "includes/app_controller.ahk"), "utf8");
  const start = controller.indexOf("    static LaunchVlcMedia(");
  const end = controller.indexOf("    static VlcSubtitlePathForMedia(", start);
  assert.ok(start >= 0 && end > start);
  const launch = controller.slice(start, end).replace("        Run(command)", '        FileAppend(command, "*", "UTF-8")');
  assert.ok(launch.includes("FileAppend"));
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#Warn VarUnset, Off",
    "class VlcController {",
    "    static FormatNumber(value) => String(value)",
    "}",
    "class VlcSetup {",
    "    static FindInstallation() => { found: true, path: A_AhkPath }",
    "    static ApplyConfig() => true",
    "}",
    "class PlaybackFixture {",
    "    static SuppressPlaybackChoiceForPath(*) => true",
    "    static ShouldRestoreVlcPlaybackSecond(*) => false",
    launch,
    "}",
    "ExitApp(!PlaybackFixture.LaunchVlcMedia(A_Args[1], -1, A_Args[2], true))",
  ].join("\r\n"), "utf8");
  const mixedPath = (file) => file.replace("\\", "/");
  const result = spawnSync(autoHotkey, ["/ErrorStdOut", script, mixedPath(media), mixedPath(subtitle)], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000,
  });
  assert.equal(result.status, 0, result.stdout + result.stderr);
  assert.ok(result.stdout.includes('"' + media + '" :no-sub-autodetect-file'), result.stdout);
  assert.ok(result.stdout.includes('--sub-file="' + subtitle + '"'), result.stdout);
  assert.ok(result.stdout.includes('":sub-file=' + subtitle + '" :start-paused'), result.stdout);
});


test("one update approval waits for component installers and resumes if work delays the restart", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const parent = fs.realpathSync(os.tmpdir());
  const dir = fs.mkdtempSync(path.join(parent, "typemate-update-wait-"));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(dir)), parent);
    fs.rmSync(dir, { recursive: true, force: true });
  });
  const script = path.join(dir, "update-wait.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "app_update.ahk"),
    "class JobManager {",
    "    static mediaPreparationPid := 0",
    "    static transcriptionPid := 0",
    '    static polishRunningJobId := ""',
    "    static RunningJob() => false",
    "    static PublishState() => true",
    "}",
    "class MediaActions {",
    "    static IsActive() => false",
    "}",
    "class VibeSetup {",
    "    static installPid := 0",
    "    static modelDownloadPid := 0",
    "}",
    "class DeepFilterSetup {",
    "    static downloadPid := 0",
    "}",
    "class SageSetup {",
    "    static setupPid := 0",
    "}",
    "class WebView2Runtime {",
    "    static installing := false",
    "}",
    "class VlcSetup {",
    "    static installing := false",
    "}",
    "class Dashboard {",
    "    static HasUnsavedNames() => false",
    "    static nativeDialogActive := false",
    "}",
    "class HotstringCreateDialog {",
    "    static open := false",
    "    static IsOpen() => this.open",
    "}",
    "class FindReplaceDialog extends HotstringCreateDialog {",
    "    static open := false",
    "}",
    "class NameInputDialog {",
    '    static activePromptState := ""',
    "}",
    "class TranscriptionSetupDialog {",
    "    static promptActive := false",
    "}",
    "class DashboardBridge {",
    "    static userConfigBusy := false",
    "}",
    "class ShellContextMenu {",
    "    static win11Registering := false",
    "}",
    "class ThemedDialog {",
    '    static activeState := ""',
    '    static Confirm(*) => CallFailed("Update consent was requested again")',
    "}",
    "class NotificationCenter {",
    "    static ShowProgress(*) => true",
    "    static FinishProgress() => true",
    "}",
    "class AppLaunch {",
    "    static shutdownRequests := 0",
    "    static RequestShutdown() => ++this.shutdownRequests",
    "}",
    "class UpdateFixture extends AppUpdate {",
    '    static offeredVersion := "0.4.99"',
    '    static status := { name: "available", version: "0.4.99", message: "", size: 0 }',
    "    static launches := []",
    "    static ReadStatus() => this.status",
    "    static PostState() => true",
    '    static Notify(*) => true',
    "    static BeginWorker(mode, parentPid := 0) {",
    "        this.launches.Push(mode)",
    "        this.operation := mode",
    "        this.workerPid := 2147483647",
    "        return true",
    "    }",
    "}",
    "CallFailed(message) {",
    "    throw Error(message)",
    "}",
    "Expect(value, message) {",
    "    if !value",
    "        throw Error(message)",
    "}",
    'Critical("On")',
    "try {",
    "    pid := ProcessExist()",
    "    SageSetup.setupPid := pid",
    "    DeepFilterSetup.downloadPid := pid",
    "    UpdateFixture.OnAction()",
    "    UpdateFixture.OnAction()",
    '    Expect(UpdateFixture.launches.Length = 0 && UpdateFixture.operation = "Wait", "Sage or DeepFilterNet was interrupted")',
    "    SageSetup.setupPid := 0",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 0, "Only one of two tasks completed")',
    "    DeepFilterSetup.downloadPid := 0",
    "    VibeSetup.installPid := pid",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 0, "Vibe installation was interrupted")',
    "    VibeSetup.installPid := 0",
    "    WebView2Runtime.installing := true",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 0, "WebView2 installation was interrupted")',
    "    WebView2Runtime.installing := false",
    "    VlcSetup.installing := true",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 0, "VLC installation was interrupted")',
    "    VlcSetup.installing := false",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 1 && UpdateFixture.launches[1] = "Prepare", "Queued update did not start once")',
    "    SageSetup.setupPid := pid",
    '    UpdateFixture.status := { name: "ready", version: "0.4.99", message: "" }',
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 1 && UpdateFixture.operation = "Wait", "A job begun during download was interrupted")',
    "    SageSetup.setupPid := 0",
    "    for dialog in [HotstringCreateDialog, FindReplaceDialog] {",
    "        dialog.open := true",
    "        UpdateFixture.Poll()",
    '        Expect(UpdateFixture.launches.Length = 1, "Draft interrupted in " dialog.Prototype.__Class)',
    "        dialog.open := false",
    "    }",
    "    NameInputDialog.activePromptState := {}",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 1, "Name draft interrupted")',
    '    NameInputDialog.activePromptState := ""',
    "    TranscriptionSetupDialog.promptActive := true",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches.Length = 1, "Transcription setup interrupted")',
    "    TranscriptionSetupDialog.promptActive := false",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches[2] = "Apply", "A staged update did not resume with the original consent")',
    "    UpdateFixture.workerPid := pid",
    "    VibeSetup.modelDownloadPid := pid",
    '    UpdateFixture.status.name := "applying"',
    "    UpdateFixture.Poll()",
    '    Expect(AppLaunch.shutdownRequests = 0, "Apply shut down TypeMate during a new download")',
    "    UpdateFixture.workerPid := 2147483647",
    '    UpdateFixture.status.name := "error"',
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.operation = "Wait", "Apply timeout lost the queued update")',
    "    VibeSetup.modelDownloadPid := 0",
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches[3] = "Prepare", "A timed-out apply did not revalidate the staged package")',
    '    UpdateFixture.status.name := "ready"',
    "    UpdateFixture.Poll()",
    '    Expect(UpdateFixture.launches[4] = "Apply", "Apply did not retry after the download")',
    "    UpdateFixture.workerPid := pid",
    '    UpdateFixture.status.name := "applying"',
    "    UpdateFixture.Poll()",
    '    Expect(AppLaunch.shutdownRequests = 1, "Apply did not request shutdown after tasks finished")',
    "} catch as err {",
    '    FileAppend(err.Message, "*", "UTF-8")',
    "    ExitApp(1)",
    "}",
    "ExitApp(0)",
  ].join("\r\n"), "utf8");
  const result = spawnSync(autoHotkey, ["/ErrorStdOut", script], { cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000 });
  assert.equal(result.status, 0, result.stdout + result.stderr);
});

test("playback cleanup preserves the transcript and never publishes partial audio or replaces an existing file", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-playback-copy-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "playback.ahk");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(root, "includes", "app_util.ahk")}
#Include ${path.join(root, "includes", "media_actions.ahk")}
class JobManager {
    static JobById(id) => {mediaPath: A_ScriptDir "\source.mp4"}
    static EnhancedPlaybackVideoPath(*) => A_ScriptDir "\clean.mp4"
    static SubtitlePathForJob(*) => A_ScriptDir "\source.srt"
    static SyncSubtitleSidecarForMedia(job, path, subs) => FileCopy(subs, path ".srt")
}
class HiddenProcess {
    static RunWithOutput(command, dir, stdout, log, &pid) {
        this.command := command
        pid := 2147483647
    }
}
class DesktopMedia extends MediaActions {
    static WorkDir() => A_ScriptDir
    static FindFfmpeg() => A_AhkPath
    static ProbeDuration(*) => 30
    static StartMonitor() => true
    static UniqueOutputPath(*) => A_ScriptDir "\desktop.mp4"
}
source := JobManager.JobById("job").mediaPath
FileAppend("source", source)
for status in ["continue", "end"] {
    if !DesktopMedia.StartCore("compressVlc", source, false).ok
        ExitApp(6)
    staged := DesktopMedia.activeStagedPath
    final := DesktopMedia.activeOutputPath
    if !staged || staged = final || !InStr(HiddenProcess.command, staged) || FileExist(final)
        ExitApp(7)
    FileAppend("progress=" status, DesktopMedia.activeProgressPath, "UTF-8-RAW")
    FileAppend(Format("{:2050}", A_Index), staged, "UTF-8-RAW")
    DesktopMedia.CheckActive()
    if FileExist(staged) || (!!FileExist(final) != (status = "end"))
        ExitApp(8)
    Sleep(20)
}
if FileRead(source) != "source" || FileRead(final) != Format("{:2050}", 2)
    ExitApp(9)
MediaActions.activeDurationSeconds := 60
MediaActions.activeStartedAt := DateAdd(A_Now,-30,"Seconds")
if MediaActions.TimeFallbackProgressPercent() <= 1
    ExitApp(2)
path := JobManager.EnhancedPlaybackVideoPath()
FileAppend("unchanged",JobManager.SubtitlePathForJob())
for status in ["failed", "complete", "complete"] {
    MediaActions.activePid := 2147483647
    MediaActions.activeJobId := "job"
    MediaActions.activeAction := "cleanVideo"
    MediaActions.activeInputPath := JobManager.JobById("job").mediaPath
    MediaActions.activeOutputPath := path
    MediaActions.activeProgressPath := A_ScriptDir "\p" A_Index
    MediaActions.activeStagedPath := A_ScriptDir "\stage" A_Index
    FileAppend("status=" status, MediaActions.activeProgressPath)
    FileAppend(Format("{:2050}", A_Index), MediaActions.activeStagedPath, "UTF-8-RAW")
    MediaActions.CheckActive()
    if MediaActions.activeJobId != "" || (MediaActions.lastOk != (A_Index = 2))
        ExitApp(3)
    if A_Index = 1 && FileExist(path)
        ExitApp(4)
}
if FileRead(path) != Format("{:2050}", 2) || FileRead(path ".srt") !== "unchanged" || FileRead(JobManager.SubtitlePathForJob()) !== "unchanged"
    ExitApp(5)
ExitApp(0)
`, "utf8");
  const result = spawnSync(autoHotkey, ["/ErrorStdOut", script], { cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000 });
  assert.equal(result.status, 0, result.stderr || result.stdout);
});

test("the Explorer shortcut submits one selected media file only while its window stays active", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-selection-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "selection.ahk");
  const media = path.join(dir, "Проверка & [1].MP4");
  fs.writeFileSync(media, "keep");
  fs.mkdirSync(path.join(dir, "folder.mp4"));
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(root, "includes", "app_util.ahk")}
#Include ${path.join(root, "includes", "hotkeys_handlers.ahk")}
class AppBootstrap {
    static queued := []
    static ScheduleTranscribeLaunch(path) => this.queued.Push(path)
}
class NotificationCenter {
    static Show(*) => true
}
class TranscriptionSetupDialog {
    static promptActive := false
}
class Choice extends ExplorerTranscription {
    static hwnd := 1
    static leave := false
    static ActiveWindow() => this.hwnd
    static SelectedItems(*) {
        if this.leave
            this.hwnd := 0
        return Selection
    }
}
class Selection {
    static Count := 1
    static path := A_Args[1]
    static Item(index) {
        if index != 0
            throw Error("Unexpected selection index")
        return { IsFileSystem: true, IsFolder: false, Path: this.path }
    }
}
for count in [0,2] {
    Selection.Count := count
    Choice.Start()
}
Selection.Count := 1
for selectedPath in [A_ScriptFullPath, A_ScriptDir "\folder.mp4", A_ScriptDir "\missing.wav"] {
    Selection.path := selectedPath
    Choice.Start()
}
Selection.path := A_Args[1]
TranscriptionSetupDialog.promptActive := true
Choice.Start()
TranscriptionSetupDialog.promptActive := false
Choice.leave := true
Choice.Start()
if AppBootstrap.queued.Length
    ExitApp(2)
Choice.hwnd := 2
Choice.leave := false
Choice.Start()
ExitApp(AppBootstrap.queued.Length != 1 || AppBootstrap.queued[1] != A_Args[1])
`, "utf8");
  const result = spawnSync(autoHotkey, ["/ErrorStdOut", script, media], { cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000 });
  assert.equal(result.status, 0, result.stderr || result.stdout);
  assert.equal(fs.readFileSync(media, "utf8"), "keep");
});

test("VLC rewind remains backward after a delay and overlapping hotkeys are rejected", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-vlc-controls-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "controls.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "hotkeys.ahk"),
    "#Include " + path.join(root, "includes", "vlc_controller.ahk"),
    'if !HotkeySettings.BindingsConflict("typingWithVlc", "!Left", "vlcControl", "!vk25")',
    '    throw Error("Alt+Left aliases must not both receive a key")',
    'if HotkeySettings.BindingsConflict("windowsScreenshot", "Esc", "wordOrVlc", "Esc")',
    '    throw Error("Disjoint Esc bindings must still work")',
    'if HotkeySettings.BindingsConflict("vlcControl", "CapsLock", "vlcControl", "+CapsLock")',
    '    throw Error("Playback and rewind are separate chords")',
    'if !HotkeySettings.IsReservedWindowsBinding("#Space")',
    '    throw Error("Win+Space belongs to Windows")',
    'slowBack := AdvanceScrubPosition(0.5, 100, 1000, 2700, -0.6)',
    'delayedBack := AdvanceScrubPosition(slowBack, 100, 2700, 5200, -0.6)',
    'forward := AdvanceScrubPosition(0.5, 100, 1000, 1300, 0.6)',
    'if !(slowBack < 0.5 && delayedBack < slowBack && forward > 0.5)',
    '    throw Error("Scrub targets must move in the requested direction")',
    'if AdvanceScrubPosition(0.001, 100, 1000, 2700, -0.6) != 0',
    '    throw Error("Rewind stops at the start of the recording")',
    'ExitApp(0)',
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", script], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000,
  });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("the replacement waits for the previous Windows process to exit", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-restart-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const predecessor = path.join(dir, "predecessor.ahk");
  const replacement = path.join(dir, "replacement.ahk");
  fs.writeFileSync(predecessor, "#Requires AutoHotkey v2.0\n#NoTrayIcon\n#SingleInstance Off\nSleep 600\nExitApp(0)\n", "utf8");
  fs.writeFileSync(replacement, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "app_launch.ahk"),
    "Run('\"' A_AhkPath '\" /ErrorStdOut \"' A_Args[1] '\"', A_ScriptDir, \"Hide\", &previousPid)",
    'A_Args[1] := "--restart-after=" previousPid',
    'if !ProcessExist(previousPid)',
    '    throw Error("The test requires a live predecessor")',
    'if !AppLaunch.WaitForRestartParent() || ProcessExist(previousPid)',
    '    throw Error("The replacement must wait for the predecessor to exit")',
    'ExitApp(0)',
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", replacement, predecessor], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000,
  });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("TypeMate registers Explorer commands with native Windows separators", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-association-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "associations.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "app_util.ahk"),
    "#Include " + path.join(root, "includes", "shell_context_menu.ahk"),
    "class VSCodeExtensionSetup {",
    "    static FindStableVSCode() => { found: true, path: StrReplace(A_AhkPath, \"\\\", \"/\") }",
    "}",
    "class VlcSetup {",
    "    static FindInstallation() => VSCodeExtensionSetup.FindStableVSCode()",
    "}",
    "class IsolatedShellContextMenu extends ShellContextMenu {",
    "    static RefreshExplorer() => true",
    "}",
    "root := \"Software\\TypeMateAssociation-\" A_Args[1]",
    "currentUser := -2147483647",
    "handle := 0",
    "result := 0",
    "if DllCall(\"Advapi32\\RegCreateKeyExW\", \"Ptr\", currentUser, \"Str\", root, \"UInt\", 0, \"Ptr\", 0, \"UInt\", 0, \"UInt\", 0xF003F, \"Ptr\", 0, \"Ptr*\", &handle, \"Ptr\", 0)",
    "    throw Error(\"Could not create the temporary registry key\")",
    "try {",
    "    if DllCall(\"Advapi32\\RegOverridePredefKey\", \"Ptr\", currentUser, \"Ptr\", handle)",
    "        throw Error(\"Could not isolate registry writes\")",
    "    exe := AppUtil.QuoteArg(StrReplace(A_AhkPath, \"/\", \"\\\"))",
    "    registered := 0",
    "    openText := exe ' \"' A_ScriptFullPath '\" --open-transcript \"%1\"'",
    "    for media, expected in Map(false, openText, true, exe ' -- \"%1\"') {",
    "        id := IsolatedShellContextMenu.RegisterFileHandler(media)",
    "        if RegRead(\"HKCU\\Software\\Classes\\\" id \"\\shell\\open\\command\") != expected",
    "            throw Error(\"The Explorer command must use the native Windows executable path\")",
    "        if RegRead(\"HKCU\\Software\\TypeMate\\FileAssociations\\\" id, \"ApplicationIcon\") != (exe \",0\")",
    "            throw Error(\"The Explorer icon must use the same native path\")",
    "        registered += 1",
    "    }",
    "    if (registered != 2)",
    "        throw Error(\"Both handler registrations must be tested\")",
    "} catch as err {",
    "    FileAppend(err.Message, \"**\")",
    "    result := 1",
    "} finally {",
    "    DllCall(\"Advapi32\\RegOverridePredefKey\", \"Ptr\", currentUser, \"Ptr\", 0)",
    "    DllCall(\"Advapi32\\RegCloseKey\", \"Ptr\", handle)",
    "    try RegDeleteKey(\"HKCU\\\" root)",
    "}",
    "ExitApp(result)",
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", script, path.basename(dir)], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 15000,
  });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("transcript tabs reuse the transcription window and isolate unrelated profiles", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-tabs-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "tabs.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Warn VarUnset, Off",
    "#Include " + path.join(root, "includes", "vscode_extension_setup.ahk"),
    "class AppController {",
    '    static transcriberWindowTitle := "(?:^| - )(?:Transcriber|TypeMate) - Visual Studio Code$"',
    "}",
    "DetectHiddenWindows(true)",
    'editor := Gui("+ToolWindow")',
    'for pair in [["Open", "--reuse-window"], ["project - Visual Studio Code", "--new-window"],',
    '    ["Transcriber - Visual Studio Code", "--reuse-window"],',
    '    ["• Файл.txt - Transcriber - Visual Studio Code", "--reuse-window"]] {',
    "    editor.Title := pair[1]",
    "    if (VSCodeExtensionSetup.TranscriptWindowMode(A_AhkPath) != pair[2]) {",
    '        FileAppend(pair[1], "**")',
    "        ExitApp(1)",
    "    }",
    "}",
    "ExitApp(0)",
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", script], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 12000,
  });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("window events can handle close after an unrelated event", {
  skip: process.platform !== "win32" || !fs.existsSync(autoHotkey),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-window-events-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "events.ahk");
  fs.writeFileSync(script, "\uFEFF" + [
    "#Requires AutoHotkey v2.0",
    "#NoTrayIcon",
    "#SingleInstance Off",
    "#Include " + path.join(root, "lib", "WinEvent.ahk"),
    'try {',
    '    WinEvent.__HandleWinEvent(0, WinEvent.EVENT_OBJECT_LOCATIONCHANGE, 1, 0, 0, 0, A_TickCount)',
    '    WinEvent.__HandleWinEvent(0, WinEvent.EVENT_OBJECT_DESTROY, 1, 0, 0, 0, A_TickCount)',
    '    window := Gui("+ToolWindow -Caption")',
    '    window.Show("Hide")',
    '    hwnd := window.Hwnd',
    '    WinEvent.__HandleWinEvent(0, WinEvent.EVENT_OBJECT_CREATE, hwnd, 0, 0, 0, A_TickCount)',
    '    window.Destroy()',
    '    WinEvent.__HandleWinEvent(0, WinEvent.EVENT_OBJECT_HIDE, hwnd, 0, 0, 0, A_TickCount)',
    '} catch as err {',
    '    FileAppend(err.Message, "**")',
    '    ExitApp(1)',
    '}',
    'ExitApp(0)',
  ].join("\r\n"), "utf8");
  const run = spawnSync(autoHotkey, ["/ErrorStdOut", script], {
    cwd: dir, encoding: "utf8", windowsHide: true, timeout: 12000,
  });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("the layout reader follows a live desktop publisher and rejects an old snapshot", (t) => {
  const { readPublishedKeyboardLayout, buildRussianKeyboardLayoutScript } = require(lib + "keyboard-layout");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-layout-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const data = path.join(dir, "layout.txt");
  const publish = (language) => fs.writeFileSync(data, process.pid + "|" + language);
  publish(1049);
  assert.equal(readPublishedKeyboardLayout(data), true);
  publish(1033);
  assert.equal(readPublishedKeyboardLayout(data), false);
  assert.equal(readPublishedKeyboardLayout(data, () => false), null);
  publish(0);
  assert.equal(readPublishedKeyboardLayout(data), null);
  assert.match(buildRussianKeyboardLayoutScript(), /GetKeyboardLayout\(\$thread\)/u);
});

test("missing comma spaces include mixed scripts and keep each correction on its comma", () => {
  const { collectDocumentProblems } = withMockVscode(() => require(lib + "problem-collection"));
  const { sageCorrectionExceptionFromProblem } = withMockVscode(() => require(lib + "problem-navigation"));
  const lines = [
    "Лола: Даже взять, к примеру,Jony, DJ Smash, Анна Асти.",
    "Ещё Jony,Асти,«Пицца»,Fly Project,Akon.",
    "Порции 2,5 и 0,25. Время 01:22:56,000. Jony, DJ Smash.",
    "Адрес https://example.org/a,b?q=да,нет или mail@example.com,тест. Файл C:\\docs\\я,ты.txt.",
  ];
  const document = { languageId: "plaintext", lineCount: lines.length, lineAt: (line) => ({ text: lines[line] }) };
  const issues = collectDocumentProblems(document).filter(({ source }) => source === "Пунктуация TypeMate");
  assert.equal(sageCorrectionExceptionFromProblem({ kind: "textCorrection", source: "Sage", fragment: "слово" }), "слово");
  const fixed = lines.slice();
  for (const issue of issues.reverse()) {
    const { fragment, suggestions: [fix] } = issue;
    assert.equal(fragment, ",");
    assert.equal(sageCorrectionExceptionFromProblem(issue), "");
    const { start, end } = fix.range;
    assert.equal(start.line, end.line);
    const line = fixed[start.line];
    fixed[start.line] = line.slice(0, start.character) + fix.replacement + line.slice(end.character);
  }
  assert.deepEqual(fixed, [
    "Лола: Даже взять, к примеру, Jony, DJ Smash, Анна Асти.",
    "Ещё Jony, Асти, «Пицца», Fly Project, Akon.",
    ...lines.slice(2),
  ]);
});

test("sentence spacing appears in the regular problem list with concrete fixes", () => {
  const { collectDocumentProblems } = withMockVscode(() => require(lib + "problem-collection"));
  const testLines = [
    "Я подумал, что это так.И я тоже.",
    "Хорошо , конечно.",
    "Тут  есть пробел.",
    "Сайт пример.РФ. Протокол https://example.org/да?нет.",
    "Речь А.И. Иванова. Прочитай стр.М.",
    "12:30 01:22:56,000 2,5 10.12.2026.",
    "Я хочу чтобы вы услышали.",
    "Не то чтобы я согласился.",
    "Я пришёл не чтобы спорить, а чтобы договориться.",
    "Мы пришли просто чтобы поговорить.",
    "Нас позвали чтобы помочь."
  ];
  const document = { languageId: "plaintext", lineCount: testLines.length, lineAt: (line) => ({ text: testLines[line] }) };
  const issues = collectDocumentProblems(document).filter((problem) => problem.source === "Пунктуация TypeMate");
  assert.deepEqual(issues.map(({ start, suggestions }) => [start.line, suggestions[0].replacement]), [
    [0, ". "], [1, ","], [2, " "], [6, ", "], [10, ", "],
  ]);
});

test("Tab keeps a verified comma inside the suggested phrase and skips an inferred leading comma", () => {
  const { createTypeMateInlineCompletionItem } = withMockVscode(() => require(lib + "inline-completion-provider"));
  for (const [before, offered, expected] of [
    ["", "Если про идею, то это молодежь", "Если про идею, то это молодежь"],
    ["Если про идею", ", то это молодежь", ", то это молодежь"],
    ["Я за то", ", чтобы продолжить", ", чтобы продолжить"],
    ["", "Белый, синий, красный", "Белый, синий, красный"],
    ["Мы ", "изменили дизайн, чтобы было удобнее", "изменили дизайн, чтобы было удобнее"],
    ["Мы изменили дизайн ", ", чтобы было удобнее", "чтобы было удобнее"],
    ["", "Я хочу,чтобы вы услышали", "Я хочу, чтобы вы услышали"],
    ["", "Не то, чтобы я согласился", "Не то чтобы я согласился"],
  ]) {
    const item = createTypeMateInlineCompletionItem(
      { version: 10, lineAt: () => ({ text: before }) },
      { line: 0, character: before.length },
      before, { insertText: offered, subtitleSourceKey: "test-srt", appendOnly: true },
    );
    assert.equal(item.command.arguments[0].insertText, expected, offered);
  }
});

test("native Tab receives one separator and no transcribed comma at the boundary", () => {
  const { createTypeMateInlineCompletionItem } = withMockVscode(() => require(lib + "inline-completion-provider"));
  for (const before of ["Я согласен, ", "Расскажите про 18+ ", "Расскажите про (18+), "]) {
    const item = createTypeMateInlineCompletionItem(
      { version: 10, lineAt: () => ({ text: before }) },
      { line: 0, character: before.length },
      before,
      { insertText: ",  конечно", subtitleSourceKey: "test-srt", appendOnly: true },
    );
    assert.equal(item.command.arguments[0].insertText, "конечно", before);
  }
});
