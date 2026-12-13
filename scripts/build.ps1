param(
    [switch] $DesktopShortcut,
    [switch] $RestartRunningExe,
    [switch] $BackgroundRestart = $true,
    [switch] $SkipSelfTest,
    [switch] $PackageOnly,
    [string] $ReportDeploymentId = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot "build-cache.ps1")
. (Join-Path $PSScriptRoot "ahk-build-runtime.ps1")
$ReportDeploymentId = Get-TypeMateReportDeployment $ReportDeploymentId
. (Join-Path $PSScriptRoot "typemate-shortcuts.ps1")

$repoRoot = Split-Path -Parent $PSScriptRoot
$nativeToolsDir = if ($env:TYPEMATE_NATIVE_TOOLS) { $env:TYPEMATE_NATIVE_TOOLS } else { Join-Path $repoRoot "tools" }
$source = Join-Path $repoRoot "TypeMate.ahk"
$releaseVersion = [IO.File]::ReadAllText((Join-Path $repoRoot "release-version.txt")).Trim()
if ($releaseVersion -cnotmatch '^(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$' -or
    ($releaseVersion.Split('.') | Where-Object { [int]$_ -gt 65535 })) {
    throw "Invalid release-version.txt. Use three numeric version components in the range 0-65535."
}
$hotstringsSourceDir = Join-Path $repoRoot "includes\hotstrings"
$hyphenEngineBuilder = Join-Path $repoRoot "scripts\build-hyphen-engine.ps1"
$hyphenHotstringsSource = Join-Path $repoRoot "WORDS_WITH_HYPHENS.ahk"
$resourcesDir = Join-Path $repoRoot "resources"
$hotstringsIndex = Join-Path $resourcesDir "hotstrings.txt"
$hotstringsCatalog = Join-Path $resourcesDir "hotstrings_catalog.txt"
$icon = Join-Path $resourcesDir "typemate.ico"
$distDir = Join-Path $repoRoot "dist"
$distInstallersDir = Join-Path $distDir "installers"
$output = Join-Path $distDir "TypeMate.exe"
$distIcon = Join-Path $distDir "TypeMate.ico"
$vlcInstallerFileName = "vlc-3.0.24-win64.exe"
$vscodeVsixBuilder = Join-Path $repoRoot "scripts\build-vscode-extension-vsix.ps1"
$vscodeExtensionSync = Join-Path $repoRoot "scripts\sync-vscode-extension-install.ps1"
$vscodeVsixResource = Join-Path $resourcesDir "vscode\typemate-vscode.vsix"
$vlcInstallerSources = @(
    (Join-Path $repoRoot "resources\installers\$vlcInstallerFileName"),
    $env:TYPEMATE_VLC_INSTALLER
) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

$ahkRoot = Join-Path $env:ProgramFiles "AutoHotkey"
$ahk2Exe = Join-Path $ahkRoot "Compiler\Ahk2Exe.exe"
$runtime = Get-TypeMateBuildRuntime $repoRoot
$ahk = $runtime.Base
$base = $runtime.Base
$outputFullPath = [System.IO.Path]::GetFullPath($output)

function Get-NativeExitCode {
    if (Test-Path Variable:global:LASTEXITCODE) {
        return $global:LASTEXITCODE
    }
    return 0
}

function Get-RunningOutputProcess {
    Get-CimInstance Win32_Process -Filter "Name = 'TypeMate.exe'" -ErrorAction SilentlyContinue | Where-Object {
        try {
            $_.ExecutablePath -and ([System.IO.Path]::GetFullPath($_.ExecutablePath) -ieq $outputFullPath)
        } catch {
            $false
        }
    } | ForEach-Object {
        Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue
    }
}

function Wait-RunningOutputProcessExit {
    param([int] $TimeoutMilliseconds = 5000)

    $deadline = (Get-Date).AddMilliseconds($TimeoutMilliseconds)
    while (@(Get-RunningOutputProcess).Count -gt 0) {
        if ((Get-Date) -gt $deadline) {
            throw "TypeMate.exe did not stop within $TimeoutMilliseconds ms."
        }
        Start-Sleep -Milliseconds 100
    }
}

