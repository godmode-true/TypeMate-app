const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { createHash } = require("node:crypto");

const scripts = path.resolve(__dirname, "../scripts");
const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey/v2/AutoHotkey64.exe");

function fixture(t) {
  const temporary = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(temporary, "TypeMate диагностика "));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), temporary);
    fs.rmSync(root, { recursive: true, force: true, maxRetries: 10 });
  });
  fs.copyFileSync(path.join(scripts, "extract-release.ps1"), path.join(root, "extract-release.ps1"));
  return root;
}

function makeKit(root, source) {
  fs.writeFileSync(path.join(root, "install-release.ps1"), source);
  fs.writeFileSync(path.join(root, "payload-sha256.json"), "{}");
  const pack = spawnSync("powershell.exe", ["-NoProfile", "-Command",
    '$env:PSModulePath = "$PSHOME\\Modules;" + $env:PSModulePath; ' +
    "Compress-Archive -LiteralPath install-release.ps1,payload-sha256.json -DestinationPath setup-payload.zip",
  ], { cwd: root, windowsHide: true, timeout: 30000, encoding: "utf8" });
  assert.ifError(pack.error);
  assert.equal(pack.status, 0, pack.stderr);
  return createHash("sha256").update(fs.readFileSync(path.join(root, "setup-payload.zip"))).digest("hex");
}

function extract(root, hash, success = false) {
  const result = spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", path.join(root, "extract-release.ps1"),
    "-ArchiveSha256", hash,
  ], { cwd: root, windowsHide: true, timeout: 30000, encoding: "utf8" });
  assert.ifError(result.error);
  assert.equal(result.status, success ? 0 : 1, result.stdout + result.stderr);
  assert.equal(fs.existsSync(path.join(root, "setup-complete")), success);
  if (success) return;
  return fs.readFileSync(path.join(root, "setup-facts.txt"), "utf8");
}

test("setup confirms successful completion even if the local log cannot be written", {
  skip: process.platform !== "win32",
}, t => {
  const root = fixture(t);
  fs.mkdirSync(path.join(root, "setup.log"));
  const hash = makeKit(root, 'param($ProgressPath, $SetupTrace)\nWrite-Host "ready"\n[IO.File]::WriteAllText($ProgressPath, "done")');
  extract(root, hash, true);
  assert.equal(fs.readFileSync(path.join(root, "setup-progress.ini"), "utf8"), "done");
  assert.ok(!fs.existsSync(path.join(root, "setup-error.txt")));
});

test("an invalid embedded archive preserves the original error without a shared progress path", {
  skip: process.platform !== "win32",
}, t => {
  const root = fixture(t);
  fs.writeFileSync(path.join(root, "setup-payload.zip"), "corrupted");
  const facts = extract(root, "0".repeat(64));
  assert.match(facts, /stage=verify-archive/);
  assert.match(facts, /frame=extract-release\.ps1:\d+/);
  assert.match(fs.readFileSync(path.join(root, "setup-error.txt"), "utf8"), /повреждён/);
  assert.ok(!fs.existsSync(path.join(root, "kit")));
});

