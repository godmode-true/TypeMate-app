# Start-Process from PowerShell 7 can pass only its own module paths to
# Windows PowerShell. Use the running edition's hashing and archive modules.
$env:PSModulePath = [IO.Path]::Combine($PSHOME, "Modules") + [IO.Path]::PathSeparator + $env:PSModulePath

function Get-TypeMateReportDeployment([string] $Id) {
    $file = Join-Path $env:LOCALAPPDATA "TypeMateRelease\setup-reports.id"
    if (-not $Id -and [IO.File]::Exists($file)) { $Id = [IO.File]::ReadAllText($file).Trim() }
    if ($Id -and $Id -cnotmatch '\A[A-Za-z0-9_-]{32,160}\z') {
        throw "Invalid Apps Script deployment ID. Use the deployment ID only."
    }
    return $Id
}

function Get-TypeMateBuildRuntime([string] $RepoRoot) {
    # Keep the shipped base identical to the runtime used by the Windows tests in CI.
    $version = "2.0.33"
    $archiveHash = "6764462EEF507850500C372453841512DA503D9BFDABE0130F8FB6DDC8AF6B49"
    $baseHash = "B16D6E9AE90AC154A0940139CFEB0874EBAB7EEC4E4972FB181BE42282AB57E9"
    $cache = Join-Path $RepoRoot "dist\.build-tools\AutoHotkey-$version"
    $base = Join-Path $cache "AutoHotkey64.exe"
    $license = Join-Path $cache "license.txt"

    if ((Test-Path -LiteralPath $base -PathType Leaf) -and
        (Test-Path -LiteralPath $license -PathType Leaf) -and
        (Get-FileHash -LiteralPath $base -Algorithm SHA256).Hash -eq $baseHash) {
        return @{ Base = $base; License = $license }
    }

    [IO.Directory]::CreateDirectory($cache) | Out-Null
    $archive = Join-Path $cache ("download-" + [Guid]::NewGuid().ToString("N") + ".zip")
    try {
        $ProgressPreference = "SilentlyContinue"
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/AutoHotkey/AutoHotkey/releases/download/v$version/AutoHotkey_${version}.zip" -OutFile $archive
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $archiveHash) {
            throw "AutoHotkey $version archive checksum mismatch."
        }

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("AutoHotkey64.exe"), $base, $true)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("license.txt"), $license, $true)
        } finally { $zip.Dispose() }
    } finally { [IO.File]::Delete($archive) }

    return @{ Base = $base; License = $license }
}
