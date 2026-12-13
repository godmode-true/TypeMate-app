const test = require("node:test");
const assert = require("node:assert/strict");
const { createHash, generateKeyPairSync, sign } = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

const script = path.resolve(__dirname, "../scripts/update-release.ps1");
const repository = "godmode-true/TypeMate-app";
const packageName = "TypeMate-App-win64.exe";
const windows = { skip: process.platform !== "win32" };

function sha256(contents) {
  return createHash("sha256").update(contents).digest("hex");
}

function createInstall(t) {
  const temporary = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(temporary, "TypeMate update test "));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), temporary);
    fs.rmSync(root, { recursive: true, force: true, maxRetries: 10 });
  });
  const updates = path.join(root, "updates");
  fs.mkdirSync(updates);
  return { root, updates, exe: path.join(root, "TypeMate.exe") };
}

function writeJson(file, value) {
  fs.writeFileSync(file, JSON.stringify(value));
}

function createSigner(install) {
  const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const { n, e } = publicKey.export({ format: "jwk" });
  const modulus = Buffer.from(n, "base64url").toString("base64");
  const exponent = Buffer.from(e, "base64url").toString("base64");
  writeJson(path.join(install.root, "update-config.json"), {
    repository,
    publicKey: `<RSAKeyValue><Modulus>${modulus}</Modulus><Exponent>${exponent}</Exponent></RSAKeyValue>`,
  });
  return (version, packageBytes) => {
    const payload = Buffer.from(JSON.stringify({
      product: "TypeMate",
      channel: "stable",
      platform: "win64",
      version,
      asset: packageName,
      size: packageBytes.length,
      sha256: sha256(packageBytes),
    }));
    return {
      payload: payload.toString("base64"),
      signature: sign("sha256", payload, privateKey).toString("base64"),
    };
  };
}

function runWorker(install, mode, options = {}) {
  const scriptText = `
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    ${options.startParent ? `
      $previous = Start-Process -FilePath (Join-Path $env:TYPEMATE_UPDATE_TEST_ROOT 'TypeMate.exe') -ArgumentList '--fixture-parent' -WindowStyle Hidden -PassThru
      $parent = $previous.Id
    ` : '$parent = 0'}
    . $env:TYPEMATE_UPDATE_TEST_SCRIPT -Mode ${mode} -InstallDir $env:TYPEMATE_UPDATE_TEST_ROOT -CurrentVersion '1.9.0' -ParentPid $parent
    function Receive-GitHubAsset($Uri, $Path, $MaximumBytes, $TimeoutMs) {
      if (-not $env:TYPEMATE_UPDATE_TEST_DOWNLOAD) { throw 'Offline fixture' }
      if ($Uri -cne $env:TYPEMATE_UPDATE_TEST_URL) { throw 'Unexpected update fixture request' }
      [IO.File]::Copy($env:TYPEMATE_UPDATE_TEST_DOWNLOAD, $Path)
    }
    $fixtureLock = $null
    try {
      ${options.holdLock ? `
        $lockPath = Join-Path $env:TYPEMATE_UPDATE_TEST_ROOT 'updates\\worker.lock'
        $fixtureLock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
      ` : ""}
      exit (Invoke-ReleaseWorker)
    } finally {
      if ($fixtureLock) { $fixtureLock.Dispose() }
      if ($parent) {
        $previous.Dispose()
        $marker = Join-Path $env:TYPEMATE_UPDATE_TEST_ROOT 'updates\\fixture-child.txt'
        if ([IO.File]::Exists($marker)) {
          $child = Get-Process -Id ([int][IO.File]::ReadAllText($marker)) -ErrorAction SilentlyContinue
          if ($child) {
            try { $null = $child.WaitForExit(5000) }
            finally { $child.Dispose() }
          }
        }
      }
    }
  `;
  const command = mode === "Recover" && !options.holdLock
    ? ["-File", script, "-Mode", mode, "-InstallDir", install.root]
    : ["-EncodedCommand", Buffer.from(scriptText, "utf16le").toString("base64")];
  const result = spawnSync("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", ...command], {
    encoding: "utf8",
    timeout: 55000,
    windowsHide: true,
    env: {
      ...process.env,
      TYPEMATE_UPDATE_TEST_SCRIPT: script,
      TYPEMATE_UPDATE_TEST_ROOT: install.root,
      TYPEMATE_UPDATE_TEST_DOWNLOAD: options.download || "",
      TYPEMATE_UPDATE_TEST_URL: options.url || "",
    },
  });
  assert.ifError(result.error);
  const status = path.join(install.updates, "status.ini");
  const details = fs.existsSync(status) ? readStatus(install) : result.stderr || result.stdout;
  assert.equal(result.status, options.expectedExitCode ?? 0, details);
}

