param(
    [Parameter(Mandatory)] [string] $CodeCli,
    [Parameter(Mandatory)] [string] $VsixPath,
    [Parameter(Mandatory)] [string] $ProfilePath,
    [string] $UserDataDir = (Join-Path $env:APPDATA "Code"),
    [string] $ExtensionsDir = "",
    [version] $ExtensionVersion,
    [switch] $CleanExisting,
    [switch] $ManagedRepair
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
if (-not (Test-Path -LiteralPath $CodeCli -PathType Leaf)) { throw "Не найден файл запуска Microsoft VS Code." }
$profile = Get-Content -LiteralPath $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($profile.name -cne "Transcriber") { throw "В комплекте повреждены данные профиля Transcriber. Распакуйте архив заново." }
$extensionsRoot = if ($ExtensionsDir) { $ExtensionsDir } else { Join-Path $env:USERPROFILE ".vscode\extensions" }
$vsixId = "typemate.typemate-vscode"

function Get-TranscriberProfileDir {
    $path = Join-Path $UserDataDir "User\globalStorage\storage.json"
    if (-not (Test-Path -LiteralPath $path)) { return "" }
    try { $storage = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "Не удалось прочитать список профилей VS Code. Повторите установку. $($_.Exception.Message)" }
    if ($null -eq $storage) { return "" }
    if (-not $storage.PSObject.Properties["userDataProfiles"]) { return "" }
    $entry = $storage.userDataProfiles | Where-Object { $_.name -ceq $profile.name } | Select-Object -First 1
    if ($null -eq $entry) { return "" }
    $name = Split-Path -Leaf ([string]$entry.location)
    if ($name -notmatch '^[A-Za-z0-9_-]+$') { throw "Не удалось найти папку профиля Transcriber в VS Code." }
    return Join-Path $UserDataDir "User\profiles\$name"
}

function Invoke-CodeCli {
    param([string[]] $Arguments)
    $codeArgs = @("--user-data-dir", $UserDataDir, "--profile", $profile.name)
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
        $requiredFiles = @("package.json")
        if ($id -eq $vsixId -and $ExtensionVersion -and [version]$version -eq $ExtensionVersion) {
            $requiredFiles += @("extension.js", "lib\document-decorations.js", "media\problem-review.js", "dictionaries\ru_RU.bin", "tenge.woff")
        }
        $installed[$id] = @{
            Version = $version
            HasFiles = [bool]($folders | Where-Object {
                $folder = $_.FullName
                -not ($requiredFiles | Where-Object { -not [IO.File]::Exists((Join-Path $folder $_)) })
            })
        }
    }
    return $installed
}

function Get-SettingsTokens([string] $Original, [string] $Target) {
    # Scan JSONC tokens so keys in comments, strings and nested objects are left alone.
    $tokens = @([regex]::Matches($original, '(?s)//[^\r\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}\[\]:,]|[^{}\[\]:,"/\s]+') |
        Where-Object { -not $_.Value.StartsWith('/') })
    if ($tokens.Count -lt 2 -or $tokens[0].Value -ne '{' -or $tokens[-1].Value -ne '}') {
        throw "В settings.json ожидался объект: $target"
    }
    return $tokens
}

function Write-ProfileFile([string] $Target, [string] $Updated, $Original) {
    $temporary = "$target.$PID.tmp"
    try {
        [IO.File]::WriteAllText($temporary, $updated, [Text.UTF8Encoding]::new($false))
        if ($null -ne $original) {
            if ([IO.File]::ReadAllText($target) -cne $original) { throw "VS Code изменил $target. Повторите настройку профиля." }
            [IO.File]::Replace($temporary, $target, [NullString]::Value)
        } else { [IO.File]::Move($temporary, $target) }
    } finally { [IO.File]::Delete($temporary) }
}

