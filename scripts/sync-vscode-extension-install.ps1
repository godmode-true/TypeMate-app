param(
    [string] $SourceDir,
    [string[]] $ExtensionRoots
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($SourceDir)) {
    $SourceDir = Join-Path $repoRoot "vscode-extension\typemate-vscode"
}

$sourceFullPath = [System.IO.Path]::GetFullPath($SourceDir)
$manifestPath = Join-Path $sourceFullPath "package.json"
if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "VS Code extension manifest not found: $manifestPath"
}

$package = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestPath | ConvertFrom-Json
$extensionId = "$($package.publisher).$($package.name)"
$targetName = "$extensionId-$($package.version)"

function Get-NormalizedFullPath {
    param([Parameter(Mandatory)][string] $Path)
    return [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
}

function Test-IsChildPath {
    param(
        [Parameter(Mandatory)][string] $Parent,
        [Parameter(Mandatory)][string] $Child
    )

    $parentFullPath = Get-NormalizedFullPath -Path $Parent
    $childFullPath = Get-NormalizedFullPath -Path $Child
    return $childFullPath.Equals($parentFullPath, [System.StringComparison]::OrdinalIgnoreCase) -or
        $childFullPath.StartsWith($parentFullPath + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
}

function Assert-ExpectedExtensionsRoot {
    param([Parameter(Mandatory)][string] $ExtensionsRoot)

    $userProfile = [Environment]::GetFolderPath("UserProfile")
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        throw "USERPROFILE is unavailable."
    }

    $rootFullPath = Get-NormalizedFullPath -Path $ExtensionsRoot
    $userFullPath = Get-NormalizedFullPath -Path $userProfile
    if (-not (Test-IsChildPath -Parent $userFullPath -Child $rootFullPath)) {
        throw "Refusing to sync VS Code extension outside the user profile: $rootFullPath"
    }

    $allowedSuffixes = @(
        ".vscode\extensions",
        ".cursor\extensions"
    )
    foreach ($suffix in $allowedSuffixes) {
        if ($rootFullPath.EndsWith($suffix, [System.StringComparison]::OrdinalIgnoreCase)) {
            return
        }
    }

    throw "Refusing to sync VS Code extension to an unexpected directory: $rootFullPath"
}

function Remove-DirectoryInsideRoot {
    param(
        [Parameter(Mandatory)][string] $ExtensionsRoot,
        [Parameter(Mandatory)][string] $DirectoryPath
    )

    $rootFullPath = Get-NormalizedFullPath -Path $ExtensionsRoot
    $directoryFullPath = Get-NormalizedFullPath -Path $DirectoryPath
    if (-not (Test-IsChildPath -Parent $rootFullPath -Child $directoryFullPath)) {
        throw "Refusing to remove a directory outside the extension root: $directoryFullPath"
    }

    Remove-Item -LiteralPath $directoryFullPath -Recurse -Force
}

if (-not $ExtensionRoots -or $ExtensionRoots.Count -eq 0) {
    $userProfile = [Environment]::GetFolderPath("UserProfile")
    # VS Code only — Cursor must not load TypeMate.
    $ExtensionRoots = @(
        (Join-Path $userProfile ".vscode\extensions")
    )
}

function Remove-TypeMateFromCursorExtensions {
    param([Parameter(Mandatory)][string] $ExtensionId)

    $userProfile = [Environment]::GetFolderPath("UserProfile")
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        return
    }
    $cursorRoot = Join-Path $userProfile ".cursor\extensions"
    if (-not (Test-Path -LiteralPath $cursorRoot)) {
        return
    }

    Assert-ExpectedExtensionsRoot -ExtensionsRoot $cursorRoot
    $rootFullPath = Get-NormalizedFullPath -Path $cursorRoot
    Get-ChildItem -LiteralPath $rootFullPath -Directory -Filter "$ExtensionId-*" -ErrorAction SilentlyContinue |
        ForEach-Object {
            Remove-DirectoryInsideRoot -ExtensionsRoot $rootFullPath -DirectoryPath $_.FullName
            Write-Host "Removed leftover TypeMate install from Cursor: $($_.FullName)"
        }

    $extensionsJsonPath = Join-Path $rootFullPath "extensions.json"
    if (-not (Test-Path -LiteralPath $extensionsJsonPath)) {
        return
    }
    try {
        $parsed = Get-Content -Raw -Encoding UTF8 -LiteralPath $extensionsJsonPath | ConvertFrom-Json
        $existing = if ($null -eq $parsed) { @() } elseif ($parsed -is [array]) { @($parsed) } else { @($parsed) }
        $merged = @($existing | Where-Object {
            -not ($_.identifier -and $_.identifier.id -eq $ExtensionId)
        })
        if ($merged.Count -eq $existing.Count) {
            return
        }
        $json = ConvertTo-Json -InputObject @($merged) -Depth 20
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($extensionsJsonPath, $json + [Environment]::NewLine, $utf8NoBom)
        Write-Host "Removed TypeMate from Cursor extensions.json"
    } catch {
        Write-Warning "Could not clean TypeMate from Cursor extensions.json: $($_.Exception.Message)"
    }
}

