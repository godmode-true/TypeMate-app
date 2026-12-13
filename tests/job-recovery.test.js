const { test } = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { readJobManagerSource } = require("./lib/job-manager-source");

const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
function scenario(name, body) {
  test(name, { skip: !fs.existsSync(ahk) && "AutoHotkey v2 is required" }, (t) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "TypeMate записи "));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const script = path.join(dir, "jobs.ahk");
    fs.writeFileSync(script, String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.resolve(__dirname, "../includes/app_util.ahk")}
${readJobManagerSource()}
class AppPaths {
    static JobsDir() => A_ScriptDir "\jobs"
}
class MediaActions {
    static attempts := 0
    static FindFfmpeg() => A_AhkPath
    static ExtractVideoPoster(*) {
        this.attempts++
        return false
    }
}
Check(ok, description) {
    if !ok
        throw Error(description)
}
OnError((err, *) => (FileAppend(err.Message Chr(10) err.Stack, "**", "UTF-8"), ExitApp(1)))
NewJob(n, status, name := "test") {
    id := "20260101-00000" n
    dir := JobManager.JobDir(id)
    DirCreate(dir)
    JobManager.SetJobStatus(id, status, "detail")
    return {id: id, status: status, message: "detail", name: name, mediaBaseName: name,
        dir: dir, mediaPath: dir "\" name ".mp4"}
}
${body}
ExitApp(0)
`);
    const result = spawnSync(ahk, ["/ErrorStdOut", script], { cwd: dir, encoding: "utf8", windowsHide: true, timeout: 10000 });
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stderr || result.stdout);
  });
}

scenario("a running job does not requeue failed or cancelled work or erase its failure details", String.raw`
class QueueFixture extends JobManager {
    static items := []
    static Jobs() => this.items
    static PipelineOccupantJobId() => this.items[1].id
    static PipelineQueueIndex(id) => id = this.items[1].id ? 1 : 9998
    static IsJobRunning(id) => id = this.items[1].id
}
items := [NewJob(1, "transcribing"), NewJob(2, "failed"), NewJob(3, "cancelled"), NewJob(4, "waiting_subtitle")]
QueueFixture.items := items
QueueFixture.SyncQueueStatusesForRunningJob(items[1].id)
for job in [items[2], items[3]] {
    path := JobManager.JobInfoPath(job.id)
    Check(IniRead(path, "Job", "status") = job.status && IniRead(path, "Job", "message") = "detail", job.status " overwritten")
    Check(QueueFixture.JobEffectiveStatus(job) = job.status, job.status " displayed as queued")
}
Check(IniRead(JobManager.JobInfoPath(items[4].id), "Job", "status") = "queued", "New work was skipped")
`);

scenario("a restart ignores internal SRT copies and a recording named polish.work survives cleanup", String.raw`
class PipelineFixture extends JobManager {
    static finalized := false
    static FinalizePipelinePlayback(job) => this.finalized := job.id
    static PolishJobSubtitle(*) => Check(false, "Sage must only run on request")
}
job := NewJob(1, "ready")
srt := "1" Chr(10) "00:00:00,000 --> 00:00:02,000" Chr(10) "Текст."
for name in ["test_enhanced.srt", "polish.work.srt"]
    FileAppend(srt, job.dir "\" name, "UTF-8")
Check(JobManager.SubtitlePathForJob(job) = "", "Stale service file impersonated the original subtitle")
legacy := job.dir "\old.srt"
FileAppend(srt, legacy, "UTF-8")
Check(JobManager.SubtitlePathForJob(job) = legacy, "Lost legacy SRT")
Check(PipelineFixture.RunPostTranscriptionPipeline(job) && PipelineFixture.finalized = job.id, "Playback was not finalized")
collision := NewJob(2, "ready", "polish.work")
primary := collision.dir "\polish.work.srt"
FileAppend(srt, primary, "UTF-8")
JobManager.ClearPolishCheckpoint(collision)
Check(JobManager.SubtitlePathForJob(collision) = primary, "Checkpoint cleanup removed the actual SRT")
`);

scenario("Sage resume requires the same prepared text even with an unchanged SRT revision", String.raw`
class CheckpointFixture extends JobManager {
    static PolishSourceRevision(*) => "unchanged"
}
job := NewJob(1, "ready")
FileAppend("Иван", JobManager.PolishWorkingSrtPath(job), "UTF-8")
checkpoint := {total: 1, sourceRevision: "unchanged"}
Check(CheckpointFixture.IsPolishCheckpointCompatible(job, checkpoint, "Иван"), "Valid checkpoint refused")
Check(!CheckpointFixture.IsPolishCheckpointCompatible(job, checkpoint, "Игор"), "Reused corrections for different text")
`);

scenario("a reused PID is neither adopted nor stopped and unrelated commands are ignored", String.raw`
class ProcessFixture extends JobManager {
    static stopped := []
    static found := []
    static StopProcessTree(pid) => this.stopped.Push(pid)
    static FindExistingTranscriptionPids(*) => this.found
    static FindExistingMediaPreparationPids(*) => this.found
    static StartTranscriptionMonitor() => true
    static StartMediaPreparationMonitor() => true
}
job := NewJob(1, "transcribing")
pid := ProcessExist()
ProcessFixture.SetJobTranscriptionPid(job.id, pid)
ProcessFixture.SetJobMediaPreparationPid(job.id, pid)
ProcessFixture.StopJobTranscription(job)
ProcessFixture.StopJobMediaPreparation(job)
Check(!ProcessFixture.stopped.Length, "Unverified process would be terminated")
ProcessFixture.SetJobTranscriptionPid(job.id, pid)
ProcessFixture.SetJobMediaPreparationPid(job.id, pid)
Check(!ProcessFixture.AdoptExistingTranscription(job) && !ProcessFixture.AdoptExistingMediaPreparation(job), "Adopted an unrelated PID")
ProcessFixture.found := [pid]
Check(ProcessFixture.AdoptExistingTranscription(job), "Confirmed worker not recovered")
ProcessFixture.StopJobTranscription(job)
Check(ProcessFixture.stopped.Length = 1 && ProcessFixture.stopped[1] = pid, "Confirmed worker not stopped")
script := JobManager.SonaScriptPath(job)
Check(JobManager.IsWorkerCommand('powershell.exe -NoProfile -File "' script '"', script), "Valid worker not recognized")
Check(!JobManager.IsWorkerCommand('powershell.exe -File "' script '.bak"', script), "Accepted a prefix")
Check(!JobManager.IsWorkerCommand('powershell.exe -File "other.ps1" "' script '"', script), "Accepted a parameter")
`);

scenario("an unavailable poster is retried after a source change, not during each dashboard refresh", String.raw`
job := NewJob(1, "ready")
FileAppend("broken", job.mediaPath)
JobManager.EnsureJobPoster(job)
JobManager.EnsureJobPoster(job)
Check(MediaActions.attempts = 1, "Repeated FFmpeg on the same broken video")
FileAppend("restored", job.mediaPath)
JobManager.EnsureJobPoster(job)
Check(MediaActions.attempts = 2, "Did not retry after source changed")
`);