function Initialize-ProfileResource {
    param([string] $FileName, $Value)
    $target = Join-Path $profileDir $FileName
    $existing = [IO.File]::Exists($target)
    if ($existing -and -not $profileCreated) { return }

    $original = $null
    $json = $null
    if ($existing) {
        # A running editor can write initial settings before the profile appears in storage.json.
        $original = [IO.File]::ReadAllText($target)
        if ($FileName -eq "settings.json" -and $original.Trim()) {
            $tokens = @(Get-SettingsTokens $original $target)
            $depth = 0
            $keys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            for ($i = 0; $i -lt $tokens.Count - 1; $i++) {
                $token = $tokens[$i].Value
                if ($token -in '{', '[') { $depth++ }
                elseif ($token -in '}', ']') { $depth-- }
                elseif ($depth -eq 1 -and $tokens[$i + 1].Value -eq ':') { [void]$keys.Add($token) }
            }
            $missing = @(
                foreach ($item in $Value.PSObject.Properties) {
                    $key = ConvertTo-Json -Compress -InputObject $item.Name
                    if (-not $keys.Contains($key)) {
                        '    ' + $key + ': ' + (ConvertTo-Json -Compress -Depth 40 -InputObject $item.Value)
                    }
                }
            )
            if (-not $missing.Count) { return }
            $newline = [Environment]::NewLine
            $comma = if ($tokens[1].Value -eq '}') { '' } else { ',' }
            $json = $original.Insert($tokens[0].Index + 1, $newline + ($missing -join (',' + $newline)) + $comma + $newline)
        } elseif ($original -notmatch '^\s*(?:\[\s*\])?\s*$') {
            return
        }
    }
    if ($null -eq $json) {
        $json = (ConvertTo-Json -InputObject $Value -Depth 40) + [Environment]::NewLine
    }
    Write-ProfileFile $target $json $original
}

function Get-TranscriberTopPadding {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $height = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height
        if ($height -le 0) { return 16 }
        # Use the same work-area reserve as the VLC window. Leave room for the workbench chrome.
        $reservedHeight = [Math]::Min(176, [Math]::Floor($height / 2))
        $playerBottom = [Math]::Min($height - $reservedHeight, $height * 0.777 + 15)
        # VS Code limits editor.padding.top to 1000 pixels.
        return [Math]::Min(1000, [Math]::Max(16, [int][Math]::Floor($playerBottom - 30)))
    } catch {
        return 16
    }
}

function Remove-RetiredTranscriberSettings([string] $Target) {
    # Managed repairs skip profile initialization. Retire only the old root
    # defaults, preserving personal values, language overrides and comments.
    $original = [IO.File]::ReadAllText($Target)
    $updated = $original
    foreach ($key in '"editor.inlineSuggest.edits.enabled"', '"inlineChat.lineNaturalLanguageHint"') {
        if (-not $updated.Contains($key)) { continue }
        $tokens = @(Get-SettingsTokens $updated $Target)
        $depth = 1
        for ($i = 1; $i -lt $tokens.Count - 3; $i++) {
            $token = $tokens[$i]
            if ($token.Value -in '{', '[') { $depth++ }
            elseif ($token.Value -in '}', ']') { $depth-- }
            if ($depth -ne 1 -or $token.Value -cne $key -or $tokens[$i+1].Value -ne ':' -or
                $tokens[$i+2].Value -cne 'false' -or $tokens[$i+3].Value -notin ',', '}') { continue }

            $hasComma = $tokens[$i+3].Value -eq ','
            if ($hasComma) { $updated = $updated.Remove($tokens[$i+3].Index, 1) }
            $start = $token.Index
            $end = $tokens[$i+2].Index + $tokens[$i+2].Length
            $lineStart = $updated.LastIndexOf([char]10, $start) + 1
            $lineEnd = $updated.IndexOf([char]10, $end)
            if ($lineEnd -ge 0 -and -not $updated.Substring($lineStart, $start - $lineStart).Trim() -and
                -not $updated.Substring($end, $lineEnd - $end).Trim()) {
                $start = $lineStart
                $end = $lineEnd + 1
            }
            $updated = $updated.Remove($start, $end - $start)
            if (-not $hasComma -and $tokens[$i-1].Value -eq ',') {
                $updated = $updated.Remove($tokens[$i-1].Index, 1)
            }
            break
        }
    }
    if ($updated -cne $original) { Write-ProfileFile $Target $updated $original }
}

