param(
    [Parameter(Mandatory)] [string] $CodeCli,
    [Parameter(Mandatory)] [string] $VsixPath,
    [Parameter(Mandatory)] [string] $ProfilePath,
    [string] $UserDataDir = (Join-Path $env:APPDATA "Code"),
    [string] $ExtensionsDir = "",
    [switch] $CleanExisting
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
if (-not (Test-Path -LiteralPath $CodeCli -PathType Leaf)) { throw "Не найден файл запуска Microsoft VS Code." }
$profile = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($profile.name -cne "Transcriber") { throw "В комплекте повреждены данные профиля Transcriber. Распакуйте архив заново." }
$extensionsRoot = if ($ExtensionsDir) { $ExtensionsDir } else { Join-Path $env:USERPROFILE ".vscode\extensions" }

function Get-TranscriberProfileDir {
    $path = Join-Path $UserDataDir "User\globalStorage\storage.json"
    if (-not (Test-Path -LiteralPath $path)) { return "" }
    $storage = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $storage.PSObject.Properties["userDataProfiles"]) { return "" }
    $entry = $storage.userDataProfiles | Where-Object { $_.name -ceq $profile.name } | Select-Object -First 1
    if ($null -eq $entry) { return "" }
    $name = Split-Path -Leaf ([string]$entry.location)
    if ($name -notmatch '^[A-Za-z0-9_-]+$') { throw "Не удалось найти папку профиля Transcriber в VS Code." }
    return Join-Path $UserDataDir "User\profiles\$name"
}

function Invoke-CodeCli {
    param([string[]] $Arguments, [switch] $UseDefaultProfile)
    $codeArgs = @("--user-data-dir", $UserDataDir)
    if (-not $UseDefaultProfile) { $codeArgs += @("--profile", $profile.name) }
    if ($ExtensionsDir) { $codeArgs += @("--extensions-dir", $ExtensionsDir) }
    # Windows PowerShell also reports harmless native stderr lines as errors.
    $ErrorActionPreference = "Continue"
    $output = & $CodeCli @codeArgs @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $details = ($output | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
        throw "VS Code не выполнил команду $($Arguments -join ' ') (код $LASTEXITCODE).`n$details"
    }
    return $output | Where-Object { $_ -is [string] }
}

function Get-ProfileExtensions {
    $installed = @{}
    foreach ($entry in (Invoke-CodeCli -Arguments @("--list-extensions", "--show-versions"))) {
        if ($entry -notmatch '^([\w-]+\.[\w-]+)@([\w.+-]+)$') { continue }
        $id, $version = $Matches[1], $Matches[2]
        $folders = Get-ChildItem -LiteralPath $extensionsRoot -Directory -Filter "$id-$version*" -ErrorAction SilentlyContinue
        $folders = $folders | Where-Object { $_.Name -eq "$id-$version" -or $_.Name -like "$id-$version-*" }
        $installed[$id] = @{
            Version = $version
            HasFiles = [bool]($folders | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "package.json") -PathType Leaf })
        }
    }
    return $installed
}

function Initialize-ProfileResource {
    param([string] $FileName, $Value)
    $target = Join-Path $profileDir $FileName
    if ($profileCreated -or -not (Test-Path -LiteralPath $target)) {
        $json = ConvertTo-Json -InputObject $Value -Depth 40
        [System.IO.File]::WriteAllText($target, $json + [Environment]::NewLine,
            [System.Text.UTF8Encoding]::new($false))
    }
}

