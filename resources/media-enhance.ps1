param(
    [Parameter(Mandatory = $true)][string]$ParamsPath
)
$ErrorActionPreference = 'Stop'
$config = Get-Content -LiteralPath $ParamsPath -Raw -Encoding UTF8 | ConvertFrom-Json
$Mode = [string]$config.mode
$SourceMedia = [string]$config.sourceMedia
$TargetPath = [string]$config.targetPath
$Ffmpeg = [string]$config.ffmpeg
$DeepFilter = [string]$config.deepFilter
$PlanPath = [string]$config.planPath
$ProgressPath = [string]$config.progressPath
$WorkDir = [string]$config.workDir
$Duration = [double]$config.duration
function Write-MediaProgress([int]$Percent, [string]$Message, [string]$Status = 'running') {
    if ($Percent -gt 100) { $Percent = 100 }
    if ($Percent -lt 0) { $Percent = 0 }
    Set-Content -LiteralPath $ProgressPath -Value ('percent=' + $Percent + [Environment]::NewLine + 'message=' + $Message +
        [Environment]::NewLine + 'status=' + $Status) -Encoding UTF8
}

function Get-InRunProgressCap([int]$RangeStart, [int]$RangeEnd) {
    if ($RangeEnd -le $RangeStart) {
        return [Math]::Max($RangeStart, $RangeEnd)
    }
    return [Math]::Max($RangeStart, $RangeEnd - 1)
}