test("setup diagnostics separate the local log, remember the decision and require a matching delivery receipt", {
  skip: process.platform !== "win32" || !fs.existsSync(ahk),
}, t => {
  const root = fixture(t);
  const hash = makeKit(root, [
    "param($ProgressPath, $SetupTrace)",
    '$SetupTrace.Add("stage=download-VLC")',
    'Write-Host "Local setup trace"',
    'throw [Net.WebException]::new("SensitiveToken $PSScriptRoot", [Net.WebExceptionStatus]::Timeout)',
  ].join("\n"));
  const facts = extract(root, hash);
  assert.match(facts, /frame=install-release\.ps1:\d+/);
  assert.match(facts, /network=Timeout/);
  assert.ok(!facts.includes("SensitiveToken") && !facts.includes(root));
  fs.appendFileSync(path.join(root, "setup-facts.txt"), "unexpected=SensitiveToken\n");

  const harness = path.join(root, "fixture.ahk");
  fs.writeFileSync(harness, String.raw`
#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn All, StdOut
#Include @SCRIPTS@\setup-diagnostics.ahk
class NotificationCenter {
    static Show(*) => FileAppend("unexpected notification", "*")
}
class AppPaths {
    static LocalAppDataDir() => A_ScriptDir
}
class Reports extends SetupDiagnostics {
    ReportId() => A_Args[2]
    Prompt(text) {
        FileAppend("asked", "*")
        return A_Args[3]
    }
    ShowError(update, text, action := "") {
        if IsObject(action) && action.label = "Настроить отправку…" && A_Args[3] != "Dismiss"
            action.callback.Call()
        return true
    }
    Request(url, body) {
        if body != "" {
            FileAppend("posted", "*")
            FileAppend(body, A_ScriptDir "\out-" SubStr(body, 4, 32), "UTF-8-RAW")
            this.id := SubStr(body, 4, 32)
            if A_Args[4] = "offline"
                throw Error("offline")
            location := A_Args[4] = "redirect" ? "https://example.org/" : "https://script.googleusercontent.com/macros/echo?receipt"
            return {Status: 302, GetResponseHeader: (*) => location}
        }
        FileAppend("receipt", "*")
        return {Status: 200, ResponseText: "ok:" (A_Args[4] = "bad" ? "wrong" : this.id)}
    }
}
try {
    client := Reports("1.2.3.0", A_Args[5], A_ScriptDir "\reports")
    client.Clean()
    switch A_Args[1] {
        case "failure": client.Failure(A_ScriptDir, "powershell", 1, FileRead(A_ScriptDir "\setup-error.txt", "UTF-8"))
        case "retry": client.Retry()
        case "choose": client.Choose()
    }
} catch as err {
    FileAppend(err.Message " " err.Stack, "**", "UTF-8")
    ExitApp(1)
}
`.replace("@SCRIPTS@", scripts));
  function run(action, number, choice = "Cancel", network = "ok", recipient = "test") {
    const id = String(number).padStart(32, "a");
    const result = spawnSync(ahk, ["/ErrorStdOut=UTF-8", harness, action, id, choice, network, recipient], {
      cwd: root, windowsHide: true, encoding: "utf8", timeout: 10000,
    });
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stdout + result.stderr);
    return result.stdout;
  }
  const report = (number, ext) => path.join(root, "reports", String(number).padStart(32, "a") + "." + ext);
  assert.equal(run("failure", 0, "Dismiss"), "");
  assert.ok(!fs.existsSync(report(0, "pending")));
  assert.equal(run("failure", 1, "Cancel"), "asked");
  assert.equal(run("failure", 2, "No"), "asked");
  assert.equal(run("failure", 3), "");
  const log = fs.readFileSync(report(3, "log"), "utf8");
  assert.match(log, /SensitiveToken/);
  assert.match(log, /Local setup trace/);
  assert.match(log, /System\.Net\.WebException/);
  assert.equal(run("choose", 4, "Yes"), "asked");
  assert.equal(run("failure", 5, "Cancel", "offline"), "posted");
  const pending = fs.readFileSync(report(5, "pending"), "utf8");
  assert.match(pending, /stage=download-VLC/);
  assert.match(pending, /network=Timeout/);
  assert.match(pending, /windows=\d+\.\d+/);
  assert.ok(!pending.includes("SensitiveToken") && !pending.includes(root));
  assert.equal(run("retry", 5, "Cancel", "ok", "different"), "");
  assert.equal(run("retry", 5, "Cancel", "redirect"), "posted");
  assert.equal(run("retry", 5, "Cancel", "bad"), "postedreceipt");
  assert.ok(fs.existsSync(report(5, "pending")));
  assert.equal(run("retry", 5), "postedreceipt");
  assert.ok(!fs.existsSync(report(5, "pending")));
  assert.equal(run("failure", 6, "Cancel", "offline"), "posted");
  fs.appendFileSync(report(6, "pending"), "\nfile=SensitiveToken");
  assert.equal(run("retry", 6), "");
  assert.equal(run("choose", 7, "No"), "asked");
  assert.ok(!fs.existsSync(report(6, "pending")));
  assert.equal(run("failure", 8), "");
});