function Initialize-CodeStartupDimensions {
    $target = Join-Path $UserDataDir "User\settings.json"
    [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
    $existing = [IO.File]::Exists($target)
    $original = if ($existing) { [IO.File]::ReadAllText($target) } else { '{}' }
    if ($original -match '"window\.newWindowDimensions"\s*:') { return }
    $trivia = '(?:\s|//[^\r\n]*|/\*[\s\S]*?\*/)*'
    $open = [regex]::Match($original, '\A' + $trivia + '\{')
    if (-not $open.Success) { return }
    $tail = $original.Substring($open.Length)
    $comma = if ($tail -match ('\A' + $trivia + '\}')) { '' } else { ',' }
    $updated = $open.Value + "`r`n    `"window.newWindowDimensions`": `"maximized`"$comma`r`n" + $tail
    $temporary = "$target.$PID.startup.tmp"
    try {
        [IO.File]::WriteAllText($temporary, $updated, [Text.UTF8Encoding]::new($false))
        if ($existing) {
            if ([IO.File]::ReadAllText($target) -ceq $original) {
                [IO.File]::Replace($temporary, $target, [NullString]::Value)
            }
        } elseif (-not [IO.File]::Exists($target)) {
            [IO.File]::Move($temporary, $target)
        }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Update-TranscriberTypingGuards {
    $target = Join-Path $profileDir "keybindings.json"
    $text = [IO.File]::ReadAllText($target)
    $leadingTrivia = '(?:\s|//[^\r\n]*|/\*[\s\S]*?\*/)*'
    $open = [regex]::Match($text, '\A' + $leadingTrivia + '\[')
    if (-not $open.Success) { throw "В keybindings.json профиля Transcriber ожидался список сочетаний." }

    $startMarker = '  // TypeMate: начало защиты набора'
    $endMarker = '  // TypeMate: конец защиты набора'
    $managedPattern = '(?s)\A\r?\n' + [regex]::Escape($startMarker) + '\r?\n.*?\r?\n' + [regex]::Escape($endMarker) + '\r?\n'
    $tail = $text.Substring($open.Length) -replace $managedPattern, ''
    $hasExistingRules = $tail -notmatch ('\A' + $leadingTrivia + '\]')
    $when = 'isWindows && editorTextFocus && editorLangId == plaintext && config.typemate.transcriberKeyGuardEnabled'
    $lines = @(
        foreach ($key in $profile.typingGuards.blocked) {
            '  ' + (ConvertTo-Json -Compress -InputObject ([ordered]@{ key = $key; command = ''; when = $when }))
        }
        foreach ($key in $profile.typingGuards.requiresSelection) {
            '  ' + (ConvertTo-Json -Compress -InputObject ([ordered]@{ key = $key; command = ''; when = "$when && !editorHasSelection" }))
        }
    )
    $newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $bindings = $lines -join (',' + $newline)
    if ($hasExistingRules) { $bindings += ',' }
    # Put the managed rules first so assignments the user made later can still win.
    $updated = $open.Value + (@('', $startMarker, $bindings, $endMarker, '') -join $newline) + $tail
    if ($updated -ceq $text) { return }
    $temporary = "$target.$PID.tmp"
    try {
        [IO.File]::WriteAllText($temporary, $updated, [Text.UTF8Encoding]::new($false))
        if ([IO.File]::ReadAllText($target) -cne $text) { throw "VS Code изменил keybindings.json во время установки. Запустите установку ещё раз." }
        [IO.File]::Replace($temporary, $target, [NullString]::Value)
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
    }
}

Initialize-CodeStartupDimensions
$profileDir = Get-TranscriberProfileDir
$profileCreated = -not $profileDir
if ($profileCreated) {
    Invoke-CodeCli -UseDefaultProfile -Arguments @("--install-extension", "ms-ceintl.vscode-language-pack-ru") | Write-Host
    $editorRoot = Split-Path -Parent (Split-Path -Parent $CodeCli)
    $editor = Join-Path $editorRoot "Code.exe"
    $launch = @("--user-data-dir", ('"' + $UserDataDir + '"'), "--profile", $profile.name,
        "--locale", "ru", "--new-window", "--skip-welcome", "--skip-release-notes")
    if ($ExtensionsDir) { $launch += @("--extensions-dir", ('"' + $ExtensionsDir + '"')) }
    Start-Process -FilePath $editor -ArgumentList $launch -WindowStyle Hidden | Out-Null
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        Start-Sleep -Milliseconds 350
        $profileDir = Get-TranscriberProfileDir
    } until ($profileDir -or [DateTime]::UtcNow -ge $deadline)
    if (-not $profileDir) { throw "VS Code не создал профиль Transcriber. Если редактор показал запрос, ответьте на него и повторите установку." }
}
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
Initialize-ProfileResource -FileName "settings.json" -Value $profile.settings
Initialize-ProfileResource -FileName "keybindings.json" -Value $profile.keybindings
if ($profile.PSObject.Properties["typingGuards"]) { Update-TranscriberTypingGuards }

$current = Get-ProfileExtensions
Invoke-CodeCli -Arguments @("--install-extension", $VsixPath, "--force") | Write-Host
$required = @{ "typemate.typemate-vscode" = "" }
foreach ($extension in $profile.extensions) {
    $id, $version = $extension -split '@', 2
    $required[$id] = if ($profileCreated) { $version } else { "" }
    $existing = $current[$id]
    if ($existing -and $existing.HasFiles -and (-not $required[$id] -or $existing.Version -eq $version)) { continue }
    try {
        if ($existing -and -not $existing.HasFiles) {
            Invoke-CodeCli -Arguments @("--uninstall-extension", $id) | Write-Host
        }
        Invoke-CodeCli -Arguments @("--install-extension", $extension, "--force") | Write-Host
    }
    catch { Write-Warning $_.Exception.Message }
}

$working = Get-ProfileExtensions
$missing = @($required.Keys | Where-Object { -not $working[$_] -or -not $working[$_].HasFiles -or
    ($required[$_] -and $working[$_].Version -ne $required[$_]) })
if ($missing.Count) {
    throw "В профиле Transcriber не установились расширения $($missing -join ', '). Проверьте интернет и запустите Install-TypeMate.cmd ещё раз."
}

foreach ($id in @("noorashuvo.simple-coding-time-tracker", "alexandretoubiana.vscode-world-clock", "taptic.live-word-count")) {
    if ($working.ContainsKey($id)) {
        Invoke-CodeCli -Arguments @("--uninstall-extension", $id) | Write-Host
        $current.Remove($id)
    }
}

if ($CleanExisting) {
    foreach ($extension in $current.Keys) {
        if ($current[$extension].HasFiles -and -not $required.ContainsKey($extension)) {
            Invoke-CodeCli -Arguments @("--uninstall-extension", $extension) | Write-Host
        }
    }
}
Write-Host "Профиль Transcriber готов."
