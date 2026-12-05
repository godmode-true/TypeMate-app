#Requires -Version 5.1
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path,
    [string]$OutDir = "",
    [string]$ToolsDir = ""
)

$ErrorActionPreference = "Stop"

if (-not $OutDir) {
    $OutDir = Join-Path $RepoRoot "resources\win11-context-menu"
}

$nativeDir = Join-Path $RepoRoot "native\win11-context-menu"
if (-not $ToolsDir) { $ToolsDir = Join-Path $RepoRoot "tools" }
$gcc = Join-Path $toolsDir "mingw64\bin\gcc.exe"
$makeappx = Get-ChildItem (Join-Path $toolsDir "sdk-buildtools") -Recurse -Filter "MakeAppx.exe" -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\x64\\' } |
    Select-Object -First 1 -ExpandProperty FullName
$signtool = Get-ChildItem (Join-Path $toolsDir "sdk-buildtools") -Recurse -Filter "signtool.exe" -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\x64\\' } |
    Select-Object -First 1 -ExpandProperty FullName

if (-not (Test-Path $gcc)) {
    throw "gcc not found at $gcc. Provide a MinGW-w64 x64 toolchain."
}
if (-not $makeappx -or -not (Test-Path $makeappx)) {
    throw "MakeAppx.exe not found under tools\sdk-buildtools."
}
if (-not $signtool -or -not (Test-Path $signtool)) {
    throw "signtool.exe not found under tools\sdk-buildtools."
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$dll = Join-Path $OutDir "TypeMateContextMenu.dll"
$cSource = Join-Path $nativeDir "TypeMateContextMenu.c"
$def = Join-Path $nativeDir "TypeMateContextMenu.def"
$manifestSrc = Join-Path $nativeDir "AppxManifest.xml"
$iconSource = Join-Path $RepoRoot "resources\typemate-icon.png"

Write-Host "Compiling TypeMateContextMenu.dll..."
# Pure C + no MinGW side-by-side DLLs so dllhost LoadLibrary succeeds.
$linkArgs = @(
    "-shared", "-O2", "-std=c11", "-municode",
    "-o", $dll, $cSource, $def,
    "-lole32", "-loleaut32", "-lshell32", "-lshlwapi", "-luuid", "-luser32", "-ladvapi32",
    "-Wl,--kill-at", "-static-libgcc"
)
& $gcc @linkArgs
if ($LASTEXITCODE -ne 0) {
    throw "gcc failed with exit $LASTEXITCODE"
}

Copy-Item $manifestSrc (Join-Path $OutDir "AppxManifest.xml") -Force

$layout = Join-Path $OutDir "_pkg"
if (Test-Path $layout) {
    Remove-Item $layout -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $layout | Out-Null
Copy-Item (Join-Path $OutDir "AppxManifest.xml") (Join-Path $layout "AppxManifest.xml") -Force

$logoDir = Join-Path $layout "TypeMateContextMenuAssets"
New-Item -ItemType Directory -Force -Path $logoDir | Out-Null
Add-Type -AssemblyName System.Drawing
$icon = [System.Drawing.Image]::FromFile($iconSource)
try {
    $logos = @{ "StoreLogo.png" = 50; "Square44x44Logo.png" = 44; "Square150x150Logo.png" = 150 }
    foreach ($logo in $logos.GetEnumerator()) {
        $bitmap = [System.Drawing.Bitmap]::new($icon, $logo.Value, $logo.Value)
        try {
            $bitmap.Save((Join-Path $logoDir $logo.Key), [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $bitmap.Dispose()
        }
    }
} finally {
    $icon.Dispose()
}
Copy-Item -LiteralPath (Join-Path $logoDir "StoreLogo.png") -Destination $OutDir -Force

$msix = Join-Path $OutDir "TypeMate.ContextMenu.msix"
if (Test-Path $msix) {
    Remove-Item $msix -Force
}

Write-Host "Packing sparse MSIX..."
& $makeappx pack /d $layout /p $msix /nv
if ($LASTEXITCODE -ne 0) {
    throw "MakeAppx failed with exit $LASTEXITCODE"
}

$certDir = Join-Path $OutDir "certs"
New-Item -ItemType Directory -Force -Path $certDir | Out-Null
$cer = Join-Path $certDir "TypeMate-ContextMenu.cer"

$existing = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert -ErrorAction SilentlyContinue |
    Where-Object { $_.Subject -eq "CN=TypeMate Local" } |
    Select-Object -First 1
if (-not $existing) {
    Write-Host "Creating self-signed code signing certificate..."
    $existing = New-SelfSignedCertificate `
        -Type CodeSigningCert `
        -Subject "CN=TypeMate Local" `
        -KeyUsage DigitalSignature `
        -FriendlyName "TypeMate Context Menu" `
        -CertStoreLocation "Cert:\CurrentUser\My" `
        -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3", "2.5.29.19={text}") `
        -NotAfter (Get-Date).AddYears(10)
}

Export-Certificate -Cert $existing -FilePath $cer -Type CERT | Out-Null

Write-Host "Signing MSIX..."
& $signtool sign /fd SHA256 /s My /sha1 $existing.Thumbprint $msix
if ($LASTEXITCODE -ne 0) {
    throw "signtool failed with exit $LASTEXITCODE"
}

Remove-Item $layout -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Built:"
Write-Host "  $dll"
Write-Host "  $msix"
