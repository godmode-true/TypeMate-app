#Requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$ExternalLocation,
    [string]$RepoRoot = "",
    [string]$AssetsDir = "",
    [switch]$Unregister,
    [switch]$OfferPublisherTrust
)

$ErrorActionPreference = "Stop"
$pkgName = "TypeMate.ContextMenu"

function Install-TypeMatePublisher([Security.Cryptography.X509Certificates.X509Certificate2]$Certificate) {
    if (-not $Certificate) { throw "Не удалось прочитать подпись пакета меню TypeMate." }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $thumbprint = [BitConverter]::ToString($sha.ComputeHash($Certificate.RawData)).Replace('-', '') }
    finally { $sha.Dispose() }
    if ($thumbprint -cne 'BD321F1B703EA5022F6E8F93A0CDACB3849B61BEB62C29D124C8E42B4F7ED95C') {
        throw "Сертификат пакета меню не совпадает с сертификатом релизов TypeMate."
    }

    # Elevate only the leaf certificate import. Never run a script from a user-writable path as admin.
    $certificateBytes = [Convert]::ToBase64String($Certificate.RawData)
    $importTemplate = @'
$ErrorActionPreference = 'Stop'
$store = [Security.Cryptography.X509Certificates.X509Store]::new('TrustedPeople', 'LocalMachine')
$publisher = [Security.Cryptography.X509Certificates.X509Certificate2]::new([Convert]::FromBase64String('__TYPEMATE_CERTIFICATE__'))
try {
    $store.Open([Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
    $store.Add($publisher)
} finally {
    $store.Close()
    $publisher.Dispose()
}
'@
    $importCommand = $importTemplate.Replace('__TYPEMATE_CERTIFICATE__', $certificateBytes)
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($importCommand))
    $powershell = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $process = Start-Process -FilePath $powershell -Verb RunAs -ArgumentList @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded
    ) -WindowStyle Hidden -Wait -PassThru
    try {
        if ($process.ExitCode -ne 0) { throw "Не удалось подключить издателя меню TypeMate." }
    } finally { $process.Dispose() }
}

if (-not $RepoRoot) {
    if ($PSScriptRoot) {
        $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
    } else {
        $RepoRoot = (Resolve-Path (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "..")).Path
    }
}

if (-not $AssetsDir) {
    $AssetsDir = Join-Path $RepoRoot "resources\win11-context-menu"
}

$msix = Join-Path $AssetsDir "TypeMate.ContextMenu.msix"
$dllSrc = Join-Path $AssetsDir "TypeMateContextMenu.dll"
$icoCandidates = @(
    (Join-Path $RepoRoot "resources\typemate.ico")
    (Join-Path $env:LOCALAPPDATA "TypeMate\Runtime\TypeMate.ico")
)

if (-not (Test-Path -LiteralPath $ExternalLocation)) {
    throw "ExternalLocation does not exist: $ExternalLocation"
}

function Unregister-TypeMateContextPackage {
    $existing = @(Get-AppxPackage -Name $pkgName -ErrorAction SilentlyContinue)
    foreach ($pkg in $existing) {
        Write-Host "Removing Appx package $($pkg.PackageFullName)..."
        try {
            Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
        } catch {
            # Package may already be gone between query and remove.
            Write-Host "Remove skipped: $($_.Exception.Message)"
        }
    }
}

if ($Unregister) {
    Unregister-TypeMateContextPackage
    $dllPath = Join-Path $ExternalLocation "TypeMateContextMenu.dll"
    if (Test-Path -LiteralPath $dllPath) {
        Remove-Item -LiteralPath $dllPath -Force -ErrorAction SilentlyContinue
    }
    return
}

if (-not (Test-Path -LiteralPath $msix)) {
    throw "Missing sparse package: $msix (build with scripts\build-win11-context-menu.ps1)"
}
if (-not (Test-Path -LiteralPath $dllSrc)) {
    throw "Missing DLL: $dllSrc"
}

$exePath = Join-Path $ExternalLocation "TypeMate.exe"
if (-not (Test-Path -LiteralPath $exePath)) {
    throw "TypeMate.exe not found in ExternalLocation: $ExternalLocation"
}

