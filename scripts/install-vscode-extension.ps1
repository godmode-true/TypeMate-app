param(
    [switch] $RestartCode,
    [switch] $SkipProfiles
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot "vscode-extension\typemate-vscode"
$manifest = Join-Path $source "package.json"
$vsixBuilder = Join-Path $PSScriptRoot "build-vscode-extension-vsix.ps1"
$vsixPath = Join-Path $repoRoot "resources\vscode\typemate-vscode.vsix"
$profileInstaller = Join-Path $repoRoot "resources\vscode\install-profile-extension.ps1"

function Get-EditorCliPaths {
    $candidates = @()

    $localAppData = [Environment]::GetFolderPath("LocalApplicationData")
    $programFiles = [Environment]::GetFolderPath("ProgramFiles")
    $programFilesX86 = [Environment]::GetFolderPath("ProgramFilesX86")

    if ($localAppData) {
        $candidates += Join-Path $localAppData "Programs\cursor\resources\app\bin\cursor.cmd"
        $candidates += Join-Path $localAppData "Programs\Microsoft VS Code\bin\code.cmd"
    }
    if ($programFiles) {
        $candidates += Join-Path $programFiles "Microsoft VS Code\bin\code.cmd"
    }
    if ($programFilesX86) {
        $candidates += Join-Path $programFilesX86 "Microsoft VS Code\bin\code.cmd"
    }

    foreach ($commandName in @("cursor.cmd", "cursor", "code.cmd", "code")) {
        $command = Get-Command $commandName -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command -and $command.Source) {
            $candidates += $command.Source
        }
    }

    $editors = @()
    foreach ($candidate in $candidates | Where-Object { $_ } | Select-Object -Unique) {
        if (-not (Test-Path -LiteralPath $candidate)) {
            continue
        }
        $lowerPath = $candidate.ToLowerInvariant()
        if ($lowerPath -match '\\cursor\\resources\\app\\bin\\cursor\.cmd$') {
            $editors += [pscustomobject]@{
                Path = [System.IO.Path]::GetFullPath($candidate)
                Kind = "cursor"
            }
        }
    }

    foreach ($candidate in $candidates | Where-Object { $_ } | Select-Object -Unique) {
        if (-not (Test-Path -LiteralPath $candidate)) {
            continue
        }
        $lowerPath = $candidate.ToLowerInvariant()
        if ($lowerPath -match '\\microsoft vs code\\') {
            $editors += [pscustomobject]@{
                Path = [System.IO.Path]::GetFullPath($candidate)
                Kind = "code"
            }
        }
    }

    return $editors | Sort-Object Kind, Path -Unique
}

function Install-ExtensionWithEditorCli {
    param(
        [Parameter(Mandatory)][string] $EditorCli,
        [Parameter(Mandatory)][string] $Vsix,
        [string] $ProfileName
    )

    $arguments = @()
    if (-not [string]::IsNullOrWhiteSpace($ProfileName)) {
        $arguments += "--profile"
        $arguments += $ProfileName
    }
    $arguments += "--install-extension"
    $arguments += $Vsix
    $arguments += "--force"

    & $EditorCli @arguments
    if ($LASTEXITCODE -ne 0) {
        $targetName = if ($ProfileName) { "profile '$ProfileName'" } else { "default profile" }
        throw "Editor CLI failed to install TypeMate extension into $targetName."
    }
}

function Remove-StaleExtensionDirs {
    param(
        [Parameter(Mandatory)][string] $ExtensionsDir,
        [Parameter(Mandatory)][string] $ExtensionId,
        [Parameter(Mandatory)][string] $KeepVersion
    )

    if (-not (Test-Path -LiteralPath $ExtensionsDir)) {
        return
    }

    $pattern = "$ExtensionId-*"
    foreach ($dir in @(Get-ChildItem -LiteralPath $ExtensionsDir -Directory -Filter $pattern -ErrorAction SilentlyContinue)) {
        if ($dir.Name -eq "$ExtensionId-$KeepVersion") {
            continue
        }
        try {
            Remove-Item -LiteralPath $dir.FullName -Recurse -Force
            Write-Host "Removed stale extension folder: $($dir.Name)"
        } catch {
            Write-Warning "Could not remove stale extension folder '$($dir.Name)': $($_.Exception.Message)"
        }
    }
}

function Sync-ExtensionDirectory {
    param(
        [Parameter(Mandatory)][string] $Source,
        [Parameter(Mandatory)][string] $Target
    )

    if (Test-Path -LiteralPath $Target) {
        Remove-Item -LiteralPath $Target -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $Target | Out-Null
    Copy-Item -Path (Join-Path $Source "*") -Destination $Target -Recurse -Force
}

if (-not (Test-Path -LiteralPath $manifest)) {
    throw "VS Code extension manifest not found: $manifest"
}
if (-not (Test-Path -LiteralPath $vsixBuilder)) {
    throw "VS Code extension VSIX builder not found: $vsixBuilder"
}
if ((-not $SkipProfiles) -and (-not (Test-Path -LiteralPath $profileInstaller))) {
    throw "VS Code profile installer not found: $profileInstaller"
}

$package = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifest | ConvertFrom-Json
$extensionId = "$($package.publisher).$($package.name)"
$extensionDirName = "$extensionId-$($package.version)"
$cursorExtensionsDir = Join-Path $env:USERPROFILE ".cursor\extensions"
$codeExtensionsDir = Join-Path $env:USERPROFILE ".vscode\extensions"
$cursorExtensionDir = Join-Path $cursorExtensionsDir $extensionDirName
$codeExtensionDir = Join-Path $codeExtensionsDir $extensionDirName

& $vsixBuilder -OutputPath $vsixPath | Out-Host

$editorClis = @(Get-EditorCliPaths)
if (-not $editorClis.Count) {
    throw "Cursor/VS Code CLI was not found. Install Cursor or VS Code and enable the shell command, then run this script again."
}

foreach ($editorCli in $editorClis) {
    Write-Host "Installing TypeMate extension $($package.version) with $($editorCli.Path) ($($editorCli.Kind))"
    Install-ExtensionWithEditorCli -EditorCli $editorCli.Path -Vsix $vsixPath -ProfileName ""
}

Sync-ExtensionDirectory -Source $source -Target $cursorExtensionDir
Sync-ExtensionDirectory -Source $source -Target $codeExtensionDir

Remove-StaleExtensionDirs -ExtensionsDir $cursorExtensionsDir -ExtensionId $extensionId -KeepVersion $package.version
Remove-StaleExtensionDirs -ExtensionsDir $codeExtensionsDir -ExtensionId $extensionId -KeepVersion $package.version

if (-not $SkipProfiles) {
    & $profileInstaller -ExtensionDir $codeExtensionDir -ExtensionId $extensionId -Version $package.version | Out-Host
}

Write-Host "Installed TypeMate extension $($package.version)."
Write-Host "Reload VS Code now: Ctrl+Shift+P -> Developer: Reload Window"
Write-Host "Until reload, the extension host keeps the old extension list and TypeMate will not activate."

if ($RestartCode) {
    $editorProcesses = @(Get-Process Code, Cursor -ErrorAction SilentlyContinue)
    if ($editorProcesses.Count -gt 0) {
        $editorPath = ($editorProcesses | Where-Object { $_.Path } | Select-Object -First 1).Path
        $editorProcesses | Stop-Process
        Start-Sleep -Seconds 1
        if ($editorPath) {
            Start-Process -FilePath $editorPath | Out-Null
        }
    }
}
