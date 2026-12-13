const { test } = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const sidecarsSource = fs.readFileSync(
  path.resolve(__dirname, "../includes/job_manager/sidecars.ahk"),
  "utf8",
);
const transcriptionControlSource = fs.readFileSync(
  path.resolve(__dirname, "../includes/job_manager/transcription_control.ahk"),
  "utf8",
);

test("VLC subtitle sidecar revisions are stable SHA-256 content hashes", () => {
  assert.match(sidecarsSource, /static SubtitleFileRevision\(path\)/u);
  assert.match(sidecarsSource, /static SubtitleFileRevisionFromHandle\(fileHandle\)/u);
  assert.match(
    sidecarsSource,
    /static SubtitleFileRevision\(path\)[\s\S]*?OpenSubtitleFileHandle\(path, 0x80000000, 0x1\)[\s\S]*?SubtitleFileRevisionFromHandle\(handle\)/u,
  );
  assert.match(
    sidecarsSource,
    /static SubtitleFileRevisionFromHandle[\s\S]*?BCryptOpenAlgorithmProvider[\s\S]*?ReadFile[\s\S]*?BCryptHashData[\s\S]*?BCryptFinishHash[\s\S]*?return hash "-" byteCount/u,
  );
  assert.doesNotMatch(sidecarsSource, /static FileSha256\(path\)/u);
  assert.match(
    sidecarsSource,
    /VlcSubtitleSidecarPath\(job, subtitlePath\)[\s\S]*?SubtitleFileRevision\(subtitlePath\)/u,
  );
});

