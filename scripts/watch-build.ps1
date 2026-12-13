param(
    [switch] $DesktopShortcut,
    [switch] $RestartRunningExe,
    [switch] $NoInitialBuild,
    [int] $DebounceMilliseconds = 800,
    [int] $PollMilliseconds = 500
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$buildScript = Join-Path $PSScriptRoot "build.ps1"
$sourceExtensions = @(".ahk", ".dll", ".js", ".json", ".ps1", ".py", ".txt", ".bin", ".tsv", ".lua", ".wav", ".png", ".ico", ".woff", ".c", ".h", ".def", ".xml")
$inputRoots = @("includes", "lib", "scripts", "native", "resources", "vscode-extension")

function Get-SourceSnapshot {
    $relativeStart = $repoRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar).Length + 1
    $files = Get-ChildItem -LiteralPath $repoRoot -Force | Where-Object {
        $inputRoots -contains $_.Name -or $_.Extension -eq ".ahk" -or $_.Name -eq "release-version.txt"
    } | ForEach-Object {
        if ($_.PSIsContainer) {
            Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force
        } else {
            $_
        }
    } | Where-Object {
        $sourceExtensions -contains $_.Extension.ToLowerInvariant()
    } | Sort-Object FullName

    return ($files | ForEach-Object {
        $relative = $_.FullName.Substring($relativeStart)
        "$relative|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)"
    }) -join "`n"
}

function Invoke-TypeMateBuild {
    $args = @("-File", $buildScript)

    if ($DesktopShortcut) {
        $args += "-DesktopShortcut"
    }

    if ($RestartRunningExe) {
        $args += "-RestartRunningExe"
    }

    $args += "-SkipSelfTest"

    Write-Host ""
    Write-Host "[$(Get-Date -Format HH:mm:ss)] Building TypeMate.exe..."

    try {
        & powershell -NoProfile -ExecutionPolicy Bypass @args
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Build failed with exit code $LASTEXITCODE."
            return
        }

        Write-Host "[$(Get-Date -Format HH:mm:ss)] Build OK."
    } catch {
        Write-Warning $_.Exception.Message
    }
}

if (-not $NoInitialBuild) {
    Invoke-TypeMateBuild
}

$lastSnapshot = Get-SourceSnapshot
$pending = $false
$lastChangeTime = Get-Date

Write-Host ""
Write-Host "Watching TypeMate sources. Press Ctrl+C to stop."
Write-Host "Restart running exe: $RestartRunningExe"

while ($true) {
    Start-Sleep -Milliseconds $PollMilliseconds

    $snapshot = Get-SourceSnapshot
    if ($snapshot -ne $lastSnapshot) {
        $lastSnapshot = $snapshot
        $pending = $true
        $lastChangeTime = Get-Date
        Write-Host "[$(Get-Date -Format HH:mm:ss)] Change detected."
        continue
    }

    if ($pending -and ((Get-Date) - $lastChangeTime).TotalMilliseconds -ge $DebounceMilliseconds) {
        $pending = $false
        Invoke-TypeMateBuild
        $lastSnapshot = Get-SourceSnapshot
    }
}
