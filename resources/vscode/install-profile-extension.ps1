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
        "typemate.inlineAutocompleteEnabled" = $true
        "typemate.minAutocompletePrefixLength" = 1
        "typemate.hotstringHintStatusBarEnabled" = $true
        "typemate.hotstringHintEditorBadgeEnabled" = $false
        "typemate.hotstringHintMinPrefixLength" = 2
        "typemate.sageModelId" = "ai-forever/sage-fredt5-distilled-95m"
        "typemate.sageCheckScope" = "speakerTurn"
        "typemate.sageBatchSize" = 2
        "typemate.centeredLayoutOnStartup" = $true
        "typemate.doubleSpaceCommaEnabled" = $true
        # Keep the inline renderer on for TypeMate SRT ghosts. Competing built-in
        # document/NES providers stay off below; word-based suggest is off.
        "editor.inlineSuggest.enabled" = $true
        "editor.inlineSuggest.showToolbar" = "never"
        "editor.inlineSuggest.suppressSuggestions" = $true
        "editor.inlineSuggest.edits.enabled" = $false
        # Mute VS Code accessibility beeps that fire on every TypeMate ghost.
        "editor.accessibilitySupport" = "off"
        "accessibility.signalOptions.volume" = 0
        "accessibility.signals.lineHasInlineSuggestion" = [ordered]@{
            sound = "off"
        }
        # Kill VS Code built-in AI / NES document ghosts. TypeMate keeps its own
        # one-word InlineCompletionItemProvider for SRT offers.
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
        "inlineChat.lineNaturalLanguageHint" = $false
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

function Get-TypeMateExtensionUserSettingKeys {
    @(
        "typemate.inlineAutocompleteEnabled",
        "typemate.minAutocompletePrefixLength",
        "typemate.hotstringHintStatusBarEnabled",
        "typemate.hotstringHintEditorBadgeEnabled",
        "typemate.hotstringHintMinPrefixLength",
        "typemate.hotstringHintBadgeMaxMatches",
        "typemate.sageModelId",
        "typemate.sageCheckScope",
        "typemate.sageBatchSize",
        "typemate.centeredLayoutOnStartup",
        "typemate.expandParticipantDigitsOnBlankLine",
        "typemate.expandSpeakerRolesOnBlankLine",
        "typemate.russianQuoteCorrectionEnabled",
        "typemate.emDashCorrectionEnabled",
        "typemate.typingPunctuationEnabled",
        "typemate.hyphenCorrectionEnabled",
        "typemate.sageCorrectionEnabled",
        "typemate.paragraphPunctuationCheckEnabled",
        "typemate.workbenchNavMenuEnabled",
        "typemate.formatAdjacentTimecodes",
        "typemate.doubleSpaceCommaEnabled",
        "typemate.capitalizationCorrectionEnabled",
        "typemate.capitalizationCorrectionNamesEnabled",
        "typemate.capitalizationCorrectionSentenceStartsEnabled",
        "typemate.capitalizationCorrectionTwoInitialCapsEnabled",
        "typemate.capitalizationCorrectionApostropheCapsEnabled",
        "typemate.capitalizationCorrectionTrailingUppercaseBeforeCommaEnabled",
        "typemate.capitalizationExceptions",
        "typemate.repeatedWordHighlightEnabled",
        "typemate.repeatedWordIgnorePairs",
        "typemate.sageCorrectionIgnoreWords",
        "typemate.problemStatusBarEnabled",
        "typemate.timecodeHighlightEnabled",
        "typemate.speakerLabelHighlightEnabled",
        "typemate.duplicateSpeakerHighlightEnabled",
        "typemate.staffSpeakerLabelColor",
        "typemate.respondentSpeakerLabelColor",
        "typemate.timecodeHighlightColor",
        "typemate.duplicateSpeakerParagraphFillColor"
    )
}

function Remove-TypeMateTopLevelSetting {
    param(
        [string] $Content,
        [string] $Key
    )

    $escapedKey = [regex]::Escape($Key)
    $pattern = '(?ms)^ {4}"' + $escapedKey + '"\s*:\s*(?:"(?:\\.|[^"\\])*"|true|false|null|-?\d+(?:\.\d+)?|\[[^\[\]]*?\]|\{(?:[^{}]|\{[^{}]*\})*?\})\s*,?\r?\n'
    return [regex]::Replace($Content, $pattern, "")
}

function Remove-TypeMateManagedBlock {
    param(
        [string] $Content,
        [string] $Name
    )

    $openMarker = [regex]::Escape("// <$Name>")
    $closeMarker = [regex]::Escape("// </$Name>")
    $content = [regex]::Replace($Content, "(?ms)^\s*,\s*\r?\n(?=\s*$openMarker)", "")
    $pattern = "(?ms)^\s*$openMarker.*?^\s*$closeMarker\s*,?\s*\r?\n?"
    return [regex]::Replace($content, $pattern, "")
}

