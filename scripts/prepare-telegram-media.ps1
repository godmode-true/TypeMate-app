param(
    [Parameter(Mandatory)][string] $SourcePath,
    [Parameter(Mandatory)][string] $OutputPath,
    [Parameter(Mandatory)][string] $FfmpegPath,
    [Parameter(Mandatory)][string] $FfprobePath,
    [Parameter(Mandatory)][string] $WorkDir,
    [ValidateRange(1000000, 2000000000)][long] $LimitBytes = 2000000000,
    [switch] $CpuOnly
)

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
$progressPath = Join-Path $WorkDir 'progress.txt'
$encoderProgress = Join-Path $WorkDir 'ffmpeg-progress.txt'
$logPath = Join-Path $WorkDir 'telegram.log'
$cancelPath = Join-Path $WorkDir 'cancel.flag'
$temporaryDir = $null
$temporaryOutput = $null
$progressPercent = 0
$publishedPath = ''
$duration = 0
$encodeStart = 0
$encodeEnd = 0

function Write-Status([int] $Percent, [string] $Message, [string] $State = 'running') {
    $script:progressPercent = [Math]::Max($script:progressPercent, $Percent)
    $seconds = $script:duration.ToString([System.Globalization.CultureInfo]::InvariantCulture)
    [System.IO.File]::WriteAllText($progressPath, ("status=$State`npercent=$script:progressPercent`nmessage=$Message`n" +
        "duration=$seconds`nencodeStart=$script:encodeStart`nencodeEnd=$script:encodeEnd`noutput=$script:publishedPath`n"), $utf8)
}

function Test-Cancellation {
    if ([System.IO.File]::Exists($cancelPath)) {
        throw [System.OperationCanceledException]::new('Подготовка медиа остановлена.')
    }
}

function Invoke-MediaProcess([string] $Executable, [string[]] $MediaArguments) {
    Test-Cancellation
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    # Windows PowerShell uses .NET Framework, which exposes Arguments only.
    $start.Arguments = ($MediaArguments | ForEach-Object {
        '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
    }) -join ' '
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = $utf8
    $start.StandardErrorEncoding = $utf8
    $process = [System.Diagnostics.Process]::Start($start)
    try {
        try { $process.PriorityClass = 'BelowNormal' } catch { }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        while (-not $process.WaitForExit(500)) {
            Test-Cancellation
        }
        $errors = $stderr.GetAwaiter().GetResult()
        if ($errors) { [System.IO.File]::AppendAllText($logPath, $errors + "`n", $utf8) }
        return @{ ExitCode = $process.ExitCode; Output = $stdout.GetAwaiter().GetResult() }
    } finally {
        if (-not $process.HasExited) {
            try { $process.Kill() } catch [System.InvalidOperationException] { }
            $process.WaitForExit()
        }
        $process.Dispose()
    }
}

function Read-MediaInfo([string] $Path) {
    $info = Invoke-MediaProcess $FfprobePath @('-v', 'error', '-show_format', '-show_streams', '-of', 'json', $Path)
    if ($info.ExitCode -ne 0) { throw 'Не удалось прочитать параметры записи.' }
    return ConvertFrom-Json $info.Output
}

