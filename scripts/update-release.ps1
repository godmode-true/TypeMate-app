param(
    [Parameter(Mandatory)] [ValidateSet("Check", "Prepare", "Apply", "Recover")] [string] $Mode,
    [Parameter(Mandatory)] [string] $InstallDir,
    [string] $CurrentVersion = "",
    [ValidateRange(0, 2147483647)] [int] $ParentPid = 0
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
Set-StrictMode -Version Latest

$releaseRepository = "godmode-true/TypeMate-app"
$packageName = "TypeMate-App-win64.exe"
$maximumManifestSize = 64KB
$maximumPackageSize = 256MB
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Test-PlainFile([string] $Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Недопустимый путь к файлу обновления."
    }
    return $true
}

function Assert-PlainDirectory([string] $Path) {
    $attributes = [IO.File]::GetAttributes($Path)
    if (-not ($attributes -band [IO.FileAttributes]::Directory) -or
        ($attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Недопустимая папка обновления."
    }
}

function Write-DurableBytes([string] $Path, [byte[]] $Bytes) {
    $temporary = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        $stream = [IO.FileStream]::new($temporary, 'CreateNew', 'Write', 'None', 4096, 'WriteThrough')
        try {
            $stream.Write($Bytes, 0, $Bytes.Length)
            $stream.Flush($true)
        } finally { $stream.Dispose() }
        if (Test-PlainFile $Path) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally { [IO.File]::Delete($temporary) }
}

function Copy-DurableFile([string] $Source, [string] $Destination) {
    $inputStream = [IO.File]::OpenRead($Source)
    try {
        $outputStream = [IO.FileStream]::new($Destination, 'CreateNew', 'Write', 'None', 65536, 'WriteThrough')
        try {
            $inputStream.CopyTo($outputStream)
            $outputStream.Flush($true)
        } finally { $outputStream.Dispose() }
    } finally { $inputStream.Dispose() }
}

function Write-UpdateStatus([string] $State, [string] $Version = "", [string] $Message = "", $Failure = $null,
        [long] $PackageSize = 0) {
    $text = "[Update]`r`nState=$State`r`nVersion=$Version`r`nMessage=$Message`r`nWorkerPid=$PID`r`n"
    if ($PackageSize -gt 0) { $text += "PackageSize=$PackageSize`r`n" }
    if ($State -eq "error") {
        try {
            $facts = @("stage=update-$($updateTrace.Stage)", "powershell=$($PSVersionTable.PSVersion)")
            if ($updateTrace.Target) { $facts += "target=$($updateTrace.Target)" }
            if ($null -ne $Failure) {
                for ($cause = $Failure.Exception; $null -ne $cause; $cause = $cause.InnerException) {
                    $facts += "exception={0}:0x{1:X8}" -f $cause.GetType().FullName, $cause.HResult
                    if ($cause -is [Net.WebException]) {
                        $facts += "network=$($cause.Status)"
                        if ($cause.Response -is [Net.HttpWebResponse]) { $facts += "http=$([int]$cause.Response.StatusCode)" }
                    }
                }
                foreach ($frame in ($Failure.ScriptStackTrace -split '\r?\n')) {
                    if ($frame -match 'update-release\.ps1:\D*(\d+)\s*$') { $facts += "frame=update-release.ps1:$($Matches[1])" }
                }
                $details = ($Failure.Exception.ToString(), $Failure.ScriptStackTrace -join ' ') -replace '[\x00-\x1f\x7f]', ' '
                $text += "LocalDetails=$($details.Substring(0, [Math]::Min(4096, $details.Length)))`r`n"
            }
            $text += "Mode=$Mode`r`nFacts=$($facts -join '|')`r`n"
        } catch {
            # Reporting cannot prevent status publication or recovery.
        }
    }
    # AutoHotkey's IniRead uses the Windows profile API, which recognizes UTF-16LE BOM.
    $bytes = [Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($text)
    Write-DurableBytes $statusPath $bytes
}

function Read-JsonFile([string] $Path) {
    if (-not (Test-PlainFile $Path) -or ([IO.FileInfo]::new($Path)).Length -gt $maximumManifestSize) {
        throw "Не удалось прочитать данные обновления."
    }
    return (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path, $utf8)))
}

