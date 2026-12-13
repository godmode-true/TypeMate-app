param([string] $ProgressPath = "", [Collections.Generic.List[string]] $SetupTrace = $null)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$ProgressPreference = "SilentlyContinue"

if (-not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq "ARM64") {
    throw "Для установки нужна Windows x64."
}

function Write-InstallProgress([int] $Step, [string] $Message, [string] $StageName) {
    if ($null -ne $SetupTrace) {
        $SetupTrace.Add("stage=$StageName")
        Write-Host "[$Step/5] $Message"
    }
    if (-not $ProgressPath) { return }
    $temporary = "$ProgressPath.tmp"
    try {
        [IO.File]::WriteAllText($temporary, "[Setup]`r`nStep=$Step`r`nMessage=$Message`r`n", [Text.Encoding]::Unicode)
        if ([IO.File]::Exists($ProgressPath)) { [IO.File]::Replace($temporary, $ProgressPath, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $ProgressPath) }
    } catch [IO.IOException] {
        # A status file read must not interrupt installation.
    } finally {
        try { [IO.File]::Delete($temporary) } catch [IO.IOException] {}
    }
}

function Get-VSCodeCli {
    $paths = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Microsoft VS Code\bin\code.cmd"),
        (Join-Path $env:ProgramFiles "Microsoft VS Code\bin\code.cmd")
    )
    foreach ($cli in $paths) {
        $editor = Join-Path (Split-Path -Parent (Split-Path -Parent $cli)) "Code.exe"
        if ([IO.File]::Exists($cli) -and [IO.File]::Exists($editor)) { return $cli }
    }
    return ""
}

function Install-VSCode {
    Write-InstallProgress 3 "Загружаем VS Code" "download-vscode"
    Write-Host "Устанавливаю Microsoft VS Code для текущего пользователя..."
    $installer = Join-Path ([System.IO.Path]::GetTempPath()) ("TypeMate-VSCode-" + [guid]::NewGuid().ToString("N") + ".exe")
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri "https://update.code.visualstudio.com/latest/win32-x64-user/stable" -OutFile $installer
        $signature = Get-AuthenticodeSignature -LiteralPath $installer
        if ($signature.Status -ne "Valid" -or $signature.SignerCertificate.Subject -notmatch '(^|, )CN=Microsoft Corporation(,|$)') {
            throw "Не удалось проверить подпись установщика Microsoft VS Code."
        }
        Write-InstallProgress 3 "Устанавливаем VS Code" "install-vscode"
        $install = Start-Process -FilePath $installer -ArgumentList @(
            "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/MERGETASKS=!runcode", "/copilotcli=none"
        ) -PassThru -WindowStyle Hidden
        if (-not $install.WaitForExit(900000) -or $install.ExitCode -ne 0) {
            throw "Microsoft VS Code не установился. Повторите установку TypeMate."
        }
    } finally {
        if (Test-Path -LiteralPath $installer) { Remove-Item -LiteralPath $installer -Force }
    }
}

function Get-RegisteredFontFile {
    param([string] $Key, [string] $Name, [string] $Directory)
    $file = [Microsoft.Win32.Registry]::GetValue($Key, $Name, $null)
    if ($file -isnot [string] -or -not $file) { return }
    try { $file = [IO.Path]::Combine($Directory, $file) }
    catch [ArgumentException] { return }
    if ([IO.File]::Exists($file)) { return $file }
}

