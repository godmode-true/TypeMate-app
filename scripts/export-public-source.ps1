#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $Destination
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = (Get-Item -LiteralPath (Split-Path -Parent $PSScriptRoot)).FullName
$destinationPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Destination)
$destinationPath = [IO.Path]::GetFullPath($destinationPath).TrimEnd([char[]]@('\', '/'))
$separator = [IO.Path]::DirectorySeparatorChar
if ($destinationPath.Equals($repoRoot, [StringComparison]::OrdinalIgnoreCase) -or
    $destinationPath.StartsWith("$repoRoot$separator", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a destination outside the source checkout.'
}
if (Test-Path -LiteralPath $destinationPath) {
    throw 'The export destination must be a new directory.'
}

function Assert-NoReparsePoint {
    param([string] $Path, [string] $Label)

    $currentPath = $Path
    while ($currentPath) {
        if (Test-Path -LiteralPath $currentPath) {
            $item = Get-Item -LiteralPath $currentPath -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "A junction or symbolic link is not allowed for $Label."
            }
        }
        $currentPath = Split-Path -Parent $currentPath
    }
}

Assert-NoReparsePoint -Path $destinationPath -Label 'the export destination'

# Git provides candidate paths from the working tree, including new source files.
# Only these project inputs are copied. In particular, packaged artifacts and
# runtime data are outside the source layout.
$sourcePatterns = @(
    '\A(?:\.gitattributes|\.gitignore|LICENSE|README\.md|CHANGELOG\.md|release-version\.txt|TypeMate\.ahk|WORDS_WITH_HYPHENS\.ahk)\z'
    '\A\.github/workflows/check\.yml\z'
    '\Adocs/(?:INSTALL|THIRD-PARTY-NOTICES)\.txt\z'
    '\Aincludes/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.ahk\z'
    '\Ascripts/[a-z0-9_.-]+\.(?:ahk|cmd|js|mjs|ps1|py|txt)\z'
    '\Atests/(?:(?:lib/)?[a-z0-9_.-]+\.js|categories\.json|fixtures/(?:dashboard-alignment-audit\.html|sage-real-error-corpus\.json))\z'
    '\Alib/(?:WatchFolder\.ahk|WebView2\.ahk|WinEvent\.ahk|64bit/WebView2Loader\.dll)\z'
    '\Anative/win11-context-menu/(?:AppxManifest\.xml|TypeMateContextMenu\.(?:c|def))\z'
    '\Aresources/(?:FLUENT-EMOJI-LICENSE\.txt|hotstrings(?:_catalog)?\.txt|hotstring-brand-names\.json|hyphen_(?:engine\.json|(?:instant_)?words\.tsv|suffix_rules(?:\.source)?\.json)|media-enhance\.ps1|russian_word_forms\.txt|typemate(?:-icon\.png|\.ico)|transcript_autocorrect_defaults\.txt|transcript-reward\.wav|transcript-reward-emoji\.png|task-(?:ready|attention)\.wav)\z'
    '\Aresources/vlc/lua/(?:extensions/time_ext\.lua|intf/(?:modules/)?time_intf\.lua)\z'
    '\Aresources/vscode/(?:install-profile-extension\.ps1|transcriber-profile\.json|jetbrains-mono/(?:OFL\.txt|JetBrainsMono-(?:Regular|Bold|Italic|BoldItalic)\.ttf))\z'
    '\Avscode-extension/typemate-vscode/(?:README\.md|package(?:-lock)?\.json|extension\.js|icon\.png|tenge\.woff|\.vscodeignore)\z'
    '\Avscode-extension/typemate-vscode/lib/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.js\z'
    '\Avscode-extension/typemate-vscode/dictionaries/(?:README\.md|layout-language-model\.json|[a-z0-9_.-]+\.txt|ru(?:-(?:spacing|case-government|inflected-forms|agreement)|_RU(?:-russpell)?)\.bin)\z'
)
$sourcePattern = $sourcePatterns -join '|'

$candidatePaths = @(& git -C $repoRoot -c core.quotepath=false ls-files --cached --others --exclude-standard)
if ($LASTEXITCODE -ne 0) {
    throw 'Git could not enumerate the source checkout.'
}
$sourcePaths = @($candidatePaths | Where-Object { $_ -match $sourcePattern } | Sort-Object -Unique)

$requiredPaths = @(
    'LICENSE'
    'README.md'
    '.gitignore'
    'TypeMate.ahk'
    'release-version.txt'
    'docs/THIRD-PARTY-NOTICES.txt'
    'lib/64bit/WebView2Loader.dll'
    'scripts/build.ps1'
    'scripts/pack-release.ps1'
    'scripts/TypeMate-Setup.ahk'
    'scripts/extract-release.ps1'
    'resources/hotstring-brand-names.json'
    'resources/russian_word_forms.txt'
    'vscode-extension/typemate-vscode/dictionaries/README.md'
    'vscode-extension/typemate-vscode/dictionaries/layout-language-model.json'
    'vscode-extension/typemate-vscode/dictionaries/ru_RU.bin'
    'vscode-extension/typemate-vscode/dictionaries/ru_RU-russpell.bin'
    'vscode-extension/typemate-vscode/dictionaries/ru-spacing.bin'
    'vscode-extension/typemate-vscode/dictionaries/ru-case-government.bin'
    'vscode-extension/typemate-vscode/dictionaries/ru-inflected-forms.bin'
    'vscode-extension/typemate-vscode/dictionaries/ru-agreement.bin'
    'vscode-extension/typemate-vscode/package.json'
)
$generatedResources = @(
    'resources/vscode/typemate-vscode.vsix'
    'resources/win11-context-menu/TypeMateContextMenu.dll'
    'resources/win11-context-menu/TypeMate.ContextMenu.msix'
    'resources/win11-context-menu/certs/TypeMate-ContextMenu.cer'
)
$resourceOwner = Join-Path $repoRoot 'includes/app_assets.ahk'
Assert-NoReparsePoint -Path $resourceOwner -Label 'includes/app_assets.ahk'
$resourceSource = [IO.File]::ReadAllText($resourceOwner)
$fileInstalls = [regex]::Matches($resourceSource, '(?im)^\s*FileInstall\s+"(?<path>[a-z0-9_./\\-]+)"')
foreach ($fileInstall in $fileInstalls) {
    $resourcePath = $fileInstall.Groups['path'].Value.Replace('\', '/')
    if ($resourcePath -notin $generatedResources -and $resourcePath -notin $requiredPaths) {
        $requiredPaths += $resourcePath
    }
}
foreach ($relativePath in $requiredPaths) {
    if ($sourcePaths -notcontains $relativePath -or
        -not (Test-Path -LiteralPath (Join-Path $repoRoot $relativePath) -PathType Leaf)) {
        throw "Required public source input is missing: $relativePath"
    }
}

$privacyPatterns = [ordered]@{
    'account path' = '(?i)(?:[a-z]:[\\/]+(?:users|documents and settings)[\\/]+|(?<![\w./])/(?:users|home)/)(?=[\p{L}\p{Nd}_. -])'
    'private key' = '-----BEGIN (?:ENCRYPTED |RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----'
    'credential in URL' = '(?i)https?://[^/\s:@]+:[^/\s@]+@[^/\s]+'
    'access token' = '\b(?:gh[pousr]_[a-zA-Z0-9_]{20,}|github_pat_[a-zA-Z0-9_]{20,}|AKIA[A-Z0-9]{16}|ASIA[A-Z0-9]{16}|AIza[a-zA-Z0-9_-]{25,}|xox[aboprs]-[a-zA-Z0-9-]{15,}|sk-(?:proj-|svcacct-)[a-zA-Z0-9_-]{27,})\b'
    'credential assignment' = '(?mi)^\s*(?:api[-_ ]?key|password|client[-_ ]?secret|access[-_ ]?token)\s*[:=]\s*["''][a-z0-9+/_=-]{16,}["'']'
}
$binaryExtensions = @('.bin', '.dll', '.ico', '.png', '.ttf', '.wav', '.woff')

function Assert-PublicContent {
    param([string] $Path, [string] $RelativePath)

    if ([IO.Path]::GetExtension($Path) -in $binaryExtensions) {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $content = [Text.Encoding]::GetEncoding(28591).GetString($bytes).Replace([string][char]0, '')
    } else {
        $content = [IO.File]::ReadAllText($Path)
    }
    foreach ($rule in $privacyPatterns.GetEnumerator()) {
        if ($content -cmatch $rule.Value) {
            throw "Public export blocked in $RelativePath ($($rule.Key))."
        }
    }
}

# Inspect allowed resources as well as code before creating the export.
$sourcePaths = @($sourcePaths | Where-Object { Test-Path -LiteralPath (Join-Path $repoRoot $_) -PathType Leaf })
foreach ($relativePath in $sourcePaths) {
    $sourcePath = Join-Path $repoRoot $relativePath
    Assert-NoReparsePoint -Path $sourcePath -Label $relativePath
    Assert-PublicContent -Path $sourcePath -RelativePath $relativePath
}

New-Item -ItemType Directory -Path $destinationPath | Out-Null
foreach ($relativePath in $sourcePaths) {
    $targetPath = Join-Path $destinationPath $relativePath
    [IO.Directory]::CreateDirectory((Split-Path -Parent $targetPath)) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot $relativePath) -Destination $targetPath
    Assert-PublicContent -Path $targetPath -RelativePath $relativePath
}

$gitIgnorePath = Join-Path $destinationPath '.gitignore'
$gitIgnore = [IO.File]::ReadAllText($gitIgnorePath)
$publicIgnores = @(
    '# User data and generated native packages'
    '/data/'
    '/resources/win11-context-menu/'
    '*.key'
    '*.p12'
    '*.pfx'
)
[IO.File]::WriteAllText(
    $gitIgnorePath,
    ($gitIgnore.TrimEnd() + [Environment]::NewLine * 2 + (($publicIgnores + '') -join [Environment]::NewLine)),
    [Text.UTF8Encoding]::new($false)
)

Write-Host "Public source export completed ($($sourcePaths.Count) files)."
