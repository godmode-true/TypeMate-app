param(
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
    [string[]] $Category = @("all")
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$testsDir = Join-Path $repoRoot "tests"

function Get-NativeExitCode {
    if (Test-Path Variable:global:LASTEXITCODE) {
        return $global:LASTEXITCODE
    }
    return 0
}

function Get-TestFiles {
    param([string[]] $Categories)

    if ($Categories -contains "all") {
        return @(Get-ChildItem -LiteralPath $testsDir -Filter "*.test.js" -File | Sort-Object Name)
    }

    $files = @()
    foreach ($name in $Categories) {
        $file = Join-Path $testsDir "$name.test.js"
        if (-not (Test-Path -LiteralPath $file)) {
            throw "Unknown test category: $name"
        }
        $files += @(Get-Item -LiteralPath $file)
    }
    return @($files)
}

$testFiles = @(Get-TestFiles -Categories @($Category))
if ($testFiles.Count -eq 0) {
    throw "No test files selected."
}

$global:LASTEXITCODE = 0
& node --test @($testFiles.FullName)
if ((Get-NativeExitCode) -ne 0) {
    throw "TypeMate tests failed."
}

Write-Host ("TypeMate tests passed: {0}" -f (($testFiles | ForEach-Object { $_.BaseName }) -join ", "))