function Install-TranscriberFont {
    param(
        [string] $UserFonts = "HKEY_CURRENT_USER\Software\Microsoft\Windows NT\CurrentVersion\Fonts",
        [string] $SystemFonts = "HKEY_LOCAL_MACHINE\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    )
    $styles = [ordered]@{
        "Regular" = "Regular"
        "Bold" = "Bold"
        "Italic" = "Italic"
        "BoldItalic" = "Bold Italic"
    }
    $fontDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $changed = $false

    foreach ($style in $styles.Keys) {
        $label = "JetBrains Mono $($styles[$style]) (TrueType)"
        if ((Get-RegisteredFontFile $UserFonts $label $fontDirectory) -or
            (Get-RegisteredFontFile $SystemFonts $label (Join-Path $env:WINDIR "Fonts"))) {
            continue
        }

        if (-not $changed) {
            Write-Host "Устанавливаю шрифт JetBrains Mono для текущего пользователя..."
            if (-not ("TypeMateFontInstaller" -as [type])) {
                Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class TypeMateFontInstaller {
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
    public static extern int AddFontResource(string fileName);

    [DllImport("user32.dll")]
    public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam,
        IntPtr lParam, uint flags, uint timeout, out UIntPtr result);
}
'@
            }
            New-Item -ItemType Directory -Force -Path $fontDirectory | Out-Null
            $changed = $true
        }

        $fileName = "JetBrainsMono-$style.ttf"
        $source = Join-Path $PSScriptRoot "fonts\$fileName"
        $target = Join-Path $fontDirectory $fileName
        if (-not [IO.File]::Exists($target) -or (Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
            Copy-Item -LiteralPath $source -Destination $target -Force
        }
        if ([TypeMateFontInstaller]::AddFontResource($target) -eq 0) {
            throw "Windows не смогла загрузить шрифт $fileName."
        }
        [Microsoft.Win32.Registry]::SetValue($UserFonts, $label, $target)
    }

    if ($changed) {
        $fontChangeResult = [UIntPtr]::Zero
        [void][TypeMateFontInstaller]::SendMessageTimeout([IntPtr]0xffff, 0x001d, [IntPtr]::Zero,
            [IntPtr]::Zero, 2, 1000, [ref]$fontChangeResult)
    }
}

function Assert-ReleasePayload {
    param([string[]] $Names)
    $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot "payload-sha256.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($name in $Names) {
        $path = Join-Path $PSScriptRoot $name
        $entry = $manifest.PSObject.Properties[$name.Replace('\', '/')]
        if (-not $entry -or -not (Test-Path -LiteralPath $path -PathType Leaf) -or
            (Get-FileHash -LiteralPath $path).Hash -ne $entry.Value) {
            throw "Файл комплекта повреждён или отсутствует: $name. Скачайте и распакуйте архив заново."
        }
    }
}

function Get-ReleaseDownload {
    param([string] $Name, [string[]] $Urls, [string] $Sha256, [string] $Directory, [string] $Component, [string] $Existing = "")
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null
    $archive = Join-Path $Directory $Name
    if ($Existing -and (Test-Path -LiteralPath $Existing -PathType Leaf) -and (Get-FileHash -LiteralPath $Existing).Hash -eq $Sha256) {
        Copy-Item -LiteralPath $Existing -Destination $archive
    } else {
        Write-InstallProgress 3 "Загружаем $Component" "download-$Component"
        Write-Host "Загружаю $Name..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        for ($i = 0; $i -lt $Urls.Count; $i++) {
            try {
                Invoke-WebRequest -UseBasicParsing -Uri $Urls[$i] -TimeoutSec 300 -OutFile $archive
                break
            } catch [Net.WebException] {
                if ($i + 1 -eq $Urls.Count) { throw }
                [IO.File]::Delete($archive)
                Write-Host "Пробую резервный адрес для $Name..."
            }
        }
    }
    if ((Get-FileHash -LiteralPath $archive).Hash -ne $Sha256) {
        throw "Контрольная сумма $Name не совпала. Запустите установку ещё раз."
    }
    return $archive
}

function Prepare-ReleaseDependencies {
    param([string] $Candidate, [string] $InstallDir, [string] $Downloads)

    $playerName = "vlc-3.0.24"
    $target = Join-Path $InstallDir "player\$playerName"
    $expectedFiles = @("vlc.exe", "libvlc.dll", "libvlccore.dll", "lua\http\requests\status.xml")
    $playerReady = -not ($expectedFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $target $_) -PathType Leaf) })
    if (-not $playerReady -or (Get-Item -LiteralPath "$target\vlc.exe").VersionInfo.FileVersion -ne "3.0.24") {
        $name = "vlc-3.0.24-win64.zip"
        $url = "https://download.videolan.org/pub/videolan/vlc/3.0.24/win64/$name"
        $hash = "FCF30850371AD10C9373CC4F0F4501E7DEE49E3E9AE9F20C72FB2661A1CA6323"
        $archive = Get-ReleaseDownload $name $url $hash $Downloads "VLC"
        $player = Join-Path $Candidate "player"
        Expand-Archive -LiteralPath $archive -DestinationPath $player
        $stagedPlayer = Join-Path $player $playerName
        if ($expectedFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $stagedPlayer $_) -PathType Leaf) }) {
            throw "Не удалось полностью распаковать VLC."
        }
        "player\$playerName"
    }

    $vibe = "vibe_3.0.19_x64-setup.exe"
    $vibeUrl = "https://github.com/thewh1teagle/vibe/releases/download/v3.0.19/$vibe"
    $vibeHash = "94045EA713C9D70CF1A5727CF4C1CC73117DE128526FA89D374F3FF530C7F5A3"
    $null = Get-ReleaseDownload $vibe $vibeUrl $vibeHash (Join-Path $Candidate "installers") "Vibe" (Join-Path $InstallDir "installers\$vibe")
    "installers\$vibe"

}

