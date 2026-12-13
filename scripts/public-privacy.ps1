$privacyPatterns = [ordered]@{
    'account path' = '(?i)(?:[a-z]:[\\/]+(?:users|documents and settings)[\\/]+|(?<![\w./])/(?:users|home)/)(?=[\p{L}\p{Nd}_. -])'
    'private key' = '-----BEGIN (?:ENCRYPTED |RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----'
    'credential in URL' = '(?i)https?://[^/\s:@]+:[^/\s@]+@[^/\s]+'
    'access token' = '\b(?:gh[pousr]_[a-zA-Z0-9_]{20,}|github_pat_[a-zA-Z0-9_]{20,}|AKIA[A-Z0-9]{16}|ASIA[A-Z0-9]{16}|AIza[a-zA-Z0-9_-]{25,}|xox[aboprs]-[a-zA-Z0-9-]{15,}|sk-(?:proj-|svcacct-)[a-zA-Z0-9_-]{27,})\b'
    'credential assignment' = '(?mi)^\s*(?:api[-_ ]?key|password|client[-_ ]?secret|access[-_ ]?token)\s*[:=]\s*["''][a-z0-9+/_=-]{16,}["'']'
    'personal email' = '(?i)@(?:gmail|googlemail|mail|protonmail|outlook|live|icloud|hotmail|yandex|ya|inbox|bk|rambler)\.(?:com|kz|ru|net)\b'
    'Google authorization data' = '(?:\bya29\.[A-Za-z0-9_.-]{20,}|\b1//[A-Za-z0-9_-]{25,}|accounts\.google\.com/[^\s]*[?&](?:rapt|code|access_token)=)'
    'private Apps Script URL' = 'script\.google\.com/(?:home/projects|macros/s)/[A-Za-z0-9_-]{20,}'
    'bot token' = '\b\d{8,12}:[A-Za-z0-9_-]{35}\b'
}
$binaryExtensions = @('.bin', '.dll', '.exe', '.ico', '.png', '.ttf', '.wav', '.woff')

function Assert-TypeMatePublicText([string] $Content, [string] $RelativePath) {
    foreach ($rule in $privacyPatterns.GetEnumerator()) {
        if ($Content -cnotmatch $rule.Value) { continue }
        # The attribution in the original third-party licence includes a maintainer contact.
        if ($rule.Key -eq 'personal email' -and $RelativePath -match '[/\\]dictionaries[/\\]LICENSE\.russian-aot\.txt$') {
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $bytes = [Text.Encoding]::UTF8.GetBytes($Content.Replace([string][char]13, ''))
                $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
                if ($hash -ceq 'A0968F81CB98ACEDCA4FA85976314ECF82F456A468B6EDEB4C4B2D81254A2E26') { continue }
            } finally { $sha.Dispose() }
        }
        throw "Public export blocked in $RelativePath ($($rule.Key))."
    }
}

function Assert-PublicContent {
    param([string] $Path, [string] $RelativePath)

    $extension = [IO.Path]::GetExtension($Path)
    if ($extension -eq '.vsix') {
        $zip = [IO.Compression.ZipFile]::OpenRead($Path)
        try {
            foreach ($entry in $zip.Entries) {
                if ([IO.Path]::GetExtension($entry.FullName) -in $binaryExtensions) { continue }
                $reader = [IO.StreamReader]::new($entry.Open())
                try { Assert-TypeMatePublicText $reader.ReadToEnd() "$RelativePath/$($entry.FullName)" }
                finally { $reader.Dispose() }
            }
        } finally { $zip.Dispose() }
        return
    }
    if ($extension -in $binaryExtensions) {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $content = [Text.Encoding]::GetEncoding(28591).GetString($bytes).Replace([string][char]0, '')
    } else {
        $content = [IO.File]::ReadAllText($Path)
    }
    Assert-TypeMatePublicText $content $RelativePath
}
