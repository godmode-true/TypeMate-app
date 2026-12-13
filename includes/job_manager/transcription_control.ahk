    static StartActiveTranscriptionIfNeeded() {
        job := this.ActiveJob()
        if !IsObject(job)
            return false

        if (this.ActiveSubtitlePath() != "") {
            if this.IsJobAutocompleteReady(job)
                this.SyncSubtitleSidecars(job)
            else
                this.RunPostTranscriptionPipeline(job)
            this.SetJobStatus(job.id, "ready", "")
            return true
        }

        if !this.ShouldAutoStartJob(job)
            return false

        return this.StartTranscription(job.id)
    }

    static StartTranscription(jobId) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false

        job := this.JobById(jobId)
        if !IsObject(job)
            return false

        if (this.SubtitlePathForJob(job) != "") {
            if this.IsJobAutocompleteReady(job)
                this.SyncSubtitleSidecars(job)
            else
                this.RunPostTranscriptionPipeline(job)
            this.SetJobStatus(job.id, "ready", "")
            TypeMateDashboardPostJobSummary()
            return true
        }

        if (job.mediaPath = "" || !FileExist(job.mediaPath)) {
            this.SetJobStatus(job.id, "failed", "Медиафайл не найден в папке работы.")
            TypeMateDashboardPostJobSummary()
            return false
        }

        occupantId := this.PipelineOccupantJobId()
        if (occupantId != "" && occupantId != job.id) {
            this.SetJobStatus(job.id, "queued", this.QueuedStatusMessage())
            this.SyncQueueStatusesForRunningJob(occupantId)
            this.ScheduleTranscriptionRetry()
            TypeMateDashboardPostJobSummary()
            return true
        }

        if this.mediaPreparationPid && ProcessExist(this.mediaPreparationPid) {
            if (this.mediaPreparationJobId = job.id) {
                this.StartMediaPreparationMonitor()
                return true
            }

            this.SetJobStatus(job.id, "queued", "Сейчас готовится другой файл.")
            this.ScheduleTranscriptionRetry()
            TypeMateDashboardPostJobSummary()
            return true
        }

        if this.AdoptExistingMediaPreparation(job) {
            TypeMateDashboardPostJobSummary()
            return true
        }

        if this.transcriptionPid && ProcessExist(this.transcriptionPid) {
            if (this.transcriptionJobId = job.id) {
                this.StartTranscriptionMonitor()
                return true
            }

            this.SetJobStatus(job.id, "queued", "Сейчас распознается другой файл.")
            this.ScheduleTranscriptionRetry()
            TypeMateDashboardPostJobSummary()
            return true
        }

        if this.AdoptExistingTranscription(job) {
            TypeMateDashboardPostJobSummary()
            return true
        }

        ready := TypeMateVibeEnsureReady()
        if !ready.ok {
            this.SetJobStatus(job.id, ready.code, ready.message)
            if (ready.code != "failed")
                this.ScheduleTranscriptionRetry()
            TypeMateDashboardPostJobSummary()
            return false
        }

        try {
            if (ready.sonaPath = "" || !FileExist(ready.sonaPath)) {
                this.SetJobStatus(job.id, "failed",
                    "Не найден модуль распознавания. Откройте лог ошибок или папку работы.")
                TypeMateDashboardPostJobSummary()
                return false
            }
            if (ready.ffmpegPath = "" || !FileExist(ready.ffmpegPath)) {
                this.SetJobStatus(job.id, "failed",
                    "Не найден ffmpeg рядом с модулем распознавания. Переустановите Vibe или откройте лог ошибок.")
                TypeMateDashboardPostJobSummary()
                return false
            }

            resumePartial := this.ShouldResumePartialTranscription(job)
            this.CleanupJobProgressFiles(job, resumePartial)
            durationSeconds := this.JobMediaDuration(job.id)
            if (durationSeconds <= 0)
                durationSeconds := this.ProbeMediaDuration(job, ready.ffmpegPath)
            if (durationSeconds > 0)
                this.SetJobMediaDuration(job.id, durationSeconds)

            if !this.MediaPreparationComplete(job)
                return this.StartMediaPreparation(job, ready, durationSeconds)

            ensemble := this.LocalEnsembleConfig(resumePartial)
            scriptPath := this.EnsureSonaTranscriptionScript(job, ready, durationSeconds, resumePartial, false, true, ensemble)
            command :=
                "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " this
                .QuoteArg(scriptPath)
            HiddenProcess.Run(command, job.dir, &pid)
            this.transcriptionPid := pid
            this.transcriptionJobId := job.id
            this.SetJobTranscriptionPid(job.id, pid)
            this.SetJobResumePartial(job.id, false)
            this.SetJobEngine(job.id, IsObject(ensemble) ? "local-ensemble-v1" : "sona-cli-chunked")
            this.SetJobStatus(job.id, "transcribing", IsObject(ensemble)
                ? "Локальный ансамбль · подготовка звука" : "TypeMate распознает запись кусками в фоне.")
            this.SyncQueueStatusesForRunningJob(job.id)
            AppController.BeginPipelineTracking(job.id)
            TypeMateNotificationShow("Расшифровка запущена", "Запись: " job.name, "info", 3600)
            this.StartTranscriptionMonitor()
            TypeMateDashboardPostJobSummary()
            return true
        } catch as err {
            this.transcriptionPid := 0
            this.transcriptionJobId := ""
            this.SetJobStatus(job.id, "failed", "Не удалось запустить распознавание: " err.Message)
            TypeMateDashboardPostJobSummary()
            return false
        }
    }

    static StartMediaPreparation(job, ready, durationSeconds) {
        if !IsObject(job)
            return false

        try {
            try FileDelete(this.MediaPrepareDonePath(job))
            scriptPath := this.EnsureSonaTranscriptionScript(job, ready, durationSeconds, false, true, false)
            command :=
                "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " this
                .QuoteArg(scriptPath)
            HiddenProcess.Run(command, job.dir, &pid)
            this.mediaPreparationPid := pid
            this.mediaPreparationJobId := job.id
            this.SetJobMediaPreparationPid(job.id, pid)
            this.SetJobEngine(job.id, "sona-cli-chunked")
            this.SetJobStatus(job.id, "transcribing", this.MediaPreparationStartStatus(job))
            this.SyncQueueStatusesForRunningJob(job.id)
            AppController.BeginPipelineTracking(job.id)
            TypeMateNotificationShow("Подготовка медиа", this.MediaPreparationStartMessage(job), "info", 3600)
            this.StartMediaPreparationMonitor()
            TypeMateDashboardPostJobSummary()
            return true
        } catch as err {
            this.mediaPreparationPid := 0
            this.mediaPreparationJobId := ""
            this.SetJobMediaPreparationPid(job.id, 0)
            this.SetJobStatus(job.id, "failed", "Не удалось запустить подготовку медиа: " err.Message)
            TypeMateDashboardPostJobSummary()
            return false
        }
    }

    static StartMediaPreparationMonitor() {
        if !IsObject(this.mediaPreparationMonitorCallback)
            this.mediaPreparationMonitorCallback := (*) => JobManager.CheckMediaPreparation()
        SetTimer(this.mediaPreparationMonitorCallback, 1000)
    }

    static CheckMediaPreparation(*) {
        if this.mediaPreparationPid && ProcessExist(this.mediaPreparationPid) {
            if (this.mediaPreparationJobId != "") {
                job := this.JobById(this.mediaPreparationJobId)
                if IsObject(job)
                    this.UpdateTranscriptionProgress(job)
            }
            try this.PublishState()
            TypeMateDashboardPostJobSummary()
            return
        }

        jobId := this.mediaPreparationJobId
        this.mediaPreparationPid := 0
        this.mediaPreparationJobId := ""
        if IsObject(this.mediaPreparationMonitorCallback)
            SetTimer(this.mediaPreparationMonitorCallback, 0)

        if (jobId = "" || !this.IsValidJobId(jobId))
            return

        job := this.JobById(jobId)
        if !IsObject(job)
            return

        if this.AdoptExistingMediaPreparation(job) {
            TypeMateDashboardPostJobSummary()
            return
        }

        this.SetJobMediaPreparationPid(job.id, 0)
        if (FileExist(this.MediaPrepareDonePath(job)) || this.MediaPreparationComplete(job)) {
            this.SetJobStatus(job.id, "queued", "Звук очищен. Продолжаю пайплайн.")
            try AppController.RememberCurrentVlcPlaybackPosition()
            TypeMateNotificationShow("Звук очищен", this.MediaPreparationDoneMessage(job), "success", 3600)
            TypeMateDashboardPostJobSummary()
            this.StartTranscription(job.id)
            return
        }

        this.SetJobStatus(job.id, "failed",
            "Подготовка медиа остановилась до завершения. Подробности в transcript.sona.log.")
        TypeMateNotificationShow("Ошибка подготовки медиа", "Пайплайн остановлен: " job.name, "error")
        try TaskNotificationSound.Queue("error")
        TypeMateDashboardPostJobSummary()
    }

    static StartTranscriptionMonitor() {
        if !IsObject(this.transcriptionMonitorCallback)
            this.transcriptionMonitorCallback := (*) => JobManager.CheckTranscription()
        SetTimer(this.transcriptionMonitorCallback, 1000)
    }

    static CheckTranscription(*) {
        if this.transcriptionPid && ProcessExist(this.transcriptionPid) {
            if (this.transcriptionJobId != "") {
                job := this.JobById(this.transcriptionJobId)
                if IsObject(job)
                    this.UpdateTranscriptionProgress(job)
                this.SyncQueueStatusesForRunningJob(this.transcriptionJobId)
            }
            try this.PublishState()
            TypeMateDashboardPostJobSummary()
            return
        }

        jobId := this.transcriptionJobId
        this.transcriptionPid := 0
        this.transcriptionJobId := ""
        if IsObject(this.transcriptionMonitorCallback)
            SetTimer(this.transcriptionMonitorCallback, 0)

        if (jobId = "" || !this.IsValidJobId(jobId))
            return

        job := this.JobById(jobId)
        if !IsObject(job)
            return

        if this.AdoptExistingTranscription(job) {
            TypeMateDashboardPostJobSummary()
            return
        }

        completed := FileExist(this.SonaDonePath(job))
        if completed && !FileExist(this.SonaRawPath(job)) {
            try FileDelete(this.SonaDonePath(job))
            this.SetJobTranscriptionPid(job.id, 0)
            this.SetJobStatus(job.id, "queued", "Нашёл устаревший маркер завершения. Запускаю распознавание заново.")
            this.ScheduleTranscriptionRetry(750)
            TypeMateDashboardPostJobSummary()
            return
        }

        imported := completed && this.SubtitlePathForJob(job) = "" && this.ImportSonaOutput(job)
        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath != "") {
            this.SetJobTranscriptionPid(job.id, 0)
            this.SetJobStatus(job.id, "ready", "")
            this.RunPostTranscriptionPipeline(job)
            AppController.CompletePipelineSession()
            if imported {
                this.NotifyCompletedTranscription(job)
                try {
                    if !IsObject(this.NextTranscriptionJob())
                        TaskNotificationSound.Queue("success")
                }
            }
            jobAfter := this.JobById(job.id)
            if IsObject(jobAfter)
                this.MaybeOfferActiveJobReplacement(jobAfter)
        } else {
            this.SetJobTranscriptionPid(job.id, 0)
            message := completed
                ? this.TranscriptionFailureMessage(job)
                    : this.TranscriptionFailureMessage(job,
                        "Распознавание остановилось до завершения. Подробности в transcript.sona.log.")
            this.SetJobStatus(job.id, "failed", message)
            jobAfterFailure := this.JobById(job.id)
            if IsObject(jobAfterFailure) && this.IsTransientTranscriptionFailure(jobAfterFailure) {
                this.SetJobResumePartial(job.id, this.TranscriptionResumeSecond(job) > 0)
                this.SetJobStatus(job.id, "queued",
                    "Сбой был связан с временной блокировкой progress.json. TypeMate продолжит распознавание автоматически."
                )
            } else {
                TypeMateNotificationShow("Ошибка расшифровки", job.name "`n" message, "error")
                try TaskNotificationSound.Queue("error")
            }
        }

        this.ScheduleTranscriptionRetry(750)
        TypeMateDashboardPostJobSummary()
    }

    static StopActiveTranscription() {
        return this.StopJob(this.activeJobId)
    }



    static StopJob(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        mediaPreparationWasRunning := this.IsMediaPreparationRunning(job.id)
        mediaPreparationStopped := this.StopJobMediaPreparation(job)
        this.StopJobTranscription(job)
        partialSecond := this.TranscriptionResumeSecond(job)
        if (partialSecond > 0)
            this.SetJobResumePartial(job.id, true)
        this.SetJobStatus(job.id, "cancelled", (mediaPreparationWasRunning || mediaPreparationStopped) ?
            "Подготовка медиа остановлена." : (partialSecond > 0
                ? "Распознавание остановлено. Можно продолжить с сохранённого места."
                : "Распознавание остановлено."))
        this.ScheduleTranscriptionRetry(750)
        TypeMateDashboardPostJobSummary()
        return { ok: true, message: (mediaPreparationWasRunning || mediaPreparationStopped) ?
            "Подготовка медиа остановлена." : (partialSecond > 0
                ? "Распознавание остановлено. Можно продолжить."
                : "Распознавание остановлено."), refreshJobs: true }
    }

    static RestartActiveTranscription() {
        return this.RestartJob(this.activeJobId)
    }

    static MaybeOfferActiveJobReplacement(job) {
        if !IsObject(job)
            return false
        currentId := this.activeJobId
        if (currentId = "" || currentId = job.id)
            return false
        current := this.JobById(currentId)
        currentTitle := IsObject(current) ? current.name : currentId
        accept := ThemedDialog.Confirm(
            "Сделать текущей?",
            "Готова расшифровка «" job.name "».`nСейчас текущая: «" currentTitle "».`n`nЗаменить текущую запись?",
            "Сделать текущей",
            "Оставить как есть"
        )
        if !accept
            return false
        this.SetActiveJob(job.id)
        this.PublishState()
        TypeMateDashboardPostJobSummary()
        return true
    }

    static JobCanResume(job) {
        if !IsObject(job)
            return false
        if !(job.status = "cancelled" || job.status = "failed")
            return false
        if this.SubtitlePathForJob(job) != ""
            return false
        return job.status = "cancelled" || this.TranscriptionResumeSecond(job) > 0
    }

    static ResumeJob(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }
        if !this.JobCanResume(job)
            return { ok: false, message: "Нет сохранённого прогресса. Используйте «Распознать заново».", refreshJobs: true }

        this.StopJobMediaPreparation(job)
        this.StopJobTranscription(job)
        resumeSecond := this.TranscriptionResumeSecond(job)
        this.SetJobResumePartial(job.id, resumeSecond > 0)
        this.SetJobStatus(job.id, "queued", resumeSecond > 0
            ? "Продолжаю распознавание с сохранённого фрагмента."
            : "Возобновляю подготовку и распознавание.")
        started := this.StartTranscription(job.id)
        TypeMateDashboardPostJobSummary()
        jobAfter := this.JobById(job.id)
        queued := IsObject(jobAfter) && jobAfter.status = "queued"
        return (started || queued)
            ? { ok: true, message: "Продолжаю распознавание.", refreshJobs: true }
            : { ok: false, message: "Не удалось продолжить распознавание.", refreshJobs: true }
    }

    static PolishActiveTranscript() {
        return this.PolishJobSubtitle(this.activeJobId)
    }



    static RunPostTranscriptionPipeline(job) {
        if !IsObject(job)
            return false
        if (this.SubtitlePathForJob(job) = "")
            return false
        ; Local rules already applied in ImportSonaOutput — unlock VLC/hints immediately.
        ; Manual polish only: Sage ИИ-проверка starts from the dashboard button, not the pipeline.
        this.FinalizePipelinePlayback(job)
        return true
    }

    static NotifyCompletedTranscription(job) {
        TypeMateNotificationShow("Расшифровка готова", job.name "`nЗапись доступна в TypeMate.", "success", 4200)
    }

    static WaitForSageServerReady(job, polishToken, cancelCb, timeoutMs := 300000) {
        deadline := A_TickCount + Max(30000, timeoutMs)
        lastPost := 0
        while (A_TickCount < deadline) {
            if this.ShouldAbortPolishRun(job, polishToken)
                return false
            if TypeMateSageEnsureServerRunning(4000, cancelCb)
                return true
            if this.ShouldAbortPolishRun(job, polishToken)
                return false
            now := A_TickCount
            if (now - lastPost >= 2000) {
                message := this.HasPolishCheckpoint(job) ? "продолжение" : "загрузка модели"
                this.WriteProgress(job, "ready", 1, message, "polish_text")
                this.PublishState()
                try TypeMateDashboardPostJobSummary()
                lastPost := now
            }
            Sleep(250)
        }
        return TypeMateSageEnsureServerRunning(5000, cancelCb)
    }

    static PolishJobSubtitle(jobId, source := "manual") {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "")
            return { ok: false, message: "Готовой расшифровки для этого файла пока нет." }

        if this.IsJobPolishRunning(job)
            return { ok: false, message: "Проверка Sage для этого файла уже выполняется.", refreshJobs: true }

        this.BeginPolishLock(job)
        try {
            polishToken := this.polishActiveToken
            cancelCb := () => JobManager.ShouldAbortPolishRun(job, polishToken)
            TypeMateSageEnsureReady()
            sageReady := TypeMateSageFindInstallation().ready
            if !sageReady
                return { ok: false, message: "Sage ещё не готова. Дождитесь загрузки модели и нажмите «ИИ-проверка» снова.", refreshJobs: true }

            if this.ShouldAbortPolishRun(job, polishToken) {
                if this.IsPolishPauseRequested(job)
                    return { ok: true, message: "ИИ-проверка на паузе до старта. Нажмите «Продолжить».", refreshJobs: true }
                return { ok: false, message: "ИИ-проверка отменена.", refreshJobs: true }
            }

            this.WriteProgress(job, "ready", 1, this.HasPolishCheckpoint(job) ? "продолжение" : "загрузка модели", "polish_text")
            this.PublishState()
            try TypeMateDashboardPostJobSummary()
            if !this.WaitForSageServerReady(job, polishToken, cancelCb) {
                if this.ShouldAbortPolishRun(job, polishToken) {
                    if this.IsPolishPauseRequested(job)
                        return { ok: true, message: "ИИ-проверка на паузе. Нажмите «Продолжить».", refreshJobs: true }
                    return { ok: false, message: "ИИ-проверка отменена.", refreshJobs: true }
                }
                return { ok: false, message: "Не удалось запустить Sage. Повторите «ИИ-проверка».", refreshJobs: true }
            }
            if this.ShouldAbortPolishRun(job, polishToken) {
                if this.IsPolishPauseRequested(job)
                    return { ok: true, message: "ИИ-проверка на паузе. Нажмите «Продолжить».", refreshJobs: true }
                return { ok: false, message: "ИИ-проверка отменена.", refreshJobs: true }
            }
            this.WriteProgress(job, "ready", 1, "подготовка", "polish_text")
            this.PublishState()
            try TypeMateDashboardPostJobSummary()
            original := FileRead(subtitlePath, "UTF-8")
            ; Must be assigned before ByRef pass — otherwise IsSet(reviewGroups) is false inside PolishSrtContent.
            reviewGroups := []
            changedBlocks := 0
            removedBlocks := 0
            paused := false
            polished := this.PolishSrtContent(original, &changedBlocks, &removedBlocks, true, job, &reviewGroups, &paused)
            if paused {
                return { ok: true, message: "ИИ-проверка на паузе. Нажмите «Продолжить», чтобы продолжить с того же места.", refreshJobs: true }
            }
            if this.ShouldAbortPolishRun(job, polishToken) {
                if this.IsPolishPauseRequested(job)
                    return { ok: true, message: "ИИ-проверка на паузе. Нажмите «Продолжить».", refreshJobs: true }
                return { ok: false, message: "ИИ-проверка прервана. Можно запустить снова.", refreshJobs: true }
            }
            if (!FileExist(subtitlePath) || FileRead(subtitlePath, "UTF-8") !== original) {
                this.ClearPolishCheckpoint(job)
                return { ok: false, message: "Во время проверки субтитры изменились. Правки ИИ не применены. Запустите проверку снова.", refreshJobs: true }
            }
            formatChanged := !this.SubtitleContentEqual(original, polished)
            reviewCount := 0
            if IsObject(reviewGroups) {
                for group in reviewGroups {
                    if IsObject(group) && group.HasOwnProp("rows") && IsObject(group.rows)
                        reviewCount += group.rows.Length
                }
            }
            if (changedBlocks = 0 && removedBlocks = 0 && !formatChanged) {
                this.MarkSageCheckDone(job)
                this.SetJobTranscriptPolished(job.id, source)
                this.WriteProgress(job, "ready", 100, "Текст улучшен.", "complete")
                this.SetJobStatus(job.id, "ready", "")
                this.PublishState()
                this.FinalizePipelinePlayback(job.id)
                TypeMateDashboardPostJobSummary()
                if (reviewCount > 0) {
                    this.SavePolishReview(job, reviewGroups)
                    this.ClearPolishCheckpoint(job)
                    message := "ИИ-проверка завершена: предложений модели " reviewCount " (в SRT не записаны)."
                    result := { ok: true, message: message, refreshJobs: true }
                    if (source != "auto") {
                        review := this.LoadPolishReviewView(job)
                        if IsObject(review) {
                            result.textView := review.textView
                            result.message := message " Открыта таблица «Правки ИИ»."
                        }
                    } else {
                        TypeMateNotificationShow("ИИ-проверка", "Есть предложения модели — откройте «Правки ИИ».", "info", 3600)
                    }
                    return result
                }
                this.ClearPolishCheckpoint(job)
                if (source = "auto")
                    TypeMateNotificationShow("ИИ-проверка", "Правок не найдено — текст без изменений.", "success", 3200)
                return { ok: true, message: "ИИ-проверка завершена: правок не найдено.", refreshJobs: true }
            }

            backupPath := this.UniqueBackupPath(subtitlePath, "before-polish")
            FileCopy(subtitlePath, backupPath, false)
            this.WriteProgress(job, "ready", 99, "сохранение", "polish_text")
            if !this.WriteTextAtomic(subtitlePath, polished)
                return { ok: false, message: "Не удалось сохранить улучшенную расшифровку.", refreshJobs: true }
            ; Table shows only Sage sentence rows — never full SRT bak diffs (fillers/rules).
            this.SavePolishReview(job, reviewGroups)
            this.MarkSageCheckDone(job)

            this.SetJobTranscriptPolished(job.id, source)
            this.WriteVSCodeSubtitleReloadRequest(subtitlePath, polished)
            this.FinalizePipelinePlayback(job)
            this.WriteProgress(job, "ready", 100, "Текст улучшен.", "complete")
            this.SetJobStatus(job.id, "ready", "")
            this.PublishState()
            this.ClearPolishCheckpoint(job)
            TypeMateDashboardPostJobSummary()

            message := changedBlocks > 0 ? "ИИ-проверка: изменено реплик " changedBlocks :
                "Субтитры приведены к безопасному формату для VLC"
            if (removedBlocks > 0)
                message .= ", удалено пустых " removedBlocks
            message .= ". Резервная копия: " this.FileName(backupPath) "."

            result := { ok: true, message: message, refreshJobs: true }
            if (source = "auto") {
                TypeMateNotificationShow("ИИ-проверка", "Текст обновлён в VLC и VS Code.", "success", 3600)
                return result
            }
            review := this.LoadPolishReviewView(job)
            if IsObject(review) {
                result.textView := review.textView
                message .= " Открыта таблица «Правки ИИ»."
                result.message := message
            } else {
                result.message := message " Правок для таблицы не найдено."
            }
            return result
        } catch as err {
            AppErrorHandler.Report("JobManager.PolishJobSubtitle", err)
            return { ok: false, message: "Не удалось улучшить расшифровку: " err.Message, refreshJobs: true }
        } finally {
            keepPaused := this.HasPolishCheckpoint(job)
            this.EndPolishLock(job, !keepPaused)
            this.ClearPolishCancel(job.id)
            this.ClearPolishPause(job.id)
            ; Publish after the lock is gone so VS Code state.json matches the dashboard card.
            this.PublishState()
            try TypeMateDashboardPostJobSummary()
        }
    }

    static RestartJob(jobId) {
        if this.IsPlaybackEnhancing(jobId)
            return { ok: false, message: "Сначала дождитесь завершения очистки звука.", refreshJobs: true }
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        this.StopJobMediaPreparation(job)
        this.StopJobTranscription(job)
        if this.IsJobPolishRunning(job)
            this.RequestPolishCancel(jobId)

        subtitlePath := this.SubtitlePathForJob(job)
        if !this.WaitForGeneratedExternalSubtitleSidecarCleanup(job, 1500) {
            return {
                ok: false,
                message: "Не удалось безопасно обновить внешний SRT. Закройте файл в VLC или редакторе и повторите.",
                refreshJobs: true
            }
        }
        this.RemoveGeneratedVlcSubtitleSidecar(job, subtitlePath)
        if (subtitlePath != "") {
            try FileDelete(subtitlePath)
            catch as err {
                return { ok: false, message: "Не удалось удалить прежние субтитры: " err.Message, refreshJobs: true }
            }
        }

        this.ClearPolishCheckpoint(job)
        this.ClearJobTranscriptPolish(job.id)
        this.SetJobStatus(job.id, "queued", "Распознавание запускается заново.")
        this.CleanupJobProgressFiles(job)
        try FileDelete(this.MediaPrepareDonePath(job))
        try FileDelete(this.MediaPrepareScriptPath(job))

        started := this.StartTranscription(job.id)
        TypeMateDashboardPostJobSummary()
        jobAfter := this.JobById(job.id)
        queued := IsObject(jobAfter) && jobAfter.status = "queued"
        return (started || queued)
            ? { ok: true, message: "Распознавание запущено заново.", refreshJobs: true }
            : { ok: false, message: "Не удалось перезапустить распознавание.", refreshJobs: true }
    }

    static DeleteActiveJob() {
        return this.DeleteJob(this.activeJobId)
    }

    static DeleteJob(jobId) {
        if this.IsPlaybackEnhancing(jobId)
            return { ok: false, message: "Сначала дождитесь завершения очистки звука.", refreshJobs: true }
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        this.StopJobTranscription(job)
        this.StopJobMediaPreparation(job)
        this.ReleaseJobPlaybackLocks(job)
        jobDir := this.JobDir(job.id)
        if !DirExist(jobDir)
            return { ok: false, message: "Папка файла не найдена.", refreshJobs: true }

        try {
            this.ArchiveWorkingTranscript(job)
            cleanup := this.CleanupExternalSubtitleSidecarsForJobDelete(job, 1500)
            this.RemoveGeneratedVlcSubtitleSidecar(job)
            try MediaFolderWatcher.IgnoreExistingPath(job.sourcePath)
            this.DeleteJobDirectory(jobDir)
            this.RemoveJobFromPipelineQueue(job.id)
            if (this.activeJobId = job.id) {
                this.activeJobId := this.LatestJobId()
                IniWrite(this.activeJobId, this.SettingsPath(), this.settingsSection, "activeJobId")
            }
            this.PublishState()
            this.ScheduleTranscriptionRetry(750)
            message := "Работа удалена."
            if IsObject(cleanup) && cleanup.HasOwnProp("forced") && cleanup.forced
                message .= " Внешний SRT остался на диске — закройте его в редакторе и удалите вручную, если нужно."
            return { ok: true, message: message, refreshJobs: true }
        } catch as err {
            return { ok: false, message: "Не удалось удалить работу: " err.Message, refreshJobs: true }
        }
    }

    static ReleaseJobPlaybackLocks(job) {
        if !IsObject(job) || !ProcessExist("vlc.exe")
            return false

        try {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            media := snapshot.media
        } catch {
            return false
        }

        mediaPath := ""
        try mediaPath := media.path
        playlistId := ""
        statusPlaylistId := ""
        try playlistId := Trim(media.playlistId)
        try statusPlaylistId := snapshot.status.Has("currentplid")
            ? Trim(snapshot.status["currentplid"])
            : ""
        if (mediaPath = "" || playlistId = "" || statusPlaylistId != playlistId)
            return false

        jobDirKey := this.PathKey(job.dir)
        locked := jobDirKey != "" && this.IsPathUnderDir(jobDirKey, mediaPath)
        if !locked {
            for candidate in [
                job.mediaPath,
                job.HasOwnProp("desktopPreparedPlaybackPath") ? job.desktopPreparedPlaybackPath : "",
                job.HasOwnProp("desktopEnhancedPath") ? job.desktopEnhancedPath : "",
                job.HasOwnProp("vlcLastPlaybackPath") ? job.vlcLastPlaybackPath : "",
            ] {
                if (candidate != "" && this.PathKey(candidate) = this.PathKey(mediaPath)) {
                    locked := true
                    break
                }
            }
        }
        if !locked
            return false

        expectedSnapshot := {
            mediaKey: VlcController.MediaIdentityKey(mediaPath),
            playlistId: playlistId
        }
        if !VlcController.CurrentMediaMatchesSnapshot(expectedSnapshot, 180)
            return false
        try VlcController.SendCommand("pl_stop", 120)
        catch {
        }
        return true
    }

    static DeleteAllJobs() {
        DirCreate(AppPaths.JobsDir())

        if (this.transcriptionJobId != "") {
            runningJob := this.JobById(this.transcriptionJobId)
            if IsObject(runningJob)
                this.StopJobTranscription(runningJob)
        }

        if (this.mediaPreparationJobId != "") {
            runningJob := this.JobById(this.mediaPreparationJobId)
            if IsObject(runningJob)
                this.StopJobMediaPreparation(runningJob)
        }

        deleted := 0
        failed := 0
        total := 0

        loop files AppPaths.JobsDir() "\*", "D" {
            if !this.IsValidJobId(A_LoopFileName)
                continue

            total += 1
            job := this.JobById(A_LoopFileName)
            try {
                if IsObject(job) {
                    this.ArchiveWorkingTranscript(job)
                    this.StopJobTranscription(job)
                    this.StopJobMediaPreparation(job)
                    this.ReleaseJobPlaybackLocks(job)
                    this.CleanupExternalSubtitleSidecarsForJobDelete(job, 1500)
                    this.RemoveGeneratedVlcSubtitleSidecar(job)
                    try MediaFolderWatcher.IgnoreExistingPath(job.sourcePath)
                }
                this.DeleteJobDirectory(A_LoopFileFullPath)
                if IsObject(job)
                    this.RemoveJobFromPipelineQueue(job.id)
                deleted += 1
            } catch {
                failed += 1
            }
        }

        this.activeJobId := failed > 0 ? this.LatestJobId() : ""
        if (failed > 0)
            this.SavePipelineQueueOrder(this.OrderedPipelineJobIds())
        else
            this.SavePipelineQueueOrder([])
        this.transcriptionPid := 0
        this.transcriptionJobId := ""
        this.mediaPreparationPid := 0
        this.mediaPreparationJobId := ""
        if IsObject(this.transcriptionMonitorCallback)
            SetTimer(this.transcriptionMonitorCallback, 0)
        if IsObject(this.mediaPreparationMonitorCallback)
            SetTimer(this.mediaPreparationMonitorCallback, 0)
        IniWrite(this.activeJobId, this.SettingsPath(), this.settingsSection, "activeJobId")
        this.PublishState()

        if (total = 0)
            return { ok: true, message: "Файлы записей уже удалены.", refreshJobs: true }

        if (failed > 0)
            return { ok: false, message: "Удалено файлов: " deleted ". Не удалось удалить: " failed ".", refreshJobs: true }

        return { ok: true, message: "Удалены файлы записей: " deleted ".", refreshJobs: true }
    }

