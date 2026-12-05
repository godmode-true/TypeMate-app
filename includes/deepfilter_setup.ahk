class DeepFilterSetup {
    static version := "0.5.6"
    static assetName := "deep-filter-0.5.6-x86_64-pc-windows-msvc.exe"
    static downloadUrl := "https://github.com/Rikorose/DeepFilterNet/releases/download/v0.5.6/deep-filter-0.5.6-x86_64-pc-windows-msvc.exe"
    static downloadPid := 0
    static downloadCheckCallback := ""
    static downloadFinalizeCallback := ""

    static Init() {
        DirCreate(this.InstallDir())
        if this.FindInstallation().found
            this.WriteDownloadProgress("complete", 100, "DeepFilterNet загружен.")
    }

    static InstallDir() {
        return AppPaths.UserDataDir() "\DeepFilterNet"
    }

    static ExecutablePath() {
        return this.InstallDir() "\deep-filter.exe"
    }

    static FindInstallation() {
        path := this.ExecutablePath()
        if FileExist(path)
            return { found: true, path: path, version: this.version }
        return { found: false, path: "", version: "" }
    }

    static EnsureReady() {
        installed := this.FindInstallation()
        if installed.found
            return { ok: true, path: installed.path }

        if this.downloadPid && ProcessExist(this.downloadPid)
            return { ok: false, downloading: true, path: "", message: "Скачивается модуль очистки речи DeepFilterNet." }

        if this.StartDownload()
            return { ok: false, downloading: true, path: "", message: "Запущена загрузка модуля очистки речи DeepFilterNet." }

        return { ok: false, path: "", message: "Не удалось подготовить DeepFilterNet." }
    }

    static StartDownload() {
        if this.downloadPid && ProcessExist(this.downloadPid)
            return true

        try {
            DirCreate(this.InstallDir())
            scriptPath := this.EnsureDownloadScript()
            this.WriteDownloadProgress("running", -1, "Скачиваю DeepFilterNet " this.version ".")
            command := "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File " this
                .QuoteArg(scriptPath)
            HiddenProcess.Run(command, this.InstallDir(), &pid)
            this.downloadPid := pid
            this.StartDownloadMonitor()
            this.NotifyProgressChanged()
            return true
        } catch {
            this.WriteDownloadProgress("failed", 100, "Не удалось скачать DeepFilterNet.")
            this.NotifyProgressChanged()
            return false
        }
    }

    static StartDownloadMonitor() {
        if !IsObject(this.downloadCheckCallback)
            this.downloadCheckCallback := (*) => DeepFilterSetup.CheckDownload()
        SetTimer(this.downloadCheckCallback, 2000)
    }

    static CheckDownload(*) {
        if this.downloadPid && ProcessExist(this.downloadPid) {
            this.NotifyProgressChanged()
            return
        }

        hadDownload := this.downloadPid != 0
        this.downloadPid := 0
        if IsObject(this.downloadCheckCallback)
            SetTimer(this.downloadCheckCallback, 0)

        if !hadDownload
            return

        if !IsObject(this.downloadFinalizeCallback)
            this.downloadFinalizeCallback := (*) => DeepFilterSetup.FinalizeDownload()
        SetTimer(this.downloadFinalizeCallback, -800)
    }

    static FinalizeDownload(*) {
        if FileExist(this.ExecutablePath()) {
            this.WriteDownloadProgress("complete", 100, "DeepFilterNet загружен.")
            this.NotifyProgressChanged()
            try JobManager.ScheduleTranscriptionRetry(750)
            return
        }

        progress := this.ReadDownloadProgress()
        message := progress.message != ""
            ? progress.message
            : "DeepFilterNet не загрузился. Нажмите «Скачать» ещё раз."
        if (progress.status != "failed")
            this.WriteDownloadProgress("failed", 100, message)
        this.NotifyProgressChanged()
    }

    static EnsureDownloadScript() {
        scriptPath := this.InstallDir() "\download-deep-filter.ps1"
        progressPath := this.DownloadProgressPath()
        target := this.ExecutablePath()
        temp := this.InstallDir() "\deep-filter.exe.download"
        script := "
(
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$url = '__DOWNLOAD_URL__'
$target = '__TARGET_PATH__'
$temp = '__TEMP_PATH__'
$progressPath = '__PROGRESS_PATH__'
function Write-TypeMateProgress([string]$status, [int]$percent, [string]$message) {
    $payload = @{
        status = $status
        phase = 'deepFilter'
        percent = $percent
        message = $message
        updatedAt = (Get-Date).ToString('s')
    } | ConvertTo-Json -Compress
    Set-Content -LiteralPath $progressPath -Value $payload -Encoding UTF8
}
Write-TypeMateProgress 'running' -1 'Скачиваю DeepFilterNet.'
try {
$request = [System.Net.HttpWebRequest]::Create($url)
$request.UserAgent = 'TypeMate'
$response = $request.GetResponse()
$total = [int64]$response.ContentLength
$stream = $response.GetResponseStream()
$file = [System.IO.File]::Open($temp, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
$buffer = New-Object byte[] 1048576
$downloaded = [int64]0
$lastPercent = -2
$lastWrite = Get-Date
try {
    while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
        $file.Write($buffer, 0, $count)
        $downloaded += $count
        if ($total -gt 0) {
            $percent = [Math]::Min(99, [Math]::Floor(($downloaded * 100) / $total))
        } else {
            $percent = -1
        }
        $now = Get-Date
        if ($percent -ne $lastPercent -or ($now - $lastWrite).TotalSeconds -ge 1) {
            if ($percent -ge 0) {
                $message = 'Скачиваю DeepFilterNet: ' + $percent + '%.'
            } else {
                $message = 'Скачиваю DeepFilterNet.'
            }
            Write-TypeMateProgress 'running' $percent $message
            $lastPercent = $percent
            $lastWrite = $now
        }
    }
}
finally {
    $file.Close()
    $stream.Close()
    $response.Close()
}
if (-not (Test-Path -LiteralPath $temp) -or (Get-Item -LiteralPath $temp).Length -lt 1000000) {
    throw 'Downloaded DeepFilterNet binary is too small.'
}
if (Test-Path -LiteralPath $target) {
    Remove-Item -LiteralPath $target -Force
}
Move-Item -LiteralPath $temp -Destination $target -Force
Write-TypeMateProgress 'complete' 100 'DeepFilterNet загружен.'
} catch {
    if (Test-Path -LiteralPath $temp) {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
    $message = $_.Exception.Message
    if ([string]::IsNullOrWhiteSpace($message)) {
        $message = 'DeepFilterNet не загрузился.'
    }
    Write-TypeMateProgress 'failed' 100 $message
    exit 1
}
)"

        script := StrReplace(script, "__DOWNLOAD_URL__", this.EscapePowerShellSingleQuoted(this.downloadUrl))
        script := StrReplace(script, "__TARGET_PATH__", this.EscapePowerShellSingleQuoted(target))
        script := StrReplace(script, "__TEMP_PATH__", this.EscapePowerShellSingleQuoted(temp))
        script := StrReplace(script, "__PROGRESS_PATH__", this.EscapePowerShellSingleQuoted(progressPath))
        try FileDelete(scriptPath)
        FileAppend(Chr(0xFEFF) script, scriptPath, "UTF-8-RAW")
        return scriptPath
    }

    static ProgressSummary() {
        if this.FindInstallation().found {
            return {
                visible: false,
                title: "",
                text: "",
                mode: "idle",
                percent: 0,
                targetPanel: "dependenciesPanel"
            }
        }

        if this.downloadPid && ProcessExist(this.downloadPid) {
            percent := this.DownloadProgressPercent()
            message := this.DownloadProgressMessage()
            text := message != ""
                ? message
                : (percent >= 0 ? "Скачиваю DeepFilterNet — " percent "%" : "Скачиваю DeepFilterNet (~26 МБ).")
            return {
                visible: true,
                title: "Компоненты",
                text: text,
                mode: "running",
                percent: percent,
                targetPanel: "dependenciesPanel"
            }
        }

        progress := this.ReadDownloadProgress()
        if (progress.status = "failed") {
            return {
                visible: true,
                title: "Компоненты",
                text: progress.message != "" ? progress.message : "DeepFilterNet не загрузился.",
                mode: "failed",
                percent: 100,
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

    static DownloadProgressPercent() {
        return this.ReadDownloadProgress().percent
    }

    static DownloadProgressMessage() {
        return this.ReadDownloadProgress().message
    }

    static ReadDownloadProgress() {
        path := this.DownloadProgressPath()
        if !FileExist(path)
            return { status: "", percent: -1, message: "" }

        try text := FileRead(path, "UTF-8")
        catch
            return { status: "", percent: -1, message: "" }

        status := ""
        message := ""
        percent := -1
        if RegExMatch(text, '"status"\s*:\s*"([^"]*)"', &match)
            status := match[1]
        if RegExMatch(text, '"message"\s*:\s*"((?:\\"|[^"])*)"', &match)
            message := StrReplace(match[1], '\"', '"')
        if RegExMatch(text, '"percent"\s*:\s*(-?\d+)', &match)
            percent := Max(-1, Min(100, Integer(match[1])))

        return { status: status, percent: percent, message: message }
    }

    static WriteDownloadProgress(status, percent, message) {
        DirCreate(this.InstallDir())
        json := "{"
            . '"status":"' AppUtil.JsonEscape(status) '",'
            . '"phase":"deepFilter",'
            . '"percent":' percent ","
            . '"message":"' AppUtil.JsonEscape(message) '",'
            . '"updatedAt":"' AppUtil.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '"'
            . "}"
        AppUtil.WriteTextAtomic(this.DownloadProgressPath(), json)
    }

    static DownloadProgressPath() {
        return this.InstallDir() "\deep-filter.download.progress.json"
    }

    static NotifyProgressChanged() {
        try JobManager.PublishState()
        try Dashboard.PostJobSummary()
        try Dashboard.PostDependencySummary()
    }

    static EscapePowerShellSingleQuoted(text) {
        return StrReplace(text, "'", "''")
    }

    static QuoteArg(text) {
        text := StrReplace(text, "'", "''")
        return "'" text "'"
    }
}