test("subtitle sidecar equality compares bytes instead of trusting coarse timestamps", () => {
  const start = sidecarsSource.indexOf("static FilesHaveSameContent(");
  assert.ok(start >= 0);
  const body = sidecarsSource.slice(start);

  assert.match(
    body,
    /OpenSubtitleFileHandle\(leftPath, 0x80000000, 0x1\)[\s\S]*?OpenSubtitleFileHandle\(rightPath, 0x80000000, 0x1\)/u,
  );
  assert.match(body, /static FileHandlesHaveSameContent\(leftHandle, rightHandle\)/u);
  assert.match(body, /SetFilePointerEx[\s\S]*?ReadFile[\s\S]*?msvcrt\\memcmp/u);
  assert.doesNotMatch(body, /RawRead\(|FileOpen\(/u);
  assert.doesNotMatch(body, /Same size \+ same mtime/u);
});

test("external ownership is target-path scoped and unowned siblings are never overwritten", () => {
  const start = sidecarsSource.indexOf("static SyncSubtitleSidecarForMedia(");
  const end = sidecarsSource.indexOf("static SidecarSubtitlePathForMedia(", start);
  assert.ok(start >= 0 && end > start);
  const body = sidecarsSource.slice(start, end);

  assert.match(body, /IsSubtitleSidecarOwned\(job, targetPath\)/u);
  assert.match(body, /if \(existedBefore && !ownedBefore\)\s*\r?\n\s*return sameBefore \? targetPath : ""/u);
  assert.match(body, /OverwriteOwnedSubtitleSidecar\(job, subtitlePath, targetPath, expectedSourceRevision\)/u);
  assert.match(body, /CreateOwnedSubtitleSidecar\(job, subtitlePath, targetPath, expectedSourceRevision\)/u);
  assert.doesNotMatch(body, /FileCopy\(subtitlePath, targetPath, false\)/u);
  assert.doesNotMatch(body, /isSourceSidecar|sourceWasMarkedOwned|sourceSubtitleFingerprint/u);
});

test("persisted ownership binds path, content revision, file identity, and change time", () => {
  assert.match(sidecarsSource, /SubtitleSidecarOwnershipV2/u);
  assert.match(sidecarsSource, /"path" slot/u);
  assert.match(sidecarsSource, /"sourceRevision" slot/u);
  assert.match(sidecarsSource, /"targetRevision" slot/u);
  assert.match(sidecarsSource, /"targetIdentity" slot/u);
  assert.match(sidecarsSource, /GetFileInformationByHandleEx/u);
  assert.match(sidecarsSource, /WindowsFileIdentityChangeMarkerFromHandle/u);
  assert.match(sidecarsSource, /this\.BufferHex\(fileIdInfo, 8, 16\)/u);
  assert.match(sidecarsSource, /this\.BufferHex\(basicInfo, 24, 8\)/u);

  const recordStart = sidecarsSource.indexOf("static RecordSubtitleSidecarOwnership(");
  const recordEnd = sidecarsSource.indexOf("static OpenSubtitleFileHandle(", recordStart);
  const recordBody = sidecarsSource.slice(recordStart, recordEnd);
  assert.match(
    recordBody,
    /sourceHandle := 0, targetHandle := 0[\s\S]*?!sourceHandle \|\| !targetHandle/u,
  );
  assert.match(recordBody, /SubtitleFileRevisionFromHandle\(sourceHandle\)/u);
  assert.match(recordBody, /SubtitleFileRevisionFromHandle\(targetHandle\)/u);
  assert.match(recordBody, /WindowsFileIdentityChangeMarkerFromHandle\(targetHandle\)/u);
  assert.match(recordBody, /FileHandlesHaveSameContent\(sourceHandle, targetHandle\)/u);
  assert.doesNotMatch(recordBody, /FilesHaveSameContent\(sourcePath, sidecarPath\)/u);
  assert.match(recordBody, /IniWrite\("1", infoPath, section, "owned" slot\)/u);
});

test("ownership validation is tri-state and revokes only authoritative invalidity", () => {
  const start = sidecarsSource.indexOf("static SubtitleSidecarOwnershipRecord(");
  const end = sidecarsSource.indexOf("static IsSubtitleSidecarOwned(", start);
  const body = sidecarsSource.slice(start, end);

  assert.ok(start >= 0 && end > start);
  assert.match(body, /metadataValid :=[\s\S]*?if !metadataValid \{[\s\S]*?ClearSubtitleSidecarOwnership/u);
  assert.match(
    body,
    /targetHandle := this\.OpenSubtitleFileHandle\(sidecarPath, 0x80000080, 0x1\)[\s\S]*?openError := A_LastError/u,
  );
  assert.match(
    body,
    /if !targetHandle \{[\s\S]*?openError = 2 \|\| openError = 3[\s\S]*?ClearSubtitleSidecarOwnership[\s\S]*?return false/u,
  );
  assert.doesNotMatch(
    body,
    /if !targetHandle \{(?:(?!openError = 2 \|\| openError = 3)[\s\S])*?ClearSubtitleSidecarOwnership/u,
  );
  const inconclusiveIndex = body.indexOf('if (observedRevision = "" || observedIdentity = "" || pathIdentity = "")');
  const mismatchIndex = body.indexOf("if (targetRevision != observedRevision", inconclusiveIndex);
  assert.ok(inconclusiveIndex > 0 && mismatchIndex > inconclusiveIndex);
  assert.doesNotMatch(body.slice(inconclusiveIndex, mismatchIndex), /ClearSubtitleSidecarOwnership/u);
  assert.match(
    body.slice(mismatchIndex),
    /targetRevision != observedRevision[\s\S]*?targetIdentity != observedIdentity[\s\S]*?pathIdentity != observedIdentity[\s\S]*?ClearSubtitleSidecarOwnership/u,
  );
});

test("cleanup converges only after every committed external ownership record is gone", () => {
  const externalStart = sidecarsSource.indexOf("static RemoveGeneratedExternalSubtitleSidecars(");
  const externalEnd = sidecarsSource.indexOf("static OwnedSubtitleSidecarPaths(", externalStart);
  const externalBody = sidecarsSource.slice(externalStart, externalEnd);
  assert.ok(externalStart >= 0 && externalEnd > externalStart);
  assert.ok((externalBody.match(/for sidecarPath in this\.OwnedSubtitleSidecarPaths\(job\)/gu) || []).length >= 2);
  assert.match(externalBody, /DeleteOwnedSubtitleSidecar\(job, sidecarPath\)/u);
  assert.match(
    externalBody,
    /for sidecarPath in this\.OwnedSubtitleSidecarPaths\(job\)[\s\S]*?if !this\.IsInternalSubtitleSidecar\(job, sidecarPath\)\s*return false[\s\S]*?return true/u,
  );
  assert.doesNotMatch(externalBody, /FileExist\(subtitlePath\)|SubtitlePathForJob/u);

  const ownedPathsStart = externalEnd;
  const ownedPathsEnd = sidecarsSource.indexOf(
    "static WaitForGeneratedExternalSubtitleSidecarCleanup(",
    ownedPathsStart,
  );
  const ownedPathsBody = sidecarsSource.slice(ownedPathsStart, ownedPathsEnd);
  assert.match(ownedPathsBody, /IniRead\(infoPath, section, "owned" A_Index, "0"\) != "1"/u);
  assert.match(ownedPathsBody, /sidecarPath := IniRead\(infoPath, section, "path" A_Index, ""\)/u);
  assert.doesNotMatch(ownedPathsBody, /SubtitleSidecarOwnershipRecord|IsSubtitleSidecarOwned/u);

  const waitStart = ownedPathsEnd;
  const waitEnd = sidecarsSource.indexOf("static IsPathUnderDir(", waitStart);
  const waitBody = sidecarsSource.slice(waitStart, waitEnd);
  assert.match(
    waitBody,
    /deadline := A_TickCount \+ Max\(0, timeoutMs\)[\s\S]*?if this\.RemoveGeneratedExternalSubtitleSidecars\(job\)\s*return true[\s\S]*?if \(A_TickCount >= deadline\)\s*return false[\s\S]*?Sleep\(100\)/u,
  );

  const deleteStart = sidecarsSource.indexOf("static DeleteOwnedSubtitleSidecar(");
  const deleteEnd = sidecarsSource.indexOf("static SyncVlcSubtitleSidecar(", deleteStart);
  const deleteBody = sidecarsSource.slice(deleteStart, deleteEnd);
  assert.match(deleteBody, /SubtitleSidecarOwnershipRecord\(job, sidecarPath\)/u);
  assert.match(deleteBody, /OpenSubtitleFileHandle\(sidecarPath, 0x80010080, 0x1\)/u);
  assert.match(deleteBody, /WindowsFileIdentityChangeMarkerFromHandle\(handle\)/u);
  assert.match(deleteBody, /DeleteSubtitleFileHandle\(handle\)/u);
  assert.match(deleteBody, /ClearSubtitleSidecarOwnership\(job\.id, sidecarPath\)/u);
  assert.doesNotMatch(externalBody, /RemoveGeneratedSubtitleSidecar/u);

  const deleteHandleStart = sidecarsSource.indexOf("static DeleteSubtitleFileHandle(");
  const deleteHandleEnd = sidecarsSource.indexOf("static BufferHex(", deleteHandleStart);
  const deleteHandleBody = sidecarsSource.slice(deleteHandleStart, deleteHandleEnd);
  assert.match(deleteHandleBody, /SetFileInformationByHandle/u);

  const overwriteStart = sidecarsSource.indexOf("static OverwriteOwnedSubtitleSidecar(");
  const overwriteEnd = sidecarsSource.indexOf("static CreateOwnedSubtitleSidecar(", overwriteStart);
  const overwriteBody = sidecarsSource.slice(overwriteStart, overwriteEnd);
  assert.match(overwriteBody, /OpenSubtitleFileHandle\(sidecarPath, 0xC0010000, 0x1\)/u);
  assert.match(overwriteBody, /mutationStarted := false/u);
  assert.match(
    overwriteBody,
    /ClearSubtitleSidecarOwnership\(job\.id, sidecarPath\)[\s\S]*?mutationStarted := true[\s\S]*?CopySubtitleFileHandles/u,
  );
  assert.match(
    overwriteBody,
    /finally \{[\s\S]*?mutationStarted && !committed[\s\S]*?DeleteSubtitleFileHandle\(targetHandle\)[\s\S]*?ClearSubtitleSidecarOwnership/u,
  );
});

test("job restart and deletion preserve canonical state until external sidecar cleanup succeeds", () => {
  const restartStart = transcriptionControlSource.indexOf("    static RestartJob");
  const restartEnd = transcriptionControlSource.indexOf("    static DeleteActiveJob", restartStart);
  const restartBody = transcriptionControlSource.slice(restartStart, restartEnd);
  const restartWaitIndex = restartBody.indexOf("WaitForGeneratedExternalSubtitleSidecarCleanup(job, 1500)");
  const canonicalDeleteIndex = restartBody.indexOf("FileDelete(subtitlePath)", restartWaitIndex);

  assert.ok(restartStart >= 0 && restartEnd > restartStart);
  assert.ok(restartWaitIndex > 0 && canonicalDeleteIndex > restartWaitIndex);
  assert.match(
    restartBody,
    /if !this\.WaitForGeneratedExternalSubtitleSidecarCleanup\(job, 1500\) \{\s*return \{\s*ok: false,[\s\S]*?refreshJobs: true\s*\}\s*\}/u,
  );

  assert.match(sidecarsSource, /static CleanupExternalSubtitleSidecarsForJobDelete\(job, timeoutMs := 1500\)/u);
  assert.match(sidecarsSource, /ClearSubtitleSidecarOwnership\(job\.id, sidecarPath\)/u);

  const deleteStart = transcriptionControlSource.indexOf("    static DeleteJob(jobId)");
  const deleteEnd = transcriptionControlSource.indexOf("    static ReleaseJobPlaybackLocks", deleteStart);
  const deleteBody = transcriptionControlSource.slice(deleteStart, deleteEnd);
  const deleteCleanupIndex = deleteBody.indexOf("CleanupExternalSubtitleSidecarsForJobDelete(job, 1500)");
  const deleteDirectoryIndex = deleteBody.indexOf("this.DeleteJobDirectory(jobDir)", deleteCleanupIndex);
  const removeQueueIndex = deleteBody.indexOf("this.RemoveJobFromPipelineQueue(job.id)", deleteDirectoryIndex);

  assert.ok(deleteStart >= 0 && deleteEnd > deleteStart);
  assert.ok(
    deleteCleanupIndex > 0 &&
      deleteDirectoryIndex > deleteCleanupIndex &&
      removeQueueIndex > deleteDirectoryIndex,
  );
  assert.match(deleteBody, /Внешний SRT остался на диске/u);
  assert.doesNotMatch(
    deleteBody,
    /Не удалось безопасно удалить внешний SRT/u,
  );

  const deleteAllStart = transcriptionControlSource.indexOf("    static DeleteAllJobs()");
  const deleteAllBody = transcriptionControlSource.slice(deleteAllStart);
  const deleteAllCleanupIndex = deleteAllBody.indexOf("CleanupExternalSubtitleSidecarsForJobDelete(job, 1500)");
  const deleteAllDirectoryIndex = deleteAllBody.indexOf("this.DeleteJobDirectory(A_LoopFileFullPath)", deleteAllCleanupIndex);
  const deleteAllQueueIndex = deleteAllBody.indexOf("this.RemoveJobFromPipelineQueue(job.id)", deleteAllDirectoryIndex);

  assert.ok(deleteAllStart >= 0);
  assert.ok(
    deleteAllCleanupIndex > 0 &&
      deleteAllDirectoryIndex > deleteAllCleanupIndex &&
      deleteAllQueueIndex > deleteAllDirectoryIndex,
  );
  assert.doesNotMatch(
    deleteAllBody,
    /if !this\.WaitForGeneratedExternalSubtitleSidecarCleanup\(job, 1500\) \{\s*failed \+= 1\s*continue\s*\}/u,
  );
  assert.match(deleteAllBody, /this\.activeJobId := failed > 0 \? this\.LatestJobId\(\) : ""/u);
  assert.match(
    deleteAllBody,
    /if \(failed > 0\)\s*this\.SavePipelineQueueOrder\(this\.OrderedPipelineJobIds\(\)\)\s*else\s*this\.SavePipelineQueueOrder\(\[\]\)/u,
  );
});

const ahkExe = path.join(
  process.env.ProgramFiles || "C:\\Program Files",
  "AutoHotkey",
  "v2",
  "AutoHotkey64.exe",
);

test(
  "automatic file handling stays internal while explicit export preserves subtitle ownership",
  { skip: process.platform !== "win32" || !fs.existsSync(ahkExe) },
  () => {
    const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-sidecars-"));
    const harnessPath = path.join(tempDir, "sidecar-ownership-regression.ahk");
    const appPathsPath = path.resolve(__dirname, "../includes/app_paths.ahk");
    const appUtilPath = path.resolve(__dirname, "../includes/app_util.ahk");
    const jobsPath = path.resolve(__dirname, "../includes/jobs.ahk");
    const transcriptMediaDurationPath = path.resolve(__dirname, "../includes/transcript_media_duration.ahk");
    const wordExportPath = path.resolve(__dirname, "../includes/word_export.ahk");
    const harness = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off
#Include ${appPathsPath}
#Include ${appUtilPath}
#Include ${jobsPath}
#Include ${transcriptMediaDurationPath}
#Include ${wordExportPath}

Fail(message) {
    FileAppend(message, "*")
    ExitApp(1)
}

Expect(condition, message) {
    if !condition
        Fail(message)
}

class FailingCopyJobManager extends JobManager {
    static CopySubtitleFileHandles(sourceHandle, targetHandle) {
        return false
    }
}

Rewrite(path, content) {
    file := FileOpen(path, "w", "UTF-8-RAW")
    if !IsObject(file)
        Fail("cannot rewrite " path)
    file.Write(content)
    file.Close()
}

jobId := "20260801-120000"
jobDir := JobManager.JobDir(jobId)
externalDir := A_ScriptDir "\\external"
DirCreate(jobDir)
DirCreate(externalDir)
sourceSubtitle := jobDir "\\generated.srt"
sourceMedia := externalDir "\\foo.mkv"
exportMedia := externalDir "\\foo.mp4"
targetSubtitle := externalDir "\\foo.srt"
FileAppend("media-a", sourceMedia, "UTF-8-RAW")
FileAppend("media-b", exportMedia, "UTF-8-RAW")
FileAppend("generated-a", sourceSubtitle, "UTF-8-RAW")
job := {
    id: jobId,
    dir: jobDir,
    sourcePath: sourceMedia,
    mediaPath: sourceMedia,
    mediaBaseName: "foo",
    name: "foo"
}

Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle) = "" && !FileExist(targetSubtitle),
    "automatic playback created an external SRT")
managedMedia := jobDir "\managed.mp4"
FileAppend("managed-media", managedMedia, "UTF-8-RAW")
managedSubtitle := JobManager.SyncSubtitleSidecarForMedia(job, managedMedia, sourceSubtitle)
Expect(managedSubtitle != "" && FileRead(managedSubtitle, "UTF-8") = "generated-a",
    "automatic playback did not attach internal subtitles")

existingText := AppUtil.CompanionTextPath(sourceMedia)
workingText := JobManager.WorkingTranscriptPath(job)
Expect(workingText != "" && FileGetSize(workingText) = 0 && !FileExist(existingText),
    "working text was not created independently from the source and automatic subtitles")
Rewrite(workingText, "my transcript")
Expect(JobManager.WorkingTranscriptPath(job) = workingText && FileRead(workingText, "UTF-8") = "my transcript",
    "reopening did not preserve the user text")
Rewrite(existingText, "existing companion")
anotherJob := { id: "20260801-120001", dir: jobDir, sourcePath: sourceMedia, mediaPath: sourceMedia }
Expect(JobManager.WorkingTranscriptPath(anotherJob) = existingText && FileRead(existingText, "UTF-8") = "existing companion",
    "existing text beside the media was skipped or modified")
Expect(!JobManager.IsPathUnderDir(JobManager.PathKey(AppPaths.JobsDir()), workingText),
    "deleting jobs may also remove the user's working text")

archiveId := "20260801-120200"
archiveDir := JobManager.JobDir(archiveId)
DirCreate(archiveDir)
AppPaths.selfTestRoot := A_ScriptDir "\isolation"
original := externalDir "\archive.mkv"
FileAppend("original media", original, "UTF-8-RAW")
archiveJob := { id: archiveId, mediaPath: original, sourcePath: original }
archiveText := JobManager.WorkingTranscriptPath(archiveJob)
Rewrite(archiveText, "preserved transcript")
JobManager.SetJobMediaDuration(archiveId, 123.5)
JobManager.ArchiveWorkingTranscript(archiveJob)
FileDelete(JobManager.JobInfoPath(archiveId))
DirDelete(archiveDir)
Expect(TranscriptMediaDuration.ForTranscript(archiveText) = 123.5,
    "archiving discarded the duration needed for Word export")
finishedText := externalDir "\finished.txt"
body := "Модератор: Тест."
oldTimecode := "(02:47:25)"
duration := "(00:02:04)"
endLine := "Конец записи."
cr := Chr(13)
lf := Chr(10)
finished := body cr lf cr lf oldTimecode cr lf endLine cr lf
for text in [body, body lf endLine, body lf oldTimecode, finished, body cr cr duration cr endLine] {
    Expect(WordExport.WithRecordingEnd(text, duration) = body cr cr duration cr endLine,
        "Word export did not write one recording end with the measured duration")
}
Expect(InStr(WordExport.WithRecordingEnd(oldTimecode lf body, duration), oldTimecode) = 1,
    "Word export removed a timecode inside the transcript")
Rewrite(finishedText, finished)
IniWrite("10045|", TranscriptMediaDuration.StoragePath(), "Durations", TranscriptMediaDuration.StorageKey(finishedText))
rejected := false
try WordExport.Export(finishedText, "")
catch as err
    rejected := InStr(err.Message, AppUtil.FileName(finishedText)) > 0
Expect(rejected, "Word export accepted a duration without a matching recording")
readded := { id: "20260801-120201", sourcePath: original, mediaPath: original }
Expect(JobManager.WorkingTranscriptPath(readded, false) = archiveText,
    "re-adding the same media did not reconnect its working transcript")
otherDir := externalDir "\other"
DirCreate(otherDir)
unrelated := otherDir "\archive.mkv"
FileCopy(original, unrelated)
Expect(JobManager.WorkingTranscriptPath({ id: readded.id, sourcePath: unrelated, mediaPath: unrelated }, false) != archiveText,
    "same-name media from another directory inherited a draft")
Rewrite(original, "changed media contents")
Expect(JobManager.WorkingTranscriptPath(readded, false) != archiveText,
    "stale transcript attached to replaced media")
Expect(TranscriptMediaDuration.Stored(archiveText) = 0,
    "replacing the media retained a stale export duration")

catalogText := externalDir "\catalog.txt"
for index, seconds in [125, 128] {
    catalogId := "20260801-12030" index
    catalogDir := JobManager.JobDir(catalogId)
    DirCreate(catalogDir)
    catalogMedia := catalogDir "\catalog.wav"
    Rewrite(catalogMedia, "fixture recording")
    IniWrite(catalogMedia, JobManager.JobInfoPath(catalogId), "Job", "mediaPath")
    JobManager.SetJobMediaDuration(catalogId, seconds)
    if (index = 1)
        Expect(TranscriptMediaDuration.ForTranscript(catalogText) = seconds,
            "export did not find a unique same-name recording in TypeMate")
}
Expect(TranscriptMediaDuration.ForTranscript(otherDir "\catalog.txt") = 0,
    "export selected an ambiguous same-name recording")

; BOM bytes are part of both equality and revision identity. Equal BOM files must
; compare equal, while same-size files with different BOM bytes must not collide.
bomLeft := externalDir "\\bom-left.srt"
bomRight := externalDir "\\bom-right.srt"
bomUtf8 := Buffer(6)
NumPut("UChar", 0xEF, bomUtf8, 0)
NumPut("UChar", 0xBB, bomUtf8, 1)
NumPut("UChar", 0xBF, bomUtf8, 2)
NumPut("UChar", 0x41, bomUtf8, 3)
NumPut("UChar", 0x42, bomUtf8, 4)
NumPut("UChar", 0x43, bomUtf8, 5)
bomUtf16 := Buffer(6)
NumPut("UChar", 0xFF, bomUtf16, 0)
NumPut("UChar", 0xFE, bomUtf16, 1)
NumPut("UChar", 0x41, bomUtf16, 2)
NumPut("UChar", 0x00, bomUtf16, 3)
NumPut("UChar", 0x42, bomUtf16, 4)
NumPut("UChar", 0x00, bomUtf16, 5)
bomFile := FileOpen(bomLeft, "w", "UTF-8-RAW")
bomFile.RawWrite(bomUtf8)
bomFile.Close()
FileCopy(bomLeft, bomRight, false)
Expect(JobManager.FilesHaveSameContent(bomLeft, bomRight), "equal BOM files compared different")
revisionUtf8 := JobManager.SubtitleFileRevision(bomLeft)
bomFile := FileOpen(bomRight, "w", "UTF-8-RAW")
bomFile.RawWrite(bomUtf16)
bomFile.Close()
Expect(!JobManager.FilesHaveSameContent(bomLeft, bomRight), "different same-size BOM bytes compared equal")
Expect(revisionUtf8 != JobManager.SubtitleFileRevision(bomRight), "BOM bytes were omitted from SHA-256 revision")

; The export resolves to the same foo.srt as the source. It must not bypass
; ownership just because it is not job.sourcePath.
FileAppend("user-owned", targetSubtitle, "UTF-8-RAW")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, exportMedia, sourceSubtitle, true) = "",
    "unowned colliding export target was accepted")
Expect(FileRead(targetSubtitle, "UTF-8") = "user-owned", "unowned target was overwritten")
FileDelete(targetSubtitle)

Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "new external sidecar was not synchronized")
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "new sidecar was not marked owned")

; A transient sharing violation is inconclusive. The public ownership probe may
; return false for this attempt, but its persisted commit flag must survive so a
; later retry can validate the same exact file object.
exclusiveHandle := JobManager.OpenSubtitleFileHandle(targetSubtitle, 0x80000000, 0)
Expect(exclusiveHandle, "could not create sharing-violation regression setup")
Expect(!IsObject(JobManager.SubtitleSidecarOwnershipRecord(job, targetSubtitle)),
    "sharing-violating target unexpectedly validated")
ownershipSlot := JobManager.SubtitleSidecarOwnershipSlot(job.id, targetSubtitle)
Expect(ownershipSlot, "sharing-violation setup lost ownership slot")
Expect(IniRead(JobManager.JobInfoPath(job.id), JobManager.SubtitleSidecarOwnershipSection(),
    "owned" ownershipSlot, "0") = "1", "sharing violation revoked persisted ownership")
DllCall("CloseHandle", "Ptr", exclusiveHandle)
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle),
    "ownership did not recover after sharing violation ended")

