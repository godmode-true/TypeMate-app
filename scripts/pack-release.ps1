param(
    [string] $OutputDir = "",
    [switch] $SkipBuild,
    [switch] $RequireSigned,
    [switch] $PublicRelease,
    [string] $SigningKeyPath = "",
    [switch] $InitializeSigningKey,
    [string] $ReportDeploymentId = ""
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot "ahk-build-runtime.ps1")

$repoRoot = Split-Path -Parent $PSScriptRoot
$distDir = Join-Path $repoRoot "dist"
$exePath = Join-Path $distDir "TypeMate.exe"
$releaseRoot = if ($OutputDir) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDir)
} else { Join-Path $distDir "release" }
$zipPath = Join-Path $releaseRoot "TypeMate-win64.zip"

function Open-ReleaseSigningKey([string] $Path, [bool] $Initialize) {
    Add-Type -AssemblyName System.Security
    $scope = [Security.Cryptography.DataProtectionScope]::CurrentUser
    $rsa = [Security.Cryptography.RSACryptoServiceProvider]::new(3072)
    $rsa.PersistKeyInCsp = $false
    $keyBytes = $null
    try {
        if ($Initialize) {
            if ([IO.File]::Exists($Path)) { throw "The signing key already exists. Omit -InitializeSigningKey to use it." }
            $keyBytes = $rsa.ExportCspBlob($true)
            $protected = [Security.Cryptography.ProtectedData]::Protect($keyBytes, $null, $scope)
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path)) | Out-Null
            $pending = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
            try {
                [IO.File]::WriteAllBytes($pending, $protected)
                [IO.File]::Move($pending, $Path)
            } finally { [IO.File]::Delete($pending) }
        } else {
            if (-not [IO.File]::Exists($Path)) {
                throw "Signing key not found: $Path. Use -InitializeSigningKey only for the first public release."
            }
            $keyBytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($Path), $null, $scope)
            $rsa.ImportCspBlob($keyBytes)
            if ($rsa.PublicOnly -or $rsa.KeySize -lt 2048) { throw "Invalid TypeMate release signing key." }
        }
        return $rsa
    } catch {
        $rsa.Dispose()
        throw
    } finally {
        if ($null -ne $keyBytes) { [Array]::Clear($keyBytes, 0, $keyBytes.Length) }
    }
}

function Write-ReleaseZip($Files, [string] $Destination) {
    $zip = [IO.Compression.ZipFile]::Open($Destination, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $manifest = [ordered]@{}
        foreach ($name in $Files.Keys) {
            # Keep the stream open through hashing and compression so both use the same bytes.
            $source = [IO.File]::OpenRead($Files[$name])
            try {
                $manifest[$name] = (Get-FileHash -InputStream $source -Algorithm SHA256).Hash
                $source.Position = 0
                $entry = $zip.CreateEntry($name, [IO.Compression.CompressionLevel]::Optimal).Open()
                try { $source.CopyTo($entry) } finally { $entry.Dispose() }
            } finally { $source.Dispose() }
        }
        $stream = $zip.CreateEntry("payload-sha256.json").Open()
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
        try { $writer.WriteLine((ConvertTo-Json -InputObject $manifest)) } finally { $writer.Dispose() }
    } finally { $zip.Dispose() }
}

