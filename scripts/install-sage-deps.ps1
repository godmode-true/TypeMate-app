param(
    [Parameter(Mandatory = $true)]
    [string]$ProgressPath,
    [string]$ModelId = "ai-forever/sage-fredt5-distilled-95m",
    [string]$FastModelId = "ai-forever/sage-fredt5-distilled-95m",
    [string]$LogPath = "",
    [string]$DownloadScriptPath = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-TypeMateProgress {
    param(
        [string]$Status,
        [int]$Percent,
        [string]$MessageKey,
        [string]$Phase = "sage",
        [string]$MessageParam = ""
    )
    $payload = [ordered]@{
        status = $Status
        phase = $Phase
        percent = $Percent
        messageKey = $MessageKey
        messageParam = $MessageParam
        updatedAt = (Get-Date).ToString("s")
    }
    $json = ($payload | ConvertTo-Json -Compress)
    $dir = Split-Path -Parent $ProgressPath
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $utf8 = New-Object System.Text.UTF8Encoding $true
    [System.IO.File]::WriteAllText($ProgressPath, $json, $utf8)
}

function Write-LogLine {
    param([string]$Line)
    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        return
    }
    $utf8 = New-Object System.Text.UTF8Encoding $true
    [System.IO.File]::AppendAllText($LogPath, $Line + [Environment]::NewLine, $utf8)
}

function Get-PythonInvocation {
    param([string]$Command)
    if (Test-Path -LiteralPath $Command -PathType Leaf) {
        return @{ Exe = $Command; Arguments = @() }
    }
    $parts = $Command -split "\s+", 2
    $prefix = @()
    if ($parts.Length -gt 1) { $prefix = $parts[1] -split "\s+" }
    return @{ Exe = $parts[0]; Arguments = $prefix }
}

function Test-PythonCommand {
    param([string]$Command)
    if ([string]::IsNullOrWhiteSpace($Command)) { return $false }
    try {
        $python = Get-PythonInvocation $Command
        $prefix = $python.Arguments
        & $python.Exe @prefix -c "import struct, sys; sys.exit(0 if sys.version_info[:2] == (3, 12) and struct.calcsize('P') == 8 else 1)" 2>$null
        return $LASTEXITCODE -eq 0
    } catch {
        return $false
    }
}

function Resolve-PythonCommand {
    $candidates = @()
    if ($env:TYPEMATE_PYTHON) {
        $candidates += $env:TYPEMATE_PYTHON
    }
    $candidates += @("py -3.12", "python3", "python")
    $localRoot = Join-Path $env:LOCALAPPDATA "Programs\Python"
    if (Test-Path -LiteralPath $localRoot) {
        Get-ChildItem -LiteralPath $localRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object {
                $candidates += (Join-Path $_.FullName "python.exe")
            }
    }
    $storeRoot = Join-Path $env:LOCALAPPDATA "Python"
    if (Test-Path -LiteralPath $storeRoot) {
        Get-ChildItem -LiteralPath $storeRoot -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object {
                $candidates += (Join-Path $_.FullName "python.exe")
            }
    }
    foreach ($candidate in $candidates) {
        if ($candidate -in @("python", "python3")) {
            $application = Get-Command $candidate -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $application -or $application.Source -match '\\Microsoft\\WindowsApps\\python3?\.exe$') { continue }
        }
        if (Test-PythonCommand $candidate) {
            return $candidate
        }
    }
    return ""
}