Rewrite(sourceSubtitle, "generated-owned-update")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, exportMedia, sourceSubtitle) = ""
    && FileRead(targetSubtitle, "UTF-8") = "generated-a", "automatic playback rewrote a previous export")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, exportMedia, sourceSubtitle, true) = targetSubtitle,
    "owned target was not updated through the colliding export path")
Expect(FileRead(targetSubtitle, "UTF-8") = "generated-owned-update", "owned target update was incomplete")
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "owned target update lost ownership")

; Once an owned target is mutated, any failed copy/flush/ownership commit must
; delete that exact held object instead of leaving a truncated orphan at the path.
Rewrite(sourceSubtitle, "generated-failed-update")
failedRevision := JobManager.SubtitleFileRevision(sourceSubtitle)
Expect(!FailingCopyJobManager.OverwriteOwnedSubtitleSidecar(job, sourceSubtitle, targetSubtitle, failedRevision),
    "fault-injected overwrite unexpectedly committed")
Expect(!FileExist(targetSubtitle), "failed overwrite left a partially mutated sidecar")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "failed overwrite retained ownership")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "sidecar was not recreated after failed overwrite cleanup")
Expect(FileRead(targetSubtitle, "UTF-8") = "generated-failed-update", "recreated sidecar content is stale")
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "recreated sidecar was not owned")

