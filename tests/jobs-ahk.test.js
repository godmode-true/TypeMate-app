const { test } = require("node:test");
const {
  api,
  assert,
  childProcess,
  config,
  fs,
  os,
  path,
} = require("./helpers");
const { readJobManagerSource, jobManagerPartNames } = require("./lib/job-manager-source");
const { readAppControllerSource, appControllerPartNames } = require("./lib/app-controller-source");

test("transcription resumes after the last committed chunk including silence", (t) => {
  if (process.platform !== "win32") return t.skip("Windows PowerShell is required");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-sona-checkpoint-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const file = path.join(dir, "checkpoint.ps1");
  const source = fs.readFileSync(path.join(__dirname, "../includes/job_manager/transcription_scripts.ahk"), "utf8");
  const script = source.slice(source.indexOf("$ErrorActionPreference = 'Stop'"), source.indexOf('\n)"'));
  const scriptPath = path.join(dir, "transcription.ps1");
  fs.writeFileSync(scriptPath, "\uFEFF" + script, "utf8");
  const body = [
    "$ErrorActionPreference = 'Stop'",
    "$utf8 = [Text.UTF8Encoding]::new($false)",
    "$rawPath = Join-Path $PSScriptRoot 'transcript.sona.txt'",
    "$tokens = $null; $errors = $null",
    "$parsed = [System.Management.Automation.Language.Parser]::ParseFile($args[0], [ref]$tokens, [ref]$errors)",
    "$required = @('Format-Invariant', 'Parse-SonaTime', 'Get-RawLastEndSecond', 'Save-SonaCheckpoint', 'Restore-SonaCheckpoint')",
    "$scripts = $parsed.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $required }, $false)",
    "if ($scripts.Count -ne $required.Length -or $errors.Count -ne 0) { throw 'Invalid production worker script' }",
    "foreach ($entry in $scripts) { . ([scriptblock]::Create($entry.Extent.Text)) }",
    "[IO.File]::WriteAllText($rawPath, '', $utf8)",
    "Save-SonaCheckpoint 0",
    "Save-SonaCheckpoint 30",
    "if ((Restore-SonaCheckpoint) -ne 30) { throw 'Silent chunk was lost' }",
    "$line = '[00:00:30.000 --> 00:00:35.500] Текст'",
    "[IO.File]::AppendAllText($rawPath, $line, $utf8)",
    "Save-SonaCheckpoint 60",
    "[IO.File]::AppendAllText($rawPath, '[00:01:00.000 --> 00:01:03.000] Незавершённый фрагмент', $utf8)",
    "if ((Restore-SonaCheckpoint) -ne 60) { throw 'Chunk offset was lost' }",
    "if ([IO.File]::ReadAllText($rawPath, $utf8) -cne $line) { throw 'Uncommitted bytes were kept' }",
    "[IO.File]::WriteAllText($rawPath, '', $utf8)",
    "if ((Restore-SonaCheckpoint) -ne 0) { throw 'A short raw file was accepted' }",
    "[IO.File]::Delete($rawPath + '.checkpoint')",
    "[IO.File]::WriteAllText($rawPath, $line, $utf8)",
    "if ((Restore-SonaCheckpoint) -ne 35.5) { throw 'Legacy resume was lost' }",
  ].join("\r\n");
  fs.writeFileSync(file, "\uFEFF" + body, "utf8");
  const run = childProcess.spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", file, scriptPath,
  ], { windowsHide: true, timeout: 10000, encoding: "utf8" });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("Whisper rechecks a timed short reply loop and keeps the adjacent cues", (t) => {
  if (process.platform !== "win32") return t.skip("Windows PowerShell is required");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-sona-reply-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const source = fs.readFileSync(path.join(__dirname, "../includes/job_manager/transcription_scripts.ahk"), "utf8");
  const script = path.join(dir, "transcription.ps1");
  fs.writeFileSync(script, "\uFEFF" + source.slice(source.indexOf("$ErrorActionPreference = 'Stop'"), source.indexOf('\n)"')), "utf8");
  const file = path.join(dir, "retry.ps1");
  const body = String.raw`
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
$rawPath = Join-Path $PSScriptRoot 'transcript.sona.txt'
$originalPath = Join-Path $PSScriptRoot 'original.out'
$audio = Join-Path $PSScriptRoot 'sample.wav'
$ffmpeg = 'ffmpeg'
$script:attempts = 0
$script:accept = $true
$script:TranscriptionProgressFloor = 30
$tokens = $null
$errors = $null
$parsed = [System.Management.Automation.Language.Parser]::ParseFile($args[0], [ref]$tokens, [ref]$errors)
if ($errors.Count -ne 0) { throw ($errors -join [Environment]::NewLine) }
foreach ($entry in $parsed.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]}, $false)) {
    . ([scriptblock]::Create($entry.Extent.Text))
}
function Write-Log($message) {}
function Write-ProgressState($percent, $message) {}
function Invoke-Tool($program, $arguments, $outPath, $errPath) {
    [IO.File]::WriteAllText($arguments[-1], '')
    return 0
}
function Invoke-SonaAudio($wavPath, $outPath, $errPath, $label, $useMemoryPrompt) {
    $script:attempts++
    $script:usedPrompt = $useMemoryPrompt
    $lines = if ($script:accept) {
        '[00:00:05.000 --> 00:00:07.000] Пересечение с началом'
        '[00:00:07.000 --> 00:00:10.000] Пошли в магазин за новыми линзами.'
        '[00:00:10.000 --> 00:00:13.000] Мне проверили зрение, получилось минус 3,25 диоптрии.'
        '[00:00:13.000 --> 00:00:15.000] Пересечение с концом'
    } else {
        '[00:00:07.000 --> 00:00:11.000] Угу.'
        '[00:00:11.000 --> 00:00:13.000] Да.'
    }
    [IO.File]::WriteAllLines($outPath, [string[]]$lines, $utf8)
    return @{ ok = $true }
}
$original = @(
    '[00:00:07.000 --> 00:00:07.400] Угу.'
    '[00:00:09.000 --> 00:00:10.000] Я не согласен.'
    foreach ($i in 10..17) {
        '[' + (Format-SonaTime $i) + ' --> ' + (Format-SonaTime ($i + 1)) + '] Угу.[_TT_50]'
    }
    '[00:00:18.000 --> 00:00:19.000] Да, да.'
)
[IO.File]::WriteAllLines($originalPath, [string[]]$original, $utf8)
$baseline = Convert-ChunkOutput $originalPath 120
$baselineText = [IO.File]::ReadAllText($rawPath, $utf8)
[IO.File]::Delete($rawPath)
$repaired = Convert-ChunkOutput $originalPath 120 $audio 20
$expected = @($original[0], $original[1], $original[2],
    '[00:00:11.000 --> 00:00:14.000] Пошли в магазин за новыми линзами.',
    '[00:00:14.000 --> 00:00:17.000] Мне проверили зрение, получилось минус 3,25 диоптрии.',
    $original[9], $original[10]) -replace '^\[00:00:', '[00:02:' -replace ' --> 00:00:', ' --> 00:02:'
$actual = Get-Content -LiteralPath $rawPath -Encoding UTF8
if (($actual -join '|') -cne ($expected -join '|')) { throw ('Wrong repaired cues: ' + ($actual -join '|')) }
if ($repaired.converted -ne $expected.Count -or $script:attempts -ne 1 -or $script:usedPrompt) { throw 'Unexpected retry' }
[IO.File]::Delete($rawPath)
$script:accept = $false
$null = Convert-ChunkOutput $originalPath 120 $audio 20
if ([IO.File]::ReadAllText($rawPath, $utf8) -cne $baselineText) { throw 'Weak retry replaced the original' }
$control = @(Read-SonaCues $originalPath)
$control[4].start += 0.2
if (@(Find-SonaShortReplyLoops $control).Count -ne 0) { throw 'Irregular short replies triggered recovery' }
$control = @(Read-SonaCues $originalPath)
foreach ($cue in $control) { $cue.text = 'Да.' }
if (@(Find-SonaShortReplyLoops $control).Count -ne 0) { throw 'Spoken yes replies triggered recovery' }
`;
  fs.writeFileSync(file, "\uFEFF" + body, "utf8");
  const run = childProcess.spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", file, script,
  ], { windowsHide: true, timeout: 15000, encoding: "utf8" });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("re-setup keeps the old recording when the replacement cannot copy its subtitles", (t) => {
  const ahk = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-replace-recording-"));
  t.after(() => fs.rmSync(scratch, { recursive: true, force: true }));
  const script = path.join(scratch, "replace.ahk");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(__dirname, "../includes/app_util.ahk")}
${readJobManagerSource()}
class AppPaths {
    static UserDataDir() => A_ScriptDir
    static UserDataFile(name) => A_ScriptDir "\" name
    static JobsDir() => A_ScriptDir "\jobs"
}
class ThemedDialog {
    static Confirm(*) => true
}
class TranscriptionSetupDialog {
    static siblingNote := "existing SRT"
    static reuseShown := false
    static Prompt(fileName, defaults, sourcePath, note) {
        this.reuseShown := !!InStr(note, this.siblingNote)
        return {topic: ""}
    }
}
class TranscriptMediaDuration {
    static Read(*) => 0
}
class Fixture extends JobManager {
    static deleteCalled := false
    static previousId := "20260101-010101-old"
    static replacementId := "20260101-010102-new"
    static FindJobIdForSourcePath(*) => this.previousId
    static JobById(id) => { id: id, dir: this.JobDir(id) }
    static MakeJobId(*) => this.replacementId
    static SourceMatchesStoredMedia(*) => true
    static DefaultTranscriptionSetup() => {}
    static SubtitleSidecarOwnershipRecord(*) => A_Args[1] = "owned" ? {} : false
    static AppendJobToPipelineQueue(*) => true
    static PublishState() => true
    static EnsureJobPoster(*) => true
    static PipelineOccupantJobId() => ""
    static StartTranscription(*) => true
    static DeleteJob(id) {
        this.deleteCalled := true
        if !FileExist(this.JobInfoPath(this.replacementId))
            throw Error("The replacement had no metadata when deletion started.")
        return {ok: true}
    }
}
try {
    media := A_ScriptDir "\sample.mp4"
    subtitle := A_ScriptDir "\sample.srt"
    FileAppend("test media", media, "UTF-8")
    cue := "1" Chr(10) "00:00:00,000 --> 00:00:02,000" Chr(10)
    body := A_Args[1] = "empty" ? "" : A_Args[1] = "invalid" ? "test subtitle"
        : A_Args[1] = "gap" ? cue JobManager.subtitleGapPlaceholderText : cue "2026"
    FileAppend(body, subtitle, "UTF-8")
    DirCreate(Fixture.JobDir(Fixture.previousId))
    repeated := Fixture.CreateFromPath(media, true)
    if !repeated.ok || Fixture.deleteCalled || DirExist(Fixture.JobDir(Fixture.replacementId))
        throw Error("A repeated quick launch replaced a working job.")
    handle := 0
    if A_Args[1] = "locked" {
        handle := DllCall("CreateFileW", "Str", subtitle, "UInt", 0x80000000, "UInt", 0,
            "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
        if handle = -1
            throw OSError()
    }
    try result := Fixture.CreateFromPath(media)
    finally {
        if handle
            DllCall("CloseHandle", "Ptr", handle)
    }
    if TranscriptionSetupDialog.reuseShown != (A_Args[1] != "owned")
        throw Error("The setup notice must match the sidecar that TypeMate will try to use.")
    if A_Args[1] ~= "^(locked|empty|invalid|gap)$" {
        if result.ok || Fixture.deleteCalled || DirExist(Fixture.JobDir(Fixture.replacementId))
            throw Error("A failed copy published the replacement or removed the previous recording.")
    } else {
        copied := FileExist(Fixture.JobDir(Fixture.replacementId) "\sample.srt") != ""
        if !result.ok || !Fixture.deleteCalled || copied != (A_Args[1] = "external")
            throw Error(result.message)
    }
    ExitApp(0)
} catch as err {
    FileAppend(err.Message Chr(10) err.Stack, "**", "UTF-8")
    ExitApp(1)
}
`);
  for (const mode of ["locked", "empty", "invalid", "gap", "external", "owned"]) {
    const cwd = path.join(scratch, mode);
    fs.mkdirSync(cwd);
    const runScript = path.join(cwd, "replace.ahk");
    fs.copyFileSync(script, runScript);
    const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", runScript, mode], { encoding: "utf8", timeout: 10_000, windowsHide: true });
    assert.ifError(result.error);
    assert.equal(result.status, 0, mode + ": " + (result.stderr || result.stdout));
  }
});

const dashboardIncludesDir = path.resolve(__dirname, "../includes");

test("optional topic keeps the audio switch and prepared ensemble SRT is imported once with intact gaps", (t) => {
  const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-ensemble-"));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const script = path.join(directory, "import.ahk");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off
#Include ${path.join(dashboardIncludesDir, "app_util.ahk")}
#Include ${path.join(dashboardIncludesDir, "app_paths.ahk")}
#Include ${path.join(dashboardIncludesDir, "transcription_setup_dialog.ahk")}
#Include ${path.join(dashboardIncludesDir, "name_input_dialog.ahk")}
${readJobManagerSource()}
Fail(message) {
    FileAppend(message Chr(10), "*", "UTF-8")
    ExitApp(1)
}
OnError((err, mode) => Fail(err.Message " at line " err.Line))
AppPaths.selfTestRoot := A_ScriptDir
state := {result:"", topic:"", enhanceAudioEnabled:true}
TranscriptionSetupDialog.OnMessage(state, "", "start||0")
if state.result != "start" || state.topic != "" || state.enhanceAudioEnabled
    Fail("Blank topic must not create a category or reset audio settings")
cfg := A_ScriptDir "\Local\TypeMate\Recognition"
DirCreate(cfg)
EnvSet("TYPEMATE_SONA_LANGUAGE","ru")
if IsObject(JobManager.LocalEnsembleConfig())
    Fail("An unconfigured machine must keep its previous engine")
for k,v in Map("Enabled",1,"Python",A_AhkPath,"Worker",A_ScriptFullPath)
    IniWrite(v,cfg "\ensemble.ini","Ensemble",k)
if !IsObject(JobManager.LocalEnsembleConfig()) || IsObject(JobManager.LocalEnsembleConfig(true))
    Fail("Resuming a checkpoint must not switch engines")
DirCreate(AppPaths.UserDataDir())
FileAppend("названье => название" Chr(10), JobManager.TranscriptAutocorrectRulesPath(), "UTF-8")
if TranscriptionSetupDialog.OfferTopic({topic:""}) || !TranscriptionSetupDialog.OfferTopic({topic:"Preset"})
    Fail("The general dictionary should need no input, but a preset must remain visible")
FileAppend(";#group id=test lemma=Phone topics=Phones" Chr(10) "фон => Phone" Chr(10) ";#endgroup" Chr(10),
    JobManager.TranscriptAutocorrectRulesPath(), "UTF-8")
JobManager.transcriptAutocorrectEntriesCache := ""
if !TranscriptionSetupDialog.OfferTopic({topic:""})
    Fail("A topic-filtered dictionary must still offer the selector")
EnvSet("TYPEMATE_SONA_LANGUAGE","en")
if IsObject(JobManager.LocalEnsembleConfig())
    Fail("The Russian pipeline must not process other languages")
job := {id: "20261212-123456", name: "fixture", mediaBaseName: "fixture"}
job.dir := JobManager.JobDir(job.id)
DirCreate(job.dir)
raw := JobManager.SonaRawPath(job)
nl := Chr(10)
first := "1" nl "00:00:01,100 --> 00:00:02,700" nl "Слова," nl "продолжение." nl
second := "2" nl "00:00:35,000 --> 00:00:36,000" nl "Да." nl
header := "#TypeMate-ensemble-v1 2" nl
for invalid in [first,first nl StrReplace(second,"35,000","01,400"),first nl StrReplace(second,"35,000","77,000")] {
    JobManager.WriteTextAtomic(raw,header invalid)
    if JobManager.ImportSonaOutput(job) || JobManager.SubtitlePathForJob(job) != ""
        Fail("Truncated, overlapping or malformed transcript was published")
}
JobManager.WriteTextAtomic(raw,header first nl second)
if !JobManager.ImportSonaOutput(job) || JobManager.ReadProgress(job).status != "ready"
    Fail("Valid ensemble SRT was not published")
if !JobManager.RefreshPreparedSubtitle(job)
    Fail("Already prepared subtitles must not be cleaned twice")
actual := FileRead(JobManager.SubtitlePathForJob(job), "UTF-8")
if StrReplace(actual,Chr(13),"") !== first nl second
    Fail("Line breaks, a short reply or a real silence changed on import")
ExitApp(0)
`, "utf8");
  const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { windowsHide: true, cwd: directory, encoding: "utf8", timeout: 15_000 });
  assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
});

