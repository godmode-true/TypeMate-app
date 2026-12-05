param(
    [string] $Source,
    [string] $RulesSource,
    [string] $WordsOutput,
    [string] $RulesOutput,
    [string] $EngineOutput
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$takiAffix = [string] ([char]0x0442) + [char]0x0430 + [char]0x043A + [char]0x0438

if ([string]::IsNullOrWhiteSpace($Source)) {
    $Source = Join-Path $repoRoot "WORDS_WITH_HYPHENS.ahk"
}
if ([string]::IsNullOrWhiteSpace($RulesSource)) {
    $RulesSource = Join-Path $repoRoot "resources\hyphen_suffix_rules.source.json"
}
if ([string]::IsNullOrWhiteSpace($WordsOutput)) {
    $WordsOutput = Join-Path $repoRoot "resources\hyphen_words.tsv"
}
if ([string]::IsNullOrWhiteSpace($RulesOutput)) {
    $RulesOutput = Join-Path $repoRoot "resources\hyphen_suffix_rules.json"
}
if ([string]::IsNullOrWhiteSpace($EngineOutput)) {
    $EngineOutput = Join-Path $repoRoot "resources\hyphen_engine.json"
}
$InstantWordsOutput = Join-Path $repoRoot "resources\hyphen_instant_words.tsv"
$dictionaryPath = Join-Path $repoRoot "resources\russian_word_forms.txt"

if (-not (Test-Path -LiteralPath $Source)) {
    throw "Hyphen words source not found: $Source"
}
if (-not (Test-Path -LiteralPath $RulesSource)) {
    throw "Hyphen suffix rules source not found: $RulesSource"
}

function Add-PriorityShortcut {
    param(
        [System.Collections.Specialized.OrderedDictionary] $Target,
        [string] $Form,
        [string] $Affix,
        [string] $Shortcut
    )

    if ([string]::IsNullOrWhiteSpace($Form) -or [string]::IsNullOrWhiteSpace($Shortcut)) {
        return
    }
    if ($Affix -eq $script:takiAffix) {
        return
    }

    $trigger = "$Form$Shortcut"
    if (-not $Target.Contains($trigger)) {
        $Target[$trigger] = "$Form-$Affix"
    }
}

function Get-CompactHyphenText {
    param([string] $Text)
    return (($Text -replace '\s', '') -replace '-', '')
}

function Test-IsUnsafeTakiTrigger {
    param(
        [string] $Trigger,
        [string] $Replacement
    )

    $takiSuffix = "-" + $script:takiAffix
    if ([string]::IsNullOrWhiteSpace($Trigger) -or -not $Replacement.EndsWith($takiSuffix)) {
        return $false
    }

    return $Trigger -ne (Get-CompactHyphenText -Text $Replacement)
}

function Escape-JsonString {
    param([string] $Value)
    return ($Value -replace '\\', '\\\\' -replace '"', '\"')
}

function Read-JsonUtf8 {
    param([string] $Path)
    return [System.IO.File]::ReadAllText([System.IO.Path]::GetFullPath($Path), $utf8NoBom) | ConvertFrom-Json
}

function Get-RuleShortcuts {
    param($Rule)

    $shortcuts = @()
    $ruleProperties = @{}
    foreach ($property in $Rule.PSObject.Properties) {
        $ruleProperties[$property.Name] = $true
    }

    if ($ruleProperties.ContainsKey("shortcuts") -and $null -ne $Rule.shortcuts) {
        $shortcuts += @($Rule.shortcuts)
    }
    if ($ruleProperties.ContainsKey("shortcut") -and $Rule.shortcut -ne "") {
        $shortcuts += [string] $Rule.shortcut
    }

    return @($shortcuts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}

$suffixRuleGroups = @(Read-JsonUtf8 -Path $RulesSource)

$priorityShortcuts = [ordered]@{}
foreach ($group in $suffixRuleGroups) {
    foreach ($form in @($group.forms)) {
        foreach ($shortcut in Get-RuleShortcuts -Rule $group) {
            Add-PriorityShortcut -Target $priorityShortcuts -Form ([string] $form) -Affix ([string] $group.affix) -Shortcut ([string] $shortcut)
        }
    }
}

$words = [ordered]@{}
foreach ($entry in $priorityShortcuts.GetEnumerator()) {
    $words[$entry.Key] = $entry.Value
}

Get-Content -LiteralPath $Source -Encoding UTF8 | ForEach-Object {
    $line = $_.Trim()
    if ($line -eq "" -or $line.StartsWith(";") -or $line.StartsWith("#")) {
        return
    }

    if ($line -match "^:([^:]*):([^:]*)::(.+)$") {
        $options = $Matches[1]
        $trigger = $Matches[2]
        $replacement = $Matches[3]

        if ($trigger -eq "" -or $options.Contains("?") -or $words.Contains($trigger)) {
            return
        }
        if (Test-IsUnsafeTakiTrigger -Trigger $trigger -Replacement $replacement) {
            return
        }

        $words[$trigger] = $replacement
    }
}

function Get-OtInsteadOfToTypo {
    param(
        [string] $Trigger,
        [string] $Replacement
    )

    if ([string]::IsNullOrWhiteSpace($Trigger) -or [string]::IsNullOrWhiteSpace($Replacement)) {
        return ""
    }

    $toSuffix = [string] ([char]0x0442) + [char]0x043E
    $hyphenToSuffix = "-" + $toSuffix
    $otSuffix = [string] ([char]0x043E) + [char]0x0442
    # Cyrillic suffixes are built from char codes so this .ps1 stays ASCII-safe on Windows.

    if ($Trigger.Length -lt 3 -or -not $Trigger.EndsWith($toSuffix)) {
        return ""
    }
    if (-not $Replacement.EndsWith($hyphenToSuffix)) {
        return ""
    }

    $base = $Trigger.Substring(0, $Trigger.Length - 2)
    if ($base.Length -lt 1) {
        return ""
    }

    return "$base$otSuffix"
}

$derivedWords = [ordered]@{}
foreach ($entry in $words.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    $otTypo = Get-OtInsteadOfToTypo -Trigger $trigger -Replacement $replacement
    if ($otTypo -eq "" -or $words.Contains($otTypo) -or $derivedWords.Contains($otTypo)) {
        continue
    }

    $derivedWords[$otTypo] = $replacement
}

foreach ($entry in $derivedWords.GetEnumerator()) {
    $words[[string] $entry.Key] = [string] $entry.Value
}

$toSuffix = [string] ([char]0x0442) + [char]0x043E
$otSuffix = [string] ([char]0x043E) + [char]0x0442
$charO = [string] ([char]0x043E)
$minCompactToLengthByReplacement = @{}
foreach ($entry in $words.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    if (-not $trigger.EndsWith($toSuffix)) {
        continue
    }

    if (-not $minCompactToLengthByReplacement.Contains($replacement)) {
        $minCompactToLengthByReplacement[$replacement] = $trigger.Length
        continue
    }

    if ($trigger.Length -lt $minCompactToLengthByReplacement[$replacement]) {
        $minCompactToLengthByReplacement[$replacement] = $trigger.Length
    }
}

function New-HyphenContinuationIndex {
    param([string[]] $Keys)

    $index = @{}
    foreach ($keyValue in $Keys) {
        $key = [string] $keyValue
        for ($i = 1; $i -lt $key.Length; $i++) {
            $prefix = $key.Substring(0, $i)
            if (-not $index.ContainsKey($prefix)) {
                $index[$prefix] = [System.Collections.Generic.List[string]]::new()
            }
            $index[$prefix].Add($key)
        }
    }

    return $index
}

function Test-HasBlockingSameReplacementExtension {
    param(
        [string] $Trigger,
        [string] $Replacement,
        [System.Collections.Specialized.OrderedDictionary] $WordMap,
        [object] $Continuations
    )

    $triggerLength = $Trigger.Length
    if ($triggerLength -le 0) {
        return $false
    }

    $lastChar = $Trigger.Substring($triggerLength - 1, 1)
    foreach ($otherTextValue in $Continuations) {
        $otherText = [string] $otherTextValue
        if ([string] $WordMap[$otherText] -ne $Replacement) {
            continue
        }

        $extensionLength = $otherText.Length - $triggerLength
        if ($extensionLength -eq 1) {
            $addedChar = $otherText.Substring($triggerLength, 1)
            if ($addedChar -ne $lastChar) {
                return $true
            }
            continue
        }

        if ($extensionLength -gt 1) {
            return $true
        }
    }

    return $false
}

function Test-InstantUnsafeTrigger {
    param(
        [string] $Trigger,
        [string] $Replacement,
        [System.Collections.Specialized.OrderedDictionary] $WordMap,
        [hashtable] $ContinuationsByPrefix,
        [string] $ToSuffix,
        [string] $OtSuffix,
        [string] $CharO,
        [hashtable] $MinCompactToLengthByReplacement
    )

    if ([string]::IsNullOrWhiteSpace($Trigger)) {
        return $true
    }

    if (-not $WordMap.Contains($Trigger)) {
        return $true
    }

    $continuations = @()
    if ($ContinuationsByPrefix.ContainsKey($Trigger)) {
        $continuations = $ContinuationsByPrefix[$Trigger]
    }

    foreach ($otherTextValue in $continuations) {
        $otherText = [string] $otherTextValue
        $otherReplacement = [string] $WordMap[$otherText]
        if ($otherReplacement -ne $Replacement) {
            return $true
        }
    }

    $nextOKey = "$Trigger$CharO"
    if ($WordMap.Contains($nextOKey) -and [string] $WordMap[$nextOKey] -eq $Replacement) {
        $minToLength = 0
        if ($MinCompactToLengthByReplacement.Contains($Replacement)) {
            $minToLength = [int] $MinCompactToLengthByReplacement[$Replacement]
        }
        if ($nextOKey.EndsWith($ToSuffix) -and $Trigger.Length -le $minToLength) {
            return $true
        }
        if ($Trigger.EndsWith($OtSuffix)) {
            return $true
        }
    }

    if (-not $Trigger.EndsWith($OtSuffix)) {
        if (Test-HasBlockingSameReplacementExtension -Trigger $Trigger -Replacement $Replacement -WordMap $WordMap -Continuations $continuations) {
            return $true
        }

        return $false
    }

    foreach ($otherTextValue in $continuations) {
        $otherText = [string] $otherTextValue
        $otherReplacement = [string] $WordMap[$otherText]
        if ($otherReplacement -eq $Replacement -and $otherText.EndsWith($OtSuffix)) {
            return $true
        }
    }

    return $false
}

$wordKeys = [string[]] @($words.Keys | Sort-Object { [string] $_ })
$continuationsByPrefix = New-HyphenContinuationIndex -Keys $wordKeys
$instantWords = [ordered]@{}
foreach ($trigger in $wordKeys) {
    $triggerText = [string] $trigger
    $triggerReplacement = [string] $words[$triggerText]
    if (-not (Test-InstantUnsafeTrigger -Trigger $triggerText -Replacement $triggerReplacement -WordMap $words -ContinuationsByPrefix $continuationsByPrefix -ToSuffix $toSuffix -OtSuffix $otSuffix -CharO $charO -MinCompactToLengthByReplacement $minCompactToLengthByReplacement)) {
        $instantWords[$triggerText] = $triggerReplacement
    }
}

$outputDir = Split-Path -Parent $WordsOutput
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

$wordsBeforePrune = $words.Count
$pythonPruneScript = Join-Path $PSScriptRoot "prune-hyphen-redundant.py"
if (-not (Test-Path -LiteralPath $pythonPruneScript)) {
    throw "Hyphen dictionary prune script not found: $pythonPruneScript"
}

$prePruneTsv = Join-Path $outputDir "hyphen_words.pre-prune.tsv"
$prePruneInstantTsv = Join-Path $outputDir "hyphen_instant_words.pre-prune.tsv"
$prePruneLines = New-Object System.Collections.Generic.List[string]
foreach ($entry in $words.GetEnumerator()) {
    $prePruneLines.Add("$([string] $entry.Key)`t$([string] $entry.Value)")
}
$prePruneInstantLines = New-Object System.Collections.Generic.List[string]
foreach ($entry in $instantWords.GetEnumerator()) {
    $prePruneInstantLines.Add("$([string] $entry.Key)`t$([string] $entry.Value)")
}
[System.IO.File]::WriteAllLines([System.IO.Path]::GetFullPath($prePruneTsv), [string[]] $prePruneLines, $utf8NoBom)
[System.IO.File]::WriteAllLines([System.IO.Path]::GetFullPath($prePruneInstantTsv), [string[]] $prePruneInstantLines, $utf8NoBom)

$pythonExe = if (Get-Command python -ErrorAction SilentlyContinue) { "python" } else { "py" }
& $pythonExe $pythonPruneScript --words $prePruneTsv --instant $prePruneInstantTsv --rules $RulesSource | Out-Host
if ($LASTEXITCODE -ne 0) {
    throw "Hyphen dictionary prune failed with exit code $LASTEXITCODE"
}

$words = [ordered]@{}
Get-Content -LiteralPath $prePruneTsv -Encoding UTF8 | ForEach-Object {
    $line = $_.Trim()
    if ($line -eq "" -or $line.StartsWith("#")) { return }
    $tabPos = $line.IndexOf("`t")
    if ($tabPos -le 0) { return }
    $words[$line.Substring(0, $tabPos)] = $line.Substring($tabPos + 1)
}
$redundantKeysCount = $wordsBeforePrune - $words.Count
Remove-Item -LiteralPath $prePruneTsv, $prePruneInstantTsv -ErrorAction SilentlyContinue

$minCompactToLengthByReplacement = @{}
foreach ($entry in $words.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    if (-not $trigger.EndsWith($toSuffix)) {
        continue
    }

    if (-not $minCompactToLengthByReplacement.Contains($replacement)) {
        $minCompactToLengthByReplacement[$replacement] = $trigger.Length
        continue
    }

    if ($trigger.Length -lt $minCompactToLengthByReplacement[$replacement]) {
        $minCompactToLengthByReplacement[$replacement] = $trigger.Length
    }
}

$wordKeys = [string[]] @($words.Keys | Sort-Object { [string] $_ })
$continuationsByPrefix = New-HyphenContinuationIndex -Keys $wordKeys
$suffixRulesJson = [System.IO.File]::ReadAllText([System.IO.Path]::GetFullPath($RulesSource), $utf8NoBom).Trim()
$triggersByBucket = @{}
$possibleTriggers = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($trigger in $wordKeys) { [void] $possibleTriggers.Add($trigger) }
foreach ($rule in ($suffixRulesJson | ConvertFrom-Json)) {
    foreach ($form in $rule.forms) {
        [void] $possibleTriggers.Add("$form$($rule.affix)")
        foreach ($shortcut in $rule.shortcuts) { [void] $possibleTriggers.Add("$form$shortcut") }
    }
}
foreach ($trigger in $possibleTriggers) {
    if ($trigger.Length -lt 3 -or $trigger.Contains('-')) { continue }
    $bucket = $trigger.Substring(0, 3)
    if (-not $triggersByBucket.ContainsKey($bucket)) {
        $triggersByBucket[$bucket] = [System.Collections.Generic.List[string]]::new()
    }
    $triggersByBucket[$bucket].Add($trigger)
}
$protectedPrefixes = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($row in [System.IO.File]::ReadLines($dictionaryPath, $utf8NoBom)) {
    if ($row.Length -lt 5 -or $row[3] -ne "`t") { continue }
    $bucket = $row.Substring(0, 3)
    if (-not $triggersByBucket.ContainsKey($bucket)) { continue }
    foreach ($trigger in $triggersByBucket[$bucket]) {
        if ($row.IndexOf('|' + $trigger.Substring(3), 4, [StringComparison]::Ordinal) -ge 0) {
            [void] $protectedPrefixes.Add($trigger)
        }
    }
}
$instantWords = [ordered]@{}
foreach ($trigger in $wordKeys) {
    $triggerText = [string] $trigger
    $triggerReplacement = [string] $words[$triggerText]
    if (-not $protectedPrefixes.Contains($triggerText) -and -not (Test-InstantUnsafeTrigger -Trigger $triggerText -Replacement $triggerReplacement -WordMap $words -ContinuationsByPrefix $continuationsByPrefix -ToSuffix $toSuffix -OtSuffix $otSuffix -CharO $charO -MinCompactToLengthByReplacement $minCompactToLengthByReplacement)) {
        $instantWords[$triggerText] = $triggerReplacement
    }
}

$tsvLines = New-Object System.Collections.Generic.List[string]
foreach ($entry in $words.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    if ($trigger -match "`t" -or $replacement -match "`r|`n|`t") {
        continue
    }
    $tsvLines.Add("$trigger`t$replacement")
}

$instantLines = New-Object System.Collections.Generic.List[string]
foreach ($entry in $instantWords.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    if ($trigger -match "`t" -or $replacement -match "`r|`n|`t") {
        continue
    }
    $instantLines.Add("$trigger`t$replacement")
}

[System.IO.File]::WriteAllLines(
    [System.IO.Path]::GetFullPath($WordsOutput),
    [string[]] $tsvLines,
    $utf8NoBom
)

[System.IO.File]::WriteAllLines(
    [System.IO.Path]::GetFullPath($InstantWordsOutput),
    [string[]] $instantLines,
    $utf8NoBom
)

[System.IO.File]::WriteAllText(
    [System.IO.Path]::GetFullPath($RulesOutput),
    $suffixRulesJson,
    $utf8NoBom
)

$engineBuilder = [System.Text.StringBuilder]::new()
[void] $engineBuilder.Append('{"version":1,"suffixRules":')
[void] $engineBuilder.Append($suffixRulesJson)
[void] $engineBuilder.Append(',"protectedInstantPrefixes":')
$prefixes = [string[]] @($protectedPrefixes)
[Array]::Sort($prefixes, [StringComparer]::Ordinal)
[void] $engineBuilder.Append((ConvertTo-Json -InputObject $prefixes -Compress))
[void] $engineBuilder.Append(',"words":{')

$firstWord = $true
foreach ($entry in $words.GetEnumerator()) {
    $trigger = [string] $entry.Key
    $replacement = [string] $entry.Value
    if ($trigger -match "`t" -or $replacement -match "`r|`n|`t") {
        continue
    }
    if (-not $firstWord) {
        [void] $engineBuilder.Append(',')
    }
    $firstWord = $false
    [void] $engineBuilder.Append('"')
    [void] $engineBuilder.Append((Escape-JsonString $trigger))
    [void] $engineBuilder.Append('":"')
    [void] $engineBuilder.Append((Escape-JsonString $replacement))
    [void] $engineBuilder.Append('"')
}

[void] $engineBuilder.Append('}}')
[System.IO.File]::WriteAllText(
    [System.IO.Path]::GetFullPath($EngineOutput),
    $engineBuilder.ToString(),
    $utf8NoBom
)

Write-Host "Built hyphen engine: $($words.Count) words"
if ($derivedWords.Count -gt 0) {
    Write-Host "Derived ot-instead-of-to variants: $($derivedWords.Count)"
}
if ($redundantKeysCount -gt 0) {
    Write-Host "Removed unreachable dictionary keys: $redundantKeysCount"
}
Write-Host "Instant-safe words: $($instantWords.Count)"
Write-Host "Words TSV: $WordsOutput"
Write-Host "Instant words TSV: $InstantWordsOutput"
Write-Host "Suffix rules: $RulesOutput"
Write-Host "Engine JSON: $EngineOutput"