function Get-TypeMateLastJsonCSignificantChar {
    param([string] $Content)

    $inString = $false
    $escaped = $false
    $inLineComment = $false
    $inBlockComment = $false
    $last = ""

    for ($index = 0; $index -lt $Content.Length; $index += 1) {
        $char = [string] $Content[$index]
        $next = if ($index + 1 -lt $Content.Length) { [string] $Content[$index + 1] } else { "" }

        if ($inLineComment) {
            if ($char -eq "`n") {
                $inLineComment = $false
            }
            continue
        }

        if ($inBlockComment) {
            if ($char -eq "*" -and $next -eq "/") {
                $inBlockComment = $false
                $index += 1
            }
            continue
        }

        if ($inString) {
            if ($escaped) {
                $escaped = $false
                continue
            }
            if ($char -eq "\") {
                $escaped = $true
                continue
            }
            if ($char -eq "`"") {
                $inString = $false
                $last = "`""
            }
            continue
        }

        if ($char -eq "/" -and $next -eq "/") {
            $inLineComment = $true
            $index += 1
            continue
        }

        if ($char -eq "/" -and $next -eq "*") {
            $inBlockComment = $true
            $index += 1
            continue
        }

        if ($char -eq "`"") {
            $inString = $true
            continue
        }

        if (-not [char]::IsWhiteSpace($Content[$index])) {
            $last = $char
        }
    }

    return $last
}

function Test-TypeMateNeedsTopLevelComma {
    param([string] $Prefix)

    $last = Get-TypeMateLastJsonCSignificantChar -Content $Prefix
    return $last -ne "" -and $last -ne "{" -and $last -ne ","
}

function New-TypeMatePerformanceSettingsBlock {
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("    // <TypeMatePerformanceSettings>")
    $lines.Add("    // Managed by TypeMate for the transcription profile: lower latency while typing.")

    foreach ($entry in (Get-TypeMatePerformanceSettings).GetEnumerator()) {
        # -InputObject keeps single-element arrays intact.
        $json = ConvertTo-Json -InputObject $entry.Value -Depth 20 -Compress
        $lines.Add("    `"$($entry.Key)`": $json,")
    }

    $lines.Add("    // </TypeMatePerformanceSettings>")
    return ($lines -join [Environment]::NewLine)
}

function New-TypeMateExtensionUserSettingsBlock {
    param([Parameter(Mandatory)] $Settings)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("    // <TypeMateExtensionUserSettings>")
    $lines.Add("    // Managed by TypeMate dashboard for typemate-vscode.")

    $properties = @($Settings.PSObject.Properties)
    for ($index = 0; $index -lt $properties.Count; $index += 1) {
        $property = $properties[$index]
        $json = ConvertTo-Json -InputObject $property.Value -Depth 20 -Compress
        $lines.Add("    `"$($property.Name)`": $json,")
    }

    $lines.Add("    // </TypeMateExtensionUserSettings>")
    return ($lines -join [Environment]::NewLine)
}

function Merge-TypeMateExtensionUserSettingsIntoFile {
    param(
        [Parameter(Mandatory)][string] $SettingsJson,
        [Parameter(Mandatory)] $Settings
    )

    $settingsDir = Split-Path -Parent $SettingsJson
    New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null

    if (Test-Path -LiteralPath $SettingsJson) {
        $content = Get-Content -Raw -Encoding UTF8 -LiteralPath $SettingsJson
        $backup = "$SettingsJson.typemate-extension.bak"
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $SettingsJson -Destination $backup -Force
        }
    } else {
        $content = "{`r`n}"
    }

    $content = Remove-TypeMateManagedBlock -Content $content -Name "TypeMateExtensionUserSettings"
    foreach ($key in (Get-TypeMateExtensionUserSettingKeys)) {
        $content = Remove-TypeMateTopLevelSetting -Content $content -Key $key
    }

    $insertAt = $content.LastIndexOf("}")
    if ($insertAt -lt 0) {
        Write-Warning "Skipping invalid VS Code settings file: $SettingsJson"
        return $false
    }

    $prefix = $content.Substring(0, $insertAt).TrimEnd()
    $suffix = $content.Substring($insertAt)
    $separator = if (Test-TypeMateNeedsTopLevelComma -Prefix $prefix) { "," + [Environment]::NewLine } else { [Environment]::NewLine }
    $updated = $prefix + $separator + (New-TypeMateExtensionUserSettingsBlock -Settings $Settings) + [Environment]::NewLine + $suffix

    if ($updated -eq (Get-Content -Raw -Encoding UTF8 -LiteralPath $SettingsJson -ErrorAction SilentlyContinue)) {
        return $false
    }

    $tempPath = "$SettingsJson.tmp"
    Set-Content -LiteralPath $tempPath -Value $updated -Encoding UTF8
    Move-Item -LiteralPath $tempPath -Destination $SettingsJson -Force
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

function Merge-TypeMateExtensionUserSettingsIntoTargets {
    param([Parameter(Mandatory)] $Settings)

    $changedTargets = @()
    foreach ($target in @(Get-VSCodeSettingsTargets)) {
        if (Merge-TypeMateExtensionUserSettingsIntoFile -SettingsJson $target.Path -Settings $Settings) {
            $changedTargets += $target.Name
        }
    }

    return $changedTargets
}

function Merge-TypeMatePerformanceSettingsIntoFile {
    param([Parameter(Mandatory)][string] $SettingsJson)

    $settingsDir = Split-Path -Parent $SettingsJson
    New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null

    if (Test-Path -LiteralPath $SettingsJson) {
        $content = Get-Content -Raw -Encoding UTF8 -LiteralPath $SettingsJson
        $backup = "$SettingsJson.typemate-performance.bak"
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $SettingsJson -Destination $backup -Force
        }
    } else {
        $content = "{`r`n}"
    }

    # Legacy block killed all inline ghosts, including TypeMate one-word SRT offers.
    $content = Remove-TypeMateManagedBlock -Content $content -Name "TypeMateInlineSuggestDisabled"
    $content = Remove-TypeMateManagedBlock -Content $content -Name "TypeMatePerformanceSettings"
    foreach ($key in (Get-TypeMatePerformanceSettings).Keys) {
        $content = Remove-TypeMateTopLevelSetting -Content $content -Key $key
    }
    foreach ($key in (Get-TypeMateLegacyPerformanceSettingKeys)) {
        $content = Remove-TypeMateTopLevelSetting -Content $content -Key $key
    }

    $insertAt = $content.LastIndexOf("}")
    if ($insertAt -lt 0) {
        Write-Warning "Skipping invalid settings file: $SettingsJson"
        return $false
    }

    $prefix = $content.Substring(0, $insertAt).TrimEnd()
    $suffix = $content.Substring($insertAt)
    $separator = if (Test-TypeMateNeedsTopLevelComma -Prefix $prefix) { "," + [Environment]::NewLine } else { [Environment]::NewLine }
    $updated = $prefix + $separator + (New-TypeMatePerformanceSettingsBlock) + [Environment]::NewLine + $suffix

    if ($updated -eq (Get-Content -Raw -Encoding UTF8 -LiteralPath $SettingsJson -ErrorAction SilentlyContinue)) {
        return $false
    }

    $tempPath = "$SettingsJson.tmp"
    Set-Content -LiteralPath $tempPath -Value $updated -Encoding UTF8
    Move-Item -LiteralPath $tempPath -Destination $SettingsJson -Force
    return $true
}

