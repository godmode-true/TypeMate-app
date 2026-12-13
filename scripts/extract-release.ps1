param(
    [Parameter(Mandatory)] [ValidatePattern('\A[0-9a-fA-F]{64}\z')] [string] $ArchiveSha256,
    [string] $ProgressPath = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# A Setup launched from PowerShell 7 can inherit only that edition's module paths.
$env:PSModulePath = [IO.Path]::Combine($PSHOME, "Modules") + [IO.Path]::PathSeparator + $env:PSModulePath

function Write-SetupLog([string] $Text) {
    try {
        [IO.File]::AppendAllText((Join-Path $PSScriptRoot "setup.log"), $Text + [Environment]::NewLine, [Text.Encoding]::UTF8)
    } catch {
        # Losing diagnostics must not interrupt installation or rollback.
    }
}

function Write-SetupFailureFacts([Management.Automation.ErrorRecord] $Failure, $Trace) {
    # The launcher only forwards typed fields. Messages, arguments and the full stack stay local.
    $Trace.Add("powershell=$($PSVersionTable.PSVersion)")
    $Trace.Add("languageMode=$($ExecutionContext.SessionState.LanguageMode)")
    $Trace.Add("category=$($Failure.CategoryInfo.Category)")
    for ($cause = $Failure.Exception; $null -ne $cause; $cause = $cause.InnerException) {
        $Trace.Add(("exception={0}:0x{1:X8}" -f $cause.GetType().FullName, $cause.HResult))
        if ($cause -is [ComponentModel.Win32Exception]) { $Trace.Add("win32=$($cause.NativeErrorCode)") }
        if ($cause -is [Net.WebException]) {
            $Trace.Add("network=$($cause.Status)")
            if ($cause.Response -is [Net.HttpWebResponse]) { $Trace.Add("http=$([int]$cause.Response.StatusCode)") }
        }
        if ($cause.Data.Contains("KeepSetupDirectory")) { $Trace.Add("rollback=incomplete") }
    }
    if ($Failure.Exception.Message -match '(?:код(?:ом)? |exit code )(-?[0-9]{1,10})\b') {
        $Trace.Add("componentExit=$($Matches[1])")
    }
    foreach ($frame in ($Failure.ScriptStackTrace -split '\r?\n')) {
        if ($frame -match '[\\/](extract-release|install-release|setup-transcriber-profile|typemate-shortcuts|update-release)\.ps1:\D*(\d+)\s*$') {
            $Trace.Add("frame=$($Matches[1]).ps1:$($Matches[2])")
        }
    }
    foreach ($file in @{
        installed = "$env:LOCALAPPDATA\Programs\TypeMate\TypeMate.exe"
        vscode = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"
        systemVscode = "$env:ProgramFiles\Microsoft VS Code\Code.exe"
    }.GetEnumerator()) {
        try {
            if ([IO.File]::Exists($file.Value)) {
                $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($file.Value)
                $Trace.Add("$($file.Key)=$($version.FileMajorPart).$($version.FileMinorPart).$($version.FileBuildPart)")
            }
        } catch {}
    }
    [IO.File]::WriteAllLines((Join-Path $PSScriptRoot "setup-facts.txt"), $Trace.ToArray(), [Text.Encoding]::ASCII)
}

$trace = [Collections.Generic.List[string]]::new()
try {
    if (-not $ProgressPath) { $ProgressPath = Join-Path $PSScriptRoot "setup-progress.ini" }
    $trace.Add("stage=verify-archive")
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.File]::OpenRead((Join-Path $PSScriptRoot "setup-payload.zip"))
    try {
        if ((Get-FileHash -InputStream $archive -Algorithm SHA256).Hash -ne $ArchiveSha256) {
            throw "Комплект TypeMate повреждён. Скачайте установщик заново."
        }
        $trace.Add("stage=extract")
        $archive.Position = 0
        $zip = [IO.Compression.ZipArchive]::new($archive, [IO.Compression.ZipArchiveMode]::Read, $true)
        try {
            $destination = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot "kit"))
            if (Test-Path -LiteralPath $destination) { throw "Временная папка распаковки уже существует." }
            [IO.Directory]::CreateDirectory($destination) | Out-Null
            $prefix = $destination + [IO.Path]::DirectorySeparatorChar
            $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($entry in $zip.Entries) {
                $name = $entry.FullName
                if ($name -notmatch '\A(?:fonts/)?[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z' -or
                    $name -match '(?:^|/)(?:CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])\.' -or -not $seen.Add($name)) {
                    throw "Комплект TypeMate содержит недопустимое имя файла."
                }
                $path = [IO.Path]::GetFullPath((Join-Path $destination $name))
                if (-not $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                    throw "Файл комплекта выходит за пределы папки распаковки."
                }
                [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path)
            }
            if (-not $seen.Contains("install-release.ps1") -or -not $seen.Contains("payload-sha256.json")) {
                throw "В комплекте отсутствуют файлы установки. Скачайте установщик заново."
            }
        } finally { $zip.Dispose() }
    } finally { $archive.Dispose() }
    $trace.Add("stage=verify-payload")
    & (Join-Path $destination "install-release.ps1") -ProgressPath $ProgressPath -SetupTrace $trace *>&1 |
        ForEach-Object { Write-SetupLog $_ }
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot "setup-complete"), "")
} catch {
    $failure = $_
    try {
        [IO.File]::WriteAllText((Join-Path $PSScriptRoot "setup-error.txt"), $failure.Exception.Message, [Text.UTF8Encoding]::new($false))
    } catch {}
    Write-SetupLog ($failure.Exception.ToString(), $failure.InvocationInfo.PositionMessage, $failure.ScriptStackTrace -join [Environment]::NewLine)
    try { Write-SetupFailureFacts $failure $trace } catch {}
    throw
}