test("upgrading a ready transcription merges defaults and refreshes its SRT while keeping the working TXT", (t) => {
  const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-prepared-subtitle-"));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const script = path.join(directory, "update.ahk");
  fs.writeFileSync(path.join(directory, "defaults.txt"), "оффлайн => офлайн\t[i,w,p]\nтоже самое => то же самое\t[i,w,p]\n");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off
#Include ${path.join(dashboardIncludesDir, "app_util.ahk")}
${readJobManagerSource()}
class AppPaths {
    static UserDataDir() => A_ScriptDir
    static UserDataFile(name) => A_ScriptDir "\" name
    static JobsDir() => A_ScriptDir "\jobs"
    static TranscriptAutocorrectDefaultsPath() => A_ScriptDir "\defaults.txt"
}
class Fixture extends JobManager {
    static published := false
    static synced := false
    static processing := false
    static IsJobRunning(*) => this.processing
    static IsJobPolishRunning(*) => false
    static HasPolishCheckpoint(*) => false
    static PublishState() => this.published := true
    static SyncSubtitleSidecars(*) => this.synced := true
}
Fail(message) {
    FileAppend(message Chr(10), "*", "UTF-8")
    ExitApp(1)
}
OnError((err, mode) => Fail(err.Message " at line " err.Line))
FileAppend("оффлайн => очно" Chr(9) "[i,w,p]" Chr(10), Fixture.TranscriptAutocorrectRulesPath(), "UTF-8")
job := { id: Fixture.MakeJobId("fixture"), mediaBaseName: "fixture", name: "fixture", topic: "" }
job.dir := Fixture.JobDir(job.id)
DirCreate(job.dir)
IniWrite("ready", Fixture.JobInfoPath(job.id), "Job", "status")
subtitle := job.dir "\fixture.srt"
workingTxt := job.dir "\fixture.txt"
FileAppend("ручной текст", workingTxt, "UTF-8")
initial := "7" Chr(10) "00:00:01,000 --> 00:00:02,000" Chr(10) "Оффлайн тоже самое и чтото ещё." Chr(10)
FileAppend(initial, subtitle, "UTF-8")
if !Fixture.RefreshPreparedSubtitle(job) || FileRead(subtitle, "UTF-8") !== initial
    Fail("An external subtitle was changed.")
FileAppend("source", Fixture.SonaRawPath(job), "UTF-8")
Fixture.processing := true
if Fixture.RefreshPreparedSubtitle(job) || FileRead(subtitle, "UTF-8") !== initial
    Fail("A running transcription was changed.")
Fixture.processing := false
if !Fixture.RefreshPreparedSubtitle(job)
    Fail("The existing subtitle was not prepared.")
expected := StrReplace(initial, "Оффлайн тоже самое и чтото", "Очно то же самое и что-то")
if (FileRead(subtitle, "UTF-8") !== expected || FileRead(workingTxt, "UTF-8") !== "ручной текст")
    Fail("The update ignored a user override, missed a correction, or changed the TXT.")
if !Fixture.published || !Fixture.synced || !FileExist(Fixture.VSCodeSubtitleReloadRequestPath())
    Fail("The updated subtitle was not published to the live editor and player.")
backups := []
loop files subtitle ".before-preparation-update.*.bak", "F"
    backups.Push(A_LoopFileFullPath)
if (backups.Length != 1 || FileRead(backups[1], "UTF-8") !== initial)
    Fail("The original subtitle was not backed up.")
FileAppend("последующая ручная правка", subtitle, "UTF-8")
if !Fixture.RefreshPreparedSubtitle(job) || !InStr(FileRead(subtitle, "UTF-8"), "последующая ручная правка")
    Fail("The migration reapplied to a completed job.")
ExitApp(0)
`, "utf8");
  const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { windowsHide: true, cwd: directory, encoding: "utf8", timeout: 15_000 });
  assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
});

function readDashboardCore() {
  return ["dashboard.ahk", "dashboard_bridge.ahk", "dashboard_panels.ahk"]
    .map((name) => fs.readFileSync(path.join(dashboardIncludesDir, name), "utf8"))
    .join("\n");
}

const dashboardCssModules = [
  "dashboard_app_css_primitives.ahk",
  "dashboard_app_css_layout.ahk",
  "dashboard_app_css_hotstrings.ahk",
  "dashboard_app_css_settings.ahk",
  "dashboard_app_css_names.ahk",
  "dashboard_app_css_jobs.ahk",
  "dashboard_app_css_components.ahk",
  "dashboard_app_css_modals.ahk",
  "dashboard_app_css_hotkeys.ahk",
  "dashboard_app_css_controls.ahk",
  "dashboard_app_css_typography.ahk",
  "dashboard_app_css_alignment.ahk",
  "dashboard_app_css_motion.ahk",
  "dashboard_app_css_responsive.ahk",
  "dashboard_app_css.ahk",
];

const dashboardScriptModules = [
  "dashboard_script_bootstrap.ahk",
  "dashboard_script_select.ahk",
  "dashboard_script_shared.ahk",
  "dashboard_script_names.ahk",
  "dashboard_script_transcript.ahk",
  "dashboard_script_settings.ahk",
  "dashboard_script_jobs.ahk",
  "dashboard_script_ui.ahk",
  "dashboard_script_search_inputs.ahk",
  "dashboard_script_hotstrings.ahk",
  "dashboard_script_hotkeys.ahk",
  "dashboard_script_shell.ahk",
  "dashboard_script_runtime.ahk",
  "dashboard_script.ahk",
];

function readDashboardSources() {
  return [
    "dashboard.ahk",
    "dashboard_bridge.ahk",
    "dashboard_panels.ahk",
    "dashboard_shell.ahk",
    ...dashboardCssModules,
    ...dashboardScriptModules,
  ]
    .map((name) => fs.readFileSync(path.join(dashboardIncludesDir, name), "utf8"))
    .join("\n");
}

test("hidden WebView startup leaves memory for typing on constrained machines", {
  skip: process.platform !== "win32" || !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
}, () => {
  const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-preload-"));
  const script = path.join(temporary, "memory.ahk");
  try {
    fs.writeFileSync(script, `#Requires AutoHotkey v2
#Warn VarUnset, Off
#Include ${path.join(dashboardIncludesDir, "app_launch.ahk")}
gibibyte := 1024 ** 3
if AppBootstrap.HasWebViewPreloadCapacity(8 * gibibyte, 4 * gibibyte)
    ExitApp(1)
if AppBootstrap.HasWebViewPreloadCapacity(32 * gibibyte, 2 * gibibyte)
    ExitApp(2)
if !AppBootstrap.HasWebViewPreloadCapacity(16 * gibibyte, 5 * gibibyte)
    ExitApp(3)
ExitApp(0)
`, "utf8");
    const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { windowsHide: true, encoding: "utf8", timeout: 10_000 });
    assert.equal(result.status, 0, result.stderr || result.stdout || "WebView startup used the wrong memory policy");
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
});

test("dashboard keeps the active media card first without changing the remaining order", () => {
  const source = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_script_jobs.ahk"),
    "utf8",
  );
  const helperStart = source.indexOf("function orderJobsWithActiveFirst(jobs)");
  const helperEnd = source.indexOf("function renderJobList(jobs)", helperStart);

  assert.ok(helperStart >= 0 && helperEnd > helperStart);
  const helperSource = source.slice(helperStart, helperEnd);
  const orderJobsWithActiveFirst = new Function(
    `${helperSource}\nreturn orderJobsWithActiveFirst;`,
  )();
  const jobs = [
    { id: "newest", isActive: false },
    { id: "active", isActive: true },
    { id: "older", isActive: false },
  ];

  assert.deepEqual(
    orderJobsWithActiveFirst(jobs).map((job) => job.id),
    ["active", "newest", "older"],
  );
  assert.deepEqual(
    jobs.map((job) => job.id),
    ["newest", "active", "older"],
  );
});

test("dashboard Toggle hides a visible window even when it is not focused", () => {
  const dashboardSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard.ahk"), "utf8");
  const toggleStart = dashboardSource.indexOf("    static Toggle()");
  const toggleEnd = dashboardSource.indexOf("    static Open(", toggleStart);
  const toggleSource = dashboardSource.slice(toggleStart, toggleEnd);

  assert.ok(toggleStart >= 0 && toggleEnd > toggleStart);
  assert.match(toggleSource, /isOpen\s*:=\s*hwnd && this\.isVisible && this\.IsWindowActuallyVisible\(hwnd\)/u);
  assert.match(toggleSource, /if isOpen \{[\s\S]*?this\.Hide\(true\)/u);
  assert.match(toggleSource, /this\.QueueHide\(\)/u);
  assert.doesNotMatch(toggleSource, /if WinActive\("ahk_id " hwnd\)/u);
  assert.doesNotMatch(toggleSource, /else\s*\r?\n\s*this\.Open\(referenceHwnd\)/u);
  assert.match(dashboardSource, /static OnClose\(guiObj\) \{\s*\r?\n\s*this\.Hide\(true\)/u);
  assert.match(dashboardSource, /reason != "close" && reason != "toggle" && reason != "queued"/u);
  const showStart = dashboardSource.indexOf("    static Show(");
  const showEnd = dashboardSource.indexOf("    static SuspendVlcAfterShow", showStart);
  assert.ok(showStart >= 0 && showEnd > showStart);
  assert.doesNotMatch(dashboardSource.slice(showStart, showEnd), /JobSummariesJson\(/u);
  assert.match(dashboardSource, /static QueueHide\(\)/u);
  assert.match(dashboardSource, /if this\.pendingHide \{[\s\S]*?ObjBindMethod\(this,\s*"RequestHide",\s*"queued"\)/u);
});

test("dashboard Show wiring keeps delegates, shell host, and progress summary", () => {
  const typeMateSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const dashboardSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_bridge.ahk"), "utf8");
  const panelsSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_panels.ahk"), "utf8");

  const panelsIndex = typeMateSource.indexOf("#Include includes\\dashboard_panels.ahk");
  const bridgeIndex = typeMateSource.indexOf("#Include includes\\dashboard_bridge.ahk");
  const dashboardIndex = typeMateSource.indexOf("#Include includes\\dashboard.ahk");
  const sageIndex = typeMateSource.indexOf("#Include includes\\sage_setup.ahk");
  assert.ok(panelsIndex >= 0 && bridgeIndex > panelsIndex && dashboardIndex > bridgeIndex);
  assert.ok(sageIndex > dashboardIndex);

  const sageSetupSource = fs.readFileSync(path.join(dashboardIncludesDir, "sage_setup.ahk"), "utf8");
  const jobsSource = readJobManagerSource();
  const installSageScriptSource = fs.readFileSync(path.resolve(__dirname, "../scripts/install-sage-deps.ps1"), "utf8");
  assert.match(sageSetupSource, /static StartSetup\(/u);
  assert.match(sageSetupSource, /install-sage-deps\.ps1/u);
  assert.match(sageSetupSource, /ResolveProgressMessage\(/u);
  assert.match(sageSetupSource, /ReadyMarkerExists\(/u);
  assert.match(sageSetupSource, /ReadProgressRaw\(/u);
  assert.doesNotMatch(sageSetupSource, /return raw\r?\n    \}\r?\n\r?\n    static ResolveProgressMessage/su);
  assert.match(sageSetupSource, /progress\.status = "complete"/u);
  assert.doesNotMatch(sageSetupSource, /WriteProgress\("failed", 100, message/u);
  assert.match(installSageScriptSource, /messageKey/u);
  assert.doesNotMatch(installSageScriptSource, /Write-TypeMateProgress[^\n]*[А-Яа-яЁё]/u);
  assert.match(bridgeSource, /StartSageSetup\(/u);
  assert.match(bridgeSource, /SageSetup\.ProgressSummary\(/u);

  assert.match(dashboardSource, /static GlobalProgressSummary\([\s\S]*?return DashboardBridge\.GlobalProgressSummary/u);
  assert.match(
    dashboardSource,
    /static SummaryField\([\s\S]*?return DashboardBridge\.SummaryField\(summary, propertyName, defaultValue\)/u,
  );
  assert.doesNotMatch(panelsSource, /DashboardBridge\.SummaryField\(/u);
  assert.match(dashboardSource, /static DependencyStatuses\(\)[\s\S]*?return DashboardPanels\.DependencyStatuses\(\)/u);
  assert.match(dashboardSource, /static GlobalProgressHtml\(\)[\s\S]*?return DashboardPanels\.GlobalProgressHtml\(\)/u);
  assert.match(bridgeSource, /static GlobalProgressSummary\(/u);
  assert.match(bridgeSource, /DashboardBridge\.GlobalProgressSummary\(summary\)/u);
  assert.match(dashboardSource, /ObjBindMethod\(DashboardBridge, "OnWebMessage"\)/u);
  assert.match(dashboardSource, /this\.JobPanelHtml\(\)/u);
  assert.match(dashboardSource, /static EnsureDocumentReady\(\)[\s\S]*?dashboard\.html[\s\S]*?this\.window\.Navigate\(/u);
  assert.match(
    dashboardSource,
    /html := this\.Html\(\)[\s\S]*?FileOpen\(htmlPath, "w", "UTF-8-RAW"\)[\s\S]*?file\.Write\(html\)/u,
  );
  assert.doesNotMatch(dashboardSource, /FileAppend\(this\.Html\(\), htmlPath/u);
  assert.doesNotMatch(dashboardSource, /this\.window\.NavigateToString\(this\.Html\(\)\)/u);
  assert.match(dashboardSource, /static VSCodePanelHtml\(\)[\s\S]*?return DashboardPanels\.VSCodePanelHtml\(\)/u);
  assert.match(dashboardSource, /this\.VSCodePanelHtml\(\)/u);
  assert.match(panelsSource, /Dashboard\.GlobalProgressSummary\(\)/u);
  assert.doesNotMatch(panelsSource, /DashboardPanels\.GlobalProgressSummary\(/u);
  assert.doesNotMatch(panelsSource, /\bthis\b/u);
  assert.match(sageSetupSource, /RunPythonCapture\(/u);
  assert.match(sageSetupSource, /RunWithOutputWait/u);
  const sageSetupInit = sageSetupSource.slice(sageSetupSource.indexOf("static Init()"), sageSetupSource.indexOf("static InstallDir()"));
  const sageSetupFinalize = sageSetupSource.slice(sageSetupSource.indexOf("static FinalizeSetup"), sageSetupSource.indexOf("static ProgressSummary"));
  assert.doesNotMatch(sageSetupInit + sageSetupFinalize, /EnsureServerRunning|PolishPendingTranscriptsAfterSageReady/u);
  assert.match(sageSetupSource, /static EnsureServerRunning/u);
  assert.match(sageSetupSource, /--threads auto/u);
  assert.match(sageSetupSource, /ProcessSetPriority\("Normal", pid\)/u);
  assert.match(sageSetupSource, /sage-correction-client\.py/u);
  assert.match(sageSetupSource, /server\.endpoint\.json/u);
  assert.match(sageSetupSource, /server\.starting\.json/u);
  assert.match(sageSetupSource, /ReadStartingLock/u);
  assert.match(sageSetupSource, /starting\.Get\("pid", endpoint\.Get\("pid", 0\)\)/u);
  assert.doesNotMatch(sageSetupSource, /Win32_Process/u);
  assert.doesNotMatch(sageSetupSource, /--fast-model/u);
  assert.match(jobsSource, /static BuildProtectedTranscriptTerms/u);
  assert.match(jobsSource, /MaskProtectedTranscriptText/u);
  assert.doesNotMatch(jobsSource, /ranges\.Sort\(/u);
  assert.match(jobsSource, /candidate := i \+ A_Index/u);
  assert.doesNotMatch(sageSetupSource, /BuildProtectedTranscriptTerms\(\)/u);
  assert.doesNotMatch(sageSetupSource, /MaskProtectedTranscriptText/u);
  assert.match(sageSetupSource, /UTF-8-RAW/u);
  assert.match(sageSetupSource, /RunWithOutputWait\(command, tempDir, stderrPath, stderrPath\)/u);
  assert.match(sageSetupSource, /command := python " " this\.QuoteArg\(clientPath\)/u);
  assert.doesNotMatch(sageSetupSource, /cmd\.exe \/c .*--output/u);
  assert.match(sageSetupSource, /static StopServer/u);
  assert.match(installSageScriptSource, /python=\$venvPython/u);
  assert.match(installSageScriptSource, /\[IO\.File\]::Replace\(\$readyTemp, \$readyPath/u);
});

test("dashboard CSS modules compose the WebView stylesheet in section order", () => {
  const typeMateSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const aggregatorSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css.ahk"), "utf8");
  const composedSource = dashboardCssModules
    .map((name) => fs.readFileSync(path.join(dashboardIncludesDir, name), "utf8"))
    .join("\n");

  const primitivesIndex = typeMateSource.indexOf("#Include includes\\dashboard_app_css_primitives.ahk");
  const layoutIndex = typeMateSource.indexOf("#Include includes\\dashboard_app_css_layout.ahk");
  const aggregatorIndex = typeMateSource.indexOf("#Include includes\\dashboard_app_css.ahk");
  assert.ok(primitivesIndex >= 0 && layoutIndex > primitivesIndex && aggregatorIndex > layoutIndex);

  assert.match(aggregatorSource, /return DashboardAppCssPrimitives\.Part\(\)/u);
  assert.match(aggregatorSource, /\. DashboardAppCssLayout\.Part\(\)/u);
  assert.match(aggregatorSource, /\. DashboardAppCssTypography\.Part\(\)/u);
  assert.match(aggregatorSource, /\. DashboardAppCssAlignment\.Part\(\)/u);
  assert.match(aggregatorSource, /\. DashboardAppCssResponsive\.Part\(\)/u);
  assert.match(composedSource, /\.app \{/u);
  assert.match(composedSource, /\.hotstring-dashboard \{/u);
  assert.match(composedSource, /\.confirm-modal,/u);
  assert.match(composedSource, /@media \(max-width: 1180px\)/u);
  assert.match(composedSource, /\.vscode-settings-group-toggle-row \{[\s\S]*?display:\s*flex/u);
  assert.match(composedSource, /\.transcript-autocorrect-group-toggle-row \{[\s\S]*?display:\s*flex/u);
  assert.doesNotMatch(
    fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css_settings.ahk"), "utf8"),
    /\.vscode-settings-group-toggle-row\s*\{[^}]*display:\s*contents/u
  );
  assert.doesNotMatch(
    fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css_settings.ahk"), "utf8"),
    /\.transcript-autocorrect-group-toggle-row\s*\{[^}]*display:\s*contents/u
  );
  assert.doesNotMatch(
    fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css_alignment.ahk"), "utf8"),
    /\.vscode-settings-group-toggle-row[^{]*\{[^}]*display:\s*contents/u
  );
  assert.doesNotMatch(aggregatorSource, /\.app \{/u);
});

test("dashboard script modules compose the WebView client in panel order", () => {
  const typeMateSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const aggregatorSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script.ahk"), "utf8");
  const composedSource = dashboardScriptModules
    .map((name) => fs.readFileSync(path.join(dashboardIncludesDir, name), "utf8"))
    .join("\n");

  const bootstrapIndex = typeMateSource.indexOf("#Include includes\\dashboard_script_bootstrap.ahk");
  const aggregatorIndex = typeMateSource.indexOf("#Include includes\\dashboard_script.ahk");
  assert.ok(bootstrapIndex >= 0 && aggregatorIndex > bootstrapIndex);

  assert.match(
    aggregatorSource,
    /return UiWebView\.DragScrollScript\(\)[\s\S]*?\. DashboardScriptBootstrap\.Part\(\)/u,
  );
  assert.match(aggregatorSource, /\. DashboardScriptRuntime\.Part\(\)/u);
  assert.match(composedSource, /function renderJobList\(jobs\)/u);
  assert.match(composedSource, /function renderHotstringEntries\(\)/u);
  assert.match(composedSource, /chrome\.webview\.addEventListener\('message'/u);
  assert.doesNotMatch(aggregatorSource, /var categoryGrid =/u);
});

test("WebView dialogs use one shared outer padding token", () => {
  const uiWebViewSource = fs.readFileSync(path.resolve(__dirname, "../includes/ui_webview.ahk"), "utf8");
  const themedSource = fs.readFileSync(path.resolve(__dirname, "../includes/themed_dialog.ahk"), "utf8");
  const nameDialogSource = fs.readFileSync(path.resolve(__dirname, "../includes/name_input_dialog.ahk"), "utf8");
  const setupDialogSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/transcription_setup_dialog.ahk"),
    "utf8",
  );

  assert.match(uiWebViewSource, /--dialog-padding:\s*var\(--space-4\)/u);
  assert.match(themedSource, /UiWebView\.StylesForDialog\(\)/u);
  assert.match(themedSource, /ConfirmWebView/u);
  assert.match(themedSource, /CenterBounds/u);
  assert.match(themedSource, /NameInputDialog\.ShowPrepared/u);
  assert.match(uiWebViewSource, /padding:\s*var\(--dialog-padding\)/u);
  assert.match(nameDialogSource + setupDialogSource, /__DIALOG_TOKENS__/u);
  assert.match(nameDialogSource, /ShowPrepared\(dialog,\s*360,\s*\d+,\s*referenceHwnd,\s*state,\s*\(\) => this\.ApplyMeasuredWebViewLayout/u);
  assert.match(setupDialogSource, /static LayoutMetrics\(\)/u);
  assert.match(setupDialogSource, /this\.LayoutMetrics\(\)/u);
  assert.match(setupDialogSource, /ShowPrepared\(dialog, metrics\.windowWidth, metrics\.windowHeight, referenceHwnd, state/u);
  assert.match(setupDialogSource, /<div class='media-preview'>__PREVIEW_HTML__<\/div>/u);
  assert.match(setupDialogSource, /class='media-icon'/u);
  assert.match(setupDialogSource, /UiWebView\.ObserveDialogHeightScript\(\)/u);
  assert.match(setupDialogSource, /MediaActions\.ExtractVideoPoster\(sourcePath, previewPath/u);
  assert.match(setupDialogSource, /class='setup-hero'/u);
  assert.match(setupDialogSource, /class='setup-title'/u);
  assert.match(setupDialogSource, /form > \.dialog-actions/u);
  assert.match(setupDialogSource, /\.dialog-actions \{[\s\S]*?display: flex[\s\S]*?justify-content: flex-end/u);
  assert.match(setupDialogSource, /\.dialog-actions button \{[\s\S]*?flex: 0 0 auto[\s\S]*?padding: 0 14px/u);
  assert.doesNotMatch(setupDialogSource, /<footer>/u);
  assert.doesNotMatch(nameDialogSource + setupDialogSource, /padding:\s*18px 20px 17px/u);
});

test("dashboard action buttons use the participant dialog primary style", () => {
  const uiWebViewSource = fs.readFileSync(path.resolve(__dirname, "../includes/ui_webview.ahk"), "utf8");
  const dashboardCore = readDashboardCore();
  const dashboardSource = readDashboardSources();
  const sharedSource = uiWebViewSource + dashboardSource;

  assert.match(sharedSource, /--accent-border-soft:\s*rgba\(114, 224, 106, \.55\)/u);
  assert.match(
    sharedSource,
    /\.primary-button \{[\s\S]*?border:\s*1px solid var\(--accent-border-soft\)[\s\S]*?color:\s*var\(--text\)/u,
  );
  assert.match(
    sharedSource,
    /\.quick-key-badge \{[\s\S]*?border:\s*1px solid var\(--line-control\)[\s\S]*?background:\s*var\(--surface-input\)[\s\S]*?color:\s*var\(--muted\)/u,
  );
  assert.match(dashboardCore, /UiWebView\.FoundationCss\(\)/u);
  assert.match(dashboardCore, /DashboardAppCss\.Content\(\)/u);
  assert.match(
    dashboardSource,
    /\.tab kbd \{[^}]*border:\s*1px solid var\(--line-control\)[^}]*color:\s*var\(--muted\)/u,
  );
  assert.match(
    dashboardSource,
    /\.tab\.active kbd \{[^}]*color:\s*var\(--accent-text\)[^}]*border-color:\s*var\(--accent-border-soft\)/u,
  );
  assert.match(dashboardSource, /\.hotkey-capture kbd \{[^}]*color:\s*var\(--muted\)/u);
});

test("dashboard exposes VS Code settings in the requested menu order", () => {
  const dashboardSource = readDashboardSources();
  const navStart = dashboardSource.indexOf("<nav class='tabs'");
  const navEnd = dashboardSource.indexOf("</nav>", navStart);
  const nav = dashboardSource.slice(navStart, navEnd);
  const order = [
    "data-panel='jobPanel'",
    "data-panel='hotstringsPanel'",
    "data-panel='namesPanel'",
    "data-panel='mediaPanel'",
    "data-panel='vscodePanel'",
    "data-panel='hotkeysPanel'",
    "data-panel='dependenciesPanel'",
    "data-panel='settingsPanel'",
    "data-panel='archivePanel'",
  ];

  assert.doesNotMatch(nav, /data-panel='(?:quickStartPanel|helpPanel)'/u);
  let previous = -1;
  for (const marker of order) {
    const index = nav.indexOf(marker);
    assert.ok(index > previous, `${marker} should follow the previous dashboard item`);
    previous = index;
  }

  assert.match(nav, /data-panel='jobPanel'[\s\S]*?<span class='tab-label'>Записи<\/span>/u);
  assert.match(
    nav,
    /class='tab active'[\s\S]*?data-panel='jobPanel'[\s\S]*?<span class='tab-label'>Записи<\/span>/u,
  );
  for (const panel of ["hotstringsPanel", "namesPanel"]) {
    assert.ok(nav.includes("class='tab' type='button' data-panel='" + panel + "'"));
    assert.ok(dashboardSource.includes("class='panel is-hidden' id='" + panel + "'"));
  }
  assert.doesNotMatch(dashboardSource, /data-feature(?:-indicator)?='(?:hotstrings|names)'/u);
  assert.match(dashboardSource, /<div class='panel' id='jobPanel'/u);
  assert.match(nav, /data-panel='vscodePanel'[^>]*data-shortcut='5'/u);
  assert.match(nav, /data-panel='dependenciesPanel'[\s\S]*?<span class='tab-label'>Компоненты<\/span>/u);
  assert.match(dashboardSource, /id='vscodePanel'/u);
  assert.match(dashboardSource, /__VSCODE_SETTINGS_HTML__/u);
  assert.match(dashboardSource, /vscodeSettingText\|/u);
  assert.match(dashboardSource, /VSCodeExtensionSettings\.ColorSettings\(\)/u);
  assert.match(dashboardSource, /vscode-setting-color/u);
  assert.match(dashboardSource, /vscode-settings-group/u);
  assert.match(dashboardSource, /vscodeSettingsSearch/u);
  assert.match(dashboardSource, /filterVSCodeSettings/u);
  assert.match(dashboardSource, /hotstringHintStatusBarEnabled/u);
  assert.match(dashboardSource, /hotstringHintEditorBadgeEnabled/u);
  assert.match(dashboardSource, /hotstringHintMinPrefixLength/u);
  assert.match(dashboardSource, /hotstringHintBadgeMaxMatches/u);
  assert.match(dashboardSource, /sageBatchSize/u);
  assert.match(dashboardSource, /vscodeSettingNumber\|/u);
  assert.match(dashboardSource, /action !== 'sync'/u);
  assert.match(dashboardSource, /repeatedWordIgnorePairs/u);
  assert.match(dashboardSource, /sageCorrectionIgnoreWords/u);
  assert.match(dashboardSource, /capitalizationExceptions/u);
  assert.match(dashboardSource, /openAcceptedWordsFile/u);
  assert.match(dashboardSource, /vkBE:\s*'\.'/u);
  assert.match(dashboardSource, /vkBF:\s*'\/'/u);
  assert.match(dashboardSource, /event\.code === 'Period'[\s\S]*?return 'vkBE'/u);
  assert.match(dashboardSource, /event\.code === 'Slash'[\s\S]*?return 'vkBF'/u);
  assert.match(dashboardSource, /class='hotkey-description'>__DESCRIPTION__<\/div>/u);
  assert.match(dashboardSource, /class="hotkey-description">/u);
  assert.match(dashboardSource, /\.hotkey-description/u);
  assert.match(dashboardSource, /data-shortcut='0'/u);
  assert.match(dashboardSource, /PipelineSettings\.ResetToDefaults\(\)/u);
  assert.match(dashboardSource, /pipelineEnhanceAudio:\s*false/u);

  const vscodeSetupSource = fs.readFileSync(path.resolve(__dirname, "../includes/vscode_extension_setup.ahk"), "utf8");
  assert.match(vscodeSetupSource, /typemate\.sageCheckScope/u);
  assert.match(vscodeSetupSource, /id: "staffSpeakerLabelColor"/u);
  assert.match(vscodeSetupSource, /id: "duplicateSpeakerParagraphFillColor"/u);
  assert.match(
    vscodeSetupSource,
    /static VsixPath\(\)[\s\S]*?resources\\vscode\\typemate-vscode\.vsix[\s\S]*?RuntimeFile\("vscode-extension\\typemate-vscode\.vsix"\)[\s\S]*?bestTime/u,
  );
  assert.match(vscodeSetupSource, /static RefreshRuntimeVsix\(/u);
  assert.match(vscodeSetupSource, /RemoveOldExtensionVersions\(\) \|\| cleanupChanged/u);
  const doubleSpaceMatches = vscodeSetupSource.match(/id: "doubleSpaceCommaEnabled"/g) || [];
  assert.equal(doubleSpaceMatches.length, 1);
  const acceptedWordsSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/accepted_words_manager.ahk"),
    "utf8",
  );
  assert.match(acceptedWordsSource, /Словарь слов/u);
});

test("JobManager source is split into job_manager modules", () => {
  const shellSource = fs.readFileSync(path.resolve(__dirname, "../includes/jobs.ahk"), "utf8");
  assert.match(shellSource, /#Include job_manager\\lifecycle\.ahk/u);
  assert.match(shellSource, /#Include job_manager\\state_util\.ahk/u);
  const modules = fs.readdirSync(path.resolve(__dirname, "../includes/job_manager")).filter((name) => name.endsWith(".ahk"));
  assert.deepEqual(jobManagerPartNames().sort(), modules.sort());

  const jobsSource = readJobManagerSource();
  assert.match(jobsSource, /static PublishState\(\)/u);
  assert.match(jobsSource, /static EnsureSonaTranscriptionScript\(/u);
  assert.match(jobsSource, /static OpenPath\(path, successMessage\)/u);
});

test("AppController source starts with media_match module split", () => {
  const shellSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_controller.ahk"), "utf8");
  assert.match(shellSource, /#Include app_controller\\media_match\.ahk/u);
  assert.doesNotMatch(shellSource, /static JobMatchesMediaName\(/u);
  assert.equal(appControllerPartNames().length, 1);
  assert.equal(appControllerPartNames()[0], "media_match.ahk");

  const appControllerSource = readAppControllerSource();
  assert.doesNotMatch(appControllerSource, /static JobMatchesMediaName\(|static MediaNamesMatch\(/u);
  assert.match(appControllerSource, /static JobMatchesVlcMedia\(/u);
  assert.match(appControllerSource, /static IsUniqueVlcMediaPathMatch\(/u);
  assert.match(appControllerSource, /static SiblingSubtitleForVlcMedia\(/u);
  assert.match(appControllerSource, /static ResolveVlcReferenceEditor\(/u);
});

test("Home and End hotkeys expose searchable key names in dashboard descriptions", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");

  assert.match(hotkeysSource, /moveToLineStart"[^\r\n]*description: "[^"]*\bHome\b/u);
  assert.match(hotkeysSource, /moveToLineEnd"[^\r\n]*description: "[^"]*\bEnd\b/u);
});

test("the VLC shortcut leaves the timecode format to the editor even without an activation marker", () => {
  const handlers = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"), "utf8");
  const insertion = handlers.slice(handlers.indexOf("\nInsertTimecode()"), handlers.indexOf("\nPasteText("));
  assert.match(insertion, /RequestTimecodeInsert\(timecode, &request\)[\s\S]*?Send\("\{F21\}"\)/u);
  assert.doesNotMatch(insertion, /ReadActiveExtensionVersion|PasteText\(/u);
});

test("Ctrl+Esc toggles Always on Top for the active window", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  const handlersSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"), "utf8");

  assert.match(hotkeysSource, /toggleActiveWindowAlwaysOnTop[\s\S]*?defaultBinding: "\^Esc"/u);
  assert.doesNotMatch(hotkeysSource, /case "toggleActiveWindowAlwaysOnTop"/u);
  assert.match(
    hotkeysSource,
    /static ToggleActiveWindowAlwaysOnTop\(\*\) \{[\s\S]*?finally this\.GuardModifierState\(\)/u,
  );
  assert.match(handlersSource, /class ActiveWindowAlwaysOnTop/u);
  assert.match(handlersSource, /WinGetExStyle\("ahk_id " hwnd\)/u);
  assert.match(handlersSource, /WS_EX_TOPMOST/u);
  assert.match(handlersSource, /WinSetAlwaysOnTop\(enabled \? 1 : 0, target\)/u);
  assert.match(handlersSource, /HWND_TOPMOST \| HWND_NOTOPMOST/u);
});

test("build restart asks TypeMate to flush before forced process stop", () => {
  const buildSource = fs.readFileSync(path.resolve(__dirname, "../scripts/build.ps1"), "utf8");
  const appLaunchSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_launch.ahk"), "utf8");
  const appControllerSource = readAppControllerSource();

  assert.match(buildSource, /function Release-KeyboardModifiers/u);
  assert.match(buildSource, /function Request-TypeMateGracefulShutdown/u);
  assert.match(buildSource, /Start-Process -FilePath \$output -ArgumentList "--shutdown"/u);
  assert.match(buildSource, /keybd_event/u);
  assert.match(
    buildSource,
    /Release-KeyboardModifiers[\s\S]*?Request-TypeMateGracefulShutdown[\s\S]*?Wait-RunningOutputProcessExit/u,
  );
  assert.match(buildSource, /catch \{[\s\S]*?Stop-Process -Force/u);
  assert.match(buildSource, /Wait-RunningOutputProcessExit[\s\S]*?Release-KeyboardModifiers/u);
  assert.match(buildSource, /Start-Process -FilePath \$output[\s\S]*?Release-KeyboardModifiers/u);
  assert.match(appLaunchSource, /if \(arg = "--shutdown"\)[\s\S]*?return "shutdown"/u);
  assert.match(appLaunchSource, /SignalExistingInstance\(0,\s*"shutdown"\)/u);
  assert.match(appLaunchSource, /static RequestShutdown\(\)[\s\S]*?AppController\.HideTrayIcon\(\)[\s\S]*?AppController\.FlushVlcPlaybackPosition\(\)/u);
  assert.match(appControllerSource, /static Shutdown\(\*\) \{[\s\S]*?try this\.FlushVlcPlaybackPosition\(\)/u);
  assert.match(appControllerSource, /static HideTrayIcon\(\*\)[\s\S]*?A_IconHidden := true/u);
  assert.match(appControllerSource, /static RefreshOrphanTrayIcons\(\*\)[\s\S]*?NotifyIconOverflowWindow[\s\S]*?TopLevelWindowForOverflowXamlIsland/u);
  assert.match(buildSource, /function Refresh-OrphanTrayIcons[\s\S]*?NativeTrayRefresh/u);
  assert.match(buildSource, /Stop-Process -Force[\s\S]*?Refresh-OrphanTrayIcons/u);
});

test("TypeMate single-instance startup is owned by a named mutex without AHK replacement races", () => {
  const appSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const appLaunchSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_launch.ahk"), "utf8");

  assert.match(appSource, /#SingleInstance Off/u);
  assert.doesNotMatch(appSource, /#SingleInstance (?:Force|Ignore|Prompt)/u);

  const configureIndex = appSource.indexOf("AppLaunch.ConfigureFromArguments()", 0);
  const acquireIndex = appSource.indexOf("if !AppLaunch.AcquireInstanceOrExit()", configureIndex);
  const exitIndex = appSource.indexOf("ExitApp(0)", acquireIndex);
  const receiverIndex = appSource.indexOf("AppLaunch.StartInstanceReceiver()", exitIndex);
  const messageIndex = appSource.indexOf("OnMessage(AppLaunch.InstanceMessage()", receiverIndex);
  const bootstrapIndex = appSource.indexOf("AppBootstrap.InitCore()", messageIndex);
  assert.ok(
    configureIndex > 0 &&
      acquireIndex > configureIndex &&
      exitIndex > acquireIndex &&
      receiverIndex > exitIndex &&
      messageIndex > receiverIndex &&
      bootstrapIndex > messageIndex,
  );

  assert.match(appLaunchSource, /return "Local\\TypeMate\.Instance\.Mutex\.v1"/u);
  assert.match(
    appLaunchSource,
    /handle := DllCall\("CreateMutex", "Ptr", 0, "Int", 0, "Str", this\.MutexName\(\), "Ptr"\)[\s\S]*?if \(handle && lastError = 183\) \{[\s\S]*?CloseHandle[\s\S]*?return 0/u,
  );
  assert.match(
    appLaunchSource,
    /static AcquireInstanceOrExit\(\)[\s\S]*?this\.mutex := this\.AcquireMutex\(\)[\s\S]*?OnExit\(ObjBindMethod\(this, "ReleaseMutex"\), 1\)[\s\S]*?SignalExistingInstance\(0, "transcribe", this\.transcribePath\)[\s\S]*?SignalExistingInstance\(0, "media", this\.mediaPath, "", this\.mediaStartSecond\)[\s\S]*?SignalExistingInstance\(0, "dashboard"\)/u,
  );
  assert.match(appLaunchSource, /static ReleaseMutex\(\*\)[\s\S]*?TYPEMATE_INSTANCE_MUTEX := 0[\s\S]*?this\.mutex := 0[\s\S]*?CloseHandle/u);
  assert.match(appSource, /if !AppLaunch\.WaitForRestartParent\(\)[\s\S]*?OnExit\(TypeMateCleanupOnExit/u);
});

test("dashboard hotkey stays guarded without dropping held modifiers", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");

  assert.match(hotkeysSource, /toggleDashboard[\s\S]*?defaultBinding: "\^!D"/u);
  const toggleStart = hotkeysSource.indexOf("    static ToggleDashboard");
  const toggleEnd = hotkeysSource.indexOf("    static ToggleGoogle", toggleStart);
  const toggleBlock = hotkeysSource.slice(toggleStart, toggleEnd);
  assert.ok(toggleStart >= 0 && toggleEnd > toggleStart);
  assert.match(
    toggleBlock,
    /static ToggleDashboard\(\*\) \{[\s\S]*?CancelActiveSubtitleLoad\(true\)[\s\S]*?AbortSubtitleWait\(\)[\s\S]*?Dashboard\.Toggle\(\)[\s\S]*?finally \{[\s\S]*?this\.RestorePhysicallyHeldModifiers\(true\)\s*this\.MaskAltMenuIfHeld\(\)/u,
  );
  assert.doesNotMatch(toggleBlock, /ReleaseModifiers\(\)/u);
});

test("keyboard state is guarded without releasing physically held hotkey modifiers", () => {
  const appSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  const handlersSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"), "utf8");

  assert.match(
    hotkeysSource,
    /static ForceNormalLockStates\(permanent := true\)[\s\S]*?SetCapsLockState\("AlwaysOff"\)[\s\S]*?SetNumLockState\("AlwaysOn"\)[\s\S]*?SetScrollLockState\("AlwaysOff"\)[\s\S]*?SetCapsLockState\("Off"\)[\s\S]*?SetNumLockState\("On"\)[\s\S]*?SetScrollLockState\("Off"\)/u,
  );
  assert.match(
    hotkeysSource,
    /static ReleaseStuckInputState\(\*\)[\s\S]*?ReleaseModifiers\(\)[\s\S]*?ForceNormalLockStates\(true\)/u,
  );
  assert.match(hotkeysSource, /static WatchLockStates\(\*\)[\s\S]*?ForceNormalLockStates\(true\)/u);
  const watchStart = hotkeysSource.indexOf("    static WatchLockStates");
  const guardStart = hotkeysSource.indexOf("    static GuardModifierState", watchStart);
  const watchBlock = hotkeysSource.slice(watchStart, guardStart);
  assert.ok(watchStart >= 0 && guardStart > watchStart);
  assert.match(watchBlock, /ReleaseStaleModifiers\(\)/u);
  assert.doesNotMatch(watchBlock, /ReleaseModifiers\(\)/u);

  const registerStart = hotkeysSource.indexOf("    static RegisterDefinition");
  const registerEnd = hotkeysSource.indexOf("    static IsTypingPrefixCombo", registerStart);
  const registerBlock = hotkeysSource.slice(registerStart, registerEnd);
  assert.match(registerBlock, /ObjBindMethod\(this, "RunGuardedHotkey", def\.handler\)/u);
  assert.match(registerBlock, /static RunGuardedHotkey\(handler, args\*\)[\s\S]*?finally[\s\S]*?GuardModifierState\(\)/u);

  const staleStart = hotkeysSource.indexOf("    static ReleaseStaleModifiers");
  const staleEnd = hotkeysSource.indexOf("    static ReleaseModifier", staleStart);
  const staleBlock = hotkeysSource.slice(staleStart, staleEnd);
  assert.ok(staleStart >= 0 && staleEnd > staleStart);
  assert.match(staleBlock, /logicalDown := GetKeyState\(key\)/u);
  assert.match(staleBlock, /physicalDown := GetKeyState\(key, "P"\)/u);
  assert.match(staleBlock, /modifierMismatchConfirmMs/u);
  assert.match(staleBlock, /GetKeyState\(key\) && !GetKeyState\(key, "P"\)[\s\S]*?ReleaseModifier\(modifier\)/u);
  assert.doesNotMatch(staleBlock, /ReleaseModifiers\(\)/u);
  assert.match(
    hotkeysSource,
    /static ReleaseModifier\(modifier\)[\s\S]*?keybd_event[\s\S]*?SendEvent\("\{Blind\}\{" modifier\.key " Up\}"\)/u,
  );
  assert.doesNotMatch(hotkeysSource, /Hotkey\("~[LR]Shift & LAlt"|SendInput\("\{Blind\}\{LAlt Down\}/u);
  assert.match(
    hotkeysSource,
    /static ReloadScript\(\*\)[\s\S]*?ReleaseStuckInputState\(\)[\s\S]*?RestartProcessClean\(\)/u,
  );
  assert.match(
    hotkeysSource,
    /static RestartProcessClean\(\*\)[\s\S]*?" --restart-after=" DllCall\("GetCurrentProcessId", "UInt"\)[\s\S]*?ExitApp\(\)/u,
  );
  assert.doesNotMatch(hotkeysSource, /SetTimer\(\(\) => Reload\(\), -30\)/u);

  assert.match(appSource, /HotkeySettings\.ForceNormalLockStates\(true\)/u);
  assert.match(appSource, /ReleaseStuckInputState\(\)/u);
  assert.match(appSource, /WatchLockStates\(\),\s*50\)/u);
  assert.match(appSource, /ForceNormalLockStates\(false\)/u);
  assert.match(appSource, /TypeMateCleanupOnExit[\s\S]*?AppController\.HideTrayIcon\(\)[\s\S]*?AppController\.Shutdown\(\)/u);
  assert.doesNotMatch(appSource, /TYPEMATE_INITIAL_LOCK_STATES|TypeMateRestoreLockStates|TypeMateCaptureLockStates/u);
  assert.match(
    handlersSource,
    /PasteText\(text\)[\s\S]*?finally[\s\S]*?HotkeySettings\.GuardModifierState\(\)/u,
  );
  const hotstringGuardSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/hotstring_guard.ahk"),
    "utf8",
  );
  assert.match(
    hotstringGuardSource,
    /static Reset\(\*\)[\s\S]*?ClearPostUndoSignal\(\)/u,
  );
  assert.doesNotMatch(hotstringGuardSource, /Hotkey\("Space"|SetPostUndoSpaceHotkeyEnabled/u);
  assert.doesNotMatch(hotstringGuardSource, /static Reset\(\*\)\{\s*return\s*\}/u);

  for (const marker of ["ToggleVlcPlayback()", "ToggleOrForwardScrubVlc(", "RewindVlc(", "ForwardScrubVlc("]) {
    const start = handlersSource.indexOf(marker);
    assert.ok(start >= 0, `missing ${marker}`);
    const nextFn = handlersSource
      .slice(start + marker.length)
      .search(/\r?\n(?:Toggle|Rewind|Forward|Finish)[A-Za-z]+\(/u);
    const end = nextFn >= 0 ? start + marker.length + nextFn : start + 2500;
    const body = handlersSource.slice(start, end);
    assert.match(body, /ForceNormalLockStates\(true\)/u, `${marker} must re-assert lock states`);
  }
});

test("hotkey refresh clears stale registrations and keeps critical hotkeys isolated", () => {
  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");

  assert.match(hotkeysSource, /static UnregisterRegistered\(\)/u);
  assert.match(hotkeysSource, /static TryRegisterDefinition\(def, binding, logFailure := false\)/u);
  assert.match(hotkeysSource, /static VerifyCriticalHotkeysRegistered\(\)/u);
  assert.match(hotkeysSource, /"toggleDashboard", "reloadScript"/u);
  assert.match(hotkeysSource, /ReportHotkeyRegistrationError\(def, binding/u);
});

test("media transcription setup feeds dynamic Sona prompt", () => {
  const appSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");
  const setupDialogSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/transcription_setup_dialog.ahk"),
    "utf8",
  );
  const jobsSource = readJobManagerSource();
  const dashboardSource = readDashboardSources();
  const playbackChoiceDialogPath = path.resolve(__dirname, "../includes/playback_choice_dialog.ahk");
  const appControllerSource = readAppControllerSource();
  const vlcControllerSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const vlcSetupSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_setup.ahk"), "utf8");
  const vscodeSettingsSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/vscode_extension_setup.ahk"),
    "utf8",
  );
  const nameDialogSource = fs.readFileSync(path.resolve(__dirname, "../includes/name_input_dialog.ahk"), "utf8");

  assert.match(appSource, /#Include includes\\transcription_setup_dialog\.ahk/u);
  assert.doesNotMatch(appSource, /#Include includes\\speaker_mapping_dialog\.ahk/u);
  assert.equal(fs.existsSync(playbackChoiceDialogPath), false);
  assert.doesNotMatch(appSource, /#Include includes\\playback_choice_dialog\.ahk/u);
  assert.match(setupDialogSource, /class TranscriptionSetupDialog/u);
  assert.match(setupDialogSource, /static Resolve\(state, result, \*\)/u);
  assert.doesNotMatch(setupDialogSource, /StartFocusLossMonitor/u);
  assert.match(setupDialogSource, /NameInputDialog\.ShowPrepared\(/u);
  assert.match(setupDialogSource, /this\.Script\(offerTopic \? this\.TopicCategoriesJson\(\) : "\[\]"\)/u);
  assert.match(setupDialogSource, /Из прошлых записей/u);
  assert.match(setupDialogSource, /attachInlineInputCompletion\(topicInput, findInlineSuggestion/u);
  assert.match(setupDialogSource, /topicMenuButton\.addEventListener\('click',[\s\S]*?toggleDropdown\(\)/u);
  assert.match(setupDialogSource, /\.topic-combo-shell \.inline-hint \.completion/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_settings.ahk"), "utf8"),
    /static RecoverOrphanUserCategoryFiles\(\)/u,
  );
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_settings.ahk"), "utf8"),
    /KnownTopicNamesBySlug/u,
  );
  assert.doesNotMatch(setupDialogSource, /Количество участников:/u);
  assert.doesNotMatch(setupDialogSource, /countInput|respondentCount|NormalizeRespondentCount/u);
  assert.doesNotMatch(setupDialogSource, /Имена участников/u);
  assert.doesNotMatch(
    setupDialogSource,
    /participantNames|ParticipantNames|__PARTICIPANT_NAMES__|__NAME_SUGGESTIONS__|nameSuggestions|participantFields/u,
  );
  assert.doesNotMatch(setupDialogSource, /Пропустить заполнение/u);
  assert.match(setupDialogSource, /Продолжить/u);
  assert.match(setupDialogSource, /id='startButton' form='form' type='submit'>/u);
  assert.match(setupDialogSource, /if \(!startButton\.disabled\) \{[\s\S]*?startButton\.focus\(\)/u);
  assert.match(setupDialogSource, /class='secondary' id='cancelButton'/u);
  assert.match(setupDialogSource, /class='file-detected'/u);
  assert.match(setupDialogSource, /Обнаруженный файл/u);
  assert.match(setupDialogSource, /Файл для расшифровки/u);
  assert.match(setupDialogSource, /WindowTitle\(contextNote\)/u);
  assert.match(setupDialogSource, /Новый медиафайл для авторасшифровки/u);
  assert.match(setupDialogSource, /<label for='topicInput'>[^<]*необязательно/u);
  assert.match(setupDialogSource, /StrSplit\(message, "\|"\)/u);
  assert.match(setupDialogSource, /chrome\.webview\.postMessage\('start\|'/u);
  assert.doesNotMatch(setupDialogSource, /skipButton/u);
  assert.doesNotMatch(setupDialogSource, /chrome\.webview\.postMessage\('skip'\)/u);
  assert.match(setupDialogSource, /enhanceAudioToggle/u);
  assert.match(setupDialogSource, /<input[^>]*id='enhanceAudioToggle'[^>]*type='checkbox'[^>]*aria-labelledby='enhanceAudioLabel'/u);
  assert.match(setupDialogSource, /enhanceAudioEnabled/u);
  assert.match(setupDialogSource, /chrome\.webview\.postMessage\('cancel'\)/u);
  assert.doesNotMatch(setupDialogSource, /dialog\.Gui\.OnEvent\("Escape"/u);
  assert.match(setupDialogSource, /if \(dropdownOpen\) closeDropdown\(\);\s+else cancelButton\.click\(\)/u);
  assert.doesNotMatch(setupDialogSource, /InstallEscHotkey\(dialogHwnd/u);
  assert.doesNotMatch(setupDialogSource, /Такой темы нет/u);
  assert.match(setupDialogSource, /return this\.SetupResult\("", enhanceAudioEnabled\)/u);
  assert.doesNotMatch(setupDialogSource, /Выберите существующую тему или запустите распознавание/u);
  assert.match(setupDialogSource, /ResolveTopicCategory\(topic\)/u);
  assert.match(setupDialogSource, /HotstringEditor\.CreateCategoryResult\(topic\)/u);
  assert.match(setupDialogSource, /maxlength='48'/u);
  assert.match(setupDialogSource, /dialog\.Gui\.Title := this\.WindowTitle\(contextNote\)/u);
  assert.doesNotMatch(setupDialogSource, /dialog\.Gui\.Title := "Настройка расшифровки"/u);
  assert.match(setupDialogSource, /BuildVideoPreview\(sourcePath\)/u);
  assert.match(setupDialogSource, /AppUtil\.ImageDataUri\(previewPath, "image\/jpeg"\)/u);
  const appUtilSource = fs.readFileSync(path.join(dashboardIncludesDir, "app_util.ahk"), "utf8");
  assert.match(appUtilSource, /CryptBinaryToStringW/u);
  assert.match(appUtilSource, /"data:" mimeType ";base64,"/u);
  assert.doesNotMatch(setupDialogSource, /FileUri|UriPathEncode/u);
  assert.match(setupDialogSource, /previewHtml := "<img src='" previewUri/u);
  assert.match(setupDialogSource, /placeholder='Введите или выберите тему'/u);
  assert.match(
    setupDialogSource,
    /class='field-label-row'[\s\S]*?<label for='topicInput'>[^<]+<\/label>[\s\S]*?id='validationMessage'/u,
  );
  assert.match(setupDialogSource, /dashboard-select-layer/u);
  assert.doesNotMatch(setupDialogSource, /TopicSelectOptionsHtml|TopicDatalistOptionsHtml|topicSelect|topicOptions/u);
  assert.match(
    jobsSource,
    /setup := TranscriptionSetupDialog\.Prompt\(fileName, this\.DefaultTranscriptionSetup\(\), sourcePath, contextNote\)/u,
  );
  assert.match(jobsSource, /NotificationCenter\.Show\("Расшифровка отложена"/u);
  assert.doesNotMatch(jobsSource, /NotificationCenter\.Show\("Распознавание без параметров"/u);
  assert.match(jobsSource, /if !autoSetup\s+try NotificationCenter\.Show\("Добавление медиа"/u);
  assert.match(jobsSource, /cancelled:\s*true/u);
  assert.match(setupDialogSource, /setupSkipped:\s*true/u);
  assert.match(dashboardSource, /case "newJobFromFile":[\s\S]*?return DashboardBridge\.QueueNewJobFromFile\(\)/u);
  assert.match(dashboardSource, /static RunNewJobFromFile\(\*\)[\s\S]*?JobManager\.CreateFromFile\(\)/u);
  assert.doesNotMatch(dashboardSource, /case "newJobFromFile":\s*result := JobManager\.CreateFromFile\(\)/u);
  assert.match(dashboardSource, /static QueueDashboardAction\(action, arg := ""\)/u);
  assert.match(dashboardSource, /static IsDeferredDashboardAction\(action\)/u);
  assert.match(
    dashboardSource,
    /if DashboardBridge\.IsDeferredDashboardAction\(action\)[\s\S]*?QueueDashboardAction\(action, arg\)/u,
  );
  assert.match(dashboardSource, /static DeferredDashboardActionNames\(\)/u);
  assert.match(dashboardSource, /"stopJob", "restartJob", "resumeJob", "polishJobSubtitle", "pausePolishJob"/u);
  assert.match(dashboardSource, /"seekVlcSecond", "openErrorLog", "showPolishReview", "previewSubtitlePreparation"/u);
  assert.match(
    dashboardSource,
    /incomingAction = "seekVlcSecond" && DashboardBridge\.dashboardActionName = "seekVlcSecond"/u,
  );
  assert.match(dashboardSource, /function formatTextFileSeekableHtml/u);
  assert.match(dashboardSource, /function scheduleTextFileVlcSeek/u);
  assert.match(dashboardSource, /function onTextFileContentClick/u);
  assert.match(dashboardSource, /action\|seekVlcSecond\|/u);
  assert.match(dashboardSource, /class="text-file-timecode"/u);
  assert.match(dashboardSource, /data-seek-seconds="/u);
  assert.match(dashboardSource, /textFileContent\.addEventListener\('click', onTextFileContentClick\)/u);
  assert.match(
    dashboardSource,
    /function renderTextFileSearchMatch\(\)[\s\S]*?scrollTextFileMatchIntoView\(\);\s*\}/u,
  );
  assert.doesNotMatch(
    dashboardSource,
    /function renderTextFileSearchMatch\(\)[\s\S]*?scheduleTextFileVlcSeek/u,
  );
  assert.doesNotMatch(dashboardSource, /"newJobFromFile", "openErrorLog"/u);
  assert.doesNotMatch(dashboardSource, /"openErrorLog", "newJobFromFile"/u);
  assert.match(dashboardSource, /static WatchDashboardActionTimeout\(\*\)/u);
  assert.match(dashboardSource, /static IsLongRunningDashboardDeleteAction\(action\)/u);
  assert.match(dashboardSource, /static IsSoftTimeoutDashboardAction\(action\)/u);
  assert.match(dashboardSource, /static IsLongRunningDashboardPolishAction\(action\)/u);
  assert.match(dashboardSource, /IsLongRunningDashboardPolishAction\(action\)/u);
  assert.match(dashboardSource, /SoftTimeoutHardLimitMs[\s\S]*?IsLongRunningDashboardPolishAction[\s\S]*?return 0/u);
  assert.doesNotMatch(dashboardSource, /ИИ-проверка ещё выполняется/u);
  assert.doesNotMatch(dashboardSource, /Запускаю ИИ-проверку/u);
  assert.doesNotMatch(dashboardSource, /RequestPolishCancel\(job\.id\)[\s\S]*?EndPolishLock\(job, true\)/u);
  assert.match(dashboardSource, /static TryPreemptDashboardAction\(incomingAction\)/u);
  assert.match(dashboardSource, /static AbortDashboardAction\(reason := ""\)/u);
  assert.match(dashboardSource, /showPolishReview/u);
  assert.match(dashboardSource, /Удаление ещё выполняется/u);
  assert.match(dashboardSource, /Preempted by/u);
  assert.match(dashboardSource, /dashboardActionTimeoutMs := 10000/u);
  assert.match(dashboardSource, /dashboardActionGeneration/u);
  assert.match(dashboardSource, /function removeJobLocally\(/u);
  assert.match(dashboardSource, /pendingDeleteJobIds/u);
  assert.match(dashboardSource, /Удаляю работу…/u);
  assert.match(dashboardSource, /static FinishDashboardActionResult\(result, action\)/u);
  assert.match(dashboardSource, /static ShouldPostJobSummary\(action, result\)/u);
  assert.doesNotMatch(dashboardSource, /case "continueJobAfterSpeakerMap"/u);
  assert.doesNotMatch(dashboardSource, /case "skipJobSpeakerMap"/u);
  assert.match(vscodeSettingsSource, /static ScheduleSyncToProfiles\(\)/u);
  assert.match(
    vscodeSettingsSource,
    /ScheduleSyncToProfiles\(\)[\s\S]*?SetTimer\(VSCodeExtensionSettings\.syncTimerCallback/u,
  );
  assert.match(
    vscodeSettingsSource,
    /static Init\(\)[\s\S]*?InstallIfPossible\(\)[\s\S]*?VSCodeExtensionSettings\.ScheduleSyncToProfiles\(\)/u,
  );
  assert.match(
    vscodeSettingsSource,
    /typemate\.speakerLabelHighlightEnabled[\s\S]*typemate\.staffSpeakerLabelColor[\s\S]*typemate\.respondentSpeakerLabelColor/u,
  );
  assert.match(vscodeSettingsSource, /SyncToProfiles\(\)[\s\S]*?CancelScheduledSync\(\)/u);
  assert.match(nameDialogSource, /HotIf \(\*\) => this\.IsDialogHotkeyScope\(hwnd\)/u);
  assert.match(
    jobsSource,
    /durationSeconds := this\.JobMediaDuration\(job\.id\)[\s\S]*?ProbeMediaDuration\(job, ready\.ffmpegPath\)/u,
  );
  assert.match(jobsSource, /IniWrite\(setup\.topic, this\.JobInfoPath\(jobId\), "Job", "topic"\)/u);
  assert.doesNotMatch(jobsSource, /respondentCount|expectedSpeakerCount|ExpectedSpeakerCountFromParticipants/u);
  assert.doesNotMatch(jobsSource, /WriteParticipantNames|ReadParticipantNames|ParticipantNamesPath|participantNames/u);
  assert.match(
    jobsSource,
    /IniWrite\(setup\.HasOwnProp\("setupSkipped"\) && setup\.setupSkipped \? "1" : "0", this\.JobInfoPath\(jobId\), "Job",[\s\S]*?"setupSkipped"\)/u,
  );
  assert.match(jobsSource, /job\.HasOwnProp\("setupSkipped"\) && job\.setupSkipped/u);
  assert.doesNotMatch(jobsSource, /static ShouldDiarizeSpeakers\(job\)/u);
  assert.doesNotMatch(jobsSource, /static EnsurePreTranscriptionSpeakerMapping\(job\)/u);
  assert.doesNotMatch(jobsSource, /static ContinueJobAfterSpeakerMap\(jobId/u);
  assert.doesNotMatch(jobsSource, /case "waiting_speaker_map":/u);
  assert.doesNotMatch(dashboardSource, /jobActionButton\('continueJobAfterSpeakerMap'/u);
  assert.doesNotMatch(dashboardSource, /speaker-map-action/u);
  assert.match(jobsSource, /if recovered[\s\S]*?ScheduleTranscriptionRetry\(750\)/u);
  assert.match(jobsSource, /job\.status = "waiting_speaker_map"[\s\S]*?SetJobStatus\(job\.id,\s*"queued"/u);
  assert.match(jobsSource, /memoryPrompt := this\.TranscriptionPrompt\(job\)/u);
  assert.match(jobsSource, /IniWrite\(memoryPrompt, this\.JobInfoPath\(job\.id\), "Job", "transcriptionPrompt"\)/u);
  assert.match(jobsSource, /"__MEMORY_PROMPT__", memoryPrompt/u);
  assert.doesNotMatch(jobsSource, /"__MEMORY_PROMPT__",\s*TranscriptionMemory\.Prompt\(\)/u);
  assert.match(jobsSource, /static ProgressPhaseLabel\(phase,\s*status := ""\)/u);
  assert.doesNotMatch(jobsSource, /static IsSpeakerDiarizationRunning\(job/u);
  assert.match(jobsSource, /case "prepare_video":[\s\S]*?return "Подготовка видео"/u);
  assert.doesNotMatch(jobsSource, /Видео для VLC готово/u);
  assert.match(jobsSource, /case "enhance_extract":[\s\S]*?return "Подготовка звука"/u);
  assert.match(jobsSource, /case "enhance_deepfilter":[\s\S]*?return "Очистка звука нейросетью"/u);
  assert.match(jobsSource, /case "enhance_normalize":[\s\S]*?return "Программная очистка звука"/u);
  assert.match(jobsSource, /case "enhance_audio":[\s\S]*?return "Очистка звука"/u);
  assert.match(jobsSource, /case "enhance_playback":[\s\S]*?return "Обновление видео"/u);
  assert.match(jobsSource, /case "transcription":[\s\S]*?return "Расшифровка"/u);
  assert.match(jobsSource, /case "queued":[\s\S]*?return "Ждет запуска"/u);
  assert.match(jobsSource, /static FormatProgressLabel\(label,\s*percent := -1,\s*fallbackText := ""\)/u);
  assert.match(jobsSource, /IsJobPolishRunning\(job\)[\s\S]*?phase: "polish_text"/u);
  assert.match(jobsSource, /mode: transcriptPolished \? "complete" : "idle"/u);
  assert.doesNotMatch(jobsSource, /Ждёт ИИ-проверки/u);
  assert.doesNotMatch(jobsSource, /Улучшение текста: 100%/u);
  assert.doesNotMatch(jobsSource, /Улучшение текста: 92%/u);
  assert.match(jobsSource, /"progressPhase":"'\s*this\.JsonEscape\(summary\.progressPhase\)/u);
  assert.match(dashboardSource, /runningSummary\.progressText != ""[\s\S]*?\? runningSummary\.progressText/u);
  assert.match(jobsSource, /progressPhase:\s*""/u);
  assert.match(dashboardSource, /static SummaryField\(summary, propertyName, defaultValue := ""\)/u);
  assert.match(dashboardSource, /SummaryField\(summary, "progressPhase"\)/u);
  assert.doesNotMatch(dashboardSource, /state " - " .*progressPercent/u);
  assert.match(jobsSource, /'-progress', \$prepareProgress, '-nostats'/u);
  assert.match(jobsSource, /'-progress', \$enhanceProgress, '-nostats'/u);
  assert.match(jobsSource, /'-progress', \$playbackProgress, '-nostats'/u);
  assert.match(jobsSource, /'enhance_extract'/u);
  assert.match(jobsSource, /'enhance_deepfilter'/u);
  assert.match(jobsSource, /'enhance_normalize'/u);
  assert.match(jobsSource, /'prepare_video'/u);
  assert.match(jobsSource, /function Invoke-ToolWithSmoothProgress\(/u);
  assert.match(
    jobsSource,
    /function Invoke-Tool\([\s\S]*?if \(\$null -eq \$process\.ExitCode\)[\s\S]*?return 0[\s\S]*?return \$process\.ExitCode/u,
  );
  assert.match(
    jobsSource,
    /if \(\(\$null -ne \$exitCode\) -and \(\$exitCode -ne 0\)\)[\s\S]*?ffmpeg failed for chunk/u,
  );
  assert.match(jobsSource, /function Get-SmoothProgressEstimate\(/u);
  assert.match(jobsSource, /\$lastPercent = \$RangeStart - 1/u);
  assert.match(jobsSource, /function Get-SmoothProgressRunCap\(/u);
  assert.match(
    jobsSource,
    /Invoke-ToolWithSmoothProgress[\s\S]*?'enhance_deepfilter'[\s\S]*?Get-SmoothProgressEstimate \$durationSeconds 0\.45 45 600/u,
  );
  assert.match(jobsSource, /Write-ProgressState \$RangeEnd \$Message \$Phase/u);
  assert.match(jobsSource, /transcriptionProgressCap = 99/u);
  assert.match(jobsSource, /\$script:TranscriptionProgressFloor = 0/u);
  assert.match(
    jobsSource,
    /if \(\$Phase -eq 'transcription' -and \$Percent -ge 0\)[\s\S]*?\$script:TranscriptionProgressFloor = \$Percent/u,
  );
  assert.match(jobsSource, /function Map-ProgressRange\(/u);
  assert.match(jobsSource, /function Write-ScopedProgress\(/u);
  assert.match(jobsSource, /Invoke-ToolWithFfmpegProgress[\s\S]*?\[int\]\$RangeStart = 0, \[int\]\$RangeEnd = 100/u);
  assert.match(jobsSource, /function Prepare-EnhancedAudio\(\)/u);
  assert.match(jobsSource, /function Prepare-PlaybackBaseMedia\(\)/u);
  assert.match(jobsSource, /Invoke-ToolWithSmoothProgress[\s\S]*?'enhance_extract'[\s\S]*?0 100/u);
  assert.match(jobsSource, /Invoke-SonaAudio\([\s\S]*?\[int\]\$ProgressStart = -1/u);
  assert.match(jobsSource, /static RemoveSonaMarkers\(text\)/u);
  assert.match(jobsSource, /\\\[_T\(\?!\[A-Za-z0-9_\]\)/);
  assert.match(jobsSource, /function Clean-SonaText[\s\S]*?\\\[_T\(\?!\[A-Za-z0-9_\]\)/);
  assert.match(jobsSource, /static CleanSonaText\([\s\S]*?this\.RemoveSonaMarkers\(text\)/u);
  assert.match(jobsSource, /ImportSonaOutput[\s\S]*?polishContext := this\.TranscriptPolishContext\(job\)[\s\S]*?CleanSonaText\(match\[3\],\s*polishContext,\s*&boundary\)/u);
  assert.match(jobsSource, /static TranscriptPolishContext\(job := ""\)/u);
  assert.match(jobsSource, /TranscriptAutocorrectRulesForTopic\(topic\)/u);
  assert.match(jobsSource, /static TranscriptionPromptCorrections\(job := ""\)/u);
  assert.match(jobsSource, /static PolishSrtBlock\(/u);
  assert.match(jobsSource, /Local autocorrect\/fillers\/style already ran in ImportSonaOutput/u);
  assert.doesNotMatch(jobsSource, /Cue-block X\/X while applying local rules/u);
  assert.doesNotMatch(
    jobsSource,
    /PolishSrtContent\([\s\S]*?WritePolishSentenceProgress\(job,\s*blockIndex/u,
  );
  assert.match(jobsSource, /One continuous bar: Sage sentence X\/X only/u);
  assert.match(jobsSource, /static StartMediaPreparation\(job,\s*ready,\s*durationSeconds\)/u);
  assert.match(jobsSource, /static CheckMediaPreparation\(\*\)/u);
  assert.doesNotMatch(jobsSource, /CheckMediaPreparation[\s\S]*?SwitchJobToEnhancedPlayback/u);
  assert.match(jobsSource, /static FinalizePipelinePlayback\(jobOrId\)/u);
  assert.match(jobsSource, /if !finalized \|\| AppController\.NeedsPipelineVlcSwitch\(job\)/u);
  assert.match(jobsSource, /static ExportPreparedPlaybackToDesktop\(job\)/u);
  assert.match(jobsSource, /static ExportEnhancedPlaybackToDesktop\(job\)/u);
  assert.match(jobsSource, /static DesktopPreparedPlaybackPath\(job\)/u);
  assert.match(jobsSource, /static DesktopEnhancedPath\(job\)/u);
  assert.match(jobsSource, /static CopyPipelinePlaybackToDesktop\(job,/u);
  assert.match(jobsSource, /desktopPreparedPlaybackPath/u);
  assert.match(jobsSource, /MediaFolderWatcher\.IgnoreExistingPath\(destPath\)/u);
  assert.match(jobsSource, /static PreferredVlcEnhancedPlaybackPath\(job\)/u);
  assert.match(jobsSource, /static VlcEnhancedPlaybackPath\(job\)/u);
  assert.match(jobsSource, /VlcController\.WaitForMediaFileReady\(playbackPath\)/u);
  assert.match(jobsSource, /static RemoveGeneratedExternalSubtitleSidecars\(job/u);
  {
    const finalizeStart = jobsSource.indexOf("static FinalizePipelinePlayback(jobOrId)");
    const finalizeEnd = jobsSource.indexOf("static ExportJobToDesktop(", finalizeStart);
    assert.ok(finalizeStart >= 0 && finalizeEnd > finalizeStart);
    const finalizeBody = jobsSource.slice(finalizeStart, finalizeEnd);
    assert.match(
      finalizeBody,
      /SyncSubtitleSidecars\(job,\s*subtitlePath\)[\s\S]*?RemoveGeneratedSourceSubtitleSidecar\(job,\s*subtitlePath\)/u,
    );
    assert.doesNotMatch(finalizeBody, /RemoveGeneratedExternalSubtitleSidecars\(/u);
    assert.doesNotMatch(finalizeBody, /Export\w+ToDesktop\(|TypeMateNotificationShow\(/u);
    assert.match(jobsSource, /if imported(?:\s*\{)?\s+this\.NotifyCompletedTranscription\(job\)/u);
    const notifyStart = jobsSource.indexOf("static NotifyCompletedTranscription(job)");
    const notifyEnd = jobsSource.indexOf("static WaitForSageServerReady(", notifyStart);
    assert.ok(notifyStart >= 0 && notifyEnd > notifyStart);
    assert.doesNotMatch(jobsSource.slice(notifyStart, notifyEnd), /Export|FileCopy|A_Desktop/u);
    assert.match(jobsSource, /static ExportJobToDesktop[\s\S]*?SyncSubtitleSidecarForMedia\(job, mediaPath, subtitlePath, true\)/u);
  }
  assert.match(
    jobsSource,
    /static SubtitleSyncMediaPaths\(job\)[\s\S]*?IsPathUnderDir\(jobDirKey, mediaPath\)/u,
  );
  assert.match(jobsSource, /static IsPathUnderDir\(dirKey, path\)/u);
  assert.match(jobsSource, /static RecoverPipelinePlaybackFinalization\(\)/u);
  assert.match(jobsSource, /static NeedsPipelinePlaybackFinalize\(job\)/u);
  assert.match(jobsSource, /job\.sourcePath/u);
  assert.match(jobsSource, /static MediaPreparationComplete\(job\)/u);
  assert.match(jobsSource, /static MediaPreparationNeedsVideoConversion\(job\)/u);
  assert.match(jobsSource, /static MediaPreparationStartMessage\(job\)/u);
  assert.match(jobsSource, /this\.MediaPreparationStartMessage\(job\)/u);
  assert.match(jobsSource, /this\.MediaPreparationDoneMessage\(job\)/u);
  assert.match(jobsSource, /\$mediaIsVideo = __MEDIA_IS_VIDEO__/u);
  assert.match(jobsSource, /if \(\$mediaIsVideo -and -not \$mediaNeedsPlaybackConversion\)/u);
  assert.match(jobsSource, /Видео и звук:/u);
  assert.match(jobsSource, /Очищаю звук:/u);
  assert.match(jobsSource, /static MediaPrepareScriptPath\(job\)/u);
  assert.match(jobsSource, /static MediaPrepareDonePath\(job\)/u);
  assert.match(jobsSource, /\$prepareOnly = __PREPARE_ONLY__/u);
  assert.match(jobsSource, /\$skipPreparation = __SKIP_PREPARATION__/u);
  assert.match(jobsSource, /function Select-TranscriptionMedia\(\)/u);
  assert.match(
    jobsSource,
    /\$transcriptionMedia = if \(\$skipPreparation\) \{ Select-TranscriptionMedia \} else \{ Prepare-EnhancedMedia \}/u,
  );
  assert.match(jobsSource, /"__MEDIA_PREPARE_DONE_PATH__", this\.MediaPrepareDonePath\(job\)/u);
  assert.match(jobsSource, /"__PREPARED_PLAYBACK_PATH__", this\.PreparedPlaybackVideoPath\(job\)/u);
  assert.match(jobsSource, /"__ENHANCED_AUDIO_PATH__", this\.EnhancedAudioPath\(job\)/u);
  assert.match(jobsSource, /static EnhancedOutputBaseName\(job\)/u);
  assert.match(jobsSource, /static PreparedPlaybackVideoPath\(job\)/u);
  assert.match(jobsSource, /baseName "\.mp4"/u);
  assert.match(jobsSource, /baseName "_enhanced\.m4a"/u);
  assert.match(jobsSource, /baseName "_enhanced\.mp4"/u);
  assert.match(jobsSource, /static IsVideoPath\(path\)/u);
  assert.match(jobsSource, /static EnhancedOutputReady\(job,\s*path,\s*phase\)/u);
  assert.match(jobsSource, /FileGetSize\(path\) <= 1024/u);
  assert.match(jobsSource, /progress\.phase = phase && progress\.percent < 100/u);
  assert.match(jobsSource, /static BestReadyPlaybackPath\(job\)/u);
  assert.match(jobsSource, /Prepare-PlaybackBaseMedia/u);
  assert.doesNotMatch(jobsSource, /audio\.enhanced\.m4a|playback\.enhanced\.mp4/u);
  assert.doesNotMatch(jobsSource, /static LearnActiveManualTranscriptStyle\(\)/u);
  assert.doesNotMatch(jobsSource, /TranscriptLearnedCorrectionEntries\(/u);
  assert.match(dashboardSource, /openJobTranscriptionPrompt/u);
  assert.match(
    dashboardSource,
    /case "openJobTranscriptionPrompt":[\s\S]*?JobManager\.OpenJobTranscriptionPrompt\(arg\)/u,
  );
  assert.doesNotMatch(dashboardSource, /learnManualTranscriptStyle/u);
  assert.match(dashboardSource, /JobListHtml\(\)[\s\S]*?SettingsCollapsibleGroupOpen\("Правила автосубтитров", false/u);
  assert.doesNotMatch(dashboardSource, /settings-section-title'>Записи</u);
  assert.match(appControllerSource, /static IsVlcUserFocusProtected\(\)/u);
  assert.match(appControllerSource, /static IsVlcForeground\(\)/u);
  assert.match(appControllerSource, /static MarkVlcUserFocusGrace\(durationMs := 8000\)/u);
  assert.doesNotMatch(
    appControllerSource,
    /static SyncWorkspaceState\(\) \{[\s\S]*?this\.MinimizeVlcIfLinkedEditorMinimized\(\)/u,
  );
  assert.match(
    appControllerSource,
    /static SyncWorkspaceState\(\) \{[\s\S]*?this\.MinimizeVlcForEditorFocusLoss\(\)/u,
  );
  {
    const syncStart = appControllerSource.indexOf("static SyncWorkspaceState()");
    const syncEnd = appControllerSource.indexOf("static IsVlcForeground()", syncStart);
    assert.ok(syncStart >= 0 && syncEnd > syncStart);
    const syncBody = appControllerSource.slice(syncStart, syncEnd);
    assert.doesNotMatch(syncBody, /IsVlcUserFocusProtected/u);
    assert.match(syncBody, /RestoreVlcParkedForEditorFocus\(\)/u);
    assert.match(syncBody, /ShouldKeepCompanionVlcForForeground/u);
    assert.match(syncBody, /MinimizeVlcForEditorFocusLoss\(\)/u);
  }
  assert.match(appControllerSource, /static MinimizeVlcForEditorFocusLoss\(\)/u);
  assert.match(appControllerSource, /static MinimizeVlcCompanionWindow\(\)/u);
  assert.match(appControllerSource, /static RestoreVlcParkedForEditorFocus\(/u);
  assert.match(appControllerSource, /static ShouldKeepCompanionVlcForForeground\(/u);
  assert.match(appControllerSource, /static IsTypeMateOwnedWindow\(/u);
  assert.match(appControllerSource, /static IsTransientSystemWindow\(/u);
  assert.match(appControllerSource, /static vlcParkedForEditorFocus := false/u);
  assert.match(
    appControllerSource,
    /static MinimizeVlcCompanionWindow\(\)[\s\S]*?vlcParkedForEditorFocus := true[\s\S]*?VlcController\.MinimizeFocusLayout\(vlcHwnd\)/u,
  );
  assert.match(
    appControllerSource,
    /static _OnVscodeInactive\([\s\S]*?MinimizeVlcForEditorFocusLoss\(\)/u,
  );
  assert.match(
    appControllerSource,
    /static _OnVscodeActive\([\s\S]*?RestoreVlcParkedForEditorFocus\(\)/u,
  );
  assert.match(
    appControllerSource,
    /static _OnVlcExistAndShow\([\s\S]*?!this\.IsVlcForeground\(\) && \(this\.vlcParkedForEditorFocus \|\| this\.IsUserMinimizedVlc\(mainHwnd\)\)/u,
  );
  assert.match(
    appControllerSource,
    /static RestoreVlcParkedForEditorFocus\([\s\S]*?if this\.IsUserMinimizedVlc\(vlcHwnd\)\s+return false/u,
  );
  assert.match(appControllerSource, /static FinalizePipelineVlcPlayback\(job\)/u);
  assert.match(appControllerSource, /static SchedulePipelineVlcPlaybackFinalize\(jobId\)/u);
  assert.match(appControllerSource, /static NeedsPipelineVlcSwitch\(job\)/u);
  assert.match(appSource, /AppLaunch\.ConfigureFromArguments\(\)/u);
  assert.match(
    appSource,
    /AppBootstrap\.InitApplication\(\)[\s\S]*?AppBootstrap\.OpenDashboardIfNeeded\(\)[\s\S]*?AppBootstrap\.InitHotstrings\(\)/u,
  );
  assert.match(appSource, /AppBootstrap\.CompleteStartupActions\(\)/u);
  assert.equal((appSource.match(/AppBootstrap\.InitApplication\(\)/g) || []).length, 1);
  assert.match(appControllerSource, /static initialized := false/u);
  assert.match(appControllerSource, /if this\.initialized\s+return/u);
  const appLaunchSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_launch.ahk"), "utf8");
  assert.match(appLaunchSource, /OpenDashboardIfNeeded[\s\S]*?Dashboard\.OpenOnStartup/u);
  assert.match(appLaunchSource, /InitHotstrings[\s\S]*?HotstringGuard\.Init/u);
  assert.match(appLaunchSource, /SignalExistingInstance\(0,\s*"transcribe",\s*this\.transcribePath\)/u);
  assert.match(appLaunchSource, /SignalExistingInstance\(0,\s*"media",\s*this\.mediaPath,\s*"",\s*this\.mediaStartSecond\)/u);
  assert.match(appLaunchSource, /ScheduleMediaLaunch\(mediaPath/u);
  assert.match(appLaunchSource, /ScheduleTranscribeLaunch\(mediaPath/u);
  assert.match(
    appLaunchSource,
    /CompleteStartupActions\(\)[\s\S]*?if !AppLaunch\.openDashboardOnStart[\s\S]*?Dashboard\.Preload/u,
  );
  const completeStartupStart = appLaunchSource.indexOf("static CompleteStartupActions()");
  const completeStartupEnd = appLaunchSource.indexOf("static ScheduleDashboardOpen", completeStartupStart);
  assert.ok(completeStartupStart >= 0 && completeStartupEnd > completeStartupStart);
  assert.doesNotMatch(appLaunchSource.slice(completeStartupStart, completeStartupEnd), /Dashboard\.Open\(\)/u);
  assert.doesNotMatch(
    appControllerSource,
    /PlaybackChoiceDialog|PromptForEnhancedPlaybackChoice|PrepareVlcForPlaybackChoice|HandleEnhancedPlaybackChoice/u,
  );
  const playbackChoiceStart = appControllerSource.indexOf("    static OpenVlcPlaybackChoice");
  const playbackChoiceEnd = appControllerSource.indexOf("    static LaunchVlcMedia", playbackChoiceStart);
  const playbackChoice = appControllerSource.slice(playbackChoiceStart, playbackChoiceEnd);
  assert.ok(playbackChoiceStart >= 0 && playbackChoiceEnd > playbackChoiceStart);
  assert.match(
    appControllerSource,
    /static HandleMediaLaunch\(mediaPath, startSecond := -1, \*\)[\s\S]*?if this\.OpenVlcPlaybackChoice\(mediaPath, "", false, false, startSecond\)\s*return true/u,
  );
  assert.match(
    playbackChoice,
    /static OpenVlcPlaybackChoice\(mediaPath, subtitlePath := "", preserveCurrentState := false, openPaused := false, requestedSecond := -1\)/u,
  );
  assert.match(
    playbackChoice,
    /preserveCurrentState[\s\S]*?CurrentVlcSecondFromStatus\(previousSession\.status\)[\s\S]*?liveStartSecond := currentSecond[\s\S]*?startSecond := liveStartSecond >= 0/u,
  );
  assert.doesNotMatch(appControllerSource, /vlcLaunchMediaCheckCallback/u);
  assert.doesNotMatch(appControllerSource, /static TryPromptForEnhancedPlaybackFromVlcLaunch\(hwnd := 0/u);
  assert.doesNotMatch(appControllerSource, /static ScheduleVlcLaunchMediaCheck\(hwnd := 0\)/u);
  assert.doesNotMatch(appControllerSource, /static StopInterceptedVlcLaunch\(currentMedia\)/u);
  assert.doesNotMatch(appControllerSource, /static TrySwitchToEnhancedPlayback\(currentMedia\)/u);
  assert.match(appControllerSource, /static RememberCurrentVlcPlaybackPosition\(force := false\)/u);
  assert.match(appControllerSource, /static FlushVlcPlaybackPosition\(\*\)/u);
  assert.match(appControllerSource, /vlcPlaybackPositionTickMs := 2000/u);
  assert.match(appControllerSource, /SetTimer\(this\.vlcPlaybackTickCallback,\s*this\.vlcPlaybackPositionTickMs\)/u);
  assert.match(appControllerSource, /SetTimer\(\(\) => AppController\.TickVlcPlaybackPosition\(\), -400\)/u);
  assert.doesNotMatch(appControllerSource, /SetTimer\(this\.vlcPlaybackTickCallback,\s*-\d+\)/u);
  assert.match(appControllerSource, /JobManager\.SetJobVlcPlaybackPosition\(job\.id,\s*seconds,\s*mediaPath\)/u);
  assert.match(appControllerSource, /static NormalizePlaybackSecond\(seconds\)/u);
  assert.match(appControllerSource, /static IsTransientStartupPlaybackSecond\(seconds\)/u);
  assert.match(appControllerSource, /static IsPlaybackCheckpointRegression\(newSeconds, existingSeconds\)/u);
  assert.match(appControllerSource, /static ObserveStableStartupPlaybackHold\(sessionKey, seconds\)/u);
  assert.match(
    appControllerSource,
    /PickNewestPlaybackSecond\(candidates\)[\s\S]*?meaningful\.Length \? meaningful : all/u,
  );
  assert.match(
    appControllerSource,
    /IsPlaybackCheckpointRegression\(seconds, existingSecond\)[\s\S]*?ObserveStableStartupPlaybackHold/u,
  );
  assert.match(
    appControllerSource,
    /static LaunchVlcMedia\(mediaPath,\s*startSecond := -1,\s*subtitlePath := "",\s*startPaused := false\)/u,
  );
  assert.match(appControllerSource, /Run\(command\)/u);
  assert.match(appControllerSource, /--start-time=/u);
  assert.match(
    playbackChoice,
    /previousSession := VlcController\.GetCurrentSessionSnapshot\(\)[\s\S]*?IsExactVlcSessionSample\(previousMedia, previousSession\.status\)[\s\S]*?RememberVlcPlaybackPosition\(previousMedia, true, previousSession\.status\)[\s\S]*?startSecond := liveStartSecond >= 0[\s\S]*?this\.ResolvePlaybackStartSecond\(targetMedia\)/u,
  );
  assert.match(
    playbackChoice,
    /vlcSessionAdoptionToken \+= 1[\s\S]*?LaunchVlcMedia\(mediaPath, startSecond, subtitlePath, startPaused\)[\s\S]*?ScheduleVlcMediaSessionAdoption\(mediaPath, "", previousPlaylistId\)[\s\S]*?return true/u,
  );
  assert.equal((playbackChoice.match(/LaunchVlcMedia\(/gu) || []).length, 1);
  assert.doesNotMatch(
    playbackChoice,
    /VlcController\.OpenMedia|isLaunchRequest|mediaOpened|openGeneration|vlcMediaSwitchToken|catch as err/u,
  );
  assert.doesNotMatch(appControllerSource, /vlcLaunchSeekToken|ScheduleVlcLaunchSeek|TrySeekLaunchedVlcMedia/u);
  assert.doesNotMatch(appControllerSource, /deadline := A_TickCount \+ 10000/u);
  assert.match(appControllerSource, /static LaunchArgumentMediaPath\(arg, forTelegram := false\)[\s\S]*?AppUtil\.IsMediaFile\(arg\)/u);
  assert.match(appControllerSource, /JobManager\.VlcEnhancedPlaybackPath\(job\)/u);
  assert.match(
    appControllerSource,
    /static RestoreEnhancedPlaybackPosition\(job, currentMedia, targetSecond, shouldResume := true\)/u,
  );
  assert.match(appControllerSource, /static BeginVlcMediaSwitchGrace\(durationMs := 5000\)/u);
  assert.match(appControllerSource, /vlcMediaSwitchSuppressRememberUntil/u);
  assert.match(appControllerSource, /static IsVlcMediaSwitchGraceActive\(\)/u);
  assert.match(appControllerSource, /static RestoreVlcSessionPositionIfNeeded\(\*\)/u);
  assert.match(appControllerSource, /static ScheduleLinkedTimelineRestore\(currentMedia := "",\s*status := ""\)/u);
  assert.match(
    appControllerSource,
    /static TryRestoreLinkedTimeline\(token, mediaPath, expectedPlaylistId, baselineSecond,\s*\r?\n\s*baselineState, scheduledTick, \*\)/u,
  );
  assert.doesNotMatch(
    appControllerSource,
    /if \(currentSecond > targetSecond \+ this\.vlcPlaybackPositionRestoreDriftSeconds\)[\s\S]{0,300}?RememberVlcPlaybackPosition/u,
  );
  assert.doesNotMatch(appControllerSource, /static ApplyVlcSeekOnce\(/u);
  assert.match(
    appControllerSource,
    /Abs\(currentSecond - targetSecond\) <= this\.vlcPlaybackPositionRestoreDriftSeconds/u,
  );
  assert.match(appControllerSource, /static TrackVlcMediaSessionChange\(currentMedia,\s*status := "", showWindow := true\)/u);
  assert.match(
    appControllerSource,
    /if this\.IsVlcMediaSwitchGraceActive\(\)[\s\S]*?return false[\s\S]*?VlcController\.CancelScheduledSeek\(\)/u,
  );
  assert.doesNotMatch(appControllerSource, /static BackupVlcSwitchTimecode\(seconds\)/u);
  assert.doesNotMatch(appControllerSource, /ApplyVlcSwitchSeekFallback|ScheduleVlcSwitchSeekFallback/u);
  assert.match(appControllerSource, /static JobAlreadyOnEnhancedPlayback\(job, currentMedia\)/u);
  assert.match(appControllerSource, /static BeginVlcMediaSwitchLock\(jobId, durationMs := 15000\)/u);
  assert.match(appControllerSource, /static IsVlcMediaSwitchLocked\(jobId := ""\)/u);
  assert.match(appControllerSource, /vlcLastSwitchTimecode/u);
  assert.match(appControllerSource, /vlcLastObservedMediaSessionKey/u);
  assert.match(
    appControllerSource,
    /static ScheduleVlcMediaSessionAdoption\(mediaPath, expectedPlaylistId := "", previousPlaylistId := "",\s*startupSecond := -1\)/u,
  );
  assert.match(
    appControllerSource,
    /static TryAdoptVlcMediaSession\(token, mediaPath, expectedPlaylistId := "", previousPlaylistId := "",\s*startupSecond := -1, \*\)/u,
  );
  assert.match(
    appControllerSource,
    /TryAdoptVlcMediaSession[\s\S]*?if \(currentMedia\.playlistId = ""\)[\s\S]*?ManagedVlcMediaSessionKey\(currentMedia\)/u,
  );
  assert.doesNotMatch(appControllerSource, /if \(currentSecond >= 3\) \{[\s\S]*?MarkManagedVlcMediaPrepared/u);
  assert.doesNotMatch(
    appControllerSource,
    /vlcLastSeekGuardKey|static ApplyVlcSeekOnce\(|vlcLaunchSeekToken|ScheduleVlcLaunchSeek|TrySeekLaunchedVlcMedia/u,
  );
  assert.match(appControllerSource, /static ShouldRestoreVlcPlaybackSecond\(seconds\)/u);
  assert.match(appControllerSource, /static IsValidVlcPlaybackSecond\(seconds\)/u);
  assert.match(
    appControllerSource,
    /static ShouldRestoreVlcPlaybackSecond\(seconds\) \{\s*return this\.IsValidVlcPlaybackSecond\(seconds\)/u,
  );
  assert.match(appControllerSource, /static ManagedVlcMediaIdentityKey\(currentMedia\)/u);
  assert.match(appControllerSource, /static ManagedVlcMediaSessionKey\(currentMedia\)/u);
  assert.match(appControllerSource, /vlcPreparedMediaIdentityKey/u);
  assert.doesNotMatch(appControllerSource, /vlcStartedFromFileHandledBasename|vlcPreparedMediaSessionKey/u);
  assert.match(appControllerSource, /static IsManagedVlcMediaPrepared\(currentMedia\)/u);
  assert.match(appControllerSource, /static JobHasVlcSubtitle\(job\)/u);
  assert.match(appControllerSource, /JobManager\.SubtitlePathForJob\(job\) != ""/u);
  assert.match(appControllerSource, /static MarkManagedVlcMediaPrepared\(currentMedia\)/u);
  assert.match(appControllerSource, /JobManager\.DesktopPreparedPlaybackPath\(job\)/u);
  assert.match(appControllerSource, /JobManager\.DesktopEnhancedPath\(job\)/u);
  assert.match(
    appControllerSource,
    /static JobMatchesVlcMedia\(job, currentMedia\)[\s\S]*?return currentMedia\.path != ""[\s\S]*?JobPathMatchesVlcMedia[\s\S]*?IsUniqueVlcMediaPathMatch/u,
  );
  assert.doesNotMatch(appControllerSource, /static IsUniqueVlcMediaNameMatch\(/u);
  assert.match(appControllerSource, /if \(matched\.Count > 1\)\s*return false/u);
  assert.match(appControllerSource, /static IsUniqueVlcMediaPathMatch\(job, currentMedia, matchKind := "all"\)/u);
  assert.match(appControllerSource, /static UniqueJobForVlcMedia\(currentMedia, requireSubtitle := false\)/u);
  assert.match(appControllerSource, /static JobsForVlcMedia\(currentMedia\)/u);
  assert.match(
    appControllerSource,
    /if \(matches\.Length != 1\)\s*return ""[\s\S]*?return requireSubtitle && !this\.JobHasVlcSubtitle\(matchedJob\)/u,
  );
  const uniqueJobBlock =
    appControllerSource.match(
      /static UniqueJobForVlcMedia\(currentMedia, requireSubtitle := false\)[\s\S]*?\n    \}/u,
    )?.[0] ?? "";
  assert.doesNotMatch(uniqueJobBlock, /if !isMatch \|\| \(requireSubtitle/u);
  assert.match(
    appControllerSource,
    /static PlaybackPositionJobForVlcMedia[\s\S]*?return this\.UniqueJobForVlcMedia\(currentMedia\)/u,
  );
  assert.match(
    appControllerSource,
    /static SubtitleJobForVlcMedia[\s\S]*?return this\.UniqueJobForVlcMedia\(currentMedia, true\)/u,
  );
  assert.doesNotMatch(appControllerSource, /static VlcMediaLooksGenerated\(/u);
  assert.match(
    appControllerSource,
    /static JobPathMatchesVlcMedia[\s\S]*?EnhancedPlaybackVideoPath[\s\S]*?VlcEnhancedPlaybackPath/u,
  );
  assert.match(appControllerSource, /"-vlc-video"[\s\S]*?"_enhanced"/u);
  assert.match(jobsSource, /static JobVlcPlaybackPosition\(jobOrId\)/u);
  assert.match(jobsSource, /static SetJobVlcPlaybackPosition\(jobId,\s*seconds,\s*mediaPath := ""\)/u);
  assert.match(jobsSource, /static SetJobVlcPlaybackPosition[\s\S]*?Round\(seconds \+ 0, 3\)/u);
  assert.match(jobsSource, /vlcLastPlaybackSecond/u);
  assert.ok((jobsSource.match(/"desktopPreparedPlaybackPath"/g) || []).length >= 2);
  assert.ok((jobsSource.match(/"desktopEnhancedPath"/g) || []).length >= 2);
  assert.ok((jobsSource.match(/"vlcLastPlaybackPath"/g) || []).length >= 2);
  assert.ok((jobsSource.match(/"subtitleRevision"/g) || []).length >= 2);
  assert.match(jobsSource, /SubtitleFileRevision\(subtitlePath\)/u);
  assert.doesNotMatch(appControllerSource, /progressChanged/u);
  assert.match(appControllerSource, /ext = "mp4" \|\| ext = "m4a"/u);
  assert.doesNotMatch(appControllerSource, /ext = "mp4" \|\| ext = "m4a" \|\| changeName = "progress\.json"/u);
  assert.match(appControllerSource, /static ResolveSharedPlaybackSecond\(currentMedia := "", job := ""\)/u);
  assert.match(
    appControllerSource,
    /static RememberSharedPlaybackPosition\(sharedKey, seconds, mediaPath := "", force := false\)/u,
  );
  assert.match(appControllerSource, /static RunDebouncedSubtitleRefresh\(token, \*\)/u);
  assert.match(appControllerSource, /static IsTypingWithLinkedVlc\(\)/u);
  assert.match(appControllerSource, /static FlushObservedVlcPlaybackOnSwitch\(\)/u);
  assert.match(
    appControllerSource,
    /static FlushObservedVlcPlaybackOnSwitch[\s\S]*?IsValidVlcPlaybackSecond\(this\.vlcLastObservedSecond\)/u,
  );
  assert.match(appControllerSource, /static PollVlcMediaSession\(\*\)/u);
  assert.match(appControllerSource, /static SampleVlcPlaybackWhileTyping\(currentMedia,\s*status := ""\)/u);
  assert.match(vlcControllerSource, /static GetCurrentSessionSnapshot\(allowDuringCooldown := false\)/u);
  assert.match(appControllerSource, /snapshot := VlcController\.GetCurrentSessionSnapshot\(\)/u);
  assert.match(appControllerSource, /RememberVlcPlaybackPosition\(currentMedia,\s*false,\s*snapshot\.status\)/u);
  assert.match(
    appControllerSource,
    /if this\.IsTypingWithLinkedVlc\(\)[\s\S]*?return this\.SampleVlcPlaybackWhileTyping\(currentMedia,\s*snapshot\.status\)/u,
  );
  assert.match(appControllerSource, /RememberSharedPlaybackPosition\(sharedKey,\s*seconds,\s*mediaPath,\s*true\)/u);
  assert.match(appControllerSource, /vlcLastObservedSecond/u);
  assert.match(appControllerSource, /SetTimer\(\(\) => AppController\.EnsureActiveSubtitleLoaded\(\), -800\)/u);
  assert.match(appControllerSource, /static IsTransientVlcHttpError\(err\)[\s\S]*?VLC HTTP недоступен/u);
  assert.match(
    appControllerSource,
    /catch as err \{[\s\S]*?if this\.IsTransientVlcHttpError\(err\)[\s\S]*?return false[\s\S]*?this\.ReportSubtitleLoadError/u,
  );
  assert.match(appControllerSource, /static SwitchJobToEnhancedPlayback\(job,\s*requireCurrentMediaMatch := true\)/u);
  assert.match(appControllerSource, /JobManager\.VlcEnhancedPlaybackPath\(job\)/u);
  assert.match(
    appControllerSource,
    /static RestoreEnhancedPlaybackPosition\(job, currentMedia, targetSecond, shouldResume := true\)/u,
  );
  const switchJobToEnhancedBlock =
    appControllerSource.match(/static SwitchJobToEnhancedPlayback\(job[\s\S]*?\n    \}/u)?.[0] ?? "";
  assert.doesNotMatch(switchJobToEnhancedBlock, /JobManager\.EnhancedPlaybackPath\(job\)/u);
  assert.match(switchJobToEnhancedBlock, /BeginVlcMediaSwitchLock\(job\.id,\s*20000\)/u);
  assert.match(switchJobToEnhancedBlock, /VlcController\.FormatTimecode\(switchSecond\)/u);
  assert.doesNotMatch(switchJobToEnhancedBlock, /A_Clipboard|PasteText|SendEvent/u);
  assert.match(switchJobToEnhancedBlock, /VlcController\.WaitForMediaFileReady\(playbackPath\)/u);
  assert.doesNotMatch(switchJobToEnhancedBlock, /ScheduleVlcSwitchSeekFallback/u);
  assert.match(appControllerSource, /static ResolveVlcSwitchSecond\(job,\s*currentMedia := "",\s*status := ""\)/u);
  assert.doesNotMatch(appControllerSource, /static EnsureVlcSwitchPosition\(/u);
  assert.match(
    appControllerSource,
    /static ResolveVlcSwitchSecond[\s\S]*?JobMatchesVlcMedia\(job, liveMedia\)[\s\S]*?return liveSecond[\s\S]*?ResolveStoredPlaybackSecond[\s\S]*?PipelineAnchoredPlaybackSecond/u,
  );
  assert.doesNotMatch(appControllerSource, /static ResolveVlcSwitchSecond[\s\S]{0,1800}?bestSecond/u);
  assert.match(appControllerSource, /static ResolveStoredPlaybackSecond\(job,\s*currentMedia := ""\)/u);
  assert.match(appControllerSource, /static PickNewestPlaybackSecond\(candidates\)/u);
  assert.doesNotMatch(appControllerSource, /candidate\.second >= 2|preferred\.Push\(candidate\)/u);
  assert.match(appControllerSource, /StrCompare\(at, bestAt\) >= 0/u);
  assert.match(appControllerSource, /static FlushLiveLinkedPlayback\(\*\)/u);
  assert.doesNotMatch(appControllerSource, /savedSecond > 2 && seconds < savedSecond - 5/u);
  assert.match(appControllerSource, /static LinkedMediaTimelineKey\(mediaPath\)/u);
  assert.match(
    appControllerSource,
    /static LinkedMediaTimelineKey\(mediaPath\)[\s\S]*?pathKey := this\.PathKey\(mediaPath\)[\s\S]*?"path\|" pathKey/u,
  );
  assert.match(
    appControllerSource,
    /static SetLinkedMediaPlaybackPosition\(timelineKey,\s*seconds,\s*mediaPath := ""\)/u,
  );
  assert.doesNotMatch(appControllerSource, /HandlePipelineProgressSound/u);
  assert.match(appControllerSource, /static BeginPipelineTracking\(jobId\)/u);
  assert.match(appControllerSource, /static CompletePipelineSession\(\*\)/u);
  assert.match(appControllerSource, /static AnchorPipelineVlcPlayback\(jobId\)/u);
  assert.match(
    appControllerSource,
    /static AnchorPipelineVlcPlayback[\s\S]*?if !this\.IsValidVlcPlaybackSecond\(second\)/u,
  );
  assert.match(appControllerSource, /static PipelineAnchoredPlaybackSecond\(job\)/u);
  assert.match(appControllerSource, /static TickVlcPlaybackPosition\(\*\)/u);
  assert.match(appControllerSource, /static SharedMediaTimelineKey\(mediaPath\)/u);
  assert.match(
    appControllerSource,
    /static SharedMediaTimelineKey\(mediaPath\)[\s\S]*?pathKey := this\.PathKey\(mediaPath\)[\s\S]*?"path\|" pathKey/u,
  );
  assert.doesNotMatch(appControllerSource, /static SharedMediaTimelineKey\(mediaPath\)[\s\S]{0,500}?MediaNameKey/u);
  assert.match(appControllerSource, /static JobLinkedPlaybackPaths\(job\)/u);
  assert.match(appControllerSource, /vlcPlaybackTickCallback/u);
  assert.match(vlcControllerSource, /SeekAbsolutePosition\(targetSeconds \/ length\)/u);
  assert.match(vlcSetupSource, /"qt-continue", "0"/u);
  assert.match(
    appControllerSource,
    /VlcController\.OpenMedia\(\s*playbackPath,\s*switchSecond,\s*true,\s*shouldResume,\s*sourcePrecondition,\s*switchGuard\s*\)/u,
  );
  assert.match(
    appControllerSource,
    /formattedStartSecond := VlcController\.FormatNumber\(startSecond\)[\s\S]*?command \.= " --start-time=" formattedStartSecond[\s\S]*?itemStartOption := " :start-time=" formattedStartSecond/u,
  );
  assert.doesNotMatch(playbackChoice, /if !this\.IsValidVlcPlaybackSecond\(startSecond\)|startSecond := -1/u);
  assert.doesNotMatch(appControllerSource, /if \(resolvedSecond > startSecond\)/u);
  assert.doesNotMatch(playbackChoice, /ApplyVlcSeekOnce|ScheduleSeekToSecond|SetTimer/u);
  assert.match(
    appControllerSource,
    /static CurrentVlcSecondFromStatus[\s\S]*?NormalizePlaybackSecond\(VlcController\.PrecisePlaybackSecond\(status\)\)[\s\S]*?NormalizePlaybackSecond\(VlcController\.GetCurrentTime\(\)\)/u,
  );
  assert.doesNotMatch(appControllerSource, /JobManager\.BestReadyPlaybackPath\(job\)/u);
  assert.match(vlcControllerSource, /static MediaInputMrl\(mediaPath\)/u);
  assert.doesNotMatch(vlcControllerSource, /:start-time=/u);
  assert.match(
    vlcControllerSource,
    /static OpenMedia\(mediaPath[\s\S]*?dispatchTimeline := this\.PlaybackPositionSnapshotAtTick\(sourcePrecondition\)[\s\S]*?option=" this\.UrlEncode\("start-time=" this\.FormatNumber\(startSeconds\)\)[\s\S]*?option=" this\.UrlEncode\("start-paused"\)[\s\S]*?BeginSubtitleFallbackTimelineTransaction\([\s\S]*?mediaPath/u,
  );
  assert.match(
    vlcControllerSource,
    /dispatchAccepted := this\.SendCommand\(command, 350, true\)[\s\S]*?WaitForExactMedia\([\s\S]*?timelineToken[\s\S]*?FinalizeOpenMediaTimelineTransaction\([\s\S]*?openedMedia\.playlistId/u,
  );
  assert.match(
    vlcControllerSource,
    /static FinalizeOpenMediaTimelineTransaction[\s\S]*?ScheduleSeekToSecond\([\s\S]*?expectedPlaylistId/u,
  );
  assert.match(
    vlcControllerSource,
    /static OpenMedia\(mediaPath[\s\S]*?openedMedia\.timelineUserOwned := finalizeResult\.userOwned[\s\S]*?openedMedia\.timeline := finalizeResult\.timeline[\s\S]*?return openedMedia/u,
  );
  assert.match(vlcControllerSource, /static WaitForMediaFileReady\(mediaPath, timeoutMs := 45000\)/u);
  assert.match(vlcControllerSource, /static FormatTimecode\(seconds, includeStart := false\)/u);
  assert.doesNotMatch(vlcControllerSource, /seekResumeAfterSuccess|seekRestorePlaybackState/u);
  assert.match(appControllerSource, /return VlcController\.SetPlaybackState\(shouldResume, snapshot\.status\)/u);
  assert.match(
    vlcControllerSource,
    /static OpenMedia\(mediaPath, startSeconds := -1, keepPausedUntilSeeked := false, resumeAfterSeek := false,\s*sourcePrecondition := "", operationGuard := ""\)/u,
  );
  assert.match(
    vlcControllerSource,
    /command := "in_play&input=" this\.UrlEncode\(this\.MediaInputMrl\(mediaPath\)\)[\s\S]*?this\.SendCommand\(command, 350, true\)/u,
  );
  assert.match(vlcControllerSource, /return "file:\/\/\/" normalized/u);
  assert.match(
    vlcControllerSource,
    /static ScheduleSeekToSecond\(mediaPath, seconds, keepPausedUntilSeeked := false, resumeAfterSeek := false,\s*expectedPlaylistId := "", operationSession := "", expectedCurrentTimeline := "",\s*timelineToken := 0\)/u,
  );
  assert.match(
    vlcControllerSource,
    /static TryScheduledSeek\(token, mediaPath, targetSeconds, expectedPlaylistId, operationSession,\s*\r?\n\s*restorePlaybackState, resumeAfterSuccess, baselineSecond, baselineState,\s*\r?\n\s*baselineReady, scheduledTick, \*\)/u,
  );
  assert.match(vlcControllerSource, /static CancelScheduledSeek\(userOwnsTimeline := false\)/u);
  assert.doesNotMatch(vlcControllerSource, /static WaitForMediaReady\(/u);
  assert.doesNotMatch(vlcControllerSource, /static WaitForMediaSeekable/u);
  assert.doesNotMatch(vlcControllerSource, /static SeekToSecond\(|static SeekWhenReady\(/u);
  assert.match(vlcControllerSource, /Abs\(currentSeconds - targetSeconds\) <= this\.playbackRestoreToleranceSeconds/u);
  assert.doesNotMatch(vlcControllerSource, /lastSeekTick := 0/u);
  assert.match(vlcControllerSource, /return length \* this\.Clamp\(position, 0, 1\)/u);
  assert.match(vlcControllerSource, /fileName:\s*""/u);
  assert.doesNotMatch(vlcControllerSource, /StrLower\(media\.fileName\) = targetFileName/u);
});

test("enhanced VLC switch fails closed and commits only a freshly confirmed exact session", () => {
  const appControllerSource = readAppControllerSource();
  const switchStart = appControllerSource.indexOf("    static SwitchJobToEnhancedPlayback");
  const switchEnd = appControllerSource.indexOf("    static BeginVlcMediaSwitchGrace", switchStart);
  const body = appControllerSource.slice(switchStart, switchEnd);

  assert.ok(switchStart >= 0 && switchEnd > switchStart);
  const initialSnapshotIndex = body.indexOf("snapshot := VlcController.GetCurrentSessionSnapshot()");
  const exactInitialIndex = body.indexOf("!this.IsExactVlcSessionSample(currentMedia, snapshot.status)");
  const pendingSeekGuardIndex = body.indexOf("VlcController.IsScheduledSeekPendingFor(", exactInitialIndex);
  const positionGuardIndex = body.indexOf("!this.ShouldRestoreVlcPlaybackSecond(switchSecond)");
  const stateGuardIndex = body.indexOf("!state.isPlaying && !state.isPaused");
  const adoptionInvalidationIndex = body.indexOf("this.vlcSessionAdoptionToken += 1");
  const switchLockIndex = body.indexOf("this.BeginVlcMediaSwitchLock(job.id, 20000)");
  const cancelSubtitleIndex = body.indexOf("this.CancelActiveSubtitleLoad(false)", switchLockIndex);
  const tokenAllocationIndex = body.indexOf("this.vlcMediaSwitchToken += 1", cancelSubtitleIndex);
  const sourceCaptureIndex = body.indexOf(
    "sourcePrecondition := VlcController.CapturePlaybackPositionSnapshot(",
    tokenAllocationIndex,
  );
  const postCaptureGuardIndex = body.indexOf(
    "processChanged := this.ObserveVlcProcessGeneration()",
    sourceCaptureIndex,
  );
  const sourceValidationIndex = body.indexOf('if (sourcePrecondition.mediaKey = ""', postCaptureGuardIndex);
  const reboundPositionIndex = body.indexOf(
    "switchSecond := this.NormalizePlaybackSecond(sourcePrecondition.playbackSecond)",
    sourceValidationIndex,
  );
  const guardBindIndex = body.indexOf("switchGuard := ObjBindMethod(", reboundPositionIndex);
  const openIndex = body.indexOf("try openedMedia := VlcController.OpenMedia(", guardBindIndex);
  assert.ok(
    initialSnapshotIndex > 0 &&
      exactInitialIndex > initialSnapshotIndex &&
      pendingSeekGuardIndex > exactInitialIndex &&
      positionGuardIndex > pendingSeekGuardIndex &&
      stateGuardIndex > positionGuardIndex &&
      adoptionInvalidationIndex > stateGuardIndex &&
      switchLockIndex > adoptionInvalidationIndex &&
      cancelSubtitleIndex > switchLockIndex &&
      tokenAllocationIndex > cancelSubtitleIndex &&
      sourceCaptureIndex > tokenAllocationIndex &&
      postCaptureGuardIndex > sourceCaptureIndex &&
      sourceValidationIndex > postCaptureGuardIndex &&
      reboundPositionIndex > sourceValidationIndex &&
      guardBindIndex > reboundPositionIndex &&
      openIndex > guardBindIndex,
  );
  assert.match(
    body,
    /IsScheduledSeekPendingFor\(currentMedia\.path, currentMedia\.playlistId\)[\s\S]*?if !this\.ShouldRestoreVlcPlaybackSecond\(switchSecond\)\s*\r?\n\s*return false[\s\S]*?if !state\.isPlaying && !state\.isPaused\s*\r?\n\s*return false/u,
  );
  assert.match(
    body,
    /sourcePrecondition\.mediaKey != currentMediaKey[\s\S]*?sourcePrecondition\.playlistId != currentMedia\.playlistId[\s\S]*?sourcePrecondition\.playbackSecond < 0[\s\S]*?sourcePrecondition\.playbackState != "playing"[\s\S]*?sourcePrecondition\.playbackState != "paused"/u,
  );
  assert.match(
    body,
    /switchGuard := ObjBindMethod\(\s*this,\s*"IsVlcMediaSwitchOperationCurrent",\s*job\.id,\s*switchProcessId,\s*switchGeneration\s*\)[\s\S]*?VlcController\.OpenMedia\(\s*playbackPath,\s*switchSecond,\s*true,\s*shouldResume,\s*sourcePrecondition,\s*switchGuard\s*\)/u,
  );

  const generationAbortIndex = body.indexOf("if (processChanged", openIndex);
  const openedMediaGuardIndex = body.indexOf("if !IsObject(openedMedia)", generationAbortIndex);
  const generationAbortBody = body.slice(generationAbortIndex, openedMediaGuardIndex);
  assert.ok(generationAbortIndex > openIndex && openedMediaGuardIndex > generationAbortIndex);
  assert.match(
    generationAbortBody,
    /switchGeneration != this\.vlcMediaSwitchToken\) \{[\s\S]*?ReleaseVlcMediaSwitchLock\(job\.id\)[\s\S]*?return false/u,
  );

  const confirmationIndex = body.indexOf("confirmation := VlcController.GetCurrentSessionSnapshot()");
  const freshExactIndex = body.indexOf("!this.IsExactVlcSessionSample(confirmation.media, confirmation.status)");
  const playlistGuardIndex = body.indexOf("confirmation.media.playlistId != openedMedia.playlistId");
  const pathGuardIndex = body.indexOf("!this.PathsMatch(confirmation.media.path, playbackPath)");
  const commitIndex = body.indexOf('this.vlcSubtitleLoadKey := ""');
  assert.ok(
    confirmationIndex > openIndex &&
      freshExactIndex > confirmationIndex &&
      playlistGuardIndex > freshExactIndex &&
      pathGuardIndex > playlistGuardIndex &&
      commitIndex > pathGuardIndex,
  );
  assert.match(
    body,
    /confirmation\.media\.playlistId != openedMedia\.playlistId[\s\S]*?confirmation\.media\.path = ""[\s\S]*?!this\.PathsMatch\(confirmation\.media\.path, playbackPath\)[\s\S]*?return false/u,
  );
});

test("TypeMate-owned VLC shell launch saves the live session and owns one path-bound adoption", () => {
  const appControllerSource = readAppControllerSource();
  const openStart = appControllerSource.indexOf("    static OpenVlcPlaybackChoice");
  const openEnd = appControllerSource.indexOf("    static LaunchVlcMedia", openStart);
  const body = appControllerSource.slice(openStart, openEnd);

  assert.ok(openStart >= 0 && openEnd > openStart);
  const snapshotIndex = body.indexOf("previousSession := VlcController.GetCurrentSessionSnapshot()");
  const rememberIndex = body.indexOf(
    "this.RememberVlcPlaybackPosition(previousMedia, true, previousSession.status)",
    snapshotIndex,
  );
  const resolveIndex = body.indexOf("startSecond := liveStartSecond >= 0", rememberIndex);
  const adoptionInvalidationIndex = body.indexOf("this.vlcSessionAdoptionToken += 1");
  const launchIndex = body.indexOf(
    "this.LaunchVlcMedia(mediaPath, startSecond, subtitlePath, startPaused)",
    adoptionInvalidationIndex,
  );
  const adoptionIndex = body.indexOf(
    'this.ScheduleVlcMediaSessionAdoption(mediaPath, "", previousPlaylistId)',
    launchIndex,
  );
  assert.ok(
    snapshotIndex > 0 &&
      rememberIndex > snapshotIndex &&
      resolveIndex > rememberIndex &&
      adoptionInvalidationIndex > resolveIndex &&
      launchIndex > adoptionInvalidationIndex &&
      adoptionIndex > launchIndex,
  );
  assert.equal((body.match(/LaunchVlcMedia\(/gu) || []).length, 1);
  assert.doesNotMatch(
    body,
    /VlcController\.OpenMedia|isLaunchRequest|mediaOpened|catch as err|openGeneration|vlcMediaSwitchToken/u,
  );
});

test("opening media can recover a stalled bundled VLC without closing a working player", (t) => {
  const ahk = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-vlc-recovery-"));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const script = path.join(folder, "recover.ahk");
  const source = readAppControllerSource();
  const start = source.indexOf("    static RecoverUnresponsiveBundledVlc()");
  const end = source.indexOf("    static VlcSubtitlePathForMedia(", start);
  assert.ok(start >= 0 && end > start);
  const recovery = source.slice(start, end).replace(/\bProcess(Exist|GetPath|Close|WaitClose)\(/gu, "FakeProcess$1(");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon

class App {
    static vlcProcessId := 42
    static vlcProcessSeenTick := A_TickCount - 6000
    static player := A_ScriptDir "\player\vlc-3.0.24\vlc.exe"
    static closed := false
    static saved := 0
    static FlushObservedVlcPlaybackOnSwitch() => this.saved += 1
    static FlushLiveLinkedPlayback() => this.saved += 1
    static ResetVlcProcessGenerationState() => this.vlcProcessId := 0
${recovery}
}

class VlcController {
    static window := 0
    static replies := []
    static FindMainWindow() => this.window
    static HasHttpResponse(timeout) => this.replies.Length ? this.replies.RemoveAt(1) : false
}
FakeProcessGetPath(pid) => App.player
FakeProcessExist(name) => App.closed ? 0 : App.vlcProcessId
FakeProcessClose(pid) => App.closed := pid = App.vlcProcessId
FakeProcessWaitClose(pid, timeout) => !App.closed

Fail(message) {
    FileAppend(message, "*", "UTF-8")
    ExitApp(1)
}
App.vlcProcessSeenTick := A_TickCount
if App.RecoverUnresponsiveBundledVlc()
    Fail("A player that was just discovered must be allowed to start.")
App.vlcProcessSeenTick := A_TickCount - 6000
VlcController.window := 10
if App.RecoverUnresponsiveBundledVlc()
    Fail("A live window must be preserved.")
VlcController.window := 0
VlcController.replies := [false, true]
if App.RecoverUnresponsiveBundledVlc()
    Fail("A belated HTTP reply must keep the player running.")
installed := App.player
App.player := A_ScriptDir "\external\vlc.exe"
if App.RecoverUnresponsiveBundledVlc()
    Fail("An external installation must be preserved.")
App.player := installed
if !App.RecoverUnresponsiveBundledVlc() || !App.closed || App.vlcProcessId || App.saved != 2
    Fail("The stalled bundled player was not recovered with its last known position.")
ExitApp(0)
`, "utf8");
  const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], {
    cwd: folder, timeout: 10000, encoding: "utf8", windowsHide: true,
  });
  assert.equal(result.status, 0, result.stdout + result.stderr);
});

