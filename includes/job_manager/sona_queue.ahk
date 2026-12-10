    static ShouldSkipSonaText(text) {
        if this.IsKnownSubtitleBoilerplate(text)
            return true

        normalized := StrLower(text)
        normalized := RegExReplace(normalized, "[^а-яёa-z0-9]+", "")
        return normalized = "продолжениеследует"
    }

    static IsKnownSubtitleBoilerplate(text) {
        key := this.SubtitleRepeatKey(text)
        if (key = "")
            return false

        return key = "продолжениеследует"
            || InStr(key, "субтитрысделал")
            || InStr(key, "субтитрысделала")
            || InStr(key, "субтитрысоздал")
            || InStr(key, "субтитрысоздала")
            || InStr(key, "авторсубтитров")
            || InStr(key, "subtitleby")
            || InStr(key, "subtitlesby")
            || InStr(key, "dimatorzok")
    }

    static SubtitleRepeatKey(text) {
        text := StrLower(text)
        text := StrReplace(text, "ё", "е")
        text := this.RemoveSonaMarkers(text)
        return RegExReplace(text, "[^а-яa-z0-9]+", "")
    }

    static SrtTime(value) {
        return StrReplace(value, ".", ",")
    }

    static FormatSrtSeconds(seconds) {
        if (seconds < 0)
            seconds := 0

        hours := Floor(seconds / 3600)
        remaining := seconds - (hours * 3600)
        minutes := Floor(remaining / 60)
        remaining -= minutes * 60
        wholeSeconds := Floor(remaining)
        milliseconds := Round((remaining - wholeSeconds) * 1000)

        if (milliseconds >= 1000) {
            milliseconds := 0
            wholeSeconds += 1
        }
        if (wholeSeconds >= 60) {
            wholeSeconds := 0
            minutes += 1
        }
        if (minutes >= 60) {
            minutes := 0
            hours += 1
        }

        return Format("{:02}:{:02}:{:02},{:03}", hours, minutes, wholeSeconds, milliseconds)
    }

    static TranscriptionLanguage() {
        value := Trim(EnvGet("TYPEMATE_SONA_LANGUAGE"))
        if (value = "")
            value := Trim(IniRead(this.SettingsPath(), this.settingsSection, "transcriptionLanguage", this.defaultTranscriptionLanguage
            ))

        value := StrLower(value)
        switch value {
            case "auto", "detect", "detect-language":
                return ""
        }

        if !RegExMatch(value, "^[a-z]{2,3}$")
            return this.defaultTranscriptionLanguage

        return value
    }

    static SonaGpuDevice() {
        value := Trim(EnvGet("TYPEMATE_SONA_GPU_DEVICE"))
        if (value = "")
            value := Trim(IniRead(this.SettingsPath(), this.settingsSection, "sonaGpuDevice", this.defaultSonaGpuDevice
            ))

        if (value = "")
            return ""

        return RegExMatch(value, "^\d+$") ? value : this.defaultSonaGpuDevice
    }

    static TranscriptionFailureMessage(job, fallbackMessage := "") {
        message := fallbackMessage != "" ? fallbackMessage :
            "Распознавание завершилось, но текст для подсказок не появился. Подробности в transcript.sona.log."
        if !IsObject(job)
            return message

        logPath := this.SonaLogPath(job)
        if !FileExist(logPath)
            return message

        try logText := FileRead(logPath, "UTF-8")
        catch
            return message

        lastError := ""
        for line in StrSplit(logText, "`n", "`r") {
            if RegExMatch(line, "ERROR:\s*(.*)$", &match)
                lastError := Trim(match[1])
        }
        if (lastError != "")
            return "Распознавание остановилось: " lastError ". Откройте лог распознавания или запустите файл заново."

        if RegExMatch(logText, "auto-detected language:\s*([a-z]{2,3})", &match) {
            language := this.TranscriptionLanguage()
            languageText := language != "" ? "язык " language : "автоопределение языка"
            return "Sona завершилась без текста после автоопределения языка " match[1] ". Новые запуски используют " languageText ". Нажмите «Запустить заново»."
        }

        return message
    }

    static ScheduleTranscriptionRetry(delayMs := 15000) {
        if !IsObject(this.retryCallback)
            this.retryCallback := (*) => JobManager.RetryActiveTranscription()
        SetTimer(this.retryCallback, -delayMs)
    }

    static RetryActiveTranscription(*) {
        if this.transcriptionPid && ProcessExist(this.transcriptionPid) {
            this.ScheduleTranscriptionRetry(3000)
            return
        }

        job := this.NextTranscriptionJob()
        if !IsObject(job) {
            SetTimer(this.retryCallback, 0)
            return
        }

        if (this.SubtitlePathForJob(job) != "") {
            this.SetJobStatus(job.id, "ready", "")
            this.ScheduleTranscriptionRetry(750)
            TypeMateDashboardPostJobSummary()
            return
        }

        if (job.status = "transcribing" && !this.IsJobRunning(job.id)) {
            resumeSecond := this.TranscriptionResumeSecond(job)
            this.SetJobResumePartial(job.id, resumeSecond > 0)
            this.SetJobStatus(job.id, "queued", resumeSecond > 0
                ? "Продолжаю распознавание с сохранённого фрагмента."
                : "Предыдущий запуск распознавания прервался. Запускаю файл заново.")
        } else if (job.status = "transcribing") {
            SetTimer(this.retryCallback, 0)
            return
        }

        if !this.ShouldAutoStartJob(job) {
            SetTimer(this.retryCallback, 0)
            return
        }

        this.StartTranscription(job.id)
    }

    static StartNextTranscriptionIfNeeded(*) {
        if this.transcriptionPid && ProcessExist(this.transcriptionPid)
            return false

        job := this.NextTranscriptionJob()
        if !IsObject(job)
            return false

        return this.StartTranscription(job.id)
    }

    static NextTranscriptionJob() {
        checked := Map()
        for jobId in this.OrderedPipelineJobIds() {
            checked[jobId] := true
            job := this.JobById(jobId)
            if !IsObject(job)
                continue
            if this.SubtitlePathForJob(job) != ""
                continue
            if this.ShouldAutoStartJob(job)
                return job
        }

        for job in this.Jobs() {
            if checked.Has(job.id)
                continue
            if this.SubtitlePathForJob(job) != ""
                continue
            if this.ShouldAutoStartJob(job)
                return job
        }
        return ""
    }

    static RunningJob() {
        if (this.transcriptionJobId != "") {
            job := this.JobById(this.transcriptionJobId)
            if IsObject(job) && this.IsJobRunning(job.id)
                return job
        }

        for job in this.Jobs() {
            if this.IsJobRunning(job.id)
                return job
        }
        return ""
    }


    static ShouldAutoStart(status) {
        switch status {
            case "", "ready", "waiting_subtitle", "queued", "installing_vibe", "downloading_model":
                return true
            default:
                return false
        }
    }

    static ShouldAutoStartJob(job) {
        if !IsObject(job)
            return false

        if this.ShouldAutoStart(job.status)
            return true

        if (job.status = "transcribing" && !this.IsJobRunning(job.id))
            return true

        if (job.status = "failed" && this.IsTransientTranscriptionFailure(job))
            return true

        return false
    }
















    static ReadSubtitleRecords(job) {
        records := []
        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return records

        try content := FileRead(subtitlePath, "UTF-8")
        catch
            return records

        normalized := StrReplace(content, "`r`n", "`n")
        normalized := StrReplace(normalized, "`r", "`n")
        block := []
        for line in StrSplit(normalized, "`n") {
            if (Trim(line) = "") {
                this.PushSubtitleRecordFromBlock(records, block)
                block := []
                continue
            }
            block.Push(line)
        }
        this.PushSubtitleRecordFromBlock(records, block)
        return records
    }

    static PushSubtitleRecordFromBlock(records, block) {
        if !IsObject(block) || block.Length = 0
            return

        timeLine := ""
        textLines := []
        for line in block {
            trimmed := Trim(line)
            if InStr(trimmed, " --> ") {
                timeLine := trimmed
                continue
            }
            if (timeLine = "" || RegExMatch(trimmed, "^\d+$"))
                continue
            if (trimmed != "")
                textLines.Push(trimmed)
        }

        if (timeLine = "" || textLines.Length = 0)
            return

        text := this.CleanupTranscriptText(this.JoinText(textLines, " "))
        record := {
            timeLine: timeLine,
            start: 0,
            end: 0,
            text: text
        }
        record.start := this.SubtitleRecordStartSecond(record)
        record.end := this.SubtitleRecordEndSecond(record)
        if (record.end > record.start && record.text != "")
            records.Push(record)
    }

    static SubtitleTextNearTime(records, startSecond, endSecond) {
        bestText := ""
        bestOverlap := 0
        for record in records {
            overlap := Min(endSecond, record.end) - Max(startSecond, record.start)
            if (overlap > bestOverlap) {
                bestOverlap := overlap
                bestText := record.text
            }
        }

        if (bestText = "") {
            center := startSecond + ((endSecond - startSecond) / 2)
            bestDistance := 999999
            for record in records {
                recordCenter := record.start + ((record.end - record.start) / 2)
                distance := Abs(recordCenter - center)
                if (distance < bestDistance && distance <= 3) {
                    bestDistance := distance
                    bestText := record.text
                }
            }
        }

        if (StrLen(bestText) > 170)
            bestText := SubStr(bestText, 1, 167) "..."
        return bestText
    }

    static FormatMediaClock(seconds) {
        if (seconds < 0)
            seconds := 0

        hours := Floor(seconds / 3600)
        remaining := seconds - (hours * 3600)
        minutes := Floor(remaining / 60)
        wholeSeconds := Floor(remaining - (minutes * 60))
        if (hours > 0)
            return Format("{:02}:{:02}:{:02}", hours, minutes, wholeSeconds)
        return Format("{:02}:{:02}", minutes, wholeSeconds)
    }

    static FormatShortDuration(seconds) {
        seconds := Max(0, Round(seconds))
        minutes := Floor(seconds / 60)
        seconds -= minutes * 60
        if (minutes > 0)
            return minutes "м " seconds "с"
        return seconds "с"
    }





    static SetJobStatus(jobId, status, message := "") {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        infoPath := this.JobInfoPath(jobId)
        IniWrite(status, infoPath, "Job", "status")
        IniWrite(message, infoPath, "Job", "message")
        IniWrite(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), infoPath, "Job", "statusUpdatedAt")
        if (status = "transcribing" && IniRead(infoPath, "Job", "transcriptionStartedAt", "") = "")
            IniWrite(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), infoPath, "Job", "transcriptionStartedAt")
        if (jobId = this.activeJobId)
            this.PublishState()
        return true
    }

    static SetJobTranscriptPolished(jobId, source := "manual") {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        infoPath := this.JobInfoPath(jobId)
        IniWrite(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), infoPath, "Job", "transcriptPolishedAt")
        IniWrite(source, infoPath, "Job", "transcriptPolishSource")
        return true
    }

    static ClearJobTranscriptPolish(jobId) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        infoPath := this.JobInfoPath(jobId)
        IniWrite("", infoPath, "Job", "transcriptPolishedAt")
        IniWrite("", infoPath, "Job", "transcriptPolishSource")
        try FileDelete(this.JobDir(jobId) "\sage-check.done")
        try FileDelete(this.JobDir(jobId) "\polish.lock")
        return true
    }