function Convert-ReleaseVersion([string] $Value) {
    if ($Value -cnotmatch '^(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$') {
        throw "Неверный номер версии обновления."
    }
    $version = [version] $Value
    if ($version.Major -gt 65535 -or $version.Minor -gt 65535 -or $version.Build -gt 65535) {
        throw "Неверный номер версии обновления."
    }
    return $version
}

function Get-ExecutableVersion([string] $Path) {
    if (-not (Test-PlainFile $Path)) { throw "Исполняемый файл TypeMate отсутствует." }
    $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    if (-not $info.FileVersion -or $info.FilePrivatePart -ne 0) { throw "Неверная версия исполняемого файла TypeMate." }
    return (Convert-ReleaseVersion "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart)")
}

function Get-InstalledVersion {
    if ($CurrentVersion) { return (Convert-ReleaseVersion $CurrentVersion) }
    return (Get-ExecutableVersion $executablePath)
}

function Read-VerifiedOffer([string] $Path) {
    $config = Read-JsonFile $configPath
    if ($config.repository -isnot [string] -or $config.repository -cne $releaseRepository -or $config.publicKey -isnot [string] -or
        $config.publicKey -cnotmatch '^<RSAKeyValue>\s*<Modulus>[A-Za-z0-9+/=]+</Modulus>\s*<Exponent>[A-Za-z0-9+/=]+</Exponent>\s*</RSAKeyValue>$') {
        throw "Не удалось найти доверенный ключ обновления TypeMate."
    }
    $envelope = Read-JsonFile $Path
    if ($envelope.payload -isnot [string] -or $envelope.signature -isnot [string]) {
        throw "Получены недопустимые данные о подписи обновления TypeMate."
    }
    $payload = [Convert]::FromBase64String($envelope.payload)
    $signature = [Convert]::FromBase64String($envelope.signature)
    $rsa = [Security.Cryptography.RSACng]::new()
    try {
        $rsa.FromXmlString($config.publicKey)
        if ($rsa.KeySize -lt 2048 -or -not $rsa.VerifyData($payload, $signature,
                [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
            throw "Не удалось проверить подпись обновления TypeMate."
        }
    } finally { $rsa.Dispose() }

    $offer = ConvertFrom-Json -InputObject ($utf8.GetString($payload))
    $version = Convert-ReleaseVersion $offer.version
    if ($offer.product -cne "TypeMate" -or $offer.channel -cne "stable" -or $offer.platform -cne "win64" -or
        $offer.asset -cne $packageName -or ($offer.size -isnot [int] -and $offer.size -isnot [long]) -or
        $offer.size -le 0 -or $offer.size -gt $maximumPackageSize -or $offer.sha256 -cnotmatch '^[a-fA-F0-9]{64}$') {
        throw "Получены недопустимые данные об обновлении TypeMate."
    }
    return @{ Version = $version; Size = [long] $offer.size; Hash = ([string] $offer.sha256).ToUpperInvariant() }
}

function Read-CachedOffer {
    try { return (Read-VerifiedOffer $offerPath) }
    catch { return $null }
}

function Receive-GitHubAsset([uri] $Uri, [string] $Path, [long] $MaximumBytes, [int] $TimeoutMs) {
    $allowedHosts = @("github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com")
    $clock = [Diagnostics.Stopwatch]::StartNew()
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    for ($redirect = 0; $redirect -le 5; $redirect++) {
        $remaining = $TimeoutMs - $clock.ElapsedMilliseconds
        if ($remaining -le 0 -or $Uri.Scheme -cne "https" -or -not $Uri.IsDefaultPort -or
            $Uri.UserInfo -or $Uri.Host -notin $allowedHosts) {
            throw "Недопустимый адрес загрузки обновления или время загрузки истекло."
        }
        $request = [Net.HttpWebRequest] [Net.WebRequest]::Create($Uri)
        $request.AllowAutoRedirect = $false
        $request.UserAgent = "TypeMate Updater"
        $request.Timeout = [int] [Math]::Min($remaining, 15000)
        $request.ReadWriteTimeout = 15000
        $response = $request.GetResponse()
        try {
            if ([int] $response.StatusCode -in @(301, 302, 303, 307, 308)) {
                $location = $response.Headers["Location"]
                if (-not $location) { throw "Неверное перенаправление загрузки GitHub." }
                $Uri = [uri]::new($Uri, $location)
                continue
            }
            if ([int] $response.StatusCode -ne 200 -or $response.ContentLength -gt $MaximumBytes) {
                throw "Неверный ответ или размер файла обновления."
            }
            $inputStream = $response.GetResponseStream()
            $outputStream = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
            try {
                $buffer = [byte[]]::new(65536)
                $received = 0L
                do {
                    $remaining = $TimeoutMs - $clock.ElapsedMilliseconds
                    if ($remaining -le 0) { throw "Время загрузки обновления истекло." }
                    $inputStream.ReadTimeout = [int] [Math]::Min($remaining, 15000)
                    $count = $inputStream.Read($buffer, 0, $buffer.Length)
                    $received += $count
                    if ($received -gt $MaximumBytes) { throw "Размер файла обновления больше ожидаемого." }
                    $outputStream.Write($buffer, 0, $count)
                } while ($count -gt 0)
                $outputStream.Flush($true)
            } finally { $outputStream.Dispose() }
            return
        } finally { $response.Dispose() }
    }
    throw "Слишком много перенаправлений при загрузке обновления."
}

function Get-FileSha256([string] $Path) {
    $stream = [IO.File]::OpenRead($Path)
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha256.ComputeHash($stream))).Replace('-', '') }
    finally {
        $sha256.Dispose()
        $stream.Dispose()
    }
}