test("VLC media readiness timeout is fail-closed", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const start = source.indexOf("    static WaitForMediaFileReady");
  const end = source.indexOf("    static seekScheduleToken", start);
  const body = source.slice(start, end);

  assert.ok(start >= 0 && end > start);
  assert.match(body, /while \(A_TickCount < deadline\)/u);
  assert.match(body, /size > 0 && size = lastSize[\s\S]*?A_TickCount - stableSince >= 500[\s\S]*?return true/u);
  assert.match(body, /Sleep\(250\)[\s\S]*?\}\s*\r?\n\s*return false\s*\r?\n\s*\}/u);
  assert.doesNotMatch(body, /return FileExist\(mediaPath\)|return size > 0/u);
});

test("AVCHD MTS and audio media are prepared as MP4 playback media", () => {
  const appUtilSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_util.ahk"), "utf8");
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  const jobsSource = readJobManagerSource();
  assert.match(appUtilSource, /mediaExtensionsRegex := "i\)\^\(aac\|aif\|aiff\|avi\|flac\|m2t\|m2ts/u);
  assert.match(appUtilSource, /mts\|oga\|ogg\|opus/u);
  assert.match(appUtilSource, /static PlaybackConversionVideoExtensionsPattern\(\)[\s\S]*m2t\|m2ts\|mts/u);
  assert.match(appUtilSource, /static IsPlaybackConversionVideoFile\(path\)/u);
  assert.match(dashboardSource, /case "avi", "m2t", "m2ts"[\s\S]*"mts"/u);
  assert.match(jobsSource, /static MediaNeedsPlaybackConversion\(path\)/u);
  assert.match(
    jobsSource,
    /static MediaPreparationNeedsVideoConversion\(job\)[\s\S]*?!this\.IsVideoPath\(job\.mediaPath\)/u,
  );
  assert.match(jobsSource, /AppUtil\.IsPlaybackConversionVideoFile\(path\)/u);
  assert.match(
    jobsSource,
    /this\.IsVideoPath\(job\.mediaPath\) && !this\.MediaNeedsPlaybackConversion\(job\.mediaPath\)/u,
  );
  assert.match(jobsSource, /static PipelinePreparedExportSourcePath\(job\)/u);
  assert.match(jobsSource, /!this\.MediaPreparationNeedsVideoConversion\(job\)/u);
  assert.match(jobsSource, /static ExportPreparedPlaybackToDesktop\(job\)/u);
  assert.match(jobsSource, /this\.ExportPreparedPlaybackToDesktop\(job\)/u);
  assert.match(jobsSource, /MediaActions\.DesktopOutputPath\(namingPath, suffix, outputExt\)/u);
  assert.match(jobsSource, /"desktopPreparedPlaybackPath"/u);
  assert.match(jobsSource, /MediaFolderWatcher\.IgnoreExistingPath\(destPath\)/u);
  assert.match(jobsSource, /\$mediaNeedsPlaybackConversion = __MEDIA_NEEDS_PLAYBACK_CONVERSION__/u);
  assert.match(jobsSource, /\$preparedPlaybackMarkerPath = \$preparedPlaybackPath \+ '\.playback-v2\.done'/u);
  assert.match(jobsSource, /\$enhancedPlaybackMarkerPath = \$enhancedPlaybackPath \+ '\.playback-v2\.done'/u);
  assert.match(jobsSource, /if \(\$mediaIsVideo -and -not \$mediaNeedsPlaybackConversion\)/u);
  assert.match(jobsSource, /Preparing optimized MP4 playback file from transport-stream video/u);
  assert.match(jobsSource, /'yadif=mode=0:parity=auto:deint=interlaced,fps=25'/u);
  assert.match(jobsSource, /'-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20'/u);
  assert.match(jobsSource, /'keyint=50:min-keyint=25:scenecut=0'/u);
  assert.match(jobsSource, /Optimized MP4 playback failed; trying stream-copy remux/u);
  assert.match(jobsSource, /'-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k'/u);
  assert.match(
    jobsSource,
    /Append-FileToLog 'prepared playback remux ffmpeg stderr'[\s\S]*?Set-Content -LiteralPath \$preparedPlaybackMarkerPath/u,
  );
  assert.match(jobsSource, /Preparing black-screen VLC video from audio source/u);
  assert.match(
    jobsSource,
    /"__MEDIA_NEEDS_PLAYBACK_CONVERSION__", this\.MediaPreparationNeedsVideoConversion\(job\) \? "\$true" : "\$false"/u,
  );
});

test("audio jobs create and reuse black-screen playback", { skip: process.platform !== "win32" }, (t) => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/job_manager/transcription_scripts.ahk"), "utf8");
  const start = source.indexOf("function Prepare-PlaybackBaseMedia()");
  const end = source.indexOf("function Prepare-EnhancedAudio()", start);
  assert.ok(start >= 0 && end > start);

  const temp = fs.realpathSync(os.tmpdir());
  const directory = fs.mkdtempSync(path.join(temp, "typemate-audio-playback-"));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(directory)), temp);
    fs.rmSync(directory, { recursive: true, force: true });
  });
  const script = `
$ErrorActionPreference = 'Stop'
$media = Join-Path $PWD 'source.wav'
$chunkDir = $PWD.Path
$preparedPlaybackPath = Join-Path $PWD 'playback.mp4'
$preparedPlaybackMarkerPath = $preparedPlaybackPath + '.playback-v2.done'
$mediaIsVideo = $false
$mediaNeedsPlaybackConversion = $true
$durationSeconds = 10
$ffmpeg = 'fixture'
$script:ffmpegRuns = 0

function Write-Log {}
function Write-ProgressState {}
function Append-FileToLog {}
function Test-OutputReady($path) { return [IO.File]::Exists($path) }
function Invoke-ToolWithFfmpegProgress($tool, $arguments) {
    $script:ffmpegRuns++
    # The original WAV has no video stream. FFmpeg needs a generated video input.
    if ($arguments -notcontains 'lavfi') { return 1 }
    [IO.File]::WriteAllText($arguments[-1], 'prepared playback')
    return 0
}

${source.slice(start, end)}

if ((Prepare-PlaybackBaseMedia) -ne $preparedPlaybackPath) {
    throw 'Audio preparation failed to create a playback video.'
}
if ((Prepare-PlaybackBaseMedia) -ne $preparedPlaybackPath -or $script:ffmpegRuns -ne 1) {
    throw 'Audio preparation regenerated an already prepared playback video.'
}
`;
  const result = childProcess.spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-EncodedCommand", Buffer.from(script, "utf16le").toString("base64"),
  ], { cwd: directory, encoding: "utf8", timeout: 15_000, windowsHide: true });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
});

