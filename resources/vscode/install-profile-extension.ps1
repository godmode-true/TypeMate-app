param(
    [Parameter(Mandatory = $true)]
    [string] $ExtensionDir,

    [Parameter(Mandatory = $true)]
    [string] $ExtensionId,

    [Parameter(Mandatory = $true)]
    [string] $Version,

    [string] $UserSettingsJson = "",

    [string] $UserSettingsJsonPath = "",

    [switch] $OnlyUserSettings
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Get-VSCodeProfiles {
    $storagePath = Join-Path $env:APPDATA "Code\User\globalStorage\storage.json"
    if (-not (Test-Path -LiteralPath $storagePath)) {
        return @()
    }

    try {
        $storage = Get-Content -Raw -Encoding UTF8 -LiteralPath $storagePath | ConvertFrom-Json
    } catch {
        Write-Warning "Cannot parse VS Code storage.json: $($_.Exception.Message)"
        return @()
    }

    if (-not (Get-Member -InputObject $storage -Name "userDataProfiles" -MemberType NoteProperty)) {
        return @()
    }

    return @($storage.userDataProfiles) |
        Where-Object { $_.name -and $_.location -match '^[A-Za-z0-9_-]+$' } |
        ForEach-Object {
            [pscustomobject]@{
                Name = [string] $_.name
                Location = [string] $_.location
            }
        } |
        Select-Object -Unique Name, Location
}

$profiles = @(Get-VSCodeProfiles)
$managedProfile = $profiles | Where-Object Name -CEQ "Transcriber" | Select-Object -First 1
if (-not $managedProfile) {
    # Earlier builds used the name TypeMate for the dedicated profile.
    $managedProfile = $profiles | Where-Object Name -CEQ "TypeMate" | Select-Object -First 1
}

function Get-VSCodeSettingsTargets {
    if (-not $managedProfile) { return }
    $profileDir = Join-Path $env:APPDATA "Code\User\profiles\$($managedProfile.Location)"
    if (Test-Path -LiteralPath $profileDir -PathType Container) {
        [pscustomobject]@{ Name = "VS Code $($managedProfile.Name)"; Path = Join-Path $profileDir "settings.json" }
    }
}

function New-ProfileExtensionEntry {
    param(
        [string] $ExtensionDir,
        [string] $ExtensionId,
        [string] $Version
    )

    $fullPath = [System.IO.Path]::GetFullPath($ExtensionDir)
    $uri = ([System.Uri] $fullPath).AbsoluteUri
    $relativeLocation = Split-Path -Leaf $fullPath

    return [ordered]@{
        identifier = [ordered]@{
            id = $ExtensionId
        }
        version = $Version
        location = [ordered]@{
            '$mid' = 1
            fsPath = $fullPath
            _sep = 1
            external = $uri
            path = "/" + ($fullPath -replace '\\', '/')
            scheme = "file"
        }
        relativeLocation = $relativeLocation
        metadata = [ordered]@{
            isApplicationScoped = $false
            isMachineScoped = $false
            isBuiltin = $false
            installedTimestamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            pinned = $true
            source = "vsix"
        }
    }
}

function Merge-ExtensionIntoProfile {
    param(
        [string] $ProfileLocation,
        $Entry,
        [string] $ExtensionId,
        [string[]] $RetiredExtensionIds = @(),
        [switch] $AllowNewInstall
    )

    $profileDir = Join-Path $env:APPDATA "Code\User\profiles\$ProfileLocation"
    $extensionsJson = Join-Path $profileDir "extensions.json"
    if (-not (Test-Path -LiteralPath $profileDir)) {
        return $false
    }

    $existing = @()
    if (Test-Path -LiteralPath $extensionsJson) {
        try {
            $parsed = Get-Content -Raw -Encoding UTF8 -LiteralPath $extensionsJson | ConvertFrom-Json
            $existing = if ($parsed -is [array]) { $parsed } else { @($parsed) }
        } catch {
            Write-Warning "Skipping invalid profile extensions file: $extensionsJson"
            return $false
        }

    }

    $previous = @($existing | Where-Object { $_ -and $_.identifier -and $_.identifier.id -eq $ExtensionId })
    if (-not $AllowNewInstall -and $previous.Count -eq 0) { return $false }
    $retired = @($existing | Where-Object { $_ -and $_.identifier -and $_.identifier.id -in $RetiredExtensionIds })
    if ($retired.Count -eq 0 -and $previous.Count -eq 1 -and $previous[0].PSObject.Properties["relativeLocation"] -and
        $previous[0].version -eq $Entry.version -and
        $previous[0].relativeLocation -eq $Entry.relativeLocation) { return $false }

    $backup = "$extensionsJson.typemate-merge.bak"
    if ((Test-Path -LiteralPath $extensionsJson) -and -not (Test-Path -LiteralPath $backup)) {
        Copy-Item -LiteralPath $extensionsJson -Destination $backup -Force
    }

    $merged = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @($existing)) {
        if ($null -eq $item -or $null -eq $item.identifier -or
            [string]$item.identifier.id -eq $ExtensionId -or $item.identifier.id -in $RetiredExtensionIds) {
            continue
        }
        $merged.Add($item)
    }
    $merged.Add([pscustomobject]$Entry)

    # Pipeline ConvertTo-Json unwraps arrays and can drop/corrupt profile entries.
    $json = ConvertTo-Json -InputObject @($merged.ToArray()) -Depth 20
    $tempPath = "$extensionsJson.tmp"
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($tempPath, $json + [Environment]::NewLine, $utf8NoBom)

    try {
        $null = Get-Content -Raw -Encoding UTF8 -LiteralPath $tempPath | ConvertFrom-Json
        $parsedCount = @((Get-Content -Raw -Encoding UTF8 -LiteralPath $tempPath | ConvertFrom-Json)).Count
        if ($parsedCount -lt $merged.Count) {
            throw "Serialized profile extensions count mismatch ($parsedCount -lt $($merged.Count))."
        }
    } catch {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        throw "Refusing to write invalid profile extensions JSON: $extensionsJson. $($_.Exception.Message)"
    }

    Move-Item -LiteralPath $tempPath -Destination $extensionsJson -Force
    return $true
}