function Assert-ReleaseAssets([string] $App, [string] $Scratch, $Files) {
    # Check the actual upgrade EXE, including when packaging with -SkipBuild.
    $info = [Diagnostics.ProcessStartInfo]::new($App, "--self-test")
    $info.WorkingDirectory = [IO.Path]::GetDirectoryName($App)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.EnvironmentVariables["TYPEMATE_SELF_TEST_ROOT"] = $Scratch
    $test = [Diagnostics.Process]::Start($info)
    try {
        if (-not $test.WaitForExit(45000)) {
            $test.Kill()
            $test.WaitForExit()
            throw "Release self-test timed out."
        }
        if ($test.ExitCode -ne 0) { throw "Release self-test failed (exit $($test.ExitCode))." }
    } finally { $test.Dispose() }

    $root = Join-Path $Scratch "Local\TypeMate\Runtime"
    foreach ($name in @("typemate-vscode.vsix", "setup-transcriber-profile.ps1", "transcriber-profile.json", "update-release.ps1")) {
        $folder = if ($name -eq "update-release.ps1") { "scripts" } else { "vscode-extension" }
        $embedded = Join-Path $root "$folder\$name"
        if ((Get-FileHash -LiteralPath $embedded).Hash -ne (Get-FileHash -LiteralPath $Files[$name]).Hash) {
            throw "Setup and update disagree on $name. Rebuild TypeMate before packaging."
        }
    }
    $source = Join-Path $repoRoot "vscode-extension\typemate-vscode"
    $zip = [IO.Compression.ZipFile]::OpenRead($Files["typemate-vscode.vsix"])
    try {
        $inputs = & (Join-Path $PSScriptRoot "build-vscode-extension-vsix.ps1") -ListInputs
        foreach ($file in Get-ChildItem -LiteralPath $inputs -Recurse -File) {
            $name = "extension/" + $file.FullName.Substring($source.Length + 1).Replace('\', '/')
            $entry = $zip.GetEntry($name)
            if (-not $entry) { throw "Missing VSIX entry: $name" }
            $stream = $entry.Open()
            try {
                if ((Get-FileHash -InputStream $stream).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
                    throw "Stale VSIX entry: $name. Rebuild TypeMate before packaging."
                }
            } finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }
}

function New-SetupExecutable([string] $Stage, [string] $Destination, [string] $Version, [string] $PackHash, [string] $Base) {
    $ahkRoot = Join-Path $env:ProgramFiles "AutoHotkey"
    $compiler = Join-Path $ahkRoot "Compiler\Ahk2Exe.exe"
    $icon = Join-Path $distDir "TypeMate.ico"
    $launcher = Join-Path $Stage "TypeMate-Setup.ahk"
    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "TypeMate-Setup.ahk"))
    $source = $template.Replace("__SETUP_VERSION__", "$Version.0").Replace("__KIT_SHA256__", $PackHash)
    [IO.File]::WriteAllText($launcher, $source.Replace("__REPORT_DEPLOYMENT__", $ReportDeploymentId), [Text.UTF8Encoding]::new($true))
    $setupIncludeDir = Join-Path $Stage "includes"
    [IO.Directory]::CreateDirectory($setupIncludeDir) | Out-Null
    foreach ($name in @("app_paths.ahk", "hidden_process.ahk", "notification_center.ahk", "notification_surface.ahk",
        "speaker_block_sound.ahk", "ui_native.ahk", "window_bounds.ahk")) {
        [IO.File]::Copy((Join-Path $repoRoot "includes\$name"), (Join-Path $setupIncludeDir $name))
    }
    [IO.File]::Copy((Join-Path $PSScriptRoot "extract-release.ps1"), (Join-Path $Stage "extract-release.ps1"))
    [IO.File]::Copy((Join-Path $PSScriptRoot "setup-diagnostics.ahk"), (Join-Path $Stage "setup-diagnostics.ahk"))
    $arguments = '/in "{0}" /out "{1}" /base "{2}" /icon "{3}" /silent' -f $launcher, $Destination, $base, $icon
    $process = Start-Process -FilePath $compiler -ArgumentList $arguments -WorkingDirectory $Stage -Wait -PassThru -WindowStyle Hidden
    try {
        if ($process.ExitCode -ne 0 -or -not [IO.File]::Exists($Destination)) {
            throw "Ahk2Exe did not create the setup executable (exit $($process.ExitCode))."
        }
    } finally { $process.Dispose() }
}

