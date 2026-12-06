class VibeSetup {
    static settingsSection := "Vibe"
    static packageId := "Thewh1teagle.vibe"
    static minimumRecommendedVersion := "3.0.6"
    static installerVersion := "3.0.19"
    static installerSha256 := "94045EA713C9D70CF1A5727CF4C1CC73117DE128526FA89D374F3FF530C7F5A3"
    static modelUrl := "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin"
    static modelFileName := "ggml-large-v3-turbo.bin"
    static modelSha256 := "1FC70F774D38EB169993AC391EEA357EF47C88757EF72EE5943879B7E8E2BC69"
    static installPid := 0
    static installMethod := ""
    static modelDownloadPid := 0
    static installCheckCallback := ""
    static modelCheckCallback := ""

    static Init() {
        installed := this.FindInstallation()
        if installed.found {
            this.MarkInstalled(installed)
            if this.IsOutdated(installed)
                this.MarkError("installWarning", "Установлен Vibe " installed.version ", рекомендуется " this.minimumRecommendedVersion "+.")
            if this.FindModel() = "" && FileExist(this.ModelProgressPath())
                this.StartModelDownload()
            return true
        }

        return false
    }

    static EnsureReady() {
        installed := this.FindInstallation()
        if !installed.found {
            if !this.StartInstall() {
                return {
                    ok: false,
                    code: "failed",
                    message: "Не удалось подготовить модуль распознавания. Проверьте интернет или установите Vibe вручную."
                }
            }
            return { ok: false, code: "installing_vibe", message: "Подготавливается модуль распознавания." }
        }

        this.MarkInstalled(installed)
        if this.IsOutdated(installed)
            this.StartInstall()

        modelPath := this.FindModel()
        if (modelPath = "") {
            if !this.StartModelDownload() {
                return {
                    ok: false,
                    code: "failed",
                    message: "Не удалось запустить загрузку языковой модели."
                }
            }
            return { ok: false, code: "downloading_model", message: "Скачивается языковая модель." }
        }

        sonaPath := this.SonaPath(installed.path)
        ffmpegPath := this.SidecarPath(installed.path, "ffmpeg.exe")
        if (sonaPath = "" || ffmpegPath = "") {
            return {
                ok: false,
                code: "failed",
                message: "Установка Vibe неполная: не найден sona.exe или ffmpeg.exe."
            }
        }

        return {
            ok: true,
            vibePath: installed.path,
            modelPath: modelPath,
            sonaPath: sonaPath,
            ffmpegPath: ffmpegPath
        }
    }

    static FindInstallation() {
        for key in this.RegistryKeys() {
            candidates := []
            try this.AddCandidate(candidates, RegRead(key, "InstallLocation"))
            try this.AddCandidate(candidates, RegRead(key, "DisplayIcon"))
            for path in candidates {
                if !FileExist(path)
                    continue
                version := ""
                try version := RegRead(key, "DisplayVersion")
                return { found: true, path: path, version: version != "" ? version : this.GetFileVersion(path) }
            }
        }

        localAppData := EnvGet("LOCALAPPDATA")
        path := localAppData != "" ? localAppData "\vibe\vibe.exe" : ""
        if (path != "" && FileExist(path))
            return { found: true, path: path, version: this.GetFileVersion(path) }

        return { found: false, path: "", version: "" }
    }

    static StartInstall(force := false) {
        if this.installPid && ProcessExist(this.installPid)
            return true

        installed := this.FindInstallation()
        if !force && installed.found && !this.IsOutdated(installed)
            return true

        return this.StartGithubInstall()
    }

    static StartGithubInstall() {
        try {
            scriptPath := this.EnsureGithubInstallerScript()
            command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File ' this.QuoteArg(scriptPath)
            HiddenProcess.Run(command, , &pid)
            this.installPid := pid
            this.installMethod := "github"
            this.StartInstallMonitor()
            NotificationCenter.Show("Распознавание", "Первая настройка модуля распознавания.", "info")
            return true
        } catch as err {
            this.MarkError("installError", err.Message)
            return this.StartWingetInstall()
        }
    }

    static StartWingetInstall() {
        if this.installPid && ProcessExist(this.installPid)
            return true

        command := 'winget.exe install --id ' this.packageId ' --version ' this.installerVersion ' --source winget --scope user --silent --accept-package-agreements --accept-source-agreements --disable-interactivity'
        try {
            HiddenProcess.Run(command, , &pid)
            this.installPid := pid
            this.installMethod := "winget"
            this.StartInstallMonitor()
            NotificationCenter.Show("Распознавание", "Установка модуля через winget.", "info")
            return true
        } catch as err {
            this.MarkError("installError", err.Message)
            return false
        }
    }

    static StartInstallMonitor() {
        if !IsObject(this.installCheckCallback)
            this.installCheckCallback := (*) => VibeSetup.CheckInstall()
        SetTimer(this.installCheckCallback, 3000)
    }

    static CheckInstall(*) {
        if this.installPid && ProcessExist(this.installPid) {
            this.NotifyProgressChanged()
            return
        }

        method := this.installMethod
        this.installPid := 0
        this.installMethod := ""

        installed := this.FindInstallation()
        if installed.found {
            this.MarkInstalled(installed)
            SetTimer(this.installCheckCallback, 0)
            if this.IsOutdated(installed)
                this.MarkError("installWarning", "Установлен Vibe " installed.version ", рекомендуется " this.minimumRecommendedVersion "+.")
            if (this.FindModel() = "")
                this.StartModelDownload()
            try JobManager.StartActiveTranscriptionIfNeeded()
            this.NotifyProgressChanged()
            return
        }

        if (method = "github" && this.StartWingetInstall())
            return

        this.MarkError("installError", "Не удалось установить Vibe " this.installerVersion ". Повторите загрузку из раздела «Компоненты».")
        SetTimer(this.installCheckCallback, 0)
        this.NotifyProgressChanged()
    }

    static EnsureGithubInstallerScript() {
        DirCreate(AppPaths.UserDataDir())
        DirCreate(this.InstallersDir())
        scriptPath := AppPaths.UserDataFile("install-vibe.ps1")
        installerName := "vibe_" this.installerVersion "_x64-setup.exe"
        installerUrl := "https://github.com/thewh1teagle/vibe/releases/download/v" this.installerVersion "/" installerName
        script := "
(
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$installerPath = '__BUNDLED_INSTALLER__'
$expectedHash = '__INSTALLER_SHA256__'
if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
    $installerPath = '__CACHED_INSTALLER__'
    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf) -or
        (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash -ne $expectedHash) {
        Invoke-WebRequest -UseBasicParsing -Uri '__INSTALLER_URL__' -TimeoutSec 180 -OutFile $installerPath
    }
}
if ((Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash -ne $expectedHash) {
    throw 'Vibe installer failed checksum verification.'
}
$process = Start-Process -FilePath $installerPath -ArgumentList '/S' -PassThru -WindowStyle Hidden
$process.WaitForExit()
if ($process.ExitCode -ne 0) {
    throw ('Vibe installer exited with code ' + $process.ExitCode)
}
)"
        script := StrReplace(script, "__BUNDLED_INSTALLER__", this.EscapePowerShellSingleQuoted(A_ScriptDir "\installers\" installerName))
        script := StrReplace(script, "__CACHED_INSTALLER__", this.EscapePowerShellSingleQuoted(this.InstallersDir() "\" installerName))
        script := StrReplace(script, "__INSTALLER_URL__", this.EscapePowerShellSingleQuoted(installerUrl))
        script := StrReplace(script, "__INSTALLER_SHA256__", this.installerSha256)
        try FileDelete(scriptPath)
        FileAppend(script, scriptPath, "UTF-8")
        return scriptPath
    }

    static FindModel() {
        envModel := EnvGet("TYPEMATE_VIBE_MODEL")
        if (envModel != "" && FileExist(envModel))
            return envModel

        modelDir := this.ModelDir()
        candidates := []
        names := [
            "ggml-large-v3-turbo.bin",
            "ggml-large-v3.bin",
            "ggml-medium.bin",
            "ggml-small.bin",
            "ggml-model.bin",
            "ggml-tiny.bin"
        ]

        for name in names {
            path := modelDir "\" name
            if this.IsUsableModel(path)
                candidates.Push(path)
        }

        if DirExist(modelDir) {
            Loop Files modelDir "\*.bin", "F" {
                if this.IsUsableModel(A_LoopFileFullPath)
                    candidates.Push(A_LoopFileFullPath)
            }
        }

        seen := Map()
        for path in candidates {
            key := StrLower(path)
            if seen.Has(key)
                continue
            seen[key] := true
            return path
        }

        return ""
    }

    static StartModelDownload(force := false) {
        if !force && this.FindModel() != ""
            return true

        if this.modelDownloadPid && ProcessExist(this.modelDownloadPid)
            return true

        DirCreate(this.ModelDir())
        target := this.ModelDir() "\" this.modelFileName
        temp := target ".download"
        progressPath := this.ModelProgressPath()
        scriptPath := this.EnsureModelDownloadScript(temp, target, progressPath)
        this.WriteModelProgress("running", -1, "Скачиваю языковую модель для распознавания.")
        command := "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " this.QuoteArg(scriptPath)

        try {
            HiddenProcess.Run(command, , &pid)
            this.modelDownloadPid := pid
            this.StartModelDownloadMonitor()
            this.NotifyProgressChanged()
            NotificationCenter.Show("Языковая модель", "Скачиваю модель, это большой файл.", "info", 6500)
            return true
        } catch as err {
            this.MarkError("modelDownloadError", err.Message)
            this.WriteModelProgress("failed", 100, "Не удалось скачать языковую модель.")
            this.NotifyProgressChanged()
            return false
        }
    }

    static EnsureModelDownloadScript(temp, target, progressPath) {
        DirCreate(AppPaths.UserDataDir())
        scriptPath := AppPaths.UserDataFile("download-vibe-model.ps1")
        script := "
(
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$url = '__MODEL_URL__'
$temp = '__TEMP_PATH__'
$target = '__TARGET_PATH__'
$progressPath = '__PROGRESS_PATH__'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
function Write-TypeMateProgress([string]$status, [int]$percent, [string]$message) {
    $payload = @{
        status = $status
        phase = 'model'
        percent = $percent
        message = $message
        updatedAt = (Get-Date).ToString('s')
    } | ConvertTo-Json -Compress
    Set-Content -LiteralPath $progressPath -Value $payload -Encoding UTF8
}
# Size and SHA-256 belong to the same pinned Whisper artifact.
$total = [int64]1624555275
$buffer = New-Object byte[] 1048576
$percent = 0
$lastPercent = -1
$failures = 0
try {
    $file = [IO.File]::Open($temp, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        if ($file.Length -gt $total) { $file.SetLength(0) }
        $file.Position = $file.Length
        while ($file.Position -lt $total) {
            $start = $file.Position
            $end = [Math]::Min($total - 1, $start + 32MB - 1)
            $response = $null
            $stream = $null
            try {
                $request = [Net.HttpWebRequest]::Create($url)
                $request.UserAgent = 'TypeMate'
                $request.Timeout = 20000
                $request.ReadWriteTimeout = 30000
                $request.AddRange($start, $end)
                $response = $request.GetResponse()
                if ([int]$response.StatusCode -ne 206 -or $response.Headers['Content-Range'] -cne ('bytes {0}-{1}/{2}' -f $start, $end, $total)) {
                    throw 'Сервер не подтвердил диапазон модели.'
                }
                $stream = $response.GetResponseStream()
                while ($file.Position -le $end) {
                    $count = $stream.Read($buffer, 0, [int][Math]::Min($buffer.Length, $end - $file.Position + 1))
                    if ($count -le 0) { throw 'Соединение с сервером прервалось.' }
                    $file.Write($buffer, 0, $count)
                    $percent = [int][Math]::Min(99, [Math]::Floor($file.Position * 100.0 / $total))
                    if ($percent -ne $lastPercent) {
                        Write-TypeMateProgress 'running' $percent ('Скачиваю языковую модель: ' + $percent + '%.')
                        $lastPercent = $percent
                    }
                }
                $failures = 0
            } catch {
                if ($file.Position -gt $start) { $failures = 0 }
                if ((++$failures) -ge 5) { throw }
                Write-TypeMateProgress 'running' $percent 'Связь прервалась. Продолжаю загрузку.'
                Start-Sleep -Seconds $failures
            } finally {
                if ($stream) { $stream.Dispose() }
                if ($response) { $response.Dispose() }
            }
        }
    } finally {
        $file.Dispose()
    }
    Write-TypeMateProgress 'running' 99 'Проверяю загруженную модель.'
    if ((Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash -ne '__MODEL_SHA256__') {
        [IO.File]::Delete($temp)
        throw 'Контрольная сумма модели не совпала. Запустите загрузку ещё раз.'
    }
    Move-Item -LiteralPath $temp -Destination $target -Force
    Write-TypeMateProgress 'complete' 100 'Языковая модель загружена.'
} catch {
    Write-TypeMateProgress 'failed' $percent $_.Exception.Message
    throw
}
)"
        script := StrReplace(script, "__MODEL_URL__", this.EscapePowerShellSingleQuoted(this.modelUrl))
        script := StrReplace(script, "__MODEL_SHA256__", this.modelSha256)
        script := StrReplace(script, "__TEMP_PATH__", this.EscapePowerShellSingleQuoted(temp))
        script := StrReplace(script, "__TARGET_PATH__", this.EscapePowerShellSingleQuoted(target))
        script := StrReplace(script, "__PROGRESS_PATH__", this.EscapePowerShellSingleQuoted(progressPath))
        try FileDelete(scriptPath)
        FileAppend(script, scriptPath, "UTF-8")
        return scriptPath
    }

    static StartModelDownloadMonitor() {
        if !IsObject(this.modelCheckCallback)
            this.modelCheckCallback := (*) => VibeSetup.CheckModelDownload()
        SetTimer(this.modelCheckCallback, 5000)
    }

    static CheckModelDownload(*) {
        if this.modelDownloadPid && ProcessExist(this.modelDownloadPid) {
            this.NotifyProgressChanged()
            return
        }

        this.modelDownloadPid := 0
        if (this.FindModel() != "") {
            SetTimer(this.modelCheckCallback, 0)
            this.WriteModelProgress("complete", 100, "Языковая модель загружена.")
            JobManager.StartActiveTranscriptionIfNeeded()
            this.NotifyProgressChanged()
            return
        }

        message := "Языковая модель не загрузилась."
        try {
            progress := FileRead(this.ModelProgressPath(), "UTF-8")
            if RegExMatch(progress, '"status"\s*:\s*"failed"') && RegExMatch(progress, '"message"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
                message := AppUtil.JsonUnescape(match[1])
        }
        this.MarkError("modelDownloadError", message)
        this.WriteModelProgress("failed", this.ModelProgressPercent(), message)
        SetTimer(this.modelCheckCallback, 0)
        this.NotifyProgressChanged()
    }

    static ProgressSummary() {
        if this.installPid && ProcessExist(this.installPid) {
            return {
                visible: true,
                title: "Подготовка TypeMate",
                text: "Подготавливаю распознавание. Это нужно один раз.",
                mode: "running",
                percent: -1,
                targetPanel: "dependenciesPanel"
            }
        }

        if this.modelDownloadPid && ProcessExist(this.modelDownloadPid) {
            percent := this.ModelProgressPercent()
            return {
                visible: true,
                title: "Подготовка TypeMate",
                text: percent >= 0 ? "Скачиваю языковую модель - " percent "%" : "Скачиваю языковую модель для распознавания.",
                mode: "running",
                percent: percent,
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

    static ModelProgressPercent() {
        path := this.ModelProgressPath()
        if !FileExist(path)
            return -1

        try text := FileRead(path, "UTF-8")
        catch
            return -1

        if RegExMatch(text, '"percent"\s*:\s*(-?\d+)', &match)
            return Max(-1, Min(100, Integer(match[1])))

        return -1
    }

    static WriteModelProgress(status, percent, message) {
        DirCreate(this.ModelDir())
        json := "{"
            . '"status":"' this.JsonEscape(status) '",'
            . '"phase":"model",'
            . '"percent":' percent ","
            . '"message":"' this.JsonEscape(message) '",'
            . '"updatedAt":"' this.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '"'
            . "}"
        this.WriteTextAtomic(this.ModelProgressPath(), json)
    }

    static WriteTextAtomic(path, text, encoding := "UTF-8") {
        return AppUtil.WriteTextAtomic(path, text, encoding)
    }

    static ModelProgressPath() {
        return this.ModelDir() "\" this.modelFileName ".progress.json"
    }

    static NotifyProgressChanged() {
        try JobManager.PublishState()
        try Dashboard.PostJobSummary()
        try Dashboard.PostDependencySummary()
    }

    static IsUsableModel(path) {
        if !FileExist(path)
            return false

        lower := StrLower(path)
        if InStr(lower, "silero") || InStr(lower, "vad") || InStr(lower, "segmentation") || InStr(lower, "speaker")
            return false

        try size := FileGetSize(path)
        catch
            size := 0
        return size > 50000000
    }

    static IsOutdated(installed) {
        if !installed.found
            return true
        if (installed.version = "")
            return false
        return this.CompareVersions(installed.version, this.minimumRecommendedVersion) < 0
    }

    static CompareVersions(left, right) {
        leftParts := StrSplit(RegExReplace(left, "[^\d.].*$"), ".")
        rightParts := StrSplit(RegExReplace(right, "[^\d.].*$"), ".")

        Loop 4 {
            leftValue := A_Index <= leftParts.Length && leftParts[A_Index] != "" ? Integer(leftParts[A_Index]) : 0
            rightValue := A_Index <= rightParts.Length && rightParts[A_Index] != "" ? Integer(rightParts[A_Index]) : 0
            if (leftValue < rightValue)
                return -1
            if (leftValue > rightValue)
                return 1
        }
        return 0
    }

    static ModelDir() {
        localAppData := EnvGet("LOCALAPPDATA")
        return (localAppData != "" ? localAppData : AppPaths.LocalAppDataDir()) "\github.com.thewh1teagle.vibe"
    }

    static SonaPath(vibePath) {
        return this.SidecarPath(vibePath, "sona.exe")
    }

    static SidecarPath(vibePath, fileName) {
        if (vibePath = "")
            return ""

        SplitPath(vibePath, , &dir)
        path := dir "\" fileName
        return FileExist(path) ? path : ""
    }

    static InstallersDir() {
        return AppPaths.LocalAppDataDir() "\TypeMate\Installers"
    }

    static AddCandidate(candidates, rawPath) {
        path := this.NormalizePath(rawPath)
        if (path = "")
            return

        for existing in candidates {
            if (StrLower(existing) = StrLower(path))
                return
        }
        candidates.Push(path)
    }

    static NormalizePath(rawPath) {
        rawPath := Trim(rawPath)
        if (rawPath = "")
            return ""

        if (SubStr(rawPath, 1, 1) = '"') {
            endQuote := InStr(rawPath, '"', , 2)
            if (endQuote > 2)
                rawPath := SubStr(rawPath, 2, endQuote - 2)
        }

        commaPos := InStr(rawPath, ",")
        if (commaPos > 0)
            rawPath := SubStr(rawPath, 1, commaPos - 1)

        rawPath := Trim(rawPath)
        if InStr(FileExist(rawPath), "D")
            return rawPath "\vibe.exe"

        return rawPath
    }

    static EscapePowerShellSingleQuoted(value) {
        return AppUtil.EscapePowerShellSingleQuoted(value)
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static RegistryKeys() {
        return [
            "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\vibe",
            "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\vibe",
            "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\vibe"
        ]
    }

    static MarkInstalled(installed) {
        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.settingsSection, "installed")
        IniWrite(installed.path, this.SettingsPath(), this.settingsSection, "path")
        IniWrite(installed.version, this.SettingsPath(), this.settingsSection, "version")
        IniWrite(this.IsOutdated(installed) ? "1" : "0", this.SettingsPath(), this.settingsSection, "outdated")
    }

    static MarkError(key, message) {
        DirCreate(AppPaths.UserDataDir())
        IniWrite(message, this.SettingsPath(), this.settingsSection, key)
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static GetFileVersion(path) {
        try return FileGetVersion(path)
        return ""
    }
}