function Prepare-ReleaseProbe {
    param([string] $Candidate, [string] $InstallDir, [string] $Downloads)
    $ffmpeg = "ffmpeg-9.1-essentials_build"
    $installedProbe = Join-Path $InstallDir "tools\ffprobe.exe"
    $installedLicense = Join-Path $InstallDir "tools\FFmpeg-LICENSE.txt"
    if ((Test-Path -LiteralPath $installedProbe -PathType Leaf) -and (Test-Path -LiteralPath $installedLicense -PathType Leaf) -and
        (Get-FileHash -LiteralPath $installedProbe).Hash -eq "DF0199F606FAA88E9AD192732A7C3987ACFB647663534C297772E17730611A08" -and
        (Get-FileHash -LiteralPath $installedLicense).Hash -eq "8CEB4B9EE5ADEDDE47B31E975C1D90C73AD27B6B165A1DCD80C7C545EB65B903") { return }
    $ffmpegUrls = @(
        "https://github.com/GyanD/codexffmpeg/releases/download/9.1/$ffmpeg.zip"
        "https://www.gyan.dev/ffmpeg/builds/packages/$ffmpeg.zip"
    )
    $ffmpegHash = "B9BBBB3ACECE000CBEEC994F856649354E52C773807841E78908374B24D658FD"
    $toolsDir = Join-Path $Candidate "tools"
    New-Item -ItemType Directory -Path $toolsDir | Out-Null
    $archive = Get-ReleaseDownload "$ffmpeg.zip" $ffmpegUrls $ffmpegHash $Downloads "FFmpeg"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("$ffmpeg/bin/ffprobe.exe"), (Join-Path $toolsDir "ffprobe.exe"))
        [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry("$ffmpeg/LICENSE"), (Join-Path $toolsDir "FFmpeg-LICENSE.txt"))
    } finally { $zip.Dispose() }
    "tools\ffprobe.exe"
    "tools\FFmpeg-LICENSE.txt"
}

function Test-ReleaseExecutable {
    param([string] $Candidate, [string] $Scratch)
    $info = [Diagnostics.ProcessStartInfo]::new((Join-Path $Candidate "TypeMate.exe"), "--self-test")
    $info.WorkingDirectory = $Candidate
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    $info.EnvironmentVariables["TYPEMATE_SELF_TEST_ROOT"] = $Scratch
    foreach ($name in @("APPDATA", "LOCALAPPDATA", "USERPROFILE")) {
        $path = Join-Path $Scratch $name
        New-Item -ItemType Directory -Force -Path $path | Out-Null
        $info.EnvironmentVariables[$name] = $path
    }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(45000)) {
            $process.Kill()
            throw "Проверка TypeMate заняла слишком много времени."
        }
        if ($process.ExitCode -ne 0) {
            $message = "Проверка TypeMate завершилась с кодом $($process.ExitCode)."
            $details = (@($stdout.GetAwaiter().GetResult(), $stderr.GetAwaiter().GetResult()) -join [Environment]::NewLine).Trim()
            if ($details) {
                $firstLine = ($details -split '\r?\n', 2)[0]
                $message += [Environment]::NewLine + $firstLine.Substring(0, [Math]::Min(300, $firstLine.Length))
            }
            if ($null -ne $SetupTrace) {
                Write-Host $details
                throw $message
            }
            try {
                $logPath = Join-Path ([IO.Path]::GetTempPath()) "TypeMate-setup-check.log"
                [IO.File]::WriteAllLines($logPath, @($message, "Windows $([Environment]::OSVersion.Version)", $details),
                    [Text.UTF8Encoding]::new($false))
                $message += [Environment]::NewLine + "Журнал: $logPath"
            } catch {}
            throw $message
        }
    } finally { $process.Dispose() }
}