if ($PublicRelease) {
    $ReportDeploymentId = Get-TypeMateReportDeployment $ReportDeploymentId
    if (-not $ReportDeploymentId) { Write-Warning "Setup will only log errors locally. No reporting deployment configured." }
    $version = [IO.File]::ReadAllText((Join-Path $repoRoot "release-version.txt")).Trim()
    if ($version -cnotmatch '\A(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z') {
        throw "release-version.txt must contain a version in x.y.z form."
    }
    $publicPath = Join-Path $releaseRoot "public-v$version"
    if (Test-Path -LiteralPath $publicPath) { throw "Public output already exists: $publicPath. Use another -OutputDir." }
    if (-not $SigningKeyPath) { $SigningKeyPath = Join-Path $env:LOCALAPPDATA "TypeMate.ReleaseSigning\stable-win64.key" }
    $SigningKeyPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SigningKeyPath)
    foreach ($folder in @($repoRoot, $releaseRoot)) {
        $prefix = $folder.TrimEnd('\') + '\'
        if ($SigningKeyPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Store the TypeMate signing key outside the checkout and release output."
        }
    }
    $keyExists = Test-Path -LiteralPath $SigningKeyPath
    if ($InitializeSigningKey -and $keyExists) { throw "The signing key already exists. Omit -InitializeSigningKey to use it." }
    if (-not $InitializeSigningKey -and -not $keyExists) {
        throw "Signing key not found: $SigningKeyPath. Use -InitializeSigningKey only for the first public release."
    }
} elseif ($SigningKeyPath -or $InitializeSigningKey -or $ReportDeploymentId) {
    throw "Signing and reporting options require -PublicRelease."
}

if (-not $SkipBuild) {
    $buildArguments = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $PSScriptRoot "build.ps1"))
    if ($PublicRelease) { $buildArguments += "-PackageOnly" }
    if ($ReportDeploymentId) { $buildArguments += @("-ReportDeploymentId", $ReportDeploymentId) }
    & powershell.exe @buildArguments
    if ($LASTEXITCODE -ne 0) { throw "build.ps1 failed with exit code $LASTEXITCODE" }
}

if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw "Missing $exePath. Run build.ps1 first or omit -SkipBuild."
}
$signature = Get-AuthenticodeSignature -LiteralPath $exePath
$hasPublisherSignature = $signature.Status -eq "Valid" -and
    $signature.SignerCertificate.Subject -ne $signature.SignerCertificate.Issuer
if (-not $hasPublisherSignature) {
    $message = "TypeMate.exe has no verified publisher signature. Windows may warn when opening it."
    if ($RequireSigned) { throw $message }
    Write-Warning $message
}