function Merge-TypeMatePerformanceSettingsIntoTargets {
    $changed = @()
    foreach ($target in @(Get-VSCodeSettingsTargets)) {
        if (Merge-TypeMatePerformanceSettingsIntoFile -SettingsJson $target.Path) {
            $changed += $target.Name
        }
    }
    return $changed
}

$userSettings = Get-TypeMateExtensionUserSettings
if ($OnlyUserSettings) {
    if ($null -eq $userSettings) {
        throw "No VS Code user settings were provided."
    }

    $performanceTargets = @(Merge-TypeMatePerformanceSettingsIntoTargets)
    $changedTargets = @(Merge-TypeMateExtensionUserSettingsIntoTargets -Settings $userSettings)
    if ($performanceTargets.Count -gt 0) {
        Write-Host "Applied TypeMate performance settings in: $($performanceTargets -join ', ')"
    }
    if ($changedTargets.Count -gt 0) {
        Write-Host "Applied TypeMate VS Code settings in: $($changedTargets -join ', ')"
    }
    if ($performanceTargets.Count -eq 0 -and $changedTargets.Count -eq 0) {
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

$tunedTargets = @(Merge-TypeMatePerformanceSettingsIntoTargets)

$userSettingsTargets = @()
if ($null -ne $userSettings) {
    $userSettingsTargets = @(Merge-TypeMateExtensionUserSettingsIntoTargets -Settings $userSettings)
}

if ($installedProfiles.Count -gt 0) {
    Write-Host "Enabled in editor profiles: $($installedProfiles -join ', ')"
}
if ($tunedTargets.Count -gt 0) {
    Write-Host "Applied TypeMate performance settings in: $($tunedTargets -join ', ')"
}
if ($userSettingsTargets.Count -gt 0) {
    Write-Host "Applied TypeMate extension settings in: $($userSettingsTargets -join ', ')"
}
