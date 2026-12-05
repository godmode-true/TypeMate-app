$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$BUILD_CACHE_TIMESTAMP_TOLERANCE_SECONDS = 2

function Get-BuildCacheDir {
    param([string] $RepoRoot)
    return Join-Path $RepoRoot ".build-cache"
}

function Get-CombinedInputHash {
    param([string[]] $Paths)

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        foreach ($path in ($Paths | Sort-Object)) {
            if (-not (Test-Path -LiteralPath $path)) {
                return $null
            }

            $fullPath = [System.IO.Path]::GetFullPath($path)
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($fullPath)
            $sha.TransformBlock($bytes, 0, $bytes.Length, $null, 0) | Out-Null

            if ((Get-Item -LiteralPath $path).PSIsContainer) {
                foreach ($file in @(Get-ChildItem -LiteralPath $path -Recurse -File | Sort-Object FullName)) {
                    $filePathBytes = [System.Text.Encoding]::UTF8.GetBytes($file.FullName)
                    $sha.TransformBlock($filePathBytes, 0, $filePathBytes.Length, $null, 0) | Out-Null
                    $content = [System.IO.File]::ReadAllBytes($file.FullName)
                    $sha.TransformBlock($content, 0, $content.Length, $null, 0) | Out-Null
                }
            } else {
                $content = [System.IO.File]::ReadAllBytes($fullPath)
                $sha.TransformBlock($content, 0, $content.Length, $null, 0) | Out-Null
            }
        }

        $sha.TransformFinalBlock([byte[]]::new(0), 0, 0) | Out-Null
        return [BitConverter]::ToString($sha.Hash).Replace("-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-NewestInputWriteTimeUtc {
    param([string[]] $InputPaths)

    return ($InputPaths | ForEach-Object {
        if ((Get-Item -LiteralPath $_).PSIsContainer) {
            Get-ChildItem -LiteralPath $_ -Recurse -File | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
        } else {
            Get-Item -LiteralPath $_
        }
    } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
}

function Test-OutputsFreshForInputs {
    param(
        [string[]] $InputPaths,
        [string[]] $OutputPaths
    )

    $newestInput = Get-NewestInputWriteTimeUtc -InputPaths $InputPaths
    foreach ($output in $OutputPaths) {
        if ((Get-Item -LiteralPath $output).LastWriteTimeUtc.AddSeconds($BUILD_CACHE_TIMESTAMP_TOLERANCE_SECONDS) -lt $newestInput) {
            return $false
        }
    }

    return $true
}

function Test-BuildStepFresh {
    param(
        [string] $RepoRoot,
        [string] $CacheKey,
        [string[]] $InputPaths,
        [string[]] $OutputPaths
    )

    foreach ($output in $OutputPaths) {
        if (-not (Test-Path -LiteralPath $output)) {
            return $false
        }
    }

    $cacheDir = Get-BuildCacheDir -RepoRoot $RepoRoot
    $stampPath = Join-Path $cacheDir "$CacheKey.stamp"
    $inputHash = Get-CombinedInputHash -Paths $InputPaths
    if ($null -eq $inputHash) {
        return $false
    }

    $outputsFresh = Test-OutputsFreshForInputs -InputPaths $InputPaths -OutputPaths $OutputPaths

    $storedHash = if (Test-Path -LiteralPath $stampPath) {
        (Get-Content -LiteralPath $stampPath -Raw).Trim()
    } else {
        ""
    }

    if ($storedHash -ne $inputHash) {
        if ([string]::IsNullOrWhiteSpace($storedHash) -and $outputsFresh) {
            New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
            Set-Content -LiteralPath $stampPath -Value $inputHash -NoNewline -Encoding ASCII
            return $true
        }
        return $false
    }

    return $outputsFresh
}

function Set-BuildStepStamp {
    param(
        [string] $RepoRoot,
        [string] $CacheKey,
        [string[]] $InputPaths
    )

    $cacheDir = Get-BuildCacheDir -RepoRoot $RepoRoot
    New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
    $hash = Get-CombinedInputHash -Paths $InputPaths
    if ($null -ne $hash) {
        Set-Content -LiteralPath (Join-Path $cacheDir "$CacheKey.stamp") -Value $hash -NoNewline -Encoding ASCII
    }
}