$runtime = Get-TypeMateBuildRuntime $repoRoot
$ahkLicense = $runtime.License
$payload = [ordered]@{
    "TypeMate.exe" = $exePath
    "TypeMate.ico" = (Join-Path $distDir "TypeMate.ico")
    "INSTALL.txt" = (Join-Path $repoRoot "docs\INSTALL.txt")
    "THIRD-PARTY-NOTICES.txt" = (Join-Path $repoRoot "docs\THIRD-PARTY-NOTICES.txt")
    "AutoHotkey-LICENSE.txt" = $ahkLicense
    "Install-TypeMate.cmd" = (Join-Path $PSScriptRoot "Install-TypeMate.cmd")
    "install-release.ps1" = (Join-Path $PSScriptRoot "install-release.ps1")
    "typemate-shortcuts.ps1" = (Join-Path $PSScriptRoot "typemate-shortcuts.ps1")
    "setup-transcriber-profile.ps1" = (Join-Path $PSScriptRoot "setup-transcriber-profile.ps1")
    "transcriber-profile.json" = (Join-Path $repoRoot "resources\vscode\transcriber-profile.json")
    "typemate-vscode.vsix" = (Join-Path $repoRoot "resources\vscode\typemate-vscode.vsix")
    "FLUENT-EMOJI-LICENSE.txt" = (Join-Path $repoRoot "resources\FLUENT-EMOJI-LICENSE.txt")
}
foreach ($name in @("JetBrainsMono-Regular.ttf", "JetBrainsMono-Bold.ttf", "JetBrainsMono-Italic.ttf", "JetBrainsMono-BoldItalic.ttf", "OFL.txt")) {
    $payload["fonts/$name"] = Join-Path $repoRoot "resources\vscode\jetbrains-mono\$name"
}
if ($PublicRelease) {
    $payload["LICENSE.txt"] = Join-Path $repoRoot "LICENSE"
    $payload["update-release.ps1"] = Join-Path $PSScriptRoot "update-release.ps1"
}
foreach ($sourcePath in $payload.Values) {
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "Missing release input: $sourcePath" }
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if ($PublicRelease) {
    . (Join-Path $PSScriptRoot "public-privacy.ps1")
    foreach ($item in $payload.GetEnumerator()) {
        Assert-PublicContent -Path $item.Value -RelativePath $item.Key
    }
    foreach ($file in @("extract-release.ps1", "TypeMate-Setup.ahk", "setup-diagnostics.ahk")) {
        Assert-PublicContent -Path (Join-Path $PSScriptRoot $file) -RelativePath $file
    }
}
$stage = Join-Path $releaseRoot (".TypeMate-pack-" + [guid]::NewGuid().ToString("N"))
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
    $pendingZip = Join-Path $stage "setup-payload.zip"
    if ($PublicRelease) {
        $assets = Join-Path $stage "assets"
        [IO.Directory]::CreateDirectory($assets) | Out-Null
        $app = Join-Path $assets "TypeMate-App-win64.exe"
        [IO.File]::Copy($exePath, $app)
        $fileVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($app)
        $actual = "{0}.{1}.{2}.{3}" -f $fileVersion.FileMajorPart, $fileVersion.FileMinorPart,
            $fileVersion.FileBuildPart, $fileVersion.FilePrivatePart
        if (-not $fileVersion.FileVersion -or $actual -cne "$version.0") {
            throw "TypeMate.exe has version $actual, expected $version.0. Run build.ps1 before public packaging."
        }
        $payload["TypeMate.exe"] = $app
        Assert-ReleaseAssets $app (Join-Path $stage "self-test") $payload
        $payload["update-config.json"] = Join-Path $stage "update-config.json"
        $utf8 = [Text.UTF8Encoding]::new($false)
        $body = [ordered]@{
            product = "TypeMate"
            channel = "stable"
            platform = "win64"
            version = $version
            asset = "TypeMate-App-win64.exe"
            size = (Get-Item -LiteralPath $app).Length
            sha256 = (Get-FileHash -LiteralPath $app -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $bytes = $utf8.GetBytes((ConvertTo-Json -InputObject $body -Compress))
        $rsa = Open-ReleaseSigningKey $SigningKeyPath $InitializeSigningKey.IsPresent
        try {
            $configuration = [ordered]@{ repository = "godmode-true/TypeMate-app"; publicKey = $rsa.ToXmlString($false) }
            $signed = $rsa.SignData($bytes, [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
            # Through 0.4.26 a single-line payload crashes the optional AHK size reader.
            # Wrapped Base64 skips that reader. All workers decode and verify the same signed bytes.
            $envelope = [ordered]@{
                payload = [Convert]::ToBase64String($bytes, [Base64FormattingOptions]::InsertLineBreaks)
                signature = [Convert]::ToBase64String($signed)
            }
        } finally { $rsa.Dispose() }
        $manifestJson = ConvertTo-Json -InputObject $envelope -Compress
        if ($manifestJson -cmatch '"payload"\s*:\s*"[A-Za-z0-9+/=]{1,4096}"') {
            throw "The update manifest would stall the update button on legacy TypeMate installations."
        }
        [IO.File]::WriteAllText($payload["update-config.json"], (ConvertTo-Json -InputObject $configuration -Compress), $utf8)
        [IO.File]::WriteAllText((Join-Path $assets "typemate-update.json"), $manifestJson, $utf8)
    }
    Write-ReleaseZip $payload $pendingZip
    $hash = (Get-FileHash -LiteralPath $pendingZip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($PublicRelease) {
        New-SetupExecutable $stage (Join-Path $assets "TypeMate-Setup-win64.exe") $version $hash $runtime.Base
        [IO.Directory]::Move($assets, $publicPath)
        Write-Host "Public release ready: $publicPath"
    } else {
        if (Test-Path -LiteralPath $zipPath) {
            [IO.File]::Replace($pendingZip, $zipPath, [NullString]::Value)
        } else {
            [IO.File]::Move($pendingZip, $zipPath)
        }
        [IO.File]::WriteAllText("$zipPath.sha256", "$hash  TypeMate-win64.zip" + [Environment]::NewLine, [Text.Encoding]::ASCII)
        Write-Host "Release kit ready: $zipPath"
        Write-Host "SHA-256: $hash"
    }
} finally {
    $resolved = Get-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
    if ($resolved -and $resolved.Parent.FullName.TrimEnd('\') -eq $releaseRoot.TrimEnd('\') -and $resolved.Name -match '^\.TypeMate-pack-[0-9a-f]{32}$' -and
        -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
}
