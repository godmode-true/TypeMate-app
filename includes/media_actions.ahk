class MediaActions {
    static activePid := 0
    static activeJobId := ""
    static activeAction := ""
    static activeLabel := ""
    static activeInputPath := ""
    static activeOutputPath := ""
    static activeStagedPath := ""
    static activeLogPath := ""
    static activeStdoutPath := ""
    static activeProgressPath := ""
    static activeSubtitleSource := ""
    static activeStartedAt := ""
    static activeDurationSeconds := 0
    static activeMessage := ""
    static lastOutputPath := ""
    static lastLogPath := ""
    static lastMessage := ""
    static lastOk := false
    static monitorCallback := ""
    static starting := false
    static telegramLimitBytes := 2000000000
    static mediaExtensionsPattern := AppUtil.MediaExtensionsPattern()

    static Init() {
        DirCreate(this.WorkDir())
    }

    static CreateBlackVideo() {
        return this.StartFromSelection("blackVideo")
    }

    static CompressForVlc() {
        return this.StartFromSelection("compressVlc")
    }

    static CleanAudio() {
        return this.StartFromSelection("cleanAudio")
    }

    static CleanAudioToVideo() {
        return this.StartFromSelection("cleanAudioMp4")
    }

    static CleanVideoSound() {
        return this.StartFromSelection("cleanVideo")
    }

    static EnhanceJobAudio(jobId) {
        if this.activePid && !this.IsActive()
            this.CheckActive()
        if this.starting || this.activePid
            return this.Result(false, "Дождитесь завершения текущей обработки медиа.")

        job := JobManager.JobById(jobId)
        if !IsObject(job) || !JobManager.IsJobAutocompleteReady(job) || !FileExist(job.mediaPath)
            return this.Result(false, "Сначала дождитесь готовой расшифровки.")
        output := JobManager.EnhancedPlaybackVideoPath(job)
        SplitPath(output, , &outputDir)
        if AppUtil.PathKey(outputDir) != AppUtil.PathKey(job.dir) || FileExist(output)
            return this.Result(false, "Не могу безопасно создать копию записи для VLC.")

        this.starting := true
        this.activeJobId := jobId
        try {
            ffmpeg := this.FindFfmpeg()
            if (ffmpeg = "")
                return this.Result(false, "Не найден FFmpeg.")
            action := AppUtil.IsVideoFile(job.mediaPath) ? "cleanVideo" : "cleanAudioMp4"
            ; Only publish a completed copy inside the job. Leave the transcript and ASR audio untouched.
            return this.StartEnhance(action, job.mediaPath, this.ActionConfig(action), ffmpeg, output, "", true)
        } finally {
            if !this.activePid
                this.activeJobId := ""
            this.starting := false
        }
    }

    static IsEnhanceAction(action) {
        return action = "cleanAudio" || action = "cleanAudioMp4" || action = "cleanVideo"
    }

    static IsExplorerAction(action) {
        return action = "blackVideo" || action = "compressVlc" || action = "cleanAudio"
            || action = "cleanVideo" || action = "telegramMedia"
    }

    static StartFromSelection(action) {
        config := this.ActionConfig(action)
        if !IsObject(config)
            return this.Result(false, "Неизвестное действие с медиа.")

        selectedPath := ""
        try {
            try Dashboard.BeginNativeDialog()
            selectedPath := FileSelect(1, , config.selectTitle, config.filter)
        } finally {
            try Dashboard.EndNativeDialog()
        }
        if (selectedPath = "")
            return this.Result(false, "Файл не выбран.")

        return this.Start(action, selectedPath)
    }

    static Start(action, inputPath, nearSource := false) {
        if this.starting
            return this.Result(false, "Другая операция уже запускается. Повторите через несколько секунд.")

        this.starting := true
        try return this.StartCore(action, inputPath, nearSource)
        finally this.starting := false
    }

    static StartCore(action, inputPath, nearSource) {
        if (this.activePid && !ProcessExist(this.activePid))
            this.CheckActive()

        if this.IsActive()
            return this.Result(false, "Сейчас уже идет обработка медиа. Дождитесь завершения или остановите ее.")

        config := this.ActionConfig(action)
        if !IsObject(config)
            return this.Result(false, "Неизвестное действие с медиа.")

        if (inputPath = "" || !FileExist(inputPath) || InStr(FileExist(inputPath), "D"))
            return this.Result(false, "Файл не найден.")

        SplitPath(inputPath, , , &ext)
        if !(action = "telegramMedia" ? AppUtil.IsTelegramMediaExtension(ext) : RegExMatch(ext, this.mediaExtensionsPattern))
            return this.Result(false, "Выберите аудио или видео файл.")

        if nearSource && ((action = "blackVideo" && !AppUtil.IsAudioFile(inputPath))
            || (action = "compressVlc" && !AppUtil.IsVideoFile(inputPath)))
            return this.Result(false, action = "blackVideo" ? "Выберите аудиофайл." : "Выберите видеофайл.")

        kindError := this.ValidateEnhanceInput(action, inputPath)
        if (kindError != "")
            return this.Result(false, kindError)

        if (action = "telegramMedia") {
            if (FileGetSize(inputPath) < this.telegramLimitBytes)
                return this.Result(true, "Исходник уже меньше 2 ГБ. Его можно отправить как файл.")
        }

        ffmpegPath := this.FindFfmpeg()
        if (ffmpegPath = "")
            return this.Result(false, "Не найден ffmpeg. Установите модуль «Распознавание речи» в разделе «Компоненты» или добавьте ffmpeg.exe в PATH.")

        if (action = "telegramMedia")
            return this.StartTelegramMedia(inputPath, config, ffmpegPath)

        SplitPath(inputPath, , &sourceDir)
        subtitleSource := (action = "blackVideo" || action = "compressVlc" || action = "cleanAudioMp4" || action = "cleanVideo")
            ? this.SiblingSubtitlePath(inputPath) : ""
        if nearSource && action = "blackVideo" && subtitleSource = "" {
            job := JobManager.JobById(JobManager.FindJobIdForSourcePath(inputPath))
            if IsObject(job) && JobManager.SourceMatchesStoredMedia(job, inputPath)
                subtitleSource := JobManager.SubtitlePathForJob(job)
        }
        outputPath := this.UniqueOutputPath(nearSource ? sourceDir : A_Desktop, inputPath, config.suffix, config.outputExt,
            subtitleSource)
        if this.IsEnhanceAction(action)
            return this.StartEnhance(action, inputPath, config, ffmpegPath, outputPath, subtitleSource, nearSource)

        operationId := FormatTime(A_Now, "yyyyMMdd-HHmmss") "-" action "-" A_TickCount
        logPath := this.WorkDir() "\" operationId ".ffmpeg.log"
        stdoutPath := this.WorkDir() "\" operationId ".ffmpeg.out"
        progressPath := this.WorkDir() "\" operationId ".progress.txt"
        stagedPath := this.WorkDir() "\" operationId "." config.outputExt

        durationSeconds := this.ProbeDuration(inputPath, ffmpegPath)
        command := this.BuildCommand(action, ffmpegPath, inputPath, stagedPath, progressPath)

        try {
            HiddenProcess.RunWithOutput(command, this.WorkDir(), stdoutPath, logPath, &pid)
        } catch as err {
            return this.Result(false, "Не удалось запустить ffmpeg: " err.Message)
        }

        this.activePid := pid
        this.activeAction := action
        this.activeLabel := config.label
        this.activeInputPath := inputPath
        this.activeOutputPath := outputPath
        this.activeStagedPath := stagedPath
        this.activeLogPath := logPath
        this.activeStdoutPath := stdoutPath
        this.activeProgressPath := progressPath
        this.activeSubtitleSource := subtitleSource
        this.activeStartedAt := A_Now
        this.activeDurationSeconds := durationSeconds
        this.activeMessage := config.runningMessage
        this.lastMessage := ""
        this.StartMonitor()

        try Dashboard.PostMediaActionSummary()
        try Dashboard.PostJobSummary()
        return this.Result(true, this.StartedMessage(config, nearSource, outputPath))
    }

    static ValidateEnhanceInput(action, inputPath) {
        if !this.IsEnhanceAction(action)
            return ""

        switch action {
            case "cleanAudio", "cleanAudioMp4":
                if !AppUtil.IsAudioFile(inputPath)
                    return "Выберите аудиофайл: mp3, wav, m4a, flac и другие форматы без видео."
            case "cleanVideo":
                if !AppUtil.IsVideoFile(inputPath)
                    return "Выберите видеофайл: mp4, mkv, mov, webm и другие."
        }

        return ""
    }

    static StartEnhance(action, inputPath, config, ffmpegPath, outputPath, subtitleSource, nearSource) {
        filter := DeepFilterSetup.EnsureReady()
        if !filter.ok
            return this.Result(false, filter.message)

        plan := AudioEnhance.BuildStandalonePlan(inputPath, ffmpegPath, this.WorkDir())

        operationId := FormatTime(A_Now, "yyyyMMdd-HHmmss") "-" action "-" A_TickCount
        operationDir := this.WorkDir() "\" operationId
        DirCreate(operationDir)

        planPath := operationDir "\audio-enhance-plan.json"
        if !AudioEnhance.WritePlanToPath(planPath, plan)
            return this.Result(false, "Не удалось подготовить план очистки звука.")

        deepFilterPath := filter.path
        stagedPath := operationDir "\result." config.outputExt
        logPath := operationDir "\enhance.ffmpeg.err"
        stdoutPath := operationDir "\enhance.out"
        progressPath := operationDir "\enhance.progress.txt"
        paramsPath := operationDir "\enhance-params.json"
        scriptPath := this.EnsureEnhanceScript(operationDir)

        try FileDelete(logPath)
        try FileDelete(stdoutPath)
        try FileDelete(progressPath)
        try FileDelete(paramsPath)

        durationSeconds := this.ProbeDuration(inputPath, ffmpegPath)
        if !this.WriteEnhanceParams(paramsPath, action, inputPath, stagedPath, ffmpegPath, deepFilterPath, planPath,
            progressPath, operationDir, durationSeconds)
            return this.Result(false, "Не удалось подготовить параметры очистки звука.")

        command := "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "
            . this.QuoteArg(scriptPath) " -ParamsPath "
            . this.QuoteArg(paramsPath)

        try {
            HiddenProcess.Run(command, operationDir, &pid)
        } catch as err {
            return this.Result(false, "Не удалось запустить очистку звука: " err.Message)
        }

        this.activePid := pid
        this.activeAction := action
        this.activeLabel := config.label
        this.activeInputPath := inputPath
        this.activeOutputPath := outputPath
        this.activeStagedPath := stagedPath
        this.activeLogPath := logPath
        this.activeStdoutPath := stdoutPath
        this.activeProgressPath := progressPath
        this.activeSubtitleSource := subtitleSource
        this.activeStartedAt := A_Now
        this.activeDurationSeconds := durationSeconds
        this.activeMessage := plan.summary
        this.lastMessage := ""
        this.StartMonitor()

        try Dashboard.PostMediaActionSummary()
        try Dashboard.PostJobSummary()
        return this.Result(true, this.StartedMessage(config, nearSource, outputPath))
    }

    static StartedMessage(config, nearSource, outputPath) {
        if (this.activeJobId != "")
            return "Убираю шум в копии для VLC. Расшифровка останется прежней."
        location := nearSource ? "рядом с исходником" : "на рабочем столе"
        return config.startedMessage " Результат появится " location " — «" this.FileName(outputPath) "»."
    }

    static OutputSizeLabel(outputPath) {
        try bytes := FileGetSize(outputPath)
        catch
            return ""
        if (bytes < 1000)
            return bytes " Б"
        if (bytes < 1000000)
            return Round(bytes / 1000) " КБ"
        value := bytes >= 1000000000 ? bytes / 1000000000 : bytes / 1000000
        return StrReplace(Format("{:.1f}", value), ".", ",") (bytes >= 1000000000 ? " ГБ" : " МБ")
    }

    static StartTelegramMedia(inputPath, config, ffmpegPath) {
        SplitPath(ffmpegPath, , &ffmpegDir)
        probePath := A_ScriptDir "\tools\ffprobe.exe"
        if !FileExist(probePath)
            probePath := ffmpegDir "\ffprobe.exe"
        if !FileExist(probePath)
            probePath := this.FindOnPath("ffprobe.exe")
        workerPath := AppPaths.RuntimeFile("scripts\prepare-telegram-media.ps1")
        if (probePath = "" || !FileExist(workerPath))
            return this.Result(false, "Не найдены файлы для сжатия медиа. Повторите установку TypeMate из полного комплекта.")

        SplitPath(inputPath, , &sourceDir)
        outputExt := AppUtil.IsAudioFile(inputPath) ? "m4a" : "mp4"
        outputPath := this.UniqueOutputPath(sourceDir, inputPath, config.suffix, outputExt)
        operationDir := this.WorkDir() "\telegram-" FormatTime(A_Now, "yyyyMMdd-HHmmss") "-" A_TickCount
        DirCreate(operationDir)
        command := "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File " this.QuoteArg(workerPath)
            . " -SourcePath " this.QuoteArg(inputPath) " -OutputPath " this.QuoteArg(outputPath)
            . " -FfmpegPath " this.QuoteArg(ffmpegPath) " -FfprobePath " this.QuoteArg(probePath)
            . " -WorkDir " this.QuoteArg(operationDir)

        try HiddenProcess.Run(command, operationDir, &pid)
        catch as err
            return this.Result(false, "Не удалось запустить подготовку видео: " err.Message)

        this.activePid := pid
        this.activeAction := "telegramMedia"
        this.activeLabel := config.label
        this.activeInputPath := inputPath
        this.activeOutputPath := outputPath
        this.activeLogPath := operationDir "\telegram.log"
        this.activeProgressPath := operationDir "\progress.txt"
        this.activeStartedAt := A_Now
        this.activeMessage := config.runningMessage
        this.lastMessage := ""
        this.StartMonitor()
        try Dashboard.PostMediaActionSummary()
        try Dashboard.PostJobSummary()
        return this.Result(true, "Готовлю медиа в фоне. Копия появится рядом с исходником.")
    }

    static StopActive() {
        if (this.activePid && !ProcessExist(this.activePid)) {
            this.CheckActive()
            return this.Result(false, "Обработка уже завершилась.")
        }

        if !this.activePid {
            this.CheckActive()
            if !this.activePid
                return this.Result(false, "Сейчас нет активной обработки медиа.")
        }

        if (this.activeAction = "telegramMedia") {
            cancelPath := this.ActiveOperationDir() "\cancel.flag"
            try {
                if !FileExist(cancelPath)
                    FileAppend("stop", cancelPath, "UTF-8")
            } catch {
                return this.Result(false, "Не удалось остановить подготовку медиа.")
            }
            return this.Result(true, "Останавливаю подготовку медиа.")
        }

        pid := this.activePid
        label := this.activeLabel
        outputPath := this.activeStagedPath
        logPath := this.activeLogPath

        try {
            if ProcessExist(pid) {
                ProcessClose(pid)
                ProcessWaitClose(pid, 2)
            }
        } catch as err {
            return this.Result(false, "Не удалось остановить обработку: " err.Message)
        }

        if (outputPath != "")
            try FileDelete(outputPath)

        this.lastOutputPath := ""
        this.lastLogPath := logPath
        this.lastOk := false
        this.lastMessage := label " остановлено."
        this.ClearActive()
        this.StopMonitor()
        try Dashboard.PostMediaActionSummary()
        try Dashboard.PostJobSummary()
        return this.Result(true, this.lastMessage)
    }

    static OpenLastOutput() {
        summary := this.Summary()
        outputPath := summary.outputPath
        if (outputPath = "" || !FileExist(outputPath))
            return this.Result(false, "Готовый файл пока не найден.")

        return AppController.OpenVlcPlaybackChoice(outputPath)
            ? this.Result(true, "Готовый файл открыт в VLC.")
            : this.Result(false, "Не удалось открыть готовый файл в VLC.")
    }

    static OpenLastLog() {
        summary := this.Summary()
        logPath := summary.logPath
        if (logPath = "" || !FileExist(logPath))
            return this.Result(false, "Лог ffmpeg пока не найден.")

        return this.OpenPath(logPath, "Лог ffmpeg открыт.")
    }

    static OpenDesktop() {
        return this.OpenPath(A_Desktop, "Рабочий стол открыт.")
    }

    static CheckActive(*) {
        if !this.activePid {
            this.StopMonitor()
            return
        }

        if ProcessExist(this.activePid) {
            try JobManager.PublishState()
            try Dashboard.PostMediaActionSummary()
            try Dashboard.PostJobSummary()
            return
        }

        isTelegramMedia := this.activeAction = "telegramMedia"
        telegramState := isTelegramMedia ? this.EnhanceProgressState(this.activeProgressPath) : ""
        ok := false
        publishError := ""
        if (this.activeStagedPath != "") {
            try {
                complete := this.IsEnhanceAction(this.activeAction)
                    ? this.EnhanceProgressState(this.activeProgressPath).status = "complete"
                    : RegExMatch(FileRead(this.activeProgressPath, "UTF-8"), "m)^progress=end\s*$")
                if complete && this.OutputLooksReady(this.activeStagedPath) {
                    if (this.activeJobId != "") {
                        job := JobManager.JobById(this.activeJobId)
                        if !IsObject(job) || job.mediaPath != this.activeInputPath
                            || JobManager.EnhancedPlaybackVideoPath(job) != this.activeOutputPath
                            throw Error("Запись изменилась во время обработки.")
                    } else {
                        SplitPath(this.activeOutputPath, , &outputDir)
                        config := this.ActionConfig(this.activeAction)
                        this.activeOutputPath := this.UniqueOutputPath(outputDir, this.activeInputPath, config.suffix,
                            config.outputExt, this.activeSubtitleSource)
                    }
                    FileMove(this.activeStagedPath, this.activeOutputPath, false)
                    try MediaFolderWatcher.IgnoreExistingPath(this.activeOutputPath)
                    ok := true
                }
            } catch as err {
                publishError := "Не удалось сохранить результат. " err.Message
            }
            try FileDelete(this.activeStagedPath)
        }
        if isTelegramMedia {
            if (telegramState.status = "small")
                this.activeOutputPath := this.activeInputPath
            else if (telegramState.status = "complete") {
                SplitPath(this.activeInputPath, , &sourceDir)
                SplitPath(telegramState.output, , &outputDir, &ext)
                if ((ext = "mp4" || ext = "m4a") && AppUtil.PathKey(outputDir) = AppUtil.PathKey(sourceDir))
                    this.activeOutputPath := telegramState.output
                else
                    this.activeOutputPath := ""
            }
            try ok := (telegramState.status = "complete" || telegramState.status = "small")
                && this.OutputLooksReady(this.activeOutputPath) && FileGetSize(this.activeOutputPath) < this.telegramLimitBytes
            if ok && telegramState.status = "complete"
                try MediaFolderWatcher.IgnoreExistingPath(this.activeOutputPath)
        }
        subtitleOutput := ""
        if ok && this.activeSubtitleSource != "" {
            subtitleOutput := this.OutputSubtitlePath(this.activeOutputPath, this.activeSubtitleSource)
            try FileCopy(this.activeSubtitleSource, subtitleOutput, false)
            catch {
                subtitleOutput := ""
            }
        }

        this.lastOutputPath := ok ? this.activeOutputPath : ""
        this.lastLogPath := this.activeLogPath
        this.lastOk := ok
        if isTelegramMedia && telegramState.message != "" && (ok || telegramState.status = "failed" || telegramState.status = "cancelled") {
            this.lastMessage := telegramState.message
            if ok && telegramState.status = "complete"
                this.lastMessage .= " Рядом с исходником: " this.FileName(this.activeOutputPath)
        } else if ok && this.activeJobId != "" {
            try JobManager.SyncSubtitleSidecarForMedia(job, this.activeOutputPath, JobManager.SubtitlePathForJob(job))
            this.lastMessage := "Звук очищен. Откройте запись из карточки в VLC."
        } else if ok {
            this.lastMessage := this.activeLabel " готово: " this.FileName(this.activeOutputPath) "."
            if (subtitleOutput != "")
                this.lastMessage .= " Субтитры скопированы: " this.FileName(subtitleOutput) "."
        } else {
            failureDetail := publishError != "" ? publishError : this.ActiveFailureDetail()
            this.lastMessage := this.activeLabel " не завершилось." (failureDetail != "" ? " " failureDetail : " Откройте лог ffmpeg.")
        }

        label := this.activeLabel
        message := this.lastMessage
        this.ClearActive()
        this.StopMonitor()
        cancelled := isTelegramMedia && telegramState.status = "cancelled"
        try NotificationCenter.Show(label, message, ok ? "success" : cancelled ? "info" : "error", 5200)
        if !cancelled && (!isTelegramMedia || telegramState.status != "small")
            try TaskNotificationSound.Queue(ok ? "success" : "error")
        try Dashboard.PostMediaActionSummary()
        try Dashboard.PostJobSummary()
        if ok && !isTelegramMedia
            try AppController.ScheduleActiveSubtitleLoad()
    }

    static Summary() {
        if this.IsActive() {
            percent := this.ActiveProgressPercent()
            message := this.activeMessage
            if (this.IsEnhanceAction(this.activeAction) || this.activeAction = "telegramMedia") {
                enhanceState := this.EnhanceProgressState(this.activeProgressPath)
                if (enhanceState.message != "")
                    message := enhanceState.message
            }
            if (this.activeAction = "telegramMedia" && FileExist(this.ActiveOperationDir() "\cancel.flag"))
                message := "Останавливаю подготовку медиа."
            if (percent >= 0)
                message .= " " percent "%."

            return {
                active: true,
                title: this.activeLabel,
                state: "В работе",
                description: message,
                outputPath: this.activeOutputPath,
                outputName: this.FileName(this.activeOutputPath),
                logPath: this.activeLogPath,
                progressVisible: true,
                progressMode: "running",
                progressPercent: percent,
                canStop: true,
                hasOutput: false,
                hasLog: this.activeLogPath != ""
            }
        }

        if (this.lastMessage != "") {
            hasOutput := this.lastOutputPath != "" && FileExist(this.lastOutputPath)
            hasLog := this.lastLogPath != "" && FileExist(this.lastLogPath)
            return {
                active: false,
                title: this.lastOk ? "Готово" : "Последняя операция",
                state: this.lastOk ? "Готово" : "Проблема",
                description: this.lastMessage,
                outputPath: this.lastOutputPath,
                outputName: this.FileName(this.lastOutputPath),
                outputSize: hasOutput ? this.OutputSizeLabel(this.lastOutputPath) : "",
                logPath: this.lastLogPath,
                progressVisible: true,
                progressMode: this.lastOk ? "complete" : "failed",
                progressPercent: 100,
                canStop: false,
                hasOutput: hasOutput,
                hasLog: hasLog
            }
        }

        return {
            active: false,
            title: "Готово к обработке",
            state: "Ожидает",
            description: "Выберите действие и файл. TypeMate положит результат на рабочий стол.",
            outputPath: "",
            outputName: "",
            logPath: "",
            progressVisible: false,
            progressMode: "idle",
            progressPercent: 0,
            canStop: false,
            hasOutput: false,
            hasLog: false
        }
    }

    static ProgressSummary() {
        summary := this.Summary()
        if summary.active {
            text := summary.progressPercent >= 0
                ? summary.title ": " summary.progressPercent "%"
                : summary.title
            return {
                visible: true,
                title: summary.title,
                text: text,
                detail: this.FileName(this.activeInputPath) " · " summary.description,
                mode: summary.progressMode,
                percent: summary.progressPercent,
                targetPanel: "mediaPanel"
            }
        }

        return {
            visible: false,
            title: "",
            text: "",
            mode: "idle",
            percent: 0,
            targetPanel: "mediaPanel"
        }
    }

    static ActionConfig(action) {
        filter := AppUtil.MediaFileFilter()
        switch action {
            case "blackVideo":
                return {
                    label: "MP4 для VLC",
                    suffix: "-vlc-video",
                    outputExt: "mp4",
                    selectTitle: "Выберите аудио или видео для MP4 с черным экраном",
                    filter: filter,
                    runningMessage: "Создаю MP4 с черным экраном и исходным звуком.",
                    startedMessage: "Создание MP4 для VLC запущено."
                }
            case "compressVlc":
                return {
                    label: "Легкий MP4",
                    suffix: "-vlc-light",
                    outputExt: "mp4",
                    selectTitle: "Выберите видео, которое нужно облегчить",
                    filter: filter,
                    runningMessage: "Перекодирую видео в более легкий MP4 для VLC.",
                    startedMessage: "Облегчение видео запущено."
                }
            case "telegramMedia":
                return {
                    label: "Медиа для Telegram",
                    suffix: " (сжатый)",
                    selectTitle: "Выберите аудио или видео для Telegram",
                    filter: AppUtil.TelegramMediaFileFilter(),
                    runningMessage: "Готовлю копию рядом с исходником."
                }
            case "cleanAudio":
                return {
                    label: "Очищенное аудио",
                    suffix: "-clean-audio",
                    outputExt: "m4a",
                    selectTitle: "Выберите аудиозапись для очистки",
                    filter: AppUtil.AudioFileFilter(),
                    runningMessage: "Очищаю аудиозапись.",
                    startedMessage: "Очистка аудио запущена."
                }
            case "cleanAudioMp4":
                return {
                    label: "Очищенное аудио в MP4",
                    suffix: "-clean-video",
                    outputExt: "mp4",
                    selectTitle: "Выберите аудиозапись для очистки и сохранения как MP4",
                    filter: AppUtil.AudioFileFilter(),
                    runningMessage: "Очищаю аудио и собираю MP4 с чёрным экраном.",
                    startedMessage: "Очистка и сборка MP4 запущены."
                }
            case "cleanVideo":
                return {
                    label: "Очищенный звук в видео",
                    suffix: "-clean-sound",
                    outputExt: "mp4",
                    selectTitle: "Выберите видео для очистки звука",
                    filter: AppUtil.VideoFileFilter(),
                    runningMessage: "Очищаю звук и подставляю его в видео.",
                    startedMessage: "Очистка звука в видео запущена."
                }
        }

        return ""
    }

    static BuildCommand(action, ffmpegPath, inputPath, outputPath, progressPath) {
        base := this.QuoteArg(ffmpegPath) " -hide_banner -nostdin -n -progress " this.QuoteArg(progressPath) " -nostats "

        switch action {
            case "blackVideo":
                color := this.QuoteArg("color=c=black:s=1280x720:r=25")
                return base
                    . "-f lavfi -i " color " -i " this.QuoteArg(inputPath) " "
                    . "-shortest -map 0:v:0 -map 1:a:0 "
                    . "-c:v libx264 -preset ultrafast -tune stillimage -pix_fmt yuv420p "
                    . "-c:a aac -b:a 128k -movflags +faststart "
                    . this.QuoteArg(outputPath)
            case "compressVlc":
                return base
                    . "-i " this.QuoteArg(inputPath) " "
                    . "-map 0:v:0? -map 0:a? -sn "
                    . "-c:v libx264 -preset veryfast -crf 23 -tune zerolatency -g 30 "
                    . "-c:a aac -b:a 96k -movflags +faststart "
                    . this.QuoteArg(outputPath)
        }

        throw Error("Unknown media action.")
    }

    static FindFfmpeg() {
        envPath := EnvGet("TYPEMATE_FFMPEG")
        if (envPath != "" && FileExist(envPath))
            return envPath

        installed := VibeSetup.FindInstallation()
        if installed.found {
            sidecar := VibeSetup.SidecarPath(installed.path, "ffmpeg.exe")
            if (sidecar != "")
                return sidecar
        }

        runtimePath := AppPaths.RuntimeFile("ffmpeg.exe")
        if FileExist(runtimePath)
            return runtimePath
        sharedPath := AppPaths.SharedRuntimeDir() "\ffmpeg.exe"
        if FileExist(sharedPath)
            return sharedPath

        return this.FindOnPath("ffmpeg.exe")
    }

    static FindOnPath(fileName) {
        return AppUtil.FindOnPath(fileName)
    }

    static ProbeDuration(inputPath, ffmpegPath, timeoutMs := 0) {
        DirCreate(this.WorkDir())
        probeId := ProcessExist() "-" A_TickCount "-" Random(1000, 9999)
        stdoutPath := this.WorkDir() "\probe-" probeId ".out"
        stderrPath := this.WorkDir() "\probe-" probeId ".log"
        command := this.QuoteArg(ffmpegPath) " -hide_banner -i " this.QuoteArg(inputPath)

        try {
            HiddenProcess.RunWithOutputWait(command, this.WorkDir(), stdoutPath, stderrPath, timeoutMs)
            text := FileRead(stderrPath, "UTF-8") "`n" FileRead(stdoutPath, "UTF-8")
        } catch {
            return 0
        } finally {
            try FileDelete(stdoutPath)
            try FileDelete(stderrPath)
        }

        if RegExMatch(text, "Duration:\s*(\d{2,}):(\d{2}):(\d{2}(?:\.\d+)?)", &match) {
            try return Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Number(match[3])
        }

        return 0
    }

    static ActiveProgressPercent() {
        if (this.activeAction = "telegramMedia") {
            state := this.EnhanceProgressState(this.activeProgressPath)
            if (state.encodeEnd > state.encodeStart && state.duration > 0) {
                measured := this.ProgressPercent(this.ActiveOperationDir() "\ffmpeg-progress.txt", state.duration)
                if (measured >= 0)
                    return state.encodeStart + Floor((state.encodeEnd - state.encodeStart) * measured / 100)
            }
            return state.percent
        }
        if this.IsEnhanceAction(this.activeAction) {
            state := this.EnhanceProgressState(this.activeProgressPath)
            if (state.percent >= 0)
                return state.percent
            return this.TimeFallbackProgressPercent()
        }

        measured := this.ProgressPercent(this.activeProgressPath, this.activeDurationSeconds)
        if (measured >= 0)
            return measured
        return this.TimeFallbackProgressPercent()
    }

    static TimeFallbackProgressPercent() {
        if (this.activeStartedAt = "" || this.activeDurationSeconds <= 0)
            return -1

        elapsed := Max(0, DateDiff(A_Now, this.activeStartedAt, "Seconds"))
        estimate := Max(45, this.activeDurationSeconds * 1.15)
        tau := estimate * 0.75
        ratio := 1 - Exp(-elapsed / tau)
        return Max(1, Min(98, Floor(ratio * 98)))
    }

    static EnhanceProgressState(progressPath) {
        result := { percent: -1, message: "", status: "", output: "", duration: 0, encodeStart: 0, encodeEnd: 0 }
        if (progressPath = "" || !FileExist(progressPath))
            return result

        try text := FileRead(progressPath, "UTF-8")
        catch
            return result

        if RegExMatch(text, "m)^percent=(\d+)", &match)
            result.percent := Max(0, Min(100, Integer(match[1])))
        if RegExMatch(text, "m)^message=(.*)", &match)
            result.message := Trim(match[1])
        if RegExMatch(text, "m)^status=(\w+)", &match)
            result.status := match[1]
        if RegExMatch(text, "m)^output=(.*)", &match)
            result.output := Trim(match[1], "`r`n")
        for key in ["duration", "encodeStart", "encodeEnd"] {
            if RegExMatch(text, "m)^" key "=(\d+(?:\.\d+)?)", &match)
                result.%key% := Number(match[1])
        }

        return result
    }

    static ActiveFailureDetail() {
        if this.IsEnhanceAction(this.activeAction) {
            state := this.EnhanceProgressState(this.activeProgressPath)
            if (state.message != "")
                return state.message

            operationDir := this.ActiveOperationDir()
            if (operationDir != "") {
                for fileName in ["enhance.ffmpeg.err", "enhance.extract.err", "deepfilter.err"] {
                    path := operationDir "\" fileName
                    if !FileExist(path)
                        continue
                    try logText := Trim(FileRead(path, "UTF-8"))
                    catch
                        continue
                    if (logText != "")
                        return logText
                }
            }
        }

        if (this.activeLogPath != "" && FileExist(this.activeLogPath)) {
            try logText := Trim(FileRead(this.activeLogPath, "UTF-8"))
            catch
                return ""
            if (logText != "")
                return logText
        }

        return ""
    }

    static ActiveOperationDir() {
        if (this.activeProgressPath = "")
            return ""

        SplitPath(this.activeProgressPath, , &dir)
        return dir
    }

    static ProgressPercent(progressPath, durationSeconds) {
        if (progressPath = "" || durationSeconds <= 0 || !FileExist(progressPath))
            return -1

        try text := FileRead(progressPath, "UTF-8")
        catch
            return -1

        seconds := -1
        for line in StrSplit(text, "`n", "`r") {
            line := Trim(line)
            if RegExMatch(line, "^out_time=(\d{2}):(\d{2}):(\d{2}(?:\.\d+)?)", &match) {
                seconds := Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Number(match[3])
                continue
            }
            if RegExMatch(line, "^out_time_us=(\d+)", &match) {
                seconds := Number(match[1]) / 1000000
                continue
            }
            if RegExMatch(line, "^out_time_ms=(\d+)", &match)
                seconds := Number(match[1]) / 1000000
        }

        if (seconds < 0)
            return -1

        percent := Floor((seconds * 100) / durationSeconds)
        return Max(1, Min(99, percent))
    }

    static DesktopOutputPath(inputPath, suffix, outputExt) {
        return this.UniqueOutputPath(A_Desktop, inputPath, suffix, outputExt)
    }

    static UniqueOutputPath(directory, inputPath, suffix, outputExt, subtitleSource := "") {
        SplitPath(inputPath, , , , &nameNoExt)
        if (nameNoExt = "")
            nameNoExt := "media"

        basePath := directory "\" nameNoExt suffix "." outputExt
        candidate := basePath
        index := 2
        while FileExist(candidate) || (subtitleSource != "" && FileExist(this.OutputSubtitlePath(candidate, subtitleSource))) {
            candidate := directory "\" nameNoExt suffix "-" index "." outputExt
            index += 1
        }

        return candidate
    }

    static SiblingSubtitlePath(inputPath) {
        SplitPath(inputPath, , &dir, , &nameNoExt)
        if (dir = "" || nameNoExt = "")
            return ""

        for ext in ["srt", "vtt", "ass", "ssa"] {
            path := dir "\" nameNoExt "." ext
            if FileExist(path)
                return path
        }

        return ""
    }

    static OutputSubtitlePath(outputPath, subtitleSource) {
        SplitPath(outputPath, , &outputDir, , &outputNameNoExt)
        SplitPath(subtitleSource, , , &subtitleExt)
        if (outputDir = "" || outputNameNoExt = "" || subtitleExt = "")
            return ""

        return outputDir "\" outputNameNoExt "." subtitleExt
    }

    static OutputLooksReady(outputPath) {
        if (outputPath = "" || !FileExist(outputPath))
            return false

        try return FileGetSize(outputPath) > 1024
        return false
    }

    static IsActive() {
        return this.activePid && ProcessExist(this.activePid)
    }

    static StartMonitor() {
        if !IsObject(this.monitorCallback)
            this.monitorCallback := (*) => MediaActions.CheckActive()
        SetTimer(this.monitorCallback, 1500)
        try JobManager.PublishState()
    }

    static StopMonitor() {
        if IsObject(this.monitorCallback) {
            SetTimer(this.monitorCallback, 0)
            try JobManager.PublishState()
        }
    }

    static ClearActive() {
        this.activePid := 0
        this.activeJobId := ""
        this.activeAction := ""
        this.activeLabel := ""
        this.activeInputPath := ""
        this.activeOutputPath := ""
        this.activeStagedPath := ""
        this.activeLogPath := ""
        this.activeStdoutPath := ""
        this.activeProgressPath := ""
        this.activeSubtitleSource := ""
        this.activeStartedAt := ""
        this.activeDurationSeconds := 0
        this.activeMessage := ""
    }

    static Result(ok, message) {
        return {
            ok: ok,
            message: message,
            mediaAction: this.Summary()
        }
    }

    static OpenPath(path, successMessage) {
        try {
            Run('"' path '"')
            return this.Result(true, successMessage)
        } catch as err {
            return this.Result(false, "Не удалось открыть: " err.Message)
        }
    }

    static WorkDir() {
        return AppPaths.UserDataFile("media-actions")
    }

    static FileName(path) {
        return AppUtil.FileName(path)
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static EnsureEnhanceScript(operationDir) {
        scriptPath := operationDir "\enhance-media.ps1"
        template := AppPaths.MediaEnhanceScriptPath()
        if !FileExist(template)
            throw Error("Не найден шаблон media-enhance.ps1.")

        try content := FileRead(template, "UTF-8-RAW")
        catch
            throw Error("Не удалось прочитать media-enhance.ps1.")

        try FileDelete(scriptPath)
        FileAppend(Chr(0xFEFF) content, scriptPath, "UTF-8-RAW")
        return scriptPath
    }

    static WriteEnhanceParams(path, action, inputPath, outputPath, ffmpegPath, deepFilterPath, planPath, progressPath,
        workDir, durationSeconds) {
        json := "{"
            . '"mode":"' this.JsonEscape(action) '",'
            . '"sourceMedia":"' this.JsonEscape(inputPath) '",'
            . '"targetPath":"' this.JsonEscape(outputPath) '",'
            . '"ffmpeg":"' this.JsonEscape(ffmpegPath) '",'
            . '"deepFilter":"' this.JsonEscape(deepFilterPath) '",'
            . '"planPath":"' this.JsonEscape(planPath) '",'
            . '"progressPath":"' this.JsonEscape(progressPath) '",'
            . '"workDir":"' this.JsonEscape(workDir) '",'
            . '"duration":' durationSeconds
            . "}"
        return AppUtil.WriteTextAtomic(path, Chr(0xFEFF) json, "UTF-8-RAW")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }

    static ExtractVideoPoster(sourcePath, outputPath, width := 320, height := 180, timeoutMs := 0, ffmpegPath := "") {
        if (sourcePath = "" || outputPath = "" || !FileExist(sourcePath) || !AppUtil.IsVideoFile(sourcePath))
            return false

        if (ffmpegPath = "")
            ffmpegPath := this.FindFfmpeg()
        if (ffmpegPath = "" || !FileExist(ffmpegPath))
            return false

        SplitPath(outputPath, , &outputDir)
        if (outputDir != "")
            DirCreate(outputDir)

        try {
            if FileExist(outputPath)
                FileDelete(outputPath)
        }

        if this.RunVideoPosterExtract(ffmpegPath, sourcePath, outputPath, width, height, true, timeoutMs)
            return true
        return this.RunVideoPosterExtract(ffmpegPath, sourcePath, outputPath, width, height, false, timeoutMs)
    }

    static RunVideoPosterExtract(ffmpegPath, sourcePath, outputPath, width, height, useSeek, timeoutMs) {
        stdoutPath := outputPath ".out"
        stderrPath := outputPath ".log"
        ; 16:9 YouTube-style: fit inside frame and letterbox — never crop.
        filter := "scale=" width ":" height ":force_original_aspect_ratio=decrease,pad=" width ":" height ":(ow-iw)/2:(oh-ih)/2:color=0x0f1217"
        command := this.QuoteArg(ffmpegPath) " -nostdin -hide_banner -loglevel error -y "
        if useSeek
            command .= "-ss 00:00:02 "
        command .= "-i " this.QuoteArg(sourcePath) " -frames:v 1 -vf " this.QuoteArg(filter) " -q:v 4 " this.QuoteArg(outputPath)

        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, AppPaths.UserDataDir(), stdoutPath, stderrPath, timeoutMs)
            try FileDelete(stdoutPath)
            try FileDelete(stderrPath)
            return exitCode = 0 && FileExist(outputPath) && FileGetSize(outputPath) > 800
        } catch {
            try FileDelete(stdoutPath)
            try FileDelete(stderrPath)
            return false
        }
    }
}