function Publish-ReleaseFiles {
    param([string] $Candidate, [string] $InstallDir, [string] $Previous, [string[]] $Names, [scriptblock] $Activate)
    $changes = [Collections.Generic.List[object]]::new()
    try {
        foreach ($name in $Names) {
            $source = Join-Path $Candidate $name
            $target = Join-Path $InstallDir $name
            $backup = Join-Path $Previous $name
            $directory = Test-Path -LiteralPath $source -PathType Container
            New-Item -ItemType Directory -Force -Path @((Split-Path -Parent $target), (Split-Path -Parent $backup)) | Out-Null
            if ($directory) {
                if (Test-Path -LiteralPath $target) { [IO.Directory]::Move($target, $backup) }
                $change = @{ Target = $target; Backup = $backup; Directory = $true; Applied = $false }
                $changes.Add($change)
                [IO.Directory]::Move($source, $target)
                $change.Applied = $true
            } else {
                if (Test-Path -LiteralPath $target) { [IO.File]::Replace($source, $target, $backup) }
                else { [IO.File]::Move($source, $target) }
                $changes.Add(@{ Target = $target; Backup = $backup; Directory = $false; Applied = $true })
            }
        }
        & $Activate
    } catch {
        $rollbackErrors = @()
        for ($i = $changes.Count - 1; $i -ge 0; $i--) {
            $change = $changes[$i]
            try {
                if ($change.Directory) {
                    if ($change.Applied) { [IO.Directory]::Move($change.Target, (Join-Path $Previous ("failed-" + $i))) }
                    if (Test-Path -LiteralPath $change.Backup) { [IO.Directory]::Move($change.Backup, $change.Target) }
                } elseif (Test-Path -LiteralPath $change.Backup) {
                    [IO.File]::Replace($change.Backup, $change.Target, [NullString]::Value)
                } elseif ($change.Applied) {
                    [IO.File]::Delete($change.Target)
                }
            } catch {
                $rollbackErrors += $_.Exception.Message
            }
        }
        if ($rollbackErrors) {
            $exception = [InvalidOperationException]::new("Не удалось полностью восстановить файлы. Резервная копия: $Previous. $($rollbackErrors -join ' ')", $_.Exception)
            $exception.Data["KeepSetupDirectory"] = $true
            throw $exception
        }
        throw
    }
}

$payload = @("TypeMate.ico", "typemate-shortcuts.ps1", "setup-transcriber-profile.ps1", "transcriber-profile.json", "typemate-vscode.vsix", "TypeMate.exe")
$updateFiles = @("update-config.json", "update-release.ps1")
$includedUpdateFiles = @($updateFiles | Where-Object { Test-Path -LiteralPath (Join-Path $PSScriptRoot $_) -PathType Leaf })
$managed = $includedUpdateFiles.Count -eq $updateFiles.Count
if ($managed) {
    $payload = $updateFiles + @("LICENSE.txt", "INSTALL.txt", "THIRD-PARTY-NOTICES.txt", "AutoHotkey-LICENSE.txt",
        "FLUENT-EMOJI-LICENSE.txt", "fonts\OFL.txt") + $payload
} elseif ($includedUpdateFiles.Count) {
    throw "В комплекте отсутствует файл автоматического обновления. Скачайте установщик заново."
}
$fonts = @("Regular", "Bold", "Italic", "BoldItalic") | ForEach-Object { "fonts\JetBrainsMono-$_.ttf" }
Assert-ReleasePayload ($payload + $fonts)
if ($null -ne $SetupTrace) { $SetupTrace.Add("stage=preflight") }

