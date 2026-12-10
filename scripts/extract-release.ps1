param(
    [Parameter(Mandatory)] [ValidatePattern('\A[0-9a-fA-F]{64}\z')] [string] $ArchiveSha256,
    [string] $ProgressPath = (Join-Path $PSScriptRoot "setup-progress.ini")
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# A Setup launched from PowerShell 7 can inherit only that edition's module paths.
$env:PSModulePath = [IO.Path]::Combine($PSHOME, "Modules") + [IO.Path]::PathSeparator + $env:PSModulePath

try {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.File]::OpenRead((Join-Path $PSScriptRoot "setup-payload.zip"))
    try {
        if ((Get-FileHash -InputStream $archive -Algorithm SHA256).Hash -ne $ArchiveSha256) {
            throw "Комплект TypeMate повреждён. Скачайте установщик заново."
        }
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
    & (Join-Path $destination "install-release.ps1") -ProgressPath $ProgressPath
} catch {
    try {
        [IO.File]::WriteAllText((Join-Path $PSScriptRoot "setup-error.txt"), $_.Exception.Message, [Text.UTF8Encoding]::new($false))
    } catch {}
    throw
}