; A locked committed external sidecar must keep its raw ownership record, causing
; cleanup and every gated lifecycle operation to fail closed without deleting the
; job/canonical data. Once unlocked, the bounded retry can remove the exact object.
cleanupLock := JobManager.OpenSubtitleFileHandle(targetSubtitle, 0x80000000, 0)
Expect(cleanupLock, "could not lock owned sidecar for cleanup regression")
Expect(!JobManager.WaitForGeneratedExternalSubtitleSidecarCleanup(job, 0),
    "locked external cleanup incorrectly converged")
Expect(FileExist(targetSubtitle), "locked external sidecar disappeared")
Expect(FileExist(sourceSubtitle), "locked cleanup deleted canonical subtitle")
Expect(DirExist(jobDir), "locked cleanup deleted job directory")
ownershipSlot := JobManager.SubtitleSidecarOwnershipSlot(job.id, targetSubtitle)
Expect(IniRead(JobManager.JobInfoPath(job.id), JobManager.SubtitleSidecarOwnershipSection(),
    "owned" ownershipSlot, "0") = "1", "locked cleanup lost committed ownership")
DllCall("CloseHandle", "Ptr", cleanupLock)
Expect(JobManager.WaitForGeneratedExternalSubtitleSidecarCleanup(job, 1500),
    "unlocked external cleanup did not converge")