test("update failures use one passive consent offer, persist across restart and never send private details", {
  skip: process.platform !== "win32" || !fs.existsSync(ahk),
}, t => {
  const root = fixture(t);
  const harness = path.join(root, "update.ahk");
  fs.writeFileSync(harness, String.raw`
#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn VarUnset, Off
#Include @SCRIPTS@\setup-diagnostics.ahk
#Include @SCRIPTS@\..\includes\app_update.ahk
class AppPaths {
    static LocalAppDataDir() => A_ScriptDir
}
class NotificationCenter {
    static action := ""
    static Show(title, message, kind, duration, editor := "", action := "") {
        FileAppend("toast ", "*")
        this.action := action
        return true
    }
}
class Reports extends SetupDiagnostics {
    Prompt(text) {
        FileAppend("asked ", "*")
        return A_Args[2]
    }
    Post(body) {
        throw Error("The editor must not make HTTP requests.")
    }
}
class Updater extends AppUpdate {
    static IsManaged() => true
    static Diagnostics() => Reports("1.2.3", "example", A_ScriptDir "\logs")
    static SendReports() => FileAppend("queued ", "*")
}
try {
    Updater.manualCheck := A_Args[1] = "manual"
    if A_Args[1] = "disable"
        Updater.Diagnostics().Choose()
    else {
        Updater.ReviewResult("", 0, A_Args[1] = "deferred")
        Updater.ReviewResult()
        if IsObject(NotificationCenter.action) && A_Args[2] != "Dismiss"
            NotificationCenter.action.callback.Call()
    }
} catch as err {
    FileAppend(err.Message " " err.Stack, "**", "UTF-8")
    ExitApp(1)
}
`.replaceAll("@SCRIPTS@", scripts));
  const logs = path.join(root, "logs");
  const state = path.join(root, "updates", "status.ini");
  fs.mkdirSync(path.dirname(state));
  const run = (pid, mode, message, action = "auto", choice = "Dismiss") => {
    if (pid) {
      const fields = ["\uFEFF[Update]", "State=" + (message ? "error" : "current"), "WorkerPid=" + pid,
        "Message=" + message, "LocalDetails=PrivateFolder", "Mode=" + mode,
        "Facts=stage=update-verify|target=1.2.4|frame=update-release.ps1:40|path=PrivateFolder"];
      fs.writeFileSync(state, fields.join("\r\n"), "utf16le");
    }
    const result = spawnSync(ahk, ["/ErrorStdOut=UTF-8", harness, action, choice], {
      cwd: root, windowsHide: true, encoding: "utf8", timeout: 10000,
    });
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stdout + result.stderr);
    return result.stdout.trim();
  };
  const files = ext => fs.readdirSync(logs).filter(file => file.endsWith(ext));
  const offline = "Не удалось проверить обновления на GitHub.";
  assert.equal(run(1, "Check", offline), "");
  assert.equal(run(2, "Apply", "Busy", "deferred"), "");
  assert.equal(run(3, "Apply", ""), "");
  assert.deepEqual(files(".log"), []);
  assert.equal(run(4, "Prepare", "Download"), "toast");
  assert.deepEqual(files(".pending"), []);
  assert.equal(run(5, "Apply", "PrivateMessage", "auto", "Yes"), "toast asked queued");
  assert.equal(run(), "");
  assert.equal(files(".pending").length, 1);
  const pending = files(".pending")[0];
  const data = fs.readFileSync(path.join(logs, pending), "utf8");
  assert.match(data, /stage=update-apply\nexit=1/);
  assert.match(data, /stage=update-verify\ntarget=1\.2\.4\nframe=update-release.ps1:40/);
  assert.doesNotMatch(data, /Private/);
  assert.match(fs.readFileSync(path.join(logs, pending.replace(".pending", ".log")), "utf8"), /PrivateMessage\nPrivateFolder/);
  assert.equal(run(6, "Check", offline, "manual"), "queued");
  assert.equal(run(7, "Check", "Bad manifest"), "queued");
  assert.equal(run(8, "Check", "Bad manifest"), "");
  assert.equal(run(9, "", "Предыдущая версия TypeMate восстановлена после прерванного обновления."), "queued");
  assert.equal(run(0, "", "", "disable", "No"), "asked");
  assert.deepEqual(files(".pending"), []);
  assert.equal(run(10, "Recover", "Failed"), "");
});