function readStatus(install) {
  return fs.readFileSync(path.join(install.updates, "status.ini"), "utf16le");
}

const latestUrl = `https://github.com/${repository}/releases/latest/download/typemate-update.json`;

test("startup offers only signed newer releases and can keep a verified offer while offline", windows, (t) => {
  const install = createInstall(t);
  const signedOffer = createSigner(install);
  const feed = path.join(install.root, "feed-fixture.json");
  const packageBytes = Buffer.from("release fixture");

  runWorker(install, "Check", { expectedExitCode: 1 });
  assert.match(readStatus(install), /^State=error\r?$/m);

  writeJson(feed, signedOffer("1.8.0", packageBytes));
  runWorker(install, "Check", { download: feed, url: latestUrl });
  assert.match(readStatus(install), /^State=current\r?$/m);

  const release = signedOffer("1.10.0", packageBytes);
  release.payload = release.payload.match(/.{1,76}/g).join("\r\n");
  writeJson(feed, release);
  runWorker(install, "Check", { download: feed, url: latestUrl });
  assert.match(readStatus(install), /^Version=1\.10\.0\r?$/m);
  assert.match(readStatus(install), /^State=available\r?$/m);
  assert.ok(readStatus(install).includes(`PackageSize=${packageBytes.length}\r\n`));

  writeJson(feed, { ...signedOffer("1.11.0", packageBytes), signature: release.signature });
  runWorker(install, "Check", { download: feed, url: latestUrl, expectedExitCode: 1 });
  assert.match(readStatus(install), /^State=error\r?$/m);
  assert.match(readStatus(install), /^Facts=stage=update-signature\|.*frame=update-release\.ps1:\d+/m);
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(install.updates, "offer.json"), "utf8")), release);

  runWorker(install, "Check");
  assert.match(readStatus(install), /^Version=1\.10\.0\r?$/m);
  assert.match(readStatus(install), /^State=available\r?$/m);
  assert.ok(readStatus(install).includes(`PackageSize=${packageBytes.length}\r\n`));
});

const ahk = path.join(process.env.ProgramFiles || "C:/Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");

test("a dashboard click follows Prepare through Apply even when progress rendering fails", {
  skip: process.platform !== "win32" || !fs.existsSync(ahk),
}, (t) => {
  const install = createInstall(t);
  const harness = path.join(install.root, "click.ahk");
  const includes = path.resolve(__dirname, "../includes");
  const offer = createSigner(install)("1.10.0", Buffer.alloc(1024));
  writeJson(path.join(install.updates, "offer.json"), offer);
  fs.writeFileSync(harness, "\uFEFF" + String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(includes, "app_update.ahk")}
#Include ${path.join(includes, "dashboard_bridge.ahk")}
class Dashboard {
    static window := { PostWebMessageAsJson: (_, json) => FileAppend(json Chr(10), "*", "UTF-8-RAW") }
    static JsonEscape(text) => text
}
class NotificationCenter {
    static ShowProgress(*) {
        if A_Args[1] = "broken"
            throw Error("Toast unavailable")
    }
    static FinishProgress() => true
}
class JobManager {
    static PublishState() => true
}
class AppErrorHandler {
    static Report(source, err) => FileAppend(source " " err.Message Chr(10), "**", "UTF-8-RAW")
}
class AppLaunch {
    static RequestShutdown() => ExitApp(0)
}
Launch(cls, mode, parentPid, &pid) {
    if mode = "Prepare" {
        if cls.downloadSize != (A_Args[1] = "normal" ? 1024 : 0)
            ExitApp(4)
        pid := 2147483647
        IniWrite("ready", cls.StatePath("status.ini"), "Update", "State")
    } else if mode = "Apply" && parentPid = ProcessExist() {
        pid := parentPid
        IniWrite("applying", cls.StatePath("status.ini"), "Update", "State")
    } else
        ExitApp(2)
}
AppUpdate.DefineProp("LaunchWorker", {Call: Launch})
AppUpdate.DefineProp("IsManaged", {Call: (*) => true})
AppUpdate.DefineProp("HasActiveWork", {Call: (*) => false})
AppUpdate.offeredVersion := "1.10.0"
SetTimer(() => ExitApp(3), -5000)
DashboardBridge.OnWebMessage("", {TryGetWebMessageAsString: (*) => "dashboard|typeMateUpdate"})
Persistent()
`);
  for (const mode of ["normal", "broken"]) {
    const size = mode === "normal" ? "PackageSize=1024\r\n" : "";
    fs.writeFileSync(path.join(install.updates, "status.ini"),
      "\uFEFF[Update]\r\nState=available\r\nVersion=1.10.0\r\n" + size, "utf16le");
    const run = spawnSync(ahk, ["/ErrorStdOut=UTF-8", harness, mode], {
      encoding: "utf8", windowsHide: true, timeout: 10000,
    });
    assert.ifError(run.error);
    assert.equal(run.status, 0, run.stdout + run.stderr);
    const states = run.stdout.trim().split(/\r?\n/).map((line) => JSON.parse(line));
    assert.deepEqual(states.map(({ operation, busy }) => [operation, busy]), [["Prepare", true], ["Apply", true]]);
    if (mode === "broken") assert.match(run.stderr, /Toast unavailable/);
    else assert.equal(run.stderr, "");
  }
});

test("Prepare rejects a package that differs from the signed bytes", windows, (t) => {
  const install = createInstall(t);
  const signedOffer = createSigner(install);
  const expectedPackage = Buffer.from("expected");
  const fakePackage = path.join(install.root, "package-fixture.exe");
  fs.writeFileSync(fakePackage, "modified");
  writeJson(path.join(install.updates, "offer.json"), signedOffer("1.10.0", expectedPackage));

  runWorker(install, "Prepare", {
    download: fakePackage,
    url: `https://github.com/${repository}/releases/download/v1.10.0/${packageName}`,
    expectedExitCode: 1,
  });
  assert.match(readStatus(install), /^State=error\r?$/m);
  assert.match(readStatus(install), /^Message=.*SHA-256/m);
  const facts = readStatus(install).match(/^Facts=(.+)$/m)[1];
  assert.match(facts, /stage=update-verify\|.*target=1\.10\.0\|exception=/);
  assert.ok(!facts.includes(install.root));
  assert.equal(fs.existsSync(path.join(install.updates, packageName)), false);
  assert.equal(fs.readdirSync(install.updates).some((name) => name.startsWith("download-")), false);
});

