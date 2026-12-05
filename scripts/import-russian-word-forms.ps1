param(
    [string] $SourceZipUrl = "https://opencorpora.org/files/export/dict/dict.opcorpora.txt.zip",
    [string] $OutputPath = "",
    [string] $WorkDir = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $repoRoot "resources\russian_word_forms.txt"
}
if ([string]::IsNullOrWhiteSpace($WorkDir)) {
    $WorkDir = Join-Path $env:TEMP "typemate-opencorpora"
}

$downloadPath = Join-Path $WorkDir "dict.opcorpora.txt.zip"
$extractDir = Join-Path $WorkDir "plain"
$sourceTextPath = Join-Path $extractDir "dict.opcorpora.txt"

New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
Invoke-WebRequest -UseBasicParsing -Uri $SourceZipUrl -OutFile $downloadPath

if (Test-Path -LiteralPath $extractDir) {
    Remove-Item -LiteralPath $extractDir -Recurse -Force
}
Expand-Archive -LiteralPath $downloadPath -DestinationPath $extractDir -Force
if (-not (Test-Path -LiteralPath $sourceTextPath)) {
    throw "OpenCorpora plain-text dictionary not found after extraction: $sourceTextPath"
}

$excludedTags = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($tag in @("Name", "Surn", "Patr", "Geox", "Orgn", "Trad", "Abbr", "Init")) {
    [void] $excludedTags.Add($tag)
}

$words = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$reader = [System.IO.StreamReader]::new($sourceTextPath, [System.Text.Encoding]::UTF8)
try {
    while (($line = $reader.ReadLine()) -ne $null) {
        if ($line.Length -eq 0 -or $line.IndexOf("`t") -lt 0) {
            continue
        }

        $parts = $line.Split("`t", 2)
        if ($parts.Count -ne 2) {
            continue
        }

        $tagText = $parts[1]
        $skip = $false
        foreach ($rawTag in $tagText.Split(@(",", " "), [System.StringSplitOptions]::RemoveEmptyEntries)) {
            if ($excludedTags.Contains($rawTag.Trim())) {
                $skip = $true
                break
            }
        }
        if ($skip) {
            continue
        }

        $word = $parts[0].Trim().ToLowerInvariant().Replace([string] [char] 0x0451, [string] [char] 0x0435)
        if ($word.Length -lt 4) {
            continue
        }
        if ($word -notmatch "^[\u0430-\u044f]+$") {
            continue
        }

        [void] $words.Add($word)
    }
} finally {
    $reader.Close()
}

$buckets = [System.Collections.Generic.SortedDictionary[string, System.Collections.Generic.List[string]]]::new()
foreach ($word in $words) {
    $prefix = $word.Substring(0, 3)
    $suffix = $word.Substring(3)
    if (-not $buckets.ContainsKey($prefix)) {
        $buckets[$prefix] = [System.Collections.Generic.List[string]]::new()
    }
    $buckets[$prefix].Add($suffix)
}

$outputDir = Split-Path -Parent $OutputPath
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$tempOutput = "$OutputPath.tmp"
$writer = [System.IO.StreamWriter]::new($tempOutput, $false, [System.Text.UTF8Encoding]::new($false))
try {
    $writer.WriteLine("# TypeMate Russian common word-form buckets")
    $writer.WriteLine("# Source: OpenCorpora morphological dictionary plain text")
    $writer.WriteLine("# Source URL: $SourceZipUrl")
    $writer.WriteLine("# Source file timestamp in archive: $((Get-Item -LiteralPath $sourceTextPath).LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss zzz"))")
    $writer.WriteLine("# Generated: $((Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss 'UTC'"))")
    $writer.WriteLine("# Filter: Cyrillic forms length >= 4, ё normalized to е, excluding Name/Surn/Patr/Geox/Orgn/Trad/Abbr/Init")
    $writer.WriteLine("# Format: 3-letter-prefix<TAB>|suffix|suffix|...")
    foreach ($entry in $buckets.GetEnumerator()) {
        $entry.Value.Sort([System.StringComparer]::Ordinal)
        $writer.Write($entry.Key)
        $writer.Write("`t|")
        $writer.Write([string]::Join("|", $entry.Value))
        $writer.WriteLine("|")
    }
} finally {
    $writer.Close()
}

Move-Item -LiteralPath $tempOutput -Destination $OutputPath -Force
Write-Host "Imported Russian word forms: $($words.Count)"
Write-Host "Buckets: $($buckets.Count)"
Write-Host "Output: $OutputPath"