function Set-CodeSetting {
    param([string] $Target, [string] $Key, $Value, [string] $ReplaceValue = "")

    [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
    $existing = [IO.File]::Exists($target)
    $original = if ($existing) { [IO.File]::ReadAllText($target) } else { '{}' }
    $serialized = ConvertTo-Json -InputObject $Value -Compress
    $tokens = @(Get-SettingsTokens $original $target)
    $property = '"' + $Key + '"'
    $depth = 0
    $setting = $null
    for ($index = 0; $index -lt $tokens.Count; $index += 1) {
        $token = $tokens[$index].Value
        if ($token -in '{', '[') { $depth += 1 }
        elseif ($token -in '}', ']') { $depth -= 1 }
        elseif ($depth -eq 1 -and $token -ceq $property -and $index + 2 -lt $tokens.Count -and
            $tokens[$index + 1].Value -eq ':') {
            $setting = $tokens[$index + 2]
        }
    }
    if ($setting) {
        if ($setting.Value -ceq $serialized -or -not $ReplaceValue -or $setting.Value -cnotmatch $ReplaceValue) { return }
        $updated = $original.Remove($setting.Index, $setting.Length).Insert($setting.Index, $serialized)
    } else {
        if ($Key -like 'editor.*' -or $Key -eq 'workbench.colorTheme') { return }
        $at = $tokens[0].Index + 1
        $comma = if ($tokens[1].Value -eq '}') { '' } else { ',' }
        $newLine = [Environment]::NewLine
        $updated = $original.Insert($at, "$newLine    ${property}: $serialized$comma$newLine")
    }
    if (-not $existing) { $original = $null }
    Write-ProfileFile $target $updated $original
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
    Write-ProfileFile $target $updated $text
}

$profileDir = Get-TranscriberProfileDir
$profileCreated = -not $profileDir
$configureProfileDefaults = -not $ManagedRepair -or $profileCreated
if ($profileCreated) {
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
$padding = Get-TranscriberTopPadding
if ($profile.settings.PSObject.Properties["editor.padding.top"]) {
    $profile.settings."editor.padding.top" = $padding
}
Initialize-ProfileResource -FileName "settings.json" -Value $profile.settings
Initialize-ProfileResource -FileName "keybindings.json" -Value $profile.keybindings
if ($profile.PSObject.Properties["typingGuards"]) { Update-TranscriberTypingGuards }
$userSettings = Join-Path $UserDataDir "User\settings.json"
$transcriberSettings = Join-Path $profileDir "settings.json"
if (-not $profileCreated) { Remove-RetiredTranscriberSettings $transcriberSettings }
if ($configureProfileDefaults) {
    Set-CodeSetting -Target $userSettings -Key "window.newWindowDimensions" -Value "maximized"
    Set-CodeSetting -Target $transcriberSettings -Key "editor.padding.top" -Value $padding -ReplaceValue '^700$'
}

$current = Get-ProfileExtensions
$installed = $current[$vsixId]
if (-not $ManagedRepair -or -not $installed -or -not $installed.HasFiles -or
    ($ExtensionVersion -and [version]$installed.Version -lt $ExtensionVersion)) {
    Invoke-CodeCli -Arguments @("--install-extension", $VsixPath, "--force") | Write-Host
}
$required = @($vsixId)
if ($configureProfileDefaults) {
    foreach ($extension in $profile.extensions) {
        $id, $version = $extension -split '@', 2
        $required += $id
        $existing = $current[$id]
        if ($existing -and $existing.HasFiles) { continue }
        try {
            if ($existing) {
                Invoke-CodeCli -Arguments @("--uninstall-extension", $id) | Write-Host
            }
            Invoke-CodeCli -Arguments @("--install-extension", $extension, "--force") | Write-Host
        }
        catch { Write-Warning $_.Exception.Message }
    }
}

$working = Get-ProfileExtensions
if (-not $working[$vsixId] -or -not $working[$vsixId].HasFiles -or
    ($ExtensionVersion -and [version]$working[$vsixId].Version -lt $ExtensionVersion)) {
    throw "В профиле Transcriber не установилось расширение TypeMate."
}
if ($configureProfileDefaults) {
    $theme = $working["beardedbear.beardedtheme"]
    if ($theme -and $theme.HasFiles) {
        Set-CodeSetting -Target $transcriberSettings -Key "workbench.colorTheme" -Value "Bearded Theme Coffee" -ReplaceValue '^"Bearded Theme Black & Gold"$'
    }
    Set-CodeSetting -Target $userSettings -Key "window.newWindowProfile" -Value $profile.name -ReplaceValue '^(?:"(?:\\.|[^"\\])*"|null)$'
}

if (-not $ManagedRepair) {
    foreach ($id in @("noorashuvo.simple-coding-time-tracker", "alexandretoubiana.vscode-world-clock", "taptic.live-word-count")) {
        if ($working.ContainsKey($id)) {
            Invoke-CodeCli -Arguments @("--uninstall-extension", $id) | Write-Host
            $current.Remove($id)
        }
    }
}

if ($CleanExisting) {
    foreach ($extension in $current.Keys) {
        if ($current[$extension].HasFiles -and $extension -notin $required) {
            Invoke-CodeCli -Arguments @("--uninstall-extension", $extension) | Write-Host
        }
    }
}
Write-Host "Профиль Transcriber готов."
