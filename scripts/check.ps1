param(
    [switch] $SkipVsix,
    [ValidateSet(
        "all",
        "subtitles",
        "hotstrings",
        "participants",
        "typing",
        "problems",
        "jobs-ahk",
        "dashboard-alignment",
        "vlc-config",
        "extension-manifest",
        "audio-enhance",
        "document-decorations",
        "extension-modules",
        "hotstring-abbr-conflict",
        "media-enhance-actions",
        "media-folder-watcher",
        "sage-correction"
    )]
    [string[]] $TestCategory = @("all")
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$ahk = Join-Path $env:ProgramFiles "AutoHotkey\v2\AutoHotkey64.exe"
$source = Join-Path $repoRoot "TypeMate.ahk"
$extension = Join-Path $repoRoot "vscode-extension\typemate-vscode\extension.js"
$testRunner = Join-Path $repoRoot "scripts\run-tests.ps1"
$vsixBuilder = Join-Path $repoRoot "scripts\build-vscode-extension-vsix.ps1"
$vsixOutput = Join-Path $repoRoot "resources\vscode\typemate-vscode.vsix"

function Get-NativeExitCode {
    if (Test-Path Variable:global:LASTEXITCODE) {
        return $global:LASTEXITCODE
    }
    return 0
}

function Test-PowerShellSyntax {
    param([Parameter(Mandatory)][string[]] $Paths)

    foreach ($path in $Paths) {
        $tokens = $null
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $tokens, [ref] $errors) | Out-Null
        if ($errors -and $errors.Count -gt 0) {
            throw "PowerShell syntax error in $path`: $($errors[0].Message)"
        }
    }
}

if (-not (Test-Path -LiteralPath $ahk)) {
    throw "AutoHotkey v2 was not found: $ahk"
}

$powerShellScripts = @(
    Get-ChildItem -LiteralPath (Join-Path $repoRoot "scripts") -Filter "*.ps1" -File
    Get-ChildItem -LiteralPath (Join-Path $repoRoot "resources\vscode") -Filter "*.ps1" -File
) | ForEach-Object { $_.FullName }
Test-PowerShellSyntax -Paths $powerShellScripts

$hyphenResources = @(
    Join-Path $repoRoot "resources\hyphen_words.tsv"
    Join-Path $repoRoot "resources\hyphen_instant_words.tsv"
    Join-Path $repoRoot "resources\hyphen_engine.json"
    Join-Path $repoRoot "resources\hyphen_suffix_rules.json"
    Join-Path $repoRoot "resources\hyphen_suffix_rules.source.json"
)
foreach ($resourcePath in $hyphenResources) {
    if (-not (Test-Path -LiteralPath $resourcePath)) {
        throw "Hyphen resource not found: $resourcePath"
    }

    $bytes = [System.IO.File]::ReadAllBytes([System.IO.Path]::GetFullPath($resourcePath))
    $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
    try {
        $null = $utf8Strict.GetString($bytes)
    } catch {
        throw "Hyphen resource is not valid UTF-8: $resourcePath"
    }
}

$global:LASTEXITCODE = 0
& $ahk /ErrorStdOut /Validate $source
if ((Get-NativeExitCode) -ne 0) {
    throw "AutoHotkey validation failed."
}

$global:LASTEXITCODE = 0
& node --check $extension
if ((Get-NativeExitCode) -ne 0) {
    throw "VS Code extension syntax check failed."
}

$global:LASTEXITCODE = 0
& powershell -NoProfile -ExecutionPolicy Bypass -File $testRunner -Category $TestCategory
if ((Get-NativeExitCode) -ne 0) {
    throw "VS Code extension tests failed."
}

if (-not $SkipVsix) {
    $global:LASTEXITCODE = 0
    & powershell -NoProfile -ExecutionPolicy Bypass -File $vsixBuilder -OutputPath $vsixOutput
    if ((Get-NativeExitCode) -ne 0) {
        throw "VSIX build failed."
    }
}

Write-Host "TypeMate checks passed."