function Read-Duration($Info) {
    return [double]::Parse($Info.format.duration, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Invoke-Encode([string[]] $EncodeArguments, [int] $StartPercent, [int] $EndPercent) {
    [System.IO.File]::Delete($encoderProgress)
    $script:encodeStart = $StartPercent
    $script:encodeEnd = $EndPercent
    Write-Status $StartPercent 'Готовлю копию рядом с исходником.'
    return Invoke-MediaProcess $FfmpegPath ($ffmpegArguments + $EncodeArguments)
}

function Get-BitrateArguments([int] $VideoKbps) {
    return @('-b:v', "${VideoKbps}k", '-maxrate', "$([int]($VideoKbps * 1.6))k", '-bufsize', "$($VideoKbps * 3)k")
}

function Test-EncodedFile($Result) {
    if (-not $Result -or $Result.ExitCode -ne 0) { return $false }
    $file = [System.IO.FileInfo]::new($temporaryOutput)
    return $file.Exists -and $file.Length -gt 0 -and $file.Length -lt $LimitBytes
}

function Copy-MediaStreams([object[]] $Tracks) {
    if ($Tracks | Where-Object { $_.bit_rate -notmatch '^\d+$' }) { return $null }
    $rate = ($Tracks | Measure-Object -Property bit_rate -Sum).Sum
    if ($rate * $duration / 8 -ge $targetBytes) { return $null }
    $maps = @($Tracks | ForEach-Object { '-map'; "0:$($_.index)" })
    return Invoke-Encode ($maps + @('-c', 'copy', '-movflags', '+faststart', $temporaryOutput)) 1 25
}

function Get-UnusedOutputPath([string] $PreferredPath) {
    $folder = Split-Path -Parent $PreferredPath
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($PreferredPath)
    $extension = [System.IO.Path]::GetExtension($PreferredPath)
    $candidate = $PreferredPath
    for ($suffix = 2; [System.IO.File]::Exists($candidate) -or [System.IO.Directory]::Exists($candidate); $suffix++) {
        $candidate = Join-Path $folder "$stem-$suffix$extension"
    }
    return $candidate
}

function Compress-Audio([int] $TotalKbps) {
    $bitDepth = 0
    if ($audio.codec_name -match '^pcm_s(16|24)(le|be)$') { $bitDepth = [int]$Matches[1] }
    elseif ($audio.codec_name -in @('flac', 'alac') -and $audio.bits_per_raw_sample -match '^(16|24)$') { $bitDepth = [int]$audio.bits_per_raw_sample }
    if ($bitDepth -and $audio.channels -le 8 -and $TotalKbps -ge [double]$audio.sample_rate * $audio.channels * $bitDepth / 2500) {
        $sampleFormat = if ($bitDepth -eq 16) { 's16p' } else { 's32p' }
        $lossless = Invoke-Encode (@('-map', "0:$($audio.index)", '-c:a', 'alac', '-sample_fmt', $sampleFormat,
            '-bits_per_raw_sample', [string]$bitDepth, '-movflags', '+faststart', $temporaryOutput)) 1 45
        if (Test-EncodedFile $lossless) { return $lossless }
    }

    $channels = [Math]::Min(2, $audio.channels)
    $audioKbps = [Math]::Min($(if ($channels -eq 1) { 160 } else { 288 }), $TotalKbps - [Math]::Max(4, [int]($TotalKbps * 0.015)))
    if ($audioKbps -lt 16) { throw 'Для записи такой длительности нужно несколько файлов, чтобы сохранить разборчивый звук.' }
    $aac = @('-map', "0:$($audio.index)", '-c:a', 'aac', '-ac', [string]$channels, '-movflags', '+faststart')
    $result = Invoke-Encode ($aac + @('-b:a', "${audioKbps}k", $temporaryOutput)) 45 96
    $file = [System.IO.FileInfo]::new($temporaryOutput)
    if ($result.ExitCode -eq 0 -and $file.Exists -and $file.Length -ge $LimitBytes) {
        $audioKbps = [int][Math]::Floor($audioKbps * $targetBytes / $file.Length * 0.96)
        $result = Invoke-Encode ($aac + @('-b:a', "${audioKbps}k", $temporaryOutput)) 45 96
    }
    return $result
}

function Compress-Video([int] $TotalKbps) {
    $audioArguments = @('-an')
    $audioKbps = 0
    if ($audio) {
        $audioKbps = [Math]::Min($(if ($audio.channels -eq 1) { 96 } else { 160 }), [Math]::Max(48, [int]($TotalKbps * 0.18)))
        if ($audio.codec_name -eq 'aac' -and $audio.bit_rate -match '^\d+$' -and ([long]$audio.bit_rate -le 192000) -and ([long]$audio.bit_rate -le $TotalKbps * 180)) {
            $audioKbps = [int][Math]::Ceiling([long]$audio.bit_rate / 1000)
            $audioArguments = @('-map', "0:$($audio.index)", '-c:a', 'copy')
        } else {
            $audioArguments = @('-map', "0:$($audio.index)", '-c:a', 'aac', '-b:a', "${audioKbps}k", '-ac', [string][Math]::Min(2, $audio.channels))
        }
    }
    $videoKbps = $TotalKbps - $audioKbps - [Math]::Max(12, [int]($TotalKbps * 0.008))
    if ($videoKbps -lt 120) { throw 'Запись слишком длинная для одного ролика такого размера. Выберите более короткий фрагмент.' }

    $filters = @('-pix_fmt', 'yuv420p')
    $maxEdge = if ($videoKbps -lt 400) { 640 } elseif ($videoKbps -lt 800) { 960 } elseif ($videoKbps -lt 1800) { 1280 } elseif ($videoKbps -lt 4200) { 1920 } else { 3840 }
    if ([Math]::Max($video.width, $video.height) -gt $maxEdge -or $video.width % 2 -ne 0 -or $video.height % 2 -ne 0) {
        $filters += @('-vf', "scale=w='min(iw,$maxEdge)':h='min(ih,$maxEdge)':force_original_aspect_ratio=decrease:force_divisible_by=2")
    }
    $videoArguments = @('-map', "0:$($video.index)") + $filters
    $mux = $audioArguments + @('-movflags', '+faststart', $temporaryOutput)
    if (-not $CpuOnly) {
        $nvenc = @('-c:v', 'h264_nvenc', '-preset', 'p6', '-tune', 'hq', '-rc', 'vbr', '-multipass', 'fullres', '-spatial-aq', '1', '-temporal-aq', '1')
        $hardware = Invoke-Encode ($videoArguments + $nvenc + (Get-BitrateArguments $videoKbps) + $mux) 1 96
        if (Test-EncodedFile $hardware) { return $hardware }
        $file = [System.IO.FileInfo]::new($temporaryOutput)
        if ($hardware.ExitCode -eq 0 -and $file.Exists -and $file.Length -ge $LimitBytes) {
            $videoKbps = [int][Math]::Floor($videoKbps * $targetBytes / $file.Length * 0.98)
        }
    }

    $software = $videoArguments + @('-c:v', 'libx264', '-preset', 'fast', '-threads', '4', '-passlogfile', (Join-Path $WorkDir 'telegram-pass'))
    $first = Invoke-Encode ($software + (Get-BitrateArguments $videoKbps) + @('-an', '-pass', '1', '-f', 'null', 'NUL')) 1 40
    if ($first.ExitCode -ne 0) { throw 'Не удалось проанализировать видео для сжатия.' }
    return Invoke-Encode ($software + (Get-BitrateArguments $videoKbps) + @('-pass', '2') + $mux) 40 96
}

try {
    try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch { }
    Write-Status 0 'Читаю параметры записи.'
    $source = Get-Item -LiteralPath $SourcePath
    if ($source.Length -lt $LimitBytes) {
        $publishedPath = $source.FullName
        Write-Status 100 'Исходник уже подходит по размеру.' 'small'
        exit 0
    }

    $info = Read-MediaInfo $source.FullName
    $duration = Read-Duration $info
    $video = $info.streams | Where-Object { $_.codec_type -eq 'video' -and -not $_.disposition.attached_pic } | Select-Object -First 1
    $audioTracks = @($info.streams | Where-Object { $_.codec_type -eq 'audio' })
    $audio = $audioTracks | Sort-Object { $_.disposition.default } -Descending | Select-Object -First 1
    if ((-not $video -and -not $audio) -or $duration -le 0 -or [double]::IsNaN($duration) -or [double]::IsInfinity($duration)) {
        throw 'В файле нет аудио или видео с известной длительностью.'
    }

    $targetBytes = [long]($LimitBytes * 0.985)
    $totalKbps = [int][Math]::Floor($targetBytes * 8 / ($duration * 1000))
    $extension = if ($video) { '.mp4' } else { '.m4a' }
    $preferredOutput = [System.IO.Path]::ChangeExtension($OutputPath, $extension)
    $temporaryDir = Join-Path (Split-Path -Parent $OutputPath) ('.typemate-telegram-' + [guid]::NewGuid().ToString('N'))
    $created = [System.IO.Directory]::CreateDirectory($temporaryDir)
    try { $created.Attributes = $created.Attributes -bor [System.IO.FileAttributes]::Hidden } catch { }
    $temporaryOutput = Join-Path $temporaryDir ("media" + $extension)

    $ffmpegArguments = @('-hide_banner', '-nostdin', '-y', '-v', 'error', '-nostats', '-progress', $encoderProgress,
        '-threads', '3', '-filter_threads', '2', '-i', $source.FullName, '-map_metadata', '-1', '-map_chapters', '-1')
    $copy = $null
    $canCopyVideo = -not $video -or $video.codec_name -in @('h264', 'hevc', 'av1', 'mpeg4')
    $canCopyAudio = -not $audio -or $audio.codec_name -in @('aac', 'alac')
    if ($canCopyVideo -and $canCopyAudio) {
        if ($audioTracks.Count -gt 1 -and -not ($audioTracks | Where-Object { $_.codec_name -notin @('aac', 'alac') })) {
            $copy = Copy-MediaStreams @(@($video) + $audioTracks | Where-Object { $_ })
        }
        if (-not (Test-EncodedFile $copy)) {
            $copy = Copy-MediaStreams @(@($video, $audio) | Where-Object { $_ })
        }
    }
    $encode = if (Test-EncodedFile $copy) { $copy } elseif ($video) { Compress-Video $totalKbps } else { Compress-Audio $totalKbps }

    if (-not (Test-EncodedFile $encode)) { throw 'Не удалось подготовить полную копию в пределах ограничения Telegram.' }
    $encodeStart = 0
    $encodeEnd = 0
    Write-Status 97 'Проверяю размер и длительность копии.'
    $outputInfo = Read-MediaInfo $temporaryOutput
    if ((Read-Duration $outputInfo) -lt ($duration - 1.5) -or ($video -and -not ($outputInfo.streams | Where-Object codec_type -eq 'video'))) {
        throw 'Копия записи неполная.'
    }
    if ($audio -and -not ($outputInfo.streams | Where-Object codec_type -eq 'audio')) { throw 'В копии отсутствует звук.' }
    Test-Cancellation
    $output = Get-UnusedOutputPath $preferredOutput
    [System.IO.File]::Move($temporaryOutput, $output)
    $publishedPath = $output
    Write-Status 100 'Копия готова.' 'complete'
} catch [System.OperationCanceledException] {
    Write-Status 0 $_.Exception.Message 'cancelled'
    exit 2
} catch {
    [System.IO.File]::AppendAllText($logPath, $_.Exception.Message + "`n", $utf8)
    Write-Status 0 ($_.Exception.Message -replace '[\r\n]+', ' ') 'failed'
    exit 1
} finally {
    if ($temporaryOutput -and [System.IO.File]::Exists($temporaryOutput)) {
        try { [System.IO.File]::Delete($temporaryOutput) } catch { }
    }
    if ($temporaryDir) { try { [System.IO.Directory]::Delete($temporaryDir) } catch { } }
    foreach ($file in Get-ChildItem -LiteralPath $WorkDir -Filter 'telegram-pass-*' -File -ErrorAction SilentlyContinue) {
        try { [System.IO.File]::Delete($file.FullName) } catch { }
    }
    try { [System.IO.File]::Delete($encoderProgress) } catch { }
}