test("subtitle preparation reuses the original audio after a failed encode", { skip: process.platform !== "win32" }, (t) => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/job_manager/transcription_scripts.ahk"), "utf8");
  const start = source.indexOf("function Prepare-EnhancedAudio()");
  const end = source.indexOf("function Prepare-EnhancedPlayback(", start);
  assert.ok(start >= 0 && end > start);

  const temp = fs.realpathSync(os.tmpdir());
  const directory = fs.mkdtempSync(path.join(temp, "typemate-audio-prepare-"));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(directory)), temp);
    fs.rmSync(directory, { recursive: true, force: true });
  });
  const script = [
    "$ErrorActionPreference = 'Stop'",
    "$chunkDir = $PWD.Path",
    "$media = Join-Path $chunkDir 'source.wav'",
    "$deepFilterPath = Join-Path $chunkDir 'filter.exe'",
    "$enhancedAudioPath = Join-Path $chunkDir 'audio.m4a'",
    "$enhancePlanPath = Join-Path $chunkDir 'plan.json'",
    "$pipelineEnhanceAudioEnabled = $true",
    "$script:encodePasses = 0",
    "Set-Content -LiteralPath $enhancePlanPath -Value (@{ enabled = $true; useDeepFilter = $true; attenLimDb = 12 } | ConvertTo-Json)",
    "function Write-Log {}",
    "function Write-ProgressState {}",
    "function Append-FileToLog {}",
    "function Get-SmoothProgressEstimate { return 30 }",
    "function Format-Invariant($value) { return [string]$value }",
    "function Test-OutputReady($file) { return [IO.File]::Exists($file) }",
    "function Invoke-ToolWithSmoothProgress($tool, $arguments) {",
    "    $output = $arguments[-1]",
    "    if ($arguments -contains '-D') { $output = Join-Path $arguments[-2] ([IO.Path]::GetFileName($output)) }",
    "    [IO.File]::WriteAllText($output, 'wav fixture')",
    "    return 0",
    "}",
    "function Invoke-ToolWithFfmpegProgress($tool, $arguments) {",
    "    $script:encodePasses++",
    "    [IO.File]::WriteAllText($arguments[-1], 'audio fixture')",
    "    if ($script:encodePasses -eq 1) { return 1 }",
    "    return 0",
    "}",
    source.slice(start, end),
    "if ((Prepare-EnhancedAudio) -ne '' -or $script:encodePasses -ne 0) { throw 'Unavailable filter should leave the source alone.' }",
    "Set-Content -LiteralPath $deepFilterPath -Value 'filter fixture'",
    "if ((Prepare-EnhancedAudio) -ne '' -or (Test-Path -LiteralPath $enhancedAudioPath)) { throw 'A partial result must not be available for playback.' }",
    "if ((Prepare-EnhancedAudio) -ne $enhancedAudioPath -or $script:encodePasses -ne 2) { throw 'The retry should encode a fresh audio track.' }",
    "if ((Prepare-EnhancedAudio) -ne $enhancedAudioPath -or $script:encodePasses -ne 2) { throw 'The prepared track should be reused.' }",
    "if (@(Get-ChildItem -LiteralPath $chunkDir -Recurse -File | Where-Object { $_.Extension -eq '.wav' }).Count) { throw 'Temporary extraction files remain.' }",
  ].join("\n");
  const result = childProcess.spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-EncodedCommand", Buffer.from(script, "utf16le").toString("base64"),
  ], { cwd: directory, encoding: "utf8", timeout: 15_000, windowsHide: true });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
});