function Get-TypeMatePerformanceSettings {
    [ordered]@{
        # Keep VS Code's inline renderer available for TypeMate.
        "editor.inlineSuggest.enabled" = $true
        "editor.inlineSuggest.showToolbar" = "never"
        "editor.inlineSuggest.suppressSuggestions" = $true
        # Mute VS Code accessibility beeps that fire on every TypeMate ghost.
        "accessibility.signalOptions.volume" = 0
        "accessibility.signals.lineHasInlineSuggestion" = [ordered]@{
            sound = "off"
        }
        # Disable the built-in AI providers without disabling TypeMate.
        "chat.disableAIFeatures" = $true
        "editor.inlineSuggest.syntaxHighlightingEnabled" = $false
        "editor.wordWrap" = "on"
        "editor.wrappingIndent" = "same"
        "editor.wrappingStrategy" = "advanced"
        "editor.scrollBeyondLastColumn" = 0
        "editor.scrollbar.horizontal" = "hidden"
        "editor.scrollbar.horizontalScrollbarSize" = 0
        "editor.scrollbar.ignoreHorizontalScrollbarInContentHeight" = $true
        "editor.quickSuggestions" = [ordered]@{
            comments = $false
            other = $false
            strings = $false
        }
        "editor.suggestOnTriggerCharacters" = $false
        "editor.suggest.preview" = $false
        "editor.suggest.showWords" = $false
        "editor.suggest.localityBonus" = $false
        "editor.suggest.selectionMode" = "never"
        "editor.snippetSuggestions" = "none"
        "editor.acceptSuggestionOnCommitCharacter" = $false
        "editor.acceptSuggestionOnEnter" = "off"
        "editor.tabCompletion" = "off"
        "editor.wordBasedSuggestions" = "off"
        "editor.parameterHints.enabled" = $false
        "editor.hover.delay" = 120
        "editor.codeLens" = $false
        "editor.inlayHints.enabled" = "off"
        "editor.lightbulb.enabled" = "off"
        "editor.selectionHighlight" = $false
        "editor.occurrencesHighlight" = "off"
        "editor.matchBrackets" = "never"
        "editor.bracketPairColorization.enabled" = $false
        "editor.guides.bracketPairs" = $false
        "editor.guides.highlightActiveBracketPair" = $false
        "editor.minimap.enabled" = $true
        "editor.renderWhitespace" = "none"
        "editor.renderLineHighlight" = "none"
        "editor.fontSize" = 22
        "editor.cursorSmoothCaretAnimation" = "off"
        "editor.smoothScrolling" = $false
        "editor.stickyScroll.enabled" = $false
        "editor.links" = $false
        "editor.colorDecorators" = $false
        "editor.semanticHighlighting.enabled" = $false
        "editor.unicodeHighlight.ambiguousCharacters" = $false
        "editor.unicodeHighlight.invisibleCharacters" = $false
        "workbench.editor.centeredLayoutAutoResize" = $true
        "workbench.editor.centeredLayoutFixedWidth" = $false
        "workbench.list.smoothScrolling" = $false
        "workbench.reduceMotion" = "on"
    }
}

