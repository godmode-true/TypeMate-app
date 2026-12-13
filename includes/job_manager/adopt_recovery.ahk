    static AdoptAnyExistingTranscription() {
        for job in this.Jobs() {
            if (job.status != "transcribing")
                continue
            if this.AdoptExistingTranscription(job)
                return true
        }
        return false
    }

    static AdoptAnyExistingMediaPreparation() {
        for job in this.Jobs() {
            if (job.status != "transcribing" && job.status != "preparing" && !this.JobMediaPreparationPid(job.id))
                continue
            if this.AdoptExistingMediaPreparation(job)
                return true
        }
        return false
    }


    static RecoverInterruptedTranscriptions() {
        recovered := false

        for job in this.Jobs() {
            if !IsObject(job)
                continue

            subtitlePath := this.SubtitlePathForJob(job)
            if (subtitlePath != "") {
                if (job.status != "ready")
                    this.SetJobStatus(job.id, "ready", "")
                if !this.IsJobAutocompleteReady(job)
                    this.RunPostTranscriptionPipeline(job)
                continue
            }

            if (job.status = "transcribing") {
                if this.IsJobRunning(job.id)
                    continue

                this.SetJobTranscriptionPid(job.id, 0)
                if FileExist(this.SonaDonePath(job)) && this.ImportSonaOutput(job) {
                    this.SetJobStatus(job.id, "ready", "")
                    this.RunPostTranscriptionPipeline(job)
                    this.NotifyCompletedTranscription(job)
                    recovered := true
                    continue
                }

                resumeSecond := this.TranscriptionResumeSecond(job)
                this.SetJobResumePartial(job.id, resumeSecond > 0)
                this.SetJobStatus(job.id, "queued", resumeSecond > 0
                    ? "TypeMate продолжит распознавание с сохранённого фрагмента."
                    : "Процесс распознавания прервался. Запускаю файл заново.")
                recovered := true
                continue
            }

            if (job.status = "waiting_speaker_map") {
                this.SetJobStatus(job.id, "queued", "Разметка голосов отключена. Запускаю расшифровку.")
                recovered := true
                continue
            }

            if (job.status = "failed" && this.IsTransientTranscriptionFailure(job)) {
                this.SetJobTranscriptionPid(job.id, 0)
                this.SetJobResumePartial(job.id, this.TranscriptionResumeSecond(job) > 0)
                this.SetJobStatus(job.id, "queued",
                    "Предыдущий сбой был связан с временной блокировкой progress.json. Возобновляю работу.")
                recovered := true
            }
        }

        if recovered
            this.ScheduleTranscriptionRetry(750)

        return recovered
    }

    static AdoptExistingTranscription(job) {
        if !IsObject(job)
            return false

        pids := this.FindExistingTranscriptionPids(job)
        foundPid := pids.Length ? pids[1] : 0
        if foundPid {
            this.transcriptionPid := foundPid
            this.transcriptionJobId := job.id
            this.SetJobTranscriptionPid(job.id, foundPid)
            this.StartTranscriptionMonitor()
            return true
        }

        return false
    }

    static AdoptExistingMediaPreparation(job) {
        if !IsObject(job)
            return false

        pids := this.FindExistingMediaPreparationPids(job)
        foundPid := pids.Length ? pids[1] : 0
        if foundPid {
            this.mediaPreparationPid := foundPid
            this.mediaPreparationJobId := job.id
            this.SetJobMediaPreparationPid(job.id, foundPid)
            this.StartMediaPreparationMonitor()
            return true
        }

        return false
    }

    static IsTransientTranscriptionFailure(job) {
        if !IsObject(job)
            return false

        text := job.message
        logPath := this.SonaLogPath(job)
        if FileExist(logPath) {
            try text .= "`n" FileRead(logPath, "UTF-8")
        }

        text := StrLower(text)
        if !InStr(text, "progress.json")
            return false

        return InStr(text, "используется другим процессом")
        || InStr(text, "не может получить доступ")
        || InStr(text, "used by another process")
        || InStr(text, "cannot access")
        || InStr(text, "being used by another process")
    }

    static ShouldResumePartialTranscription(job) {
        if !IsObject(job)
            return false

        infoPath := this.JobInfoPath(job.id)
        ; A checkpoint from the retired beta cannot be resumed as a Whisper transcript.
        if (IniRead(infoPath, "Job", "transcriptionEngine", "") = "gigaam-v4-ctc-beta")
            return false
        resume := IniRead(infoPath, "Job", "resumePartialTranscription", "0")
        return resume = "1" && this.TranscriptionResumeSecond(job) > 0
    }

    static JobTranscriptionPid(jobId) {
        if !this.IsValidJobId(jobId)
            return 0

        value := IniRead(this.JobInfoPath(jobId), "Job", "transcriptionPid", "0")
        try return Integer(value)
        return 0
    }

    static JobMediaPreparationPid(jobId) {
        if !this.IsValidJobId(jobId)
            return 0

        value := IniRead(this.JobInfoPath(jobId), "Job", "mediaPreparationPid", "0")
        try return Integer(value)
        return 0
    }

    static IsJobRunning(jobId) {
        if !this.IsValidJobId(jobId)
            return false

        if this.IsMediaPreparationRunning(jobId)
            return true

        if (this.transcriptionJobId = jobId && this.transcriptionPid && ProcessExist(this.transcriptionPid))
            return true

        pid := this.JobTranscriptionPid(jobId)
        if !pid || !ProcessExist(pid)
            return false
        for worker in this.FindExistingTranscriptionPids({ dir: this.JobDir(jobId) })
            if (pid = worker)
                return true
        return false
    }

    static IsMediaPreparationRunning(jobId) {
        if !this.IsValidJobId(jobId)
            return false

        if (this.mediaPreparationJobId = jobId && this.mediaPreparationPid && ProcessExist(this.mediaPreparationPid))
            return true

        pid := this.JobMediaPreparationPid(jobId)
        if !pid || !ProcessExist(pid)
            return false
        for worker in this.FindExistingMediaPreparationPids({ dir: this.JobDir(jobId) })
            if (pid = worker)
                return true
        return false
    }



    static SetJobTranscriptionPid(jobId, pid) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        IniWrite(pid, this.JobInfoPath(jobId), "Job", "transcriptionPid")
        return true
    }

    static SetJobMediaPreparationPid(jobId, pid) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        IniWrite(pid, this.JobInfoPath(jobId), "Job", "mediaPreparationPid")
        return true
    }



    static SetJobResumePartial(jobId, enabled) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        IniWrite(enabled ? "1" : "0", this.JobInfoPath(jobId), "Job", "resumePartialTranscription")
        return true
    }