function Get-TimeBasedProgressPercent([double]$Elapsed, [double]$EstimatedSeconds, [int]$RangeStart, [int]$RangeEnd) {
    $cap = Get-InRunProgressCap $RangeStart $RangeEnd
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
function Invoke-Tool([string]$Exe, [string[]]$ToolArgs, [string]$OutPath, [string]$ErrPath) {
    Remove-Item -LiteralPath $OutPath, $ErrPath -Force -ErrorAction SilentlyContinue
    $proc = Start-Process -FilePath $Exe -ArgumentList (Join-ToolArguments $ToolArgs) -Wait -PassThru -NoNewWindow -RedirectStandardOutput $OutPath -RedirectStandardError $ErrPath
    return [int]$proc.ExitCode
}
function Invoke-ToolWithTimedProgress([string]$Exe, [string[]]$ToolArgs, [string]$OutPath, [string]$ErrPath, [int]$StartPercent, [int]$EndPercent, [string]$Message, [double]$EstimatedSeconds) {
    Remove-Item -LiteralPath $OutPath, $ErrPath -Force -ErrorAction SilentlyContinue
    Write-MediaProgress $StartPercent $Message
    $proc = Start-Process -FilePath $Exe -ArgumentList (Join-ToolArguments $ToolArgs) -PassThru -NoNewWindow -RedirectStandardOutput $OutPath -RedirectStandardError $ErrPath
    $started = Get-Date
    $lastPercent = $StartPercent - 1
    while (-not $proc.HasExited) {
        $elapsed = ((Get-Date) - $started).TotalSeconds
        $percent = Get-TimeBasedProgressPercent $elapsed $EstimatedSeconds $StartPercent $EndPercent
        if ($percent -gt $lastPercent) {
            Write-MediaProgress $percent $Message
            $lastPercent = $percent
        }
        Start-Sleep -Milliseconds 250
        try { $proc.Refresh() } catch {}
    }
    if (-not $proc.HasExited) {
        $proc.WaitForExit()
    }
    if ($EndPercent -gt $lastPercent) {
        Write-MediaProgress $EndPercent $Message
    }
    return [int]$proc.ExitCode
}
function Invoke-ToolWithFfmpegProgress([string]$Exe, [string[]]$ToolArgs, [string]$OutPath, [string]$ErrPath, [string]$ProgressFile, [double]$DurationSeconds, [int]$StartPercent, [int]$EndPercent, [string]$Message) {
    Remove-Item -LiteralPath $OutPath, $ErrPath, $ProgressFile -Force -ErrorAction SilentlyContinue
    Write-MediaProgress $StartPercent $Message
    $proc = Start-Process -FilePath $Exe -ArgumentList (Join-ToolArguments $ToolArgs) -PassThru -NoNewWindow -RedirectStandardOutput $OutPath -RedirectStandardError $ErrPath
    $started = Get-Date
    $lastPercent = $StartPercent - 1
    $runCap = Get-InRunProgressCap $StartPercent $EndPercent
    $estimatedSeconds = if ($DurationSeconds -gt 0) { [Math]::Max(20, $DurationSeconds * 1.15) } else { 120 }
    while (-not $proc.HasExited) {
        $elapsed = ((Get-Date) - $started).TotalSeconds
        $rawPercent = Read-FfmpegProgressPercent $ProgressFile $DurationSeconds
        if ($rawPercent -ge 0) {
            $percent = Map-ProgressRange $rawPercent $StartPercent $EndPercent
            if ($percent -gt $runCap) {
                $percent = $runCap
            }
        } else {
            $percent = Get-TimeBasedProgressPercent $elapsed $estimatedSeconds $StartPercent $EndPercent
        }
        if ($percent -lt $StartPercent) { $percent = $StartPercent }
        if ($percent -gt $lastPercent) {
            Write-MediaProgress $percent $Message
            $lastPercent = $percent
        }
        Start-Sleep -Milliseconds 250
        try { $proc.Refresh() } catch {}
    }
    if (-not $proc.HasExited) {
        $proc.WaitForExit()
    }
    if ($EndPercent -gt $lastPercent) {
        Write-MediaProgress $EndPercent $Message
    }
    return [int]$proc.ExitCode
}
function Read-FfmpegProgressPercent([string]$ProgressFile, [double]$DurationSeconds) {
    if ([string]::IsNullOrWhiteSpace($ProgressFile) -or $DurationSeconds -le 0 -or -not (Test-Path -LiteralPath $ProgressFile)) {
        return -1
    }
    try {
        $text = Get-Content -LiteralPath $ProgressFile -Raw -Encoding UTF8
    } catch {
        return -1
    }
    $seconds = [double]-1
    foreach ($line in ($text -split "`r?`n")) {
        $value = $line.Trim()
        if ($value -match '^out_time=(\d{2}):(\d{2}):(\d{2}(?:\.\d+)?)') {
            $seconds = ([double]$Matches[1] * 3600) + ([double]$Matches[2] * 60) + [double]$Matches[3]
            continue
        }
        if ($value -match '^out_time_us=(\d+)') {
            $seconds = [double]$Matches[1] / 1000000
        }
    }
    if ($seconds -lt 0) {
        return -1
    }
    return [int][Math]::Max(1, [Math]::Min(99, [Math]::Floor(($seconds * 100) / $DurationSeconds)))
}
function Quote-ToolArgument([string]$Value) {
    $quote = [char]34
    if ($null -eq $Value) {
        return $quote + $quote
    }
    if ($Value -notmatch ('[\s' + $quote + ']')) {
        return $Value
    }
    return $quote + ($Value -replace $quote, ('\' + $quote)) + $quote
}
function Join-ToolArguments([string[]]$Arguments) {
    return (($Arguments | ForEach-Object { Quote-ToolArgument $_ }) -join ' ')
}
function Read-Plan {
    if (-not (Test-Path -LiteralPath $PlanPath)) {
        return [pscustomobject]@{ enabled = $true; useDeepFilter = $false; attenLimDb = 0; ffmpegFilter = 'highpass=f=60,loudnorm=I=-18:TP=-1.5:LRA=14'; summary = 'Basic audio cleanup.' }
    }
    return Get-Content -LiteralPath $PlanPath -Raw -Encoding UTF8 | ConvertFrom-Json
}
function Test-OutputReady([string]$Path) {
    return (Test-Path -LiteralPath $Path) -and ((Get-Item -LiteralPath $Path).Length -gt 1024)
}
trap {
    try { Write-MediaProgress 100 $_.Exception.Message } catch {}
    exit 1
}
$plan = Read-Plan
Write-MediaProgress 0 $plan.summary
$workingSource = $SourceMedia
$sourceWav = Join-Path $WorkDir 'enhance-source-48k.wav'
$dfOutputDir = Join-Path $WorkDir 'deepfilter-out'
$cleanAudioPath = Join-Path $WorkDir 'enhanced-audio.m4a'
Remove-Item -LiteralPath $sourceWav, $cleanAudioPath -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $dfOutputDir) { Remove-Item -LiteralPath $dfOutputDir -Recurse -Force -ErrorAction SilentlyContinue }
Write-MediaProgress 0 'Готовлю аудио для анализа.'
$extractOut = Join-Path $WorkDir 'enhance.extract.out'
$extractErr = Join-Path $WorkDir 'enhance.extract.err'
$extractArgs = @('-hide_banner', '-y', '-i', $SourceMedia, '-vn', '-map', '0:a:0', '-ac', '1', '-ar', '48000', '-c:a', 'pcm_s16le', $sourceWav)
$extractEstimate = if ($Duration -gt 0) { [Math]::Max(12, [Math]::Min(120, $Duration * 0.2)) } else { 30 }
$extractExit = Invoke-ToolWithTimedProgress $Ffmpeg $extractArgs $extractOut $extractErr 0 12 'Готовлю аудио для анализа' $extractEstimate
if ($extractExit -eq 0 -and (Test-Path -LiteralPath $sourceWav)) {
    $workingSource = $sourceWav
    Write-MediaProgress 12 'Аудио подготовлено.'
} else {
    Remove-Item -LiteralPath $sourceWav -Force -ErrorAction SilentlyContinue
    $extractError = 'Не удалось подготовить аудио для очистки.'
    if (Test-Path -LiteralPath $extractErr) {
        $extractError = ((Get-Content -LiteralPath $extractErr -Raw -Encoding UTF8) -split "`r?`n" | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
    }
    Write-MediaProgress 100 $extractError
    exit 1
}
if ($plan.useDeepFilter -and -not [string]::IsNullOrWhiteSpace($DeepFilter) -and (Test-Path -LiteralPath $DeepFilter) -and (Test-Path -LiteralPath $workingSource)) {
    New-Item -ItemType Directory -Force -Path $dfOutputDir | Out-Null
    $dfOut = Join-Path $WorkDir 'deepfilter.out'
    $dfErr = Join-Path $WorkDir 'deepfilter.err'
    $dfArgs = @('-a', [string]$plan.attenLimDb, '-o', $dfOutputDir, $workingSource)
    $dfEstimate = if ($Duration -gt 0) { [Math]::Max(45, [Math]::Min(600, $Duration * 0.45)) } else { 120 }
    $dfExit = Invoke-ToolWithTimedProgress $DeepFilter $dfArgs $dfOut $dfErr 12 62 'Нейро-очистка речи DeepFilterNet' $dfEstimate
    $dfResult = Join-Path $dfOutputDir ([IO.Path]::GetFileName($workingSource))
    if ($dfExit -eq 0 -and (Test-Path -LiteralPath $dfResult) -and (Get-Item -LiteralPath $dfResult).Length -gt 1000) {
        $workingSource = $dfResult
        Write-MediaProgress 62 'DeepFilterNet завершил очистку.'
    } else {
        Write-MediaProgress 62 'DeepFilterNet недоступен, продолжаю через FFmpeg.'
    }
} else {
    Write-MediaProgress 62 'Выравниваю громкость через FFmpeg.'
}
$enhanceOut = Join-Path $WorkDir 'enhance.ffmpeg.out'
$enhanceErr = Join-Path $WorkDir 'enhance.ffmpeg.err'
$enhanceProgress = Join-Path $WorkDir 'enhance.ffmpeg.progress.txt'
$enhanceArgs = @(
    '-hide_banner', '-y',
    '-progress', $enhanceProgress, '-nostats',
    '-i', $workingSource,
    '-vn', '-map', '0:a:0',
    '-filter:a', [string]$plan.ffmpegFilter,
    '-c:a', 'aac', '-b:a', '160k',
    '-movflags', '+faststart',
    $cleanAudioPath)
$encodeDuration = if ($Duration -gt 0) { $Duration } else { 600 }
$enhanceExit = Invoke-ToolWithFfmpegProgress $Ffmpeg $enhanceArgs $enhanceOut $enhanceErr $enhanceProgress $encodeDuration 62 88 'Выравниваю громкость'
if ($enhanceExit -ne 0 -or -not (Test-OutputReady $cleanAudioPath)) {
    $enhanceError = 'Не удалось очистить звук.'
    if (Test-Path -LiteralPath $enhanceErr) {
        $enhanceError = ((Get-Content -LiteralPath $enhanceErr -Raw -Encoding UTF8) -split "`r?`n" | Where-Object { $_ -match '\S' } | Select-Object -Last 1)
    }
    Write-MediaProgress 100 $enhanceError
    exit 1
}
Write-MediaProgress 88 'Очищенная дорожка готова.'
if ($Mode -eq 'cleanAudio') {
    Move-Item -LiteralPath $cleanAudioPath -Destination $TargetPath -Force
    Write-MediaProgress 100 'Очищенное аудио готово.' 'complete'
    exit 0
}
if ($Mode -eq 'cleanAudioMp4') {
    Write-MediaProgress 88 'Собираю MP4 с чёрным экраном.'
    $videoOut = Join-Path $WorkDir 'enhance.video.out'
    $videoErr = Join-Path $WorkDir 'enhance.video.err'
    $videoArgs = @(
        '-hide_banner', '-y',
        '-f', 'lavfi', '-i', 'color=c=black:s=1280x720:r=25',
        '-i', $cleanAudioPath,
        '-shortest', '-map', '0:v:0', '-map', '1:a:0',
        '-c:v', 'libx264', '-preset', 'ultrafast', '-tune', 'stillimage', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart',
        $TargetPath)
    $videoExit = Invoke-ToolWithTimedProgress $Ffmpeg $videoArgs $videoOut $videoErr 88 100 'Собираю MP4 с чёрным экраном' ([Math]::Max(20, $encodeDuration * 0.35))
    if ($videoExit -ne 0 -or -not (Test-OutputReady $TargetPath)) {
        Write-MediaProgress 100 'Не удалось собрать MP4.'
        exit 1
    }
    Write-MediaProgress 100 'MP4 с очищенным звуком готов.' 'complete'
    exit 0
}
if ($Mode -eq 'cleanVideo') {
    Write-MediaProgress 88 'Подставляю очищенный звук в видео.'
    $muxOut = Join-Path $WorkDir 'enhance.mux.out'
    $muxErr = Join-Path $WorkDir 'enhance.mux.err'
    $muxArgs = @(
        '-hide_banner', '-y',
        '-i', $SourceMedia,
        '-i', $cleanAudioPath,
        '-map', '0:v:0?', '-map', '1:a:0',
        '-c:v', 'copy',
        '-c:a', 'aac', '-b:a', '160k',
        '-movflags', '+faststart',
        $TargetPath)
    $muxExit = Invoke-ToolWithTimedProgress $Ffmpeg $muxArgs $muxOut $muxErr 88 100 'Подставляю очищенный звук в видео' ([Math]::Max(20, $encodeDuration * 0.25))
    if ($muxExit -ne 0 -or -not (Test-OutputReady $TargetPath)) {
        Write-MediaProgress 100 'Не удалось подставить очищенный звук.'
        exit 1
    }
    Write-MediaProgress 100 'Видео с очищенным звуком готово.' 'complete'
    exit 0
}
Write-MediaProgress 100 'Неизвестный режим обработки.'
exit 1