function Assert-MatchingPackage([string] $Path, $Offer) {
    if (-not (Test-PlainFile $Path) -or ([IO.FileInfo]::new($Path)).Length -ne $Offer.Size -or
        (Get-FileSha256 $Path) -cne $Offer.Hash) {
        throw "Размер или SHA-256 файла обновления не совпадает с подписанным манифестом."
    }
    if ((Get-ExecutableVersion $Path) -ne $Offer.Version) {
        throw "Версия исполняемого файла не совпадает с подписанным манифестом."
    }
}

function Invoke-Check {
    $installed = Get-InstalledVersion
    $cached = Read-CachedOffer
    $download = Join-Path $updateDir "$([Guid]::NewGuid().ToString('N')).json"
    try {
        try {
            Receive-GitHubAsset "https://github.com/$releaseRepository/releases/latest/download/typemate-update.json" `
                $download $maximumManifestSize 20000
        } catch {
            if ($null -ne $cached -and $cached.Version -gt $installed) {
                Write-UpdateStatus "available" $cached.Version "Показано ранее найденное обновление." -PackageSize $cached.Size
                return
            }
            throw "Не удалось проверить обновления на GitHub."
        }
        $updateTrace.Stage = "signature"
        $offer = Read-VerifiedOffer $download
        if ($null -ne $cached -and $cached.Version -gt $offer.Version) {
            $offer = $cached
        } elseif ($null -ne $cached -and $cached.Version -eq $offer.Version -and $cached.Hash -cne $offer.Hash) {
            throw "Один номер версии обновления соответствует разным пакетам."
        } else {
            Write-DurableBytes $offerPath ([IO.File]::ReadAllBytes($download))
        }
        if ($offer.Version -gt $installed) { Write-UpdateStatus "available" $offer.Version -PackageSize $offer.Size }
        else { Write-UpdateStatus "current" $installed }
    } finally { [IO.File]::Delete($download) }
}

function Start-TypeMateProcess([string] $Path, [string] $Arguments, [string] $Scratch = "") {
    $info = [Diagnostics.ProcessStartInfo]::new($Path, $Arguments)
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    if ($Scratch) { $info.EnvironmentVariables["TYPEMATE_SELF_TEST_ROOT"] = $Scratch }
    return [Diagnostics.Process]::Start($info)
}

function Stop-StartedProcess($Process) {
    if ($null -ne $Process -and -not $Process.HasExited) {
        $Process.Kill()
        if (-not $Process.WaitForExit(5000)) { throw "Проверяемый TypeMate ещё не завершился." }
    }
}

function Test-Candidate([string] $Path) {
    $scratch = Join-Path $updateDir "self-test-$([Guid]::NewGuid().ToString('N'))"
    $null = [IO.Directory]::CreateDirectory($scratch)
    $process = $null
    try {
        $process = Start-TypeMateProcess $Path "--self-test" $scratch
        if (-not $process.WaitForExit(45000)) { throw "Проверка новой версии заняла слишком много времени." }
        if ($process.ExitCode -ne 0) { throw "Проверка новой версии TypeMate завершилась с ошибкой." }
    } finally {
        try { Stop-StartedProcess $process }
        finally { if ($null -ne $process) { $process.Dispose() } }
        if (([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($scratch))) -ine $updateDir) {
            throw "Недопустимый путь к временной папке проверки TypeMate."
        }
        Assert-PlainDirectory $scratch
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}

function Invoke-Prepare {
    $updateTrace.Stage = "signature"
    $offer = Read-VerifiedOffer $offerPath
    $updateTrace.Target = $offer.Version
    $updateTrace.Stage = "verify"
    if ($offer.Version -le (Get-InstalledVersion)) { throw "Эта версия TypeMate уже установлена или устарела." }
    $download = Join-Path $updateDir "download-$([Guid]::NewGuid().ToString('N')).exe"
    try {
        $package = $packagePath
        try { Assert-MatchingPackage $package $offer }
        catch {
            $updateTrace.Stage = "download"
            Receive-GitHubAsset "https://github.com/$releaseRepository/releases/download/v$($offer.Version)/$packageName" `
                $download $offer.Size 180000
            $updateTrace.Stage = "verify"
            Assert-MatchingPackage $download $offer
            $package = $download
        }
        $updateTrace.Stage = "test"
        Test-Candidate $package
        $updateTrace.Stage = "prepare"
        if ($package -eq $download) {
            if (Test-PlainFile $packagePath) { [IO.File]::Replace($download, $packagePath, [NullString]::Value) }
            else { [IO.File]::Move($download, $packagePath) }
        }
        Write-UpdateStatus "ready" $offer.Version
    } finally { [IO.File]::Delete($download) }
}

