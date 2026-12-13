const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

test("Windows PowerShell installs JetBrains Mono when the user font values are missing", {
  skip: process.platform !== "win32",
}, (t) => {
  const temporary = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(temporary, "TypeMate чистая установка "));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), temporary);
    fs.rmSync(root, { recursive: true, force: true, maxRetries: 10 });
  });

  const installer = path.resolve(__dirname, "../scripts/install-release.ps1");
  const sourceFonts = path.resolve(__dirname, "../resources/vscode/jetbrains-mono");
  const fixtureFonts = path.join(root, "fonts");
  fs.mkdirSync(fixtureFonts);
  for (const style of ["Regular", "Bold", "Italic", "BoldItalic"]) {
    const file = "JetBrainsMono-" + style + ".ttf";
    fs.copyFileSync(path.join(sourceFonts, file), path.join(fixtureFonts, file));
  }

  const fixture = path.join(root, "fonts-test.ps1");
  const script = String.raw`
param([string] $Installer)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$env:PSModulePath = [IO.Path]::Combine($PSHOME, "Modules") + [IO.Path]::PathSeparator + $env:PSModulePath
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$ast = [Management.Automation.Language.Parser]::ParseFile($Installer, [ref]$null, [ref]$null)
$functions = @(
    foreach ($name in @("Get-RegisteredFontFile", "Install-TranscriberFont")) {
        $node = $ast.Find({ param($item)
            $item -is [Management.Automation.Language.FunctionDefinitionAst] -and $item.Name -ceq $name
        }, $true)
        if (-not $node) { throw "Installer function missing: $name" }
        $node.Extent.Text
    }
)
$module = Join-Path $PSScriptRoot "font-functions.ps1"
[IO.File]::WriteAllLines($module, $functions, [Text.UTF8Encoding]::new($true))
. $module

Add-Type @'
using System.Runtime.InteropServices;
public static class TypeMateFontFixture {
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
    public static extern bool RemoveFontResource(string fileName);
}
'@

$env:LOCALAPPDATA = Join-Path $PSScriptRoot "Local"
$fontDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
$fixtureKey = "Software\TypeMate-Install-Test-" + [guid]::NewGuid().ToString("N")
$userFonts = "HKEY_CURRENT_USER\$fixtureKey\UserFonts"
$systemFonts = "HKEY_CURRENT_USER\$fixtureKey\SystemFonts"
$styles = [ordered]@{ Regular = "Regular"; Bold = "Bold"; Italic = "Italic"; BoldItalic = "Bold Italic" }

try {
    [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$fixtureKey\UserFonts").Dispose()
    [void][IO.Directory]::CreateDirectory($fontDirectory)
    [IO.File]::WriteAllText((Join-Path $fontDirectory "JetBrainsMono-Regular.ttf"), "interrupted copy")
    Install-TranscriberFont -UserFonts $userFonts -SystemFonts $systemFonts

    $timestamps = @{}
    foreach ($style in $styles.Keys) {
        $label = "JetBrains Mono $($styles[$style]) (TrueType)"
        $name = "JetBrainsMono-$style.ttf"
        $target = Join-Path $fontDirectory $name
        if ([Microsoft.Win32.Registry]::GetValue($userFonts, $label, $null) -cne $target) {
            throw "Font registration missing: $label"
        }
        if ((Get-FileHash -LiteralPath $target).Hash -cne (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "fonts\$name")).Hash) {
            throw "Incorrect font contents: $name"
        }
        $timestamps[$target] = [IO.File]::GetLastWriteTimeUtc($target)
    }

    Install-TranscriberFont -UserFonts $userFonts -SystemFonts $systemFonts
    foreach ($target in $timestamps.Keys) {
        if ([IO.File]::GetLastWriteTimeUtc($target) -ne $timestamps[$target]) {
            throw "Existing font was rewritten on repeat: $target"
        }
    }
} finally {
    foreach ($style in $styles.Keys) {
        $file = Join-Path $fontDirectory "JetBrainsMono-$style.ttf"
        if ([IO.File]::Exists($file)) { [void][TypeMateFontFixture]::RemoveFontResource($file) }
    }
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($fixtureKey, $false)
}
`;
  fs.writeFileSync(fixture, "\uFEFF" + script, "utf8");
  const result = spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", fixture, "-Installer", installer,
  ], { encoding: "utf8", windowsHide: true, timeout: 30_000 });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stdout + "\n" + result.stderr);
});

test("installer retries an interrupted download from a clean file and checks the mirror's bytes", {
  skip: process.platform !== "win32",
}, (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-download-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }));
  const fixture = path.join(root, "download.ps1");
  fs.writeFileSync(fixture, "\uFEFF" + String.raw`
param([string] $Installer)
$ErrorActionPreference = "Stop"
$env:PSModulePath = [IO.Path]::Combine($PSHOME, "Modules") + [IO.Path]::PathSeparator + $env:PSModulePath
$ast = [Management.Automation.Language.Parser]::ParseFile($Installer, [ref]$null, [ref]$null)
$download = $ast.Find({ param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq "Get-ReleaseDownload"
}, $true)
. ([scriptblock]::Create($download.Extent.Text))
function Write-InstallProgress {}
function Invoke-WebRequest([switch] $UseBasicParsing, $Uri, $TimeoutSec, $OutFile) {
    if ($Uri -eq "primary") {
        [IO.File]::WriteAllText($OutFile, "partial")
        throw [Net.WebException]::new("interrupted")
    }
    if ([IO.File]::Exists($OutFile)) { throw "Partial download still present" }
    [IO.File]::WriteAllText($OutFile, $Uri)
}
$expected = Join-Path $PSScriptRoot "expected"
[IO.File]::WriteAllText($expected, "ok")
$hash = (Get-FileHash -LiteralPath $expected).Hash
$file = Get-ReleaseDownload "package" @("primary", "ok") $hash $PSScriptRoot "fixture"
if ([IO.File]::ReadAllText($file) -ne "ok") { throw "Missing fallback" }
try {
    Get-ReleaseDownload "other" @("primary", "wrong") $hash $PSScriptRoot "fixture"
    throw "Accepted a corrupted download"
} catch {
    if ($_.Exception.Message -notlike "*Контрольная сумма*") { throw }
}
`);
  const result = spawnSync("powershell.exe", [
    "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", fixture,
    "-Installer", path.resolve(__dirname, "../scripts/install-release.ps1"),
  ], { encoding: "utf8", windowsHide: true, timeout: 30_000 });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stdout + result.stderr);
});