$syncedTargets = [System.Collections.Generic.List[string]]::new()
foreach ($extensionsRoot in $ExtensionRoots) {
    if ([string]::IsNullOrWhiteSpace($extensionsRoot)) {
        continue
    }

    Assert-ExpectedExtensionsRoot -ExtensionsRoot $extensionsRoot
    $rootFullPath = Get-NormalizedFullPath -Path $extensionsRoot
    New-Item -ItemType Directory -Force -Path $rootFullPath | Out-Null

    $targetFullPath = Get-NormalizedFullPath -Path (Join-Path $rootFullPath $targetName)
    if (-not (Test-IsChildPath -Parent $rootFullPath -Child $targetFullPath)) {
        throw "Refusing to sync VS Code extension outside the extension root: $targetFullPath"
    }

    if (Test-Path -LiteralPath $targetFullPath) {
        Copy-Item -Path (Join-Path $sourceFullPath "*") -Destination $targetFullPath -Recurse -Force
    } else {
        $stagingFullPath = Join-Path $rootFullPath (".$targetName-" + [guid]::NewGuid().ToString("N"))
        if (-not (Test-IsChildPath -Parent $rootFullPath -Child $stagingFullPath)) {
            throw "TypeMate extension staging path is outside the extension root"
        }
        try {
            Copy-Item -LiteralPath $sourceFullPath -Destination $stagingFullPath -Recurse -Force
            Move-Item -LiteralPath $stagingFullPath -Destination $targetFullPath
        } finally {
            if (Test-Path -LiteralPath $stagingFullPath) {
                Remove-DirectoryInsideRoot -ExtensionsRoot $rootFullPath -DirectoryPath $stagingFullPath
            }
        }
    }
    $nodeModulesPath = Join-Path $targetFullPath "node_modules"
    if (Test-Path -LiteralPath $nodeModulesPath) {
        Remove-DirectoryInsideRoot -ExtensionsRoot $targetFullPath -DirectoryPath $nodeModulesPath
    }

    # Keep VS Code extensions.json in sync so the host actually loads the copy.
    $extensionsJsonPath = Join-Path $rootFullPath "extensions.json"
    $entry = [ordered]@{
        identifier = [ordered]@{ id = $extensionId }
        version = [string] $package.version
        location = [ordered]@{
            '$mid' = 1
            fsPath = $targetFullPath
            _sep = 1
            external = ([System.Uri] $targetFullPath).AbsoluteUri
            path = "/" + ($targetFullPath -replace '\\', '/')
            scheme = "file"
        }
        relativeLocation = $targetName
        metadata = [ordered]@{
            isApplicationScoped = $true
            isMachineScoped = $false
            isBuiltin = $false
            installedTimestamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            pinned = $true
            source = "vsix"
        }
    }

    $existing = @()
    if (Test-Path -LiteralPath $extensionsJsonPath) {
        try {
            $parsed = Get-Content -Raw -Encoding UTF8 -LiteralPath $extensionsJsonPath | ConvertFrom-Json
            $existing = if ($parsed -is [array]) { @($parsed) } else { @($parsed) }
        } catch {
            throw "Unable to read existing VS Code extension registrations: $($_.Exception.Message)"
        }
    }
    $merged = @($existing | Where-Object {
        -not ($_.identifier -and $_.identifier.id -eq $extensionId)
    })
    $merged += $entry
    # Always serialize as a JSON array. ConvertTo-Json unwraps a single-object
    # array to an object, which leaves VS Code pointing at a stale relativeLocation.
    $json = ConvertTo-Json -InputObject @($merged) -Depth 20
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $registryStagingPath = "$extensionsJsonPath.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [System.IO.File]::WriteAllText($registryStagingPath, $json + [Environment]::NewLine, $utf8NoBom)
        if (Test-Path -LiteralPath $extensionsJsonPath) {
            [System.IO.File]::Replace($registryStagingPath, $extensionsJsonPath, [NullString]::Value)
        } else {
            [System.IO.File]::Move($registryStagingPath, $extensionsJsonPath)
        }
    } finally {
        if (Test-Path -LiteralPath $registryStagingPath) {
            Remove-Item -LiteralPath $registryStagingPath -Force
        }
    }

    if (-not (Get-Process -Name Code -ErrorAction SilentlyContinue)) {
        Get-ChildItem -LiteralPath $rootFullPath -Directory -Filter "$extensionId-*" -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne $targetName } |
            ForEach-Object {
                Remove-DirectoryInsideRoot -ExtensionsRoot $rootFullPath -DirectoryPath $_.FullName
            }
    }

    # VS Code skips folders listed in .obsolete. A previous uninstall/upgrade can
    # leave the current version marked obsolete while extensions.json still points
    # at a deleted folder — then TypeMate never activates.
    $obsoletePath = Join-Path $rootFullPath ".obsolete"
    if (Test-Path -LiteralPath $obsoletePath) {
        try {
            $obsolete = Get-Content -Raw -Encoding UTF8 -LiteralPath $obsoletePath | ConvertFrom-Json
            if ($null -ne $obsolete) {
                $changed = $false
                $props = @($obsolete.PSObject.Properties.Name)
                foreach ($name in $props) {
                    if ($name -eq $targetName -or $name -like "$extensionId-*") {
                        $obsolete.PSObject.Properties.Remove($name)
                        $changed = $true
                    }
                }
                if ($changed) {
                    $obsoleteJson = ConvertTo-Json -InputObject $obsolete -Compress
                    [System.IO.File]::WriteAllText($obsoletePath, $obsoleteJson + [Environment]::NewLine, $utf8NoBom)
                }
            }
        } catch {
            Write-Warning "Could not clear obsolete marker for $extensionId in $obsoletePath"
        }
    }

    $syncedTargets.Add($targetFullPath)
}

if ($syncedTargets.Count -gt 0) {
    Write-Host "Synced TypeMate VS Code extension to:"
    foreach ($target in $syncedTargets) {
        Write-Host "  $target"
    }
} else {
    Write-Host "No VS Code extension directories were available to sync."
}

Remove-TypeMateFromCursorExtensions -ExtensionId $extensionId

# Keep the LocalAppData Runtime VSIX current so TypeMate.exe never reinstalls an
# older package over the synced folders via `code --install-extension`.
$vsixSource = Join-Path $repoRoot "resources\vscode\typemate-vscode.vsix"
$runtimeVsixDir = Join-Path $env:LOCALAPPDATA "TypeMate\Runtime\vscode-extension"
$runtimeVsix = Join-Path $runtimeVsixDir "typemate-vscode.vsix"
if ((Test-Path -LiteralPath $vsixSource) -and -not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
    New-Item -ItemType Directory -Force -Path $runtimeVsixDir | Out-Null
    Copy-Item -LiteralPath $vsixSource -Destination $runtimeVsix -Force
    Write-Host "Updated Runtime VSIX: $runtimeVsix"
}