test("TypeMate status bar shows pipeline stage progress without filename", () => {
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "prepare_video",
      progressPercent: 22,
    }),
    "$(sync~spin) Подготовка видео: 22%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_extract",
      progressPercent: 45,
    }),
    "$(sync~spin) Подготовка звука: 45%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_deepfilter",
      progressPercent: 22,
    }),
    "$(sync~spin) Очистка звука нейросетью: 22%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_normalize",
      progressPercent: 78,
    }),
    "$(sync~spin) Программная очистка звука: 78%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_audio",
      progressPercent: 2,
    }),
    "$(sync~spin) Очистка звука: 2%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_playback",
      progressPercent: 78,
    }),
    "$(sync~spin) Обновление видео: 78%",
  );
  assert.equal(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "transcription",
      progressPercent: 48,
    }),
    "$(sync~spin) Расшифровка: 48%",
  );
  assert.equal(
    api.resolveStatusBarDisplayJob(
      {
        activeJobId: "ready-job",
        jobs: [
          {
            id: "ready-job",
            status: "ready",
            hasSubtitle: true,
            subtitlePath: "C:\\jobs\\ready.srt",
            mediaPath: "C:\\media\\ready.mp4",
            mediaFileName: "ready.mp4",
          },
          {
            id: "running-job",
            status: "transcribing",
            hasSubtitle: false,
            progressPhase: "transcription",
            progressPercent: 20,
            progressText: "Расшифровка: 20%",
            mediaPath: "C:\\media\\running.mp4",
            mediaFileName: "running.mp4",
          },
        ],
      },
      { filename: "ready.mp4", path: "C:\\media\\ready.mp4" },
    )?.id,
    "running-job",
  );
  assert.equal(
    api.statusBarProgressText(
      api.resolveStatusBarDisplayJob(
        {
          activeJobId: "ready-job",
          jobs: [
            {
              id: "ready-job",
              status: "ready",
              hasSubtitle: true,
              subtitlePath: "C:\\jobs\\ready.srt",
            },
            {
              id: "running-job",
              status: "transcribing",
              progressText: "Расшифровка: 20%",
              progressPhase: "transcription",
              progressPercent: 20,
            },
          ],
        },
        null,
      ),
    ),
    "$(sync~spin) Расшифровка: 20%",
  );
  assert.equal(
    api.statusBarProgressText({
      status: "ready",
      hasSubtitle: true,
      progressPhase: "polish_text",
      progressPercent: 95,
      progressText: "ИИ-проверка: 1817/2207",
    }),
    "$(wand) ИИ-проверка: 1817/2207",
  );
  assert.equal(
    api.statusBarProgressText({
      status: "ready",
      hasSubtitle: true,
      progressPhase: "polish_text",
      progressPercent: 95,
    }),
    "$(wand) ИИ-проверка: 95%",
  );
  assert.equal(
    api.statusBarProgressText({
      status: "ready",
      hasSubtitle: true,
      polishPaused: true,
      progressPhase: "polish_paused",
      progressPercent: 82,
      progressText: "ИИ-проверка на паузе: 1610/2207",
    }),
    "$(debug-pause) ИИ-проверка на паузе: 1610/2207",
  );
  assert.equal(
    api.statusBarProgressText({
      status: "queued",
    }),
    "$(clock) Ждет запуска...",
  );
  assert.equal(
    api.isAutocompleteReadyJob({
      status: "ready",
      hasSubtitle: true,
      subtitlePath: "C:\\jobs\\Interview.srt",
      transcriptPolished: false,
    }),
    true,
  );
  assert.doesNotMatch(
    api.statusBarProgressText({
      mediaBaseName: "Фокус Группа Астана",
      status: "transcribing",
      progressPhase: "enhance_extract",
      progressPercent: 2,
    }),
    /Фокус Группа/u,
  );
});

test("TypeMate status indicator uses one clickable block", () => {
  assert.equal(api.formatTypeMateAppStatusText(true), "TypeMate ●");
  assert.match(api.formatTypeMateAppStatusText(false), /Запустить TypeMate/u);
  assert.match(api.formatTypeMateAppStatusTooltip(true), /запущен/u);
  assert.match(api.formatTypeMateAppStatusTooltip(false), /не запущен/u);
});

test("TypeMate status bar primary click mirrors dashboard pause/resume/stop", () => {
  assert.deepEqual(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      polishRunning: true,
      progressPhase: "polish_text",
    }),
    {
      action: "pausePolishJob",
      label: "Пауза",
      message: "Ставлю ИИ-проверку на паузу…",
    },
  );
  assert.deepEqual(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      polishPaused: true,
      progressPhase: "polish_paused",
      progressText: "ИИ-проверка на паузе: 500/2206",
    }),
    {
      action: "polishJobSubtitle",
      label: "Продолжить",
      message: "Продолжаю ИИ-проверку…",
    },
  );
  assert.deepEqual(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      polishRunning: true,
      progressPhase: "polish_paused",
      progressText: "ИИ-проверка на паузе: 0/2206",
    }),
    {
      action: "polishJobSubtitle",
      label: "Продолжить",
      message: "Продолжаю ИИ-проверку…",
    },
  );
  assert.equal(api.isJobPolishInProgress({ polishRunning: true, progressPhase: "polish_paused" }), false);
  assert.deepEqual(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      status: "transcribing",
      progressPhase: "enhance_audio",
      canStop: true,
    }),
    {
      action: "stopJob",
      label: "Остановить",
      message: "Останавливаю задачу…",
    },
  );
  assert.deepEqual(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      status: "failed",
      canResume: true,
    }),
    {
      action: "resumeJob",
      label: "Продолжить",
      message: "Продолжаю распознавание…",
    },
  );
  assert.equal(
    api.resolveStatusBarPrimaryJobAction({
      id: "job1",
      status: "ready",
      hasSubtitle: true,
    }),
    null,
  );
  assert.match(
    api.statusBarTooltip({
      id: "job1",
      polishPaused: true,
      progressPhase: "polish_paused",
      progressText: "ИИ-проверка на паузе: 500/2206",
      mediaBaseName: "Интервью",
    }),
    /Клик: продолжить/u,
  );

  const launchSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_launch.ahk"), "utf8");
  const statusBarSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typemate-status-bar.js"),
    "utf8",
  );
  const jobActionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typemate-job-actions.js"),
    "utf8",
  );
  assert.match(launchSource, /job-action\.signal/u);
  assert.match(launchSource, /ConsumeJobActionSignal/u);
  assert.match(launchSource, /ScheduleJobAction/u);
  assert.match(launchSource, /DashboardBridge\.HandleActionMessage\(action, jobId\)/u);
  assert.match(launchSource, /wParam = 6/u);
  assert.match(jobActionsSource, /requestTypeMateJobAction/u);
  assert.match(statusBarSource, /resolveStatusBarPrimaryJobAction/u);
  assert.match(statusBarSource, /resolveStatusBarDisplayJob/u);
  assert.match(statusBarSource, /requestTypeMateJobAction\(primary\.action,\s*job\.id\)/u);
});

test("TypeMate process detector parses Windows tasklist CSV", () => {
  assert.equal(api.firstCsvField('"TypeMate.exe","1234","Console","1","120 000 K"'), "TypeMate.exe");
  assert.equal(api.parseTasklistHasProcess('"TypeMate.exe","1234","Console","1","120 000 K"'), true);
  assert.equal(api.parseTasklistHasProcess('"Code.exe","4321","Console","1","240 000 K"'), false);
  assert.equal(api.parseTasklistHasProcess("INFO: No tasks are running which match the specified criteria."), false);
});

test("TypeMate launch command is recovered from Windows startup entry", () => {
  const regOutput = `
HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Run
    TypeMate    REG_SZ    "C:\\dev\\TypeMate\\dist\\TypeMate.exe" --background
`;
  assert.equal(api.parseRegQueryValue(regOutput, "TypeMate"), '"C:\\dev\\TypeMate\\dist\\TypeMate.exe" --background');
  assert.deepEqual(api.splitWindowsCommandLine('"C:\\dev\\TypeMate\\dist\\TypeMate.exe" --background'), [
    "C:\\dev\\TypeMate\\dist\\TypeMate.exe",
    "--background",
  ]);
  assert.deepEqual(api.parseTypeMateStartupCommand('"C:\\dev\\TypeMate\\dist\\TypeMate.exe"'), {
    file: "C:\\dev\\TypeMate\\dist\\TypeMate.exe",
    args: ["--background"],
    cwd: "C:\\dev\\TypeMate\\dist",
  });
});

test("Sage batches resume at the next cue and never publish a partial response", (t) => {
  const ahk = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-sage-resume-"));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const script = path.join(folder, "resume.ahk");
  const source = readJobManagerSource();
  const start = source.indexOf("    static polishCheckpointInterval");
  const end = source.indexOf("    static WritePolishSentenceProgress(", start);
  assert.ok(start >= 0 && end > start);
  const methods = source.slice(start, end);
  fs.writeFileSync(script, "\uFEFF" + String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.resolve(__dirname, "../includes/vscode_extension_setup.ahk")}
class AppPaths {
    static UserDataDir() => A_ScriptDir
    static UserDataFile(name) => A_ScriptDir "\" name
}
class Job {
    static polishActiveToken := 1
    static calls := []
    static running := true
    static broken := false
    static PolishSourceRevision(job) => "same"
    static ShouldAbortPolishRun(job, token) => this.running && this.calls.Length = 1
    static IsPolishPauseRequested(job) => true
    static SavePolishCheckpoint(job, revision, done, total, corrected, rows, force := false) {
        job.saved := {sourceRevision: revision, done: done, total: total, corrected: corrected.Clone(), reviewRows: rows.Clone()}
    }
    static WritePolishPausedProgress(*) => true
    static WritePolishSentenceProgress(*) => true
    static IsSubtitleGapPlaceholderText(text) => false
    static CleanupTranscriptText(text) => text
    static PolishReviewChange(timeLine, before, after) => {before: before, after: after}
${methods}
}
TypeMateSageApplyToTexts(batch, &applied, &rows, *) {
    Job.calls.Push(batch.Clone())
    output := []
    for text in batch {
        output.Push(text "!")
        rows.Push({kind: "auto", before: text, after: text "!"})
    }
    applied := batch.Length
    return Job.broken ? [] : output
}
setting := VSCodeExtensionSettings.NumberSetting("sageBatchSize")
for pair in [["bad", setting.default], ["0", setting.min], ["99", setting.max], ["6", 6]] {
    IniWrite(pair[1], VSCodeExtensionSettings.SettingsPath(), VSCodeExtensionSettings.section, setting.id)
    if VSCodeExtensionSettings.ReadNumber(setting) != pair[2] || VSCodeExtensionSettings.ReadNumber(setting) != pair[2]
        ExitApp(5)
}
records := [], state := {}, paused := false, changes := [], suggestions := []
loop 11
    records.Push({text: "Слово " A_Index})
Job.ApplyRussianGrammarToSubtitleRecords(records, &changes, &suggestions, true, state, &paused)
if !paused || state.saved.done != 6 || records[1].text != "Слово 1" || Job.calls.Length != 1
    ExitApp(1)
Job.running := false
Job.broken := true
failed := false
try Job.ApplyRussianGrammarToSubtitleRecords(records, &changes, &suggestions, true, state, &paused, state.saved)
catch
    failed := true
if !failed || state.saved.done != 6 || records[1].text != "Слово 1"
    ExitApp(2)
Job.broken := false
Job.ApplyRussianGrammarToSubtitleRecords(records, &changes, &suggestions, true, state, &paused, state.saved)
if paused || Job.calls[3][1] != "Слово 7" || Job.calls[3].Length != 4 || Job.calls[4].Length != 1 || changes.Length != 11
    ExitApp(3)
for i, record in records
    if record.text != "Слово " i "!" || changes[i].after != record.text
        ExitApp(4)
ExitApp(0)
`, "utf8");
  const run = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { windowsHide: true, timeout: 10000, encoding: "utf8" });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("media dashboard actions use one job list and robust job process controls", () => {
  const dashboardCore = readDashboardCore();
  const dashboardSource = readDashboardSources();
  const jobsSource = readJobManagerSource();
  const vlcSettingsSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_behavior_settings.ahk"), "utf8");
  const shellSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_shell.ahk"), "utf8");

  const panelsCore = dashboardCore.slice(dashboardCore.indexOf("class DashboardPanels"));
  const jobPanelStart = panelsCore.indexOf("static JobPanelHtml()");
  const jobPanelEnd = panelsCore.indexOf("static JobListHtml()", jobPanelStart);
  assert.ok(jobPanelStart >= 0 && jobPanelEnd > jobPanelStart);
  const jobPanel = panelsCore.slice(jobPanelStart, jobPanelEnd);

  const settingsStart = panelsCore.indexOf("static SettingsHtml()");
  const settingsEnd = panelsCore.indexOf("static DependenciesHtml()", settingsStart);
  assert.ok(settingsStart >= 0 && settingsEnd > settingsStart);
  const settingsPanel = panelsCore.slice(settingsStart, settingsEnd);

  const mediaSettingsStart = panelsCore.indexOf("static MediaSettingsHtml()");
  const mediaSettingsEnd = panelsCore.indexOf("static TranscriptTextRulesHtml()", mediaSettingsStart);
  assert.ok(mediaSettingsStart >= 0 && mediaSettingsEnd > mediaSettingsStart);
  const mediaSettings = panelsCore.slice(mediaSettingsStart, mediaSettingsEnd);

  assert.match(settingsPanel, /MediaSettingsHtml\(\)/u);
  assert.match(settingsPanel, /SettingsCollapsibleGroupOpen\(\s*"VLC",\s*false/u);
  assert.match(settingsPanel, /SettingsCollapsibleGroupOpen\(\s*"Обслуживание",\s*false/u);
  assert.match(settingsPanel, /SettingsCollapsibleGroupOpen\(\s*"Основное"/u);
  assert.match(settingsPanel, /SettingsCollapsibleGroupOpen\(\s*"Расшифровка"/u);
  const vlcSection = settingsPanel.indexOf('SettingsCollapsibleGroupOpen("VLC"');
  const maintenanceSection = settingsPanel.indexOf('SettingsCollapsibleGroupOpen("Обслуживание"');
  const generalSection = settingsPanel.indexOf('SettingsCollapsibleGroupOpen("Основное"');
  const mediaSection = settingsPanel.indexOf('SettingsCollapsibleGroupOpen("Расшифровка"');
  assert.ok(vlcSection < maintenanceSection && maintenanceSection < generalSection && generalSection < mediaSection);
  assert.match(mediaSettings, /SettingToggleRow\(\s*"vlcAutoSwitchEnhancedPlayback"/u);
  assert.doesNotMatch(mediaSettings, /TranscriptFillerRow\(|TranscriptTextRulesHtml\(/u);
  assert.doesNotMatch(settingsPanel, /VSCodeSettingsHtml\(/u);
  const vscodePanelStart = panelsCore.indexOf("static VSCodePanelHtml()");
  const vscodePanelEnd = panelsCore.indexOf("static SettingsHtml()", vscodePanelStart);
  assert.ok(vscodePanelStart >= 0 && vscodePanelEnd > vscodePanelStart);
  const vscodePanel = panelsCore.slice(vscodePanelStart, vscodePanelEnd);
  assert.match(vscodePanel, /VSCodeSettingsHtml\(\)/u);
  assert.doesNotMatch(jobPanel, /SettingToggleRow\(\s*"vlcAutoSwitchEnhancedPlayback"/u);
  assert.match(jobPanel, /JobListHtml\(\)/u);
  assert.match(jobPanel, /TranscriptTextRulesHtml\(\)/u);
  assert.doesNotMatch(panelsCore, /Автоправки при добавлении, изменении и удалении сразу применяются к готовым SRT/u);
  assert.doesNotMatch(jobPanel, /Правила текста/u);
  assert.doesNotMatch(jobPanel, /openMediaSettings|Настройки медиа|ПКМ по файлу|deleteAllJobs|openJobsDir/u);
  assert.match(shellSource, /__SETTINGS_GEAR_MEDIA__/u);
  assert.match(shellSource, /page-settings-button/u);
  assert.match(shellSource, /data-client-action='openSettingsSection'/u);
  assert.match(shellSource, /data-settings-section='__SECTION__'/u);
  assert.match(shellSource, /id='mediaPanel'[\s\S]*?__SETTINGS_GEAR_MEDIA__/u);
  assert.match(shellSource, /id='jobPanel'[\s\S]*?__SETTINGS_GEAR_MEDIA__/u);
  assert.doesNotMatch(shellSource, /Настройки медиа<\/button>/u);
  assert.match(shellSource, /data-action='openJobsDir'[\s\S]*?>Открыть папку/u);
  assert.doesNotMatch(shellSource, /data-action='deleteAllJobs'/u);
  assert.match(settingsPanel, /SettingsCollapsibleGroupOpen\("Обслуживание", false\)[\s\S]*?data-action='deleteAllJobs'[^>]*>Удалить все записи/u);
  assert.match(shellSource, /data-action='newJobFromFile'[\s\S]*?>Добавить медиа/u);
  assert.match(shellSource, /data-action='newJobFromFile'[\s\S]*?data-quick-action-key='q'/u);
  assert.match(shellSource, /data-action='openJobsDir'[\s\S]*?data-quick-action-key='e'/u);
  assert.match(shellSource, /page-settings-button[\s\S]*?data-quick-action-key='r'/u);
  assert.match(shellSource, /id='hotstringGlobalAddToggle'[\s\S]*?data-quick-action-key='q'/u);
  assert.match(shellSource, /id='createCategoryButton'[\s\S]*?data-quick-action-key='w'/u);
  assert.match(shellSource, /data-action='sync'[\s\S]*?data-quick-action-key='q'/u);
  assert.match(shellSource, /data-action='checkDependencies'[\s\S]*?data-quick-action-key='q'/u);
  assert.match(shellSource, /id='resetAllHotkeys'[\s\S]*?data-quick-action-key='q'/u);
  assert.match(dashboardSource, /function openSettingsSection\(/u);
  assert.match(dashboardSource, /tagName[\s\S]*?DETAILS[\s\S]*?section\.open = true/u);
  assert.match(dashboardSource, /SettingsGearButton\(\s*"settingsMediaSection"/u);
  assert.doesNotMatch(jobPanel, /JobSummaryHtml\(\)/u);
  assert.doesNotMatch(jobPanel, /stopActiveJobButton|deleteActiveJobButton|speakerMappingPanel/u);
  assert.match(
    dashboardCore,
    /case "vlcAutoSwitchEnhancedPlayback":[\s\S]*?VlcBehaviorSettings\.SetAutoSwitchEnhancedPlaybackEnabled\(enabled\)/u,
  );
  assert.match(dashboardSource, /vlcAutoSwitchEnhancedPlayback:\s*true/u);
  assert.match(vlcSettingsSource, /static autoSwitchEnhancedPlayback := true/u);
  assert.match(vlcSettingsSource, /static IsAutoSwitchEnhancedPlaybackEnabled\(\)/u);
  assert.match(vlcSettingsSource, /static SetAutoSwitchEnhancedPlaybackEnabled\(enabled\)/u);

  assert.match(dashboardSource, /jobActionButton\('stopJob'/u);
  assert.match(dashboardSource, /jobActionButton\('resumeJob'/u);
  assert.match(dashboardSource, /canResume/u);
  assert.match(dashboardSource, /Продолжить/u);
  assert.match(jobsSource, /Файл уже в списке/u);
  assert.match(jobsSource, /Настроить заново/u);
  assert.match(jobsSource, /Do not auto-promote a newly added job/u);
  assert.match(jobsSource, /SetJobResumePartial\(job\.id, true\)/u);
  assert.match(dashboardSource, /case "resumeJob":/u);
  assert.match(dashboardSource, /--warning-card-bg/u);
  assert.match(dashboardSource, /\.job-card-more\[open\]/u);
  assert.match(dashboardSource, /--icon-glyph-size/u);
  assert.match(dashboardSource, /function patchJobCard\(/u);
  assert.match(dashboardSource, /sameStructure/u);
  assert.match(dashboardSource, /openMenu\.contains\(document\.activeElement\)/u);
  assert.match(dashboardSource, /job-card-more/u);
  assert.match(dashboardSource, /openJobTranscriptionPrompt/u);
  assert.match(dashboardSource, /forceJobSubtitleToVlc/u);
  assert.match(dashboardSource, /Привязать субтитры к VLC/u);
  assert.match(
    dashboardSource,
    /case "forceJobSubtitleToVlc":[\s\S]*?AppController\.OpenJobMediaInVlc\(arg, true\)/u,
  );
  assert.match(dashboardSource, /showPolishReview/u);
  assert.match(dashboardSource, /ИИ-проверка/u);
  assert.match(dashboardSource, /ИИ-проверка снова/u);
  assert.match(dashboardSource, /Правки ИИ/u);
  assert.match(dashboardSource, /jobCanOpenPolishReview/u);
  assert.match(dashboardSource, /textFileModalPanel/u);
  assert.match(dashboardSource, /text-file-modal--subtitle/u);
  assert.match(dashboardSource, /scrollTextFileMatchIntoView/u);
  assert.match(dashboardSource, /mark\.scrollIntoView/u);
  assert.match(dashboardSource, /lastIndexOf\('\\n', target\)/u);
  assert.match(dashboardSource, /findTextFileTimecodeIntervalMatches/u);
  assert.match(dashboardSource, /parseTextFileSearchTimecodeMs/u);
  assert.match(dashboardSource, /queryMs < startMs \|\| queryMs > endMs/u);
  assert.match(dashboardSource, /placeholder='Поиск по тексту или таймкоду'/u);
  assert.match(
    dashboardSource,
    /job\.sageCheckDone \? 'Повторить проверку автосубтитров' : 'Проверить автосубтитры с ИИ'/u,
  );
  assert.doesNotMatch(
    dashboardSource,
    /if \(kind === 'ready'\) \{[\s\S]*?jobHasSageCorrections\(job\)\s*\?\s*jobActionButton\('showPolishReview'[\s\S]*?:\s*jobActionButton\('polishJobSubtitle', id, 'ИИ-проверка'/u,
  );
  assert.doesNotMatch(dashboardSource, /Ждёт ИИ-проверки/u);
  assert.match(dashboardSource, /hasSageCorrections/u);
  assert.match(dashboardSource, /sageCheckDone/u);
  assert.match(jobsSource, /sage-check\.done/u);
  assert.match(dashboardSource, /text-file-table--diff/u);
  assert.match(jobsSource, /static ShowPolishReview\(jobId\)/u);
  assert.match(jobsSource, /static SavePolishReview\(job, reviewGroups\)/u);
  assert.match(jobsSource, /Sage: автозамены модели/u);
  assert.match(jobsSource, /FilterSagePolishReviewGroups/u);
  assert.match(jobsSource, /Dashboard «Правки Sage» is Sage-only/u);
  assert.match(jobsSource, /EmptyPolishReviewTextView/u);
  assert.doesNotMatch(jobsSource, /ScanSagePolishReviewForJob/u);
  assert.doesNotMatch(jobsSource, /RebuildSagePolishReviewFromBackup/u);
  assert.match(jobsSource, /reviewGroups := \[\]/u);
  {
    const polishStart = jobsSource.indexOf("if IsSet(reviewGroups)");
    const polishEnd = jobsSource.indexOf("return this.SubtitleRecordsToSrt", polishStart);
    assert.ok(polishStart >= 0 && polishEnd > polishStart);
    const polishBody = jobsSource.slice(polishStart, polishEnd);
    assert.doesNotMatch(polishBody, /Правила и чистка/u);
  }
  assert.match(dashboardSource, /function jobCardBadgesHtml\(/u);
  {
    const badgesStart = dashboardSource.indexOf("function jobCardBadgesHtml");
    const badgesEnd = dashboardSource.indexOf("function clearJobQueueDropHints", badgesStart);
    assert.ok(badgesStart >= 0 && badgesEnd > badgesStart);
    const badgesBody = dashboardSource.slice(badgesStart, badgesEnd);
    assert.match(badgesBody, /В очереди/u);
    assert.match(badgesBody, /job-card-active/u);
    assert.doesNotMatch(badgesBody, /Текст улучшен/u);
    assert.doesNotMatch(badgesBody, /Звук улучшен/u);
    assert.doesNotMatch(badgesBody, /Текст готов/u);
    assert.doesNotMatch(badgesBody, /transcriptPolished/u);
    assert.doesNotMatch(badgesBody, /hasEnhancedAudio/u);
  }
  assert.match(dashboardSource, /jobCardKind\(/u);
  assert.match(dashboardSource, /job-card-active/u);
  assert.match(
    dashboardSource,
    /\.job-card-active \{[\s\S]*?place-items:\s*center[\s\S]*?min-height:\s*var\(--chip-height\)/u,
  );
  assert.match(dashboardSource, /selectJob/u);
  assert.match(dashboardSource, /markJobActiveLocally\(jobId\)/u);
  assert.match(dashboardSource, /function markJobActiveLocally\(/u);
  assert.match(
    dashboardSource,
    /function orderJobsWithActiveFirst\(jobs\)[\s\S]*?activeJobs[\s\S]*?otherJobs[\s\S]*?return activeJobs\.concat\(otherJobs\)/u,
  );
  assert.match(
    dashboardSource,
    /function renderJobList\(jobs\)\s*\{\s*currentJobs = orderJobsWithActiveFirst\(jobs\)/u,
  );
  assert.match(dashboardSource, /Загрузка записей/u);
  assert.match(dashboardSource, /jobList\.addEventListener\('click', onJobActionClick\)/u);
  assert.match(dashboardSource, /\.job-card\.is-running:not\(\.is-active\)/u);
  assert.match(dashboardSource, /\.job-card\.is-complete:not\(\.is-active\):not\(\.is-running\)/u);
  assert.match(dashboardSource, /var isRunning = kind === 'running'/u);
  assert.match(
    dashboardSource,
    /includeJobs && result\.HasOwnProp\("refreshJobs"\) && result\.refreshJobs[\s\S]*?JobManager\.JobSummariesJson\(\)/u,
  );
  assert.match(dashboardSource, /PostSettingsActionResult\(result, !willPostJobSummary\)/u);
  assert.match(dashboardSource, /if \(action = "selectJob"\)\s*return false/u);
  assert.match(dashboardSource, /action\|refreshJobs/u);
  assert.match(dashboardSource, /if \(action = "refreshJobs"\)/u);
  assert.match(dashboardSource, /static QueueJobSummaryRefresh\(\)/u);
  assert.match(dashboardSource, /if !this\.documentReady \{[\s\S]*?this\.QueueOpen\(referenceHwnd\)/u);
  assert.match(dashboardSource, /chrome\.webview\.postMessage\('dashboard\|ready\|' \+ dashboardBootToken\)/u);
  assert.match(dashboardSource, /Array\.isArray\(data\.jobs\)[\s\S]*?renderJobList\(data\.jobs\)/u);

  assert.match(jobsSource, /static JobSummariesJson\(\)[\s\S]*?jobs := this\.JobsForDashboard\(\)/u);
  assert.match(jobsSource, /mediaDurationSeconds/u);
  assert.match(jobsSource, /static JobMediaDurationJson\(/u);
  assert.match(dashboardSource, /function formatJobDuration\(/u);
  assert.match(dashboardSource, /function formatJobCreatedAt\(/u);
  assert.match(dashboardSource, /function jobCardDurationLabel\(/u);
  assert.match(dashboardSource, /job-card-duration/u);
  assert.match(dashboardSource, /Добавлена /u);
  assert.doesNotMatch(dashboardSource, /добавлена /u);
  assert.match(dashboardSource, /padStart\(2, '0'\)/u);
  assert.match(dashboardSource, /object-fit:\s*cover/u);
  assert.match(dashboardSource, /\.job-card-duration\s*\{[\s\S]*?top:\s*8px[\s\S]*?left:\s*8px/u);
  assert.match(dashboardSource, /border-top-left-radius:\s*calc\(var\(--radius-card\) - 1px\)/u);
  assert.match(jobsSource, /static SortJobsForDashboard\(jobs\)/u);
  assert.match(
    jobsSource,
    /static SortJobsForDashboard\(jobs\)[\s\S]*?activeJobId != "" && job\.id = this\.activeJobId[\s\S]*?active\.Push\(job\)[\s\S]*?for job in active[\s\S]*?sorted\.Push\(job\)/u,
  );
  assert.match(jobsSource, /static JobIsPipelineQueueCandidate\(job\)/u);
  assert.match(dashboardSource, /wasIndeterminate/u);
  assert.match(dashboardSource, /jobsById\[String\(card\.dataset\.jobId/u);
  assert.match(dashboardSource, /Never keep a fake indeterminate width/u);
  assert.doesNotMatch(dashboardSource, /function applyProgressBarFill[\s\S]*?progressFill\.style\.width = '38%'/u);
  assert.match(dashboardSource, /\.job-card-active \{[\s\S]*?display:\s*inline-flex[\s\S]*?align-items:\s*center/u);
  assert.match(jobsSource, /ScheduleAfterActiveJobChanged\(jobId\)/u);
  assert.match(jobsSource, /static ReleaseJobPlaybackLocks\(job\)/u);
  assert.match(jobsSource, /pl_stop/u);
  assert.match(jobsSource, /static SubtitleFileRevisionFromHandle\(fileHandle\)/u);
  assert.match(jobsSource, /BCryptHashData/u);
  assert.match(
    jobsSource,
    /static FilesHaveSameContent\(leftPath, rightPath\)[\s\S]*?OpenSubtitleFileHandle[\s\S]*?FileHandlesHaveSameContent/u,
  );
  assert.match(jobsSource, /static FileHandlesHaveSameContent[\s\S]*?ReadFile[\s\S]*?msvcrt\\memcmp/u);
  assert.match(jobsSource, /refreshJobs: true/u);
  assert.match(jobsSource, /static SetPipelineQueueOrder\(orderListText\)/u);
  assert.match(jobsSource, /static OrderedPipelineJobIds\(\)/u);
  assert.match(jobsSource, /'"canReorderQueue":'/u);
  assert.match(jobsSource, /pipelineQueueOrder/u);
  assert.match(dashboardSource, /case "reorderPipelineQueue":/u);
  assert.match(dashboardSource, /action\|reorderPipelineQueue\|/u);
  assert.match(dashboardSource, /data-queue-reorderable="1" draggable="true"/u);
  assert.match(dashboardSource, /jobList\.addEventListener\('dragstart', onJobQueueDragStart\)/u);
  assert.match(jobsSource, /function Read-EnhancePlan/u);
  assert.match(jobsSource, /__PIPELINE_ENHANCE_AUDIO__/u);
  assert.match(jobsSource, /static IsEnhanceAudioEnabledForJob\(job\)/u);
  assert.match(jobsSource, /enhanceAudioEnabled/u);
  assert.match(jobsSource, /__DEEP_FILTER_PATH__/u);
  assert.match(jobsSource, /AudioEnhance\.BuildPlan\(job, ready\.ffmpegPath, false\)/u);
  assert.match(dashboardSource, /pipelineEnhanceAudio/u);
  assert.match(dashboardSource, /case "pipelineEnhanceAudio":/u);
  assert.match(jobsSource, /static PipelineOccupantJobId\(\)/u);
  assert.match(jobsSource, /static SyncQueueStatusesForRunningJob\(runningJobId\)/u);
  assert.match(jobsSource, /static JobIsWaitingInPipeline\(job\)/u);
  assert.match(jobsSource, /Нашёл устаревший маркер завершения/u);
  assert.match(jobsSource, /if this\.AdoptExistingTranscription\(job\) \{/u);
  assert.match(jobsSource, /'"isRunning":' \(this\.IsJobRunning\(job\.id\) \? "true" : "false"\)/u);
  assert.match(jobsSource, /static StopJob\(jobId\) \{[\s\S]*?StopJobTranscription\(job\)/u);
  assert.doesNotMatch(jobsSource, /StopJobSpeakerDiarization/u);
  assert.doesNotMatch(jobsSource, /sherpa-onnx-offline-speaker-diarization\.exe/u);
  assert.match(jobsSource, /static DeleteJobDirectory\(jobDir\)/u);
  assert.match(jobsSource, /\.deleting-/u);
  assert.match(jobsSource, /this\.DeleteJobDirectory\(jobDir\)/u);
  assert.match(jobsSource, /this\.DeleteJobDirectory\(A_LoopFileFullPath\)/u);
  const releaseLocksStart = jobsSource.indexOf("    static ReleaseJobPlaybackLocks");
  const releaseLocksEnd = jobsSource.indexOf("    static DeleteAllJobs", releaseLocksStart);
  const releaseLocks = jobsSource.slice(releaseLocksStart, releaseLocksEnd);
  assert.ok(releaseLocksStart >= 0 && releaseLocksEnd > releaseLocksStart);
  assert.match(releaseLocks, /desktopPreparedPlaybackPath/u);
  assert.match(releaseLocks, /desktopEnhancedPath/u);
  assert.match(releaseLocks, /vlcLastPlaybackPath/u);
  assert.doesNotMatch(releaseLocks, /JobPlaybackPath\(job\)/u);
  assert.match(jobsSource, /MediaFolderWatcher\.IgnoreExistingPath\(job\.sourcePath\)/u);
  assert.match(jobsSource, /SourceMatchesStoredMedia/u);
  assert.doesNotMatch(jobsSource, /sourceSubtitleOwned|sourceSubtitleFingerprint/u);
  assert.match(jobsSource, /IsSubtitleSidecarOwned/u);
  assert.match(
    jobsSource,
    /static IsJobAutocompleteReady\(job\) \{\s*if !IsObject\(job\)\s*return false\s*;[^\r\n]*\s*return this\.SubtitlePathForJob\(job\) != ""\s*\}/u,
  );
  assert.match(jobsSource, /WriteVSCodeSubtitleReloadRequest\(subtitlePath, polished\)/u);
  assert.match(jobsSource, /if \(source = "auto"\)/u);
  assert.match(jobsSource, /WritePolishSentenceProgress/u);
  assert.match(jobsSource, /CollectSageCheckUnits/u);
  assert.match(jobsSource, /One SRT cue = one Sage target/u);
  assert.doesNotMatch(jobsSource, /PushSageCheckUnit/u);
  assert.match(jobsSource, /SubtitleFileRevisionLite/u);
  assert.match(jobsSource, /polish\.lock/u);
  assert.match(jobsSource, /polishRunningJobId/u);
  assert.match(jobsSource, /ReclaimStalePolishLocks/u);
  assert.match(jobsSource, /polishProgressLastPostTick/u);
  assert.match(jobsSource, /RequestPolishCancel/u);
  assert.match(jobsSource, /RequestPolishPause/u);
  assert.match(jobsSource, /PausePolishJob/u);
  assert.match(
    jobsSource,
    /EndPolishLock\(job, !keepPaused\)[\s\S]*?ClearPolishPause\(job\.id\)[\s\S]*?this\.PublishState\(\)[\s\S]*?TypeMateDashboardPostJobSummary\(\)/u,
  );
  assert.match(
    jobsSource,
    /if this\.IsJobPolishPaused\(job\)\s*return \{ ok: true, message: "ИИ-проверка уже на паузе/u,
  );
  assert.match(
    jobsSource,
    /if \(progress\.phase = "polish_paused" \|\| this\.IsJobPolishPaused\(job\)\)/u,
  );
  assert.match(jobsSource, /ShouldAbortPolishRun/u);
  assert.match(jobsSource, /SavePolishCheckpoint\(job, sourceRevision, index, total, corrected, sageReviewRows\)/u);
  assert.match(jobsSource, /SavePolishCheckpoint\(job, sourceRevision, index - 1, total, corrected, sageReviewRows, true\)/u);
  assert.match(jobsSource, /Mod\(done, this\.polishCheckpointInterval\) != 0/u);
  assert.match(jobsSource, /LoadPolishCheckpoint/u);
  assert.match(jobsSource, /polish_paused/u);
  assert.match(jobsSource, /TypeMateSageEnsureServerRunning/u);
  assert.match(jobsSource, /загрузка модели/u);
  assert.match(jobsSource, /static JobHasSageCorrections[\s\S]*?return this\.PolishReviewHasRows\(job\)/u);
  assert.match(jobsSource, /static PolishReviewHasRows/u);
  assert.match(jobsSource, /Reject legacy bak-diff groups/u);
  assert.match(jobsSource, /автозамены.*предложения|предложения.*автозамены/u);
  assert.match(jobsSource, /Table shows only Sage sentence rows/u);
  assert.match(jobsSource, /hidePath: true/u);
  assert.match(jobsSource, /hideJobActions: true/u);
  assert.doesNotMatch(jobsSource, /static JobHasSageCorrections[\s\S]*?return IsObject\(this\.LoadPolishReviewView/u);
  assert.doesNotMatch(
    jobsSource,
    /SageReviewGroupRowCount\(reviewGroups\) = 0\) \{\s*diffRows := this\.DiffSubtitleTextsForReview/u,
  );
  const sageSetupSource = fs.readFileSync(path.join(dashboardIncludesDir, "sage_setup.ahk"), "utf8");
  assert.match(jobsSource, /reviewCount > 0/u);
  assert.match(jobsSource, /предложений модели/u);
  assert.match(sageSetupSource, /jsonLines\.Length != texts\.Length/u);
  assert.match(sageSetupSource, /ApplyToTextsInternal/u);
  assert.match(sageSetupSource, /cancelCallback/u);
  assert.match(sageSetupSource, /static EnsureServerRunning\(timeoutMs := 120000, cancelCallback := ""\)/u);
  assert.match(sageSetupSource, /ping-" stamp "\.out\.json/u);
  assert.match(sageSetupSource, /pingInFlight/u);
  assert.match(sageSetupSource, /pingReadyUntilTick/u);
  assert.match(dashboardSource, /action = "pausePolishJob" && DashboardBridge\.dashboardActionPending/u);
  assert.match(jobsSource, /WaitForSageServerReady/u);
  assert.match(jobsSource, /TypeMateSageApplyToTexts\(batch, &batchApplied, &batchRows, "", "", false\)/u);
  assert.match(dashboardSource, /jobProgressBarWidth/u);
  assert.match(dashboardSource, /job\.polishRunning/u);
  assert.match(dashboardSource, /job\.polishPaused/u);
  assert.match(
    dashboardSource,
    /if \(job\.polishPaused \|\| progressPhase === 'polish_paused'\) \{[\s\S]*?return 'polishPaused'[\s\S]*?if \(job\.polishRunning \|\| progressPhase === 'polish_text'\)/u,
  );
  assert.match(dashboardSource, /warning-button/u);
  assert.match(dashboardSource, /jobActionButton\('polishJobSubtitle', id, 'Продолжить[^']*', false, !job\.hasSubtitle, true, 'warning'\)/u);
  assert.match(dashboardSource, /pausePolishJob/u);
  assert.match(dashboardSource, /polishPaused/u);
  assert.match(dashboardSource, /Пауза/u);
  assert.match(dashboardSource, /Продолжить/u);
  assert.match(
    fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_bridge.ahk"), "utf8"),
    /IsSoftTimeoutDashboardAction[\s\S]*?showPolishReview/u,
  );
  assert.doesNotMatch(
    fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_bridge.ahk"), "utf8"),
    /RequestPolishCancel\(job\.id\)/u,
  );
  assert.doesNotMatch(jobsSource, /grammarReadyBefore/u);
  assert.doesNotMatch(jobsSource, /TypeMateLanguageToolFindInstallation/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../includes/media_folder_watcher.ahk"), "utf8"),
    /static IgnoreExistingPath\(path\)[\s\S]*?this\.completed\[key\] := signature/u,
  );
  assert.doesNotMatch(jobsSource, /static OpenJobSpeakerMap\(/u);
});

test("a ready recording offers Sage from the menu and only shows a status during a scan", () => {
  const source = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_jobs.ahk"), "utf8");
  function between(start, end) {
    const from = source.indexOf(start);
    const to = source.indexOf(end, from);
    assert.ok(from >= 0 && to > from);
    return source.slice(from, to);
  }
  const { jobCardKind, jobCardBadgesHtml, jobCardActions, jobCardActionKey } = new Function("escapeHtml", [
    between("function jobCardKind(", "function formatJobDuration("),
    between("function jobCardBadgesHtml(", "var jobQueueDragId"),
    between("function jobCardMoreMenu(", "function jobCardPreviewHtml("),
    between("function jobActionButton(", "function findJob("),
    "return { jobCardKind, jobCardBadgesHtml, jobCardActions, jobCardActionKey };",
  ].join("\n"))(String);

  const job = { status: "ready", hasSubtitle: true, needsAiCheck: true, isActive: true };
  const kind = jobCardKind(job);
  assert.equal(kind, "ready");
  assert.match(jobCardBadgesHtml(job), /Текущая/u);
  assert.match(jobCardBadgesHtml({ ...job, isRunning: true }), /job-card-state--running/u);
  assert.match(jobCardBadgesHtml({ ...job, status: "failed" }), /Ошибка/u);
  assert.match(jobCardBadgesHtml({ ...job, status: "cancelled" }), /Остановлено/u);
  const [primary, menu] = jobCardActions(job, "example", kind).split("<details");
  assert.match(primary, /data-action="continueTranscriptWork".*Продолжить расшифровку/u);
  assert.match(menu, /data-action="openJobInVSCode"/u);
  assert.match(menu, /data-action="enhanceJobAudio"/u);
  const enhancing = { ...job, enhancingPlayback: true };
  assert.notEqual(jobCardActionKey(job, kind), jobCardActionKey(enhancing, kind));
  assert.match(jobCardActions(enhancing, "example", kind), /data-action="enhanceJobAudio"[^>]*disabled/u);
  const enhanced = { ...job, enhancedPlaybackPath: "clean.mp4" };
  assert.notEqual(jobCardActionKey(enhancing, kind), jobCardActionKey(enhanced, kind));
  assert.doesNotMatch(jobCardActions(enhanced, "example", kind), /data-action="enhanceJobAudio"/u);
  assert.doesNotMatch(primary, /polishJobSubtitle/u);
  assert.doesNotMatch(primary, /openJobSubtitle/u);
  assert.match(menu, /data-action="polishJobSubtitle".*Проверить автосубтитры с ИИ/u);
  const checked = { ...job, needsAiCheck: false, sageCheckDone: true };
  assert.equal(jobCardKind(checked), kind);
  assert.notEqual(jobCardActionKey(job, kind), jobCardActionKey(checked, kind));
  assert.match(jobCardActions(checked, "example", kind), /Правки ИИ в автосубтитрах.*Повторить проверку автосубтитров/u);
  assert.match(jobCardBadgesHtml({ ...job, polishRunning: true }), /ИИ-проверка/u);
  assert.match(jobCardBadgesHtml({ ...job, polishRunning: true, polishPaused: true }), /ИИ-проверка на паузе/u);
});

test("global error handler avoids recursive notification crashes", () => {
  const errorHandlerSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_error_handler.ahk"), "utf8");

  assert.match(errorHandlerSource, /static reporting := false/u);
  assert.match(errorHandlerSource, /if this\.reporting \{[\s\S]*?this\.WriteLog\(message\)[\s\S]*?return[\s\S]*?\}/u);
  assert.match(errorHandlerSource, /this\.reporting := true[\s\S]*?finally \{[\s\S]*?this\.reporting := false/u);
});

test("built-in punctuation comma rules polish subordinate connectors", () => {
  const jobsSource = readJobManagerSource();
  const dashboardSource = readDashboardSources();

  assert.doesNotMatch(dashboardSource, /punctuationCorpus\|add|openPunctuationCorpus|PunctuationCorpusRow/u);
  assert.doesNotMatch(
    jobsSource,
    /static AddPunctuationCorpusExample|punctuation_examples\.jsonl|RUPunct\/RUPunct_big/u,
  );
  assert.match(jobsSource, /static BuiltInPunctuationCommaRules/u);
  assert.match(jobsSource, /static EnabledPunctuationCommaRules/u);
  assert.match(jobsSource, /punctuationCommaRules:\s*this\.EnabledPunctuationCommaRules\(\)/u);
  assert.match(jobsSource, /ApplyBuiltInPunctuationCommaRules\(text,\s*polishContext\)/u);
  assert.match(jobsSource, /static ApplyCommaBeforeSubordinateConnector/u);
  assert.match(jobsSource, /static ShouldInsertCommaBeforeSubordinateConnector/u);
  assert.match(jobsSource, /static HasCommaBlockingWordBeforeConnector/u);
  assert.match(
    jobsSource,
    /kindKey != "coordinate" && this\.HasCommaBlockingWordBeforeConnector\(text, connectorStart\)/u,
  );
  assert.match(jobsSource, /PunctuationClauseHasPredicate\(left\)[\s\S]*?PunctuationClauseHasPredicate\(right\)/u);
  assert.match(jobsSource, /comma_before_"\s*this\.PunctuationRuleToken\(connector\)\s*"_/u);
  assert.match(jobsSource, /connector:\s*"но"/u);
  assert.match(jobsSource, /connector:\s*"потому что"/u);
  assert.match(jobsSource, /connector:\s*"которым"/u);
  assert.match(jobsSource, /punctuation_comma_disabled\.txt/u);
  assert.match(dashboardSource, /SettingsCollapsibleGroupOpen\("Пунктуация"/u);
  assert.match(dashboardSource, /resetPunctuationComma/u);
  assert.match(dashboardSource, /punctuationCommaValue/u);
  assert.match(dashboardSource, /id='transcriptRulesSearch'/u);
  assert.doesNotMatch(
    dashboardSource,
    /transcriptAutocorrectSearch|transcriptFillerSearch|punctuationCommaSearch/u,
  );
  assert.match(
    dashboardSource,
    /SettingsCollapsibleGroupOpen\(\s*"Автозамены"[\s\S]*?"a"\s*,\s*"#transcriptRulesSearch"[\s\S]*?TranscriptAutocorrectRow\(styleEntries, styleBadge, autoEntries\)[\s\S]*?SettingsCollapsibleGroupOpen\(\s*"Очистка от речевого мусора"[\s\S]*?"s"\s*,\s*"#transcriptRulesSearch"[\s\S]*?SettingsCollapsibleGroupOpen\(\s*"Пунктуация"[\s\S]*?"d"\s*,\s*"#transcriptRulesSearch"\s*\)/u,
  );
  assert.match(
    dashboardSource,
    /<section class='transcript-rules-browser'[^>]*>[\s\S]*?__STYLE_GROUP__[\s\S]*?id='transcriptAutocorrectList'/u,
  );
  assert.match(
    dashboardSource,
    /StrReplace\(row, "__STYLE_GROUP__", DashboardPanels\.TranscriptStyleGroupHtml\(styleEntries, styleBadge\)\)/u,
  );
  assert.doesNotMatch(dashboardSource, /SettingsCollapsibleGroupOpen\(\s*"Словарь названий"/u);
  assert.match(dashboardSource, /id='transcriptStyleGroup'/u);
  assert.match(dashboardSource, /class='transcript-autocorrect-group transcript-style-root-group'/u);
  assert.match(dashboardSource, /id='transcriptStyleValue'/u);
  assert.match(dashboardSource, /TranscriptStyleDisplayRecords\(\)/u);
  assert.match(dashboardSource, /id='transcriptStyleList'/u);
  assert.match(dashboardSource, /function filterTranscriptRulesNow\(\)/u);
  assert.match(dashboardSource, /if \(query && \(!transcriptAutocorrectListReady \|\| !transcriptStyleListReady\)\) \{\s*requestTranscriptRuleLists\(\)/u);
  assert.match(dashboardSource, /function filterTranscriptStyleListNow\(query\)/u);
  assert.match(dashboardSource, /function restoreTranscriptRuleGroups\(groups\)/u);
  assert.match(dashboardSource, /transcriptStyleEntries/u);
  assert.match(dashboardSource, /data-quick-action-key='r'/u);
  assert.match(dashboardSource, /SettingsCollapsibleGroupOpen\("Автозамены"/u);
  assert.match(dashboardSource, /SettingsCollapsibleGroupOpen\("Очистка от речевого мусора"/u);
  assert.doesNotMatch(dashboardSource, /Слова-паразиты и речевой мусор/u);
  assert.doesNotMatch(dashboardSource, /Автоисправления для ИИ-расшифровок/u);
  assert.doesNotMatch(dashboardSource, /Автозамены в расшифровке/u);
  assert.doesNotMatch(dashboardSource, /Запятые в расшифровке/u);
  assert.match(dashboardSource, /Автодополнение и интерфейс/u);
  assert.match(dashboardSource, /updateHotkeyPreviewFromEvent/u);
});

test("transcript name dictionary uses grouped rule editor with manual CRUD and reversible automatic rules", () => {
  const styleSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "job_manager", "transcript_style.ahk"),
    "utf8",
  );
  const cleanupSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "job_manager", "transcript_cleanup.ahk"),
    "utf8",
  );
  const panelsSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_panels.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_bridge.ahk"), "utf8");
  const scriptSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_script_transcript.ahk"),
    "utf8",
  );
  const runtimeSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_script_runtime.ahk"),
    "utf8",
  );
  const suggestionsSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_script_search_inputs.ahk"),
    "utf8",
  );
  const cssSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_app_css_settings.ahk"),
    "utf8",
  );

  assert.match(styleSource, /static UpdateTranscriptStyleVariant\(/u);
  assert.match(styleSource, /static DeleteTranscriptStyleVariant\(/u);
  assert.match(styleSource, /static DeleteTranscriptStyleCanonicalVariants\(/u);
  assert.match(styleSource, /static WriteTranscriptStyleManualLines\(/u);
  assert.match(styleSource, /static DisabledTranscriptStyleVariants\(/u);
  assert.match(styleSource, /static SetTranscriptStyleAutomaticVariantEnabled\(/u);
  assert.match(styleSource, /static FilterEnabledTranscriptStyleForms\(/u);
  assert.match(styleSource, /transcript_style_disabled\.txt/u);
  assert.match(styleSource, /automaticVariants:\s*this\.JoinText/u);
  assert.match(styleSource, /disabledAutomaticVariants:\s*this\.JoinText/u);
  assert.match(styleSource, /activeAutomaticVariantCount/u);
  assert.match(styleSource, /manualEntries:\s*record\.manualEntries/u);
  assert.match(styleSource, /static TranscriptStylePrimaryCategory\(/u);
  assert.match(styleSource, /"сокращения", category\.name/u);
  assert.match(cleanupSource, /TranscriptVariantsFromHotstring\(entry\.abbr, canonical, disabled\)/u);
  assert.match(cleanupSource, /BuiltInTranscriptStyleCanonicals\(\)/u);

  assert.match(bridgeSource, /case "update"[\s\S]*?UpdateTranscriptStyleVariant/u);
  assert.match(bridgeSource, /case "delete"[\s\S]*?DeleteTranscriptStyleVariant/u);
  assert.match(bridgeSource, /case "deleteCanonical"[\s\S]*?DeleteTranscriptStyleCanonicalVariants/u);
  assert.match(bridgeSource, /case "setAutomaticEnabled"[\s\S]*?SetTranscriptStyleAutomaticVariantEnabled/u);
  assert.match(bridgeSource, /disabledAutomaticVariantCount/u);
  assert.match(bridgeSource, /static TranscriptStyleManualEntriesJson\(/u);

  assert.match(panelsSource, /static TranscriptStyleCategoryHtml\(/u);
  assert.match(panelsSource, /static TranscriptStyleRuleHtml\(/u);
  assert.match(panelsSource, /static TranscriptStyleManualItemHtml\(/u);
  assert.match(panelsSource, /static TranscriptStyleMatchingOptionsHtml\(/u);
  assert.match(panelsSource, /static TranscriptStyleGroupHtml\(/u);
  assert.match(panelsSource, /placeholder='как распознано'/u);
  assert.match(panelsSource, /placeholder='исправить на'/u);
  assert.match(panelsSource, /transcript-style-category-group/u);
  assert.match(panelsSource, /transcript-style-rule-group/u);
  assert.match(panelsSource, /data-disabled-variants=/u);
  assert.match(panelsSource, /transcript-style-manual-save/u);
  assert.match(panelsSource, /Открыть в сокращениях/u);
  assert.doesNotMatch(panelsSource, /transcript-style-list-header|class='transcript-style-item'/u);

  assert.match(scriptSource, /function transcriptStyleAutomaticRowsHtml\(/u);
  assert.match(scriptSource, /function ensureTranscriptStyleAutomaticRows\(/u);
  assert.match(scriptSource, /function releaseTranscriptStyleAutomaticRows\(/u);
  assert.match(scriptSource, /transcript-style-automatic-toggle/u);
  assert.match(scriptSource, /Создать редактируемое ручное правило/u);
  assert.match(scriptSource, /function startTranscriptStyleManualDraft\(/u);
  assert.match(scriptSource, /TRANSCRIPT_STYLE_VARIANT_PREVIEW_LIMIT/u);
  assert.match(scriptSource, /transcriptStyle\|update\|/u);
  assert.match(scriptSource, /transcriptStyle\|delete\|/u);
  assert.match(scriptSource, /transcriptStyle\|deleteCanonical\|/u);
  assert.match(scriptSource, /transcriptStyle\|setAutomaticEnabled\|/u);
  assert.match(scriptSource, /data-is-new=/u);
  assert.match(scriptSource, /revealTranscriptStyleAutomaticMatch/u);
  assert.match(scriptSource, /event\.key === 'Enter'[\s\S]*?transcript-style-manual-save/u);
  assert.match(scriptSource, /function captureTranscriptStyleSearchState\(/u);
  assert.match(scriptSource, /transcriptStyleSearchState\.rootOpen/u);
  assert.match(scriptSource, /function syncTranscriptStyleGroupSearchVisibility\(query, visibleCount\)/u);
  assert.match(scriptSource, /transcriptStyleGroup\.classList\.toggle\('is-hidden', isSearching && !hasMatches\)/u);
  assert.match(scriptSource, /transcriptStyleGroup\.open = hasMatches/u);
  assert.match(scriptSource, /directMatches\[directIndex\]\.open = true/u);
  assert.match(runtimeSource, /onTranscriptStyleListClick/u);
  assert.match(runtimeSource, /onTranscriptStyleListKeydown/u);
  assert.match(runtimeSource, /transcript-style-automatic-toggle/u);
  assert.match(suggestionsSource, /variantsSection\.dataset\.variants/u);

  assert.match(cssSource, /\.transcript-style-category-group/u);
  assert.match(cssSource, /\.transcript-style-root-group/u);
  assert.match(cssSource, /\.transcript-style-rule-group/u);
  assert.match(cssSource, /\.transcript-style-automatic-item/u);
  assert.match(cssSource, /\.transcript-style-match-option/u);
  assert.match(cssSource, /\.transcript-style-manual-item\.is-dirty/u);
});

test(
  "transcript name dictionary disables only the selected automatic form",
  {
    skip:
      process.platform !== "win32" ||
      !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
  },
  () => {
    const ahkExe = path.join(
      process.env.ProgramFiles || "C:\\Program Files",
      "AutoHotkey",
      "v2",
      "AutoHotkey64.exe",
    );
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-style-disabled-ahk-"));
    const harnessPath = path.join(directory, "transcript-style-disabled.ahk");
    const cleanupPath = path.resolve(__dirname, "../includes/job_manager/transcript_cleanup.ahk");
    const stylePath = path.resolve(__dirname, "../includes/job_manager/transcript_style.ahk");
    const harness = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off

class JobManager {
    #Include ${cleanupPath}
    #Include ${stylePath}
}

Fail(message) {
    FileAppend(message, "*")
    ExitApp(1)
}

disabled := Map()
key := JobManager.TranscriptStyleAutomaticVariantKey("АМГ", "AMG")
disabled[key] := { variant: "АМГ", canonical: "AMG" }
forms := JobManager.FilterEnabledTranscriptStyleForms(["амг", "эй эм джи"], "AMG", disabled)
if (forms.Length != 1 || forms[1] != "эй эм джи")
    Fail("Selected form was not filtered independently.")
if JobManager.IsTranscriptStyleAutomaticVariantDisabled(disabled, "амг", "Another")
    Fail("Disabled state leaked to another canonical name.")
if !JobManager.IsTranscriptStyleAutomaticVariantDisabled(disabled, "АМГ", "amg")
    Fail("Disabled key must be case-insensitive.")
ExitApp(0)
`;

    try {
      fs.writeFileSync(harnessPath, harness, "utf8");
      const result = childProcess.spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        windowsHide: true,
        cwd: directory,
        encoding: "utf8",
        timeout: 30_000,
      });
      assert.equal(result.status, 0, result.stderr || result.stdout || "AutoHotkey style disabled harness failed");
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  },
);