function Request-TypeMateGracefulShutdown {
    if (-not (Test-Path -LiteralPath $output)) {
        return
    }

    try {
        $shutdown = Start-Process -FilePath $output -ArgumentList "--shutdown" -PassThru -WindowStyle Hidden
        if (-not $shutdown.WaitForExit(2500)) {
            $shutdown.Kill()
        }
    } catch {
        Write-Verbose "Graceful TypeMate shutdown request failed: $($_.Exception.Message)"
    }
}

function Refresh-OrphanTrayIcons {
    if (-not ("TypeMate.NativeTrayRefresh" -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace TypeMate {
    public static class NativeTrayRefresh {
        const uint WM_MOUSEMOVE = 0x0200;
        const int IconSize = 24;

        delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
        delegate bool EnumChildProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")]
        static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll")]
        static extern bool EnumChildWindows(IntPtr hWndParent, EnumChildProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

        [DllImport("user32.dll")]
        static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll")]
        static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        struct RECT {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        static string ClassName(IntPtr hwnd) {
            var buffer = new StringBuilder(256);
            return GetClassName(hwnd, buffer, buffer.Capacity) > 0 ? buffer.ToString() : "";
        }

        static void RefreshToolbar(IntPtr toolbar) {
            RECT rect;
            if (!GetClientRect(toolbar, out rect)) {
                return;
            }

            int width = rect.Right - rect.Left;
            int height = rect.Bottom - rect.Top;
            if (width <= 0 || height <= 0) {
                return;
            }

            for (int cy = Math.Max(1, height - (IconSize / 2)); cy > 0; cy -= IconSize) {
                for (int cx = Math.Max(1, width - (IconSize / 2)); cx > 0; cx -= IconSize) {
                    IntPtr point = (IntPtr)((cy << 16) | (cx & 0xFFFF));
                    PostMessage(toolbar, WM_MOUSEMOVE, IntPtr.Zero, point);
                }
            }
        }

        public static void Refresh() {
            var roots = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
                "Shell_TrayWnd",
                "Shell_SecondaryTrayWnd",
                "NotifyIconOverflowWindow",
                "TopLevelWindowForOverflowXamlIsland"
            };

            EnumWindows((hwnd, _) => {
                if (!roots.Contains(ClassName(hwnd))) {
                    return true;
                }

                EnumChildWindows(hwnd, (child, __) => {
                    if (ClassName(child) == "ToolbarWindow32") {
                        RefreshToolbar(child);
                    }
                    return true;
                }, IntPtr.Zero);
                return true;
            }, IntPtr.Zero);
        }
    }
}
'@
    }

    try {
        [TypeMate.NativeTrayRefresh]::Refresh()
    } catch {
        Write-Verbose "Tray icon refresh failed: $($_.Exception.Message)"
    }
}

function Release-KeyboardModifiers {
    if (-not ("TypeMate.NativeKeyboardRelease" -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace TypeMate {
    public static class NativeKeyboardRelease {
        [DllImport("user32.dll")]
        public static extern void keybd_event(byte virtualKey, byte scanCode, uint flags, UIntPtr extraInfo);
    }
}
'@
    }

    $keyUp = 0x0002
    foreach ($virtualKey in @(0x10, 0x11, 0x12, 0x5B, 0x5C, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5)) {
        [TypeMate.NativeKeyboardRelease]::keybd_event([byte] $virtualKey, [byte] 0, [uint32] $keyUp, [UIntPtr]::Zero)
    }
}

function Remove-LegacyRuntimeSounds {
    $runtimeDir = Join-Path ([Environment]::GetFolderPath("LocalApplicationData")) "TypeMate\Runtime"
    $soundsDir = Join-Path $runtimeDir "sounds"
    $resolvedRuntimeDir = [System.IO.Path]::GetFullPath($runtimeDir)
    $resolvedSoundsDir = [System.IO.Path]::GetFullPath($soundsDir)
    if (-not $resolvedSoundsDir.StartsWith($resolvedRuntimeDir, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove unexpected runtime sounds path: $resolvedSoundsDir"
    }
    if (Test-Path -LiteralPath $resolvedSoundsDir) {
        Remove-Item -LiteralPath $resolvedSoundsDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function ConvertTo-CatalogField {
    param([AllowNull()][string] $Value)
    if ($null -eq $Value) {
        return ""
    }

    return [System.Uri]::EscapeDataString($Value)
}

foreach ($path in @($source, $ahk, $ahk2Exe, $base, $icon)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required file not found: $path"
    }
}

if (-not (Test-Path -LiteralPath $vscodeVsixBuilder)) {
    throw "VS Code extension VSIX builder not found: $vscodeVsixBuilder"
}
if (-not (Test-Path -LiteralPath $vscodeExtensionSync)) {
    throw "VS Code extension sync script not found: $vscodeExtensionSync"
}

New-Item -ItemType Directory -Force -Path $resourcesDir, $distDir, $distInstallersDir | Out-Null
Copy-Item -LiteralPath $icon -Destination $distIcon -Force
$wasRunning = $false
$runningOutputProcesses = @(Get-RunningOutputProcess)
if ($runningOutputProcesses.Count -gt 0) {
    if (-not $RestartRunningExe) {
        throw "TypeMate.exe is running. Close it first, or rebuild with -RestartRunningExe."
    }

    $wasRunning = $true
    Write-Host "Stopping running TypeMate.exe..."
    if (-not $BackgroundRestart) { Release-KeyboardModifiers }
    Request-TypeMateGracefulShutdown
    try {
        Wait-RunningOutputProcessExit -TimeoutMilliseconds 5000
    } catch {
        $runningOutputProcesses = @(Get-RunningOutputProcess)
        if ($runningOutputProcesses.Count -gt 0) {
            $runningOutputProcesses | Stop-Process -Force -ErrorAction SilentlyContinue
            Wait-RunningOutputProcessExit
        }
    }
    if (-not $BackgroundRestart) {
        Refresh-OrphanTrayIcons
        Release-KeyboardModifiers
        Remove-LegacyRuntimeSounds
    }
}

if (Test-Path -LiteralPath $output) {
    Remove-Item -LiteralPath $output -Force
}

$vlcInstallerSource = $vlcInstallerSources | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($vlcInstallerSource) {
    $vlcInstallerTarget = Join-Path $distInstallersDir $vlcInstallerFileName
    if ([System.IO.Path]::GetFullPath($vlcInstallerSource) -ine [System.IO.Path]::GetFullPath($vlcInstallerTarget)) {
        Copy-Item -LiteralPath $vlcInstallerSource -Destination $vlcInstallerTarget -Force
    }
}

if ((Test-Path -LiteralPath $hyphenEngineBuilder) -and (Test-Path -LiteralPath $hyphenHotstringsSource)) {
    $hyphenOutputs = @(
        (Join-Path $resourcesDir "hyphen_words.tsv")
        (Join-Path $resourcesDir "hyphen_instant_words.tsv")
        (Join-Path $resourcesDir "hyphen_engine.json")
        (Join-Path $resourcesDir "hyphen_suffix_rules.json")
    )
    $hyphenInputs = @(
        $hyphenHotstringsSource
        (Join-Path $resourcesDir "russian_word_forms.txt")
        (Join-Path $resourcesDir "hyphen_suffix_rules.source.json")
        $hyphenEngineBuilder
    )
    if (Test-BuildStepFresh -RepoRoot $repoRoot -CacheKey "hyphen-engine" -InputPaths $hyphenInputs -OutputPaths $hyphenOutputs) {
        Write-Host "Hyphen engine up to date (cache hit)."
    } else {
        & $hyphenEngineBuilder -Source $hyphenHotstringsSource | Out-Host
        Set-BuildStepStamp -RepoRoot $repoRoot -CacheKey "hyphen-engine" -InputPaths $hyphenInputs
    }
}

$extensionSourceDir = Join-Path $repoRoot "vscode-extension\typemate-vscode"
$vsixInputs = @(& $vscodeVsixBuilder -ListInputs) + $vscodeVsixBuilder
if (Test-BuildStepFresh -RepoRoot $repoRoot -CacheKey "vscode-vsix" -InputPaths $vsixInputs -OutputPaths @($vscodeVsixResource)) {
    Write-Host "VS Code extension VSIX up to date (cache hit)."
} else {
    & $vscodeVsixBuilder -OutputPath $vscodeVsixResource | Out-Host
    Set-BuildStepStamp -RepoRoot $repoRoot -CacheKey "vscode-vsix" -InputPaths $vsixInputs
}
if (-not $PackageOnly) {
    & $vscodeExtensionSync -SourceDir $extensionSourceDir | Out-Host
}

$win11ContextMenuBuilder = Join-Path $PSScriptRoot "build-win11-context-menu.ps1"
$win11ContextMenuDir = Join-Path $resourcesDir "win11-context-menu"
$win11Dll = Join-Path $win11ContextMenuDir "TypeMateContextMenu.dll"
$win11Msix = Join-Path $win11ContextMenuDir "TypeMate.ContextMenu.msix"
$win11Inputs = @(
    (Join-Path $repoRoot "native\win11-context-menu\TypeMateContextMenu.c")
    (Join-Path $repoRoot "native\win11-context-menu\TypeMateContextMenu.def")
    (Join-Path $repoRoot "native\win11-context-menu\AppxManifest.xml")
    (Join-Path $resourcesDir "typemate-icon.png")
    $win11ContextMenuBuilder
)
if ((Test-Path -LiteralPath $win11ContextMenuBuilder) -and (Test-Path -LiteralPath (Join-Path $nativeToolsDir "mingw64\bin\gcc.exe"))) {
    if (Test-BuildStepFresh -RepoRoot $repoRoot -CacheKey "win11-context-menu" -InputPaths $win11Inputs -OutputPaths @($win11Dll, $win11Msix)) {
        Write-Host "Win11 context menu package up to date (cache hit)."
    } else {
        & $win11ContextMenuBuilder -RepoRoot $repoRoot -OutDir $win11ContextMenuDir -ToolsDir $nativeToolsDir | Out-Host
        Set-BuildStepStamp -RepoRoot $repoRoot -CacheKey "win11-context-menu" -InputPaths $win11Inputs
    }
} elseif (-not ((Test-Path -LiteralPath $win11Dll) -and (Test-Path -LiteralPath $win11Msix))) {
    Write-Warning "Win11 context menu assets missing and toolchain unavailable; modern Explorer menu will not be embedded."
}

$seen = [ordered]@{}
$catalog = [System.Collections.Generic.List[string]]::new()
$hotstringInputs = @(Get-ChildItem -LiteralPath $hotstringsSourceDir -Filter "*.ahk" -File | Sort-Object Name | ForEach-Object { $_.FullName })
$hotstringOutputs = @($hotstringsIndex, $hotstringsCatalog)
if (Test-BuildStepFresh -RepoRoot $repoRoot -CacheKey "hotstrings-index" -InputPaths $hotstringInputs -OutputPaths $hotstringOutputs) {
    foreach ($line in [System.IO.File]::ReadAllLines([System.IO.Path]::GetFullPath($hotstringsIndex), [System.Text.UTF8Encoding]::new($false))) {
        if ($line -match "^([^|]+)\|(.+)$") {
            $seen["$($Matches[1])||$($Matches[2])"] = $line
        }
    }
    $catalogCount = ([System.IO.File]::ReadAllLines([System.IO.Path]::GetFullPath($hotstringsCatalog), [System.Text.UTF8Encoding]::new($false))).Count
    Write-Host "Hotstring index up to date (cache hit)."
} else {
    foreach ($file in @(Get-ChildItem -LiteralPath $hotstringsSourceDir -Filter "*.ahk" -File | Sort-Object Name)) {
        $category = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)

        foreach ($rawLine in @(Get-Content -LiteralPath $file.FullName -Encoding UTF8)) {
            $line = $rawLine.Trim()
            if ($line -eq "" -or $line.StartsWith(";")) {
                continue
            }

            if ($line -match "^#HotIf\b" -or $line -match 'HotstringGuard\.CanExpand\("([^"]+)"\)') {
                continue
            }

            if ($line -match "^:([^:]*):([^:]*)::") {
                $options = $Matches[1]
                $abbr = $Matches[2]
                $replacement = $line.Substring($Matches[0].Length)

                if ($abbr -ne "" -and -not $options.Contains("?")) {
                    $key = "$category||$abbr"
                    if (-not $seen.Contains($key)) {
                        $seen[$key] = "$category|$abbr"
                    }
                }

                if ($abbr -ne "" -and $replacement -ne "") {
                    $catalog.Add((
                        (ConvertTo-CatalogField $category),
                        (ConvertTo-CatalogField $options),
                        (ConvertTo-CatalogField $abbr),
                        (ConvertTo-CatalogField $replacement)
                    ) -join "|")
                }
            }
        }
    }

    [System.IO.File]::WriteAllLines(
        [System.IO.Path]::GetFullPath($hotstringsIndex),
        [string[]] $seen.Values,
        [System.Text.UTF8Encoding]::new($false)
    )

    [System.IO.File]::WriteAllLines(
        [System.IO.Path]::GetFullPath($hotstringsCatalog),
        [string[]] $catalog,
        [System.Text.UTF8Encoding]::new($false)
    )
    Set-BuildStepStamp -RepoRoot $repoRoot -CacheKey "hotstrings-index" -InputPaths $hotstringInputs
    $catalogCount = $catalog.Count
}

& $ahk /ErrorStdOut /Validate $source
$validateExitCode = Get-NativeExitCode
if ($validateExitCode -ne 0) {
    throw "AutoHotkey validation failed."
}

$versionedSource = Join-Path $repoRoot (".typemate-build-" + [guid]::NewGuid().ToString("N") + ".ahk")
try {
    $buildText = ";@Ahk2Exe-SetVersion $releaseVersion.0`r`n" + [IO.File]::ReadAllText($source)
    $buildText = $buildText.Replace("__REPORT_DEPLOYMENT__", $ReportDeploymentId)
    [IO.File]::WriteAllText($versionedSource, $buildText, [Text.UTF8Encoding]::new($true))
    $compilerArguments = '/in "{0}" /out "{1}" /base "{2}" /icon "{3}" /silent' -f $versionedSource, $output, $base, $icon
    $compiler = Start-Process -FilePath $ahk2Exe -ArgumentList $compilerArguments -WindowStyle Hidden -Wait -PassThru
    try { $compileExitCode = $compiler.ExitCode }
    finally { $compiler.Dispose() }
} finally {
    [IO.File]::Delete($versionedSource)
}
if ($compileExitCode -ne 0) {
    throw "Ahk2Exe failed with exit code $compileExitCode."
}

$deadline = (Get-Date).AddSeconds(10)
while (-not (Test-Path -LiteralPath $output)) {
    if ((Get-Date) -gt $deadline) {
        throw "Compiled exe was not created."
    }
    Start-Sleep -Milliseconds 100
}

if (-not $SkipSelfTest) {
    # Test the compiled app without a source checkout or a loaded Explorer extension beside it.
    $smokeDir = Join-Path ([System.IO.Path]::GetTempPath()) ("typemate-selftest-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $smokeDir | Out-Null
    try {
        $smokeExe = Join-Path $smokeDir "TypeMate.exe"
        Copy-Item -LiteralPath $output -Destination $smokeExe
        $info = New-Object System.Diagnostics.ProcessStartInfo
        $info.FileName = $smokeExe
        $info.WorkingDirectory = $smokeDir
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        foreach ($mode in @("install", "morphology")) {
            $testRoot = Join-Path $smokeDir $mode
            if ($mode -eq "morphology") {
                # Simulate an interrupted asset update in the isolated second install.
                $runtimeDir = Join-Path $testRoot "Local\TypeMate\Runtime"
                [IO.Directory]::CreateDirectory($runtimeDir) | Out-Null
                $asset = Join-Path $runtimeDir "hyphen_engine.json"
                [IO.File]::WriteAllText($asset, "previous")
                [IO.File]::WriteAllText("$asset.pending", "interrupted")
            }
            $info.Arguments = if ($mode -eq "install") { "--self-test" } else { "--self-test --with-morphology" }
            $info.EnvironmentVariables["TYPEMATE_SELF_TEST_ROOT"] = $testRoot
            $selfTest = [System.Diagnostics.Process]::Start($info)
            try {
                $stdout = $selfTest.StandardOutput.ReadToEndAsync()
                $stderr = $selfTest.StandardError.ReadToEndAsync()
                if (-not $selfTest.WaitForExit(60000)) {
                    $selfTest.Kill()
                    $selfTest.WaitForExit()
                    throw "Compiled exe $mode self-test timed out."
                }
                if ($selfTest.ExitCode -ne 0) {
                    $stdout.GetAwaiter().GetResult() | Out-Host
                    $stderr.GetAwaiter().GetResult() | Out-Host
                    throw "Compiled exe $mode self-test failed with exit code $($selfTest.ExitCode)."
                }
            } finally { $selfTest.Dispose() }
            if ($mode -eq "morphology" -and
                ((Test-Path -LiteralPath "$asset.pending") -or
                 (Get-FileHash -LiteralPath $asset).Hash -ne (Get-FileHash -LiteralPath (Join-Path $resourcesDir "hyphen_engine.json")).Hash)) {
                throw "Compiled exe reused a partial runtime asset."
            }
            if ($mode -eq "install" -and (Test-Path -LiteralPath (Join-Path $testRoot "Roaming\TypeMate\morph-temp"))) {
                throw "Installation self-test started the optional Russian morphology worker."
            }
        }
        Write-Host "Compiled exe passed clean installation, interrupted asset recovery and morphology self-tests."
    } finally {
        $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
        $resolvedSmoke = (Resolve-Path -LiteralPath $smokeDir).Path
        if ((Split-Path -Parent $resolvedSmoke) -eq $tempRoot -and
            (Split-Path -Leaf $resolvedSmoke) -match '^typemate-selftest-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolvedSmoke -Force -Recurse
        }
    }
} else {
    Write-Host "Skipped compiled exe self-test (-SkipSelfTest)."
}

if ((Test-Path -LiteralPath $win11Dll) -and (Test-Path -LiteralPath $win11Msix)) {
    Copy-Item -LiteralPath $win11Dll -Destination (Join-Path $distDir "TypeMateContextMenu.dll") -Force
    $registerScript = Join-Path $PSScriptRoot "register-win11-context-menu.ps1"
    if (-not $PackageOnly -and (Test-Path -LiteralPath $registerScript)) {
        try {
            Write-Host "Registering Win11 Explorer context menu..."
            & $registerScript -ExternalLocation $distDir -AssetsDir $win11ContextMenuDir | Out-Host
        } catch {
            Write-Warning "Win11 context menu registration failed: $($_.Exception.Message)"
        }
    }
}

if (-not $PackageOnly) {
    Update-TypeMateShortcuts -Executable $output -IconFile $distIcon -CreateDesktop:$DesktopShortcut
}

if ($RestartRunningExe) {
    Write-Host "Starting TypeMate.exe..."
    if ($BackgroundRestart) {
        Start-Process -FilePath $output -ArgumentList "--background" -WorkingDirectory $distDir -WindowStyle Hidden | Out-Null
    } else {
        Refresh-OrphanTrayIcons
        Start-Process -FilePath $output -WorkingDirectory $distDir | Out-Null
        Release-KeyboardModifiers
    }
}

Write-Host "Built $output"
Write-Host "Embedded hotstrings: $($seen.Count)"
Write-Host "Runtime-editable hotstrings: $catalogCount"
