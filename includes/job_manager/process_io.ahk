    static StopJobTranscription(job) {
        if !IsObject(job)
            return false

        stopped := false
        pids := Map()
        pid := this.JobTranscriptionPid(job.id)
        if pid
            pids[String(pid)] := pid
        if (this.transcriptionJobId = job.id && this.transcriptionPid)
            pids[String(this.transcriptionPid)] := this.transcriptionPid

        ; Full WMI scans freeze the AHK UI thread; only use them when this job looks active.
        if this.ShouldScanExistingTranscriptionPids(job, pids)
            for _, foundPid in this.FindExistingTranscriptionPids(job)
                pids[String(foundPid)] := foundPid

        for _, processPid in pids {
            if processPid && ProcessExist(processPid)
                stopped := this.StopProcessTree(processPid) || stopped
        }

        if (this.transcriptionJobId = job.id) {
            this.transcriptionPid := 0
            this.transcriptionJobId := ""
            if IsObject(this.transcriptionMonitorCallback)
                SetTimer(this.transcriptionMonitorCallback, 0)
        }
        this.SetJobTranscriptionPid(job.id, 0)
        return stopped
    }

    static ShouldScanExistingTranscriptionPids(job, knownPids := "") {
        if !IsObject(job)
            return false
        if (this.transcriptionJobId = job.id)
            return true
        if IsObject(knownPids) {
            for _, pid in knownPids {
                if pid && ProcessExist(pid)
                    return true
            }
        }
        status := job.HasOwnProp("status") ? job.status : ""
        return status = "transcribing" || status = "queued"
    }

    static StopJobMediaPreparation(job) {
        if !IsObject(job)
            return false

        stopped := false
        pids := Map()
        pid := this.JobMediaPreparationPid(job.id)
        if pid
            pids[String(pid)] := pid
        if (this.mediaPreparationJobId = job.id && this.mediaPreparationPid)
            pids[String(this.mediaPreparationPid)] := this.mediaPreparationPid

        if this.ShouldScanExistingMediaPreparationPids(job, pids)
            for _, foundPid in this.FindExistingMediaPreparationPids(job)
                pids[String(foundPid)] := foundPid

        for _, processPid in pids {
            if processPid && ProcessExist(processPid)
                stopped := this.StopProcessTree(processPid) || stopped
        }

        if (this.mediaPreparationJobId = job.id) {
            this.mediaPreparationPid := 0
            this.mediaPreparationJobId := ""
            if IsObject(this.mediaPreparationMonitorCallback)
                SetTimer(this.mediaPreparationMonitorCallback, 0)
        }
        this.SetJobMediaPreparationPid(job.id, 0)
        return stopped
    }

    static ShouldScanExistingMediaPreparationPids(job, knownPids := "") {
        if !IsObject(job)
            return false
        if (this.mediaPreparationJobId = job.id)
            return true
        if IsObject(knownPids) {
            for _, pid in knownPids {
                if pid && ProcessExist(pid)
                    return true
            }
        }
        status := job.HasOwnProp("status") ? job.status : ""
        return status = "preparing" || status = "queued"
    }


    static DeleteJobDirectory(jobDir) {
        if !DirExist(jobDir)
            return true

        lastMessage := ""
        loop 4 {
            try {
                this.ClearDirectoryReadOnly(jobDir)
                DirDelete(jobDir, true)
                if !DirExist(jobDir)
                    return true
            } catch as err {
                lastMessage := err.Message
            }
            Sleep(Min(200, 40 * A_Index))
        }

        SplitPath(jobDir, , &parentDir, , &dirName)
        if (parentDir = "" || dirName = "")
            throw Error(lastMessage != "" ? lastMessage : "Не удалось удалить папку файла.")

        stagingDir := parentDir "\" dirName ".deleting-" A_TickCount
        try {
            DirMove(jobDir, stagingDir, "R")
            try {
                this.ClearDirectoryReadOnly(stagingDir)
                DirDelete(stagingDir, true)
            } catch {
            }
            if !DirExist(jobDir)
                return true
        } catch as err {
            lastMessage := err.Message
        }

        throw Error((lastMessage != "" ? lastMessage : "Не удалось удалить папку файла.")
            . " Закройте файл в VLC или Проводнике и повторите.")
    }

    static ClearDirectoryReadOnly(path) {
        try FileSetAttrib("-R", path)
        try FileSetAttrib("-R", path "\*.*", "R")
    }

    static CleanupJobProgressFiles(job, preserveTranscript := false) {
        if !IsObject(job)
            return

        names := preserveTranscript
            ? ["progress.json", "cancel.flag", "transcript.sona.done", "transcribe.sona.ps1", "duration.ffmpeg.log",
                "duration.ffmpeg.out"]
                : ["progress.json", "cancel.flag", "transcript.sona.txt", "transcript.sona.log", "transcript.sona.done",
                    "transcript.sona.txt.checkpoint", "transcript.sona.txt.checkpoint.tmp",
                    "transcribe.sona.ps1", "duration.ffmpeg.log", "duration.ffmpeg.out"]
        for name in names {
            try FileDelete(job.dir "\" name)
        }
        try DirDelete(job.dir "\chunks", true)
    }

    static StopProcessTree(pid) {
        if !pid
            return false

        try {
            wmi := ComObjGet("winmgmts:\\.\root\cimv2")
            for process in wmi.ExecQuery("SELECT ProcessId FROM Win32_Process WHERE ParentProcessId=" pid)
                this.StopProcessTree(process.ProcessId)
        }

        if !ProcessExist(pid)
            return false

        try {
            ProcessClose(pid)
            ProcessWaitClose(pid, 2)
            return true
        }
        return false
    }

    static ProbeMediaDuration(job, ffmpegPath) {
        if !IsObject(job) || ffmpegPath = "" || !FileExist(ffmpegPath) || job.mediaPath = "" || !FileExist(job.mediaPath
        )
            return 0

        stdoutPath := job.dir "\duration.ffmpeg.out"
        stderrPath := job.dir "\duration.ffmpeg.log"
        try FileDelete(stdoutPath)
        try FileDelete(stderrPath)

        command := this.QuoteArg(ffmpegPath) " -hide_banner -i " this.QuoteArg(job.mediaPath)
        try HiddenProcess.RunWithOutputWait(command, job.dir, stdoutPath, stderrPath)
        catch
            return 0

        text := ""
        try text .= FileRead(stderrPath, "UTF-8")
        try text .= "`n" FileRead(stdoutPath, "UTF-8")
        if RegExMatch(text, "Duration:\s*(\d{2}):(\d{2}):(\d{2}(?:\.\d+)?)", &match) {
            try return Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Number(match[3])
        }

        return 0
    }

    static UpdateTranscriptionProgress(job) {
        if !IsObject(job)
            return false

        progress := this.ReadProgress(job)
        if !this.ShouldInferTranscriptionProgressFromTranscript(progress)
            return true

        inferred := this.InferredTranscriptionProgress(job)
        if !IsObject(inferred)
            return true
        if (inferred.percent <= progress.percent)
            return true

        return this.WriteProgress(job, inferred.status, inferred.percent, inferred.message, inferred.phase)
    }

    static InferredTranscriptionProgress(job) {
        if !IsObject(job)
            return ""

        duration := this.JobMediaDuration(job.id)
        if (duration <= 0)
            return ""

        lastSecond := this.TranscriptionResumeSecond(job)
        if (lastSecond <= 0)
            return ""

        percent := Floor((lastSecond * 100) / duration)
        percent := Max(1, Min(99, percent))
        message := percent >= 95 ? "Завершаю последний фрагмент." : "Распознаю запись кусками…"
        return {
            status: "transcribing",
            phase: "transcription",
            percent: percent,
            message: message
        }
    }

    static ShouldInferTranscriptionProgressFromTranscript(progress) {
        if !IsObject(progress)
            return true
        if (progress.phase = "polish_text")
            return false
        if (progress.status != "" && progress.status != "transcribing")
            return false
        ; Allow catch-up from transcript.sona.txt when the worker stalls or lags.
        return progress.phase = "" || progress.phase = "transcription"
    }

    static TranscriptionResumeSecond(job) {
        rawPath := this.SonaRawPath(job)
        checkpointPath := rawPath ".checkpoint"
        if !FileExist(checkpointPath)
            return this.LastSonaEndSecond(rawPath)
        try {
            checkpoint := FileRead(checkpointPath, "UTF-8 m128")
            if RegExMatch(checkpoint, "^([0-9]{1,9}(?:\.[0-9]{1,6})?)\|([0-9]{1,15})\z", &value)
                && FileGetSize(rawPath) >= Integer(value[2])
                return Float(value[1])
        }
        return 0
    }

    static LastSonaEndSecond(path) {
        if !FileExist(path)
            return 0

        try raw := FileRead(path, "UTF-8")
        catch
            return 0

        lastSecond := 0
        for line in StrSplit(raw, "`n", "`r") {
            if RegExMatch(line, "^\[\d\d:\d\d:\d\d\.\d{3} --> (\d\d):(\d\d):(\d\d\.\d{3})\]", &match) {
                try lastSecond := Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Number(match[3])
            }
        }
        return lastSecond
    }

    static WriteProgress(job, status, percent, message, phase := "transcription") {
        if !IsObject(job)
            return false

        json := "{"
            . '"status":"' this.JsonEscape(status) '",'
            . '"phase":"' this.JsonEscape(phase) '",'
            . '"percent":' percent ","
            . '"message":"' this.JsonEscape(message) '",'
            . '"updatedAt":"' this.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '"'
            . "}"
        return this.WriteTextAtomic(job.dir "\progress.json", json)
    }

    static SonaRawPath(job) {
        return job.dir "\transcript.sona.txt"
    }

    static SonaLogPath(job) {
        return job.dir "\transcript.sona.log"
    }

    static SonaDonePath(job) {
        return job.dir "\transcript.sona.done"
    }

    static SonaScriptPath(job) {
        return job.dir "\transcribe.sona.ps1"
    }

    static MediaPrepareScriptPath(job) {
        return job.dir "\media-prepare.ps1"
    }

    static MediaPrepareDonePath(job) {
        return IsObject(job) ? job.dir "\media-prepare.done" : ""
    }






