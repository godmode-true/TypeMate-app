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

test("sentence spacing appears in the regular problem list with concrete fixes", () => {
  const { collectDocumentProblems } = withMockVscode(() => require(lib + "problem-collection"));
  const testLines = [
    "Я подумал, что это так.И я тоже.",
    "Хорошо , конечно.",
    "Тут  есть пробел.",
    "Сайт пример.РФ. Протокол https://example.org/да?нет.",
    "Речь А.И. Иванова. Прочитай стр.М.",
    "12:30 01:22:56,000 2,5 10.12.2026.",
  ];
  const document = { languageId: "plaintext", lineCount: testLines.length, lineAt: (line) => ({ text: testLines[line] }) };
  const issues = collectDocumentProblems(document).filter((problem) => problem.source === "Пунктуация TypeMate");
  assert.deepEqual(issues.map(({ start, suggestions }) => [start.line, suggestions[0].replacement]), [
    [0, ". "], [1, ","], [2, " "],
  ]);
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