$dllDst = Join-Path $ExternalLocation "TypeMateContextMenu.dll"
$stampPath = Join-Path $ExternalLocation "TypeMateContextMenu.registered"
$dllHash = (Get-FileHash -LiteralPath $dllSrc -Algorithm SHA256).Hash
$msixHash = (Get-FileHash -LiteralPath $msix -Algorithm SHA256).Hash
$stampValue = "$dllHash|$msixHash|$([System.IO.Path]::GetFullPath($ExternalLocation))"
$existingPkg = Get-AppxPackage -Name $pkgName -ErrorAction SilentlyContinue
$registrationKey = "HKEY_CURRENT_USER\Software\TypeMate\Explorer"
$registeredStamp = [Microsoft.Win32.Registry]::GetValue($registrationKey, "RegistrationStamp", "")
$dllCurrentHash = $null
if (Test-Path -LiteralPath $dllDst) {
    $dllCurrentHash = (Get-FileHash -LiteralPath $dllDst -Algorithm SHA256).Hash
}
$stampCurrent = ""
if (Test-Path -LiteralPath $stampPath) {
    $stampCurrent = ([string](Get-Content -LiteralPath $stampPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue)).Trim()
}

$icoDst = Join-Path $ExternalLocation "TypeMate.ico"
$icoSrc = $icoCandidates | Where-Object { $_ -ne $icoDst -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
if ($icoSrc -and -not (Test-Path -LiteralPath $icoDst -PathType Leaf)) {
    Copy-Item -LiteralPath $icoSrc -Destination $icoDst
}

$logoFolder = "TypeMateContextMenuAssets"
$logoDir = Join-Path $ExternalLocation $logoFolder
$logoFiles = @("StoreLogo.png", "Square44x44Logo.png", "Square150x150Logo.png")
$missingLogos = @($logoFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $logoDir $_) -PathType Leaf) })
if ($existingPkg -and ($registeredStamp -ceq $stampValue) -and ($dllCurrentHash -eq $dllHash) -and
    ($stampCurrent -eq $stampValue) -and $missingLogos.Count -eq 0) {
    Write-Host "Win11 context menu already registered ($($existingPkg.PackageFullName))."
    return
}

$signature = Get-AuthenticodeSignature -LiteralPath $msix
if ($signature.Status -ne "Valid") {
    if (-not $OfferPublisherTrust) { throw "Windows не доверяет издателю пакета меню TypeMate." }
    Install-TypeMatePublisher $signature.SignerCertificate
    $signature = Get-AuthenticodeSignature -LiteralPath $msix
    if ($signature.Status -ne "Valid") { throw "Подпись пакета меню TypeMate не прошла проверку Windows." }
}

# The shell resolves sparse package logos alongside the external executable.
New-Item -ItemType Directory -Force -Path $logoDir | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::OpenRead($msix)
try {
    foreach ($logoFile in $logoFiles) {
        $entry = $archive.GetEntry("$logoFolder/$logoFile")
        if (-not $entry) {
            throw "Missing menu logo in package: $logoFile"
        }
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $logoDir $logoFile), $true)
    }
} finally {
    $archive.Dispose()
}

if ($dllCurrentHash -ne $dllHash) {
    Copy-Item -LiteralPath $dllSrc -Destination $dllDst -Force
}

Write-Host "Registering sparse package with ExternalLocation=$ExternalLocation"
Add-AppxPackage -Path $msix -ExternalLocation $ExternalLocation -ForceUpdateFromAnyVersion -ErrorAction Stop
$registered = Get-AppxPackage -Name $pkgName -ErrorAction SilentlyContinue
if (-not $registered) {
    throw "Package registered but Get-AppxPackage did not find $pkgName"
}
Set-Content -LiteralPath $stampPath -Value $stampValue -Encoding UTF8
[Microsoft.Win32.Registry]::SetValue($registrationKey, "RegistrationStamp", $stampValue)
Write-Host "Registered $($registered.PackageFullName)"
