    static PublishState() {
        try {
            this.PublishStateCore()
        } catch as err {
            AppErrorHandler.Report("JobManager.PublishState", err)
        }
    }

    static PublishStateCore() {
        try DashboardTaskbarHost.Refresh()

        DirCreate(AppPaths.UserDataDir())
        job := this.ActiveJob()
        stateHeader := "{"
            . '"version":2,'
            . '"updatedAt":"' this.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '",'
            . '"executablePath":"' this.JsonEscape(A_IsCompiled ? A_ScriptFullPath : "") '",'
            . '"processId":' DllCall("GetCurrentProcessId", "UInt") ","
            . '"backgroundTasks":' this.BackgroundTasksJson() ","

        if !IsObject(job) {
            json := stateHeader
                . '"activeJobId":"",'
                . '"hasActive":false,'
                . '"job":null,'
                . '"jobs":' this.JobSummariesJson()
                . "}"
            return this.WriteStateJson(json)
        }

        subtitlePath := this.ActiveSubtitlePath()
        hasSubtitle := subtitlePath != ""
        subtitleRevision := hasSubtitle ? this.SubtitleFileRevision(subtitlePath) : ""
        status := hasSubtitle ? "ready" : (job.status != "" ? job.status : "waiting_subtitle")
        transcriptPolished := this.IsJobTranscriptPolished(job, hasSubtitle)
        progress := this.ProgressSummary(job, status, hasSubtitle, transcriptPolished)

        json := stateHeader
            . '"activeJobId":"' this.JsonEscape(job.id) '",'
            . '"hasActive":true,'
            . '"job":{'
            . '"id":"' this.JsonEscape(job.id) '",'
            . '"name":"' this.JsonEscape(job.name) '",'
            . '"dir":"' this.JsonEscape(job.dir) '",'
            . '"sourcePath":"' this.JsonEscape(job.sourcePath) '",'
            . '"mediaPath":"' this.JsonEscape(job.mediaPath) '",'
            . '"preparedPlaybackPath":"' this.JsonEscape(this.PreparedPlaybackPath(job)) '",'
            . '"desktopPreparedPlaybackPath":"' this.JsonEscape(this.DesktopPreparedPlaybackPath(job)) '",'
            . '"playbackPath":"' this.JsonEscape(this.JobPlaybackPath(job)) '",'
            . '"enhancedAudioPath":"' this.JsonEscape(this.EnhancedAudioPath(job)) '",'
            . '"enhancedPlaybackPath":"' this.JsonEscape(this.EnhancedPlaybackPath(job)) '",'
            . '"desktopEnhancedPath":"' this.JsonEscape(this.DesktopEnhancedPath(job)) '",'
            . '"vlcLastPlaybackPath":"' this.JsonEscape(job.HasOwnProp("vlcLastPlaybackPath") ? job.vlcLastPlaybackPath : "") '",'
            . '"hasEnhancedAudio":' (this.HasEnhancedAudio(job) ? "true" : "false") ","
            . '"mediaBaseName":"' this.JsonEscape(job.mediaBaseName) '",'
            . '"topic":"' this.JsonEscape(job.topic) '",'
            . '"transcriptionPrompt":"' this.JsonEscape(job.transcriptionPrompt) '",'
            . '"subtitlePath":"' this.JsonEscape(subtitlePath) '",'
            . '"workingTranscriptPath":"' this.JsonEscape(this.WorkingTranscriptPath(job, false)) '",'
            . '"subtitleRevision":"' this.JsonEscape(subtitleRevision) '",'
            . '"hasSubtitle":' (hasSubtitle ? "true" : "false") ","
            . '"status":"' this.JsonEscape(status) '",'
            . '"message":"' this.JsonEscape(job.message) '",'
            . '"progressMode":"' this.JsonEscape(progress.mode) '",'
            . '"progressPercent":' progress.percent ","
            . '"progressText":"' this.JsonEscape(progress.text) '",'
            . '"progressPhase":"' this.JsonEscape(AppUtil.ObjectField(progress, "phase", "")) '",'
            . '"transcriptPolished":' (transcriptPolished ? "true" : "false") ","
            . '"transcriptPolishedAt":"' this.JsonEscape(transcriptPolished ? this.JobTranscriptPolishedAt(job) : "") '",'
            . '"createdAt":"' this.JsonEscape(job.createdAt) '"'
            . "}"
            . ',"jobs":' this.JobSummariesJson()
            . "}"

        return this.WriteStateJson(json)
    }

    static BackgroundTasksJson() {
        progress := Map()
        if MediaActions.activePid
            progress["media"] := MediaActions.ProgressSummary()
        if VibeSetup.installPid || VibeSetup.modelDownloadPid
            progress["recognition"] := VibeSetup.ProgressSummary()
        if DeepFilterSetup.downloadPid
            progress["deepfilter"] := DeepFilterSetup.ProgressSummary()
        if SageSetup.setupPid
            progress["sage"] := SageSetup.ProgressSummary()
        if IsObject(AppUpdate.progress) {
            if AppUpdate.operation = "Wait"
                progress["update-wait"] := AppUpdate.progress
            else if AppUpdate.workerPid && ProcessExist(AppUpdate.workerPid)
                progress["update"] := AppUpdate.progress
        }

        json := ""
        for id, task in progress {
            if !task.visible || task.mode != "running"
                continue
            json .= (json = "" ? "" : ",") '{"id":"' id '",'
                . (id = "update" ? '"workerPid":' AppUpdate.workerPid "," : "")
                . (id = "update-wait" ? '"queued":true,' : "")
                . '"title":"' this.JsonEscape(task.title) '",'
                . '"text":"' this.JsonEscape(AppUtil.ObjectField(task, "detail", task.text)) '",'
                . '"percent":' task.percent "}"
        }
        return "[" json "]"
    }

    static WriteStateJson(json) {
        return this.WriteTextAtomic(this.StatePath(), json)
    }

    static WriteTextAtomic(path, text, encoding := "UTF-8") {
        return AppUtil.WriteTextAtomic(path, text, encoding, 10)
    }

    static StatePath() {
        return AppPaths.UserDataFile("state.json")
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static PathKey(path) {
        return AppUtil.PathKey(path)
    }

    static FileName(path) {
        return AppUtil.FileName(path)
    }

    static UniqueBackupPath(path, label) {
        basePath := path "." label "." FormatTime(A_Now, "yyyyMMdd-HHmmss") ".bak"
        candidate := basePath
        index := 2
        while FileExist(candidate) {
            candidate := basePath "." index
            index += 1
        }
        return candidate
    }

    static EscapePowerShellSingleQuoted(value) {
        return AppUtil.EscapePowerShellSingleQuoted(value)
    }

    static MakeJobId(nameNoExt) {
        baseId := FormatTime(A_Now, "yyyyMMdd-HHmmss")
        jobId := baseId
        index := 2
        while DirExist(this.JobDir(jobId)) || DirExist(this.WorkingTranscriptDirectory(jobId)) {
            jobId := baseId "-" index
            index += 1
        }
        return jobId
    }

    static LatestJobId() {
        DirCreate(AppPaths.JobsDir())
        latestId := ""
        latestTime := ""

        loop files AppPaths.JobsDir() "\*", "D" {
            if !this.IsValidJobId(A_LoopFileName)
                continue

            modified := A_LoopFileTimeModified
            if (latestId = "" || modified > latestTime) {
                latestId := A_LoopFileName
                latestTime := modified
            }
        }

        return latestId
    }

    static IsValidJobId(id) {
        return RegExMatch(id, "^\d{8}-\d{6}(?:-\d+)?$")
    }

    static JobDir(jobId) {
        return AppPaths.JobsDir() "\" jobId
    }

    static JobInfoPath(jobId) {
        return this.JobDir(jobId) "\job.ini"
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }

    static JsonStringArray(values) {
        json := "["
        if IsObject(values) {
            for index, value in values {
                if (index > 1)
                    json .= ","
                json .= '"' this.JsonEscape(value) '"'
            }
        }
        return json "]"
    }

    static JsonUnescape(value) {
        return AppUtil.JsonUnescape(value)
    }

    static OpenPath(path, successMessage) {
        try {
            Run('"' path '"')
            return { ok: true, message: successMessage }
        } catch as err {
            return { ok: false, message: "Не удалось открыть: " err.Message }
        }
    }
