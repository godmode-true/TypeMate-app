class AppUpdate {
    static bootNonce := ""
    static workerPid := 0
    static workerPoll := 0
    static operation := ""
    static manualCheck := false
    static announced := ""
    static offeredVersion := ""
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
        pid := 0
        try this.LaunchWorker("Recover", DllCall("GetCurrentProcessId", "UInt"), &pid)
        catch as err
            AppErrorHandler.Report("AppUpdate.Recover", err)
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
        SafeCall("AppAssets.InstallExplorerDll", (*) => AppAssets.InstallExplorerDll())
        SafeCall("ShellContextMenu.Init", (*) => ShellContextMenu.Init(true))
        return true
    }

    static Start() {
        if !this.IsManaged()
            return

        A_TrayMenu.Add(this.trayLabel, (*) => this.OnAction())
        this.PostState()
        state := this.ReadStatus()
        if (state.name = "available" || state.name = "ready")
            this.Offer(state.version)
        SetTimer(() => this.Check(), -10000)
        SetTimer(() => this.Check(), 30 * 60 * 1000)
    }

    static Check(manual := false) {
        if this.workerPid
            return
        this.manualCheck := manual
        this.BeginWorker("Check")
    }

    static OnAction() {
        if this.workerPid
            return
        if this.offeredVersion = "" {
            this.Check(true)
            return
        }
        if this.HasActiveWork() {
            this.Notify("Обновление TypeMate", "Завершите текущую задачу или сохраните правки в TypeMate, затем снова выберите обновление.")
            return
        }
        if !ThemedDialog.Confirm("Обновление TypeMate",
            "Установить версию " this.offeredVersion "? TypeMate перезапустится после загрузки. Редактор и VLC продолжат работу.",
            "Обновить", "Позже", , true)
            return
        state := this.ReadStatus()
        if (state.name = "ready" && state.version = this.offeredVersion)
            this.BeginWorker("Apply", DllCall("GetCurrentProcessId", "UInt"))
        else if this.BeginWorker("Prepare")
            this.Notify("Обновление TypeMate", "Загружаю и проверяю новую версию.")
    }

    static HasActiveWork() {
        return IsObject(JobManager.RunningJob()) || JobManager.mediaPreparationPid
            || JobManager.transcriptionPid || JobManager.polishRunningJobId != ""
            || MediaActions.IsActive() || (VibeSetup.modelDownloadPid && ProcessExist(VibeSetup.modelDownloadPid))
            || Dashboard.HasUnsavedNames() || Dashboard.nativeDialogActive
            || DashboardBridge.userConfigBusy || ShellContextMenu.win11Registering || IsObject(ThemedDialog.activeState)
    }

    static BeginWorker(mode, parentPid := 0) {
        pid := 0
        try {
            this.LaunchWorker(mode, parentPid, &pid)
            this.workerPid := pid
            this.operation := mode
            this.workerPoll := ObjBindMethod(this, "Poll")
            SetTimer(this.workerPoll, 300)
            this.PostState()
            return true
        } catch as err {
            AppErrorHandler.Report("AppUpdate." mode, err)
            if mode != "Check" || this.manualCheck
                this.Notify("Обновление TypeMate", "Не удалось запустить проверку или установку.", "error")
            return false
        }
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
    }

    static Poll(*) {
        state := this.ReadStatus()
        if ProcessExist(this.workerPid) {
            if (this.operation = "Apply" && state.name = "applying" && !this.HasActiveWork())
                AppLaunch.RequestShutdown()
            return
        }

        mode := this.operation
        SetTimer(this.workerPoll, 0)
        this.workerPid := 0
        this.operation := ""
        this.PostState()
        if (state.name = "ready" && mode = "Prepare" && state.version = this.offeredVersion) {
            if !this.HasActiveWork()
                this.BeginWorker("Apply", DllCall("GetCurrentProcessId", "UInt"))
            else
                this.Notify("Обновление готово", "Завершите текущую задачу, затем снова выберите обновление.")
        } else if (mode = "Check" && state.name = "available") {
            this.Offer(state.version, this.manualCheck)
        } else if (mode = "Check" && state.name = "current") {
            this.SetTray("")
            if this.manualCheck
                this.Notify("TypeMate обновлён", "Установлена актуальная версия " this.Version() ".")
        } else if (mode != "Check" || this.manualCheck) {
            this.Notify("Обновление TypeMate", state.message != "" ? state.message : "Попробуйте ещё раз.", "error")
        }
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
        if (version != this.announced || manual) {
            this.announced := version
            this.Notify("Доступен TypeMate " version, "Кнопка обновления есть в рабочей панели и в меню значка TypeMate.")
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
            . ',"busy":' (this.workerPid ? "true" : "false") ',"version":"' this.offeredVersion '"'
            . ',"operation":"' this.operation '","installedVersion":"' Dashboard.JsonEscape(installedVersion) '"}'
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static Notify(title, message, kind := "info") {
        NotificationCenter.Show(title, message, kind, 8500)
    }
}
