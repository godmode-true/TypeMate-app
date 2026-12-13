class AppUpdate {
    static bootNonce := ""
    static workerPid := 0
    static workerPoll := 0
    static operation := ""
    static manualCheck := false
    static announced := ""
    static offeredVersion := ""
    static acceptedVersion := ""
    static applyBlockedByWork := false
    static downloadSize := 0
    static workerStartedAt := ""
    static progress := ""
    static completedUpdate := false
    static reportPid := 0
    static trayLabel := "Проверить обновления TypeMate"

    static IsManaged() {
        return A_IsCompiled
            && A_ScriptDir = AppPaths.LocalAppDataDir() "\Programs\TypeMate"
            && FileExist(A_ScriptDir "\update-config.json") && FileExist(A_ScriptDir "\update-release.ps1")
    }

    static Version() {
        version := FileGetVersion(A_ScriptFullPath)
        return RegExReplace(version, "^(\d+\.\d+\.\d+)\.0$", "$1")
    }

    static StatePath(leaf) {
        return A_ScriptDir "\updates\" leaf
    }

    static Diagnostics() {
        return SetupDiagnostics(this.Version(), TypeMateReportDeployment(), AppPaths.LocalAppDataDir() "\TypeMate\Setup")
    }

    static ReporterRunning() {
        if this.reportPid {
            try return ProcessGetPath(this.reportPid) = A_ScriptFullPath
            this.reportPid := 0
        }
        return false
    }

    static SendReports() {
        reports := this.Diagnostics()
        if !reports.Enabled() || !FileExist(reports.directory "\*.pending")
            return
        if this.ReporterRunning()
            return
        pid := 0
        HiddenProcess.Run(AppUtil.QuoteArg(A_ScriptFullPath) " --retry-reports", A_ScriptDir, &pid)
        this.reportPid := pid
    }

    static ReportFailure(mode, message, facts := [], err := "", details := "") {
        if !this.IsManaged()
            return
        reports := this.Diagnostics()
        if !facts.Length && this.acceptedVersion != ""
            facts.Push("target=" this.acceptedVersion)
        return reports.Failure("", "update-" StrLower(mode), 1, message, err, facts, details,
            ObjBindMethod(this, "SendReports"))
    }

    ; Apply may finish after the original process exits. Read the last worker result
    ; before a new check replaces it, including on installations with an older worker.
    static ReviewResult(mode := "", workerPid := 0, deferred := false) {
        if !this.IsManaged()
            return
        file := this.StatePath("status.ini")
        state := this.ReadStatus()
        if state.name != "error"
            return
        pid := IniRead(file, "Update", "WorkerPid", "")
        if !IsInteger(pid) || (workerPid && pid != workerPid)
            return
        reports := this.Diagnostics()
        stamp := pid "-" FileGetTime(file, "M")
        if IniRead(reports.settings, "Reports", "LastUpdate", "") = stamp
            return
        DirCreate(reports.directory)
        IniWrite(stamp, reports.settings, "Reports", "LastUpdate")
        if deferred
            return
        raw := IniRead(file, "Update", "Facts", "")
        if mode = "" {
            mode := IniRead(file, "Update", "Mode", "")
            previous := IniRead(reports.settings, "Reports", "PreviousWorker", "")
            if mode = "" && RegExMatch(previous, "^(\d+)-(Apply|Recover)-([0-9.]*)$", &worker) && worker[1] = pid {
                mode := worker[2]
                if worker[3] != ""
                    raw := "target=" worker[3]
            }
            if mode = "" && InStr(state.message, "восстановлена после прерванного обновления")
                mode := "Recover"
        }
        if !RegExMatch(mode, "^(Check|Prepare|Apply|Recover)$")
            return
        if mode = "Check" && !this.manualCheck {
            if state.message = "Не удалось проверить обновления на GitHub."
                return
            ; Repeated background checks of one bad release should not flood the inbox.
            last := IniRead(reports.settings, "Reports", "BackgroundCheck", "")
            if last != "" && DateDiff(A_NowUTC, last, "Hours") < 24
                return
            IniWrite(A_NowUTC, reports.settings, "Reports", "BackgroundCheck")
        }
        return this.ReportFailure(mode, state.message, StrSplit(raw, "|"), , IniRead(file, "Update", "LocalDetails", ""))
    }

    static AllowStartup() {
        pending := this.StatePath("pending.json")
        if !this.IsManaged() || !FileExist(pending)
            return true

        for arg in A_Args {
            if arg = "--shutdown"
                return true
            if !RegExMatch(arg, "^--update-boot=([a-f0-9]{32})$", &match)
                continue
            try {
                if RegExMatch(FileRead(pending, "UTF-8"), 'i)"nonce"\s*:\s*"' match[1] '"') {
                    this.bootNonce := match[1]
                    return true
                }
            }
        }

        A_IconHidden := true
        EnvSet("TYPEMATE_LAUNCH_MODE", AppLaunch.LaunchMode())
        try this.ReviewResult()
        pid := 0
        try this.LaunchWorker("Recover", DllCall("GetCurrentProcessId", "UInt"), &pid)
        catch as err {
            AppErrorHandler.Report("AppUpdate.Recover", err)
            try this.ReportFailure("Recover", err.Message, , err)
        }
        return false
    }

    static ConfirmBoot() {
        if this.bootNonce = ""
            return true

        marker := this.StatePath("ready-" this.bootNonce ".txt")
        if !AppUtil.WriteTextAtomic(marker, DllCall("GetCurrentProcessId", "UInt") "", "UTF-8-RAW", , true)
            return false
        started := A_TickCount
        while FileExist(this.StatePath("pending.json")) {
            if (A_TickCount - started >= 30000)
                return false
            Sleep(100)
        }
        this.bootNonce := ""
        this.completedUpdate := true
        SafeCall("AppAssets.InstallExplorerDll", (*) => AppAssets.InstallExplorerDll())
        SafeCall("ShellContextMenu.Init", (*) => ShellContextMenu.Init(true))
        return true
    }

    static Start() {
        if !this.IsManaged()
            return

        ; An in-app upgrade replaces only the EXE. Keep the previous recovery
        ; worker until ConfirmBoot has committed the new executable.
        AppAssets.InstallLiteralAsset("scripts\update-release.ps1", A_ScriptDir "\update-release.ps1", true)
        A_TrayMenu.Add(this.trayLabel, (*) => this.OnAction())
        if TypeMateReportDeployment() != ""
            A_TrayMenu.Add("Отчёты о сбоях установки и обновлений…", (*) => this.ReportSettings())
        try this.Diagnostics().Clean()
        try this.SendReports()
        if this.completedUpdate {
            NotificationCenter.FinishProgress()
            this.Notify("TypeMate обновлён", "Установлена версия " this.Version() ".", "success")
        }
        this.PostState()
        state := this.ReadStatus()
        if (state.name = "available" || state.name = "ready")
            this.Offer(state.version)
        SetTimer(() => this.Check(), -1500)
        SetTimer(() => this.Check(), 30 * 60 * 1000)
    }

    static ReportSettings() {
        try this.Diagnostics().Choose()
        catch
            this.Notify("Отчёты TypeMate", "Не удалось сохранить выбор.", "error")
    }

    static Check(manual := false) {
        if this.workerPid || this.acceptedVersion != ""
            return
        try this.ReviewResult()
        this.manualCheck := manual
        this.BeginWorker("Check")
    }

    static OnAction(expectedVersion := "") {
        if (expectedVersion != "" && expectedVersion != this.offeredVersion)
            return
        if this.offeredVersion = "" {
            this.Check(true)
            return
        }
        if this.acceptedVersion != "" || (this.workerPid && this.operation != "Check")
            return
        this.acceptedVersion := this.offeredVersion
        if !this.workerPid
            this.ContinueAcceptedUpdate()
    }

    static ContinueAcceptedUpdate() {
        if this.HasActiveWork() {
            if this.operation != "Wait" {
                this.operation := "Wait"
                title := "Обновление в очереди"
                text := "Версия " this.acceptedVersion " установится после завершения текущих задач."
                this.progress := { visible: true, title: title, text: text, mode: "running", percent: -1 }
                NotificationCenter.ShowProgress(title, text, 0)
                this.StartPolling()
                try JobManager.PublishState()
                this.PostState()
            }
            return
        }

        if this.operation = "Wait" {
            SetTimer(this.workerPoll, 0)
            this.operation := ""
        }
        state := this.ReadStatus()
        ready := state.name = "ready" && state.version = this.acceptedVersion
        if !this.BeginWorker(ready ? "Apply" : "Prepare", ready ? ProcessExist() : 0) {
            this.acceptedVersion := ""
            this.progress := ""
            NotificationCenter.FinishProgress()
            try JobManager.PublishState()
            this.PostState()
        }
    }

    static HasActiveWork() {
        if this.ReporterRunning()
            return true
        for pid in [VibeSetup.installPid, VibeSetup.modelDownloadPid, DeepFilterSetup.downloadPid, SageSetup.setupPid] {
            if pid && ProcessExist(pid)
                return true
        }
        return WebView2Runtime.installing || VlcSetup.installing
            || IsObject(JobManager.RunningJob()) || JobManager.mediaPreparationPid
            || JobManager.transcriptionPid || JobManager.polishRunningJobId != ""
            || MediaActions.IsActive() || Dashboard.HasUnsavedNames() || Dashboard.nativeDialogActive
            || HotstringCreateDialog.IsOpen() || FindReplaceDialog.IsOpen()
            || IsObject(NameInputDialog.activePromptState) || TranscriptionSetupDialog.promptActive
            || DashboardBridge.userConfigBusy || ShellContextMenu.win11Registering || IsObject(ThemedDialog.activeState)
    }

    static BeginWorker(mode, parentPid := 0) {
        pid := 0
        try {
            this.LaunchWorker(mode, parentPid, &pid)
            this.workerPid := pid
            this.operation := mode
            this.applyBlockedByWork := false
            if mode != "Check" {
                this.workerStartedAt := A_Now
                this.downloadSize := mode = "Prepare" ? this.OfferedPackageSize() : 0
                this.ShowProgress(mode)
                try JobManager.PublishState()
            }
            this.StartPolling()
            this.PostState()
            return true
        } catch as err {
            AppErrorHandler.Report("AppUpdate." mode, err)
            if mode != "Check" || this.manualCheck {
                shown := false
                try shown := this.ReportFailure(mode, err.Message, , err)
                if !shown
                    this.Notify("Обновление TypeMate", "Не удалось запустить проверку или установку.", "error")
            }
            return false
        }
    }

    static StartPolling() {
        if !IsObject(this.workerPoll)
            this.workerPoll := ObjBindMethod(this, "Poll")
        SetTimer(this.workerPoll, 300)
    }

    static LaunchWorker(mode, parentPid, &pid) {
        powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        command := AppUtil.QuoteArg(powershell) " -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "
            . AppUtil.QuoteArg(A_ScriptDir "\update-release.ps1") " -Mode " mode
            . " -InstallDir " AppUtil.QuoteArg(A_ScriptDir)
        if mode != "Recover"
            command .= " -CurrentVersion " AppUtil.QuoteArg(this.Version())
        if parentPid
            command .= " -ParentPid " parentPid
        HiddenProcess.Run(command, A_ScriptDir, &pid)
        if mode = "Apply" || mode = "Recover" {
            try {
                reports := this.Diagnostics()
                DirCreate(reports.directory)
                IniWrite(pid "-" mode "-" this.acceptedVersion, reports.settings, "Reports", "PreviousWorker")
            }
        }
    }

    static Poll(*) {
        if this.operation = "Wait" {
            this.ContinueAcceptedUpdate()
            return
        }
        state := this.ReadStatus()
        if ProcessExist(this.workerPid) {
            if (this.operation = "Prepare" && this.ShowProgress("Prepare"))
                try JobManager.PublishState()
            if (this.operation = "Apply" && state.name = "applying") {
                this.applyBlockedByWork := this.HasActiveWork()
                if !this.applyBlockedByWork
                    AppLaunch.RequestShutdown()
            }
            return
        }

        mode := this.operation
        finishedPid := this.workerPid
        SetTimer(this.workerPoll, 0)
        this.workerPid := 0
        this.operation := ""
        if mode != "Check" {
            this.progress := ""
            try JobManager.PublishState()
            NotificationCenter.FinishProgress()
        }
        if (mode = "Check" && (state.name = "available" || state.name = "ready")) {
            if this.acceptedVersion != state.version
                this.acceptedVersion := ""
            this.Offer(state.version, this.manualCheck)
            if this.acceptedVersion != ""
                this.ContinueAcceptedUpdate()
            return
        }
        prepared := mode = "Prepare" && state.name = "ready" && state.version = this.acceptedVersion
        ; Apply cannot replace the executable until this process exits. If work
        ; delayed shutdown past the worker's timeout, keep the accepted request.
        applyTimedOut := mode = "Apply" && this.applyBlockedByWork && state.name = "error"
        shown := false
        if state.name = "error"
            try shown := this.ReviewResult(mode, finishedPid, applyTimedOut)
        if this.acceptedVersion != "" && (prepared || applyTimedOut) {
            this.ContinueAcceptedUpdate()
            return
        }
        this.acceptedVersion := ""
        this.PostState()
        if (mode = "Check" && state.name = "current") {
            this.SetTray("")
            if this.manualCheck
                this.Notify("TypeMate обновлён", "Установлена актуальная версия " this.Version() ".")
        } else if !shown && (mode != "Check" || this.manualCheck) {
            this.Notify("Обновление TypeMate", state.message != "" ? state.message : "Попробуйте ещё раз.", "error")
        }
    }

    static OfferedPackageSize() {
        try offer := FileRead(this.StatePath("offer.json"), "UTF-8")
        catch
            return 0
        if !RegExMatch(offer, '"payload"\s*:\s*"([A-Za-z0-9+/=]{1,4096})"', &match)
            return 0
        buffer := Buffer(4096)
        bytes := buffer.Size
        if !DllCall("Crypt32\CryptStringToBinaryW", "Str", match[1], "UInt", 0, "UInt", 1,
            "Ptr", buffer, "UInt*", &bytes, "Ptr", 0, "Ptr", 0, "Int")
            return 0
        payload := StrGet(buffer, bytes, "UTF-8")
        return RegExMatch(payload, '"size"\s*:\s*(\d{1,9})', &size) ? Integer(size[1]) : 0
    }

    static ShowProgress(mode) {
        title := "Обновление TypeMate " this.offeredVersion
        if mode = "Apply" {
            message := "Шаг 2 из 2 · Установка и перезапуск TypeMate"
            this.progress := { visible: true, title: "Установка обновления", text: title, mode: "running", percent: -1 }
            NotificationCenter.ShowProgress(title, message, 50)
            return true
        }
        message := "Шаг 1 из 2 · Загрузка обновления"
        progress := 0
        downloadPercent := -1
        if this.downloadSize {
            loaded := 0
            loop files this.StatePath("download-*.exe"), "F" {
                if (A_LoopFileTimeCreated >= this.workerStartedAt)
                    loaded := Max(loaded, A_LoopFileSize)
            }
            package := this.StatePath("TypeMate-App-win64.exe")
            staged := false
            try staged := FileGetTime(package, "M") >= this.workerStartedAt && FileGetSize(package) = this.downloadSize
            if loaded >= this.downloadSize || staged {
                message := "Шаг 1 из 2 · Проверка скачанных файлов"
                progress := 49
                downloadPercent := 100
            } else {
                downloadPercent := Floor(100 * loaded / this.downloadSize)
            }
            if (loaded > 0 && downloadPercent < 100) {
                message := "Шаг 1 из 2 · " Format("{:.1f} из {:.1f} МБ", loaded / 1048576, this.downloadSize / 1048576)
                progress := Floor(49 * loaded / this.downloadSize)
            }
        }
        NotificationCenter.ShowProgress(title, message, progress)
        phase := downloadPercent = 100 ? "Проверка обновления" : "Загрузка обновления"
        text := title " · " message
        percent := downloadPercent = 100 ? -1 : downloadPercent
        if IsObject(this.progress) && this.progress.text = text && this.progress.percent = percent
            return false
        this.progress := { visible: true, title: phase, text: text, mode: "running", percent: percent }
        return true
    }

    static ReadStatus() {
        file := this.StatePath("status.ini")
        return { name: IniRead(file, "Update", "State", ""), version: IniRead(file, "Update", "Version", ""),
            message: IniRead(file, "Update", "Message", "") }
    }

    static Offer(version, manual := false) {
        if !RegExMatch(version, "^\d+\.\d+\.\d+$") || VerCompare(version, this.Version()) <= 0
            return
        this.SetTray(version)
        if this.acceptedVersion != version && (version != this.announced || manual) {
            this.announced := version
            NotificationCenter.Show("Доступен TypeMate " version, "TypeMate перезапустится после установки.", "info",
                12000, , { label: "Обновить", callback: ObjBindMethod(this, "OnAction", version) })
        }
    }

    static SetTray(version) {
        label := version = "" ? "Проверить обновления TypeMate" : "Установить обновление " version
        if label != this.trayLabel {
            A_TrayMenu.Rename(this.trayLabel, label)
            this.trayLabel := label
        }
        this.offeredVersion := version
        this.PostState()
    }

    static PostState() {
        if !IsObject(Dashboard.window)
            return
        installedVersion := A_IsCompiled ? this.Version() : ""
        json := '{"type":"typeMateUpdate","managed":' (this.IsManaged() ? "true" : "false")
            . ',"busy":' (this.workerPid || this.acceptedVersion != "" ? "true" : "false") ',"version":"' this.offeredVersion '"'
            . ',"operation":"' this.operation '","installedVersion":"' Dashboard.JsonEscape(installedVersion) '"}'
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static Notify(title, message, kind := "info") {
        NotificationCenter.Show(title, message, kind, 8500)
    }
}
