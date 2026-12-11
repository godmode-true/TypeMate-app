    static initialized := false

    static Init() {
        if this.initialized
            return

        try this.InitCore()
        catch as err
            AppErrorHandler.Report("JobManager.Init", err)
        this.initialized := true
    }

    static InitCore() {
        DirCreate(AppPaths.UserDataDir())
        DirCreate(AppPaths.JobsDir())
        DirCreate(AppPaths.InboxDir())
        this.EnsureTranscriptFillerPhrasesFile()
        this.EnsureTranscriptAutocorrectRulesFile()
        this.LoadActiveJob()
        this.ReclaimStalePolishLocks()
        adopted := this.AdoptAnyExistingMediaPreparation()
        if !adopted
            adopted := this.AdoptAnyExistingTranscription()
        if !adopted
            this.RecoverInterruptedTranscriptions()
        SetTimer(() => JobManager.RecoverPipelinePlaybackFinalization(), -750)
        activeJob := this.ActiveJob()
        if this.IsJobAutocompleteReady(activeJob) {
            this.SyncSubtitleSidecars(activeJob)
        }
        this.PublishState()
        if adopted
            return

        if IsObject(this.NextTranscriptionJob())
            SetTimer(() => JobManager.StartNextTranscriptionIfNeeded(), -2500)
    }

    static LoadActiveJob() {
        id := IniRead(this.SettingsPath(), this.settingsSection, "activeJobId", "")
        this.activeJobId := this.IsValidJobId(id) && DirExist(this.JobDir(id)) ? id : this.LatestJobId()
        if (this.activeJobId != "" && this.activeJobId != id)
            IniWrite(this.activeJobId, this.SettingsPath(), this.settingsSection, "activeJobId")
        return this.activeJobId
    }

    static CreateFromFile() {
        selectedPath := ""
        try {
            TypeMateDashboardBeginNativeDialog()
            selectedPath := FileSelect(1, , "Выберите файл клиента", AppUtil.MediaFileFilter())
        } finally {
            TypeMateDashboardEndNativeDialog()
        }
        if (selectedPath = "")
            return { ok: false, message: "Файл не выбран." }

        return this.CreateFromPath(selectedPath)
    }

    static CreateFromPath(sourcePath, autoSetup := false, contextNote := "") {
        replacementJobId := ""
        pendingJobDir := ""
        try {
            if !FileExist(sourcePath)
                return { ok: false, message: "Файл не найден." }

            SplitPath(sourcePath, &fileName, &sourceDir, &ext, &nameNoExt)
            if !RegExMatch(ext, this.mediaExtensionsPattern)
                return { ok: false, message: "Выберите аудио или видео файл." }

            existingJobId := this.FindJobIdForSourcePath(sourcePath)
            if (existingJobId != "") {
                existingJob := this.JobById(existingJobId)
                if IsObject(existingJob) && this.SourceMatchesStoredMedia(existingJob, sourcePath) {
                    ; Silent reuse only for fully automatic intake. Manual «Добавить медиа»
                    ; / context-menu must not skip the setup dialog when the user expects a
                    ; fresh transcription after a failed or incomplete delete.
                    if autoSetup {
                        this.SetActiveJob(existingJobId)
                        if this.SubtitlePathForJob(existingJob) = "" && this.ShouldAutoStartJob(existingJob)
                            this.StartTranscription(existingJobId)
                        return { ok: true, message: "Этот файл уже есть в списке. Карточка выбрана." }
                    }

                    recreateMessage := "Эта запись уже есть в списке. Если начать заново, TypeMate заменит карточку и подготовит новые автосубтитры. Прежний рабочий TXT сохранится отдельным файлом."
                    recreate := ThemedDialog.Confirm(
                        "Файл уже в списке",
                        recreateMessage,
                        "Настроить заново",
                        "Открыть существующую", , true
                    )
                    if !recreate {
                        this.SetActiveJob(existingJobId)
                        if this.SubtitlePathForJob(existingJob) = "" && this.ShouldAutoStartJob(existingJob)
                            this.StartTranscription(existingJobId)
                        return { ok: true, message: "Открыта существующая запись." }
                    }

                    replacementJobId := existingJobId
                } else {
                    createNew := ThemedDialog.Confirm(
                        "Файл изменился",
                        "Этот путь уже есть в списке записей, но содержимое файла другое.`n`nСоздать новую запись или открыть существующую?",
                        "Новая запись",
                        "Открыть существующую"
                    )
                    if !createNew {
                        this.SetActiveJob(existingJobId)
                        return { ok: true, message: "Открыта существующая запись." }
                    }
                }
            }

            if autoSetup
                setup := TranscriptionSetupDialog.SkippedSetupResult()
            else {
                subtitleAttrs := FileExist(sourceDir "\" nameNoExt ".srt")
                if (subtitleAttrs != "" && !InStr(subtitleAttrs, "D"))
                    contextNote .= (contextNote != "" ? "`n" : "") "Рядом есть одноимённый SRT. TypeMate возьмёт подсказки из него."
                setup := TranscriptionSetupDialog.Prompt(fileName, this.DefaultTranscriptionSetup(), sourcePath, contextNote)
                if !IsObject(setup) {
                    try NotificationCenter.Show("Расшифровка отложена",
                        "Запустите распознавание из рабочей панели, когда будете готовы.", "info")
                    return { ok: true, cancelled: true, message: "Добавление записи отменено." }
                }
            }

            if (setup.HasOwnProp("setupSkipped") && setup.setupSkipped)
                try NotificationCenter.Show("Распознавание без параметров",
                    "Без темы.", "info")

            try NotificationCenter.Show("Добавление медиа", "Копирую файл: " fileName, "info", 2500)

            jobId := this.MakeJobId(nameNoExt)
            jobDir := this.JobDir(jobId)
            DirCreate(jobDir)
            pendingJobDir := jobDir

            mediaPath := jobDir "\" fileName
            FileCopy(sourcePath, mediaPath, false)
            if !FileExist(mediaPath)
                return { ok: false, message: "Не удалось скопировать медиафайл." }

            previousJob := replacementJobId != "" ? existingJob : ""
            copiedSubtitle := this.CopySiblingSubtitle(sourceDir, nameNoExt, jobDir, previousJob)
            sourceSignature := this.FileSignatureForPath(sourcePath)

            IniWrite(jobId, this.JobInfoPath(jobId), "Job", "id")
            IniWrite(nameNoExt, this.JobInfoPath(jobId), "Job", "name")
            IniWrite(sourcePath, this.JobInfoPath(jobId), "Job", "sourcePath")
            IniWrite(mediaPath, this.JobInfoPath(jobId), "Job", "mediaPath")
            IniWrite(nameNoExt, this.JobInfoPath(jobId), "Job", "mediaBaseName")
            IniWrite(setup.topic, this.JobInfoPath(jobId), "Job", "topic")
            IniWrite(setup.HasOwnProp("setupSkipped") && setup.setupSkipped ? "1" : "0", this.JobInfoPath(jobId), "Job",
            "setupSkipped")
            IniWrite(setup.HasOwnProp("enhanceAudioEnabled") && !setup.enhanceAudioEnabled ? "0" : "1", this.JobInfoPath(jobId), "Job",
            "enhanceAudioEnabled")
            IniWrite(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), this.JobInfoPath(jobId), "Job", "createdAt")
            IniWrite(copiedSubtitle ? "ready" : "waiting_subtitle", this.JobInfoPath(jobId), "Job", "status")
            IniWrite("", this.JobInfoPath(jobId), "Job", "message")
            if IsObject(sourceSignature) {
                IniWrite(sourceSignature.size, this.JobInfoPath(jobId), "Job", "sourceSize")
                IniWrite(sourceSignature.modified, this.JobInfoPath(jobId), "Job", "sourceModified")
            }
            duration := TranscriptMediaDuration.Read(mediaPath)
            if (duration > 0)
                this.SetJobMediaDuration(jobId, duration)

            ; Prepare the complete replacement before removing the previous recording.
            if (replacementJobId != "") {
                deleted := this.DeleteJob(replacementJobId)
                if (!IsObject(deleted) || !deleted.ok) && DirExist(this.JobDir(replacementJobId)) {
                    return IsObject(deleted)
                        ? deleted
                        : { ok: false, message: "Не удалось заменить прежнюю запись.", refreshJobs: true }
                }
            }
            pendingJobDir := ""
            this.AppendJobToPipelineQueue(jobId)
            ; Do not auto-promote a newly added job to «Текущая» — the user picks
            ; the current card explicitly, or TypeMate asks when another job becomes ready.
            createdJob := this.JobById(jobId)
            if IsObject(createdJob)
                this.EnsureJobPoster(createdJob)
            this.PublishState()
            if !copiedSubtitle {
                occupantId := this.PipelineOccupantJobId()
                if (occupantId != "" && occupantId != jobId) {
                    this.SetJobStatus(jobId, "queued", this.QueuedStatusMessage())
                    this.SyncQueueStatusesForRunningJob(occupantId)
                    this.ScheduleTranscriptionRetry()
                } else {
                    SetTimer(ObjBindMethod(this, "StartTranscription", jobId), -1)
                }
            }

            message := copiedSubtitle
                ? "Файл добавлен. TypeMate подключил найденные рядом субтитры."
                    : "Файл добавлен. Распознавание запущено в фоне."
            return { ok: true, message: message }
        } catch as err {
            return { ok: false, message: "Не удалось добавить запись. " err.Message }
        } finally {
            if (pendingJobDir != "")
                try this.DeleteJobDirectory(pendingJobDir)
        }
    }

    static FileSignatureForPath(path) {
        try {
            return {
                size: FileGetSize(path),
                modified: FileGetTime(path, "M")
            }
        }
        return ""
    }

    static SourceMatchesStoredMedia(job, sourcePath) {
        if !IsObject(job) || sourcePath = "" || !FileExist(sourcePath)
            return false

        sourceSignature := this.FileSignatureForPath(sourcePath)
        if !IsObject(sourceSignature)
            return false

        storedSize := IniRead(this.JobInfoPath(job.id), "Job", "sourceSize", "")
        storedModified := IniRead(this.JobInfoPath(job.id), "Job", "sourceModified", "")
        if (storedSize != "" && storedModified != "") {
            try {
                if (Integer(storedSize) = sourceSignature.size && storedModified = sourceSignature.modified)
                    return true
            }
        }

        if (job.mediaPath = "" || !FileExist(job.mediaPath))
            return false

        mediaSignature := this.FileSignatureForPath(job.mediaPath)
        return IsObject(mediaSignature)
            && mediaSignature.size = sourceSignature.size
            && mediaSignature.modified = sourceSignature.modified
    }

    static DefaultTranscriptionSetup() {
        return {
            topic: ""
        }
    }

    static pendingAfterActiveJobId := ""
    static afterActiveJobChangedCallback := ""

    static SetActiveJob(jobId) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        this.activeJobId := jobId
        IniWrite(jobId, this.SettingsPath(), this.settingsSection, "activeJobId")
        ; Keep card selection snappy: sidecar sync / state publish / VLC load are deferred.
        this.ScheduleAfterActiveJobChanged(jobId)
        return true
    }

    static ScheduleAfterActiveJobChanged(jobId) {
        this.pendingAfterActiveJobId := jobId
        if !IsObject(this.afterActiveJobChangedCallback)
            this.afterActiveJobChangedCallback := ObjBindMethod(this, "AfterActiveJobChanged")
        SetTimer(this.afterActiveJobChangedCallback, -20)
    }

    static AfterActiveJobChanged(*) {
        jobId := this.pendingAfterActiveJobId
        this.pendingAfterActiveJobId := ""
        if (jobId = "" || jobId != this.activeJobId)
            return false

        job := this.JobById(jobId)
        if !IsObject(job)
            return false

        this.PublishState()
        if this.IsJobAutocompleteReady(job)
            SetTimer(ObjBindMethod(this, "SyncActiveJobSidecars", jobId), -50)
        TypeMateScheduleActiveSubtitleLoad()
        return true
    }

    static SyncActiveJobSidecars(jobId, *) {
        if (jobId = "" || jobId != this.activeJobId)
            return false
        if Dashboard.IsOpen()
            return false

        job := this.JobById(jobId)
        if !IsObject(job) || !this.IsJobAutocompleteReady(job)
            return false

        this.SyncSubtitleSidecars(job)
        return true
    }

    static ActiveJob() {
        if (this.activeJobId = "")
            this.LoadActiveJob()

        return this.JobById(this.activeJobId)
    }

    static ActiveJobDir() {
        if (this.activeJobId = "")
            return ""

        jobDir := this.JobDir(this.activeJobId)
        return DirExist(jobDir) ? jobDir : ""
    }

    static ActiveSubtitlePath() {
        return this.SubtitlePathForJob(this.ActiveJob())
    }

    static JobVlcPlaybackPosition(jobOrId) {
        jobId := IsObject(jobOrId) ? jobOrId.id : jobOrId
        if !this.IsValidJobId(jobId)
            return -1

        value := IniRead(this.JobInfoPath(jobId), "Job", "vlcLastPlaybackSecond", "-1")
        try seconds := Round(value + 0, 3)
        catch
            return -1

        return seconds >= 0 ? seconds : -1
    }

    static SetJobVlcPlaybackPosition(jobId, seconds, mediaPath := "") {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        try seconds := Round(seconds + 0, 3)
        catch
            return false

        if (seconds < 0)
            return false

        infoPath := this.JobInfoPath(jobId)
        IniWrite(seconds, infoPath, "Job", "vlcLastPlaybackSecond")
        if (mediaPath != "")
            IniWrite(mediaPath, infoPath, "Job", "vlcLastPlaybackPath")
        IniWrite(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), infoPath, "Job", "vlcLastPlaybackAt")
        return true
    }