function Get-RecoveryCommand {
    if ($root -ine $managedRoot) { return "" }
    $stableWorker = Join-Path $root "update-release.ps1"
    $powershell = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    # Windows limits the RunOnce command to 260 characters.
    $command = '"{0}" -NoP -NonI -W Hidden -EP Bypass -File "{1}" -Mode Recover -InstallDir "{2}"' -f `
        $powershell, $stableWorker, $root
    if ($command.Length -le 260) { return $command }
    return ""
}

function Register-Recovery {
    if ($PSCommandPath -ine (Join-Path $root "update-release.ps1")) { return }
    $command = Get-RecoveryCommand
    if (-not $command) { return }
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($runOnceKey)
    try {
        $key.SetValue($runOnceName, $command, [Microsoft.Win32.RegistryValueKind]::String)
        $key.Flush()
    } finally { $key.Dispose() }
}

function Clear-Transaction($Journal) {
    # Recovery can proceed idempotently while the journal exists, even if the worker exits here.
    [IO.File]::Delete($pendingPath)
    foreach ($path in @($backupPath, (Join-Path $updateDir "ready-$($Journal.nonce).txt"),
            (Join-Path $updateDir "committed-$($Journal.nonce).txt"))) {
        # A locked leftover in the updater directory cannot affect the committed executable.
        try { if (Test-PlainFile $path) { [IO.File]::Delete($path) } } catch { }
    }
    if ($Mode -eq "Apply") {
        $command = Get-RecoveryCommand
        if ($command) {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($runOnceKey, $true)
            if ($null -ne $key) {
                try {
                    if ($key.GetValue($runOnceName) -ceq $command) { $key.DeleteValue($runOnceName, $false) }
                } finally { $key.Dispose() }
            }
        }
    }
}

function Restore-Transaction {
    $journal = Read-JsonFile $pendingPath
    if ($journal.schema -ne 1 -or $journal.nonce -cnotmatch '^[a-f0-9]{32}$' -or
        $journal.previousSha256 -cnotmatch '^[a-fA-F0-9]{64}$' -or $journal.sha256 -cnotmatch '^[a-fA-F0-9]{64}$') {
        throw "Данные для восстановления обновления повреждены."
    }
    $oldVersion = Convert-ReleaseVersion $journal.previousVersion
    $newVersion = Convert-ReleaseVersion $journal.version
    $updateTrace.Target = $newVersion
    $updateTrace.Stage = "rollback"
    $currentHash = if (Test-PlainFile $executablePath) { Get-FileSha256 $executablePath } else { "" }
    $commit = Join-Path $updateDir "committed-$($journal.nonce).txt"
    $committed = (Test-PlainFile $commit) -and ([IO.FileInfo]::new($commit)).Length -eq 64 -and
        [IO.File]::ReadAllText($commit) -ieq $journal.sha256
    if ($committed) {
        if ($currentHash -ine $journal.sha256) { throw "Обновлённый TypeMate отличается от ожидаемого файла." }
    } elseif ($currentHash -ine $journal.previousSha256) {
        if (($currentHash -and $currentHash -ine $journal.sha256) -or -not (Test-PlainFile $backupPath) -or
            (Get-FileSha256 $backupPath) -ine $journal.previousSha256) {
            throw "Не удалось подтвердить резервную копию TypeMate или состояние установки."
        }
        $restore = Join-Path $updateDir "restore-$([Guid]::NewGuid().ToString('N')).exe"
        try {
            Copy-DurableFile $backupPath $restore
            if ($currentHash) { [IO.File]::Replace($restore, $executablePath, [NullString]::Value) }
            else { [IO.File]::Move($restore, $executablePath) }
        } finally { [IO.File]::Delete($restore) }
    }
    Clear-Transaction $journal
    if ($committed) { return @{ State = "current"; Version = $newVersion } }
    return @{ State = "error"; Version = $oldVersion; Message = "Предыдущая версия TypeMate восстановлена после прерванного обновления." }
}

function Open-UpdateParent {
    if (-not $ParentPid) { return }
    $parentProcess = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue
    if ($null -eq $parentProcess) { return }
    try {
        # Keep the same process handle through the shutdown handshake. The app may exit
        # as soon as it sees State=applying, at which point its modules may be unavailable.
        for ($attempt = 0; $attempt -lt 10; $attempt++) {
            if ($parentProcess.WaitForExit(0)) { return $parentProcess }
            $parentPath = $parentProcess.Path
            if ($parentPath) {
                $parentPath = $parentPath -replace '^\\\\\?\\(?=[A-Za-z]:)', ''
                if ([IO.Path]::GetFullPath($parentPath) -ine $executablePath) {
                    throw "TypeMate передал неверный идентификатор процесса."
                }
                $null = $parentProcess.Handle
                return $parentProcess
            }
            if ($parentProcess.WaitForExit(50)) { return $parentProcess }
        }
        throw "Не удалось проверить запущенный TypeMate."
    } catch {
        $parentProcess.Dispose()
        throw
    }
}

function Wait-ForParent($ParentProcess) {
    if ($null -ne $ParentProcess -and -not $ParentProcess.WaitForExit(20000)) {
        throw "TypeMate ещё работает. Повторите попытку после закрытия программы."
    }
}

function Wait-ForReadiness($Process, [string] $ReadyPath) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt 45000) {
        if ($Process.HasExited) { throw "Новая версия TypeMate завершилась во время запуска." }
        try {
            if ((Test-PlainFile $ReadyPath) -and ([IO.FileInfo]::new($ReadyPath)).Length -lt 64 -and
                [IO.File]::ReadAllText($ReadyPath).Trim() -ceq [string] $Process.Id) { return }
        } catch [IO.IOException] {
            # The app can still be closing the readiness file on this poll.
        }
        Start-Sleep -Milliseconds 150
    }
    throw "Новая версия TypeMate не подтвердила успешный запуск."
}

function Invoke-Apply {
    if (-not $ParentPid) { throw "Для обновления нужен запущенный TypeMate." }
    $updateTrace.Stage = "signature"
    $offer = Read-VerifiedOffer $offerPath
    $updateTrace.Target = $offer.Version
    $updateTrace.Stage = "verify"
    $installed = Get-ExecutableVersion $executablePath
    if ($offer.Version -le $installed) { throw "Эта версия TypeMate уже установлена или устарела." }
    Assert-MatchingPackage $packagePath $offer

    $updateTrace.Stage = "apply"
    $nonce = [Guid]::NewGuid().ToString('N')
    $journal = @{
        schema = 1
        nonce = $nonce
        version = [string] $offer.Version
        sha256 = $offer.Hash
        previousVersion = [string] $installed
        previousSha256 = ""
    }
    $previousStopped = $false
    $candidate = $null
    $parentProcess = Open-UpdateParent
    try {
        Write-UpdateStatus "applying" $offer.Version
        Wait-ForParent $parentProcess
        $previousStopped = $true
        if (Test-PlainFile $backupPath) { [IO.File]::Delete($backupPath) }
        Copy-DurableFile $executablePath $backupPath
        $journal.previousSha256 = Get-FileSha256 $backupPath
        Write-DurableBytes $pendingPath ($utf8.GetBytes((ConvertTo-Json -Compress -InputObject $journal)))
        Register-Recovery

        [IO.File]::Replace($packagePath, $executablePath, [NullString]::Value)
        $updateTrace.Stage = "restart"
        $candidate = Start-TypeMateProcess $executablePath "--update-boot=$nonce --background"
        Wait-ForReadiness $candidate (Join-Path $updateDir "ready-$nonce.txt")
        Write-DurableBytes (Join-Path $updateDir "committed-$nonce.txt") ($utf8.GetBytes($offer.Hash))
    } catch {
        if ($previousStopped) {
            Stop-StartedProcess $candidate
            if (Test-PlainFile $pendingPath) { $null = Restore-Transaction }
            (Start-TypeMateProcess $executablePath "--background").Dispose()
        }
        throw
    } finally {
        if ($null -ne $candidate) { $candidate.Dispose() }
        if ($null -ne $parentProcess) { $parentProcess.Dispose() }
    }
    Clear-Transaction $journal
    Write-UpdateStatus "current" $offer.Version
}

function Invoke-ReleaseWorker {
    if ($InstallDir -notmatch '^[A-Za-z]:[\\/]') { throw "Путь установки TypeMate должен быть абсолютным." }
    $root = [IO.Path]::GetFullPath($InstallDir)
    if ($root -eq [IO.Path]::GetPathRoot($root)) { throw "Недопустимая папка установки TypeMate." }
    $root = $root.TrimEnd('\')
    Assert-PlainDirectory $root
    $updateDir = Join-Path $root "updates"
    $null = [IO.Directory]::CreateDirectory($updateDir)
    Assert-PlainDirectory $updateDir
    $executablePath = Join-Path $root "TypeMate.exe"
    $configPath = Join-Path $root "update-config.json"
    $statusPath = Join-Path $updateDir "status.ini"
    $offerPath = Join-Path $updateDir "offer.json"
    $packagePath = Join-Path $updateDir $packageName
    $pendingPath = Join-Path $updateDir "pending.json"
    $backupPath = Join-Path $updateDir "previous.exe"
    $runOnceKey = 'Software\Microsoft\Windows\CurrentVersion\RunOnce'
    $runOnceName = '!TypeMateUpdateRecovery'
    $managedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA "Programs\TypeMate"))

    $updateTrace = @{ Stage = $Mode.ToLowerInvariant(); Target = "" }
    $mutex = $null
    $ownsMutex = $false
    $lock = $null
    try {
        if ($root -ieq $managedRoot) {
            $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            $mutex = [Threading.Mutex]::new($false, "Local\TypeMate.Setup.$sid")
            try { $ownsMutex = $mutex.WaitOne(0) }
            catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
            if (-not $ownsMutex) { return 2 }
        }
        $lockPath = Join-Path $updateDir "worker.lock"
        $null = Test-PlainFile $lockPath
        try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch [IO.IOException] { return 2 }

        try {
            $pending = Test-PlainFile $pendingPath
            if ($Mode -eq "Recover") {
                if ($pending) {
                    try { Write-UpdateStatus "recovering" } catch {}
                    $parentProcess = Open-UpdateParent
                    try { Wait-ForParent $parentProcess }
                    finally { if ($null -ne $parentProcess) { $parentProcess.Dispose() } }
                    $status = Restore-Transaction
                    try { Write-UpdateStatus @status }
                    finally { if ($ParentPid) { (Start-TypeMateProcess $executablePath "--background").Dispose() } }
                }
            } elseif ($pending) {
                throw "Сначала завершите восстановление предыдущего обновления TypeMate."
            } else {
                switch ($Mode) {
                    "Check" { Invoke-Check }
                    "Prepare" { Invoke-Prepare }
                    "Apply" { Invoke-Apply }
                }
            }
            return 0
        } catch {
            $message = $_.Exception.Message -replace '[\x00-\x1f\x7f]', ' '
            if ($message.Length -gt 400) { $message = $message.Substring(0, 400) }
            Write-UpdateStatus "error" "" $message $_
            return 1
        }
    } finally {
        if ($null -ne $lock) { $lock.Dispose() }
        if ($ownsMutex) { $mutex.ReleaseMutex() }
        if ($null -ne $mutex) { $mutex.Dispose() }
    }
}

if ($MyInvocation.InvocationName -ne '.') { exit (Invoke-ReleaseWorker) }
