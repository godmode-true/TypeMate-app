param(
    [Parameter(Mandatory = $true)]
    [string]$ProgressPath,
    [string]$ModelId = "ai-forever/sage-fredt5-distilled-95m",
    [string]$FastModelId = "",
    [string]$LogPath = "",
    [string]$DownloadScriptPath = "",
    [switch]$Cuda
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$PythonVersion = "3.14.11"
# PythonCore x64 archive from the official Windows release manifest.
$PythonArchiveHash = "3CC72B5A42E613A1927F9FCF8C595760164FB488EC86DB37BDA4D6C6F0E75D6E"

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
        & $python.Exe @prefix -c "import sys, sysconfig; sys.exit(0 if sys.version_info[:2] == (3, 14) and sys.version_info[:3] >= tuple(map(int, sys.argv[1].split('.'))) and sysconfig.get_platform() == 'win-amd64' else 1)" $PythonVersion 2>$null
        return $LASTEXITCODE -eq 0
    } catch {
        return $false
    }
}

function Install-PythonRuntime {
    param([string]$SetupRoot)
    $runtime = Join-Path $SetupRoot "python-$PythonVersion"
    $executable = Join-Path $runtime "python.exe"
    if ((Test-Path -LiteralPath $executable -PathType Leaf) -and (Test-PythonCommand $executable)) {
        return $executable
    }

    $name = "python-$PythonVersion-amd64.zip"
    $id = [Guid]::NewGuid().ToString("N")
    $archive = Join-Path $SetupRoot "python-$id.zip"
    $incoming = Join-Path $SetupRoot "python-$id.incoming"
    Write-TypeMateProgress "running" 4 "sage_python_download" "python" $PythonVersion
    try {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 180 -OutFile $archive -Uri "https://www.python.org/ftp/python/$PythonVersion/$name"
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $PythonArchiveHash) {
            throw "error_python_archive_hash"
        }
        Write-TypeMateProgress "running" 6 "sage_python_install" "python" $PythonVersion
        Expand-Archive -LiteralPath $archive -DestinationPath $incoming
        if (-not (Test-PythonCommand (Join-Path $incoming "python.exe"))) {
            throw "error_python_not_visible"
        }

        # A damaged older directory can still belong to a running environment.
        # Give the replacement its own path and leave that environment intact.
        if (Test-Path -LiteralPath $runtime) {
            if (Test-PythonCommand $executable) { return $executable }
            $runtime = Join-Path $SetupRoot "python-$PythonVersion-$id"
            $executable = Join-Path $runtime "python.exe"
        }
        try {
            [IO.Directory]::Move($incoming, $runtime)
        } catch [IO.IOException] {
            if (-not (Test-PythonCommand $executable)) { throw }
        }
        return $executable
    } finally {
        [IO.File]::Delete($archive)
        if (([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($incoming)) -eq $SetupRoot) -and
            (Test-Path -LiteralPath $incoming -PathType Container)) {
            Remove-Item -LiteralPath $incoming -Recurse -Force
        }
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
    $args = @("-m", "pip", "install", "--disable-pip-version-check", "--only-binary=:all:") + $PipArguments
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
    $setupRoot = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ProgressPath))
    $python = $env:TYPEMATE_PYTHON
    if (-not (Test-PythonCommand $python)) {
        $python = Install-PythonRuntime $setupRoot
    }
    Write-TypeMateProgress "running" 8 "sage_python_found" "python" $PythonVersion

    # Keep the known working CPU environment available if GPU setup fails.
    $torchBuild = if ($Cuda) { "cu130" } else { "cpu" }
    $venv = Join-Path $setupRoot "venv-$PythonVersion"
    if ($Cuda) { $venv += "-$torchBuild" }
    $venvPython = Join-Path $venv "Scripts\python.exe"
    if (-not (Test-PythonCommand $venvPython)) {
        Invoke-Python -PythonCommand $python -Arguments @("-m", "venv", $venv)
        if (-not (Test-PythonCommand $venvPython)) {
            throw "error_python_not_visible"
        }
    }
    $python = $venvPython

    Install-PipPackage -PythonCommand $python -Label "PyMorphy3" -PipArguments @(
        "pymorphy3==2.0.6", "pymorphy3-dicts-ru==2.4.417150.4580142", "rumorph==0.8.0"
    ) -StartPercent 12 -EndPercent 16
    Install-PipPackage -PythonCommand $python -Label "PyTorch" -PipArguments @(
        "torch==2.14.1+$torchBuild", "--index-url", "https://download.pytorch.org/whl/$torchBuild"
    ) -StartPercent 16 -EndPercent 42 -Phase "torch"
    Install-PipPackage -PythonCommand $python -Label "Transformers" -PipArguments @("transformers==4.57.6") -StartPercent 42 -EndPercent 58
    Install-PipPackage -PythonCommand $python -Label "SentencePiece" -PipArguments @("sentencepiece==0.2.3") -StartPercent 58 -EndPercent 64

    Write-TypeMateProgress "running" 66 "sage_verify" "verify"
    Invoke-Python -PythonCommand $python -Arguments @(
        "-c", "import torch, transformers, sentencepiece, pymorphy3, rumorph; print('ok')"
    )

    if ($Cuda) {
        Invoke-Python -PythonCommand $python -Arguments @(
            "-c", "import torch; print(torch.ones(1, device='cuda').item(), torch.cuda.get_device_name())"
        )
    }

    # Only older installers can explicitly request a second download.
    if ($FastModelId -and $FastModelId -ne $ModelId) {
        Download-SageModel -PythonCommand $python -Model $ModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 68 -EndPercent 88
        Download-SageModel -PythonCommand $python -Model $FastModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 88 -EndPercent 98
    } else {
        Download-SageModel -PythonCommand $python -Model $ModelId -DownloadScriptPath $DownloadScriptPath -StartPercent 68 -EndPercent 98
    }
    $readyPath = Join-Path $setupRoot "sage.ready"
    $readyTemp = "$readyPath.$([Guid]::NewGuid().ToString('N')).tmp"
    $readyText = "python=$venvPython`nmodel=$ModelId`nreadyAt=$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))"
    $utf8 = New-Object System.Text.UTF8Encoding $true
    try {
        [IO.File]::WriteAllText($readyTemp, $readyText, $utf8)
        if (Test-Path -LiteralPath $readyPath) { [IO.File]::Replace($readyTemp, $readyPath, [NullString]::Value) }
        else { [IO.File]::Move($readyTemp, $readyPath) }
    } finally {
        [IO.File]::Delete($readyTemp)
    }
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