$programs = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA "Programs"))
$installDir = Join-Path $programs "TypeMate"
$exe = Join-Path $installDir "TypeMate.exe"
$updateDirectory = Join-Path $installDir "updates"
$updateJournal = Join-Path $updateDirectory "pending.json"
if ($managed -and (Test-Path -LiteralPath $updateJournal)) {
    $powershell = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    & $powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "update-release.ps1") `
        -Mode Recover -InstallDir $installDir
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $updateJournal)) {
        throw "TypeMate не смог завершить восстановление после обновления. Повторите установку после запуска TypeMate."
    }
}

$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$mutex = [System.Threading.Mutex]::new($false, "Local\TypeMate.Setup.$identity")
$locked = $false
$updateLock = $null
$stage = ""
$keepStage = $false
$restartPrevious = $false
try {
    try { $locked = $mutex.WaitOne(0) }
    catch [System.Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw "Установка TypeMate уже открыта." }

    $installedUpdateFiles = @($updateFiles | Where-Object { Test-Path -LiteralPath (Join-Path $installDir $_) -PathType Leaf })
    if ($managed -or $installedUpdateFiles.Count) {
        [IO.Directory]::CreateDirectory($updateDirectory) | Out-Null
        try {
            $updateLock = [IO.File]::Open((Join-Path $updateDirectory "worker.lock"), [IO.FileMode]::OpenOrCreate,
                [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        } catch [IO.IOException] { throw "Обновление TypeMate уже выполняется. Повторите установку после его завершения." }
        if (Test-Path -LiteralPath $updateJournal) { throw "TypeMate ещё завершает обновление. Повторите установку после его завершения." }
    }
    if ($managed -and $installedUpdateFiles.Count -eq $updateFiles.Count -and [IO.File]::Exists($exe)) {
        $current = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
        $incoming = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $PSScriptRoot "TypeMate.exe"))
        $installedVersion = [Version]::new($current.FileMajorPart, $current.FileMinorPart, $current.FileBuildPart)
        $setupVersion = [Version]::new($incoming.FileMajorPart, $incoming.FileMinorPart, $incoming.FileBuildPart)
        if ($installedVersion -gt $setupVersion) {
            throw "Уже установлена более новая версия TypeMate ($installedVersion). Скачайте актуальный установщик."
        }
    }
    $sessionId = (Get-Process -Id $PID).SessionId
    $running = @(Get-Process -Name "TypeMate" -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $sessionId)
    if (@($running | Where-Object Path -NE $exe).Count) {
        throw "Закройте другой экземпляр TypeMate и повторите установку."
    }

    $stage = Join-Path $programs (".TypeMate-setup-" + [guid]::NewGuid().ToString("N"))
    $candidate = Join-Path $stage "candidate"
    New-Item -ItemType Directory -Force -Path $candidate | Out-Null
    foreach ($name in $payload) {
        $target = Join-Path $candidate $name
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $target
    }
    Write-InstallProgress 2 "Проверяем файлы TypeMate" "self-test"
    Write-Host "Проверяю новый TypeMate..."
    $scratch = Join-Path $stage "self-test"
    Test-ReleaseExecutable $candidate $scratch

    $cli = Get-VSCodeCli
    $managedUpgrade = $managed -and [IO.File]::Exists($exe) -and $cli
    if ($null -ne $SetupTrace) { $SetupTrace.Add("stage=ffprobe") }
    $dependencies = @(Prepare-ReleaseProbe $candidate $installDir (Join-Path $stage "downloads"))
    if (-not $managedUpgrade) {
        Write-InstallProgress 3 "Готовим компоненты" "dependencies"
        $dependencies += @(Prepare-ReleaseDependencies $candidate $installDir (Join-Path $stage "downloads"))
        if (-not $cli) {
            Install-VSCode
            $cli = Get-VSCodeCli
        }
        if (-not $cli) { throw "Microsoft VS Code не найден после установки." }
        Write-InstallProgress 3 "Настраиваем профиль Transcriber" "fonts"
        Install-TranscriberFont
        if ($null -ne $SetupTrace) { $SetupTrace.Add("stage=profile") }
        Write-Host "Готовлю рабочий профиль Transcriber..."
        $manifest = Join-Path $scratch "Local\TypeMate\Runtime\vscode-extension\typemate-vscode\package.json"
        $profileArgs = @{
            CodeCli = $cli
            VsixPath = Join-Path $candidate "typemate-vscode.vsix"
            ProfilePath = Join-Path $candidate "transcriber-profile.json"
            ExtensionVersion = [version](Get-Content -LiteralPath $manifest -Encoding UTF8 -Raw | ConvertFrom-Json).version
        }
        & (Join-Path $candidate "setup-transcriber-profile.ps1") @profileArgs
    }

    $running = @(Get-Process -Name "TypeMate" -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $sessionId)
    if (@($running | Where-Object Path -NE $exe).Count) { throw "Закройте другой экземпляр TypeMate и повторите установку." }
    Write-InstallProgress 4 "Копируем файлы TypeMate" "copy"
    if ($running.Count) {
        Write-InstallProgress 4 "Закрываем прежнюю версию TypeMate" "shutdown"
        $restartPrevious = $true
        Start-Process -FilePath $exe -ArgumentList "--shutdown" -WindowStyle Hidden | Out-Null
        foreach ($process in $running) {
            if (-not $process.WaitForExit(15000)) {
                throw "TypeMate ещё завершает работу. Повторите установку после его закрытия."
            }
        }
    }

    if ($null -ne $SetupTrace) { $SetupTrace.Add("stage=publish") }
    Publish-ReleaseFiles $candidate $installDir (Join-Path $stage "previous") ($dependencies + $payload) {
        Write-InstallProgress 5 "Запускаем TypeMate" "launch"
        $launch = @{ FilePath = $exe; WorkingDirectory = $installDir; WindowStyle = "Hidden"; PassThru = $true }
        if ($managedUpgrade) {
            Write-Host "Запускаю обновлённый TypeMate в фоне."
            $launch.ArgumentList = "--background"
        } else {
            Write-Host "Запускаю TypeMate в фоне. Готовность загрузок видна в разделе «Компоненты»."
            $launch.ArgumentList = "--setup-components --background"
        }
        $app = Start-Process @launch
        try {
            if ($app.WaitForExit(1200)) { throw "TypeMate завершился при запуске (код $($app.ExitCode))." }
        } finally { $app.Dispose() }
    }
    $restartPrevious = $false
    try {
        . (Join-Path $installDir "typemate-shortcuts.ps1")
        Update-TypeMateShortcuts -Executable $exe -IconFile (Join-Path $installDir "TypeMate.ico") -CreateDesktop -CreateStartMenu
    } catch {
        Write-Warning "TypeMate установлен. Создать ярлык не удалось. Запустите $exe. $($_.Exception.Message)"
    }
} catch {
    $keepStage = $_.Exception.Data.Contains("KeepSetupDirectory")
    if (-not $keepStage -and $restartPrevious -and
        -not (Get-Process -Name "TypeMate" -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $sessionId)) {
        try { Start-Process -FilePath $exe -ArgumentList "--background" -WorkingDirectory $installDir -WindowStyle Hidden | Out-Null }
        catch { Write-Warning "Откройте прежний TypeMate по пути $exe. $($_.Exception.Message)" }
    }
    throw
} finally {
    if ($stage -and -not $keepStage -and (Test-Path -LiteralPath $stage)) {
        $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
        if ((Split-Path -Parent $resolvedStage) -eq $programs -and (Split-Path -Leaf $resolvedStage) -match '^\.TypeMate-setup-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolvedStage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ($null -ne $updateLock) { $updateLock.Dispose() }
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
