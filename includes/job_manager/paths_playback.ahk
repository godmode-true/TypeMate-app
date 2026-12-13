    static OpenActiveJobDir() {
        return this.OpenJobDir(this.activeJobId)
    }

    static OpenJobDir(jobId) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return { ok: false, message: "Файл еще не выбран." }

        return this.OpenPath(this.JobDir(jobId), "Папка файла открыта.")
    }

    static OpenJobSubtitle(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не найден." }

        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "")
            return { ok: false, message: "Текст для этого файла еще не готов." }

        try {
            content := FileRead(subtitlePath, "UTF-8")
            return {
                ok: true,
                message: "Расшифровка открыта.",
                textView: {
                    title: job.name,
                    description: "",
                    path: "",
                    content: content,
                    emptyText: "Расшифровка пустая.",
                    jobId: job.id,
                    polishRunning: this.IsJobPolishRunning(job),
                    hasSageCorrections: this.JobHasSageCorrections(job, true),
                    sageCheckDone: this.IsSageCheckDone(job),
                    needsAiCheck: !this.IsSageCheckDone(job),
                    hidePath: true,
                    variant: "subtitle"
                }
            }
        } catch as err {
            return { ok: false, message: "Не удалось открыть расшифровку: " err.Message }
        }
    }

    static WorkingTranscriptPath(job, createIfMissing := true) {
        if !IsObject(job) || !this.IsValidJobId(job.id) || job.mediaPath = ""
            return ""

        directory := this.WorkingTranscriptDirectory(job.id)
        textPath := AppUtil.CompanionTextPath(job.mediaPath, directory)
        attributes := FileExist(textPath)
        if (attributes != "")
            return InStr(attributes, "D") ? "" : textPath

        existingPath := AppUtil.CompanionTextPath(job.sourcePath)
        attributes := existingPath = "" ? "" : FileExist(existingPath)
        if (attributes != "" && !InStr(attributes, "D"))
            return existingPath

        recovered := this.FindArchivedWorkingTranscript(job)
        if (recovered != "")
            return recovered

        if !createIfMissing
            return textPath

        DirCreate(directory)
        return AppUtil.EnsureTextFile(textPath) ? textPath : ""
    }

    static WorkingTranscriptDirectory(jobId) {
        return AppPaths.UserDataFile("transcripts") "\" jobId
    }

    static ArchiveWorkingTranscript(job) {
        directory := this.WorkingTranscriptDirectory(job.id)
        textPath := AppUtil.CompanionTextPath(job.mediaPath, directory)
        duration := this.JobMediaDuration(job.id)
        if (duration <= 0)
            duration := TranscriptMediaDuration.Read(job.mediaPath)
        if (duration > 0) {
            sibling := AppUtil.CompanionTextPath(job.sourcePath)
            for path in [textPath, sibling] {
                attributes := FileExist(path)
                if (attributes != "" && !InStr(attributes, "D"))
                    TranscriptMediaDuration.Remember(path, duration, job.sourcePath)
            }
        }
        attributes := textPath = "" ? "" : FileExist(textPath)
        if (attributes = "" || InStr(attributes, "D") || FileGetSize(textPath) = 0)
            return

        infoPath := this.JobInfoPath(job.id)
        signature := [IniRead(infoPath, "Job", "sourceSize", ""), IniRead(infoPath, "Job", "sourceModified", "")]
        if (signature[1] = "" || signature[2] = "") {
            media := this.FileSignatureForPath(job.mediaPath)
            if !IsObject(media)
                return
            signature := [media.size, media.modified]
        }

        source := AppUtil.PathKey(job.sourcePath)
        if (source != "" && !AppUtil.WriteTextAtomic(directory "\source.ref", source "`n" signature[1] "`n" signature[2],
            "UTF-8", 6, true))
            throw Error("Не удалось сохранить привязку рабочего TXT.")
    }

    static FindArchivedWorkingTranscript(job) {
        if (job.sourcePath = "")
            return ""
        source := AppUtil.PathKey(job.sourcePath)
        signature := this.FileSignatureForPath(job.sourcePath)
        if !IsObject(signature)
            return ""

        reference := source "`n" signature.size "`n" signature.modified
        recovered := ""
        newest := ""
        loop files AppPaths.UserDataFile("transcripts") "\*", "D" {
            archiveId := A_LoopFileName
            if !this.IsValidJobId(archiveId) || DirExist(this.JobDir(archiveId))
                continue
            marker := A_LoopFileFullPath "\source.ref"
            if !FileExist(marker)
                continue
            try {
                if (FileRead(marker, "UTF-8") != reference)
                    continue
                candidate := AppUtil.CompanionTextPath(job.mediaPath, A_LoopFileFullPath)
                attributes := FileExist(candidate)
                if (attributes = "" || InStr(attributes, "D"))
                    continue
                modified := FileGetTime(marker, "M")
                if (recovered = "" || modified > newest) {
                    recovered := candidate
                    newest := modified
                }
            }
        }
        return recovered
    }

    static OpenJobLog(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не найден." }

        logPath := this.SonaLogPath(job)
        try {
            if !FileExist(logPath)
                FileAppend("", logPath, "UTF-8")
        } catch as err {
            return { ok: false, message: "Не удалось подготовить лог: " err.Message }
        }

        try {
            content := FileRead(logPath, "UTF-8")
            return {
                ok: true,
                message: "Лог распознавания открыт в дашборде.",
                textView: {
                    title: "Журнал распознавания: " job.name,
                    description: "Журнал распознавания и диагностические сообщения по записи.",
                    path: logPath,
                    content: content,
                    emptyText: "Лог пока пуст."
                }
            }
        } catch as err {
            return { ok: false, message: "Не удалось открыть лог: " err.Message }
        }
    }

    static OpenJobMedia(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не найден." }
        if (job.mediaPath = "" || !FileExist(job.mediaPath))
            return { ok: false, message: "Медиафайл не найден в папке работы." }

        playbackPath := this.JobPlaybackPath(job)
        if (this.PathKey(playbackPath) = this.PathKey(job.mediaPath))
            message := "Медиафайл открыт."
        else if (this.PathKey(playbackPath) = this.PathKey(this.EnhancedPlaybackPath(job)))
            message := "Открыта версия с улучшенной аудиодорожкой."
        else if (this.PathKey(playbackPath) = this.PathKey(this.PreparedPlaybackPath(job)))
            message := "Открыто преобразованное видео для VLC."
        else
            message := "Медиафайл открыт."

        result := this.OpenPath(playbackPath, message)
        if result.ok {
            ; The exact path/currentplid adoption owns subtitle loading. Starting a
            ; fallback here can still target the old VLC item before shell-open lands.
            try Dashboard.Hide()
        }
        return result
    }

    static OpenActiveTranscriptionPrompt() {
        return this.OpenJobTranscriptionPrompt(this.activeJobId)
    }

    static OpenJobTranscriptionPrompt(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        if (IniRead(this.JobInfoPath(job.id), "Job", "transcriptionEngine", "") = "local-ensemble-v1") {
            return {
                ok: true,
                message: "Открыты параметры распознавания.",
                textView: {
                    title: "Локальный ансамбль · " job.name,
                    description: "Распознавание без текстового промпта и генеративной правки.",
                    path: this.JobInfoPath(job.id),
                    content: "GigaAM Multilingual-v2, GigaAM-v4 и Whisper Turbo.`n"
                        . "Выбор фрагментов по совпадениям слов и времени. Очистка по правилам TypeMate.`n"
                        . (job.topic = "" ? "Общие правила без темы." : "Тема для дополнительных правил — " job.topic),
                    emptyText: ""
                }
            }
        }
        prompt := job.transcriptionPrompt != "" ? job.transcriptionPrompt : this.TranscriptionPrompt(job)
        if (prompt = "")
            prompt := "Prompt пуст."

        return {
            ok: true,
            message: "Prompt открыт в дашборде.",
            textView: {
                title: "Prompt распознавания: " job.name,
                description: "Snapshot prompt для Sona. Если распознавание еще не запускалось, показан prompt, собранный из текущих настроек.",
                path: this.JobInfoPath(job.id),
                content: prompt,
                emptyText: "Prompt пуст."
            }
        }
    }

    static SelectJob(jobId) {
        if !this.SetActiveJob(jobId)
            return { ok: false, message: "Не удалось выбрать файл.", refreshJobs: true }

        return { ok: true, message: "Файл выбран для панели и ручных действий." }
    }

    static OpenJobsDir() {
        DirCreate(AppPaths.JobsDir())
        return this.OpenPath(AppPaths.JobsDir(), "Папка файлов открыта.")
    }

    static SiblingSubtitlePath(sourceDir, nameNoExt, previousJob := "") {
        sourceSubtitle := sourceDir "\" nameNoExt ".srt"
        attributes := FileExist(sourceSubtitle)
        if (attributes = "" || InStr(attributes, "D"))
            return ""
        ; Re-setup generates a fresh transcript for previously generated sidecars.
        if IsObject(this.SubtitleSidecarOwnershipRecord(previousJob, sourceSubtitle, false))
            return ""
        return sourceSubtitle
    }

    static CopySiblingSubtitle(sourceDir, nameNoExt, jobDir, previousJob := "") {
        sourceSubtitle := this.SiblingSubtitlePath(sourceDir, nameNoExt, previousJob)
        if (sourceSubtitle = "")
            return false

        target := jobDir "\" nameNoExt ".srt"
        FileCopy(sourceSubtitle, target, true)
        if !this.IsUsableSubtitle(target)
            throw Error("В соседнем SRT нет пригодных реплик с таймкодами. Проверьте файл или переименуйте его для нового распознавания.")
        return true
    }

    static EnhancedOutputBaseName(job) {
        if !IsObject(job)
            return ""

        baseName := job.HasOwnProp("mediaBaseName") ? job.mediaBaseName : ""
        if (baseName = "")
            baseName := job.HasOwnProp("name") ? job.name : ""
        return baseName != "" ? baseName : "media"
    }

    static EnhancedAudioPath(job) {
        baseName := this.EnhancedOutputBaseName(job)
        return IsObject(job) ? job.dir "\" baseName "_enhanced.m4a" : ""
    }

    static PreparedPlaybackVideoPath(job) {
        if !IsObject(job)
            return ""
        if this.IsVideoPath(job.mediaPath) && !this.MediaNeedsPlaybackConversion(job.mediaPath)
            return job.mediaPath

        baseName := this.EnhancedOutputBaseName(job)
        return job.dir "\" baseName ".mp4"
    }

    static EnhancedPlaybackVideoPath(job) {
        baseName := this.EnhancedOutputBaseName(job)
        return IsObject(job) ? job.dir "\" baseName "_enhanced.mp4" : ""
    }

    static IsVideoPath(path) {
        if (path = "")
            return false

        SplitPath(path, , , &ext)
        return RegExMatch(ext, AppUtil.VideoExtensionsPattern())
    }

    static MediaNeedsPlaybackConversion(path) {
        return AppUtil.IsPlaybackConversionVideoFile(path)
    }

    static EnhancedPlaybackPath(job) {
        if !IsObject(job)
            return ""

        videoPath := this.EnhancedPlaybackVideoPath(job)
        if this.EnhancedOutputReady(job, videoPath, "enhance_playback")
            return videoPath

        return ""
    }

    static PreparedPlaybackPath(job) {
        if !IsObject(job)
            return ""

        if this.IsVideoPath(job.mediaPath) && !this.MediaNeedsPlaybackConversion(job.mediaPath)
            return FileExist(job.mediaPath) ? job.mediaPath : ""

        videoPath := this.PreparedPlaybackVideoPath(job)
        if this.EnhancedOutputReady(job, videoPath, "prepare_video")
            return videoPath

        return ""
    }

    static BestReadyPlaybackPath(job) {
        playbackPath := this.EnhancedPlaybackPath(job)
        if (playbackPath != "")
            return playbackPath

        playbackPath := this.PreparedPlaybackPath(job)
        if (playbackPath != "" && this.MediaPreparationNeedsVideoConversion(job))
            return playbackPath

        if !this.IsVideoPath(job.mediaPath) {
            audioPath := this.EnhancedAudioPath(job)
            if this.EnhancedOutputReady(job, audioPath, "enhance_audio")
                return audioPath
        }

        return ""
    }

    static EnhancedOutputReady(job, path, phase) {
        if !IsObject(job) || path = "" || !FileExist(path)
            return false

        try {
            if (FileGetSize(path) <= 1024)
                return false
        } catch {
            return false
        }

        progress := this.ReadProgress(job)
        if (progress.status = "transcribing" && progress.phase = phase && progress.percent < 100)
            return false

        return true
    }

    static JobPlaybackPath(job) {
        playbackPath := this.EnhancedPlaybackPath(job)
        if (playbackPath != "")
            return playbackPath

        playbackPath := this.PreparedPlaybackPath(job)
        if (playbackPath != "")
            return playbackPath

        if !this.IsVideoPath(job.mediaPath) {
            audioPath := this.EnhancedAudioPath(job)
            if this.EnhancedOutputReady(job, audioPath, "enhance_audio")
                return audioPath
        }

        return IsObject(job) ? job.mediaPath : ""
    }

    static TranscriptionMediaPath(job) {
        audioPath := this.EnhancedAudioPath(job)
        return this.EnhancedOutputReady(job, audioPath, "enhance_audio") ? audioPath : (IsObject(job) ? job.mediaPath :
            "")
    }

    static HasEnhancedAudio(job) {
        audioPath := this.EnhancedAudioPath(job)
        return this.EnhancedOutputReady(job, audioPath, "enhance_audio")
    }

    static MediaPreparationNeedsVideoConversion(job) {
        return IsObject(job) && (!this.IsVideoPath(job.mediaPath) || this.MediaNeedsPlaybackConversion(job.mediaPath))
    }

    static IsEnhanceAudioEnabledForJob(job) {
        if !IsObject(job) {
            try return PipelineSettings.IsEnhanceAudioEnabled()
            return true
        }

        if job.HasOwnProp("enhanceAudioEnabled")
            return !!job.enhanceAudioEnabled

        try return PipelineSettings.IsEnhanceAudioEnabled()
        return true
    }

    static MediaPreparationEnhanceEnabled(job := "") {
        return this.IsEnhanceAudioEnabledForJob(job)
    }

    static MediaPreparationStartStatus(job) {
        if !IsObject(job)
            return "TypeMate готовит медиа."

        if this.MediaPreparationNeedsVideoConversion(job)
            return this.MediaPreparationEnhanceEnabled(job)
                ? "TypeMate готовит видео и очищает звук."
                : "TypeMate готовит видео для воспроизведения."

        return this.MediaPreparationEnhanceEnabled(job)
            ? "TypeMate очищает звук для распознавания."
            : "TypeMate готовит запись."
    }

    static MediaPreparationStartMessage(job) {
        if !IsObject(job)
            return "TypeMate готовит медиа."

        name := job.HasOwnProp("name") ? job.name : "запись"
        if this.MediaPreparationNeedsVideoConversion(job)
            return this.MediaPreparationEnhanceEnabled(job)
                ? "Видео и звук: " name
                : "Видео: " name

        return this.MediaPreparationEnhanceEnabled(job)
            ? "Очищаю звук: " name
            : "Подготовка: " name
    }

    static MediaPreparationDoneMessage(job) {
        if !IsObject(job)
            return "Продолжаю пайплайн."

        name := job.HasOwnProp("name") ? job.name : "запись"
        return "Расшифровка: " name
    }

    static MediaPreparationComplete(job) {
        if !IsObject(job)
            return false

        donePath := this.MediaPrepareDonePath(job)
        if (donePath != "" && FileExist(donePath))
            return true

        if this.IsVideoPath(job.mediaPath) && !this.MediaNeedsPlaybackConversion(job.mediaPath)
            return this.EnhancedPlaybackPath(job) != "" || this.HasEnhancedAudio(job)

        return this.PreparedPlaybackPath(job) != ""
        && (this.EnhancedPlaybackPath(job) != "" || this.HasEnhancedAudio(job))
    }