test(
  "punctuation comma rules preserve fixed expressions and handle clear subordinate clauses across cues",
  {
    skip:
      process.platform !== "win32" ||
      !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
  },
  () => {
    const ahkExe = path.join(
      process.env.ProgramFiles || "C:\\Program Files",
      "AutoHotkey",
      "v2",
      "AutoHotkey64.exe",
    );
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-punctuation-ahk-"));
    const harnessPath = path.join(directory, "punctuation-rules.ahk");
    const appUtilPath = path.resolve(__dirname, "../includes/app_util.ahk");
    const jobsPath = path.resolve(__dirname, "../includes/jobs.ahk");
    const harness = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off

#Include ${appUtilPath}
#Include ${jobsPath}

class AppPaths {
    static PurposeClauseRulesPath() => "${path.resolve(__dirname, "../vscode-extension/typemate-vscode/dictionaries/purpose-clause-rules.txt")}"
}

class SubtitleImportFixture extends JobManager {
    static SonaRawPath(job) {
        return job.dir "\raw.txt"
    }

    static WriteProgress(*) {
        return
    }

    static TranscriptPolishContext(job := "") {
        return job.polishContext
    }
}

Fail(message) {
    FileAppend(message, "*")
    ExitApp(1)
}

rules := [
    { connector: "где", kind: "subordinate" },
    { connector: "когда", kind: "subordinate" },
    { connector: "будто", kind: "subordinate" },
    { connector: "как будто", kind: "subordinate" },
    { connector: "что", kind: "subordinate" },
    { connector: "если", kind: "subordinate" },
    { connector: "чтобы", kind: "subordinate" },
    { connector: "кто", kind: "correlative" },
    { connector: "который", kind: "relative" },
    { connector: "которого", kind: "relative" },
    { connector: "котором", kind: "relative" },
    { connector: "а", kind: "coordinate" },
    { connector: "но", kind: "coordinate" },
    { connector: "по-моему", kind: "recalled_opinion_intro" },
    { connector: "по-видимому", kind: "sentence_intro" },
    { connector: "к примеру", kind: "example_intro" },
    { connector: "например", kind: "example_intro" },
    { connector: "наоборот", kind: "contrast_intro" },
    { connector: "как", kind: "indirect_question" },
    { connector: "сколько", kind: "indirect_question" },
    { connector: "пожалуйста", kind: "polite_request" }
]
context := { punctuationCommaRules: rules }
cases := [
    { input: "То есть для него это наоборот в плюсе было?", expected: "То есть для него это, наоборот, в плюсе было?" },
    { input: "Нет, это, наоборот очень хорошо.", expected: "Нет, это, наоборот, очень хорошо." },
    { input: "Мне наоборот, не нравится.", expected: "Мне, наоборот, не нравится." },
    { input: "Я наоборот активен.", expected: "Я, наоборот, активен." },
    { input: "Мне, наоборот, удобно.", expected: "Мне, наоборот, удобно." },
    { input: "Если вы ее наоборот наденете, она будет мешать.", expected: "Если вы ее наоборот наденете, она будет мешать." },
    { input: "Линза может быть наоборот надетой.", expected: "Линза может быть наоборот надетой." },
    { input: "Прочитайте это наоборот.", expected: "Прочитайте это наоборот." },
    { input: "Читать это наоборот проще.", expected: "Читать это наоборот проще." },
    { input: "А у нас все наоборот.", expected: "А у нас все наоборот." },
    { input: "Брат помогал сестре, и наоборот.", expected: "Брат помогал сестре, и наоборот." },
    { input: "Наоборот. Он сделал это наоборот специально.", expected: "Наоборот. Он сделал это наоборот специально." },
    { input: "Он сказал «это наоборот хорошо».", expected: "Он сказал «это наоборот хорошо»." },
    { input: "Модератор: Помните, по-моему говорили об этом.", expected: "Модератор: Помните, по-моему, говорили об этом." },
    { input: "Помнишь, по-моему обсуждали это.", expected: "Помнишь, по-моему, обсуждали это." },
    { input: "Помните, по-моему, говорили об этом.", expected: "Помните, по-моему, говорили об этом." },
    { input: "Хочешь, по-моему сделаем?", expected: "Хочешь, по-моему сделаем?" },
    { input: "Хорошо, по-моему будет.", expected: "Хорошо, по-моему будет." },
    { input: "Сделали по-моему. По-моему и сделай.", expected: "Сделали по-моему. По-моему и сделай." },
    { input: "Помните, по-моему мнению это важно.", expected: "Помните, по-моему мнению это важно." },
    { input: "Помните, по-моему говоривший человек ушёл.", expected: "Помните, по-моему говоривший человек ушёл." },
    { input: "Помните, по-моему — говорили об этом.", expected: "Помните, по-моему — говорили об этом." },
    { input: "Напиши «Помните, по-моему говорили».", expected: "Напиши «Помните, по-моему говорили»." },
    { input: "Напиши «Первая фраза. Помните, по-моему говорили».", expected: "Напиши «Первая фраза. Помните, по-моему говорили»." },
    { input: "По-видимому поезд ушёл.", expected: "По-видимому, поезд ушёл." },
    { input: "Респондент: По-видимому поезд ушёл.", expected: "Респондент: По-видимому, поезд ушёл." },
    { input: "Он ушёл. По-видимому поезд задержался.", expected: "Он ушёл. По-видимому, поезд задержался." },
    { input: "По-видимому, поезд ушёл.", expected: "По-видимому, поезд ушёл." },
    { input: "Напиши «по-видимому» без ошибки.", expected: "Напиши «по-видимому» без ошибки." },
    { input: "По-видимому и поезд ушёл.", expected: "По-видимому и поезд ушёл." },
    { input: "По-видимому — поезд ушёл.", expected: "По-видимому — поезд ушёл." },
    { input: "Я, к примеру недавно ездил в город.", expected: "Я, к примеру, недавно ездил в город." },
    { input: "Мы например уже пробовали.", expected: "Мы, например, уже пробовали." },
    { input: "Вот, к примеру у нас есть два вкуса.", expected: "Вот, к примеру, у нас есть два вкуса." },
    { input: "Я вернулся к примеру из учебника.", expected: "Я вернулся к примеру из учебника." },
    { input: "Я к примеру из учебника вернулся.", expected: "Я к примеру из учебника вернулся." },
    { input: "Я, к примеру сказать, давно это слышал.", expected: "Я, к примеру сказать, давно это слышал." },
    { input: "Он говорил как будто он знает ответ.", expected: "Он говорил, как будто он знает ответ." },
    { input: "Он говорил будто он знает ответ.", expected: "Он говорил, будто он знает ответ." },
    { input: "Я как будто знаю ответ.", expected: "Я как будто знаю ответ." },
    { input: "Вы помните как это было?", expected: "Вы помните, как это было?" },
    { input: "Спросите сколько стоят линзы.", expected: "Спросите, сколько стоят линзы." },
    { input: "Я знаю как свои пять пальцев этот район.", expected: "Я знаю как свои пять пальцев этот район." },
    { input: "Я помню как вчера.", expected: "Я помню как вчера." },
    { input: "Я думаю что если ты придешь, то мы успеем.", expected: "Я думаю, что если ты придешь, то мы успеем." },
    { input: "Я думаю, что, если ты придешь, мы успеем.", expected: "Я думаю, что, если ты придешь, мы успеем." },
    { input: "Это решение, после которого мы уехали.", expected: "Это решение, после которого мы уехали." },
    { input: "Смотря где вы живете.", expected: "Смотря где вы живете." },
    { input: "Это важно, особенно когда вы покупаете.", expected: "Это важно, особенно когда вы покупаете." },
    { input: "Я думал когда же он придет.", expected: "Я думал, когда же он придет." },
    { input: "Я думал а когда же он придет.", expected: "Я думал, а когда же он придет." },
    { input: "Я думал, но когда он придет.", expected: "Я думал, но когда он придет." },
    { input: "Это дом в котором мы жили.", expected: "Это дом в котором мы жили." },
    { input: "Знакомый которого я видел.", expected: "Знакомый, которого я видел." },
    { input: "Это канал, посредством которого мы общаемся.", expected: "Это канал, посредством которого мы общаемся." },
    { input: "Это дом, около которого мы живем.", expected: "Это дом, около которого мы живем." },
    { input: "Я думаю он когда сможет прийти.", expected: "Я думаю он когда сможет прийти." },
    { input: "Я знаю то что он придет.", expected: "Я знаю то, что он придет." },
    { input: "Я видел тот который пришел.", expected: "Я видел тот, который пришел." },
    { input: "Я думаю что реклама ярче.", expected: "Я думаю, что реклама ярче." },
    { input: "Как вы считаете что можно сделать?", expected: "Как вы считаете, что можно сделать?" },
    { input: "Можно сделать это в коммуникации чтобы было узнаваемо.", expected: "Можно сделать это в коммуникации, чтобы было узнаваемо." },
    { input: "То, что они стараются чтобы больше людей.", expected: "То, что они стараются, чтобы больше людей." },
    { input: "Мы изменили дизайн чтобы было удобнее.", expected: "Мы изменили дизайн, чтобы было удобнее." },
    { input: "Нас позвали чтобы помочь.", expected: "Нас позвали, чтобы помочь." },
    { input: "Я добавил картинку чтобы её показать.", expected: "Я добавил картинку, чтобы её показать." },
    { input: "Сделай так чтобы было удобно.", expected: "Сделай так, чтобы было удобно." },
    { input: "Надо чтобы все услышали.", expected: "Надо, чтобы все услышали." },
    { input: "Не то чтобы я согласился.", expected: "Не то чтобы я согласился." },
    { input: "Вместо того чтобы уйти он стал спорить.", expected: "Вместо того чтобы уйти он стал спорить." },
    { input: "Нет чтобы помолчать!", expected: "Нет чтобы помолчать!" },
    { input: "Я пришёл не чтобы спорить, а чтобы договориться.", expected: "Я пришёл не чтобы спорить, а чтобы договориться." },
    { input: "Мы пришли только чтобы узнать.", expected: "Мы пришли только чтобы узнать." },
    { input: "Это дорого а вкус тот же.", expected: "Это дорого, а вкус тот же." },
    { input: "А сколько стоит?", expected: "А сколько стоит?" },
    { input: "Буква а не нужна.", expected: "Буква а не нужна." },
    { input: "Позвони чтобы узнать детали.", expected: "Позвони, чтобы узнать детали." },
    { input: "Спасибо тем кто видел рекламу.", expected: "Спасибо тем, кто видел рекламу." },
    { input: "Он сказал что угодно.", expected: "Он сказал что угодно." },
    { input: "Он не то что отказался.", expected: "Он не то что отказался." },
    { input: "Есть что сказать. Вот что интересно.", expected: "Есть что сказать. Вот что интересно." },
    { input: "Потому что так удобнее.", expected: "Потому что так удобнее." },
    { input: "Это сделали для того чтобы помочь.", expected: "Это сделали для того чтобы помочь." },
    { input: "Понятно, что так удобнее.", expected: "Понятно, что так удобнее." }
]

for item in cases {
    actual := JobManager.ApplyBuiltInPunctuationCommaRules(item.input, context)
    if (JobManager.ApplyBuiltInPunctuationCommaRules(actual, context) != actual)
        Fail("Punctuation rule is not idempotent: " item.input)
    if (actual != item.expected)
        Fail(item.input " => " actual " (expected " item.expected ")")
}

introInput := "Модератор: Помните, по-моему говорили об этом."
if (JobManager.ApplyBuiltInPunctuationCommaRules(introInput, { punctuationCommaRules: [] }) != introInput)
    Fail("Disabled introductory comma rules changed the transcript.")
builtInIntroRules := []
for rule in JobManager.BuiltInPunctuationCommaRules() {
    if (rule.kind = "sentence_intro" || rule.kind = "recalled_opinion_intro" || rule.kind = "contrast_intro")
        builtInIntroRules.Push(rule)
}
if (JobManager.ApplyBuiltInPunctuationCommaRules(introInput, { punctuationCommaRules: builtInIntroRules })
    != "Модератор: Помните, по-моему, говорили об этом.")
    Fail("Built-in introductory comma rules are not registered.")
if (JobManager.ApplyBuiltInPunctuationCommaRules("Это наоборот в минусе.", { punctuationCommaRules: builtInIntroRules })
    != "Это, наоборот, в минусе."
    || JobManager.ApplyBuiltInPunctuationCommaRules("Это наоборот в минусе.", { punctuationCommaRules: [] }) != "Это наоборот в минусе.")
    Fail("The contrast rule should respect the punctuation settings.")

boundaryCases := [
    { left: "Я думаю", right: "Что реклама ярче.", gap: "100", expected: "Я думаю," },
    { left: "Что можно сделать в такой коммуникации", right: "Чтобы узнаваемо было?", gap: "100", expected: "Что можно сделать в такой коммуникации," },
    { left: "Я думаю", right: "Что вы думаете?", gap: "100", expected: "Я думаю" },
    { left: "Я помню", right: "как мы туда ездили.", gap: "100", expected: "Я помню," },
    { left: "Я помню", right: "Как мы туда ездили?", gap: "100", expected: "Я помню" },
    { left: "Я помню", right: "как мы туда ездили.", gap: "620", expected: "Я помню" },
    { left: "Я, к примеру", right: "недавно там был.", gap: "100", expected: "Я, к примеру," },
    { left: "Для него это", right: "наоборот в плюсе было?", gap: "100", expected: "Для него это,", expectedRight: "наоборот, в плюсе было?" },
    { left: "Это,", right: "наоборот хорошо.", gap: "100", expected: "Это,", expectedRight: "наоборот, хорошо." },
    { left: "Мне наоборот", right: "нравится.", gap: "100", expected: "Мне, наоборот," },
    { left: "Это", right: "наоборот хорошо.", gap: "800", expected: "Это" },
    { left: "Если вы ее наоборот", right: "наденете", gap: "100", expected: "Если вы ее наоборот" },
    { left: "Я к", right: "примеру недавно там был.", gap: "100", expected: "Я, к", expectedRight: "примеру, недавно там был." },
    { left: "Вы помните", right: "— как мы туда ездили?", gap: "100", expected: "Вы помните" },
    { left: "То, что они стараются", right: "чтобы больше людей", gap: "000", expected: "То, что они стараются," },
    { left: "Мы изменили дизайн", right: "чтобы было удобнее.", gap: "100", expected: "Мы изменили дизайн," },
    { left: "Мы изменили дизайн", right: "чтобы было удобнее.", gap: "800", expected: "Мы изменили дизайн" },
    { left: "Было дорого", right: "а вкус тот же.", gap: "100", expected: "Было дорого," },
    { left: "Было дорого", right: "А что вы заказали?", gap: "100", expected: "Было дорого" },
    { left: "Я думаю", right: "Что реклама ярче.", gap: "800", expected: "Я думаю" },
    { left: "У нас есть", right: "Что сказать.", gap: "100", expected: "У нас есть" },
    { left: "Я думаю,", right: "Что реклама ярче.", gap: "100", expected: "Я думаю," },
    { left: "Я думаю", right: "Респондент: Что это было?", gap: "100", expected: "Я думаю" }
]
for item in boundaryCases {
    leftTime := "00:00:00,000 --> 00:00:01,000"
    rightTime := "00:00:01," item.gap " --> 00:00:03,000"
    records := [{ timeLine: leftTime, text: item.left }, { timeLine: rightTime, text: item.right }]
    JobManager.ApplyReliableSubtitleBoundaryCommas(records, context)
    JobManager.ApplyReliableSubtitleBoundaryCommas(records, context)
    expectedRight := item.HasOwnProp("expectedRight") ? item.expectedRight : item.right
    if (records[1].text != item.expected || records[2].text != expectedRight
        || records[1].timeLine != leftTime || records[2].timeLine != rightTime)
        Fail("Unexpected boundary edit: " item.left " / " item.right " => " records[1].text)
}
records := [{ timeLine: "00:00:00,000 --> 00:00:01,000", text: "Я думаю" },
    { timeLine: "00:00:01,000 --> 00:00:03,000", text: "Что так удобнее." }]
JobManager.ApplyReliableSubtitleBoundaryCommas(records, { punctuationCommaRules: [] })
if (records[1].text != "Я думаю")
    Fail("Disabled comma rule changed a cue.")

previewBefore := "1" Chr(10) "00:00:01.000 --> 00:00:02.000" Chr(10) "Дорого а вкус тот же." Chr(10) Chr(10)
    . "2" Chr(10) "00:00:02,000 --> 00:00:03,000" Chr(10) "Эм."
previewAfter := "1" Chr(10) "00:00:01,000 --> 00:00:02,150" Chr(10) "Дорого, а вкус тот же." Chr(10) Chr(10)
    . "2" Chr(10) "00:00:05,000 --> 00:00:06,000" Chr(10) "Сюда."
groups := JobManager.SubtitlePreparationPreviewGroups(previewBefore, previewAfter)
if (groups.Length != 3 || groups[1].rows[1][1] != "00:00:01,000 – 00:00:02,000 → 00:00:02,150"
    || groups[1].rows[1][3] != "Дорого, а вкус тот же." || groups[2].rows[1][2] != "Эм."
    || groups[3].rows[1][3] != "Сюда.")
    Fail("Subtitle preparation preview lost a change, removal or addition.")
if (JobManager.SubtitlePreparationPreviewGroups(previewBefore, StrReplace(previewBefore, ".000", ",000")).Length != 0)
    Fail("Equivalent SRT timestamps were reported as changes.")

job := { dir: A_ScriptDir, mediaBaseName: "synthetic", polishContext: {
    punctuationCommaRules: rules, fillerPatterns: [], autocorrectRules: [], russianHyphenatedRules: [],
    hotstringStyleRules: [], transcriptStyleRules: [], hotstringCanonicalSet: Map()
} }
job.polishContext.punctuationCommaRules := JobManager.BuiltInPunctuationCommaRules()
for pair in [
    ["Не знаю че там внутри.", "Не знаю, что там внутри."],
    ["Знаете чё я заметил?", "Знаете, что я заметил?"],
    ["А че за энергетик?", "А что за энергетик?"]
] {
    actual := JobManager.CleanSonaText(pair[1], job.polishContext)
    if !(actual == pair[2]) || !(JobManager.CleanSonaText(actual, job.polishContext) == actual)
        Fail("Question expansion and punctuation: " actual)
}
for pair in [
    ["Мы изменили дизайн чтоб было удобнее.", "Мы изменили дизайн, чтобы было удобнее."],
    ["Не то чтоб я согласился.", "Не то чтобы я согласился."],
    ["Я пришёл не чтоб спорить, а чтоб договориться.", "Я пришёл не чтобы спорить, а чтобы договориться."]
] {
    actual := JobManager.CleanSonaText(pair[1], job.polishContext)
    if !(actual == pair[2])
        Fail("Short conjunction must reach the purpose clause rules: " actual)
}
FileAppend("[00:00:00.000 --> 00:00:01.000] Я думаю" Chr(10)
    . "[00:00:01.100 --> 00:00:02.000] Что так удобнее." Chr(10)
    . "[00:00:05.000 --> 00:00:06.000] Проверили договор," Chr(10)
    . "[00:00:06.100 --> 00:00:07.000] сроки и цену." Chr(10)
    . "[00:00:10.000 --> 00:00:11.000] Мы согласились" Chr(10)
    . "[00:00:11.100 --> 00:00:12.000] но сроки остались прежними." Chr(10)
    . "[00:00:15.000 --> 00:00:16.000] Мы перенесли встречу" Chr(10)
    . "[00:00:16.100 --> 00:00:17.000] потому что клиент заболел." Chr(10)
    . "[00:00:20.000 --> 00:00:21.000] Мы согласились," Chr(10)
    . "[00:00:21.100 --> 00:00:22.000] — но сроки остались прежними." Chr(10)
    . "[00:00:25.000 --> 00:00:26.000] Мы решили:" Chr(10)
    . "[00:00:26.100 --> 00:00:27.000] Встречаемся утром." Chr(10)
    . "[00:00:28.000 --> 00:00:30.000] Я вот, к примеру недавно вот на этих выходных ездил." Chr(10)
    . "[00:00:31.000 --> 00:00:35.000] Мы обсуждали разные бренды, в том числе линзы для спорта." Chr(10)
    . "[00:00:36.000 --> 00:00:40.000] На прежних линзах мне назначили минус 3,25 диоптрии на правом глазу." Chr(10)
    . "[00:00:42.000 --> 00:00:42.000] Я, допустим, уже" Chr(10)
    . "[00:00:42.000 --> 00:00:42.000] проверила оправу," Chr(10)
    . "[00:00:42.000 --> 00:00:45.000] линзы и раствор." Chr(10)
    . "[00:00:46.000 --> 00:00:46.000] Угу." Chr(10)
    . "[00:00:46.000 --> 00:00:47.000] Угу." Chr(10)
    . "[00:00:49.000 --> 00:00:49.000] Хорошо.", SubtitleImportFixture.SonaRawPath(job), "UTF-8")
if !SubtitleImportFixture.ImportSonaOutput(job)
    Fail("The synthetic audio transcript could not be imported.")
srt := FileRead(A_ScriptDir "\synthetic.srt", "UTF-8")
if !InStr(srt, "00:00:00,000 --> 00:00:01,000" Chr(13) Chr(10) "Я думаю,")
    Fail("SRT formatting dropped the cue boundary comma.")
for expected in ["Проверили договор,", "Мы согласились,", "Мы перенесли встречу,", "Мы решили:"] {
    if !InStr(srt, expected Chr(13) Chr(10))
        Fail("SRT lost punctuation from: " expected)
}
if !InStr(srt, "00:00:20,000 --> 00:00:21,000" Chr(13) Chr(10) "Мы согласились" Chr(13) Chr(10))
    Fail("Subtitle preparation joined two speakers.")
if !InStr(RegExReplace(srt, "\s+", " "), "Я, к примеру, недавно на этих выходных ездил.")
    Fail("Subtitle import lost the context of a spoken example.")
if !InStr(srt, "00:00:31,000 --> 00:00:35,000" Chr(13) Chr(10)
    . "Мы обсуждали разные бренды," Chr(13) Chr(10) "в том числе линзы для спорта.")
    Fail("Subtitle line break split a phrase at the expense of a clause boundary.")
if !InStr(srt, "минус 3,25 диоптрии") || InStr(srt, "3,25" Chr(13) Chr(10))
    Fail("Subtitle line break split a value and its unit.")
ExitApp(0)
`;

    try {
      fs.writeFileSync(harnessPath, harness, "utf8");
      const result = childProcess.spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        windowsHide: true,
        cwd: directory,
        encoding: "utf8",
        timeout: 30_000,
      });
      assert.equal(result.status, 0, result.stderr || result.stdout || "AutoHotkey punctuation harness failed");
      const parsed = api.parseSrt(fs.readFileSync(path.join(directory, "synthetic.srt"), "utf8"));
      const wrappedCue = parsed.find((cue) => cue.start === 31);
      assert.equal(wrappedCue.end, 35);
      assert.equal(api.createSubtitleCompletionText("Мы обсуждали разные бренды, ", wrappedCue.words, config()), "в ");
      assert.ok(parsed.every(({ start, end }) => end > start));
      const recovered = parsed.find((cue) => cue.start === 42);
      assert.equal(recovered.end, 45);
      assert.deepEqual(recovered.words.map((word) => word.text), ["Я", "допустим", "уже", "проверила", "оправу", "линзы", "и", "раствор"]);
      assert.match(recovered.words[4].after, /,/u);
      assert.equal(parsed.filter((cue) => cue.start === 46).length, 1);
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  },
);

test(
  "automatic subtitle cleanup preserves meaningful short replies",
  {
    skip:
      process.platform !== "win32" ||
      !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
  },
  () => {
    const ahkExe = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-short-replies-ahk-"));
    const harnessPath = path.join(directory, "short-replies.ahk");
    const includes = path.resolve(__dirname, "../includes");
    const harness = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off

#Include ${includes}\app_util.ahk
#Include ${includes}\jobs.ahk
#Include ${includes}\app_paths.ahk

Expect(actual, expected, label) {
    if (actual = expected)
        return
    FileAppend(label ": " actual " (expected " expected ")", "*")
    ExitApp(1)
}

Fail(message) {
    FileAppend(message, "*", "UTF-8")
    ExitApp(1)
}

OnError((err, mode) => Fail(err.Message " " err.Extra " " err.Stack))
; Loaded lists can still contain old and custom rules, including comma-only rules.
patterns := JobManager.TranscriptFillerPatterns([
    "ага", "угу", "ну да", "нет", "эм", { phrase: "да", commaMid: true, word: false }
])
numbers := "три пятнадцать три двадцать три двадцать пять"
Expect(JobManager.RemoveTranscriptDuplicateRepeats(numbers), numbers, "spoken number sequence")
for value in ["Код AB120 AB120.", "По 120 по 120.", "На сто на сто.", "Минус минус пять."]
    Expect(JobManager.RemoveTranscriptDuplicateRepeats(value), value, "preserve quantities and codes")
Expect(JobManager.RemoveTranscriptDuplicateRepeats("это удобно это удобно"), "это удобно", "ordinary duplicate phrase")
context := {
    fillerPatterns: patterns, autocorrectRules: [], punctuationCommaRules: [],
    russianHyphenatedRules: [], hotstringStyleRules: [], transcriptStyleRules: [],
    hotstringCanonicalSet: Map()
}
for reply in ["Да.", "Нет.", "Ага.", "Угу.", "Хорошо.", "Понятно."] {
    expected := reply = "Угу." || reply = "Ага." ? "" : reply
    Expect(JobManager.CleanSonaText(reply, context), expected, "standalone reply with enabled filler rules")
    Expect(JobManager.RemoveTranscriptFillersFromList(reply, []), reply, "standalone reply without rules")
    record := { timeLine: "00:00:02,000 --> 00:00:11,000", text: reply }
    kept := JobManager.FilterHallucinatedSubtitleRecords([record], &removed)
    Expect(kept.Length, 1, "reply with a long interval")
    Expect(removed, 0, "removed reply count")

    if (reply != "Хорошо." && reply != "Понятно.") {
        copies := []
        Loop JobManager.subtitleStutterMinRun {
            start := A_Index * 2
            copies.Push({ timeLine: JobManager.FormatSrtSeconds(start) " --> " JobManager.FormatSrtSeconds(start + 1),
                text: reply })
        }
        kept := JobManager.FilterHallucinatedSubtitleRecords(copies, &removed)
        Expect(kept.Length, copies.Length, "successive independent replies")
        Expect(kept[1].timeLine, copies[1].timeLine, "reply timecode")
    }
}
for pair in [
    ["Да-да-да. Если мы успеем, то сможем приехать завтра. Да-да, да, уже после обеда.", 1],
    ["Мы согласны мы согласны мы согласны мы согласны мы согласны. Уточним дату чуть позже на встрече.", 0],
    ["Так так так так так так так так так так. Уточним дату чуть позже на встрече.", 0]
] {
    record := { timeLine: "00:00:01,000 --> 00:00:07,000", text: pair[1] }
    kept := JobManager.FilterHallucinatedSubtitleRecords([record], &removed)
    Expect(kept.Length, pair[2], "overlapping repetition coverage")
    Expect(removed, 1 - pair[2], "repetition removal count")
    if kept.Length
        Expect(kept[1].text, pair[1], "preserve the words between separate acknowledgements")
}
Expect(JobManager.CleanSonaText("Респондент: Ага, я понял.", context), "Респондент: Я понял.", "speaker and reply")
Expect(JobManager.CleanSonaText("Я, да, видел.", context), "Я, да, видел.", "comma-delimited reply")
Expect(JobManager.CleanSonaText("Эм, нет, мы не поедем.", context), "Нет, мы не поедем.", "filler and negation")
Expect(JobManager.CleanSonaText("Мы, ага, работаем здесь.", context), "Мы работаем здесь.", "parenthetical hesitation")
Expect(JobManager.CleanSonaText("Угу. Вот этот вариант.", context), "Вот этот вариант.", "keep the pointing gesture")
for pair in [
    ["Угу. Потому что это ж кратковременный эффект.", "Потому что это же кратковременный эффект."],
    ["Угу. 18+ — просто молодежь.", "18+ — просто молодежь."],
    ["Улучшаем настроение. Угу, игривое, угу.", "Улучшаем настроение. Игривое."],
    ["Ага, игривое, угу.", "Игривое."],
    ["В основе джаз, угу, альтернатива и техно.", "В основе джаз, альтернатива и техно."],
    ["Мы, угу, ага, пробовали.", "Мы пробовали."],
    ["Когда дети заняты, угу, мы гуляем.", "Когда дети заняты, мы гуляем."],
    ["Ответили «так, угу, точно».", "Ответили «так, угу, точно»."],
    ["Ага, угу. Мы уже решили.", "Мы уже решили."],
    ["Угу, я ж не знал.", "Я же не знал."],
    ["Да, угу, хорошо.", "Да, хорошо."],
    ["Всё ясно? Да, угу, ага, люди ж это видят.", "Всё ясно? Да, люди же это видят."],
    ["Да, ага, как же!", "Да, ага, как же!"],
    ["Он ответил «да, угу, понятно».", "Он ответил «да, угу, понятно»."],
    ["Если б я знал, я б пришёл.", "Если бы я знал, я бы пришёл."],
    ["Угу? Ага!", ""],
    ["Угу-угу. Да. Ага-ага.", "Да."],
    ["неважно 19 века. Угу.", "неважно XIX века."],
    ["Продолжим? Ага. Сейчас другие вопросы. Угу", "Продолжим? Сейчас другие вопросы."],
    ["Учатся угу", "Учатся"],
    ["Угу, именно когда серые будни, угу, угу.", "Именно когда серые будни."],
    ["«Угу» — это слово. Угу.", "«Угу» — это слово."],
    ["подойдет" Chr(34) ". Угу, угу, понял.", "подойдет" Chr(34) ". Понял."],
    ["Он сказал " Chr(34) "угу" Chr(34) ". Угу.", "Он сказал " Chr(34) "угу" Chr(34) "."],
    ["Ага, я говорил «ну, угу, точно».", "Я говорил «ну, угу, точно»."],
    ["Слово угу. Ага.", "Слово угу."],
    ["В вагоне Ольга и подруга Ага-Хана.", "В вагоне Ольга и подруга Ага-Хана."],
    ["Ага, как же!", "Ага, как же!"],
    ["Он сказал «угу».", "Он сказал «угу»."],
    ["Буква ж, группа Б, код 6 б.", "Буква ж, группа Б, код 6 б."]
] {
    cleaned := JobManager.CleanSonaText(pair[1], context)
    Expect(cleaned, pair[2], "spoken particles and acknowledgements")
    Expect(JobManager.CleanSonaText(cleaned, context), cleaned, "repeated cleanup")
}
Expect(JobManager.RemoveTranscriptFillersFromList("Угу. Я понял.", ["эм"]), "Угу. Я понял.", "disabled acknowledgement rule")
Expect(JobManager.RemoveTranscriptFillersFromList("Я, угу, думаю, ага, что да.", ["эм"]),
    "Я, угу, думаю, ага, что да.", "disabled acknowledgements in the middle")
Expect(JobManager.RemoveTranscriptFillersFromList("Ага. Угу.", ["угу"]), "Ага.", "independent acknowledgement rules")
Expect(JobManager.RemoveTranscriptFillersFromList("Угу, я, угу, работаю, угу.", [{phrase:"угу", commaMid:true, word:false}]),
    "Угу, я работаю, угу.", "mid-comma option only")
for pair in [
    ["В четырнадцатом веке и в XXI-м веке.", "В XIV веке и в XXI веке."],
    ["Это поэт — 19 века.", "Это поэт — XIX века."],
    ["В течение 19 века.", "В течение XIX века."],
    ["К концу девятнадцатого столетия.", "К концу XIX столетия."],
    ["В двадцать первом веке.", "В XXI веке."],
    ["В начале 2-го века.", "В начале II века."],
    ["С 18-го века до 20-го века.", "С XVIII века до XX века."],
    ["В 19-20 веках.", "В XIX–XX веках."],
    ["На рубеже 19 и 20 веков.", "На рубеже XIX и XX веков."],
    ["В конце 19 — начале 20 века.", "В конце XIX — начале XX века."],
    ["С 18 по 19 век.", "С XVIII по XIX век."],
    ["150-ти летие компании.", "150-летие компании."],
    ["На рубеже XVIII—ХIХ веков.", "На рубеже XVIII–XIX веков."],
    ["В 10-20-х годах ХХ-го века.", "В 10–20-х годах XX века."],
    ["В 90-ых годах, в 2008-м году, в 2021-м.", "В 90-х годах, в 2008 году, в 2021-м."],
    ["До 25-го февраля 2020-го года.", "До 25 февраля 2020 года."],
    ["В 3-м квартале 2025 года.", "В III квартале 2025 года."],
    ["Дети от 14-ти лет, 30-тиградусная жара.", "Дети от 14 лет, 30-градусная жара."]
] {
    normalized := JobManager.CleanSonaText(pair[1], context)
    Expect(normalized, pair[2], "transcript number")
    Expect(JobManager.CleanSonaText(normalized, context), normalized, "reprocessing numbers")
}
for value in ["2 века назад.", "Прошло 3 века.", "Спустя 19 веков.", "В течение 2-3 веков.", "1/2 века.", "3,5 века.",
    "Первый раз за два столетия.", "Не первый век.", "Разрез века.", "В 19 лет.", "На 45-м квартале.",
    "В 3-м квартале города.", "5-го числа.", "С 10-го по 14-е.", "Код A19 века.", "В 2025-м.", "XXI век."]
    Expect(JobManager.NormalizeTranscriptNumbers(value), value, "keep durations, addresses, codes and ordinary numbers")
for pair in [["Поэт 19", "века.", "Поэт XIX"], ["Спустя 2", "века.", "Спустя 2"], ["Код 19.", "Века.", "Код 19."]] {
    cues := [{timeLine:"00:00:01,000 --> 00:00:02,000", text:pair[1]}, {timeLine:"00:00:02,020 --> 00:00:03,000", text:pair[2]}]
    JobManager.ApplyReliableSubtitleBoundaryCommas(cues, context)
    Expect(cues[1].text, pair[3], "century split over adjacent cues")
    Expect(cues[2].text, pair[2], "century noun stays in its own cue")
}
record := JobManager.PolishSrtBlock(["1", "02:18:20,500 --> 02:18:23,940", "неважно 19", "века. Угу."], &changed, &removed, context)
Expect(record.text, "неважно XIX века.", "polish multiline cue")
Expect(record.timeLine, "02:18:20,500 --> 02:18:23,940", "retain timecode")
Expect(changed && !removed, true, "keep content next to an acknowledgement")
record := JobManager.PolishSrtBlock(["2", "02:18:24,000 --> 02:18:25,000", "Ага. Угу."], &changed, &removed, context)
Expect(removed && changed && record = "", true, "omit an empty reaction cue")
for pair in [
    ["бренд может Показать, что действительно понимает вас.", "бренд может показать, что действительно понимает вас."],
    ["Можно Понять, что за продукт.", "Можно понять, что за продукт."],
    ["Он мог бы Объяснить и Показать.", "Он мог бы объяснить и показать."],
    ["Чтобы Расслабиться, надо Отдохнуть.", "Чтобы расслабиться, надо отдохнуть."],
    ["Мы не будем Обсуждать это.", "Мы не будем обсуждать это."],
    ["Они хотят Помочь.", "Они хотят помочь."],
    ["Нужно Найти ответ.", "Нужно найти ответ."],
    ["Можно Стать лучше и Открыть дело.", "Можно стать лучше и открыть дело."],
    ["Я вас попрошу Разделить эти упаковки.", "Я вас попрошу разделить эти упаковки."]
] {
    actual := JobManager.CleanSonaText(pair[1], context)
    if !(actual == pair[2]) || !(JobManager.CleanSonaText(actual, context) == actual)
        Fail("Unexpected infinitive case: " pair[1] " -> " actual)
}
for value in ["Показать пример?", "Он может. Показать вам?", "Может, Показать?", "Он может «Показать».",
    "Песня «Он может Показать больше».", "Это может Сеть.", "Он может Пять раз.", "Это может Мать.",
    "Мне нужна Печать.", "Это может Память.", "Он может ПОКАЗАТЬ пример.", "Он может Показать.рф",
    "Это может Настя.", "Может Москва?", "Может Gorilla?", "Нужно Открыть-файл.", "Я нажал Показать.",
    "Это может Кровать.", "Он может Показать42.", "Может ПоказатьТекст.", "И Выбрать можно?"] {
    actual := JobManager.CleanSonaText(value, context)
    if !(actual == value)
        Fail("Unexpected change of case: " value " -> " actual)
}
for pair in [
    ["бренд может", "Показать, что это важно.", "показать, что это важно."],
    ["В фильме «Он может", "Показать пример»", "Показать пример»"],
    ["важно сделать следующий шаг и", "Выбрать свое дело.", "выбрать свое дело."],
    ["Он может.", "Показать пример?", "Показать пример?"],
    ["Решили взять Настю и", "Алю.", "Алю."]
] {
    cues := [{timeLine:"00:00:01,000 --> 00:00:02,000", text:pair[1]}, {timeLine:"00:00:02,020 --> 00:00:03,000", text:pair[2]}]
    prepared := JobManager.PrepareSubtitleRecordsForPlayback(cues, context, false)
    if !(prepared[1].text == pair[1]) || !(prepared[2].text == pair[3]) || !(prepared[2].timeLine == cues[2].timeLine)
        Fail("Unexpected case across cues: " pair[1] " / " prepared[2].text)
}
context.hotstringCanonicalSet["показать"] := true
if !(JobManager.CleanSonaText("Бренд может Показать.", context) == "Бренд может Показать.")
    Fail("Changed protected dictionary name")
context.hotstringCanonicalSet.Delete("показать")
for scenario in [["00:00:03,400", false, ""], ["00:00:02,020", true, ""], ["00:00:02,020", false, ":"]] {
    cues := [{timeLine:"00:00:01,000 --> 00:00:02,000", text:"Он может", boundary:{separator:scenario[3], tail:"может"}},
        {timeLine:scenario[1] " --> 00:00:05,000", text:"Показать пример?", boundary:{startsSpeakerTurn:scenario[2]}}]
    JobManager.ApplyReliableSubtitleBoundaryCommas(cues, context)
    if !(cues[2].text == "Показать пример?")
        Fail("Verb crossed a sentence or turn boundary")
}
Expect(JobManager.CleanSonaText("Вот эти вот линзы удобные.", context), "Вот эти линзы удобные.", "duplicate demonstrative")
Expect(JobManager.CleanSonaText("Вот так вот.", context), "Вот так вот.", "standalone emphatic reply")
Expect(JobManager.CleanSonaText("Я вот на этих выходных был дома.", context),
    "Я вот на этих выходных был дома.", "single time reference")
Expect(JobManager.CleanSonaText("Как бы это объяснить?", context), "Как бы это объяснить?", "meaningful particle")
Expect(JobManager.CleanSonaText("Да, да.", context), "Да, да.", "deliberate repetition")
Expect(JobManager.CleanSonaText("Мы не согласны, мы не согласны.", context),
    "Мы не согласны, мы не согласны.", "deliberate repetition of a phrase")
Expect(JobManager.CleanSonaText("Мы не согласны мы не согласны.", context),
    "Мы не согласны.", "verbatim ASR duplicate without a separator")
Expect(JobManager.CleanSonaText("Я бы хотел... Можно позже?", context), "Я бы хотел… Можно позже?", "ellipsis")
context.fillerPatterns := JobManager.TranscriptFillerPatterns(JobManager.DefaultTranscriptFillerPhrases())
; Exercise the same upgrade as an existing Transcriber profile, in the temporary harness.
DirCreate(AppPaths.UserDataDir())
fillerFile := JobManager.TranscriptFillerPhrasesPath()
custom := "; my list" Chr(13) Chr(10) "как бы" Chr(9) "[m]" Chr(13) Chr(10) "прям скажем"
FileAppend("прям" Chr(13) Chr(10) custom, fillerFile, "UTF-8")
stored := context.Clone()
stored.fillerPatterns := JobManager.TranscriptFillerPatterns()
if !(FileRead(fillerFile, "UTF-8") == custom)
    Fail("Retiring the old particle rule changed other settings")
if !(JobManager.CleanSonaText("Я, прям, устал.", stored) == "Я прямо устал.")
    Fail("Legacy profile still drops the particle")
JobManager.WriteTranscriptFillerPhrases([{phrase:"прям", commaMid:true, word:false}])
if !(JobManager.RemoveTranscriptFillers("Я, прям, устал.") == "Я устал.")
    Fail("A custom comma-only filler must still work")

context.russianHyphenatedRules := JobManager.RussianHyphenatedWordRules()
for pair in [
    ["Че там? Ну чё ещё?", "Что там? Что ещё?"],
    ["Чё происходит? Че вы имеете в виду?", "Что происходит? Что вы имеете в виду?"],
    ["На что похоже? Похоже на че? Чё нибудь знакомое?", "На что похоже? Похоже на что? Что-нибудь знакомое?"],
    ["Чё-то знакомое. Купил че-нибудь или чё-либо ещё?", "Что-то знакомое. Купил что-нибудь или что-либо ещё?"],
    ["Че они там делают? Я не помню, че я пью.", "Что они там делают? Я не помню, что я пью."],
    ["А че хорошего? Чё вы выбрали?", "А что хорошего? Что вы выбрали?"],
    ["Респондент: Чё ты хочешь?", "Респондент: Что ты хочешь?"],
    ["А че это за бренд? Ты чё, серьёзно?", "А что это за бренд? Ты что, серьёзно?"],
    ["Кто че пьет, кто чё хочет.", "Кто что пьет, кто что хочет."],
    ["Знаете че, если чё, спросите.", "Знаете что, если что, спросите."],
    ["Чё? ЧЁ ДЕЛАТЬ?", "Что? ЧТО ДЕЛАТЬ?"],
    ["Не знаю, че сказать. А чё бы ты выбрал?", "Не знаю, что сказать. А что бы ты выбрал?"],
    ["И че? Че Гевара. А че было дальше?", "И что? Че Гевара. А что было дальше?"],
    ["Слово «че» и вопрос «Чё там?». А че у нас?", "Слово «че» и вопрос «Чё там?». А что у нас?"],
    ["Я понимаю, что вроде как цель была, чтоб солнечные очки носить, да?",
        "Я понимаю, что вроде как цель была, чтобы солнечные очки носить, да?"],
    ["Чтоб это прям получилось.", "Чтобы это прямо получилось."],
    ["ЧТОБ ВСЁ БЫЛО ПРЯМ ОТЛИЧНО.", "ЧТОБЫ ВСЁ БЫЛО ПРЯМО ОТЛИЧНО."],
    ["Прям хороший продукт, мне прям понравилось.", "Прямо хороший продукт, мне прямо понравилось."],
    ["Я, прям, устал. Прям, очень сильно.", "Я прямо устал. Прямо очень сильно."],
    ["Прям-таки удивительно. Это прям таки чудо.", "Прямо-таки удивительно. Это прямо-таки чудо."],
    ["Мне прям… Ну, чтоб наверняка.", "Мне прямо… Чтобы наверняка."],
    ["Он был прям со мной, я прям удивилась.", "Он был прям со мной, я прямо удивилась."],
    ["Слово «чтоб» я прям запомнил.", "Слово «чтоб» я прямо запомнил."]
] {
    actual := JobManager.CleanSonaText(pair[1], context)
    if !(actual == pair[2]) || !(JobManager.CleanSonaText(actual, context) == actual)
        Fail("Unstable or incorrect expansion: " pair[1] " -> " actual)
}
for value in ["Что бы мне надеть?", "Он был прям и честен.", "Он честен и прям.",
    "Че Гевара был врачом.", "Это портрет Че Гевары.", "Я читал про че гевару.",
    "Эрнесто Че. На ЧЕ по футболу.", "Показывали на Че.", "Я смотрю телеканал Че.",
    "Буква че там лишняя.", "Че ты молчишь?", "Чё ты смеёшься?", "С чего бы?",
    "Мне для че-то нужно. Чё-то не хватает.", "Без чё-нибудь нового.", "Из-за чё? Насчет че там говорили?",
    "Че-то.рф, че-то_1, x-че-нибудь, че-нибудь-другое.",
    "Чем ещё? Вечер, чек, печенье.", "Че-Гевара. ЧЕ-2024. Код че_2.",
    "Сайт че.рф, почта че@example.org и адрес example.org/че?а=1.",
    "Путь прям.", "Он всегда прям.", "Угол прям, как и раньше.", "Он прям в своих суждениях.",
    "Человек упрям. Прямой путь прямо к дому.", "Она сказала «прям». Слово чтоб.",
    "Адрес прям.рф или сайт/чтоб. Код А-прям и чтоб_2."] {
    actual := JobManager.CleanSonaText(value, context)
    if !(actual == value)
        Fail("Expansion changed a grammatical form, literal or identifier: " value " -> " actual)
}
Expect(JobManager.RemoveTranscriptFillersFromList("Ну да, ну я понял.", ["угу"]),
    "Ну да, ну я понял.", "disabling the hesitation keeps it intact")
Expect(JobManager.RemoveTranscriptFillersFromList("Ну я, ну, понял, ну.", [{phrase:"ну", commaMid:true, word:false}]),
    "Ну я понял, ну.", "respect the comma-only rule")
record := JobManager.PolishSrtBlock(["1", "00:00:01,000 --> 00:00:02,000", "ну"], &changed, &removed, context)
if !removed || !changed || IsObject(record)
    Fail("A hesitation alone should not leave an empty cue")
for pair in [["Кофе, чай, угу, угу,", "сок.", "Кофе, чай,"], ["Мы, угу,", "обсудили.", "Мы"],
    ["Кофе, чай, ну,", "сок.", "Кофе, чай,"], ["Мы, ну,", "обсудили.", "Мы"],
    ["Да, ну", "это нелогично.", "Да,"]] {
    first := JobManager.PolishSrtBlock(["1", "00:00:01,000 --> 00:00:02,000", pair[1]], &changed, &removed, context)
    JobManager.ApplyReliableSubtitleBoundaryCommas([first, {timeLine:"00:00:02,000 --> 00:00:03,000", text:pair[2]}], context)
    Expect(first.text, pair[3], "list and hesitation commas at the end of a cue")
}
for pair in [
    ["Поэтому доска уже", "ну понадобилась мне.", "понадобилась мне."],
    ["Я не знаю,", "ну че там внутри.", "что там внутри."],
    ["Я хотел", "ну чтоб всё получилось.", "чтобы всё получилось."],
    ["Мне", "ну прям понравилось.", "прямо понравилось."],
    ["Нужна доска.", "ну понадобилась мне.", "Понадобилась мне."],
    ["Я видел", "ну Настю.", "Настю."],
    ["Продолжим", "Респондент: Ну я готов.", "Респондент: Я готов."]
] {
    first := JobManager.PolishSrtBlock(["1", "00:00:01,000 --> 00:00:02,000", pair[1]], &changed, &removed, context)
    second := JobManager.PolishSrtBlock(["2", "00:00:02,310 --> 00:00:04,000", pair[2]], &changed, &removed, context)
    result := JobManager.PrepareSubtitleRecordsForPlayback([first, second], context, false)
    if !(result[2].text == pair[3])
        Fail("Case after a pause at a subtitle boundary: " result[2].text " (expected " pair[3] ")")
}
for pair in [
    ["Поэтому я прям", "услышал это.", "Поэтому я прямо"],
    ["Че", "за бренд?", "Что"],
    ["А если чё,", "мы позвоним.", "А если что,"],
    ["Че", "Гевара.", "Че"],
    ["Че", "Респондент: там?", "Че"],
    ["Он был прям", "и честен.", "Он был прям"],
    ["Он прям", "Респондент: совсем другой.", "Он прям"],
    ["Идите прям,", "потом налево.", "Идите прямо,"]
] {
    first := JobManager.PolishSrtBlock(["1", "00:00:01,000 --> 00:00:02,000", pair[1]], &changed, &removed, context)
    second := JobManager.PolishSrtBlock(["2", "00:00:02,100 --> 00:00:04,000", pair[2]], &changed, &removed, context)
    result := JobManager.PrepareSubtitleRecordsForPlayback([first, second], context, false)
    if !(result[1].text == pair[3]) || !(result[2].text == pair[2])
        Fail("Expansion across subtitle boundary: " result[1].text " / " result[2].text)
}
for pair in [
    ["Как заметили вообще, ну я сижу, смотрю в доску, ничего не вижу.",
        "Как заметили вообще, я сижу, смотрю в доску, ничего не вижу."],
    ["2015, ну да, я помню.", "2015, да, я помню."],
    ["Я, ну то есть, говорю.", "Я, то есть, говорю."],
    ["Ну да. Ну нет, ну я не знаю.", "Да. Нет, я не знаю."],
    ["Не, ну тоже засчитывается.", "Не, тоже засчитывается."],
    ["Да ну, я этого не знал.", "Да, я этого не знал."],
    ["Ну, ну я, ну, думаю, ну.", "Я думаю."],
    ["Угу. Ну-у, игривое, ну, угу.", "Игривое."],
    ["Респондент: Ну я сижу.", "Респондент: Я сижу."],
    ["Ну... я зашел в, ну, магазин.", "Я зашел в магазин."],
    ["Ну я сказал «ну, попробуем». Ну, конечно.", "Я сказал «ну, попробуем». Конечно."],
    ["Ну я вернусь через минуту.", "Я вернусь через минуту."],
    ["Э-э, дай подумать.", "Дай подумать."],
    ["Я, э-э, думаю, что успеем.", "Я думаю, что успеем."],
    ["Мы, м-м-м, начали.", "Мы начали."],
    ["Мы зашли в, эм, магазин.", "Мы зашли в магазин."],
    ["Я, это самое, думаю, что пора.", "Я думаю, что пора."],
    ["Я думаю, что, ну, это важно.", "Я думаю, что это важно."],
    ["Ну, мы начали в мае.", "Мы начали в мае."],
    ["Хорошо. Ну, скажем так, мы готовы.", "Хорошо. Мы готовы."],
    ["Верно? Так сказать, это пример.", "Верно? Это пример."],
    ["Книги и т. д., включая журналы.", "Книги и т. д., включая журналы."],
    ["Модератор: Ну, мы уже начали.", "Модератор: Мы уже начали."],
    ["Короче, я согласен.", "Я согласен."],
    ["Мы мы уже обсуждали это.", "Мы уже обсуждали это."],
    ["Я хоте… я хотел спросить.", "Я хотел спросить."],
    ["П-п-потом, во вторник… нет, в среду.", "Потом, во вторник… нет, в среду."]
] {
    actual := JobManager.CleanSonaText(pair[1], context)
    if !(actual == pair[2]) || !(JobManager.CleanSonaText(actual, context) == actual)
        Fail("Cleanup should be stable: " pair[1] " -> " actual)
}
for value in ["Как бы не опоздать?", "Э, ты куда?", "М-м, вкусно!", "Ну и что?", "Ну-ка, покажите.",
    "Ну и ну!", "Да ну!", "Ну его!", "Мультфильм «Ну, погоди!».", "Слово ну.",
    "Сайт ну.рф и текст/ну. Не меняем слово внутри минуты.",
    "М-м-м, вкусно!", "Как бы, например, не опоздать?", "Это самое важное.",
    "Это крепление типа крючка.", "Вот ваш договор.", "Значит, вы согласны?", "Текст короче на треть.",
    "Короче, чем ожидалось.", "Нет, нет, нет!", "Очень-очень важно.", "Я сказал «ну».", "Э-класс.", "Что?!"] {
    actual := JobManager.CleanSonaText(value, context)
    if !(actual == value)
        Fail("Meaningful speech changed: " value " -> " actual)
}
context.hotstringStyleRules := []
for canonical in ["Flash", "up", "Flash Up", "Red Bull"] {
    for form in JobManager.TranscriptVariantsFromHotstring("", canonical, Map())
        context.hotstringStyleRules.Push(JobManager.TranscriptStyleRule(canonical, form))
}
for value in ["флэш ап", "Флеш-Ап", "Flash Up", "флешап"] {
    actual := JobManager.ApplyTranscriptStyle(value ", редбул и Flash Up.", context)
    if !(actual == "Flash Up, Red Bull и Flash Up.")
        Fail("Partial brand override: " actual)
}
for order in [["Wolt", "Volt"], ["Volt", "Wolt"]] {
    rules := []
    seen := Map()
    for name in order
        JobManager.AddTranscriptStyleRule(rules, seen, name, "[вВ]олт")
    context.hotstringStyleRules := rules
    if !(JobManager.ApplyTranscriptStyle("Волт и волт.", context) == "Волт и волт.")
        Fail("Ambiguous variant should stay unchanged")
    JobManager.AddTranscriptStyleRule(rules, seen, "Wolt", "волт", true)
    if !(JobManager.ApplyTranscriptStyle("волт", context) == "Wolt")
        Fail("Manual variant must resolve a tie")
}
for scenario in [["00:00:02,400", false, "Up, пожалуйста."], ["00:00:05,000", false, "ап, пожалуйста."],
    ["00:00:02,400", true, "ап, пожалуйста."]] {
    records := [{ timeLine: "00:00:00,100 --> 00:00:01,000", text: "Там Flash" },
        { timeLine: scenario[1] " --> 00:00:06,300", text: "ап, пожалуйста.", boundary: { startsSpeakerTurn: scenario[2] } }]
    JobManager.RestoreNamesAcrossCues(records, Map("flash ап", "Flash Up"))
    if !(records[2].text == scenario[3]) || !(records[1].text == "Там Flash")
        Fail("Name across subtitle boundary: " records[2].text)
}
Expect(JobManager.FilterHallucinatedSubtitleRecords([{ timeLine: "00:00:00,000 --> 00:00:09,000", text: "Хм." }]).Length,
    0, "existing noise cleanup")
ExitApp(0)
`;

    try {
      fs.mkdirSync(path.join(directory, "resources"));
      fs.copyFileSync(
        path.resolve(__dirname, "../resources/russian_word_forms.txt"),
        path.join(directory, "resources", "russian_word_forms.txt"),
      );
      fs.writeFileSync(harnessPath, harness, "utf8");
      const result = childProcess.spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        windowsHide: true,
        cwd: directory,
        encoding: "utf8",
        timeout: 30_000,
      });
      assert.equal(result.status, 0, result.stderr || result.stdout || "AutoHotkey short-reply harness failed");
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  },
);

