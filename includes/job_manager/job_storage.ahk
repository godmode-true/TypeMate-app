    static JobMediaDuration(jobId) {
        if !this.IsValidJobId(jobId)
            return 0

        value := IniRead(this.JobInfoPath(jobId), "Job", "mediaDurationSeconds", "0")
        try return Number(value)
        return 0
    }

    static JobPosterPath(job) {
        if !IsObject(job) || job.dir = ""
            return ""
        return RTrim(job.dir, "\/") "\poster.jpg"
    }

    static JobPosterVersion() {
        return "16x9"
    }

    static JobMediaKind(job) {
        if !IsObject(job)
            return "audio"
        return this.IsVideoPath(job.mediaPath) ? "video" : "audio"
    }

    static EnsureJobPoster(job) {
        if !IsObject(job)
            return ""

        posterPath := this.JobPosterPath(job)
        if (posterPath = "")
            return ""

        infoPath := this.IsValidJobId(job.id) ? this.JobInfoPath(job.id) : ""
        posterVersion := infoPath != "" ? IniRead(infoPath, "Job", "posterVersion", "") : ""
        if (posterVersion != this.JobPosterVersion()) {
            try {
                if FileExist(posterPath)
                    FileDelete(posterPath)
            }
        } else {
            try {
                if FileExist(posterPath) && FileGetSize(posterPath) > 800
                    return posterPath
            }
        }

        if !this.IsVideoPath(job.mediaPath)
            return ""

        skipPath := RTrim(job.dir, "\/") "\poster.skip"
        sourcePath := job.mediaPath
        preparedPath := this.PreparedPlaybackPath(job)
        if (preparedPath != "" && this.IsVideoPath(preparedPath) && FileExist(preparedPath))
            sourcePath := preparedPath

        signature := this.FileSignatureForPath(sourcePath)
        if !IsObject(signature)
            return ""
        retryKey := this.JobPosterVersion() "|" sourcePath "|" signature.size "|" signature.modified
        if FileExist(skipPath) {
            try {
                if (FileRead(skipPath, "UTF-8") = retryKey && DateDiff(A_Now, FileGetTime(skipPath), "Seconds") < 600)
                    return ""
            }
        }
        ffmpegPath := MediaActions.FindFfmpeg()
        if (ffmpegPath = "")
            return ""
        if MediaActions.ExtractVideoPoster(sourcePath, posterPath, 320, 180, 0, ffmpegPath) {
            try {
                if FileExist(skipPath)
                    FileDelete(skipPath)
            }
            if (infoPath != "")
                IniWrite(this.JobPosterVersion(), infoPath, "Job", "posterVersion")
            return posterPath
        }

        try AppUtil.WriteTextAtomic(skipPath, retryKey, "UTF-8-RAW")
        return ""
    }

    static JobPreviewUrl(job) {
        posterPath := this.EnsureJobPoster(job)
        if (posterPath = "")
            return ""
        return Dashboard.FileUrl(posterPath)
    }

    static SetJobMediaDuration(jobId, seconds) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId)) || seconds <= 0
            return false

        IniWrite(Round(seconds, 3), this.JobInfoPath(jobId), "Job", "mediaDurationSeconds")
        return true
    }

    static SetJobEngine(jobId, engine) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        IniWrite(engine, this.JobInfoPath(jobId), "Job", "transcriptionEngine")
        return true
    }

    static IsWorkerCommand(commandLine, scriptPath) {
        ; Both job workers are launched with -File as the final argument.
        return RegExMatch(commandLine, 'i)\s-File\s+"([^"]+)"\s*$', &match) && match[1] = scriptPath
    }

    static FindExistingWorkerPids(scriptPath) {
        pids := []
        if !FileExist(scriptPath)
            return pids
        wmi := ComObjGet("winmgmts:\\.\root\cimv2")
        query := "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'"
        for process in wmi.ExecQuery(query) {
            ; Windows can omit the command line of another user's process.
            commandLine := process.CommandLine
            if (Type(commandLine) = "String" && this.IsWorkerCommand(commandLine, scriptPath))
                pids.Push(process.ProcessId)
        }
        return pids
    }

    static FindExistingTranscriptionPids(job) {
        return this.FindExistingWorkerPids(this.SonaScriptPath(job))
    }

    static FindExistingMediaPreparationPids(job) {
        return this.FindExistingWorkerPids(this.MediaPrepareScriptPath(job))
    }

    static JobById(jobId) {
        if !this.IsValidJobId(jobId)
            return ""

        jobDir := this.JobDir(jobId)
        if !DirExist(jobDir)
            return ""

        return this.ReadJob(jobId, jobDir)
    }

    static ReadJob(jobId, jobDir) {
        infoPath := this.JobInfoPath(jobId)
        name := IniRead(infoPath, "Job", "name", jobId)
        sourcePath := IniRead(infoPath, "Job", "sourcePath", "")
        mediaPath := IniRead(infoPath, "Job", "mediaPath", "")
        mediaBaseName := IniRead(infoPath, "Job", "mediaBaseName", name)
        createdAt := IniRead(infoPath, "Job", "createdAt", "")
        status := IniRead(infoPath, "Job", "status", "")
        message := IniRead(infoPath, "Job", "message", "")
        statusUpdatedAt := IniRead(infoPath, "Job", "statusUpdatedAt", "")
        transcriptionStartedAt := IniRead(infoPath, "Job", "transcriptionStartedAt", "")
        transcriptPolishedAt := IniRead(infoPath, "Job", "transcriptPolishedAt", "")
        transcriptPolishSource := IniRead(infoPath, "Job", "transcriptPolishSource", "")
        topic := IniRead(infoPath, "Job", "topic", "")
        setupSkipped := IniRead(infoPath, "Job", "setupSkipped", "0") = "1"
        enhanceAudioEnabled := IniRead(infoPath, "Job", "enhanceAudioEnabled", "") != "0"
        transcriptionPrompt := IniRead(infoPath, "Job", "transcriptionPrompt", "")
        vlcLastPlaybackSecond := this.StoredInteger(infoPath, "vlcLastPlaybackSecond", -1)
        vlcLastPlaybackPath := IniRead(infoPath, "Job", "vlcLastPlaybackPath", "")
        desktopPreparedPlaybackPath := IniRead(infoPath, "Job", "desktopPreparedPlaybackPath", "")
        desktopEnhancedPath := IniRead(infoPath, "Job", "desktopEnhancedPath", "")

        return {
            id: jobId,
            dir: jobDir,
            name: name,
            sourcePath: sourcePath,
            mediaPath: mediaPath,
            mediaBaseName: mediaBaseName,
            topic: topic,
            setupSkipped: setupSkipped,
            enhanceAudioEnabled: enhanceAudioEnabled,
            transcriptionPrompt: transcriptionPrompt,
            vlcLastPlaybackSecond: vlcLastPlaybackSecond,
            vlcLastPlaybackPath: vlcLastPlaybackPath,
            desktopPreparedPlaybackPath: desktopPreparedPlaybackPath,
            desktopEnhancedPath: desktopEnhancedPath,
            createdAt: createdAt,
            status: status,
            message: message,
            statusUpdatedAt: statusUpdatedAt,
            transcriptionStartedAt: transcriptionStartedAt,
            transcriptPolishedAt: transcriptPolishedAt,
            transcriptPolishSource: transcriptPolishSource
        }
    }

    static StoredInteger(infoPath, key, defaultValue := 0) {
        value := IniRead(infoPath, "Job", key, defaultValue)
        try return Integer(value)
        return defaultValue
    }

    static SubtitlePathForJob(job) {
        if !IsObject(job)
            return ""

        candidates := []
        if (job.mediaBaseName != "")
            candidates.Push(job.dir "\" job.mediaBaseName ".srt")
        if (job.name != "")
            candidates.Push(job.dir "\" job.name ".srt")

        seen := Map()
        for candidate in candidates {
            key := StrLower(candidate)
            if seen.Has(key)
                continue
            seen[key] := true
            if FileExist(candidate) && this.IsUsableSubtitle(candidate)
                return candidate
        }

        playbackCopy := this.EnhancedOutputBaseName(job) "_enhanced.srt"
        loop files job.dir "\*.srt", "F" {
            if (A_LoopFileName = "polish.work.srt" || A_LoopFileName = playbackCopy || seen.Has(StrLower(A_LoopFileFullPath)))
                continue
            if this.IsUsableSubtitle(A_LoopFileFullPath)
                return A_LoopFileFullPath
        }

        return ""
    }

    static IsUsableSubtitle(path) {
        if !FileExist(path)
            return false

        try text := FileRead(path, "UTF-8")
        catch
            return false

        total := 0
        skipped := 0
        inCue := false
        for line in StrSplit(text, "`n", "`r") {
            line := Trim(line)
            if (line = "") {
                inCue := false
                continue
            }
            if InStr(line, "-->") {
                inCue := RegExMatch(line, "\d{2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->\s*\d{2}:\d{2}:\d{2}[,.]\d{1,3}")
                continue
            }
            if !inCue || this.IsSubtitleGapPlaceholderText(line)
                continue

            total += 1
            if this.ShouldSkipSonaText(line)
                skipped += 1
        }

        if (total = 0)
            return false

        return skipped < total && ((skipped * 100) / total) < 80
    }

    static StatusLabel(status) {
        switch status {
            case "ready":
                return "Текст готов"
            case "transcribing":
                return "Распознает"
            case "installing_vibe":
                return "Подготовка"
            case "downloading_model":
                return "Модель"
            case "queued":
                return "В очереди"
            case "failed":
                return "Ошибка"
            case "cancelled":
                return "Остановлено"
            default:
                return "Ожидает"
        }
    }

    static ProgressStateLabel(status, progress := "") {
        if (status = "transcribing" && IsObject(progress) && progress.HasOwnProp("phase")) {
            label := this.ProgressPhaseLabel(progress.phase, status)
            if (label != "")
                return label
        }

        return this.StatusLabel(status)
    }

    static ProgressPhaseLabel(phase, status := "") {
        switch phase {
            case "prepare_video":
                return "Подготовка видео"
            case "enhance_extract":
                return "Подготовка звука"
            case "enhance_deepfilter":
                return "Очистка звука нейросетью"
            case "enhance_normalize":
                return "Программная очистка звука"
            case "enhance_audio":
                return "Очистка звука"
            case "enhance_playback":
                return "Обновление видео"
            case "transcription":
                return "Расшифровка"
            case "polish_text":
                return "ИИ-проверка"
            case "polish_paused":
                return "ИИ-проверка на паузе"
        }

        switch status {
            case "installing_vibe":
                return "Подготовка распознавания"
            case "downloading_model":
                return "Загрузка модели"
            case "queued":
                return "Ждет запуска"
            case "transcribing":
                return "Расшифровка"
            case "failed":
                return "Ошибка"
            case "cancelled":
                return "Остановлено"
        }

        return ""
    }

    static FormatProgressLabel(label, percent := -1, fallbackText := "") {
        if (label = "")
            label := fallbackText != "" ? fallbackText : "Прогресс"

        if (percent >= 0)
            return label ": " percent "%"

        return fallbackText != "" ? label ": " fallbackText : label
    }

    static StatusDescription(status, message, hasSubtitle, transcriptPolished := false) {
        if hasSubtitle {
            if transcriptPolished
                return "Текст улучшен ИИ-проверкой и используется для подсказок."
            return "Текст распознан — подсказки и VLC уже можно использовать. ИИ-проверку можно запустить кнопкой."
        }
        if (message != "")
            return message

        switch status {
            case "transcribing":
                return "TypeMate распознает запись в фоне. Когда текст будет готов, подсказки подключатся сами."
            case "installing_vibe":
                return "TypeMate подготавливает модуль распознавания. Это нужно один раз."
            case "downloading_model":
                return "TypeMate скачивает языковую модель. Это большой файл, но скачать его нужно только один раз."
            case "queued":
                return "Файл ждет запуска фонового распознавания."
            case "failed":
                return "Распознавание не завершилось. Откройте лог ошибок или папку работы."
            case "cancelled":
                return "Распознавание остановлено. Можно запустить заново."
            default:
                return "Текст еще не подготовлен. TypeMate запустит распознавание в фоне."
        }
    }

    static ProgressSummary(job, status, hasSubtitle, transcriptPolished := false) {
        if hasSubtitle {
            progress := this.ReadProgress(job)
            ; Disk pause wins over an in-flight lock so state.json is not stuck on polish_text.
            if (progress.phase = "polish_paused" || this.IsJobPolishPaused(job)) {
                checkpoint := this.LoadPolishCheckpoint(job)
                countText := ""
                percent := 1
                if IsObject(checkpoint) {
                    countText := Integer(checkpoint.done) "/" Integer(checkpoint.total)
                    if (checkpoint.total > 0) {
                        if (checkpoint.done >= checkpoint.total)
                            percent := 99
                        else if (checkpoint.done > 0)
                            percent := Min(99, Max(1, Ceil((checkpoint.done * 100) / checkpoint.total)))
                    }
                } else if RegExMatch(Trim(progress.message), "^\d+/\d+$") {
                    countText := Trim(progress.message)
                    percent := progress.percent >= 0 ? progress.percent : 1
                }
                label := this.ProgressPhaseLabel("polish_paused", status)
                text := countText != "" ? label ": " countText : label
                return {
                    visible: true,
                    mode: "waiting",
                    percent: percent,
                    text: text,
                    phase: "polish_paused"
                }
            }
            if this.IsJobPolishRunning(job) {
                label := this.ProgressPhaseLabel("polish_text", status)
                countText := Trim(progress.message)
                if RegExMatch(countText, "^\d+/\d+$")
                    text := label ": " countText
                else if (countText != "")
                    text := label ": " countText
                else
                    text := label
                percent := progress.percent >= 0 ? progress.percent : 1
                return {
                    visible: true,
                    mode: "running",
                    percent: percent,
                    text: text,
                    phase: "polish_text"
                }
            }
            return {
                visible: false,
                mode: transcriptPolished ? "complete" : "idle",
                percent: transcriptPolished ? 100 : 0,
                text: "",
                phase: transcriptPolished ? "complete" : ""
            }
        }

        if (status = "installing_vibe" || status = "downloading_model") {
            setupProgress := TypeMateVibeProgressSummary()
            if setupProgress.visible {
                label := this.ProgressPhaseLabel("", status)
                return {
                    visible: true,
                    mode: setupProgress.mode,
                    percent: setupProgress.percent,
                    text: this.FormatProgressLabel(label, setupProgress.percent, setupProgress.text),
                    phase: status
                }
            }
        }

        progress := this.ReadProgress(job)
        if (status = "transcribing"
        && (progress.phase = "" || progress.phase = "transcription")
        && progress.phase != "polish_text"
        && (progress.status = "" || progress.status = "transcribing")
        && this.ShouldInferTranscriptionProgressFromTranscript(progress)) {
            inferredProgress := this.InferredTranscriptionProgress(job)
            if IsObject(inferredProgress) {
                if (progress.percent < 0 || (inferredProgress.percent > progress.percent && progress.percent < 100))
                    progress.percent := inferredProgress.percent
                if (progress.status = "")
                    progress.status := inferredProgress.status
                if (progress.phase = "")
                    progress.phase := inferredProgress.phase
                if (progress.message = "")
                    progress.message := inferredProgress.percent >= 95
                        ? "Завершаю последний фрагмент."
                        : inferredProgress.message
            }
        }

        if (status = "transcribing" && IsObject(progress) && progress.status != "") {
            phase := AppUtil.ObjectField(progress, "phase", "")
            percent := AppUtil.ObjectField(progress, "percent", -1)
            message := AppUtil.ObjectField(progress, "message", "")
            mode := progress.status = "failed"
                ? "failed"
                    : progress.status = "cancelled"
                        ? "cancelled"
                        : "running"
            ; Keep the bar animated until the worker publishes a real percent (> 0).
            displayPercent := (mode = "running" && percent <= 0) ? -1 : percent
            if (displayPercent < 0) {
                text := message != ""
                    ? message
                    : (job.HasOwnProp("message") && job.message != ""
                        ? job.message
                        : "Распознаю запись кусками…")
            } else {
                text := this.FormatProgressLabel(this.ProgressPhaseLabel(phase, status), displayPercent, message)
            }
            return {
                visible: true,
                mode: mode,
                percent: displayPercent,
                text: text,
                phase: phase
            }
        }

        return {
            visible: this.ProgressVisible(status),
            mode: this.ProgressMode(status),
            percent: this.ProgressPercent(status),
            text: this.ProgressText(status, job, hasSubtitle),
            phase: ""
        }
    }

    static ReadProgress(job) {
        result := { status: "", phase: "", percent: -1, message: "" }
        if !IsObject(job)
            return result

        path := job.dir "\progress.json"
        if !FileExist(path)
            return result

        try text := FileRead(path, "UTF-8")
        catch
            return result

        if RegExMatch(text, '"status"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            result.status := this.JsonUnescape(match[1])
        if RegExMatch(text, '"phase"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            result.phase := this.JsonUnescape(match[1])
        if RegExMatch(text, '"message"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            result.message := this.JsonUnescape(match[1])
        if RegExMatch(text, '"percent"\s*:\s*(-?\d+)', &match)
            result.percent := Integer(match[1])

        return result
    }

    static ProgressVisible(status) {
        switch status {
            case "ready", "transcribing", "installing_vibe", "downloading_model", "queued",
                "failed", "cancelled":
                return true
            default:
                return false
        }
    }

    static ProgressMode(status) {
        switch status {
            case "ready":
                return "complete"
            case "failed":
                return "failed"
            case "cancelled":
                return "cancelled"
            case "transcribing", "installing_vibe", "downloading_model":
                return "running"
            case "queued":
                return "waiting"
            default:
                return "idle"
        }
    }

    static ProgressPercent(status) {
        switch status {
            case "ready":
                return 100
            case "failed":
                return 100
            case "cancelled":
                return -1
            case "queued":
                return 0
            default:
                return -1
        }
    }

    static ProgressText(status, job, hasSubtitle, transcriptPolished := false) {
        if hasSubtitle
            return transcriptPolished ? "Текст улучшен. Подсказки подключены в VS Code." :
                "Текст распознан. Подсказки подключены. ИИ-проверку можно запустить кнопкой."

        switch status {
            case "transcribing":
                started := job.transcriptionStartedAt != "" ? job.transcriptionStartedAt : job.createdAt
                return started != ""
                    ? "Идет распознавание с " this.ShortTime(started) ". Подсказки подключатся автоматически, когда текст будет готов."
                        : "Идет распознавание. Подсказки подключатся автоматически, когда текст будет готов."
            case "installing_vibe":
                return "Подготавливаю модуль распознавания."
            case "downloading_model":
                return "Скачиваю языковую модель для распознавания."
            case "queued":
                return job.message != ""
                    ? job.message
                    : "Ждет своей очереди. Расшифровка продолжится автоматически."
            case "failed":
                return job.message != ""
                    ? job.message
                    : "Ошибка. Откройте журнал распознавания или папку работы."
            case "cancelled":
                return "Остановлено. Нажмите «Распознать заново», чтобы начать сначала."
            default:
                return ""
        }
    }

    static ShortTime(value) {
        if RegExMatch(value, "\d{4}-\d{2}-\d{2}\s+(\d{2}:\d{2})", &match)
            return match[1]
        return value
    }

