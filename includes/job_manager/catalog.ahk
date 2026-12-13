    static Jobs() {
        DirCreate(AppPaths.JobsDir())
        jobs := []

        loop files AppPaths.JobsDir() "\*", "D" {
            if !this.IsValidJobId(A_LoopFileName)
                continue

            job := this.JobById(A_LoopFileName)
            if IsObject(job)
                jobs.Push(job)
        }

        this.SortJobsNewestFirst(jobs)
        return jobs
    }

    static JobsForDashboard() {
        occupantId := this.PipelineOccupantJobId()
        if (occupantId != "")
            this.SyncQueueStatusesForRunningJob(occupantId)
        return this.SortJobsForDashboard(this.Jobs())
    }

    static JobIsRunningForDisplay(job) {
        if !IsObject(job)
            return false
        return this.IsJobRunning(job.id)
    }

    static SortJobsForDashboard(jobs) {
        if !IsObject(jobs) || jobs.Length < 2
            return jobs

        active := []
        running := []
        pipeline := []
        other := []

        for job in jobs {
            if !IsObject(job)
                continue
            ; Active ("Текущая") always leads the list; everything else stays under it.
            if (this.activeJobId != "" && job.id = this.activeJobId) {
                active.Push(job)
                continue
            }
            if this.JobIsRunningForDisplay(job) {
                running.Push(job)
                continue
            }
            if this.JobIsPipelineQueueCandidate(job) {
                pipeline.Push(job)
                continue
            }
            other.Push(job)
        }

        pipeline := this.SortJobsByPipelineQueueOrder(pipeline)

        sorted := []
        for job in active
            sorted.Push(job)
        for job in running
            sorted.Push(job)
        for job in pipeline
            sorted.Push(job)
        for job in other
            sorted.Push(job)
        return sorted.Length ? sorted : jobs
    }

    static JobIsPipelineQueueCandidate(job) {
        if !IsObject(job) || this.SubtitlePathForJob(job) != ""
            return false
        if this.JobIsRunningForDisplay(job)
            return false

        rawStatus := job.status != "" ? job.status : "waiting_subtitle"
        if (rawStatus = "failed" || rawStatus = "cancelled" || rawStatus = "ready")
            return false

        return true
    }

    static JobIsPipelineQueueReorderable(job) {
        return this.JobIsPipelineQueueCandidate(job)
    }

    static LoadPipelineQueueOrder() {
        raw := IniRead(this.SettingsPath(), this.settingsSection, "pipelineQueueOrder", "")
        ids := []
        for part in StrSplit(raw, "|") {
            part := Trim(part)
            if (part != "" && this.IsValidJobId(part))
                ids.Push(part)
        }
        return ids
    }

    static SavePipelineQueueOrder(ids) {
        text := ""
        if IsObject(ids) {
            for jobId in ids {
                if (text != "")
                    text .= "|"
                text .= jobId
            }
        }
        IniWrite(text, this.SettingsPath(), this.settingsSection, "pipelineQueueOrder")
        return text
    }

    static AppendJobToPipelineQueue(jobId) {
        if !this.IsValidJobId(jobId)
            return false

        ids := this.LoadPipelineQueueOrder()
        for existingId in ids {
            if (existingId = jobId)
                return false
        }

        ids.Push(jobId)
        this.SavePipelineQueueOrder(ids)
        return true
    }

    static RemoveJobFromPipelineQueue(jobId) {
        if !this.IsValidJobId(jobId)
            return false

        ids := this.LoadPipelineQueueOrder()
        if (ids.Length = 0)
            return false

        kept := []
        removed := false
        for existingId in ids {
            if (existingId = jobId) {
                removed := true
                continue
            }
            kept.Push(existingId)
        }

        if !removed
            return false

        this.SavePipelineQueueOrder(kept)
        return true
    }

    static OrderedPipelineJobIds() {
        ordered := []
        seen := Map()

        for jobId in this.LoadPipelineQueueOrder() {
            job := this.JobById(jobId)
            if !IsObject(job) || !this.JobIsPipelineQueueCandidate(job)
                continue
            ordered.Push(jobId)
            seen[jobId] := true
        }

        for job in this.Jobs() {
            if seen.Has(job.id) || !this.JobIsPipelineQueueCandidate(job)
                continue
            ordered.Push(job.id)
            seen[job.id] := true
        }

        return ordered
    }

    static SortJobsByPipelineQueueOrder(jobs) {
        if !IsObject(jobs) || jobs.Length < 2
            return jobs

        rank := Map()
        index := 1
        for jobId in this.OrderedPipelineJobIds() {
            rank[jobId] := index
            index += 1
        }
        fallbackRank := index

        count := jobs.Length
        loop count - 1 {
            i := A_Index
            j := i + 1
            while (j <= count) {
                leftRank := rank.Has(jobs[i].id) ? rank[jobs[i].id] : fallbackRank
                rightRank := rank.Has(jobs[j].id) ? rank[jobs[j].id] : fallbackRank
                swap := leftRank > rightRank
                if !swap && leftRank = rightRank
                    swap := StrCompare(jobs[j].id, jobs[i].id) > 0
                if swap {
                    temp := jobs[i]
                    jobs[i] := jobs[j]
                    jobs[j] := temp
                }
                j += 1
            }
        }
        return jobs
    }

    static SetPipelineQueueOrder(orderListText) {
        ids := []
        for part in StrSplit(orderListText, ",") {
            part := Trim(part)
            if (part != "" && this.IsValidJobId(part))
                ids.Push(part)
        }
        if (ids.Length = 0)
            return { ok: false, message: "Не удалось понять новый порядок очереди.", refreshJobs: true }

        normalized := []
        seen := Map()
        for jobId in ids {
            job := this.JobById(jobId)
            if !IsObject(job) || !this.JobIsPipelineQueueReorderable(job)
                continue
            if seen.Has(jobId)
                continue
            seen[jobId] := true
            normalized.Push(jobId)
        }

        for jobId in this.OrderedPipelineJobIds() {
            if seen.Has(jobId)
                continue
            job := this.JobById(jobId)
            if !IsObject(job) || !this.JobIsPipelineQueueReorderable(job)
                continue
            seen[jobId] := true
            normalized.Push(jobId)
        }

        if (normalized.Length = 0)
            return { ok: false, message: "В очереди нет файлов, которые можно переставить.", refreshJobs: true }

        this.SavePipelineQueueOrder(normalized)
        this.ScheduleTranscriptionRetry(750)
        TypeMateDashboardPostJobSummary()
        return { ok: true, message: "Порядок очереди обновлен.", refreshJobs: true }
    }

    static SortJobsNewestFirst(jobs) {
        count := jobs.Length
        if (count < 2)
            return jobs

        loop count - 1 {
            i := A_Index
            j := i + 1
            while (j <= count) {
                if (StrCompare(jobs[j].id, jobs[i].id) > 0) {
                    temp := jobs[i]
                    jobs[i] := jobs[j]
                    jobs[j] := temp
                }
                j += 1
            }
        }
        return jobs
    }

    static IsActiveJobPath(path) {
        jobDir := this.ActiveJobDir()
        if (jobDir = "" || path = "")
            return false

        prefix := StrLower(RTrim(jobDir, "\") "\")
        return SubStr(StrLower(path), 1, StrLen(prefix)) = prefix
    }

    static HasJobForSourcePath(sourcePath) {
        return this.FindJobIdForSourcePath(sourcePath) != ""
    }

    static FindJobIdForSourcePath(sourcePath) {
        sourceKey := this.PathKey(sourcePath)
        if (sourceKey = "")
            return ""

        DirCreate(AppPaths.JobsDir())
        foundId := ""
        loop files AppPaths.JobsDir() "\*", "D" {
            if !this.IsValidJobId(A_LoopFileName)
                continue

            infoPath := this.JobInfoPath(A_LoopFileName)
            storedSource := IniRead(infoPath, "Job", "sourcePath", "")
            storedMedia := IniRead(infoPath, "Job", "mediaPath", "")
            if (this.PathKey(storedSource) = sourceKey || this.PathKey(storedMedia) = sourceKey) {
                if (foundId = "" || StrCompare(A_LoopFileName, foundId) > 0)
                    foundId := A_LoopFileName
            }
        }

        return foundId
    }

    static Summary() {
        job := this.ActiveJob()
        if !IsObject(job) {
            return {
                hasActive: false,
                title: "Нет выбранного файла",
                description: "Нажмите «Добавить запись», выберите аудио или видео клиента, и TypeMate подготовит подсказки.",
                state: "Нет файла",
                jobDir: "",
                mediaPath: "",
                preparedPlaybackPath: "",
                desktopPreparedPlaybackPath: "",
                playbackPath: "",
                enhancedAudioPath: "",
                enhancedPlaybackPath: "",
                desktopEnhancedPath: "",
                vlcLastPlaybackPath: "",
                hasEnhancedAudio: false,
                subtitlePath: "",
                subtitleRevision: "",
                progressVisible: false,
                progressMode: "idle",
                progressPercent: 0,
                progressText: "",
                progressPhase: "",
                polishRunning: false,
                polishPaused: false,
                sageCheckDone: false,
                needsAiCheck: false,
                transcriptPolished: false,
                transcriptPolishedAt: "",
                hasPolishReview: false,
                hasSageCorrections: false,
                canStop: false,
                canRestart: false,
                canDelete: false
            }
        }

        return this.SummaryForJob(job)
    }

    static IsPlaybackEnhancing(jobId) {
        return IsSet(MediaActions) && MediaActions.activeJobId = jobId
    }

    static SummaryForJob(job) {
        subtitlePath := this.SubtitlePathForJob(job)
        hasSubtitle := subtitlePath != ""
        status := hasSubtitle ? "ready" : (job.status != "" ? job.status : "waiting_subtitle")
        displayStatus := this.JobDisplayStatus(job, status, hasSubtitle)
        transcriptPolished := this.IsJobTranscriptPolished(job, hasSubtitle)
        description := this.StatusDescription(status, job.message, hasSubtitle, transcriptPolished)
        progress := this.ProgressSummary(job, displayStatus, hasSubtitle, transcriptPolished)
        enhancedAudioPath := this.EnhancedAudioPath(job)
        enhancedPlaybackPath := this.EnhancedPlaybackPath(job)
        enhancing := this.IsPlaybackEnhancing(job.id)
        preparedPlaybackPath := this.PreparedPlaybackPath(job)
        desktopPreparedPlaybackPath := this.DesktopPreparedPlaybackPath(job)
        desktopEnhancedPath := this.DesktopEnhancedPath(job)
        playbackPath := this.JobPlaybackPath(job)
        ; Dashboard list must stay cheap — full SHA256 is for sidecar ownership, not refresh.
        subtitleRevision := hasSubtitle ? this.SubtitleFileRevisionLite(subtitlePath) : ""

        polishRunning := this.IsJobPolishRunning(job)
        polishPaused := this.IsJobPolishPaused(job)
        ; Keep flags aligned with progress.json when pause was written before the lock cleared.
        if polishRunning && progress.phase = "polish_paused" {
            polishRunning := false
            polishPaused := true
        }
        hasSageCorrections := this.JobHasSageCorrections(job, hasSubtitle)
        sageCheckDone := this.IsSageCheckDone(job)
        needsAiCheck := hasSubtitle && !polishRunning && !polishPaused && !sageCheckDone
        state := polishRunning
            ? "ИИ-проверка"
            : (polishPaused
                ? "ИИ-проверка на паузе"
                : this.ProgressStateLabel(displayStatus, progress))

        return {
            hasActive: true,
            title: job.name,
            description: description,
            state: state,
            jobDir: job.dir,
            mediaPath: job.mediaPath,
            preparedPlaybackPath: preparedPlaybackPath,
            desktopPreparedPlaybackPath: desktopPreparedPlaybackPath,
            playbackPath: playbackPath,
            enhancedAudioPath: enhancedAudioPath,
            enhancedPlaybackPath: enhancedPlaybackPath,
            desktopEnhancedPath: desktopEnhancedPath,
            vlcLastPlaybackPath: job.HasOwnProp("vlcLastPlaybackPath") ? job.vlcLastPlaybackPath : "",
            hasEnhancedAudio: enhancedAudioPath != "" && FileExist(enhancedAudioPath),
            subtitlePath: subtitlePath,
            subtitleRevision: subtitleRevision,
            progressVisible: progress.visible,
            progressMode: progress.mode,
            progressPercent: progress.percent,
            progressText: progress.text,
            progressPhase: progress.phase,
            polishRunning: polishRunning,
            polishPaused: polishPaused,
            sageCheckDone: sageCheckDone,
            needsAiCheck: needsAiCheck,
            transcriptPolished: transcriptPolished,
            transcriptPolishedAt: transcriptPolished ? this.JobTranscriptPolishedAt(job) : "",
            hasPolishReview: this.JobHasPolishReview(job, hasSubtitle),
            hasSageCorrections: hasSageCorrections,
            canStop: (status = "transcribing" || status = "queued" || this.IsJobRunning(job.id)),
            enhancingPlayback: enhancing,
            canRestart: !enhancing,
            canDelete: !enhancing
        }
    }

    static JobHasPolishReview(job, hasSubtitle := false) {
        if !IsObject(job) || !hasSubtitle
            return false
        return this.HasPolishReview(job)
    }

    static JobHasSageCorrections(job, hasSubtitle := false) {
        if !IsObject(job) || !hasSubtitle
            return false
        return this.PolishReviewHasRows(job)
    }

    static SubtitleFileRevisionLite(path) {
        if (path = "" || !FileExist(path))
            return ""
        try {
            size := FileGetSize(path)
            mtime := FileGetTime(path, "M")
            return mtime "-" size
        } catch {
            return ""
        }
    }

    static JobSummariesJson() {
        jobs := this.JobsForDashboard()
        json := "["
        for index, job in jobs {
            if (index > 1)
                json .= ","
            json .= this.JobSummaryJson(job)
        }
        json .= "]"
        return json
    }

    static JobMediaDurationJson(job) {
        seconds := IsObject(job) ? this.JobMediaDuration(job.id) : 0
        if !IsNumber(seconds) || seconds < 0
            return 0
        return Round(seconds)
    }

    static JobSummaryJson(job) {
        summary := this.SummaryForJob(job)
        return "{"
        . '"id":"' this.JsonEscape(job.id) '",'
        . '"name":"' this.JsonEscape(job.name) '",'
        . '"dir":"' this.JsonEscape(job.dir) '",'
        . '"sourcePath":"' this.JsonEscape(job.sourcePath) '",'
        . '"mediaPath":"' this.JsonEscape(job.mediaPath) '",'
        . '"preparedPlaybackPath":"' this.JsonEscape(summary.preparedPlaybackPath) '",'
        . '"desktopPreparedPlaybackPath":"' this.JsonEscape(summary.desktopPreparedPlaybackPath) '",'
        . '"playbackPath":"' this.JsonEscape(summary.playbackPath) '",'
        . '"enhancedAudioPath":"' this.JsonEscape(summary.enhancedAudioPath) '",'
        . '"enhancedPlaybackPath":"' this.JsonEscape(summary.enhancedPlaybackPath) '",'
        . '"desktopEnhancedPath":"' this.JsonEscape(summary.desktopEnhancedPath) '",'
        . '"vlcLastPlaybackPath":"' this.JsonEscape(summary.vlcLastPlaybackPath) '",'
        . '"hasEnhancedAudio":' (summary.hasEnhancedAudio ? "true" : "false") ","
        . '"enhancingPlayback":' (summary.enhancingPlayback ? "true" : "false") ","
        . '"mediaFileName":"' this.JsonEscape(this.FileName(job.mediaPath)) '",'
        . '"mediaBaseName":"' this.JsonEscape(job.mediaBaseName) '",'
        . '"mediaKind":"' this.JsonEscape(this.JobMediaKind(job)) '",'
        . '"previewUrl":"' this.JsonEscape(this.JobPreviewUrl(job)) '",'
        . '"topic":"' this.JsonEscape(job.topic) '",'
        . '"transcriptionPrompt":"' this.JsonEscape(job.transcriptionPrompt) '",'
        . '"subtitlePath":"' this.JsonEscape(summary.subtitlePath) '",'
        . '"workingTranscriptPath":"' this.JsonEscape(this.WorkingTranscriptPath(job, false)) '",'
        . '"subtitleRevision":"' this.JsonEscape(summary.subtitleRevision) '",'
        . '"hasSubtitle":' (summary.subtitlePath != "" ? "true" : "false") ","
        . '"state":"' this.JsonEscape(summary.state) '",'
        . '"status":"' this.JsonEscape(this.JobEffectiveStatus(job, summary.subtitlePath != "")) '",'
        . '"description":"' this.JsonEscape(summary.description) '",'
        . '"progressVisible":' (summary.progressVisible ? "true" : "false") ","
        . '"progressMode":"' this.JsonEscape(summary.progressMode) '",'
        . '"progressPercent":' summary.progressPercent ","
        . '"progressText":"' this.JsonEscape(summary.progressText) '",'
        . '"progressPhase":"' this.JsonEscape(summary.progressPhase) '",'
        . '"polishRunning":' (summary.polishRunning ? "true" : "false") ","
        . '"polishPaused":' (summary.polishPaused ? "true" : "false") ","
        . '"sageCheckDone":' (summary.sageCheckDone ? "true" : "false") ","
        . '"needsAiCheck":' (summary.needsAiCheck ? "true" : "false") ","
        . '"transcriptPolished":' (summary.transcriptPolished ? "true" : "false") ","
        . '"transcriptPolishedAt":"' this.JsonEscape(summary.transcriptPolishedAt) '",'
        . '"hasPolishReview":' (summary.hasPolishReview ? "true" : "false") ","
        . '"hasSageCorrections":' (summary.hasSageCorrections ? "true" : "false") ","
        . '"createdAt":"' this.JsonEscape(job.createdAt) '",'
        . '"mediaDurationSeconds":' this.JobMediaDurationJson(job) ","
        . '"isActive":' (job.id = this.activeJobId ? "true" : "false") ","
        . '"canReorderQueue":' (this.JobIsPipelineQueueReorderable(job) ? "true" : "false") ","
        . '"isRunning":' (this.IsJobRunning(job.id) ? "true" : "false") ","
        . '"canStop":' (summary.canStop ? "true" : "false") ","
        . '"canRestart":' (summary.canRestart ? "true" : "false") ","
        . '"canResume":' (this.JobCanResume(job) ? "true" : "false") ","
        . '"canDelete":' (summary.canDelete ? "true" : "false")
        . "}"
    }

    static IsJobTranscriptPolished(job, hasSubtitle := false) {
        if !IsObject(job) || !hasSubtitle
            return false
        if (job.HasOwnProp("transcriptPolishedAt") && job.transcriptPolishedAt != "")
            return true

        if this.IsValidJobId(job.id) {
            polishedAt := IniRead(this.JobInfoPath(job.id), "Job", "transcriptPolishedAt", "")
            return polishedAt != ""
        }

        return false
    }

    static JobTranscriptPolishedAt(job) {
        if !IsObject(job)
            return ""
        if (job.HasOwnProp("transcriptPolishedAt") && job.transcriptPolishedAt != "")
            return job.transcriptPolishedAt
        return ""
    }

    static IsJobAutocompleteReady(job) {
        if !IsObject(job)
            return false
        ; Hints/VLC follow the SRT as soon as local import finishes — Sage can catch up later.
        return this.SubtitlePathForJob(job) != ""
    }

    static JobEffectiveStatus(job, hasSubtitle := false) {
        if hasSubtitle
            return "ready"
        status := job.status != "" ? job.status : "waiting_subtitle"
        return this.JobDisplayStatus(job, status, hasSubtitle)
    }

    static PipelineQueueIndex(jobId) {
        index := 0
        for id in this.OrderedPipelineJobIds() {
            index += 1
            if (id = jobId)
                return index
        }

        for job in this.Jobs() {
            if (job.id = jobId)
                return 9998
        }
        return 9999
    }

    static PipelineOccupantJobId() {
        if (this.mediaPreparationJobId != "" && this.mediaPreparationPid && ProcessExist(this.mediaPreparationPid))
            return this.mediaPreparationJobId
        if (this.transcriptionJobId != "" && this.transcriptionPid && ProcessExist(this.transcriptionPid))
            return this.transcriptionJobId

        for job in this.Jobs() {
            if this.IsJobRunning(job.id)
                return job.id
        }

        for jobId in this.OrderedPipelineJobIds() {
            job := this.JobById(jobId)
            if !IsObject(job) || this.SubtitlePathForJob(job) != ""
                continue

            status := job.status != "" ? job.status : "waiting_subtitle"
            if (status = "installing_vibe" || status = "downloading_model")
                return job.id

            if (status = "transcribing") {
                if this.IsJobRunning(job.id)
                    return job.id
                continue
            }

        }
        return ""
    }

    static JobIsWaitingInPipeline(job) {
        if !IsObject(job) || job.status = "failed" || job.status = "cancelled" || this.SubtitlePathForJob(job) != ""
            return false
        if this.JobIsActivelyProcessing(job)
            return false

        occupantId := this.PipelineOccupantJobId()
        if (occupantId = "" || occupantId = job.id)
            return false

        return this.PipelineQueueIndex(job.id) > this.PipelineQueueIndex(occupantId)
    }

    static JobIsActivelyProcessing(job) {
        if !IsObject(job)
            return false
        return this.IsJobRunning(job.id)
    }

    static JobDisplayStatus(job, status, hasSubtitle := false) {
        if hasSubtitle
            return "ready"
        if this.JobIsWaitingInPipeline(job)
            return "queued"
        if this.JobIsActivelyProcessing(job)
            return status != "" ? status : "transcribing"

        switch status {
            case "installing_vibe", "downloading_model", "failed", "cancelled":
                return status
            case "queued", "transcribing", "waiting_subtitle":
                return "queued"
            default:
                return status != "" ? status : "waiting_subtitle"
        }
    }

    static QueuedStatusMessage() {
        if this.mediaPreparationPid && ProcessExist(this.mediaPreparationPid)
            return "Сейчас готовится другой файл."
        if this.transcriptionPid && ProcessExist(this.transcriptionPid)
            return "Сейчас распознается другой файл."
        return "Ждет своей очереди. Расшифровка продолжится автоматически."
    }

    static SyncQueueStatusesForRunningJob(runningJobId) {
        if !this.IsValidJobId(runningJobId)
            return

        message := this.QueuedStatusMessage()
        for job in this.Jobs() {
            if !IsObject(job) || job.id = runningJobId
                continue
            if (this.SubtitlePathForJob(job) != "")
                continue
            if this.JobIsActivelyProcessing(job)
                continue

            rawStatus := job.status != "" ? job.status : "waiting_subtitle"
            if (rawStatus = "transcribing" || rawStatus = "waiting_subtitle" || rawStatus = "queued"
                || rawStatus = "installing_vibe" || rawStatus = "downloading_model") {
                if (job.status != "queued" || job.message != message)
                    this.SetJobStatus(job.id, "queued", message)
            }
        }
    }