Expect(!FileExist(targetSubtitle), "unlocked cleanup left owned sidecar")
Expect(IniRead(JobManager.JobInfoPath(job.id), JobManager.SubtitleSidecarOwnershipSection(),
    "owned" ownershipSlot, "0") = "0", "unlocked cleanup retained ownership")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "sidecar was not recreated after locked cleanup")
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle),
    "sidecar recreated after locked cleanup was not owned")

ownedContent := FileRead(targetSubtitle, "UTF-8")
identityBeforeEdit := JobManager.WindowsFileIdentityChangeMarker(targetSubtitle)
Rewrite(targetSubtitle, "temporary-user-edit")
Sleep(20)
Rewrite(targetSubtitle, ownedContent)
identityAfterEdit := JobManager.WindowsFileIdentityChangeMarker(targetSubtitle)
Expect(StrSplit(identityBeforeEdit, ":")[2] = StrSplit(identityAfterEdit, ":")[2],
    "in-place edit unexpectedly replaced the file id")
Expect(identityBeforeEdit != identityAfterEdit, "change marker did not observe edit-away/back")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "edit-away/back retained ownership")
Rewrite(sourceSubtitle, "generated-b")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, exportMedia, sourceSubtitle, true) = "",
    "revoked target was overwritten through colliding export")
