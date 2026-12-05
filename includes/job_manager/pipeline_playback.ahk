    static FinalizePipelinePlayback(jobOrId) {
        jobId := IsObject(jobOrId) ? jobOrId.id : jobOrId
        job := this.JobById(jobId)
        if !IsObject(job) || !this.IsJobAutocompleteReady(job)
            return false

        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "")
            return false

        this.SyncSubtitleSidecars(job, subtitlePath)
        this.RemoveGeneratedSourceSubtitleSidecar(job, subtitlePath)
        playbackPath := this.VlcEnhancedPlaybackPath(job)
        if (playbackPath != "")
            VlcController.WaitForMediaFileReady(playbackPath)
        try {
            finalized := AppController.FinalizePipelineVlcPlayback(job)
            if !finalized || AppController.NeedsPipelineVlcSwitch(job)
                AppController.SchedulePipelineVlcPlaybackFinalize(job.id)
        }
        TypeMateScheduleActiveSubtitleLoad()
        return true
    }

    static ExportJobToDesktop(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job) || (subtitlePath := this.SubtitlePathForJob(job)) = ""
            return { ok: false, message: "Сначала дождитесь готовой расшифровки." }

        mediaPath := this.ExportEnhancedPlaybackToDesktop(job)
        if (mediaPath = "")
            mediaPath := this.ExportPreparedPlaybackToDesktop(job)
        if (mediaPath = "")
            return { ok: false, message: "Не удалось скопировать медиа на рабочий стол." }

        subtitlesReady := this.SyncSubtitleSidecarForMedia(job, mediaPath, subtitlePath, true) != ""
        this.PublishState()
        message := subtitlesReady
            ? "Запись и SRT на рабочем столе. " this.FileName(mediaPath)
            : "Медиа доступно на рабочем столе. Сохранить SRT рядом с ним не удалось."
        return { ok: subtitlesReady, message: message, refreshJobs: true }
    }

    static PipelinePreparedExportSourcePath(job) {
        if !IsObject(job) || !this.MediaPreparationNeedsVideoConversion(job)
            return ""

        playbackPath := this.PreparedPlaybackPath(job)
        if (playbackPath != "" && FileExist(playbackPath) && this.PathKey(playbackPath) != this.PathKey(job.mediaPath))
            return playbackPath

        return ""
    }

    static PipelineEnhancedExportSourcePath(job) {
        if !IsObject(job) || !this.IsEnhanceAudioEnabledForJob(job)
            return ""

        playbackPath := this.EnhancedPlaybackPath(job)
        if (playbackPath != "" && FileExist(playbackPath))
            return playbackPath

        if !this.IsVideoPath(job.mediaPath) {
            audioPath := this.EnhancedAudioPath(job)
            if this.EnhancedOutputReady(job, audioPath, "enhance_audio") && FileExist(audioPath)
                return audioPath
        }

        return ""
    }

    static DesktopPreparedPlaybackPath(job) {
        if !IsObject(job)
            return ""

        if job.HasOwnProp("desktopPreparedPlaybackPath") && job.desktopPreparedPlaybackPath != ""
            return job.desktopPreparedPlaybackPath

        if !this.IsValidJobId(job.id)
            return ""

        return IniRead(this.JobInfoPath(job.id), "Job", "desktopPreparedPlaybackPath", "")
    }

    static DesktopEnhancedPath(job) {
        if !IsObject(job)
            return ""

        if job.HasOwnProp("desktopEnhancedPath") && job.desktopEnhancedPath != ""
            return job.desktopEnhancedPath

        if !this.IsValidJobId(job.id)
            return ""

        return IniRead(this.JobInfoPath(job.id), "Job", "desktopEnhancedPath", "")
    }

    static SetJobDesktopPlaybackPath(jobId, key, path) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId)) || key = ""
            return false

        IniWrite(path, this.JobInfoPath(jobId), "Job", key)
        return true
    }

    static SetJobDesktopPreparedPlaybackPath(jobId, path) {
        return this.SetJobDesktopPlaybackPath(jobId, "desktopPreparedPlaybackPath", path)
    }

    static SetJobDesktopEnhancedPath(jobId, path) {
        return this.SetJobDesktopPlaybackPath(jobId, "desktopEnhancedPath", path)
    }

    static CopyPipelinePlaybackToDesktop(job, sourcePath, existingPath, suffix, outputExt, iniKey, errorContext) {
        if !IsObject(job) || sourcePath = "" || !FileExist(sourcePath)
            return ""

        if (outputExt = "")
            outputExt := "mp4"

        if (existingPath != "" && this.IsDesktopMediaPath(existingPath) && FileExist(existingPath)) {
            try {
                if (FileGetSize(sourcePath) = FileGetSize(existingPath)
                    && FileGetTime(sourcePath, "M") = FileGetTime(existingPath, "M"))
                    return existingPath
            }
        }

        namingPath := job.sourcePath != "" ? job.sourcePath : sourcePath
        destPath := MediaActions.DesktopOutputPath(namingPath, suffix, outputExt)
        temporaryPath := A_Desktop "\.typemate-export-" A_TickCount "-" Random(100000, 999999) ".tmp"
        try {
            FileCopy(sourcePath, temporaryPath, false)
            FileMove(temporaryPath, destPath, false)
        } catch as err {
            AppErrorHandler.Report(errorContext ": " destPath, err)
            return ""
        } finally {
            if FileExist(temporaryPath)
                try FileDelete(temporaryPath)
        }

        try MediaFolderWatcher.IgnoreExistingPath(destPath)
        this.SetJobDesktopPlaybackPath(job.id, iniKey, destPath)
        return destPath
    }

    static ExportPreparedPlaybackToDesktop(job) {
        if !IsObject(job)
            return ""

        sourcePath := this.PipelinePreparedExportSourcePath(job)
        if (sourcePath = "") {
            if this.IsDesktopMediaPath(job.sourcePath) && this.SourceMatchesStoredMedia(job, job.sourcePath)
                return job.sourcePath
            sourcePath := job.mediaPath
        }
        if (sourcePath = "")
            return ""

        SplitPath(sourcePath, , , &ext)
        return this.CopyPipelinePlaybackToDesktop(job, sourcePath, this.DesktopPreparedPlaybackPath(job), "", ext,
            "desktopPreparedPlaybackPath", "JobManager.ExportPreparedPlaybackToDesktop")
    }

    static ExportEnhancedPlaybackToDesktop(job) {
        if !IsObject(job)
            return ""

        sourcePath := this.PipelineEnhancedExportSourcePath(job)
        if (sourcePath = "")
            return ""

        SplitPath(sourcePath, , , &ext)
        destExt := ext != "" ? ext : "mp4"
        return this.CopyPipelinePlaybackToDesktop(job, sourcePath, this.DesktopEnhancedPath(job), "_enhanced", destExt,
            "desktopEnhancedPath", "JobManager.ExportEnhancedPlaybackToDesktop")
    }

    static PreferredVlcEnhancedPlaybackPath(job) {
        if !IsObject(job)
            return ""

        return this.VlcEnhancedPlaybackPath(job)
    }

    static VlcEnhancedPlaybackPath(job) {
        if !IsObject(job)
            return ""

        playbackPath := this.EnhancedPlaybackPath(job)
        if (playbackPath != "" && FileExist(playbackPath))
            return playbackPath

        desktopPath := this.DesktopEnhancedPath(job)
        if (desktopPath != "" && FileExist(desktopPath))
            return desktopPath

        return ""
    }

    static SubtitleSyncMediaPaths(job) {
        paths := []
        seen := Map()
        if !IsObject(job)
            return paths

        jobDirKey := this.PathKey(job.dir)
        for mediaPath in [
            job.mediaPath,
            this.PreparedPlaybackPath(job),
            this.EnhancedPlaybackPath(job),
            this.EnhancedAudioPath(job),
        ] {
            key := this.PathKey(mediaPath)
            if (key = "" || seen.Has(key))
                continue
            if !this.IsPathUnderDir(jobDirKey, mediaPath)
                continue

            seen[key] := true
            paths.Push(mediaPath)
        }

        return paths
    }

    static NeedsPipelinePlaybackFinalize(job) {
        if !IsObject(job) || !this.IsJobAutocompleteReady(job)
            return false
        if this.SubtitlePathForJob(job) = ""
            return false

        return AppController.NeedsPipelineVlcSwitch(job)
    }

    static RecoverPipelinePlaybackFinalization() {
        recovered := false
        for job in this.Jobs() {
            if !this.NeedsPipelinePlaybackFinalize(job)
                continue
            if this.FinalizePipelinePlayback(job)
                recovered := true
        }
        return recovered
    }
