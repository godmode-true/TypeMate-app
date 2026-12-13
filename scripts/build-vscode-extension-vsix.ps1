param(
    [string] $OutputPath,
    [switch] $ListInputs
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repoRoot "vscode-extension\typemate-vscode"
$manifestPath = Join-Path $source "package.json"

# The cache and the package must use the same inputs, including the webview.
$inputs = foreach ($name in @("package.json", "extension.js", "README.md", "icon.png", "tenge.woff", "lib", "media", "dictionaries")) {
    $path = Join-Path $source $name
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing extension input: $path" }
    $path
}
if ($ListInputs) { return $inputs }

$package = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifestPath | ConvertFrom-Json

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $repoRoot "resources\vscode\typemate-vscode.vsix"
}

$outputFullPath = [System.IO.Path]::GetFullPath($OutputPath)
$outputDir = Split-Path -Parent $outputFullPath
$stagingRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("typemate-vsix-" + [guid]::NewGuid().ToString("N"))
$extensionRoot = Join-Path $stagingRoot "extension"

function Escape-XmlText([string] $Value) {
    return [System.Security.SecurityElement]::Escape($Value)
}

try {
    New-Item -ItemType Directory -Force -Path $outputDir, $extensionRoot | Out-Null
    Copy-Item -LiteralPath $inputs -Destination $extensionRoot -Recurse -Force

    $displayName = Escape-XmlText $package.displayName
    $description = Escape-XmlText $package.description
    $publisher = Escape-XmlText $package.publisher
    $name = Escape-XmlText $package.name
    $version = Escape-XmlText $package.version
    $engine = Escape-XmlText $package.engines.vscode

    @"
<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="json" ContentType="application/json" />
  <Default Extension="js" ContentType="application/javascript" />
  <Default Extension="md" ContentType="text/markdown" />
  <Default Extension="txt" ContentType="text/plain" />
  <Default Extension="woff" ContentType="font/woff" />
  <Default Extension="png" ContentType="image/png" />
  <Default Extension="bin" ContentType="application/octet-stream" />
  <Default Extension="vsixmanifest" ContentType="text/xml" />
</Types>
"@ | Set-Content -LiteralPath (Join-Path $stagingRoot "[Content_Types].xml") -Encoding UTF8

    @"
<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
  <Metadata>
    <Identity Id="$name" Version="$version" Language="en-US" Publisher="$publisher" />
    <DisplayName>$displayName</DisplayName>
    <Description xml:space="preserve">$description</Description>
    <Icon>extension/icon.png</Icon>
    <Categories>Other</Categories>
    <GalleryFlags>Private</GalleryFlags>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value="$engine" />
    </Properties>
  </Metadata>
  <Installation>
    <InstallationTarget Id="Microsoft.VisualStudio.Code" />
  </Installation>
  <Dependencies />
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true" />
    <Asset Type="Microsoft.VisualStudio.Code.Content" Path="extension" Addressable="true" />
    <Asset Type="Microsoft.VisualStudio.Services.Icons.Default" Path="extension/icon.png" Addressable="true" />
  </Assets>
</PackageManifest>
"@ | Set-Content -LiteralPath (Join-Path $stagingRoot "extension.vsixmanifest") -Encoding UTF8

    # Windows PowerShell's Compress-Archive can use backslashes inside the
    # ZIP. Always write portable entry names for VS Code and release checks.
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $files = Get-ChildItem -LiteralPath $stagingRoot -Recurse -File -Force
    $archivePath = Join-Path $stagingRoot "typemate-vscode.zip"
    $archive = [IO.Compression.ZipFile]::Open($archivePath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $files) {
            $entry = $file.FullName.Substring($stagingRoot.Length + 1).Replace('\', '/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $entry)
        }
    } finally { $archive.Dispose() }
    Move-Item -LiteralPath $archivePath -Destination $outputFullPath -Force
    Write-Host "Built VSIX $outputFullPath"
} finally {
    if (Test-Path -LiteralPath $stagingRoot) {
        Remove-Item -LiteralPath $stagingRoot -Recurse -Force
    }
}