Expect(FileRead(targetSubtitle, "UTF-8") = ownedContent, "revoked target content changed")

FileDelete(targetSubtitle)
Rewrite(sourceSubtitle, "generated-c")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "sidecar recreation setup failed")
ownedContent := FileRead(targetSubtitle, "UTF-8")
identityBeforeDelete := JobManager.WindowsFileIdentityChangeMarker(targetSubtitle)
FileDelete(targetSubtitle)
FileAppend(ownedContent, targetSubtitle, "UTF-8-RAW")
identityAfterDelete := JobManager.WindowsFileIdentityChangeMarker(targetSubtitle)
Expect(identityBeforeDelete != identityAfterDelete, "delete/recreate kept the identity marker")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "delete/recreate retained ownership")
Rewrite(sourceSubtitle, "generated-d")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = "",
    "delete/recreated target was overwritten")
Expect(FileRead(targetSubtitle, "UTF-8") = ownedContent, "delete/recreated target content changed")

; A byte-equal external file is usable but remains user-owned and cleanup-safe.
Rewrite(sourceSubtitle, ownedContent)
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "byte-equal user target should remain usable")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "byte-equal user target was adopted")
Expect(JobManager.RemoveGeneratedExternalSubtitleSidecars(job, sourceSubtitle),
    "cleanup did not converge when only an unowned file remained")