function buildFixtureProgram(file, version, acknowledge) {
  const source = `
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;

[assembly: AssemblyFileVersion("${version}.0")]

public static class Entry {
    private static readonly bool Acknowledge = ${acknowledge};

    public static int Main(string[] arguments) {
        if (arguments.Length == 0) return 0;
        var updates = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "updates");
        if (arguments[0] == "--fixture-parent") {
            return WaitFor(() => {
                var status = Path.Combine(updates, "status.ini");
                return File.Exists(status) && File.ReadAllText(status).Contains("State=applying");
            });
        }
        if (arguments[0] == "--self-test") {
            var scratch = Environment.GetEnvironmentVariable("TYPEMATE_SELF_TEST_ROOT");
            if (!Directory.Exists(scratch)) return 3;
            File.WriteAllText(Path.Combine(scratch, "probe.txt"), "Isolated self-test");
            return 0;
        }
        if (arguments[0].StartsWith("--update-boot=")) {
            if (arguments.Length < 2 || arguments[1] != "--background") return 4;
            var pid = Process.GetCurrentProcess().Id.ToString();
            File.WriteAllText(Path.Combine(updates, "fixture-child.txt"), pid);
            if (!Acknowledge) return 1;
            var nonce = arguments[0].Substring("--update-boot=".Length);
            var ready = Path.Combine(updates, "ready-" + nonce + ".txt");
            File.WriteAllText(ready, pid);
            return WaitFor(() => !File.Exists(Path.Combine(updates, "pending.json")));
        }
        return 1;
    }

    private static int WaitFor(Func<bool> condition) {
        var timer = Stopwatch.StartNew();
        while (timer.ElapsedMilliseconds < 25000) {
            try { if (condition()) return 0; }
            catch (IOException) { }
            Thread.Sleep(50);
        }
        return 2;
    }
}`;
  const command = `
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    Add-Type -TypeDefinition $env:TYPEMATE_UPDATE_TEST_SOURCE -OutputAssembly $env:TYPEMATE_UPDATE_TEST_EXE -OutputType WindowsApplication
  `;
  const result = spawnSync("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", command], {
    encoding: "utf8",
    timeout: 15000,
    windowsHide: true,
    env: { ...process.env, TYPEMATE_UPDATE_TEST_SOURCE: source, TYPEMATE_UPDATE_TEST_EXE: file },
  });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
}

