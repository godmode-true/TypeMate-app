function Update-TypeMateShortcuts {
    param(
        [Parameter(Mandatory)][string] $Executable,
        [Parameter(Mandatory)][string] $IconFile,
        [switch] $CreateDesktop,
        [switch] $CreateStartMenu
    )

    if (-not ('TypeMateShellRefresh' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;

public static class TypeMateShellRefresh {
    [DllImport("shell32.dll", EntryPoint = "SHChangeNotify", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern void Notify(int eventId, uint flags, string path, System.IntPtr unused);

    public static void Update(string path) {
        Notify(0x2000, 0x2005, path, System.IntPtr.Zero);
    }
}
'@
    }

    $target = [System.IO.Path]::GetFullPath($Executable)
    $targetDirectory = Split-Path -Parent $target
    $iconHash = (Get-FileHash -LiteralPath $IconFile -Algorithm SHA256).Hash.Substring(0, 12).ToLowerInvariant()
    $shortcutIcon = Join-Path $targetDirectory "TypeMate-$iconHash.ico"
    $shell = New-Object -ComObject WScript.Shell
    $locations = @(
        @{ Directory = [Environment]::GetFolderPath('Desktop'); Create = $CreateDesktop },
        @{ Directory = [Environment]::GetFolderPath('Programs'); Create = $CreateStartMenu }
    )
    foreach ($location in $locations) {
        if ([string]::IsNullOrWhiteSpace($location.Directory)) { continue }
        $shortcutPath = Join-Path $location.Directory 'TypeMate.lnk'
        $exists = Test-Path -LiteralPath $shortcutPath -PathType Leaf
        if (-not $exists -and -not $location.Create) { continue }

        $shortcut = $shell.CreateShortcut($shortcutPath)
        if ($exists -and $shortcut.TargetPath -ine $target) { continue }
        if (-not (Test-Path -LiteralPath $shortcutIcon -PathType Leaf)) {
            Copy-Item -LiteralPath $IconFile -Destination $shortcutIcon
        }
        if ($exists -and $shortcut.IconLocation -eq "$shortcutIcon,0") { continue }

        if (-not $exists) {
            $shortcut.TargetPath = $target
            $shortcut.WorkingDirectory = $targetDirectory
        }
        $shortcut.IconLocation = "$shortcutIcon,0"
        $shortcut.Save()
        [TypeMateShellRefresh]::Update($shortcutPath)
    }
    [TypeMateShellRefresh]::Update($target)
}