function Get-TypeMateLegacyPerformanceSettingKeys {
    @(
        "editor.wordWrapColumn",
        "editor.quickSuggestionsDelay",
        "editor.wordBasedSuggestionsMode",
        "editor.screenReaderAnnounceInlineSuggestion",
        "audioCues.volume",
        "audioCues.lineHasInlineSuggestion",
        "world-clock.position",
        "world-clock.priority",
        "world-clock.is24Hour",
        "world-clock.displaySeconds",
        "world-clock.displayClockTitle",
        "world-clock.timezones",
        "github.copilot.enable",
        "github.copilot.editor.enableAutoCompletions",
        "github.copilot.inlineSuggest.enable",
        "github.copilot.nextEditSuggestions.enabled",
        "github.copilot.nextEditSuggestions.fixes",
        "github.copilot.renameSuggestions.triggerAutomatically",
        "cursor.general.enableTab",
        "cursor.cpp.disabled",
        "cursor.cpp.disabledLanguages"
    )
}

function Remove-TypeMateBlockMarkers {
    param(
        [string] $Content,
        [string] $Name
    )

    $openMarker = [regex]::Escape("// <$Name>")
    $closeMarker = [regex]::Escape("// </$Name>")
    $content = [regex]::Replace($Content, "(?ms)^\s*,\s*\r?\n(?=\s*$openMarker)", "")
    # VS Code may append unrelated properties BEFORE the closing comment. Unwrap
    # the block and let the JSONC key filter below remove only our own values.
    $header = "(?m)^[ \t]*$openMarker[ \t]*\r?\n(?:[ \t]*// Managed by TypeMate[^\r\n]*\r?\n)?"
    $pattern = $header + "(?<body>[\s\S]*?)^[ \t]*$closeMarker[ \t]*,?[ \t]*(?:\r?\n|$)"
    return [regex]::Replace($content, $pattern, [Text.RegularExpressions.MatchEvaluator]{
        param($block)
        $body = $block.Groups['body'].Value
        if ($Name -eq "TypeMatePerformanceSettings") {
            # Retire settings generated only by older blocks. User preferences
            # outside that block must not be treated as managed profile keys.
            $body = $body -replace '(?m)^    "(?:editor\.hover\.enabled": true|editor\.accessibilitySupport": "off"),\r?\n', ''
        }
        return $body
    })
}