test("Apply commits only when the staged program acknowledges its boot", windows, (t) => {
  const install = createInstall(t);
  const signedOffer = createSigner(install);
  buildFixtureProgram(install.exe, "1.9.0", false);
  const original = fs.readFileSync(install.exe);
  const fixture = path.join(install.root, "download-fixture.exe");
  const childMarker = path.join(install.updates, "fixture-child.txt");

  for (const acknowledge of [false, true]) {
    if (fs.existsSync(fixture)) fs.unlinkSync(fixture);
    if (fs.existsSync(childMarker)) fs.unlinkSync(childMarker);
    buildFixtureProgram(fixture, "1.10.0", acknowledge);
    const candidate = fs.readFileSync(fixture);
    writeJson(path.join(install.updates, "offer.json"), signedOffer("1.10.0", candidate));
    runWorker(install, "Prepare", {
      download: fixture,
      url: `https://github.com/${repository}/releases/download/v1.10.0/${packageName}`,
    });
    assert.match(readStatus(install), /^State=ready\r?$/m);
    assert.deepEqual(fs.readFileSync(install.exe), original);
    assert.equal(fs.readdirSync(install.updates).some((name) => name.startsWith("self-test-")), false);

    runWorker(install, "Apply", { startParent: true, expectedExitCode: acknowledge ? 0 : 1 });
    assert.match(fs.readFileSync(childMarker, "utf8"), /^\d+$/u, "the test candidate actually started");
    assert.match(readStatus(install), acknowledge ? /^State=current\r?$/m : /^State=error\r?$/m);
    if (acknowledge) assert.doesNotMatch(readStatus(install), /^Facts=/m);
    else assert.match(readStatus(install), /^Facts=stage=update-rollback\|.*target=1\.10\.0/m);
    assert.deepEqual(fs.readFileSync(install.exe), acknowledge ? candidate : original);
    assert.equal(fs.existsSync(path.join(install.updates, "pending.json")), false);
  }
});

function writeJournal(file, nonce, previous, candidate) {
  writeJson(file, {
    schema: 1,
    nonce,
    previousVersion: "1.9.0",
    previousSha256: sha256(previous),
    version: "1.10.0",
    sha256: sha256(candidate),
  });
}

test("Recover rolls back pending replacement without a network or changes to other files", windows, (t) => {
  const install = createInstall(t);
  const previous = Buffer.from("previous executable fixture");
  const candidate = Buffer.from("candidate executable fixture");
  const nonce = "b".repeat(32);
  const journal = path.join(install.updates, "pending.json");
  const backup = path.join(install.updates, "previous.exe");
  const userFixture = path.join(install.root, "recording-fixture.txt");
  fs.writeFileSync(userFixture, "Unrelated user file");

  for (const current of [previous, candidate, null]) {
    if (current) fs.writeFileSync(install.exe, current);
    else fs.unlinkSync(install.exe);
    fs.writeFileSync(backup, previous);
    writeJournal(journal, nonce, previous, candidate);
    runWorker(install, "Recover");
    assert.match(readStatus(install), /^Facts=stage=update-rollback\|.*target=1\.10\.0/m);
    assert.deepEqual(fs.readFileSync(install.exe), previous);
    assert.equal(fs.existsSync(journal), false);
    assert.equal(fs.existsSync(backup), false);
  }
  assert.equal(fs.readFileSync(userFixture, "utf8"), "Unrelated user file");

  fs.writeFileSync(install.exe, candidate);
  fs.writeFileSync(backup, previous);
  writeJournal(journal, nonce, previous, candidate);
  fs.writeFileSync(path.join(install.updates, `committed-${nonce}.txt`), sha256(candidate));
  runWorker(install, "Recover");
  assert.deepEqual(fs.readFileSync(install.exe), candidate);
  assert.equal(fs.existsSync(journal), false);
});

test("Recover retains a damaged transaction for repair", windows, (t) => {
  const install = createInstall(t);
  const previous = Buffer.from("previous executable fixture");
  const candidate = Buffer.from("candidate executable fixture");
  const journal = path.join(install.updates, "pending.json");
  const backup = path.join(install.updates, "previous.exe");
  fs.writeFileSync(install.exe, candidate);
  fs.writeFileSync(backup, "corrupt backup");
  writeJournal(journal, "e".repeat(32), previous, candidate);

  runWorker(install, "Recover", { expectedExitCode: 1 });
  assert.match(readStatus(install), /^State=error\r?$/m);
  assert.deepEqual(fs.readFileSync(install.exe), candidate);
  assert.equal(fs.readFileSync(backup, "utf8"), "corrupt backup");
  assert.equal(fs.existsSync(journal), true);
});

test("Recover leaves the active worker's journal and executable alone", windows, (t) => {
  const install = createInstall(t);
  const previous = Buffer.from("previous executable fixture");
  const candidate = Buffer.from("candidate executable fixture");
  const journal = path.join(install.updates, "pending.json");
  fs.writeFileSync(install.exe, candidate);
  fs.writeFileSync(path.join(install.updates, "previous.exe"), previous);
  writeJournal(journal, "a".repeat(32), previous, candidate);

  runWorker(install, "Recover", { holdLock: true, expectedExitCode: 2 });
  assert.deepEqual(fs.readFileSync(install.exe), candidate);
  assert.equal(fs.existsSync(journal), true);
  assert.equal(fs.existsSync(path.join(install.updates, "status.ini")), false);
});