test("dashboard opens as a maximized desktop window and parks VLC", () => {
  const dashboardSource = readDashboardCore();
  const appControllerSource = readAppControllerSource();

  const showStart = dashboardSource.indexOf("    static Show");
  const showEnd = dashboardSource.indexOf("    static SuspendVlcAfterShow", showStart);
  const showDashboard = dashboardSource.slice(showStart, showEnd);
  const hideStart = dashboardSource.indexOf("    static Hide");
  const hideEnd = dashboardSource.indexOf("    static FinishHide", hideStart);
  const hideDashboard = dashboardSource.slice(hideStart, hideEnd);
  const finishHideStart = dashboardSource.indexOf("    static FinishHide");
  const finishHideEnd = dashboardSource.indexOf("    static OnClose", finishHideStart);
  const finishHide = dashboardSource.slice(finishHideStart, finishHideEnd);

  assert.ok(showStart >= 0 && showEnd > showStart);
  assert.ok(hideStart >= 0 && hideEnd > hideStart);
  assert.ok(finishHideStart >= 0 && finishHideEnd > finishHideStart);
  assert.match(showDashboard, /SetTimer\(ObjBindMethod\(this,\s*"SuspendVlcAfterShow"\),\s*-1\)/u);
  assert.match(dashboardSource, /static SuspendVlcAfterShow\(\*\)[\s\S]*?SuspendVlcForDashboardOpen\(\)/u);
  assert.match(
    showDashboard,
    /SWP_HIDEWINDOW[\s\S]*?SyncWebViewBounds\(true\)[\s\S]*?this\.window\.Gui\.Show\("Maximize"\)/u,
  );
  assert.match(showDashboard, /ClearTopmost\(guiHwnd\)/u);
  assert.match(showDashboard, /this\.EnsureTopmost\(hwnd\)[\s\S]*?WinActivate/u);
  assert.match(showDashboard, /ReleaseOpeningTopmost", hwnd, this\.hideGeneration\), -350/u);
  assert.match(dashboardSource, /static ReleaseOpeningTopmost\(hwnd, generation, \*\)[\s\S]*?generation = this\.hideGeneration[\s\S]*?this\.ClearTopmost\(hwnd\)/u);
  assert.match(dashboardSource, /static PeekGuiHwnd\(\)/u);
  assert.match(dashboardSource, /static OpenOnStartup\(\)/u);
  assert.match(dashboardSource, /static PrimeLayoutWhileHidden\(\)/u);
  assert.doesNotMatch(showDashboard, /\bSleep\(/u);
  assert.match(showDashboard, /WinActivate\("ahk_id " hwnd\)/u);
  assert.match(hideDashboard, /ShowWindow",\s*"Ptr",\s*hwnd,\s*"Int",\s*0\)/u);
  assert.match(hideDashboard, /SetTimer\(ObjBindMethod\(this,\s*"FinishHide",\s*hideGeneration\),\s*-1\)/u);
  assert.match(finishHide, /AppController\.RestoreVlcAfterDashboardHide\(\)/u);
  assert.match(hideDashboard, /ClearTopmost\(hwnd\)/u);
  assert.match(appControllerSource, /static vlcDashboardMinimizedHwnd := 0/u);
  assert.match(
    appControllerSource,
    /static SuspendVlcForDashboardOpen\(\*\)[\s\S]*?vlcDashboardMinimizedHwnd := VlcController\.RootWindow\(vlcHwnd\)[\s\S]*?MarkVlcUserMinimized\(vlcHwnd\)[\s\S]*?WinMinimize\("ahk_id " vlcHwnd\)/u,
  );
  assert.match(
    appControllerSource,
    /static RestoreVlcAfterDashboardHide\(\*\)[\s\S]*?vlcDashboardMinimizedHwnd := 0[\s\S]*?ClearUserMinimizedVlc\(vlcHwnd\)[\s\S]*?VlcController\.RestoreNoActivate\(vlcHwnd\)[\s\S]*?ScheduleActiveSubtitleLoad\(this\.vlcSubtitleFallbackPending\)/u,
  );
  assert.doesNotMatch(appControllerSource, /AlwaysOnTopTracker/u);
});

test("google window uses dashboard shell bounds and keeps its own topmost behavior", () => {
  const googleSource = fs.readFileSync(path.join(dashboardIncludesDir, "google_window.ahk"), "utf8");
  const dashboardSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard.ahk"), "utf8");
  const appLaunchSource = fs.readFileSync(path.join(dashboardIncludesDir, "app_launch.ahk"), "utf8");

  assert.match(googleSource, /Dashboard\.DefaultBounds\(referenceHwnd\)/u);
  assert.match(googleSource, /Dashboard\.ApplyShellWindowStyles\(hwnd\)/u);
  assert.match(googleSource, /Dashboard\.EnsureTopmost\(hwnd\)/u);
  assert.match(googleSource, /Dashboard\.ClearTopmost\(hwnd\)/u);
  assert.match(googleSource, /static Preload\(\*\)/u);
  assert.match(googleSource, /PrimeHomePage\(\*\)/u);
  assert.match(googleSource, /PrimeLayoutWhileHidden\(\)/u);
  assert.match(googleSource, /SWP_HIDEWINDOW[\s\S]*SetVisibleBounds\(guiHwnd, bounds, hiddenFlags\)/u);
  assert.match(googleSource, /PositionHidden\(guiHwnd, bounds\)[\s\S]*Gui\.Show\("Maximize"\)[\s\S]*this\.FocusWebView\(\)/u);
  assert.doesNotMatch(googleSource, /SetTimer\(.*PrimeHomePage|ApplyHiddenShellStyles|PrepareHiddenLayout/u);
  assert.match(appLaunchSource, /GoogleWindow\.Preload/u);
  assert.match(dashboardSource, /static ApplyShellWindowStyles\(hwnd\)/u);
});

test("Google accepts an answer only from the current navigation and protects newer clipboard content", () => {
  const googleSource = fs.readFileSync(path.join(dashboardIncludesDir, "google_window.ahk"), "utf8");

  assert.match(googleSource, /AddScriptToExecuteOnDocumentCreated\(this\.SearchScript\(\)\)/u);
  assert.match(googleSource, /WebMessageReceived\(ObjBindMethod\(this, "OnWebMessage"\)\)/u);
  assert.match(googleSource, /AreHostObjectsAllowed := false/u);
  assert.match(googleSource, /!this\.isVisible \|\| !this\.IsSearchPage\(args\.Source\)/u);
  assert.match(googleSource, /Hide\(finishHintSession := false\) \{\s*this\.CancelRequest\(\)/u);
  assert.match(googleSource, /parts\[2\] != pending\.navId[\s\S]*pending\.clipboard != DllCall\("GetClipboardSequenceNumber"[\s\S]*A_Clipboard := text/u);
  assert.match(googleSource, /A_Clipboard == text[\s\S]*NotificationCenter\.Show\(title, text, "success"[\s\S]*if NotificationSettings\.TaskSoundsEnabled\(\)\s+try TaskNotificationSound\.Play\(AppPaths\.TaskSoundPath\("clipboard-copy"\)\)/u);
  const empty = googleSource.slice(googleSource.indexOf("static NothingCopied"), googleSource.indexOf("static OnWebMessage"));
  assert.match(empty, /NotificationCenter\.Show\("Ничего не скопировано"/u);
  assert.doesNotMatch(empty, /PlaySound|TaskSound|A_Clipboard :=/u);
  // Browser selection is allowed on failure. Mouse handlers and scripted copies are not.
  assert.doesNotMatch(googleSource, /ClickToCopyScript|caretRangeFromPoint|postMessage\('copy\||execCommand\(|clipboard\.write|addEventListener\('(?:copy|click|mouse|pointer)/iu);
});

test("Google tracks a replacement document only for the same query and rejects stale clipboard replies", (t) => {
  const ahk = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-google-nav-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "google.ahk");
  // Run the actual navigation and reply handlers without taking focus or writing
  // to the desktop clipboard of a developer running the suite.
  const google = fs.readFileSync(path.join(dashboardIncludesDir, "google_window.ahk"), "utf8")
    .replaceAll("A_Clipboard", "TestDesktop.clip")
    .replaceAll('WinActive("ahk_id " this.GuiHwnd())', "TestDesktop.focused")
    .replaceAll('DllCall("GetClipboardSequenceNumber", "UInt")', "TestDesktop.sequence");
  const fixture = String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(dashboardIncludesDir, "dashboard.ahk")}
${google.replace("#Include <WebView2>", "#Include " + path.resolve(__dirname, "../lib/WebView2.ahk"))}
OnError((err, *) => ExitApp(99))
class TestDesktop {
    static clip := "Мой текст"
    static sequence := 1
    static focused := true
}
class NotificationSettings {
    static TaskSoundsEnabled() => false
}
GoogleWindow.window := {Gui: {Title: ""}, Navigate: (self, url) => url}
GoogleWindow.isVisible := true
StartRequest(ai := true) {
    GoogleWindow.Submit("Алия + Сан & Ко", ai)
    url := GoogleWindow.request.url
    GoogleWindow.OnNavigationStarting(0, {NavigationId: 41, Uri: url})
    return url
}
Navigate(url, user := false, id := 42) {
    GoogleWindow.OnNavigationStarting(0, {NavigationId: id, Uri: url, IsUserInitiated: user})
}
Reply(url, text, current := "") {
    GoogleWindow.OnWebMessage({Source: current != "" ? current : url}, {Source: url, TryGetWebMessageAsString: (self) => text})
}
first := StartRequest()
next := StrReplace(first, "%20", "+") "&source=test&"
Navigate(next)
if !GoogleWindow.request || GoogleWindow.request.navId != 42
    ExitApp(1)
Reply(first, "empty|41|missing")
if !GoogleWindow.request
    ExitApp(2)
TestDesktop.sequence++
Reply(next, "answer|42|Тест")
if GoogleWindow.request || !InStr(GoogleWindow.window.Gui.Title, "Буфер уже изменился")
    ExitApp(3)
for target in [next "&q=other", next "&udm=50", next "&tbm=isch", StrReplace(next, "udm=50", "udm=2")
    , StrReplace(next, "%2B", "+"), "https://www.google.com/search?q=other", "https://www.google.com/"] {
    StartRequest()
    Navigate(target)
    if GoogleWindow.request
        ExitApp(4)
}
StartRequest()
Navigate(next, true)
if GoogleWindow.request
    ExitApp(5)
StartRequest()
Navigate(next)
Navigate("https://www.google.com/sorry/index", false, 42)
if GoogleWindow.request || !InStr(GoogleWindow.window.Gui.Title, "проверку")
    ExitApp(6)
StartRequest(false)
Navigate(next)
if GoogleWindow.request
    ExitApp(7)
StartRequest()
Reply("https://www.google.com/search?q=other&udm=50", "empty|41|ambiguous")
if GoogleWindow.request || !InStr(GoogleWindow.window.Gui.Title, "Страница изменилась")
    ExitApp(8)
url := StartRequest()
Reply(url, "empty|41|selected")
if GoogleWindow.request || !InStr(GoogleWindow.window.Gui.Title, "Ничего не скопировано") || !InStr(GoogleWindow.window.Gui.Title, "Ctrl+C")
    ExitApp(9)
GoogleWindow.Submit("Алия + Сан & Ко")
folded := StrReplace(next, "%0A", "+")
Navigate(folded, true, 43)
if !GoogleWindow.request || GoogleWindow.request.navId != 43
    ExitApp(10)
page := {Source: folded, PostWebMessageAsString: (self, msg) => self.message := msg}
GoogleWindow.OnDocumentReady(page, {NavigationId: 43})
if !(page.message == "watch|43|ai|Алия + Сан & Ко")
    ExitApp(15)
TestDesktop.focused := false
Reply(folded, "answer|43|Тест")
if GoogleWindow.request || !InStr(GoogleWindow.window.Gui.Title, "Окно неактивно") || TestDesktop.clip != "Мой текст"
    ExitApp(11)
TestDesktop.focused := true
url := StartRequest()
Reply(url, "answer|41|Лишний", "https://www.google.com/search?udm=50&q=other")
if GoogleWindow.request || TestDesktop.clip != "Мой текст"
    ExitApp(12)
url := StartRequest()
GoogleWindow.openedFromHint := true
Reply(url, "answer|41|Алия Сан", folded)
if GoogleWindow.request || !(TestDesktop.clip == "Алия Сан") || !(GoogleWindow.copiedHintReplacement == "Алия Сан") || !InStr(GoogleWindow.window.Gui.Title, "Скопировано")
    ExitApp(13)
Reply(folded, "answer|41|Второй ответ")
if !(TestDesktop.clip == "Алия Сан")
    ExitApp(14)
ExitApp(0)
`;
  fs.writeFileSync(script, "\uFEFF" + fixture, "utf8");
  const run = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { windowsHide: true, timeout: 10000, encoding: "utf8" });
  assert.equal(run.status, 0, run.stdout + run.stderr);
});

test("google hint search hotkey opens google search for the visible inline completion", () => {
  const googleSource = fs.readFileSync(path.join(dashboardIncludesDir, "google_window.ahk"), "utf8");
  const hotkeysSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotkeys.ahk"), "utf8");
  const findReplaceSource = fs.readFileSync(path.join(dashboardIncludesDir, "find_replace_dialog.ahk"), "utf8");

  assert.match(googleSource, /static Search\(query, fromHint := false\)/u);
  assert.match(googleSource, /google\.com\/search\?q=/u);
  assert.match(googleSource, /static ConsumeHintCloseSeed\(/u);
  assert.match(googleSource, /FindReplaceDialog\.OpenWithSeed\(seed\)/u);
  assert.match(googleSource, /typemate\.rearmInlineCompletion/u);
  assert.match(
    googleSource,
    /replacement := this\.copiedHintReplacement[\s\S]*?if \(replacement = ""\)[\s\S]*?return ""/u,
  );
  assert.match(hotkeysSource, /id: "searchGoogleHint"/u);
  assert.match(hotkeysSource, /defaultBinding: "\^!RShift"/u);
  assert.match(hotkeysSource, /context: "typingOrGoogleVisible"/u);
  assert.match(hotkeysSource, /case "typingOrGoogleVisible":/u);
  assert.match(hotkeysSource, /static SearchGoogleHint\(\*\)/u);
  assert.match(
    hotkeysSource,
    /SearchGoogleHint\(\*\)[\s\S]*?GoogleWindow\.isVisible[\s\S]*?GoogleWindow\.Hide\(true\)[\s\S]*?FindReplaceDialog\.ReadInlineCompletionFindWord\(\)[\s\S]*?GoogleWindow\.Search\(hint, true\)/u,
  );
  assert.match(findReplaceSource, /static ReadInlineCompletionFindWord\(/u);
  assert.match(findReplaceSource, /static TouchInlineCompletionSignal\(/u);
  assert.match(findReplaceSource, /ageSeconds > 120/u);
});

test("legacy enter-after hotkeys are removed in favor of VS Code extension", () => {
  const hotkeysSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotkeys.ahk"), "utf8");
  const handlersSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotkeys_handlers.ahk"), "utf8");

  assert.doesNotMatch(hotkeysSource, /markEnterPressed/u);
  assert.doesNotMatch(hotkeysSource, /typingAfterEnter/u);
  assert.match(hotkeysSource, /insertNamePlain" index[\s\S]*?defaultBinding: plainNameDefaults\[index\]/u);
  assert.match(handlersSource, /InsertNamePlain\(num\)/u);
  assert.doesNotMatch(handlersSource, /InputManager/u);
});

test("SRT postprocessing inserts explicit placeholders for long empty subtitle gaps", () => {
  const jobsSource = readJobManagerSource();

  assert.match(jobsSource, /static subtitleGapPlaceholderText := "\[TypeMate: нет распознанной речи\]"/u);
  assert.match(jobsSource, /static subtitleGapPlaceholderMinSeconds := 8/u);
  assert.match(jobsSource, /static AddSubtitleGapPlaceholders\(records\)/u);
  assert.match(jobsSource, /startSecond - previousEnd >= this\.subtitleGapPlaceholderMinSeconds/u);
  assert.match(jobsSource, /!isPlaceholder && previousEnd >= 0/u);
  assert.match(jobsSource, /this\.AddSubtitleGapPlaceholders\(records\)/u);
});

test("hotstring replacement field offers inline Tab autocomplete", () => {
  const searchInputsSource = fs.readFileSync(
    path.join(dashboardIncludesDir, "dashboard_script_search_inputs.ahk"),
    "utf8",
  );
  const controlsCssSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css_controls.ahk"), "utf8");
  const runtimeSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_runtime.ahk"), "utf8");

  assert.match(searchInputsSource, /function collectHotstringReplacementSuggestions/u);
  assert.match(searchInputsSource, /case 'hotstringGlobalReplacement'/u);
  assert.match(searchInputsSource, /function initDashboardInlineSuggestionInputs/u);
  assert.match(
    searchInputsSource,
    /inlineSuggestionInputIds = \['hotstringGlobalReplacement', 'hotstringReplacement', 'textFileSearch'\]/u,
  );
  assert.match(searchInputsSource, /attachInlineInputCompletion\(input,[\s\S]*?dashboardFieldCompletion\(input\)/u);
  assert.doesNotMatch(searchInputsSource, /inline-hint-suffix/u);
  assert.match(controlsCssSource, /\.search-input-shell input\[type='text'\] \{[\s\S]*?color: var\(--text\)/u);
  assert.doesNotMatch(controlsCssSource, /\.search-input-shell input\[type='text'\] \{[^}]*color:\s*transparent/u);
  const uiWebViewSource = fs.readFileSync(path.join(dashboardIncludesDir, "ui_webview.ahk"), "utf8");
  assert.match(uiWebViewSource, /line\.append\(prefix, tail, badge\)/u);
  assert.match(uiWebViewSource, /--inline-suggest-badge-gap:\s*10px/u);
  assert.match(
    uiWebViewSource,
    /\.inline-hint \.inline-tab-badge[\s\S]*?margin-inline-start: var\(--inline-suggest-badge-gap\)/u,
  );
  assert.doesNotMatch(controlsCssSource, /\.search-input-shell \.inline-hint \.inline-tab-badge/u);
  assert.doesNotMatch(controlsCssSource, /\.search-input-shell \.inline-hint-line/u);
  assert.match(runtimeSource, /initDashboardInlineSuggestionInputs\(\)/u);
  assert.match(searchInputsSource, /clearOnlyInputIds = \['hotstringGlobalAbbr', 'hotstringAbbr'\]/u);
  assert.match(searchInputsSource, /function initDashboardClearInputs/u);
  assert.match(runtimeSource, /initDashboardClearInputs\(\)/u);
});

test("hotstring global save stays disabled until form is valid", () => {
  const hotstringsSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_hotstrings.ahk"), "utf8");

  assert.match(hotstringsSource, /function hotstringGlobalFormIsComplete/u);
  assert.match(hotstringsSource, /function syncHotstringGlobalSaveState/u);
  assert.match(
    hotstringsSource,
    /hotstringGlobalSave\.disabled = !hotstringGlobalFormIsComplete\(\) \|\| hasBlockingDuplicate/u,
  );
  assert.match(hotstringsSource, /updateHotstringDuplicateWarning\([\s\S]*?syncHotstringGlobalSaveState\(\)/u);
});

test("hotstring duplicate warning follows the VS Code runtime key", () => {
  const hotstringsSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_hotstrings.ahk"), "utf8");
  const editorSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotstring_editor.ahk"), "utf8");

  assert.match(hotstringsSource, /function hotstringAbbrConflict/u);
  assert.match(hotstringsSource, /hotstringAbbrConflict\(abbr, options, entryAbbr, entry\.options/u);
  assert.match(hotstringsSource, /function normalizeHotstringAbbrKey[\s\S]*?replace\(\/ё\/g, 'е'\)/u);
  assert.match(hotstringsSource, /function hotstringFormOptionsValue/u);
  assert.doesNotMatch(hotstringsSource, /kinds\.push\('Текст замены'\)/u);
  assert.match(editorSource, /static AbbrMatches/u);
  assert.match(editorSource, /static AbbrRuntimeKey\(abbr\)[\s\S]*?StrReplace\(StrLower\(Trim\(abbr\)\), "ё", "е"\)/u);
});

test("whitespace visualizer hides single spaces and counts runs of two or more", () => {
  const uiSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_ui.ahk"), "utf8");
  const settingsCssSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_app_css_settings.ahk"), "utf8");

  assert.match(uiSource, /function whitespaceNeedsVisualization\(value\)/u);
  assert.match(uiSource, /return \/\\t\/\.test\(value\) \|\| \/ \{2,\}\/\.test\(value\)/u);
  assert.match(uiSource, /if \(count < 2\) \{[\s\S]*?return repeatedHtmlSpaces\(count\)/u);
  assert.match(uiSource, /data-space-label=\\"' \+ String\(count\)/u);
  assert.doesNotMatch(settingsCssSource, /\.space-visual-space-run\.is-single/u);
  assert.doesNotMatch(settingsCssSource, /\.space-visual-space-run\.is-pair/u);
});

test("a long subtitle preview survives the normal watchdog and only delivers a current result", {
  skip: process.platform !== "win32" || !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
}, (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-preview-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const script = path.join(dir, "preview.ahk");
  fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${dashboardIncludesDir}\dashboard_bridge.ahk
class Dashboard {
    static newJobFromFilePending := false
    static delay := 0
    static Run(bridge, action, arg) {
        bridge.dashboardActionStartedTick := A_TickCount - Dashboard.delay
        bridge.WatchDashboardActionTimeout()
        return {ok: true, message: "table"}
    }
}
class AppErrorHandler {
    static Report(*) => 0
}
DashboardBridge.DefineProp("ExecuteDashboardAction", {Call: Dashboard.Run.Bind(Dashboard)})
DashboardBridge.DefineProp("PostSettingsActionResult", {Call: (bridge, result) => FileAppend("waiting ", "*")})
DashboardBridge.DefineProp("FinishDashboardActionResult", {Call: (bridge, result, action) => FileAppend(result.ok ? result.message : "timeout", "*")})
for elapsed in [35000, 700000] {
    Dashboard.delay := elapsed
    DashboardBridge.QueueDashboardAction("previewSubtitlePreparation", "test")
    SetTimer(DashboardBridge.dashboardActionCallback, 0)
    DashboardBridge.RunQueuedDashboardAction()
    if DashboardBridge.dashboardActionPending
        ExitApp(1)
}
ExitApp(0)
`, "utf8");
  const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
  const result = childProcess.spawnSync(ahk, ["/ErrorStdOut", script], { cwd: dir, windowsHide: true, timeout: 8000, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
  assert.equal(result.stdout, "waiting tabletimeout");
});

test("hotstring group sync removes lines without Array.Sort", () => {
  const editorSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotstring_editor.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_bridge.ahk"), "utf8");

  assert.match(editorSource, /static SortIntegersDescending\(values\)/u);
  assert.match(editorSource, /linesToRemove := this\.SortIntegersDescending\(linesToRemove\)/u);
  assert.doesNotMatch(editorSource, /linesToRemove\.Sort\(/u);
  assert.match(bridgeSource, /static IsHotstringDashboardAction\(action\)/u);
  assert.match(bridgeSource, /action = "syncDashboard"/u);
  assert.match(bridgeSource, /DashboardBridge\.IsHotstringDashboardAction\(action\)/u);
});

test("hotstring edit lookup scopes entry ids by category", () => {
  const hotstringsSource = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_hotstrings.ahk"), "utf8");
  const editorSource = fs.readFileSync(path.join(dashboardIncludesDir, "hotstring_editor.ahk"), "utf8");

  assert.match(editorSource, /id: String\(startLine\)/u);
  assert.match(
    hotstringsSource,
    /function findHotstringExpansionGroup\(entries, entry\)[\s\S]*?var categoryId = String\(entry\.categoryId \|\| ''\);[\s\S]*?return String\(item\.categoryId \|\| ''\) === categoryId/u,
  );
  assert.match(hotstringsSource, /formatHotstringAbbrList\(entry\.abbrs \|\| \[entry\.abbr\]\)/u);
  assert.match(hotstringsSource, /parseHotstringAbbrList\(row\.dataset\.abbrs/u);
});

test("recording menus stay inside the viewport and leave their toggle available", () => {
  const source = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_jobs.ahk"), "utf8");
  const from = source.indexOf("function jobMenuPlacement(");
  const to = source.indexOf("function positionJobMenu(", from);
  const place = new Function(source.slice(from, to) + "\nreturn jobMenuPlacement;")();
  const scenarios = [
    { viewport: [1440, 845], anchor: [960, 305], menu: [310, 410] },
    { viewport: [900, 640], anchor: [790, 300], menu: [310, 430] },
    { viewport: [860, 600], anchor: [805, 550], menu: [310, 430] },
    { viewport: [430, 325], anchor: [165, 130], menu: [310, 480] },
  ];
  for (const { viewport: [w, h], anchor: [left, top], menu: [width, height] } of scenarios) {
    const anchor = { left, top, right: left + 38, bottom: top + 38 };
    const rect = place(anchor, width, height, w, h);
    const right = rect.left + width;
    const bottom = rect.top + Math.min(height, rect.maxHeight);
    assert.ok(rect.left >= 0 && right <= w && rect.top >= 0 && bottom <= h && rect.maxHeight > 0);
    assert.ok(right <= left || rect.left >= anchor.right || bottom <= top || rect.top >= anchor.bottom);
    if (w >= 860) assert.ok(rect.maxHeight >= height, "no scrolling when the whole menu fits");
  }
});

test("destructive job actions are separate, require confirmation and follow the current recording", () => {
  const jobs = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_jobs.ahk"), "utf8");
  const settings = fs.readFileSync(path.join(dashboardIncludesDir, "dashboard_script_settings.ahk"), "utf8");
  const start = settings.indexOf("function settingConfirmation(");
  const end = settings.indexOf("\n                }", start);
  const { jobCardActions, jobCardActionKey, settingConfirmation } = new Function("escapeHtml", [
    jobs.slice(jobs.indexOf("function jobCardMoreMenu("), jobs.indexOf("function jobCardPreviewHtml(")),
    jobs.slice(jobs.indexOf("function jobActionButton("), jobs.indexOf("function findJob(")),
    settings.slice(start, end) + "}",
    "return { jobCardActions, jobCardActionKey, settingConfirmation };",
  ].join("\n"))(String);
  const job = { name: "Тестовая запись", hasSubtitle: true, canDelete: true };
  for (const kind of ["ready", "queued", "running", "polishing", "polishPaused", "failed", "cancelled", "idle"]) {
    const [primary, menu] = jobCardActions(job, "one", kind).split("<details");
    assert.doesNotMatch(primary, /data-action="deleteJob"/u);
    assert.match(menu, /danger-button[^>]*data-action="deleteJob" data-job-id="one">[^<]+<\/button><\/div><\/details>$/u);
    const blocked = jobCardActions({ ...job, canDelete: false }, "one", kind);
    assert.match(blocked, /data-action="deleteJob"[^>]*disabled/u);
  }
  const confirm = settingConfirmation("deleteJob", job);
  assert.equal(confirm.danger, true);
  assert.ok(confirm.message.includes(job.name));
  const pending = { ...job, hasSubtitle: false };
  assert.doesNotMatch(jobCardActions(pending, "one", "running"), /forceJobSubtitleToVlc|exportJobToDesktop/u);
  assert.notEqual(jobCardActionKey(pending, "running"), jobCardActionKey(job, "running"));
  assert.notEqual(jobCardActionKey(job, "failed"), jobCardActionKey({ ...job, canResume: true }, "failed"));
});