function Merge-TypeMateSettingsIntoFile {
    param([string] $SettingsJson, $Settings)

    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($SettingsJson)) | Out-Null
    $existing = [IO.File]::Exists($SettingsJson)
    $original = if ($existing) { [IO.File]::ReadAllText($SettingsJson) } else { '{}' }
    $newline = if ($original.Contains("`n") -and -not $original.Contains("`r`n")) { "`n" } else { "`r`n" }
    $indent = [regex]::Match($original, '(?m)^([ \t]+)"').Groups[1].Value
    if (-not $indent) { $indent = "    " }
    $content = Remove-TypeMateBlockMarkers -Content $original -Name "TypeMatePerformanceSettings"
    $content = Remove-TypeMateBlockMarkers -Content $content -Name "TypeMateInlineSuggestDisabled"
    $performance = Get-TypeMatePerformanceSettings
    $keys = @($performance.Keys) + @(Get-TypeMateLegacyPerformanceSettingKeys)
    $backupSuffix = "typemate-performance"
    if ($null -ne $Settings) {
        # The dashboard owns only the keys it actually sends. Keep manual
        # settings (e.g. a custom Sage model) and values omitted by older apps.
        $content = Remove-TypeMateBlockMarkers -Content $content -Name "TypeMateExtensionUserSettings"
        $keys += @($Settings.PSObject.Properties | ForEach-Object { $_.Name })
        $backupSuffix = "typemate-extension"
    }

    # Only direct properties of the root object belong to TypeMate. JSONC
    # comments, nested editor overrides and delimiters inside strings are opaque.
    $managed = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($key in $keys) { [void]$managed.Add('"' + $key + '"') }
    $existingKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $tokens = @([regex]::Matches($content, '(?s)//[^\r\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}\[\]:,]|[^{}\[\]:,"/\s]+') |
        Where-Object { -not $_.Value.StartsWith('/') })
    if ($tokens.Count -lt 2 -or $tokens[0].Value -ne '{' -or $tokens[-1].Value -ne '}') {
        throw "Expected a JSON object in VS Code settings: $SettingsJson"
    }
    $depth = 1
    $removeFrom = -1
    $last = $tokens[0]
    $edits = [Collections.Generic.List[object]]::new()
    for ($i = 1; $i -lt $tokens.Count - 1; $i++) {
        $token = $tokens[$i]
        if ($depth -eq 1 -and $tokens[$i+1].Value -eq ':') {
            [void]$existingKeys.Add($token.Value)
            $retired = $token.Value -cin '"editor.inlineSuggest.edits.enabled"', '"inlineChat.lineNaturalLanguageHint"' -and
                $tokens[$i+2].Value -ceq 'false'
            if ($managed.Contains($token.Value) -or $retired) { $removeFrom = $token.Index }
        }
        if ($token.Value -in '{', '[') { $depth++ }
        elseif ($token.Value -in '}', ']') { $depth-- }
        if ($depth -lt 1) { throw "Invalid VS Code settings: $SettingsJson" }
        if ($removeFrom -lt 0) {
            $last = $token
        } elseif ($depth -eq 1 -and ($token.Value -eq ',' -or $i -eq $tokens.Count - 2)) {
            $end = $token.Index + $token.Length
            # Consume a standalone generated line, keeping inline comments intact.
            $lineStart = $content.LastIndexOf([char]10, $removeFrom) + 1
            $lineEnd = $content.IndexOf([char]10, $end)
            if ($lineEnd -ge 0 -and
                [string]::IsNullOrWhiteSpace($content.Substring($lineStart, $removeFrom - $lineStart)) -and
                [string]::IsNullOrWhiteSpace($content.Substring($end, $lineEnd - $end))) {
                $removeFrom = $lineStart
                $end = $lineEnd + 1
            }
            $edits.Add(@($removeFrom, ($end - $removeFrom)))
            $removeFrom = -1
        }
    }
    if ($depth -ne 1) { throw "Unbalanced VS Code settings: $SettingsJson" }
    $prefix = $content.Substring(0, $tokens[-1].Index)
    if ($last.Value -notin '{', ',') {
        # A missing comma belongs directly after the value, before a trailing // comment.
        $prefix = $prefix.Insert($last.Index + $last.Length, ',')
    }
    for ($i = $edits.Count - 1; $i -ge 0; $i--) {
        $prefix = $prefix.Remove($edits[$i][0], $edits[$i][1])
    }
    # Assemble both blocks before the single atomic write. Keep performance
    # last so extension-only installs leave the dashboard block in place.
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add($prefix.TrimEnd())
    if ($null -ne $Settings) {
        $lines.Add("${indent}// <TypeMateExtensionUserSettings>")
        $lines.Add("${indent}// Managed by TypeMate dashboard for typemate-vscode.")
        foreach ($property in $Settings.PSObject.Properties) {
            $json = ConvertTo-Json -InputObject $property.Value -Depth 20 -Compress
            $lines.Add("${indent}`"$($property.Name)`": $json,")
        }
        $lines.Add("${indent}// </TypeMateExtensionUserSettings>")
    } else {
        # Only these standalone install defaults differ from the extension
        # manifest. Never reset a value already chosen in the profile.
        $template = Get-Content -LiteralPath (Join-Path $PSScriptRoot "transcriber-profile.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($key in "typemate.sageCheckScope", "typemate.sageBatchSize") {
            if (-not $existingKeys.Contains('"' + $key + '"')) {
                $json = ConvertTo-Json -InputObject $template.settings.$key -Compress
                $lines.Add("${indent}`"$key`": $json,")
            }
        }
    }
    $lines.Add("${indent}// <TypeMatePerformanceSettings>")
    $lines.Add("${indent}// Managed by TypeMate for the transcription profile: lower latency while typing.")
    foreach ($entry in $performance.GetEnumerator()) {
        $json = ConvertTo-Json -InputObject $entry.Value -Depth 20 -Compress
        $lines.Add("${indent}`"$($entry.Key)`": $json,")
    }
    $lines.Add("${indent}// </TypeMatePerformanceSettings>")
    $lines.Add($content.Substring($tokens[-1].Index).TrimEnd())
    $updated = ($lines -join $newline) + $newline
    if ($updated -ceq $original) { return $false }

    $temporary = "$SettingsJson.$PID.tmp"
    try {
        [IO.File]::WriteAllText($temporary, $updated, [Text.UTF8Encoding]::new($false))
        if ($existing) {
            if ([IO.File]::ReadAllText($SettingsJson) -cne $original) {
                throw "VS Code settings changed during sync: $SettingsJson"
            }
            $backup = "$SettingsJson.$backupSuffix.bak"
            if (-not [IO.File]::Exists($backup)) { [IO.File]::Copy($SettingsJson, $backup) }
            [IO.File]::Replace($temporary, $SettingsJson, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $SettingsJson)
        }
    } finally { [IO.File]::Delete($temporary) }
    return $true
}

function Get-TypeMateExtensionUserSettings {
    if (-not [string]::IsNullOrWhiteSpace($UserSettingsJsonPath)) {
        if (-not (Test-Path -LiteralPath $UserSettingsJsonPath)) {
            throw "VS Code user settings JSON was not found: $UserSettingsJsonPath"
        }

        $jsonText = Get-Content -Raw -Encoding UTF8 -LiteralPath $UserSettingsJsonPath
    } else {
        $jsonText = $UserSettingsJson
    }

    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        return $null
    }

    try {
        return $jsonText | ConvertFrom-Json
    } catch {
        throw "Cannot parse VS Code user settings JSON: $($_.Exception.Message)"
    }
}

function Merge-TypeMateSettingsIntoTargets {
    param($Settings)

    $changedTargets = @()
    foreach ($target in @(Get-VSCodeSettingsTargets)) {
        if (Merge-TypeMateSettingsIntoFile -SettingsJson $target.Path -Settings $Settings) {
            $changedTargets += $target.Name
        }
    }

    return $changedTargets
}

$userSettings = Get-TypeMateExtensionUserSettings
if ($OnlyUserSettings) {
    if ($null -eq $userSettings) {
        throw "No VS Code user settings were provided."
    }

    $changedTargets = @(Merge-TypeMateSettingsIntoTargets -Settings $userSettings)
    if ($changedTargets.Count -gt 0) {
        Write-Host "Applied TypeMate VS Code settings in: $($changedTargets -join ', ')"
    }
    if ($changedTargets.Count -eq 0) {
        Write-Host "TypeMate VS Code settings are already current."
    }
    return
}

if (-not (Test-Path -LiteralPath $ExtensionDir)) {
    throw "Extension directory not found: $ExtensionDir"
}

$entry = New-ProfileExtensionEntry -ExtensionDir $ExtensionDir -ExtensionId $ExtensionId -Version $Version
$installedProfiles = @()
foreach ($profile in $profiles) {
    $allowNewInstall = $managedProfile -and $profile.Location -eq $managedProfile.Location
    $retiredExtensionIds = @()
    if ($allowNewInstall) {
        $retiredExtensionIds = @("alexandretoubiana.vscode-world-clock", "taptic.live-word-count")
    }
    if (Merge-ExtensionIntoProfile -ProfileLocation $profile.Location -Entry $entry -ExtensionId $ExtensionId -RetiredExtensionIds $retiredExtensionIds -AllowNewInstall:$allowNewInstall) {
        $installedProfiles += "VS Code $($profile.Name)"
    }
}

$changedTargets = @(Merge-TypeMateSettingsIntoTargets -Settings $userSettings)

if ($installedProfiles.Count -gt 0) {
    Write-Host "Enabled in editor profiles: $($installedProfiles -join ', ')"
}
if ($changedTargets.Count -gt 0) {
    Write-Host "Applied TypeMate VS Code settings in: $($changedTargets -join ', ')"
}
