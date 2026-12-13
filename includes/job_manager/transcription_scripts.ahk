    ; Machine-local opt-in. Never discover executables next to imported client media.
    static LocalEnsembleConfig(resumePartial := false) {
        if resumePartial || this.TranscriptionLanguage() != "ru"
            return ""
        path := AppPaths.LocalAppDataDir() "\TypeMate\Recognition\ensemble.ini"
        if IniRead(path, "Ensemble", "Enabled", "0") != "1"
            return ""
        python := IniRead(path, "Ensemble", "Python", "")
        worker := IniRead(path, "Ensemble", "Worker", "")
        for file in [python, worker] {
            if !RegExMatch(file, "i)^[a-z]:\\") || !FileExist(file) || DirExist(file)
                throw Error("Проверьте пути локального ансамбля в " path)
        }
        return {python: python, worker: worker}
    }

    static EnsureSonaTranscriptionScript(job, ready, durationSeconds, resumePartial := false, prepareOnly := false,
        skipPreparation := false, ensemble := "") {
        scriptPath := prepareOnly ? this.MediaPrepareScriptPath(job) : this.SonaScriptPath(job)
        chunkDir := job.dir "\chunks"
        DirCreate(chunkDir)

        script := "
(
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = [System.Text.UTF8Encoding]::new($false)
$ffmpeg = '__FFMPEG_PATH__'
$sona = '__SONA_PATH__'
$ensemblePython = '__ENSEMBLE_PYTHON__'
$ensembleWorker = '__ENSEMBLE_WORKER__'
$model = '__MODEL_PATH__'
$media = '__MEDIA_PATH__'
$preparedPlaybackPath = '__PREPARED_PLAYBACK_PATH__'
$enhancedAudioPath = '__ENHANCED_AUDIO_PATH__'
$enhancedPlaybackPath = '__ENHANCED_PLAYBACK_PATH__'
$preparedPlaybackMarkerPath = $preparedPlaybackPath + '.playback-v2.done'
$enhancedPlaybackMarkerPath = $enhancedPlaybackPath + '.playback-v2.done'
$transcriptionMedia = $media
$jobDir = '__JOB_DIR__'
$chunkDir = '__CHUNK_DIR__'
$rawPath = '__RAW_PATH__'
$logPath = '__LOG_PATH__'
$donePath = '__DONE_PATH__'
$progressPath = '__PROGRESS_PATH__'
$language = '__LANGUAGE__'
$memoryPrompt = '__MEMORY_PROMPT__'
$durationSeconds = [double]'__DURATION_SECONDS__'
$chunkSeconds = [double]'__CHUNK_SECONDS__'
$transcriptionProgressCap = 99
$gpuDevice = '__GPU_DEVICE__'
$resumePartial = __RESUME_PARTIAL__
$prepareOnly = __PREPARE_ONLY__
$skipPreparation = __SKIP_PREPARATION__
$pipelineEnhanceAudioEnabled = __PIPELINE_ENHANCE_AUDIO__
$mediaIsVideo = __MEDIA_IS_VIDEO__
$mediaNeedsPlaybackConversion = __MEDIA_NEEDS_PLAYBACK_CONVERSION__
$deepFilterPath = '__DEEP_FILTER_PATH__'
$enhancePlanPath = '__ENHANCE_PLAN_PATH__'
$mediaPrepareDonePath = '__MEDIA_PREPARE_DONE_PATH__'
$script:TranscriptionProgressFloor = 0
$script:SonaGpuDeviceCandidates = $null

function Write-Log([string]$Message) {
    $line = '[' + (Get-Date).ToString('s') + '] ' + $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
}

function Write-ProgressState([int]$Percent, [string]$Message, [string]$Phase = 'transcription') {
    if ($Percent -gt 100) { $Percent = 100 }
    if ($Percent -lt -1) { $Percent = -1 }
    if ($Phase -eq 'transcription' -and $Percent -ge 0) {
        if ($Percent -lt $script:TranscriptionProgressFloor) {
            $Percent = $script:TranscriptionProgressFloor
        } elseif ($Percent -gt $script:TranscriptionProgressFloor) {
            $script:TranscriptionProgressFloor = $Percent
        }
    }
    $payload = @{
        status = 'transcribing'
        phase = $Phase
        percent = $Percent
        message = $Message
        updatedAt = (Get-Date).ToString('s')
    } | ConvertTo-Json -Compress
    [void](Write-TextFileAtomicBestEffort $progressPath $payload)
}

function Write-FailureState([string]$Message) {
    $payload = @{
        status = 'failed'
        phase = 'transcription'
        percent = 100
        message = $Message
        updatedAt = (Get-Date).ToString('s')
    } | ConvertTo-Json -Compress
    [void](Write-TextFileAtomicBestEffort $progressPath $payload)
}

function Write-TextFileAtomicBestEffort([string]$Path, [string]$Value) {
    $directory = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }

    for ($attempt = 1; $attempt -le 12; $attempt += 1) {
        $tempPath = $Path + '.tmp.' + $PID + '.' + ([guid]::NewGuid().ToString('N'))
        try {
            [System.IO.File]::WriteAllText($tempPath, $Value, $utf8)
            Move-Item -LiteralPath $tempPath -Destination $Path -Force
            return $true
        } catch {
            Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds ([Math]::Min(750, 35 * $attempt))
        }
    }

    try {
        Write-Log ('Non-critical progress write skipped: ' + $Path)
    } catch {
    }
    return $false
}

function Quote-Argument([string]$Value) {
    $quote = [char]34
    if ($null -eq $Value) {
        return $quote + $quote
    }
    if ($Value -notmatch ('[\s' + $quote + ']')) {
        return $Value
    }
    return $quote + ($Value -replace $quote, ('\' + $quote)) + $quote
}

function Join-Arguments([string[]]$Arguments) {
    return (($Arguments | ForEach-Object { Quote-Argument $_ }) -join ' ')
}

function Set-WorkerBelowNormalPriority($Process) {
    if ($null -eq $Process) {
        return
    }
    try {
        $Process.PriorityClass = 'BelowNormal'
    } catch {
        # Best-effort QoS so typing stays responsive while pipeline tools run.
    }
}

function Invoke-Tool([string]$FilePath, [string[]]$Arguments, [string]$StdOutPath, [string]$StdErrPath) {
    Remove-Item -LiteralPath $StdOutPath, $StdErrPath -Force -ErrorAction SilentlyContinue
    $process = Start-Process -FilePath $FilePath -ArgumentList (Join-Arguments $Arguments) -WorkingDirectory $jobDir -WindowStyle Hidden -RedirectStandardOutput $StdOutPath -RedirectStandardError $StdErrPath -PassThru
    Set-WorkerBelowNormalPriority $process
    $process.WaitForExit()
    try { $process.Refresh() } catch {}
    if ($null -eq $process.ExitCode) {
        Write-Log 'tool process finished without a reported exit code; output readiness will be used.'
        return 0
    }
    return $process.ExitCode
}

function Read-FfmpegProgressPercent([string]$ProgressFile, [double]$Duration) {
    if ([string]::IsNullOrWhiteSpace($ProgressFile) -or $Duration -le 0 -or -not (Test-Path -LiteralPath $ProgressFile)) {
        return -1
    }

    try {
        $text = Get-Content -LiteralPath $ProgressFile -Encoding UTF8 -Raw
    } catch {
        return -1
    }

    $seconds = [double]-1
    foreach ($line in ($text -split '\r?\n')) {
        $value = $line.Trim()
        if ($value -match '^out_time=(\d{2}):(\d{2}):(\d{2}(?:\.\d+)?)') {
            $seconds = ([double]$Matches[1] * 3600) + ([double]$Matches[2] * 60) + [double]$Matches[3]
            continue
        }
        if ($value -match '^out_time_us=(\d+)') {
            $seconds = [double]$Matches[1] / 1000000
            continue
        }
        if ($value -match '^out_time_ms=(\d+)') {
            $seconds = [double]$Matches[1] / 1000000
        }
    }

    if ($seconds -lt 0) {
        return -1
    }

    return [Math]::Max(1, [Math]::Min(99, [int][Math]::Floor(($seconds * 100) / $Duration)))
}

function Get-EstimatedWorkSeconds([double]$Duration, [double]$Multiplier, [double]$MinimumSeconds) {
    if ($Duration -le 0) {
        return [Math]::Max($MinimumSeconds, 60)
    }
    return [Math]::Max($MinimumSeconds, $Duration * $Multiplier)
}

function Get-SmoothProgressEstimate([double]$Duration, [double]$Multiplier, [double]$MinimumSeconds, [double]$MaximumSeconds = 240) {
    $estimate = Get-EstimatedWorkSeconds $Duration $Multiplier $MinimumSeconds
    if ($MaximumSeconds -gt 0) {
        return [Math]::Min($estimate, $MaximumSeconds)
    }
    return $estimate
}

function Get-SmoothProgressRunCap([int]$RangeStart, [int]$RangeEnd) {
    if ($RangeEnd -le $RangeStart) {
        return [Math]::Max($RangeStart, $RangeEnd)
    }
    return [Math]::Max($RangeStart, $RangeEnd - 1)
}

function Test-WavProgressPath([string]$Path) {
    return (-not [string]::IsNullOrWhiteSpace($Path)) -and $Path -match '\.wav$' -and (Test-Path -LiteralPath $Path)
}

function Get-TimeBasedProgressPercent([double]$Elapsed, [double]$EstimatedSeconds, [int]$RangeStart, [int]$RangeEnd) {
    $cap = Get-SmoothProgressRunCap $RangeStart $RangeEnd
    $span = $cap - $RangeStart
    if ($span -le 0) {
        return $RangeStart
    }
    if ($EstimatedSeconds -le 0) {
        $EstimatedSeconds = [Math]::Max(30, $span * 4)
    }

    $tau = [Math]::Max(8.0, $EstimatedSeconds * 0.75)
    $ratio = 1.0 - [Math]::Exp(-$Elapsed / $tau)
    $percent = [int][Math]::Floor($RangeStart + ($ratio * $span))

    if ($Elapsed -ge 0.35 -and $percent -le $RangeStart) {
        $percent = [Math]::Min($cap, $RangeStart + 1)
    }

    return [Math]::Max($RangeStart, [Math]::Min($cap, $percent))
}

function Map-ProgressRange([int]$LocalPercent, [int]$RangeStart, [int]$RangeEnd) {
    if ($RangeEnd -le $RangeStart) {
        return [Math]::Max(0, [Math]::Min(100, $LocalPercent))
    }
    if ($LocalPercent -lt 0) {
        return $RangeStart
    }
    if ($LocalPercent -ge 100) {
        return [Math]::Min(100, $RangeEnd)
    }
    return [Math]::Max($RangeStart, [Math]::Min($RangeEnd, $RangeStart + [int][Math]::Floor(($LocalPercent * ($RangeEnd - $RangeStart)) / 100)))
}

function Write-ScopedProgress([int]$LocalPercent, [string]$Message, [string]$Phase, [int]$RangeStart, [int]$RangeEnd) {
    Write-ProgressState (Map-ProgressRange $LocalPercent $RangeStart $RangeEnd) $Message $Phase
}

function Get-WavProgressPercent([string]$WavPath, [double]$DurationSeconds, [int]$RangeStart, [int]$RangeEnd) {
    if ([string]::IsNullOrWhiteSpace($WavPath) -or -not (Test-Path -LiteralPath $WavPath) -or $DurationSeconds -le 0) {
        return -1
    }

    $bytes = [Math]::Max(0, (Get-Item -LiteralPath $WavPath).Length - 44)
    $audioSeconds = $bytes / 96000.0
    $ratio = [Math]::Min(1.0, $audioSeconds / $DurationSeconds)
    return [int][Math]::Floor($RangeStart + ($ratio * ($RangeEnd - $RangeStart)))
}

function Invoke-ToolWithSmoothProgress(
    [string]$FilePath,
    [string[]]$Arguments,
    [string]$StdOutPath,
    [string]$StdErrPath,
    [string]$Phase,
    [string]$Message,
    [int]$RangeStart,
    [int]$RangeEnd,
    [double]$EstimatedSeconds,
    [string]$OutputPath = '') {

    Remove-Item -LiteralPath $StdOutPath, $StdErrPath -Force -ErrorAction SilentlyContinue
    Write-ProgressState $RangeStart $Message $Phase
    $process = Start-Process -FilePath $FilePath -ArgumentList (Join-Arguments $Arguments) -WorkingDirectory $jobDir -WindowStyle Hidden -RedirectStandardOutput $StdOutPath -RedirectStandardError $StdErrPath -PassThru
    Set-WorkerBelowNormalPriority $process
    $started = Get-Date
    $lastPercent = $RangeStart - 1
    $runCap = Get-SmoothProgressRunCap $RangeStart $RangeEnd

    while (-not $process.HasExited) {
        $elapsed = ((Get-Date) - $started).TotalSeconds
        $timePercent = Get-TimeBasedProgressPercent $elapsed $EstimatedSeconds $RangeStart $RangeEnd

        $measuredPercent = -1
        if (Test-WavProgressPath $OutputPath) {
            $measuredPercent = Get-WavProgressPercent $OutputPath $durationSeconds $RangeStart $runCap
        }

        $percent = $timePercent
        if ($measuredPercent -ge $RangeStart -and $measuredPercent -le $runCap) {
            $percent = [Math]::Max($timePercent, $measuredPercent)
        }

        if ($percent -gt $lastPercent) {
            Write-ProgressState $percent $Message $Phase
            $lastPercent = $percent
        }
        if ($process.WaitForExit(250)) { break }
    }

    $process.WaitForExit()
    try { $process.Refresh() } catch {}
    if ($RangeEnd -gt $lastPercent) {
        Write-ProgressState $RangeEnd $Message $Phase
    }
    if ($null -eq $process.ExitCode) {
        Write-Log 'tool process finished without a reported exit code; output readiness will be used.'
        return 0
    }
    return $process.ExitCode
}

function Invoke-ToolWithFfmpegProgress([string]$FilePath, [string[]]$Arguments, [string]$StdOutPath, [string]$StdErrPath, [string]$ProgressFile, [double]$Duration, [string]$Phase, [string]$Message, [int]$RangeStart = 0, [int]$RangeEnd = 100) {
    Remove-Item -LiteralPath $StdOutPath, $StdErrPath, $ProgressFile -Force -ErrorAction SilentlyContinue
    if ($RangeEnd -le $RangeStart) {
        $RangeStart = 0
        $RangeEnd = 100
    }
    Write-ProgressState $RangeStart $Message $Phase
    $process = Start-Process -FilePath $FilePath -ArgumentList (Join-Arguments $Arguments) -WorkingDirectory $jobDir -WindowStyle Hidden -RedirectStandardOutput $StdOutPath -RedirectStandardError $StdErrPath -PassThru
    Set-WorkerBelowNormalPriority $process
    $started = Get-Date
    $lastPercent = $RangeStart - 1
    $runCap = Get-SmoothProgressRunCap $RangeStart $RangeEnd
    $estimatedSeconds = Get-SmoothProgressEstimate $Duration 1.15 20 180
    while (-not $process.HasExited) {
        $elapsed = ((Get-Date) - $started).TotalSeconds
        $localPercent = Read-FfmpegProgressPercent $ProgressFile $Duration
        $percent = -1
        if ($localPercent -ge 0) {
            $percent = Map-ProgressRange $localPercent $RangeStart $RangeEnd
            if ($percent -gt $runCap) {
                $percent = $runCap
            }
        } else {
            $percent = Get-TimeBasedProgressPercent $elapsed $estimatedSeconds $RangeStart $RangeEnd
        }
        if ($percent -gt $lastPercent) {
            Write-ProgressState $percent $Message $Phase
            $lastPercent = $percent
        }
        if ($process.WaitForExit(250)) { break }
    }
    $process.WaitForExit()
    try { $process.Refresh() } catch {}
    if ($RangeEnd -gt $lastPercent) {
        Write-ProgressState $RangeEnd $Message $Phase
    }
    if ($null -eq $process.ExitCode) {
        Write-Log 'ffmpeg process finished without a reported exit code; output readiness will be used.'
        return 0
    }
    return $process.ExitCode
}

function Add-UniqueDevice([System.Collections.Generic.List[string]]$Items, [object]$Value) {
    if ($null -eq $Value) {
        return
    }
    $text = ([string]$Value).Trim()
    if ($text -eq '') {
        return
    }
    if (-not $Items.Contains($text)) {
        [void]$Items.Add($text)
    }
}

function Get-SonaGpuDeviceCandidates() {
    $items = New-Object System.Collections.Generic.List[string]
    if ($gpuDevice -ne '') {
        Add-UniqueDevice $items $gpuDevice
        return @($items)
    }
    if ($null -ne $script:SonaGpuDeviceCandidates) {
        return $script:SonaGpuDeviceCandidates
    }

    $devicesOut = Join-Path $chunkDir 'sona.devices.out'
    $devicesErr = Join-Path $chunkDir 'sona.devices.err'
    $probeSucceeded = $false
    try {
        Remove-Item -LiteralPath $devicesOut, $devicesErr -Force -ErrorAction SilentlyContinue
        $process = Start-Process -FilePath $sona -ArgumentList 'devices' -WorkingDirectory $jobDir -WindowStyle Hidden -RedirectStandardOutput $devicesOut -RedirectStandardError $devicesErr -PassThru
        Set-WorkerBelowNormalPriority $process
        $process.WaitForExit()
        if (Test-Path -LiteralPath $devicesErr) {
            Append-FileToLog 'sona devices stderr' $devicesErr
        }
        $probeExitCode = $process.ExitCode
        if ($null -ne $probeExitCode -and $probeExitCode -ne 0) {
            Write-Log ('sona devices failed with exit=' + $probeExitCode)
        }
        $devicesText = if (Test-Path -LiteralPath $devicesOut) { Get-Content -LiteralPath $devicesOut -Encoding UTF8 -Raw } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($devicesText)) {
            $devices = $devicesText | ConvertFrom-Json
            foreach ($device in @($devices | Where-Object { $_.type -eq 'gpu' })) {
                Add-UniqueDevice $items $device.index
            }
            foreach ($device in @($devices | Where-Object { $_.type -eq 'igpu' })) {
                Add-UniqueDevice $items $device.index
            }
            foreach ($device in @($devices | Where-Object { $_.type -ne 'gpu' -and $_.type -ne 'igpu' })) {
                Add-UniqueDevice $items $device.index
            }
            # Windows PowerShell can omit ExitCode after redirection; parsed output is still usable.
            $probeSucceeded = ($null -eq $probeExitCode -or $probeExitCode -eq 0)
        }
    } catch {
        Write-Log ('GPU device detection failed: ' + $_.Exception.Message)
    }

    [void]$items.Add('')
    $candidates = $items.ToArray()
    if ($probeSucceeded) {
        $script:SonaGpuDeviceCandidates = $candidates
    }
    Write-Log ('GPU device candidates: ' + (($items | ForEach-Object { if ($_ -eq '') { 'default' } else { $_ } }) -join ', '))
    return $candidates
}

function Append-FileToLog([string]$Title, [string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }
    Add-Content -LiteralPath $logPath -Value ('--- ' + $Title + ' ---') -Encoding UTF8
    Get-Content -LiteralPath $Path -Encoding UTF8 | Add-Content -LiteralPath $logPath -Encoding UTF8
}

function Test-OutputReady([string]$Path) {
    return (Test-Path -LiteralPath $Path) -and (Get-Item -LiteralPath $Path).Length -gt 1024
}

function Test-MediaHasVideo([string]$Path) {
    $probeOut = Join-Path $chunkDir 'enhance.probe.out'
    $probeErr = Join-Path $chunkDir 'enhance.probe.err'
    $exit = Invoke-Tool $ffmpeg @('-hide_banner', '-i', $Path) $probeOut $probeErr
    Append-FileToLog 'enhance probe stderr' $probeErr
    $text = ''
    if (Test-Path -LiteralPath $probeErr) {
        $text += Get-Content -LiteralPath $probeErr -Encoding UTF8 -Raw
    }
    if (Test-Path -LiteralPath $probeOut) {
        $text += [Environment]::NewLine + (Get-Content -LiteralPath $probeOut -Encoding UTF8 -Raw)
    }
    return $text -match '(?i)Stream\s+#\d+:\d+[^\r\n]*\bVideo\s*:'
}

function Prepare-PlaybackBaseMedia() {
    if ($mediaIsVideo -and -not $mediaNeedsPlaybackConversion) {
        Write-Log 'Source is a video file; skipping black-screen preparation.'
        return $media
    }

    if ((-not $mediaNeedsPlaybackConversion) -and (Test-MediaHasVideo $media)) {
        Write-Log 'ffmpeg detected a video stream; skipping black-screen preparation.'
        return $media
    }

    if (Test-OutputReady $preparedPlaybackPath) {
        if ($mediaIsVideo -and $mediaNeedsPlaybackConversion -and -not (Test-Path -LiteralPath $preparedPlaybackMarkerPath)) {
            Write-Log 'Prepared playback video exists but was created before playback optimization; regenerating.'
            Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
        } else {
        Write-Log ('Prepared playback video already exists: ' + $preparedPlaybackPath)
        Write-ProgressState 100 'Видео готово.' 'prepare_video'
        return $preparedPlaybackPath
        }
    }

    if ($mediaIsVideo -and $mediaNeedsPlaybackConversion) {
        Write-ProgressState 0 'Готовлю MP4 для воспроизведения.' 'prepare_video'
        Write-Log 'Preparing optimized MP4 playback file from transport-stream video.'
        Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
        $prepareOut = Join-Path $chunkDir 'prepared-playback.ffmpeg.out'
        $prepareErr = Join-Path $chunkDir 'prepared-playback.ffmpeg.err'
        $prepareProgress = Join-Path $chunkDir 'prepared-playback.progress.txt'
        $prepareArgs = @(
            '-hide_banner', '-y',
            '-progress', $prepareProgress, '-nostats',
            '-i', $media,
            '-map', '0:v:0', '-map', '0:a:0?',
            '-vf', 'yadif=mode=0:parity=auto:deint=interlaced,fps=25',
            '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20',
            '-pix_fmt', 'yuv420p',
            '-x264-params', 'keyint=50:min-keyint=25:scenecut=0',
            '-c:a', 'aac', '-b:a', '160k',
            '-movflags', '+faststart',
            $preparedPlaybackPath)
        $exit = Invoke-ToolWithFfmpegProgress $ffmpeg $prepareArgs $prepareOut $prepareErr $prepareProgress $durationSeconds 'prepare_video' 'Готовлю MP4 для воспроизведения.' 0 100
        Append-FileToLog 'prepared playback ffmpeg stderr' $prepareErr
        if ($exit -eq 0 -and (Test-OutputReady $preparedPlaybackPath)) {
            Set-Content -LiteralPath $preparedPlaybackMarkerPath -Value 'playback-v2' -Encoding UTF8
            Write-ProgressState 100 'MP4 готов.' 'prepare_video'
            Write-Log ('Optimized MP4 playback ready: ' + $preparedPlaybackPath)
            return $preparedPlaybackPath
        }

        Write-Log ('Optimized MP4 playback failed; trying stream-copy remux. exit=' + $exit)
        Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
        $prepareArgs = @(
            '-hide_banner', '-y',
            '-progress', $prepareProgress, '-nostats',
            '-fflags', '+genpts',
            '-i', $media,
            '-map', '0:v:0', '-map', '0:a:0?',
            '-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k',
            '-avoid_negative_ts', 'make_zero',
            '-movflags', '+faststart',
            $preparedPlaybackPath)
        $exit = Invoke-ToolWithFfmpegProgress $ffmpeg $prepareArgs $prepareOut $prepareErr $prepareProgress $durationSeconds 'prepare_video' 'Готовлю MP4 для воспроизведения.' 0 100
        Append-FileToLog 'prepared playback remux ffmpeg stderr' $prepareErr
        if ($exit -eq 0 -and (Test-OutputReady $preparedPlaybackPath)) {
            Set-Content -LiteralPath $preparedPlaybackMarkerPath -Value 'playback-v2' -Encoding UTF8
            Write-ProgressState 100 'MP4 готов.' 'prepare_video'
            Write-Log ('Prepared MP4 playback remux ready: ' + $preparedPlaybackPath)
            return $preparedPlaybackPath
        }

        Write-Log ('Prepared MP4 playback failed; falling back to original media. exit=' + $exit)
        Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $preparedPlaybackMarkerPath -Force -ErrorAction SilentlyContinue
        return $media
    }

    Write-ProgressState 0 'Готовлю видео для воспроизведения.' 'prepare_video'
    Write-Log 'Preparing black-screen VLC video from audio source.'
    Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
    $prepareOut = Join-Path $chunkDir 'prepared-playback.ffmpeg.out'
    $prepareErr = Join-Path $chunkDir 'prepared-playback.ffmpeg.err'
    $prepareProgress = Join-Path $chunkDir 'prepared-playback.progress.txt'
    $prepareArgs = @(
        '-hide_banner', '-y',
        '-progress', $prepareProgress, '-nostats',
        '-f', 'lavfi', '-i', 'color=c=black:s=1280x720:r=25',
        '-i', $media,
        '-shortest', '-map', '0:v:0', '-map', '1:a:0',
        '-c:v', 'libx264', '-preset', 'ultrafast', '-tune', 'stillimage', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart',
        $preparedPlaybackPath)
    $exit = Invoke-ToolWithFfmpegProgress $ffmpeg $prepareArgs $prepareOut $prepareErr $prepareProgress $durationSeconds 'prepare_video' 'Готовлю видео для воспроизведения.' 0 100
    Append-FileToLog 'prepared playback ffmpeg stderr' $prepareErr
    if ($exit -eq 0 -and (Test-OutputReady $preparedPlaybackPath)) {
        Write-ProgressState 100 'Видео готово.' 'prepare_video'
        Write-Log ('Prepared playback video ready: ' + $preparedPlaybackPath)
        return $preparedPlaybackPath
    }

    Write-Log ('Prepared playback video failed; falling back to original media. exit=' + $exit)
    Remove-Item -LiteralPath $preparedPlaybackPath -Force -ErrorAction SilentlyContinue
    return $media
}

function Prepare-EnhancedAudio() {
    if (-not $pipelineEnhanceAudioEnabled) {
        Write-Log 'Pipeline audio enhancement disabled in settings.'
        return ''
    }

    if (Test-OutputReady $enhancedAudioPath) {
        Write-Log ('Enhanced audio already exists: ' + $enhancedAudioPath)
        Write-ProgressState 100 'Звук улучшен.' 'enhance_normalize'
        return $enhancedAudioPath
    }

    $plan = Read-EnhancePlan
    if (-not $plan.enabled) {
        Write-Log ($plan.summary)
        return ''
    }
    if (-not $plan.useDeepFilter -or -not $deepFilterPath -or -not (Test-Path -LiteralPath $deepFilterPath -PathType Leaf)) {
        Write-Log 'DeepFilterNet unavailable; using the original audio for recognition.'
        return ''
    }

    Write-ProgressState 0 'Готовлю дорожку для шумоподавления.' 'enhance_extract'
    Write-Log ('Audio enhance plan: ' + $plan.summary)
    $sourceWav = Join-Path $chunkDir 'enhance-source-48k.wav'
    $dfOutputDir = Join-Path $chunkDir 'deepfilter-out'
    $filteredWav = Join-Path $dfOutputDir ([IO.Path]::GetFileName($sourceWav))
    $pendingAudioPath = Join-Path $chunkDir 'enhance-pending.m4a'
    Remove-Item -LiteralPath $sourceWav, $filteredWav, $pendingAudioPath -Force -ErrorAction SilentlyContinue

    try {
        $extractOut = Join-Path $chunkDir 'enhance.extract.out'
        $extractErr = Join-Path $chunkDir 'enhance.extract.err'
        $extractArgs = @(
            '-hide_banner', '-y',
            '-i', $media,
            '-vn', '-map', '0:a:0',
            # DeepFilterNet 0.5.6 trims 1440 samples at 48 kHz when -D is enabled.
            '-af', 'aresample=48000:first_pts=0,apad=pad_len=1440', '-ar', '48000', '-c:a', 'pcm_s16le',
            $sourceWav)
        $extractExit = Invoke-ToolWithSmoothProgress $ffmpeg $extractArgs $extractOut $extractErr 'enhance_extract' 'Готовлю дорожку для шумоподавления.' 0 100 (Get-SmoothProgressEstimate $durationSeconds 0.35 12 120) $sourceWav
        Append-FileToLog 'enhance extract ffmpeg stderr' $extractErr
        if ($extractExit -ne 0 -or -not (Test-OutputReady $sourceWav)) {
            Write-Log ('Could not extract audio for DeepFilterNet; using the original audio. exit=' + $extractExit)
            return ''
        }
        Write-ProgressState 100 'Дорожка подготовлена.' 'enhance_extract'

        New-Item -ItemType Directory -Force -Path $dfOutputDir | Out-Null
        $dfOut = Join-Path $chunkDir 'deepfilter.out'
        $dfErr = Join-Path $chunkDir 'deepfilter.err'
        $attenuation = Format-Invariant $plan.attenLimDb
        $dfArgs = @('-D', '-a', $attenuation, '-o', $dfOutputDir, $sourceWav)
        Write-Log ('DeepFilterNet attenLimDb=' + $attenuation)
        $dfExit = Invoke-ToolWithSmoothProgress $deepFilterPath $dfArgs $dfOut $dfErr 'enhance_deepfilter' 'Приглушаю фоновый шум.' 0 100 (Get-SmoothProgressEstimate $durationSeconds 0.45 45 600) ''
        Append-FileToLog 'deep-filter stderr' $dfErr
        if ($dfExit -ne 0 -or -not (Test-OutputReady $filteredWav)) {
            Write-Log ('DeepFilterNet failed; using the original audio for recognition. exit=' + $dfExit)
            return ''
        }
        Write-ProgressState 100 'Шумоподавление завершено.' 'enhance_deepfilter'

        $enhanceOut = Join-Path $chunkDir 'enhance.ffmpeg.out'
        $enhanceErr = Join-Path $chunkDir 'enhance.ffmpeg.err'
        $enhanceProgress = Join-Path $chunkDir 'enhance.progress.txt'
        $enhanceArgs = @(
            '-hide_banner', '-y',
            '-progress', $enhanceProgress, '-nostats',
            '-i', $filteredWav,
            '-vn', '-map', '0:a:0')
        if (-not [string]::IsNullOrWhiteSpace($plan.ffmpegFilter)) {
            $enhanceArgs += @('-filter:a', $plan.ffmpegFilter)
        }
        $enhanceArgs += @('-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart', $pendingAudioPath)
        $exit = Invoke-ToolWithFfmpegProgress $ffmpeg $enhanceArgs $enhanceOut $enhanceErr $enhanceProgress $durationSeconds 'enhance_normalize' 'Сохраняю дорожку для расшифровки.' 0 100
        Append-FileToLog 'enhance ffmpeg stderr' $enhanceErr
        if ($exit -ne 0 -or -not (Test-OutputReady $pendingAudioPath)) {
            Write-Log ('Enhanced audio failed; using original media. exit=' + $exit)
            return ''
        }

        Move-Item -LiteralPath $pendingAudioPath -Destination $enhancedAudioPath -Force
        Write-ProgressState 100 'Дорожка для расшифровки готова.' 'enhance_normalize'
        Write-Log ('Enhanced audio ready: ' + $enhancedAudioPath)
        return $enhancedAudioPath
    } finally {
        Remove-Item -LiteralPath $sourceWav, $filteredWav, $pendingAudioPath -Force -ErrorAction SilentlyContinue
    }
}

function Read-EnhancePlan {
    $default = @{
        enabled = $false
        useDeepFilter = $false
        attenLimDb = 12
        ffmpegFilter = ''
        summary = 'Оставляю оригинал — обработка не нужна для распознавания речи.'
    }
    if ([string]::IsNullOrWhiteSpace($enhancePlanPath) -or -not (Test-Path -LiteralPath $enhancePlanPath)) {
        return $default
    }

    try {
        $json = Get-Content -LiteralPath $enhancePlanPath -Raw -Encoding UTF8 | ConvertFrom-Json
        return @{
            enabled = [bool]$json.enabled
            useDeepFilter = [bool]$json.useDeepFilter
            attenLimDb = [double]$json.attenLimDb
            ffmpegFilter = [string]$json.ffmpegFilter
            summary = [string]$json.summary
        }
    } catch {
        return $default
    }
}

function Prepare-EnhancedPlayback([string]$AudioPath, [string]$PlaybackMedia) {
    if ([string]::IsNullOrWhiteSpace($AudioPath) -or -not (Test-OutputReady $AudioPath)) {
        return ''
    }

    if (Test-OutputReady $enhancedPlaybackPath) {
        if ($mediaNeedsPlaybackConversion -and -not (Test-Path -LiteralPath $enhancedPlaybackMarkerPath)) {
            Write-Log 'Enhanced playback video exists but was created before playback optimization; regenerating.'
            Remove-Item -LiteralPath $enhancedPlaybackPath -Force -ErrorAction SilentlyContinue
        } else {
        Write-Log ('Enhanced playback already exists: ' + $enhancedPlaybackPath)
        Write-ProgressState 100 'Видео обновлено.' 'enhance_playback'
        return $enhancedPlaybackPath
        }
    }

    if ([string]::IsNullOrWhiteSpace($PlaybackMedia) -or -not (Test-OutputReady $PlaybackMedia) -or (-not $mediaIsVideo -and -not (Test-MediaHasVideo $PlaybackMedia))) {
        return $AudioPath
    }

    Write-ProgressState 0 'Подключаю чистый звук к видео.' 'enhance_playback'
    Write-Log 'Preparing enhanced VLC playback file.'
    Remove-Item -LiteralPath $enhancedPlaybackPath -Force -ErrorAction SilentlyContinue
    $playbackOut = Join-Path $chunkDir 'enhanced-playback.ffmpeg.out'
    $playbackErr = Join-Path $chunkDir 'enhanced-playback.ffmpeg.err'
    $playbackProgress = Join-Path $chunkDir 'enhanced-playback.progress.txt'
    $playbackArgs = @(
        '-hide_banner', '-y',
        '-progress', $playbackProgress, '-nostats',
        '-i', $PlaybackMedia,
        '-i', $AudioPath,
        '-map', '0:v:0', '-map', '1:a:0',
        '-c:v', 'copy', '-c:a', 'copy',
        '-shortest', '-movflags', '+faststart',
        $enhancedPlaybackPath)
    $exit = Invoke-ToolWithFfmpegProgress $ffmpeg $playbackArgs $playbackOut $playbackErr $playbackProgress $durationSeconds 'enhance_playback' 'Подключаю чистый звук к видео.' 0 100
    Append-FileToLog 'enhanced playback ffmpeg stderr' $playbackErr
    if ($exit -eq 0 -and (Test-OutputReady $enhancedPlaybackPath)) {
        if ($mediaNeedsPlaybackConversion) {
            Set-Content -LiteralPath $enhancedPlaybackMarkerPath -Value 'playback-v2' -Encoding UTF8
        }
        Write-ProgressState 100 'Видео обновлено.' 'enhance_playback'
        Write-Log ('Enhanced playback ready: ' + $enhancedPlaybackPath)
        return $enhancedPlaybackPath
    }

    Write-Log ('Enhanced playback copy failed; transcription can still use clean audio. exit=' + $exit)
    Remove-Item -LiteralPath $enhancedPlaybackPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $enhancedPlaybackMarkerPath -Force -ErrorAction SilentlyContinue
    return $AudioPath
}

function Prepare-EnhancedMedia() {
    $playbackMedia = if ($mediaIsVideo -and -not $mediaNeedsPlaybackConversion) { $media } else { Prepare-PlaybackBaseMedia }
    if (-not $pipelineEnhanceAudioEnabled) {
        Write-Log 'Pipeline audio enhancement disabled in settings.'
        return $media
    }
    $audioPath = Prepare-EnhancedAudio
    if (-not [string]::IsNullOrWhiteSpace($audioPath)) {
        [void](Prepare-EnhancedPlayback $audioPath $playbackMedia)
        return $audioPath
    }
    return $media
}

function Select-TranscriptionMedia() {
    if (Test-OutputReady $enhancedAudioPath) {
        return $enhancedAudioPath
    }
    return $media
}

function Format-Invariant([double]$Value) {
    return [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.###}', $Value)
}

function Parse-SonaTime([string]$Value) {
    $parts = $Value -split '[:.]'
    if ($parts.Length -ne 4) {
        return 0
    }
    return ([double]$parts[0] * 3600) + ([double]$parts[1] * 60) + [double]$parts[2] + ([double]$parts[3] / 1000)
}

function Format-SonaTime([double]$Seconds) {
    if ($Seconds -lt 0) {
        $Seconds = 0
    }
    $hours = [Math]::Floor($Seconds / 3600)
    $remaining = $Seconds - ($hours * 3600)
    $minutes = [Math]::Floor($remaining / 60)
    $remaining = $remaining - ($minutes * 60)
    $wholeSeconds = [Math]::Floor($remaining)
    $milliseconds = [Math]::Round(($remaining - $wholeSeconds) * 1000)
    if ($milliseconds -ge 1000) {
        $milliseconds = 0
        $wholeSeconds += 1
    }
    if ($wholeSeconds -ge 60) {
        $wholeSeconds = 0
        $minutes += 1
    }
    if ($minutes -ge 60) {
        $minutes = 0
        $hours += 1
    }
    return ('{0:00}:{1:00}:{2:00}.{3:000}' -f $hours, $minutes, $wholeSeconds, $milliseconds)
}

function Get-RawLastEndSecond([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return 0
    }

    $last = [double]0
    foreach ($line in Get-Content -LiteralPath $Path -Encoding UTF8) {
        if ($line -match '^\[\d\d:\d\d:\d\d\.\d{3} --> (\d\d:\d\d:\d\d\.\d{3})\]') {
            $last = Parse-SonaTime $Matches[1]
        }
    }
    return $last
}

function Save-SonaCheckpoint([double]$Offset) {
    $raw = [IO.File]::Open($rawPath, 'Open', 'ReadWrite', 'Read')
    try {
        $raw.Flush($true)
        $value = (Format-Invariant $Offset) + '|' + $raw.Length
    } finally {
        $raw.Dispose()
    }

    $path = $rawPath + '.checkpoint'
    $tempPath = $path + '.tmp'
    try {
        $temp = [IO.File]::Open($tempPath, 'Create', 'Write', 'None')
        try {
            $bytes = $utf8.GetBytes($value)
            $temp.Write($bytes, 0, $bytes.Length)
            $temp.Flush($true)
        } finally {
            $temp.Dispose()
        }
        if ([IO.File]::Exists($path)) {
            [IO.File]::Replace($tempPath, $path, [NullString]::Value)
        } else {
            [IO.File]::Move($tempPath, $path)
        }
    } finally {
        [IO.File]::Delete($tempPath)
    }
}

function Restore-SonaCheckpoint {
    $path = $rawPath + '.checkpoint'
    if (-not [IO.File]::Exists($path)) {
        return Get-RawLastEndSecond $rawPath
    }

    $value = [IO.File]::ReadAllText($path, $utf8)
    if ($value -notmatch '^([0-9]{1,9}(?:\.[0-9]{1,6})?)\|([0-9]{1,15})\z' -or -not [IO.File]::Exists($rawPath)) {
        return 0
    }

    $offset = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture)
    $length = [long]$Matches[2]
    $raw = [IO.File]::Open($rawPath, 'Open', 'ReadWrite', 'Read')
    try {
        if ($raw.Length -lt $length) {
            return 0
        }
        if ($raw.Length -gt $length) {
            $raw.SetLength($length)
            $raw.Flush($true)
        }
        return $offset
    } finally {
        $raw.Dispose()
    }
}

function Clean-SonaText([string]$Text) {
    $Text = $Text -replace '\[_BEG_\]', ''
    $Text = $Text -replace '\[_TT_[^\]]*\]', ''
    $Text = $Text -replace '\[_BEG_?', ''
    $Text = $Text -replace '\[_TT_[^\]\r\n]*', ''
    $Text = $Text -replace '\[_T(?![A-Za-z0-9_])', ''
    $Text = $Text -replace '\s+', ' '
    return $Text.Trim()
}

function Should-SkipText([string]$Text) {
    $clean = Clean-SonaText $Text
    $normalized = $clean.ToLowerInvariant() -replace '[\W_]+', ''
    $continued = -join ([int[]](0x043F,0x0440,0x043E,0x0434,0x043E,0x043B,0x0436,0x0435,0x043D,0x0438,0x0435,0x0441,0x043B,0x0435,0x0434,0x0443,0x0435,0x0442) | ForEach-Object { [char]$_ })
    return $normalized -eq $continued
}

function Read-SonaCues([string]$ChunkOutPath) {
    if (-not (Test-Path -LiteralPath $ChunkOutPath)) {
        return
    }

    foreach ($line in Get-Content -LiteralPath $ChunkOutPath -Encoding UTF8) {
        if ($line -match '^\[(\d\d:\d\d:\d\d\.\d{3}) --> (\d\d:\d\d:\d\d\.\d{3})\]\s*(.*)$') {
            @{
                start = Parse-SonaTime $Matches[1]
                end = Parse-SonaTime $Matches[2]
                text = $Matches[3]
            }
        }
    }
}

function Convert-ChunkOutput([string]$ChunkOutPath, [double]$OffsetSeconds, [string]$AudioPath = '', [double]$AudioSeconds = 0) {
    $cues = @(Read-SonaCues $ChunkOutPath)
    if ($AudioPath -ne '' -and $AudioSeconds -gt 0) {
        $cues = @(Repair-SonaShortReplyLoops $cues $AudioPath $AudioSeconds)
    }
    $converted = New-Object System.Collections.Generic.List[string]
    $skipped = 0
    foreach ($cue in $cues) {
        if (Should-SkipText $cue.text) {
            $skipped += 1
            continue
        }

        $start = Format-SonaTime ($cue.start + $OffsetSeconds)
        $end = Format-SonaTime ($cue.end + $OffsetSeconds)
        [void]$converted.Add(('[' + $start + ' --> ' + $end + '] ' + $cue.text))
    }

    if ($converted.Count -gt 0) {
        [System.IO.File]::AppendAllText($rawPath, (($converted -join [Environment]::NewLine) + [Environment]::NewLine), $utf8)
    }

    return @{ converted = $converted.Count; skipped = $skipped }
}

function Normalize-TranscriptKey([string]$Text) {
    $clean = Clean-SonaText $Text
    $clean = $clean.ToLowerInvariant().Replace([string][char]0x0451, [string][char]0x0435)
    return ($clean -replace '[^0-9A-Za-zА-Яа-я]+', '')
}

function Test-KnownBoilerplateText([string]$Text) {
    $key = Normalize-TranscriptKey $Text
    if ($key -eq '') {
        return $false
    }
    return $key -eq 'продолжениеследует' -or
        $key.Contains('субтитрысделал') -or
        $key.Contains('субтитрысделала') -or
        $key.Contains('субтитрысоздал') -or
        $key.Contains('субтитрысоздала') -or
        $key.Contains('авторсубтитров') -or
        $key.Contains('subtitleby') -or
        $key.Contains('subtitlesby') -or
        $key.Contains('dimatorzok')
}

function Get-ChunkOutputQuality([string]$ChunkOutPath) {
    $usable = 0
    $boilerplate = 0
    $keyCounts = @{}
    $dominant = 0
    $maxRun = 0
    $currentKey = ''
    $currentRun = 0

    if (-not (Test-Path -LiteralPath $ChunkOutPath)) {
        return @{ suspicious = $true; reason = 'missing output'; usable = 0; dominant = 0; maxRun = 0; boilerplate = 0 }
    }

    foreach ($line in Get-Content -LiteralPath $ChunkOutPath -Encoding UTF8) {
        if ($line -notmatch '^\[(\d\d:\d\d:\d\d\.\d{3}) --> (\d\d:\d\d:\d\d\.\d{3})\]\s*(.*)$') {
            continue
        }

        $text = Clean-SonaText $Matches[3]
        if ([string]::IsNullOrWhiteSpace($text)) {
            continue
        }

        $usable += 1
        if (Test-KnownBoilerplateText $text) {
            $boilerplate += 1
        }

        $key = Normalize-TranscriptKey $text
        if ($key.Length -lt 12) {
            $currentKey = ''
            $currentRun = 0
            continue
        }

        if ($keyCounts.ContainsKey($key)) {
            $keyCounts[$key] += 1
        } else {
            $keyCounts[$key] = 1
        }
        if ($keyCounts[$key] -gt $dominant) {
            $dominant = $keyCounts[$key]
        }

        if ($key -eq $currentKey) {
            $currentRun += 1
        } else {
            $currentKey = $key
            $currentRun = 1
        }
        if ($currentRun -gt $maxRun) {
            $maxRun = $currentRun
        }
    }

    $suspicious = $false
    $reason = ''
    if ($boilerplate -ge 3 -or ($usable -ge 3 -and $boilerplate / [Math]::Max(1, $usable) -ge 0.35)) {
        $suspicious = $true
        $reason = 'subtitle boilerplate'
    } elseif ($usable -ge 4 -and $dominant -ge 4 -and $dominant / [Math]::Max(1, $usable) -ge 0.65) {
        $suspicious = $true
        $reason = 'dominant repeated phrase'
    } elseif ($usable -ge 5 -and $maxRun -ge 4) {
        $suspicious = $true
        $reason = 'consecutive repeated phrase'
    }

    return @{
        suspicious = $suspicious
        reason = $reason
        usable = $usable
        dominant = $dominant
        maxRun = $maxRun
        boilerplate = $boilerplate
    }
}

function Invoke-SonaAudio([string]$AudioPath, [string]$OutPath, [string]$ErrPath, [string]$Label, [bool]$UseMemoryPrompt, [int]$ProgressStart = -1, [int]$ProgressEnd = -1, [double]$EstimatedSeconds = 0, [string]$ProgressMessage = '') {
    $useProgress = ($ProgressStart -ge 0 -and $ProgressEnd -gt $ProgressStart -and -not [string]::IsNullOrWhiteSpace($ProgressMessage))
    $lastExitCode = 0
    foreach ($candidateGpuDevice in Get-SonaGpuDeviceCandidates) {
        $sonaArgs = @('transcribe', $model, $AudioPath)
        if ($language -ne '') {
            $sonaArgs += @('--language', $language)
        } else {
            $sonaArgs += '--detect-language'
        }
        if ($UseMemoryPrompt -and $memoryPrompt -ne '') {
            $sonaArgs += @('--prompt', $memoryPrompt)
        }
        if ($candidateGpuDevice -ne '') {
            $sonaArgs += @('--gpu-device', $candidateGpuDevice)
        }
        $sonaArgs += @('--max-text-ctx', '0', '--verbose')

        $gpuLabel = if ($candidateGpuDevice -ne '') { $candidateGpuDevice } else { 'default' }
        $promptLabel = if ($UseMemoryPrompt -and $memoryPrompt -ne '') { 'with-prompt' } else { 'no-prompt' }
        $coopMatPreference = [Environment]::GetEnvironmentVariable('GGML_VK_DISABLE_COOPMAT')
        foreach ($compatibility in @($false, $true)) {
            # Some Vulkan drivers abort in cooperative matrix kernels (0xC0000409).
            if ($compatibility -and ($lastExitCode -ne -1073740791 -or $null -ne $coopMatPreference)) { break }
            $modeLabel = if ($compatibility) { ' without Vulkan cooperative matrix kernels' } else { '' }
            Write-Log ('sona ' + $Label + ' gpu-device=' + $gpuLabel + ' ' + $promptLabel + $modeLabel)
            try {
                if ($compatibility) { [Environment]::SetEnvironmentVariable('GGML_VK_DISABLE_COOPMAT', '1') }
                if ($useProgress) {
                    $estimate = if ($EstimatedSeconds -gt 0) { $EstimatedSeconds } else { 45 }
                    $lastExitCode = Invoke-ToolWithSmoothProgress $sona $sonaArgs $OutPath $ErrPath 'transcription' $ProgressMessage $ProgressStart $ProgressEnd $estimate ''
                } else {
                    $lastExitCode = Invoke-Tool $sona $sonaArgs $OutPath $ErrPath
                }
            } finally {
                if ($compatibility) { Remove-Item Env:GGML_VK_DISABLE_COOPMAT }
            }
            Append-FileToLog ($Label + ' sona stderr gpu-device=' + $gpuLabel + ' ' + $promptLabel) $ErrPath
            if ($lastExitCode -eq 0) {
                return @{ ok = $true; exitCode = 0 }
            }
            Write-Log ('sona ' + $Label + ' failed on gpu-device=' + $gpuLabel + ' exit=' + $lastExitCode)
        }
    }

    $script:SonaGpuDeviceCandidates = $null
    return @{ ok = $false; exitCode = $lastExitCode }
}

function Find-SonaShortReplyLoops([object[]]$Cues) {
    $replyPattern = '^(?:угу|ага|мгм|мхм)$'
    for ($first = 0; $first -lt $Cues.Count; $first++) {
        $cue = $Cues[$first]
        $step = $cue.end - $cue.start
        $key = Normalize-TranscriptKey $cue.text
        if ($key -notmatch $replyPattern -or $step -lt 0.35 -or $step -gt 2.5) {
            continue
        }

        # A repeated backchannel is suspicious only when it also has a mechanical time grid.
        $last = $first
        while ($last + 1 -lt $Cues.Count) {
            $next = $Cues[$last + 1]
            if ($next.end - $cue.start -gt 30 -or
                [Math]::Abs($next.start - $Cues[$last].end) -gt 0.04 -or
                [Math]::Abs(($next.end - $next.start) - $step) -gt 0.04 -or
                (Normalize-TranscriptKey $next.text) -ne $key) {
                break
            }
            $last++
        }

        $end = $Cues[$last].end
        if ($last - $first + 1 -ge 8 -and $end - $cue.start -ge 6) {
            @{ first = $first; last = $last; start = $cue.start; end = $end }
        }
        $first = $last
    }
}

function Select-SonaShortReplyRecovery([string]$Path, [double]$ClipOffset, [double]$Start, [double]$End) {
    $recovered = New-Object System.Collections.Generic.List[object]
    $words = @{}
    $phrases = @{}
    $speechSeconds = 0.0
    $lastEnd = $Start
    foreach ($cue in Read-SonaCues $Path) {
        $cue.start += $ClipOffset
        $cue.end += $ClipOffset
        if ($cue.start -lt $Start -or $cue.end -gt $End -or $cue.end -le $cue.start) {
            continue
        }
        $clean = Clean-SonaText $cue.text
        if ($clean -eq '') {
            continue
        }
        if ($cue.start -lt $lastEnd -or (Test-KnownBoilerplateText $clean)) {
            return
        }
        $key = Normalize-TranscriptKey $clean
        $phrases[$key] = 1 + $phrases[$key]
        if ($phrases[$key] -ge 3) {
            return
        }
        foreach ($word in [regex]::Matches($clean, '\p{L}{3,}')) {
            if ($word.Value -notmatch '^(?:угу|ага|мгм|мхм)$') {
                $words[$word.Value] = $true
            }
        }
        $speechSeconds += $cue.end - $cue.start
        $lastEnd = $cue.end
        [void]$recovered.Add($cue)
    }

    # Require actual phrases and meaningful coverage before replacing any original cues.
    if ($words.Count -ge 6 -and $speechSeconds -ge [Math]::Max(4.0, ($End - $Start) / 2) -and
        $speechSeconds -ge 0.8 * ($lastEnd - $recovered[0].start)) {
        $recovered
    }
}

function Invoke-SonaShortReplyRetry([string]$AudioPath, [double]$AudioSeconds, $Loop) {
    $from = [Math]::Max(0.0, $Loop.start - 6)
    $until = [Math]::Min($AudioSeconds, $Loop.end + 6)
    $base = [IO.Path]::ChangeExtension($AudioPath, '.reply-retry')
    $wav = $base + '.wav'
    $ffmpegOut = $base + '.ffmpeg.out'
    $ffmpegErr = $base + '.ffmpeg.err'
    $sonaOut = $base + '.sona.out'
    $sonaErr = $base + '.sona.err'
    $label = [IO.Path]::GetFileName($base)
    try {
        Write-Log ($label + ' checking short reply loop at ' + (Format-Invariant $Loop.start) + '-' + (Format-Invariant $Loop.end))
        Write-ProgressState $script:TranscriptionProgressFloor 'Перепроверяю повторяющуюся реплику.'
        $ffmpegArgs = @('-hide_banner', '-y', '-ss', (Format-Invariant $from), '-t', (Format-Invariant ($until - $from)),
            '-i', $AudioPath, '-vn', '-c:a', 'pcm_s16le', $wav)
        $exitCode = Invoke-Tool $ffmpeg $ffmpegArgs $ffmpegOut $ffmpegErr
        if ($exitCode -eq 0 -and (Test-Path -LiteralPath $wav)) {
            $run = Invoke-SonaAudio $wav $sonaOut $sonaErr $label $false
            if ($run.ok) {
                $replacement = @(Select-SonaShortReplyRecovery $sonaOut $from $Loop.start $Loop.end)
                Write-Log ($label + ' accepted replacement cues=' + $replacement.Count)
                return $replacement
            }
        }
        Write-Log ($label + ' retry unavailable; keeping original cues.')
    } catch {
        Write-Log ($label + ' retry failed; keeping original cues. ' + $_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $wav, $ffmpegOut, $ffmpegErr, $sonaOut, $sonaErr -Force -ErrorAction SilentlyContinue
    }
}

function Repair-SonaShortReplyLoops([object[]]$Cues, [string]$AudioPath, [double]$AudioSeconds) {
    $cursor = 0
    foreach ($loop in Find-SonaShortReplyLoops $Cues | Select-Object -First 2) {
        $replacement = @(Invoke-SonaShortReplyRetry $AudioPath $AudioSeconds $loop)
        if ($replacement.Count -eq 0) {
            continue
        }
        $start = $replacement[0].start
        $end = $replacement[-1].end
        while ($cursor -le $loop.last -and ($cursor -lt $loop.first -or $Cues[$cursor].end -le $start)) {
            $Cues[$cursor]
            $cursor++
        }
        $replacement
        while ($cursor -le $loop.last -and $Cues[$cursor].start -lt $end) {
            $cursor++
        }
    }
    while ($cursor -lt $Cues.Count) {
        $Cues[$cursor]
        $cursor++
    }
}

function Convert-RescueWindow([double]$WindowOffset, [double]$WindowSeconds, [string]$Label, [int]$Depth) {
    $safeLabel = $Label -replace '[^A-Za-z0-9_.-]', '-'
    $windowWav = Join-Path $chunkDir ($safeLabel + '.wav')
    $windowFfmpegOut = Join-Path $chunkDir ($safeLabel + '.ffmpeg.out')
    $windowFfmpegErr = Join-Path $chunkDir ($safeLabel + '.ffmpeg.err')
    $windowSonaOut = Join-Path $chunkDir ($safeLabel + '.sona.out')
    $windowSonaErr = Join-Path $chunkDir ($safeLabel + '.sona.err')

    $ffmpegArgs = @(
        '-hide_banner', '-y',
        '-ss', (Format-Invariant $WindowOffset),
        '-t', (Format-Invariant $WindowSeconds),
        '-i', $transcriptionMedia,
        '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'pcm_s16le',
        $windowWav)
    $exitCode = Invoke-Tool $ffmpeg $ffmpegArgs $windowFfmpegOut $windowFfmpegErr
    Append-FileToLog ($Label + ' ffmpeg stderr') $windowFfmpegErr
    if ($exitCode -ne 0 -or -not (Test-Path -LiteralPath $windowWav) -or (Get-Item -LiteralPath $windowWav).Length -lt 1000) {
        Write-Log ($Label + ' rescue window has no audio output; skipped.')
        return @{ converted = 0; skipped = 0; rescued = 0; bad = 1 }
    }

    $run = Invoke-SonaAudio $windowWav $windowSonaOut $windowSonaErr $Label $false
    if (-not $run.ok) {
        Write-Log ($Label + ' rescue transcription failed; skipped.')
        return @{ converted = 0; skipped = 0; rescued = 0; bad = 1 }
    }

    $quality = Get-ChunkOutputQuality $windowSonaOut
    if ($quality.suspicious) {
        Write-Log ($Label + ' rescue output suspicious: ' + $quality.reason + ' usable=' + $quality.usable + ' dominant=' + $quality.dominant + ' maxRun=' + $quality.maxRun + ' boilerplate=' + $quality.boilerplate)
        if ($WindowSeconds -gt 45 -and $Depth -lt 2) {
            $half = [Math]::Max(20, $WindowSeconds / 2)
            $left = Convert-RescueWindow $WindowOffset $half ($Label + '-a') ($Depth + 1)
            $rightSeconds = $WindowSeconds - $half
            $right = if ($rightSeconds -gt 5) { Convert-RescueWindow ($WindowOffset + $half) $rightSeconds ($Label + '-b') ($Depth + 1) } else { @{ converted = 0; skipped = 0; rescued = 0; bad = 0 } }
            return @{
                converted = $left.converted + $right.converted
                skipped = $left.skipped + $right.skipped
                rescued = $left.rescued + $right.rescued
                bad = $left.bad + $right.bad
            }
        }

        return @{ converted = 0; skipped = $quality.usable; rescued = 0; bad = 1 }
    }

    $result = Convert-ChunkOutput $windowSonaOut $WindowOffset $windowWav $WindowSeconds
    Remove-Item -LiteralPath $windowWav, $windowFfmpegOut, $windowFfmpegErr, $windowSonaOut, $windowSonaErr -Force -ErrorAction SilentlyContinue
    return @{ converted = $result.converted; skipped = $result.skipped; rescued = $result.converted; bad = 0 }
}

function Convert-RescueChunkOutput([double]$ChunkOffset, [double]$ChunkSeconds, [string]$ChunkName, [int]$ProgressPercent = -1) {
    $total = @{ converted = 0; skipped = 0; rescued = 0; bad = 0 }
    $localOffset = [double]0
    $part = 1
    $rescueSeconds = [double]120
    $rescueParts = [Math]::Max(1, [int][Math]::Ceiling($ChunkSeconds / $rescueSeconds))
    $basePercent = if ($ProgressPercent -ge 0) {
        $ProgressPercent
    } elseif ($knownDuration) {
        [Math]::Min($transcriptionProgressCap, [Math]::Floor(($ChunkOffset * 100) / $durationSeconds))
    } else {
        -1
    }
    if ($basePercent -ge 0 -and $basePercent -lt $script:TranscriptionProgressFloor) {
        $basePercent = $script:TranscriptionProgressFloor
    }
    if ($basePercent -ge 0) {
        Write-ProgressState $basePercent ('Уточняю распознавание ' + $ChunkName + '.') 'transcription'
    }
    $chunkEndPercent = if ($knownDuration) {
        [Math]::Min($transcriptionProgressCap, [Math]::Floor((($ChunkOffset + $ChunkSeconds) * 100) / $durationSeconds))
    } else {
        $basePercent
    }
    while ($localOffset -lt ($ChunkSeconds - 0.05)) {
        if ($basePercent -ge 0 -and $chunkEndPercent -gt $basePercent) {
            $partRatio = [Math]::Min(1.0, $localOffset / $ChunkSeconds)
            $partPercent = [Math]::Min($chunkEndPercent, $basePercent + [int][Math]::Floor($partRatio * ($chunkEndPercent - $basePercent)))
            Write-ProgressState $partPercent ('Уточняю распознавание ' + $ChunkName + ', шаг ' + $part + ' из ' + $rescueParts + '.') 'transcription'
        } elseif ($basePercent -ge 0) {
            Write-ProgressState $basePercent ('Уточняю распознавание ' + $ChunkName + ', шаг ' + $part + ' из ' + $rescueParts + '.') 'transcription'
        } else {
            Write-ProgressState -1 ('Уточняю распознавание ' + $ChunkName + ', шаг ' + $part + ' из ' + $rescueParts + '.') 'transcription'
        }
        $partSeconds = [Math]::Min($rescueSeconds, $ChunkSeconds - $localOffset)
        $result = Convert-RescueWindow ($ChunkOffset + $localOffset) $partSeconds ($ChunkName + '-rescue-' + ('{0:00}' -f $part)) 0
        $total.converted += $result.converted
        $total.skipped += $result.skipped
        $total.rescued += $result.rescued
        $total.bad += $result.bad
        $localOffset += $partSeconds
        $part += 1
    }
    return $total
}

try {
New-Item -ItemType Directory -Force -Path $chunkDir | Out-Null
if ($prepareOnly) {
    [System.IO.File]::WriteAllText($logPath, '', $utf8)
    Write-Log 'Media preparation started.'
    $preparedMedia = Prepare-EnhancedMedia
    if ($preparedMedia -ne $media) {
        Write-Log ('Prepared transcription media: ' + $preparedMedia)
    } else {
        Write-Log 'Prepared media fell back to original media.'
    }
    [System.IO.File]::WriteAllText($mediaPrepareDonePath, 'ok', $utf8)
    Write-Log 'Media preparation finished.'
    exit 0
}
if ($ensembleWorker -and -not $resumePartial) {
    [System.IO.File]::WriteAllText($logPath, '', $utf8)
    Write-Log 'Local ensemble v1 started.'
    Write-ProgressState 1 'Локальный ансамбль · подготовка звука'
    $inputMedia = if ($skipPreparation) { Select-TranscriptionMedia } else { Prepare-EnhancedMedia }
    $workerOut = Join-Path $chunkDir 'ensemble.out'
    $workerErr = Join-Path $chunkDir 'ensemble.err'
    $errorFile = Join-Path $chunkDir 'ensemble.failure'
    foreach ($stale in @($errorFile, $rawPath, $donePath)) {
        if (Test-Path -LiteralPath $stale) {
            Remove-Item -LiteralPath $stale -Force -ErrorAction Stop
        }
    }
    $workerArgs = @('-E', '-s', '-B', '-X', 'utf8', $ensembleWorker, $inputMedia, $rawPath, $ffmpeg)
    $code = Invoke-Tool $ensemblePython $workerArgs $workerOut $workerErr
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $rawPath -PathType Leaf) -or (Get-Item -LiteralPath $rawPath).Length -eq 0 -or (Test-Path -LiteralPath $errorFile)) {
        if (Test-Path -LiteralPath $errorFile) {
            throw ([System.IO.File]::ReadAllText($errorFile, $utf8))
        }
        throw ('Ошибка локального ансамбля. Подробности в chunks\ensemble.err. Код ' + $code)
    }
    Write-Log 'Local ensemble finished. Prepared SRT ready for import.'
    [System.IO.File]::WriteAllText($donePath, 'ok', $utf8)
    exit 0
}
$knownDuration = $durationSeconds -gt 0
$resumeOffset = if ($resumePartial) { Restore-SonaCheckpoint } else { [double]0 }
if ($knownDuration -and $resumeOffset -gt $durationSeconds) {
    $resumeOffset = $durationSeconds
}
if ($resumeOffset -gt 0) {
    if (-not (Test-Path -LiteralPath $logPath)) {
        [System.IO.File]::WriteAllText($logPath, '', $utf8)
    }
    Write-Log ('Chunked transcription resumed at offset=' + (Format-Invariant $resumeOffset) + '.')
} else {
    [System.IO.File]::WriteAllText($rawPath, '', $utf8)
    [System.IO.File]::WriteAllText($logPath, '', $utf8)
    Write-Log 'Chunked transcription started.'
}

Save-SonaCheckpoint $resumeOffset
$transcriptionMedia = if ($skipPreparation) { Select-TranscriptionMedia } else { Prepare-EnhancedMedia }
if ($transcriptionMedia -ne $media) {
    Write-Log ('Transcription will use enhanced media: ' + $transcriptionMedia)
} else {
    Write-Log 'Transcription will use original media.'
}

$offset = [double]$resumeOffset
$index = [Math]::Max(1, [int][Math]::Floor($offset / $chunkSeconds) + 1)
$maxChunksWithoutDuration = 144

while (($knownDuration -and $offset -lt ($durationSeconds - 0.05)) -or (-not $knownDuration -and $index -le $maxChunksWithoutDuration)) {
    $remaining = if ($knownDuration) { [Math]::Max(0.1, $durationSeconds - $offset) } else { $chunkSeconds }
    $currentChunkSeconds = [Math]::Min($chunkSeconds, $remaining)
    $chunkName = ('chunk-{0:000}' -f $index)
    $chunkWav = Join-Path $chunkDir ($chunkName + '.wav')
    $ffmpegOut = Join-Path $chunkDir ($chunkName + '.ffmpeg.out')
    $ffmpegErr = Join-Path $chunkDir ($chunkName + '.ffmpeg.err')
    $sonaOut = Join-Path $chunkDir ($chunkName + '.sona.out')
    $sonaErr = Join-Path $chunkDir ($chunkName + '.sona.err')

    $ffmpegArgs = @(
        '-hide_banner', '-y',
        '-ss', (Format-Invariant $offset),
        '-t', (Format-Invariant $currentChunkSeconds),
        '-i', $transcriptionMedia,
        '-vn', '-ac', '1', '-ar', '16000', '-c:a', 'pcm_s16le',
        $chunkWav)
    Write-Log ('ffmpeg chunk ' + $index + ' offset=' + (Format-Invariant $offset))

    $chunkStartPercent = if ($knownDuration) { [Math]::Min($transcriptionProgressCap, [Math]::Floor(($offset * 100) / $durationSeconds)) } else { -1 }
    $chunkEndPercent = if ($knownDuration) { [Math]::Min($transcriptionProgressCap, [Math]::Max($chunkStartPercent + 1, [Math]::Floor((($offset + $currentChunkSeconds) * 100) / $durationSeconds))) } else { -1 }
    $chunkPrepMessage = 'Готовлю фрагмент ' + $index + '.'
    $prepEnd = $chunkStartPercent
    if ($knownDuration -and $chunkEndPercent -gt $chunkStartPercent) {
        $prepEnd = [Math]::Min($chunkEndPercent, $chunkStartPercent + [Math]::Max(1, [int][Math]::Floor(($chunkEndPercent - $chunkStartPercent) / 4)))
        $exitCode = Invoke-ToolWithSmoothProgress $ffmpeg $ffmpegArgs $ffmpegOut $ffmpegErr 'transcription' $chunkPrepMessage $chunkStartPercent $prepEnd (Get-EstimatedWorkSeconds $currentChunkSeconds 0.35 4) $chunkWav
    } else {
        Write-ProgressState $chunkStartPercent $chunkPrepMessage
        $exitCode = Invoke-Tool $ffmpeg $ffmpegArgs $ffmpegOut $ffmpegErr
    }
    Append-FileToLog ($chunkName + ' ffmpeg stderr') $ffmpegErr
    if (($null -ne $exitCode) -and ($exitCode -ne 0)) {
        throw ('ffmpeg failed for chunk ' + $index + ' with exit code ' + $exitCode)
    }
    if (-not (Test-Path -LiteralPath $chunkWav) -or (Get-Item -LiteralPath $chunkWav).Length -lt 1000) {
        Write-Log ('chunk ' + $index + ' has no audio output; stopping.')
        break
    }

    $sonaStart = if ($knownDuration -and $chunkEndPercent -gt $chunkStartPercent) { [Math]::Min($chunkEndPercent - 1, $prepEnd) } else { $chunkStartPercent }
    $sonaMessage = 'Распознаю фрагмент ' + $index + '.'
    if ($knownDuration -and $chunkEndPercent -gt $sonaStart) {
        $transcription = Invoke-SonaAudio $chunkWav $sonaOut $sonaErr $chunkName $true $sonaStart $chunkEndPercent (Get-EstimatedWorkSeconds $currentChunkSeconds 2.2 10) $sonaMessage
    } else {
        Write-ProgressState $chunkStartPercent $sonaMessage
        $transcription = Invoke-SonaAudio $chunkWav $sonaOut $sonaErr $chunkName $true
    }
    if (-not $transcription.ok) {
        throw ('sona failed for chunk ' + $index + ' with exit code ' + $transcription.exitCode)
    }

    $quality = Get-ChunkOutputQuality $sonaOut
    if ($quality.suspicious) {
        Write-Log ($chunkName + ' suspicious output: ' + $quality.reason + ' usable=' + $quality.usable + ' dominant=' + $quality.dominant + ' maxRun=' + $quality.maxRun + ' boilerplate=' + $quality.boilerplate + '. Retrying without prompt.')
        $retry = Invoke-SonaAudio $chunkWav $sonaOut $sonaErr ($chunkName + '-retry') $false
        if ($retry.ok) {
            $quality = Get-ChunkOutputQuality $sonaOut
        }
    }

    if ($quality.suspicious) {
        Write-Log ($chunkName + ' retry still suspicious. Rescuing with smaller windows.')
        $result = Convert-RescueChunkOutput $offset $currentChunkSeconds $chunkName ([Math]::Max($chunkStartPercent, $script:TranscriptionProgressFloor))
    } else {
        $result = Convert-ChunkOutput $sonaOut $offset $chunkWav $currentChunkSeconds
    }
    Write-Log ('chunk ' + $index + ' converted=' + $result.converted + ' skipped=' + $result.skipped + ' rescued=' + $result.rescued + ' badWindows=' + $result.bad)

    $offset += $currentChunkSeconds
    Save-SonaCheckpoint $offset
    Remove-Item -LiteralPath $chunkWav, $ffmpegOut, $ffmpegErr, $sonaOut, $sonaErr -Force -ErrorAction SilentlyContinue
    $index += 1

    $donePercent = if ($knownDuration) { [Math]::Min($transcriptionProgressCap, [Math]::Floor(($offset * 100) / $durationSeconds)) } else { -1 }
    Write-ProgressState $donePercent ('Фрагмент ' + ($index - 1) + ' распознан.')
}

Write-ProgressState 100 'Расшифровка завершена.'
[System.IO.File]::WriteAllText($donePath, 'ok', $utf8)
Write-Log 'Chunked transcription finished.'
} catch {
    $message = $_.Exception.Message
    if ([string]::IsNullOrWhiteSpace($message)) {
        $message = 'Unknown transcription error.'
    }
    Write-Log ('ERROR: ' + $message)
    Write-FailureState $message
    exit 1
}
)"

        memoryPrompt := ""
        if !prepareOnly {
            if !IsObject(ensemble)
                memoryPrompt := this.TranscriptionPrompt(job)
            try IniWrite(memoryPrompt, this.JobInfoPath(job.id), "Job", "transcriptionPrompt")
        }

        if !skipPreparation
            AudioEnhance.BuildPlan(job, ready.ffmpegPath, false)

        deepFilterInstall := DeepFilterSetup.FindInstallation()
        deepFilterPath := deepFilterInstall.found ? deepFilterInstall.path : ""

        replacements := Map(
            "__FFMPEG_PATH__", ready.ffmpegPath,
            "__SONA_PATH__", ready.sonaPath,
            "__ENSEMBLE_PYTHON__", IsObject(ensemble) ? ensemble.python : "",
            "__ENSEMBLE_WORKER__", IsObject(ensemble) ? ensemble.worker : "",
            "__MODEL_PATH__", ready.modelPath,
            "__MEDIA_PATH__", job.mediaPath,
            "__PREPARED_PLAYBACK_PATH__", this.PreparedPlaybackVideoPath(job),
            "__ENHANCED_AUDIO_PATH__", this.EnhancedAudioPath(job),
            "__ENHANCED_PLAYBACK_PATH__", this.EnhancedPlaybackVideoPath(job),
            "__JOB_DIR__", job.dir,
            "__CHUNK_DIR__", chunkDir,
            "__RAW_PATH__", this.SonaRawPath(job),
            "__LOG_PATH__", this.SonaLogPath(job),
            "__DONE_PATH__", this.SonaDonePath(job),
            "__PROGRESS_PATH__", job.dir "\progress.json",
            "__LANGUAGE__", this.TranscriptionLanguage(),
            "__MEMORY_PROMPT__", memoryPrompt,
            "__DURATION_SECONDS__", StrReplace(Format("{:.3f}", durationSeconds), ",", "."),
            "__CHUNK_SECONDS__", this.transcriptionChunkSeconds,
            "__GPU_DEVICE__", this.SonaGpuDevice(),
            "__RESUME_PARTIAL__", resumePartial ? "$true" : "$false",
            "__PREPARE_ONLY__", prepareOnly ? "$true" : "$false",
            "__SKIP_PREPARATION__", skipPreparation ? "$true" : "$false",
            "__PIPELINE_ENHANCE_AUDIO__", this.IsEnhanceAudioEnabledForJob(job) ? "$true" : "$false",
            "__MEDIA_IS_VIDEO__", this.IsVideoPath(job.mediaPath) ? "$true" : "$false",
            "__MEDIA_NEEDS_PLAYBACK_CONVERSION__", this.MediaPreparationNeedsVideoConversion(job) ? "$true" : "$false",
            "__DEEP_FILTER_PATH__", deepFilterPath,
            "__ENHANCE_PLAN_PATH__", AudioEnhance.PlanPath(job),
            "__MEDIA_PREPARE_DONE_PATH__", this.MediaPrepareDonePath(job)
        )

        for placeholder, value in replacements
            script := StrReplace(script, placeholder, this.EscapePowerShellSingleQuoted(value))

        try FileDelete(scriptPath)
        FileAppend(Chr(0xFEFF) script, scriptPath, "UTF-8-RAW")
        return scriptPath
    }