Expect(FileExist(targetSubtitle), "cleanup deleted an unowned byte-equal file")

FileDelete(targetSubtitle)
Rewrite(sourceSubtitle, "generated-owned")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "owned cleanup setup failed")
Expect(JobManager.RemoveGeneratedExternalSubtitleSidecars(job, sourceSubtitle),
    "exact owned cleanup failed")
Expect(!FileExist(targetSubtitle), "owned target survived cleanup")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "cleanup retained ownership marker")

; Job deletion can run after the canonical SRT has already disappeared. Persisted
; V2 ownership must still enumerate and remove the exact external file object.
Rewrite(sourceSubtitle, "generated-orphan")
Expect(JobManager.SyncSubtitleSidecarForMedia(job, sourceMedia, sourceSubtitle, true) = targetSubtitle,
    "orphan cleanup setup failed")
Expect(JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "orphan sidecar was not owned")
FileDelete(sourceSubtitle)
Expect(JobManager.RemoveGeneratedExternalSubtitleSidecars(job),
    "owned orphan was not removed after canonical SRT deletion")
Expect(!FileExist(targetSubtitle), "owned orphan survived canonical SRT deletion")
Expect(!JobManager.IsSubtitleSidecarOwned(job, targetSubtitle), "orphan cleanup retained ownership marker")
ExitApp(0)
`;

    try {
      fs.writeFileSync(harnessPath, harness, "utf8");
      const result = spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        windowsHide: true,
        encoding: "utf8",
        timeout: 30_000,
      });
      assert.equal(
        result.status,
        0,
        `AHK sidecar regression failed:\n${result.stdout || ""}\n${result.stderr || ""}`,
      );
    } finally {
      fs.rmSync(tempDir, { recursive: true, force: true });
    }
  },
);
