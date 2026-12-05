class SageSetup {
    static settingsSection := "Sage"
    static defaultModelId := "ai-forever/sage-fredt5-distilled-95m"
    static defaultFastModelId := "ai-forever/sage-fredt5-distilled-95m"
    static fallbackModelId := "ai-forever/sage-fredt5-distilled-95m"
    static setupPid := 0
    static serverPid := 0
    static serverStarting := false
    static setupCheckCallback := ""
    static setupFinalizeCallback := ""
    static pingReadyUntilTick := 0
    static pingInFlight := false

    static Init() {
        this.EnsureRuntimeScripts()
        this.ReadProgress()
        if !this.ReadyMarkerExists()
            return false

        this.EnsureReadyMarkerPython()
        return this.IsFullyReady()
    }

    static InstallDir() {
        return AppPaths.UserDataDir() "\Sage"
    }

    static EnsureRuntimeScripts() {
        runtimeScriptsDir := this.RuntimeScriptsDir()
        DirCreate(runtimeScriptsDir)
        for fileName in [
            "sage_correction_lib.py",
            "sage-correction-server.py",
            "sage-correction-client.py",
            "sage-correction-cli.py",
            "sage-download-model.py",
            "russian_morph_lib.py",
            "russian-morph-cli.py",
            "install-sage-deps.ps1",
        ] {
            targetPath := runtimeScriptsDir "\" fileName
            sourcePath := this.FindRuntimeScriptSource(fileName)
            if (sourcePath = "") {
                if (fileName = "install-sage-deps.ps1")
                    this.EnsureInstallerScriptBom(targetPath)
                continue
            }
            try FileDelete(targetPath)
            if (fileName = "install-sage-deps.ps1") {
                content := FileRead(sourcePath, "UTF-8")
                FileAppend(Chr(0xFEFF) content, targetPath, "UTF-8-RAW")
            } else {
                FileCopy(sourcePath, targetPath, true)
            }
        }
        this.EnsureWordFormsDictionary(runtimeScriptsDir)
        return runtimeScriptsDir
    }

    static FindRuntimeScriptSource(fileName) {
        for candidate in [
            A_ScriptDir "\..\scripts\" fileName,
            A_ScriptDir "\scripts\" fileName,
            AppPaths.RuntimeFile("scripts\" fileName),
        ] {
            if (candidate = "" || !FileExist(candidate))
                continue
            ; Prefer a source outside the runtime target so FileInstall seeds can still be refreshed from repo.
            targetPath := this.RuntimeScriptsDir() "\" fileName
            if (AppUtil.PathKey(candidate) = AppUtil.PathKey(targetPath))
                continue
            return candidate
        }
        return ""
    }

    static EnsureInstallerScriptBom(scriptPath) {
        if (scriptPath = "" || !FileExist(scriptPath))
            return
        try content := FileRead(scriptPath, "UTF-8-RAW")
        catch
            return
        if (SubStr(content, 1, 1) = Chr(0xFEFF))
            return
        try FileDelete(scriptPath)
        try FileAppend(Chr(0xFEFF) content, scriptPath, "UTF-8-RAW")
    }

    static EnsureWordFormsDictionary(runtimeScriptsDir) {
        ; The Russian word-form dictionary gates safe-autocorrect. It is large
        ; (~45 MB), so copy it next to the server script only when missing or the
        ; size changed instead of rewriting it on every launch.
        target := runtimeScriptsDir "\russian_word_forms.txt"
        source := ""
        for candidate in [
            A_ScriptDir "\..\resources\russian_word_forms.txt",
            A_ScriptDir "\resources\russian_word_forms.txt",
            AppPaths.RussianWordFormsPath(),
        ] {
            if (candidate = "" || !FileExist(candidate))
                continue
            if (AppUtil.PathKey(candidate) = AppUtil.PathKey(target))
                continue
            source := candidate
            break
        }
        if (source = "")
            return
        needCopy := !FileExist(target)
        if !needCopy {
            try needCopy := FileGetSize(source) != FileGetSize(target)
            catch
                needCopy := true
        }
        if needCopy
            try FileCopy(source, target, true)
    }

    static RuntimeScriptsDir() {
        return AppPaths.RuntimeDir() "\scripts"
    }

    static CliScriptPath() {
        path := this.RuntimeScriptsDir() "\sage-correction-cli.py"
        return FileExist(path) ? path : ""
    }

    static ServerScriptPath() {
        path := this.RuntimeScriptsDir() "\sage-correction-server.py"
        return FileExist(path) ? path : ""
    }

    static DownloadModelScriptPath() {
        path := this.RuntimeScriptsDir() "\sage-download-model.py"
        return FileExist(path) ? path : ""
    }

    static InstallerScriptPath() {
        path := this.RuntimeScriptsDir() "\install-sage-deps.ps1"
        return FileExist(path) ? path : ""
    }

    static ModelId() {
        value := IniRead(this.SettingsPath(), this.settingsSection, "modelId", this.defaultModelId)
        return value != "" ? value : this.defaultModelId
    }

    static FastModelId() {
        value := IniRead(this.SettingsPath(), this.settingsSection, "fastModelId", this.defaultFastModelId)
        return value != "" ? value : this.defaultFastModelId
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static ReadyMarkerPath() {
        return this.InstallDir() "\sage.ready"
    }

    static ProgressPath() {
        return this.InstallDir() "\setup.progress.json"
    }

    static SetupLogPath() {
        return this.InstallDir() "\setup.log"
    }

    static PythonCommandLooksValid(command) {
        if (command = "")
            return false
        tempDir := AppPaths.UserDataDir() "\sage-temp"
        DirCreate(tempDir)
        outPath := tempDir "\python-version.txt"
        errPath := tempDir "\python-version.err.txt"
        exitCode := this.RunPythonCapture(command, "import sys; print(sys.version)", outPath, errPath)
        return exitCode = 0 && FileExist(outPath)
    }

    static RunPythonCapture(command, code, outPath, errPath := "") {
        if (errPath = "")
            errPath := outPath ".err"
        try FileDelete(outPath)
        try FileDelete(errPath)
        q := Chr(34)
        return HiddenProcess.RunWithOutputWait(command " -c " q code q, AppPaths.UserDataDir() "\sage-temp", outPath, errPath)
    }

    static FindPython() {
        marker := this.ReadReadyMarker()
        if (marker.python != "" && FileExist(marker.python)) {
            quoted := this.QuoteArg(marker.python)
            if this.PythonCommandLooksValid(quoted)
                return quoted
        }

        for candidate in [EnvGet("TYPEMATE_PYTHON"), "py -3", "python", "python3"] {
            candidate := Trim(candidate)
            if (candidate = "")
                continue
            if (candidate = "python" || candidate = "python3") {
                candidate := AppUtil.FindOnPath(candidate ".exe")
                if (candidate = "" || RegExMatch(candidate, "i)\\Microsoft\\WindowsApps\\python3?\.exe$"))
                    continue
                candidate := this.QuoteArg(candidate)
            }
            quoted := candidate
            if !InStr(candidate, " ") && SubStr(candidate, 1, 1) != Chr(34)
                quoted := this.QuoteArg(candidate)
            if this.PythonCommandLooksValid(quoted)
                return quoted
        }

        localRoot := EnvGet("LOCALAPPDATA") "\Programs\Python"
        if DirExist(localRoot) {
            loop files localRoot "\Python*\python.exe", "F" {
                quoted := this.QuoteArg(A_LoopFileFullPath)
                if this.PythonCommandLooksValid(quoted)
                    return quoted
            }
        }

        storeRoot := EnvGet("LOCALAPPDATA") "\Python"
        if DirExist(storeRoot) {
            loop files storeRoot, "D" {
                exe := A_LoopFileFullPath "\python.exe"
                if !FileExist(exe)
                    continue
                quoted := this.QuoteArg(exe)
                if this.PythonCommandLooksValid(quoted)
                    return quoted
            }
        }

        for programRoot in [EnvGet("ProgramFiles"), EnvGet("ProgramFiles(x86)")] {
            if (programRoot = "")
                continue
            loop files programRoot "\Python*\python.exe", "R" {
                quoted := this.QuoteArg(A_LoopFileFullPath)
                if this.PythonCommandLooksValid(quoted)
                    return quoted
            }
        }
        return ""
    }

    static ReadReadyMarker() {
        marker := { python: "", model: "", readyAt: "" }
        if !FileExist(this.ReadyMarkerPath())
            return marker

        try text := FileRead(this.ReadyMarkerPath(), "UTF-8")
        catch
            return marker

        for line in StrSplit(text, "`n", "`r") {
            if InStr(line, "python=") = 1
                marker.python := Trim(SubStr(line, 8))
            else if InStr(line, "model=") = 1
                marker.model := Trim(SubStr(line, 7))
            else if InStr(line, "readyAt=") = 1
                marker.readyAt := Trim(SubStr(line, 9))
        }
        return marker
    }

    static ResolvePythonExecutable(command) {
        command := Trim(command)
        if (command = "")
            return ""
        if FileExist(command)
            return command

        tempDir := AppPaths.UserDataDir() "\sage-temp"
        DirCreate(tempDir)
        outPath := tempDir "\python-executable.txt"
        errPath := tempDir "\python-executable.err.txt"
        parts := StrSplit(command, " ", , 2)
        quoted := parts.Length > 1 ? this.QuoteArg(parts[1]) " " parts[2] : this.QuoteArg(parts[1])
        exitCode := this.RunPythonCapture(quoted, "import sys; print(sys.executable)", outPath, errPath)
        if exitCode = 0 && FileExist(outPath) {
            path := Trim(FileRead(outPath, "UTF-8"), "`r`n `t")
            if (path != "" && FileExist(path))
                return path
        }
        return ""
    }

    static EnsureReadyMarkerPython() {
        marker := this.ReadReadyMarker()
        if (marker.python != "" && FileExist(marker.python))
            return marker.python

        for candidate in ["py -3", "python", "python3"] {
            path := this.ResolvePythonExecutable(candidate)
            if (path != "" && this.PythonCommandLooksValid(this.QuoteArg(path))) {
                if this.ReadyMarkerExists()
                    this.WriteReadyMarker(path)
                return path
            }
        }

        localRoot := EnvGet("LOCALAPPDATA") "\Programs\Python"
        if DirExist(localRoot) {
            loop files localRoot "\Python*\python.exe", "F" {
                if this.PythonCommandLooksValid(this.QuoteArg(A_LoopFileFullPath)) {
                    if this.ReadyMarkerExists()
                        this.WriteReadyMarker(A_LoopFileFullPath)
                    return A_LoopFileFullPath
                }
            }
        }

        storeRoot := EnvGet("LOCALAPPDATA") "\Python"
        if DirExist(storeRoot) {
            loop files storeRoot, "D" {
                exe := A_LoopFileFullPath "\python.exe"
                if !FileExist(exe)
                    continue
                if this.PythonCommandLooksValid(this.QuoteArg(exe)) {
                    if this.ReadyMarkerExists()
                        this.WriteReadyMarker(exe)
                    return exe
                }
            }
        }
        return ""
    }

    static PackagesReady(python := "") {
        if (python = "")
            python := this.FindPython()
        if (python = "")
            return false

        tempDir := AppPaths.UserDataDir() "\sage-temp"
        DirCreate(tempDir)
        outPath := tempDir "\packages-check.txt"
        errPath := tempDir "\packages-check.err.txt"
        exitCode := this.RunPythonCapture(python, "import torch, transformers, sentencepiece; print('ok')", outPath, errPath)
        return exitCode = 0 && FileExist(outPath) && InStr(FileRead(outPath, "UTF-8"), "ok")
    }

    static IsFullyReady() {
        installed := this.FindInstallation()
        return installed.ready
    }

    static ReadyMarkerExists() {
        return FileExist(this.ReadyMarkerPath())
    }

    static IsMarkedComplete() {
        if this.ReadyMarkerExists()
            return true
        progress := this.ReadProgressRaw()
        return progress.status = "complete"
    }

    static FindInstallation() {
        python := this.FindPython()
        cliPath := this.CliScriptPath()
        markerReady := this.ReadyMarkerExists()
        packagesReady := markerReady || (python != "" && this.PackagesReady(python))
        ready := python != "" && cliPath != "" && markerReady
        if !markerReady
            ready := ready && packagesReady
        return {
            ready: ready,
            python: python,
            cliPath: cliPath,
            packagesReady: packagesReady,
            markerReady: markerReady,
            modelId: this.ModelId(),
            runtimeScriptsDir: this.RuntimeScriptsDir()
        }
    }

    static EnsureReady() {
        this.EnsureRuntimeScripts()
        installed := this.FindInstallation()
        if installed.ready
            return { ok: true, ready: installed, message: "Sage готов." }

        if this.setupPid && ProcessExist(this.setupPid) {
            progress := this.ReadProgress()
            return {
                ok: false,
                ready: installed,
                installing: true,
                message: progress.message != "" ? progress.message : "Настраивается Sage для проверки текста."
            }
        }

        if !this.StartSetup()
            return { ok: false, ready: installed, message: this.FailureMessage("Не удалось запустить настройку Sage.") }

        progress := this.ReadProgress()
        return {
            ok: false,
            ready: installed,
            installing: true,
            message: progress.message != "" ? progress.message : "Запущена настройка Sage."
        }
    }

    static StartSetup(force := false) {
        if this.setupPid && ProcessExist(this.setupPid)
            return true

        if !force && this.IsFullyReady()
            return true

        try {
            DirCreate(this.InstallDir())
            scriptPath := this.InstallerScriptPath()
            if !FileExist(scriptPath)
                throw Error("Не найден install-sage-deps.ps1")

            try FileDelete(this.ReadyMarkerPath())
            this.WriteProgress("running", 0, "Подготавливаю Sage для проверки текста.", "bootstrap", "sage_bootstrap")
            logPath := this.SetupLogPath()
            try FileDelete(logPath)
            command := "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "
                . this.QuoteArg(scriptPath)
                . " -ProgressPath " this.QuoteArg(this.ProgressPath())
                . " -ModelId " this.QuoteArg(this.ModelId())
                . " -FastModelId " this.QuoteArg(this.FastModelId())
                . " -LogPath " this.QuoteArg(logPath)
                . " -DownloadScriptPath " this.QuoteArg(this.DownloadModelScriptPath())
            HiddenProcess.Run(command, this.InstallDir(), &pid)
            this.setupPid := pid
            this.StartSetupMonitor()
            this.NotifyProgressChanged()
            NotificationCenter.Show("Sage", "Первая настройка проверки текста. Это нужно один раз.", "info")
            return true
        } catch as err {
            this.WriteProgress("failed", 100, err.Message, "failed")
            this.NotifyProgressChanged()
            return false
        }
    }

    static StartSetupMonitor() {
        if !IsObject(this.setupCheckCallback)
            this.setupCheckCallback := (*) => SageSetup.CheckSetup()
        SetTimer(this.setupCheckCallback, 2000)
    }

    static CheckSetup(*) {
        if this.setupPid && ProcessExist(this.setupPid) {
            this.NotifyProgressChanged()
            return
        }

        hadSetup := this.setupPid != 0
        this.setupPid := 0
        if IsObject(this.setupCheckCallback)
            SetTimer(this.setupCheckCallback, 0)

        if !hadSetup
            return

        if !IsObject(this.setupFinalizeCallback)
            this.setupFinalizeCallback := (*) => SageSetup.FinalizeSetup()
        SetTimer(this.setupFinalizeCallback, -800)
    }

    static FinalizeSetup(*) {
        progress := this.ReadProgress()
        if this.ReadyMarkerExists() || progress.status = "complete" {
            pythonPath := this.EnsureReadyMarkerPython()
            this.WriteReadyMarker(pythonPath)
            this.WriteProgress("complete", 100, "Sage готов к работе.", "complete", "sage_complete")
            this.NotifyProgressChanged()
            return
        }

        if this.IsFullyReady() {
            this.WriteReadyMarker()
            this.WriteProgress("complete", 100, "Sage готов к работе.", "complete", "sage_complete")
            this.NotifyProgressChanged()
            return
        }

        message := progress.status = "failed" && progress.message != ""
            ? progress.message
            : "Не удалось настроить Sage. Проверьте интернет и нажмите «Установить» ещё раз."
        this.WriteProgress("failed", progress.percent >= 0 ? progress.percent : 0, message, "failed", "sage_failed", progress.messageParam)
        this.NotifyProgressChanged()
    }

    static WriteReadyMarker(pythonPath := "") {
        DirCreate(this.InstallDir())
        if (pythonPath = "") {
            marker := this.ReadReadyMarker()
            pythonPath := marker.python
        }
        if (pythonPath = "") {
            for candidate in ["py -3", "python", "python3"] {
                path := this.ResolvePythonExecutable(candidate)
                if (path != "") {
                    pythonPath := path
                    break
                }
            }
        }
        markerText := ""
        if (pythonPath != "")
            markerText .= "python=" pythonPath "`n"
        markerText .= "model=" this.ModelId() "`nreadyAt=" FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")
        AppUtil.WriteTextAtomic(this.ReadyMarkerPath(), markerText, "UTF-8")
    }

    static FailureMessage(defaultMessage := "") {
        if this.IsMarkedComplete() && this.FindPython() != "" && this.CliScriptPath() != ""
            return ""
        progress := this.ReadProgress()
        if (progress.status = "failed" && progress.message != "" && !this.LooksLikeSuccessMessage(progress.message))
            return progress.message
        return defaultMessage != "" ? defaultMessage : "Sage не готов."
    }

    static LooksLikeSuccessMessage(message) {
        text := Trim(message)
        return text != "" && (InStr(text, "готов") || InStr(text, "ready", false))
    }

    static ProgressSummary() {
        if this.IsFullyReady() || (this.IsMarkedComplete() && this.FindPython() != "" && this.CliScriptPath() != "") {
            return {
                visible: false,
                title: "",
                text: "",
                mode: "idle",
                percent: 0,
                targetPanel: "dependenciesPanel"
            }
        }

        if this.setupPid && ProcessExist(this.setupPid) {
            progress := this.ReadProgress()
            text := progress.message != ""
                ? progress.message
                : "Настраиваю Sage для проверки текста."
            return {
                visible: true,
                title: "Подготовка TypeMate",
                text: text,
                mode: "running",
                percent: progress.percent,
                targetPanel: "dependenciesPanel"
            }
        }

        progress := this.ReadProgress()
        if (progress.status = "complete") {
            return {
                visible: false,
                title: "",
                text: "",
                mode: "idle",
                percent: 0,
                targetPanel: "dependenciesPanel"
            }
        }

        if (progress.status = "failed") {
            return {
                visible: true,
                title: "Компоненты",
                text: progress.message != "" ? progress.message : "Не удалось настроить Sage.",
                mode: "failed",
                percent: progress.percent >= 0 ? progress.percent : 0,
                targetPanel: "dependenciesPanel"
            }
        }

        return {
            visible: false,
            title: "",
            text: "",
            mode: "idle",
            percent: 0,
            targetPanel: "dependenciesPanel"
        }
    }

    static DependencyProgressView() {
        if !(this.setupPid && ProcessExist(this.setupPid))
            return ""

        progress := this.ReadProgress()
        return {
            mode: "running",
            state: "Установка",
            detail: progress.message != "" ? progress.message : "Настраивается Sage.",
            progressVisible: true,
            progressPercent: progress.percent
        }
    }

    static ReadProgress() {
        raw := this.ReadProgressRaw()
        if raw.status = "failed" && this.ReadyMarkerExists() {
            this.WriteProgress("complete", 100, "Sage готов к работе.", "complete", "sage_complete")
            raw := this.ReadProgressRaw()
        }
        resolvedMessage := this.ResolveProgressMessage(raw)
        return {
            status: raw.status,
            percent: raw.percent,
            phase: raw.phase,
            messageKey: raw.messageKey,
            messageParam: raw.messageParam,
            message: resolvedMessage != "" ? resolvedMessage : raw.message,
        }
    }

    static ReadProgressRaw() {
        path := this.ProgressPath()
        if !FileExist(path)
            return { status: "", percent: -1, message: "", phase: "", messageKey: "", messageParam: "" }

        try text := FileRead(path, "UTF-8")
        catch
            return { status: "", percent: -1, message: "", phase: "", messageKey: "", messageParam: "" }

        text := RegExReplace(text, "^\x{FEFF}")
        status := ""
        message := ""
        phase := ""
        messageKey := ""
        messageParam := ""
        percent := -1
        if RegExMatch(text, '"status"\s*:\s*"([^"]*)"', &match)
            status := match[1]
        if RegExMatch(text, '"phase"\s*:\s*"([^"]*)"', &match)
            phase := match[1]
        if RegExMatch(text, '"messageKey"\s*:\s*"([^"]*)"', &match)
            messageKey := match[1]
        if RegExMatch(text, '"messageParam"\s*:\s*"((?:\\"|[^"])*)"', &match)
            messageParam := StrReplace(match[1], '\"', '"')
        if RegExMatch(text, '"message"\s*:\s*"((?:\\"|[^"])*)"', &match)
            message := StrReplace(match[1], '\"', '"')
        if RegExMatch(text, '"percent"\s*:\s*(-?\d+)', &match)
            percent := Max(-1, Min(100, Integer(match[1])))
        return {
            status: status,
            message: message,
            phase: phase,
            messageKey: messageKey,
            messageParam: messageParam,
            percent: percent,
        }
    }

    static ResolveProgressMessage(raw) {
        key := IsObject(raw) && raw.HasOwnProp("messageKey") ? raw.messageKey : ""
        param := IsObject(raw) && raw.HasOwnProp("messageParam") ? raw.messageParam : ""
        switch key {
            case "sage_bootstrap":
                return "Подготавливаю Sage для проверки текста…"
            case "sage_python_winget":
                return "Подготавливаю Python 3.12…"
            case "sage_python_download":
                return "Скачиваю Python 3.12 с python.org…"
            case "sage_python_install":
                return "Устанавливаю Python 3.12…"
            case "sage_python_found":
                return "Python 3 найден."
            case "sage_install_package":
                return "Устанавливаю " this.LocalizePackageName(param) "…"
            case "sage_package_done":
                return this.LocalizePackageName(param) " установлен."
            case "sage_verify":
                return "Проверяю пакеты Sage…"
            case "sage_download_model":
                return "Скачиваю модель Sage…"
            case "sage_model_tokenizer":
                return "Скачиваю токенизатор Sage…"
            case "sage_model_weights":
                return "Скачиваю нейросеть Sage…"
            case "sage_model_done":
                return "Модель Sage загружена."
            case "sage_complete":
                return "Sage готов к работе."
            case "sage_failed":
                return this.MapSetupError(param)
            default:
                return ""
        }
    }

    static LocalizePackageName(name) {
        switch name {
            case "PyTorch", "Transformers", "SentencePiece", "PyMorphy3", "pip":
                return name
            default:
                return name != "" ? name : "пакет"
        }
    }

    static MapSetupError(code) {
        switch code {
            case "error_python_winget_unavailable":
                return "Python 3 не найден, а winget недоступен. Установите Python 3 вручную с python.org."
            case "error_python_winget_failed":
                return "winget не смог установить Python 3. Установите Python 3 вручную с python.org."
            case "error_python_installer_signature":
                return "Подпись установщика Python не подтверждена. Повторите установку из раздела «Компоненты»."
            case "error_python_installer_failed":
                return "Установщик Python завершился с ошибкой. Повторите установку из раздела «Компоненты»."
            case "error_python_not_visible":
                return "Python 3 установлен, но TypeMate пока не видит python.exe. Перезапустите TypeMate."
            case "error_python_command_failed":
                return "Команда Python завершилась с ошибкой."
            case "error_model_script_missing":
                return "Не найден скрипт загрузки модели Sage."
            case "error_model_download_failed":
                return "Не удалось скачать модель Sage."
            case "error_setup_failed":
                return "Не удалось настроить Sage."
            default:
                return code != "" ? code : "Не удалось настроить Sage."
        }
    }

    static WriteProgress(status, percent, message, phase := "sage", messageKey := "", messageParam := "") {
        DirCreate(this.InstallDir())
        json := "{"
        json .= '"status":"' AppUtil.JsonEscape(status) '",'
        json .= '"phase":"' AppUtil.JsonEscape(phase) '",'
        json .= '"percent":' percent ","
        if (messageKey != "")
            json .= '"messageKey":"' AppUtil.JsonEscape(messageKey) '",'
        if (messageParam != "")
            json .= '"messageParam":"' AppUtil.JsonEscape(messageParam) '",'
        json .= '"message":"' AppUtil.JsonEscape(message) '",'
        json .= '"updatedAt":"' AppUtil.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '"'
        json .= "}"
        AppUtil.WriteTextAtomic(this.ProgressPath(), json)
    }

    static NotifyProgressChanged() {
        try JobManager.PublishState()
        try Dashboard.PostJobSummary()
        try Dashboard.PostDependencySummary()
    }

    static ClientScriptPath() {
        path := this.RuntimeScriptsDir() "\sage-correction-client.py"
        return FileExist(path) ? path : ""
    }

    static EndpointFilePath() {
        return this.InstallDir() "\server.endpoint.json"
    }

    static StartingFilePath() {
        return this.InstallDir() "\server.starting.json"
    }

    static ReadServerEndpoint() {
        path := this.EndpointFilePath()
        if !FileExist(path)
            return Map()
        try text := FileRead(path, "UTF-8")
        catch
            return Map()

        endpoint := Map()
        if RegExMatch(text, '"host"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            endpoint["host"] := this.JsonUnescape(match[1])
        if RegExMatch(text, '"port"\s*:\s*(\d+)', &match)
            endpoint["port"] := Integer(match[1])
        if RegExMatch(text, '"pid"\s*:\s*(\d+)', &match)
            endpoint["pid"] := Integer(match[1])
        if RegExMatch(text, '"token"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            endpoint["token"] := this.JsonUnescape(match[1])
        if RegExMatch(text, '"model"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            endpoint["model"] := this.JsonUnescape(match[1])
        if !endpoint.Has("host") || endpoint["host"] = ""
            endpoint["host"] := "127.0.0.1"
        return endpoint
    }

    static ReadStartingLock() {
        path := this.StartingFilePath()
        if !FileExist(path)
            return Map()
        try text := FileRead(path, "UTF-8")
        catch
            return Map()
        lock := Map()
        if RegExMatch(text, '"pid"\s*:\s*(\d+)', &match)
            lock["pid"] := Integer(match[1])
        if RegExMatch(text, '"model"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            lock["model"] := this.JsonUnescape(match[1])
        pid := lock.Has("pid") ? lock["pid"] : 0
        if (pid && !ProcessExist(pid)) {
            try FileDelete(path)
            return Map()
        }
        return lock
    }

    static FindRunningSageServerPid() {
        try {
            for process in ComObjGet("winmgmts:").ExecQuery(
                "Select ProcessId, CommandLine from Win32_Process where Name='python.exe' or Name='pythonw.exe' or Name='pyw.exe'"
            ) {
                commandLine := process.CommandLine
                if (commandLine != "" && InStr(commandLine, "sage-correction-server"))
                    return Integer(process.ProcessId)
            }
        } catch {
            return 0
        }
        return 0
    }

    static IsServerRunning() {
        endpoint := this.ReadServerEndpoint()
        if !endpoint.Has("port") || endpoint["port"] <= 0
            return false
        pid := endpoint.Has("pid") ? endpoint["pid"] : 0
        if (pid && !ProcessExist(pid))
            return false
        if (this.pingReadyUntilTick && A_TickCount < this.pingReadyUntilTick)
            return true
        return this.PingServer()
    }

    static PingServer() {
        ; Avoid stampedes: concurrent EnsureServerRunning waiters used to share one
        ; ping.out.json and delete each other's output, so a live Sage never looked ready.
        if this.pingInFlight
            return this.pingReadyUntilTick && A_TickCount < this.pingReadyUntilTick

        clientPath := this.ClientScriptPath()
        installed := this.FindInstallation()
        if (clientPath = "" || installed.python = "")
            return false

        tempDir := AppPaths.UserDataDir() "\sage-temp"
        DirCreate(tempDir)
        stamp := A_TickCount "-" DllCall("GetCurrentProcessId", "UInt")
        outPath := tempDir "\ping-" stamp ".out.json"
        errPath := tempDir "\ping-" stamp ".err.txt"
        this.pingInFlight := true
        try {
            try FileDelete(outPath)
            try FileDelete(errPath)
            ; installed.python is already QuoteArg'd by FindPython().
            command := installed.python " " this.QuoteArg(clientPath)
                . " --endpoint-file " this.QuoteArg(this.EndpointFilePath())
                . " --ping"
            exitCode := HiddenProcess.RunWithOutputWait(command, tempDir, outPath, errPath, 12000)
            if (exitCode != 0 || !FileExist(outPath))
                return false
            try response := FileRead(outPath, "UTF-8")
            catch
                return false
            ready := InStr(response, '"ready":true') || InStr(response, '"ready": true')
            if ready
                this.pingReadyUntilTick := A_TickCount + 3000
            return ready
        } finally {
            this.pingInFlight := false
            try FileDelete(outPath)
            try FileDelete(errPath)
        }
    }

    static EnsureServerRunning(timeoutMs := 120000, cancelCallback := "") {
        if this.IsServerRunning()
            return true

        ; Reentrancy guard: the Sleep loops below yield to other AHK timers and
        ; hotkeys, so a second trigger could otherwise enter during the model
        ; load window and spawn a duplicate 1.7B server. If a start is already in
        ; progress, just wait for it instead of launching another process.
        if this.serverStarting {
            deadline := A_TickCount + timeoutMs
            while (A_TickCount < deadline) {
                if (cancelCallback != "" && cancelCallback.Call())
                    return false
                if this.IsServerRunning()
                    return true
                if !this.serverStarting
                    break
                Sleep 300
            }
            return this.IsServerRunning()
        }

        this.serverStarting := true
        try {
            return this._StartServer(timeoutMs, cancelCallback)
        } finally {
            this.serverStarting := false
        }
    }

    static _StartServer(timeoutMs, cancelCallback := "") {
        installed := this.FindInstallation()
        if !installed.ready || installed.python = ""
            return false

        serverPath := this.ServerScriptPath()
        clientPath := this.ClientScriptPath()
        if (serverPath = "" || clientPath = "")
            return false

        ; Reuse a live server only when it is already serving the configured
        ; accurate model. If the model changed (e.g. an upgrade switched the
        ; default from the 95M model to sage-fredt5-large), the old process is
        ; killed and restarted so the new model actually takes effect.
        endpoint := this.ReadServerEndpoint()
        endpointModel := endpoint.Has("model") ? endpoint["model"] : ""
        modelMatches := (endpointModel = "" || endpointModel = this.ModelId())
        if endpoint.Has("pid") && endpoint["pid"] && ProcessExist(endpoint["pid"]) && modelMatches {
            this.serverPid := endpoint["pid"]
            deadline := A_TickCount + Min(timeoutMs, 15000)
            while (A_TickCount < deadline) {
                if (cancelCallback != "" && cancelCallback.Call())
                    return false
                if this.IsServerRunning()
                    return true
                Sleep 300
            }
        }

        starting := this.ReadStartingLock()
        if starting.Has("pid") && starting["pid"] && ProcessExist(starting["pid"]) {
            this.serverPid := starting["pid"]
            deadline := A_TickCount + Max(timeoutMs, 300000)
            while (A_TickCount < deadline) {
                if (cancelCallback != "" && cancelCallback.Call())
                    return false
                if this.IsServerRunning()
                    return true
                if !ProcessExist(starting["pid"])
                    break
                Sleep 300
            }
            ; Peer is still loading the model — do not start a second copy.
            if ProcessExist(starting["pid"])
                return this.IsServerRunning()
            if this.IsServerRunning()
                return true
        }

        ; Last-chance guard: do not spawn a second model while any Sage
        ; server process is still loading (endpoint not written yet).
        existingSagePid := this.FindRunningSageServerPid()
        if (existingSagePid) {
            this.serverPid := existingSagePid
            deadline := A_TickCount + Max(timeoutMs, 300000)
            while (A_TickCount < deadline) {
                if (cancelCallback != "" && cancelCallback.Call())
                    return false
                if this.IsServerRunning()
                    return true
                if !ProcessExist(existingSagePid)
                    break
                Sleep 300
            }
            if ProcessExist(existingSagePid)
                return this.IsServerRunning()
            if this.IsServerRunning()
                return true
        }

        if endpoint.Has("pid") && endpoint["pid"] && ProcessExist(endpoint["pid"]) && !modelMatches {
            try ProcessClose(endpoint["pid"])
        }
        if this.serverPid && ProcessExist(this.serverPid) {
            try ProcessClose(this.serverPid)
        }
        this.serverPid := 0
        ; Do not delete a live starter lock here — only clear a stale endpoint.
        try FileDelete(this.EndpointFilePath())

        command := installed.python " " this.QuoteArg(serverPath)
            . " --serve --endpoint-file " this.QuoteArg(this.EndpointFilePath())
            . " --model " this.QuoteArg(this.ModelId())
            . " --threads auto"
        HiddenProcess.Run(command, this.InstallDir(), &pid)
        this.serverPid := pid
        try ProcessSetPriority("Normal", pid)

        deadline := A_TickCount + Max(timeoutMs, 180000)
        while (A_TickCount < deadline) {
            if (cancelCallback != "" && cancelCallback.Call())
                return false
            if this.IsServerRunning()
                return true
            if !ProcessExist(pid)
                break
            Sleep 300
        }
        return false
    }

    static StopServer() {
        endpoint := this.ReadServerEndpoint()
        starting := this.ReadStartingLock()
        pid := endpoint.Has("pid") ? endpoint["pid"] : this.serverPid
        if (!pid && starting.Has("pid"))
            pid := starting["pid"]
        if pid && ProcessExist(pid) {
            try ProcessClose(pid)
        }
        this.serverPid := 0
        try FileDelete(this.EndpointFilePath())
        try FileDelete(this.StartingFilePath())
    }

    static ApplyToTexts(texts, &appliedCount := 0, &reviewRows := unset, progressCallback := "", cancelCallback := "") {
        return this.ApplyToTextsInternal(texts, &appliedCount, &reviewRows, progressCallback, cancelCallback, true)
    }

    static ApplyToTextsInternal(texts, &appliedCount := 0, &reviewRows := unset, progressCallback := "", cancelCallback := "", ensureServer := true) {
        appliedCount := 0
        if IsSet(reviewRows)
            reviewRows := []
        if !IsObject(texts) || texts.Length = 0
            return texts

        ; One unit at a time keeps X/X honest; warm the model before the first 0/total.
        if (texts.Length > 1) {
            if ensureServer {
                ready := this.EnsureReady()
                if !ready.ok
                    return texts
                if !this.EnsureServerRunning()
                    return texts
            }
            output := []
            total := texts.Length
            if (progressCallback != "")
                progressCallback.Call(0, total)
            index := 1
            while (index <= total) {
                if (cancelCallback != "" && cancelCallback.Call()) {
                    while (index <= total) {
                        output.Push(texts[index])
                        index += 1
                    }
                    return output
                }
                batch := [texts[index]]
                oneApplied := 0
                oneRows := []
                chunk := this.ApplyToTextsInternal(batch, &oneApplied, &oneRows, "", "", false)
                if IsObject(chunk) && chunk.Length >= 1
                    output.Push(chunk[1])
                else
                    output.Push(texts[index])
                appliedCount += oneApplied
                if IsSet(reviewRows) && IsObject(oneRows) {
                    for row in oneRows
                        reviewRows.Push(row)
                }
                if (progressCallback != "")
                    progressCallback.Call(index, total)
                index += 1
            }
            return output
        }

        if ensureServer {
            ready := this.EnsureReady()
            if !ready.ok
                return texts
            if !this.EnsureServerRunning()
                return texts
            installed := ready.ready
        } else {
            installed := this.FindInstallation()
            if !installed.ready && !(installed.markerReady && installed.python != "" && installed.cliPath != "")
                return texts
        }

        clientPath := this.ClientScriptPath()
        if (clientPath = "" || installed.python = "")
            return texts
        tempDir := AppPaths.UserDataDir() "\sage-temp"
        DirCreate(tempDir)
        stamp := FormatTime(A_Now, "yyyyMMdd-HHmmss") "-" A_TickCount
        inputPath := tempDir "\input-" stamp ".txt"
        outputPath := tempDir "\output-" stamp ".json"
        stderrPath := tempDir "\error-" stamp ".txt"

        inputText := ""
        for index, value in texts {
            line := StrReplace(StrReplace(StrReplace(value, "`r`n", " "), "`r", " "), "`n", " ")
            ; Match VS Code: send raw speech to Sage. Masking with U+E000 hid typos and
            ; broke agreement fixes that the extension still surfaces.
            inputText .= (index > 1 ? "`n" : "") line
        }

        try FileDelete(inputPath)
        try FileDelete(outputPath)
        try FileDelete(stderrPath)
        ; UTF-8-RAW avoids a BOM on every unit — the extension never sends one.
        try FileAppend(inputText, inputPath, "UTF-8-RAW")

        ; Do not shell-redirect via cmd.exe: `> "C:\path\file"` fails with
        ; «Синтаксическая ошибка в имени файла» and Sage never writes --output.
        ; Same CreateProcess redirect pattern as PingServer.
        ; installed.python is already QuoteArg'd by FindPython().
        command := installed.python " " this.QuoteArg(clientPath)
            . " --endpoint-file " this.QuoteArg(this.EndpointFilePath())
            . " --input " this.QuoteArg(inputPath)
            . " --output " this.QuoteArg(outputPath)
        exitCode := HiddenProcess.RunWithOutputWait(command, tempDir, stderrPath, stderrPath)
        if (exitCode != 0 || !FileExist(outputPath))
            return texts

        try jsonLines := StrSplit(FileRead(outputPath, "UTF-8"), "`n", "`r")
        catch
            return texts

        if (jsonLines.Length < texts.Length)
            return texts

        output := []
        for index, original in texts {
            line := index <= jsonLines.Length ? Trim(StrReplace(jsonLines[index], Chr(0xFEFF))) : ""
            item := line != "" ? this.ParseJsonObject(line) : Map()
            originalLine := StrReplace(StrReplace(StrReplace(original, "`r`n", " "), "`r", " "), "`n", " ")
            ; Silent SRT polish: write the same safe suggestion spans VS Code shows.
            if IsObject(item) && item.Has("auto_applied") && item["auto_applied"] && item.Has("applied")
                && item["applied"] != "" && StrCompare(item["applied"], originalLine, true) != 0 {
                output.Push(item["applied"])
                appliedCount += 1
                if IsSet(reviewRows)
                    reviewRows.Push({ before: originalLine, after: item["applied"], kind: "auto" })
            } else {
                output.Push(original)
                if IsSet(reviewRows) && IsObject(item) && item.Has("changed") && item["changed"]
                    && item.Has("corrected") && item["corrected"] != ""
                    && StrCompare(item["corrected"], originalLine, true) != 0 {
                    reviewRows.Push({ before: originalLine, after: item["corrected"], kind: "suggest" })
                }
            }
        }
        if (progressCallback != "")
            progressCallback.Call(texts.Length, texts.Length)
        return output
    }

    static ParseJsonObject(jsonText) {
        object := Map()
        if RegExMatch(jsonText, '"original"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            object["original"] := this.JsonUnescape(match[1])
        if RegExMatch(jsonText, '"corrected"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            object["corrected"] := this.JsonUnescape(match[1])
        if RegExMatch(jsonText, '"applied"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            object["applied"] := this.JsonUnescape(match[1])
        if RegExMatch(jsonText, '"accepted"\s*:\s*(true|false)', &match)
            object["accepted"] := match[1] = "true"
        if RegExMatch(jsonText, '"auto_applied"\s*:\s*(true|false)', &match)
            object["auto_applied"] := match[1] = "true"
        if RegExMatch(jsonText, '"changed"\s*:\s*(true|false)', &match)
            object["changed"] := match[1] = "true"
        return object
    }

    static JsonUnescape(value) {
        value := StrReplace(value, '\\"', '"')
        value := StrReplace(value, '\\n', "`n")
        value := StrReplace(value, '\\r', "`r")
        value := StrReplace(value, '\\t', "`t")
        value := StrReplace(value, '\\\\', '\')
        return value
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static Status() {
        if this.setupPid && ProcessExist(this.setupPid) {
            progress := this.ReadProgress()
            return {
                mode: "running",
                label: "Sage",
                detail: progress.message != "" ? progress.message : "Настраивается Sage."
            }
        }

        installed := this.FindInstallation()
        if installed.ready || (installed.markerReady && installed.python != "" && installed.cliPath != "") {
            return { mode: "ready", label: "Sage", detail: "Модель: " installed.modelId }
        }

        progress := this.ReadProgress()
        if (progress.status = "failed" && !installed.markerReady) {
            return { mode: "failed", label: "Sage", detail: progress.message }
        }

        if installed.python = ""
            return { mode: "missing", label: "Sage", detail: "Будет установлен Python 3 и пакеты Sage." }

        if !installed.packagesReady
            return { mode: "missing", label: "Sage", detail: "Будут установлены PyTorch, Transformers и SentencePiece." }

        return { mode: "missing", label: "Sage", detail: "Ожидается завершение настройки Sage." }
    }
}