function Install-PythonWithWinget {
    Write-TypeMateProgress "running" 4 "sage_python_winget" "python"
    $winget = (Get-Command winget -ErrorAction SilentlyContinue).Source
    if (-not $winget) {
        throw "error_python_winget_unavailable"
    }
    & $winget install --id Python.Python.3.12 -e --source winget `
        --scope user --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "error_python_winget_failed"
    }
    Start-Sleep -Seconds 4
    $resolved = Resolve-PythonCommand
    if (-not $resolved) {
        throw "error_python_not_visible"
    }
    return $resolved
}

function Install-Python {
    try {
        return Install-PythonWithWinget
    } catch {
        $reason = $_.Exception.Message
        Write-LogLine "WinGet Python setup: $reason"
    }

    Write-TypeMateProgress "running" 4 "sage_python_download" "python"
    $installer = Join-Path ([IO.Path]::GetTempPath()) ("TypeMate-Python-" + [guid]::NewGuid().ToString("N") + ".exe")
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 180 -OutFile $installer -Uri "https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe"
        $signature = Get-AuthenticodeSignature -LiteralPath $installer
        if ($signature.Status -ne "Valid" -or $signature.SignerCertificate.Subject -notmatch '(^|, )CN=Python Software Foundation(,|$)') {
            throw "error_python_installer_signature"
        }
        Write-TypeMateProgress "running" 6 "sage_python_install" "python"
        $installerArgs = @("/quiet", "InstallAllUsers=0", "Include_launcher=0", "AssociateFiles=0", "Shortcuts=0",
            "PrependPath=0", "Include_pip=1", "Include_test=0")
        $process = Start-Process -FilePath $installer -ArgumentList $installerArgs -PassThru -WindowStyle Hidden
        if (-not $process.WaitForExit(900000) -or $process.ExitCode -notin @(0, 3010)) {
            throw "error_python_installer_failed"
        }
        $resolved = Resolve-PythonCommand
        if (-not $resolved) { throw "error_python_not_visible" }
        return $resolved
    } finally {
        if (Test-Path -LiteralPath $installer) { [IO.File]::Delete($installer) }
    }
}

function Invoke-Python {
    param(
        [string]$PythonCommand,
        [string[]]$Arguments
    )
    $python = Get-PythonInvocation $PythonCommand
    $exe = $python.Exe
    $prefixArgs = $python.Arguments
    & $exe @prefixArgs @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "error_python_command_failed"
    }
}

function Resolve-PythonExecutablePath {
    param([string]$PythonCommand)
    if ([string]::IsNullOrWhiteSpace($PythonCommand)) {
        return ""
    }
    if (Test-Path -LiteralPath $PythonCommand) {
        return (Resolve-Path -LiteralPath $PythonCommand).Path
    }
    $python = Get-PythonInvocation $PythonCommand
    $exe = $python.Exe
    $prefixArgs = $python.Arguments
    try {
        $resolved = & $exe @prefixArgs -c "import sys; print(sys.executable)" 2>$null
        if ($LASTEXITCODE -eq 0 -and $resolved) {
            return $resolved.Trim()
        }
    } catch {
        return ""
    }
    return ""
}

function Install-PipPackage {
    param(
        [string]$PythonCommand,
        [string]$Label,
        [string[]]$PipArguments,
        [int]$StartPercent,
        [int]$EndPercent,
        [string]$Phase = "pip"
    )
    Write-TypeMateProgress "running" $StartPercent "sage_install_package" $Phase $Label
    $args = @("-m", "pip", "install", "--upgrade") + $PipArguments
    Invoke-Python -PythonCommand $PythonCommand -Arguments $args
    Write-TypeMateProgress "running" $EndPercent "sage_package_done" $Phase $Label
}

function Download-SageModel {
    param(
        [string]$PythonCommand,
        [string]$Model,
        [string]$DownloadScriptPath,
        [int]$StartPercent,
        [int]$EndPercent
    )
    if (-not (Test-Path -LiteralPath $DownloadScriptPath)) {
        throw "error_model_script_missing"
    }
    Write-TypeMateProgress "running" $StartPercent "sage_download_model" "model"
    $python = Get-PythonInvocation $PythonCommand
    $exe = $python.Exe
    $prefixArgs = $python.Arguments
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $modelArgs = $prefixArgs + @($DownloadScriptPath, $Model, $StartPercent, $EndPercent)
    $psi.Arguments = ($modelArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    while ($null -ne ($line = $process.StandardOutput.ReadLine())) {
        try {
            $payload = $line | ConvertFrom-Json
            if ($null -ne $payload.percent -and $payload.messageKey) {
                Write-TypeMateProgress "running" ([int]$payload.percent) ([string]$payload.messageKey) "model" ([string]$payload.messageParam)
            }
        } catch {
            Write-LogLine $line
        }
    }
    $process.WaitForExit()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($stderr) { Write-LogLine $stderr }
    if ($process.ExitCode -ne 0) {
        throw "error_model_download_failed"
    }
}

try {
    Write-TypeMateProgress "running" 0 "sage_bootstrap" "bootstrap"
    $python = Resolve-PythonCommand
    if (-not $python) {
        $python = Install-Python
    } else {
        Write-TypeMateProgress "running" 8 "sage_python_found" "python"
    }

    $venv = Join-Path (Split-Path -Parent $ProgressPath) "venv"
    $venvPython = Join-Path $venv "Scripts\python.exe"
    if (-not (Test-PythonCommand $venvPython)) {
        Invoke-Python -PythonCommand $python -Arguments @("-m", "venv", $venv)
        if (-not (Test-PythonCommand $venvPython)) {
            throw "error_python_not_visible"
        }
    }
    $python = $venvPython

    Install-PipPackage -PythonCommand $python -Label "pip" -PipArguments @("pip") -StartPercent 10 -EndPercent 12
    Install-PipPackage -PythonCommand $python -Label "PyMorphy3" -PipArguments @(
        "pymorphy3", "pymorphy3-dicts-ru"
    ) -StartPercent 12 -EndPercent 16
    Install-PipPackage -PythonCommand $python -Label "PyTorch" -PipArguments @(
        "torch", "--index-url", "https://download.pytorch.org/whl/cpu"
    ) -StartPercent 16 -EndPercent 42 -Phase "torch"
    Install-PipPackage -PythonCommand $python -Label "Transformers" -PipArguments @("transformers>=4.49,<5") -StartPercent 42 -EndPercent 58
    Install-PipPackage -PythonCommand $python -Label "SentencePiece" -PipArguments @("sentencepiece") -StartPercent 58 -EndPercent 64

    Write-TypeMateProgress "running" 66 "sage_verify" "verify"
    Invoke-Python -PythonCommand $python -Arguments @(
        "-c", "import torch, transformers, sentencepiece, pymorphy3; print('ok')"
    )

    # Download both tiers: the accurate model (background scan) and, when it is a
    # different model, the lightweight fast model (live typing).
    if ($FastModelId -and $FastModelId -ne $ModelId) {
        Download-SageModel -PythonCommand $python -Model $ModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 68 -EndPercent 88
        Download-SageModel -PythonCommand $python -Model $FastModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 88 -EndPercent 98
    } else {
        Download-SageModel -PythonCommand $python -Model $ModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 68 -EndPercent 98
    }
    $readyPath = Join-Path (Split-Path -Parent $ProgressPath) "sage.ready"
    $pythonExe = Resolve-PythonExecutablePath $python
    if (-not $pythonExe) { $pythonExe = $python }
    $readyText = "python=$pythonExe`nmodel=$ModelId`nreadyAt=$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))"
    $utf8 = New-Object System.Text.UTF8Encoding $true
    [System.IO.File]::WriteAllText($readyPath, $readyText, $utf8)
    Write-TypeMateProgress "complete" 100 "sage_complete" "complete"
    exit 0
} catch {
    $messageKey = "sage_failed"
    $messageParam = [string]$_.Exception.Message
    if ([string]::IsNullOrWhiteSpace($messageParam)) {
        $messageParam = "error_setup_failed"
    }
    Write-TypeMateProgress "failed" 100 $messageKey "failed" $messageParam
    exit 1
}
