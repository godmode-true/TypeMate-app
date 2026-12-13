class VSCodeExtensionSetup {
    static publisher := "typemate"
    static name := "typemate-vscode"
    static version := ""
    static settingsSection := "VSCodeExtension"
    static missingCheckIntervalMs := 60000
    static installedCheckIntervalMs := 300000
    static checkTimerCallback := ""
    static installedNoticeShown := false
    static failedNoticeShown := false

    static Init() {
        if AppUpdate.IsManaged() {
            this.checkTimerCallback := ObjBindMethod(this, "InstallManagedVsix")
            this.InstallManagedVsix()
            return
        }

        this.checkTimerCallback := ObjBindMethod(this, "InstallIfPossible")
        this.InstallIfPossible()
        ; Update the transcription profile even when the extension is current.
        try VSCodeExtensionSettings.ScheduleSyncToProfiles()
    }

    static InstallManagedVsix(*) {
        editor := this.FindStableVSCode()
        folder := AppPaths.RuntimeFile("vscode-extension")
        vsix := folder "\typemate-vscode.vsix"
        script := folder "\setup-transcriber-profile.ps1"
        profile := folder "\transcriber-profile.json"
        if !editor.found || !FileExist(vsix) || !FileExist(script) || !FileExist(profile)
            return this.ScheduleNextCheck(false)

        version := this.SourceVersion(folder "\typemate-vscode")
        SplitPath(editor.path, , &editorDirectory)
        cli := editorDirectory "\bin\code.cmd"
        if !FileExist(cli) || !RegExMatch(version, "^\d+\.\d+\.\d+$")
            return this.ScheduleNextCheck(false)

        marker := AppPaths.UserDataFile("vscode-profile-repair.version")
        revision := AppUpdate.Version() "|" version
        profiles := this.ProfileNames()
        try {
            if !this.ContainsValue(profiles, "Transcriber") || !FileExist(marker)
                || Trim(FileRead(marker, "UTF-8")) != revision {
                powershell := EnvGet("SystemRoot") "\System32\WindowsPowerShell\v1.0\powershell.exe"
                command := this.QuoteArg(powershell) " -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "
                    . this.QuoteArg(script) " -CodeCli " this.QuoteArg(cli) " -VsixPath " this.QuoteArg(vsix)
                    . " -ProfilePath " this.QuoteArg(profile) " -ManagedRepair -ExtensionVersion " version
                exitCode := HiddenProcess.RunWait(command, A_ScriptDir, 180000)
                if exitCode != 0 || !this.ContainsValue(this.ProfileNames(), "Transcriber")
                    throw Error("Не удалось подготовить Transcriber в VS Code (код " exitCode ").")

                ; Older TypeMate installs can still have a second, explicitly used profile.
                if this.ContainsValue(profiles, "TypeMate") {
                    command := A_ComSpec ' /d /s /c "' this.QuoteArg(cli) ' --profile TypeMate --install-extension '
                        . this.QuoteArg(vsix) '"'
                    if HiddenProcess.RunWait(command, A_ScriptDir, 60000) != 0
                        throw Error("Не удалось обновить расширение в профиле TypeMate.")
                }
                AppUtil.WriteTextAtomic(marker, revision, "UTF-8-RAW")
                this.NotifyInstalledIfNeeded(version)
            }
            this.version := version
            SetTimer(this.checkTimerCallback, 0)
        } catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("VSCodeExtensionSetup.InstallManagedVsix", err))
            this.ScheduleNextCheck(false)
        }
    }

    static OpenTranscript(path, editor := "") {
        if !IsObject(editor)
            editor := this.FindStableVSCode()
        if !editor.found
            throw Error("Microsoft VS Code не найден.")
        mode := this.TranscriptWindowMode(editor.path)
        Run(AppUtil.QuoteArg(editor.path) ' --profile "Transcriber" --locale ru ' mode " " AppUtil.QuoteArg(path), , "Max")
    }

    static TranscriptWindowMode(editorPath) {
        ; --reuse-window targets the last active editor, even with --profile.
        ; Only open a separate window if the available editors use another profile.
        otherProfile := false
        for hwnd in WinGetList("ahk_exe " editorPath) {
            try {
                title := WinGetTitle(hwnd)
                if !RegExMatch(title, "(?:^| - )Visual Studio Code$")
                    continue
                if !RegExMatch(title, AppController.transcriberWindowTitle) {
                    otherProfile := true
                    continue
                }
                if otherProfile {
                    WinActivate(hwnd)
                    if !WinWaitActive(hwnd, , 0.4)
                        continue
                }
                return "--reuse-window"
            }
        }
        return otherProfile ? "--new-window" : "--reuse-window"
    }

    static InstallIfPossible(*) {
        sourceDir := this.SourceDir()
        vsixPath := this.VsixPath()
        editor := this.FindStableVSCode()

        if (sourceDir = "" && vsixPath = "") {
            this.ScheduleNextCheck(false)
            return false
        }

        if (this.ExtensionInstallTargets().Length = 0) {
            this.ScheduleNextCheck(false)
            return false
        }

        versionDir := sourceDir != "" ? sourceDir : AppPaths.RuntimeFile("vscode-extension\typemate-vscode")
        this.version := this.SourceVersion(versionDir)
        installTargets := this.ExtensionInstallTargets()
        needsInstall := false
        for targetDir in installTargets {
            if !this.ExtensionIsCurrent(sourceDir, targetDir) {
                needsInstall := true
                break
            }
        }

        if !needsInstall {
            this.RefreshRuntimeVsix(vsixPath)
            cleanupChanged := this.RemoveOldExtensionVersions()
            profilesChanged := editor.found ? this.InstallIntoProfilesIfNeeded(editor.path) : false
            this.RestoreSourceInstallAfterProfileUpdate(sourceDir, installTargets, profilesChanged)
            cleanupChanged := this.RemoveOldExtensionVersions() || cleanupChanged
            if (editor.found)
                this.MarkInstalled(editor.path, profilesChanged || cleanupChanged)
            this.ScheduleNextCheck(true)
            if (this.ReadActiveExtensionVersion() != "")
                this.NotifyInstalledIfNeeded()
            return true
        }

        try {
            cleanupChanged := this.RemoveOldExtensionVersions()
            for targetDir in installTargets {
                if this.ExtensionIsCurrent(sourceDir, targetDir)
                    continue

                if (sourceDir != "")
                    this.InstallFromSource(sourceDir, targetDir)
                else
                    this.InstallFromVsix(vsixPath, targetDir)

                if !this.ExtensionInstallLooksComplete(targetDir)
                    throw Error("TypeMate VS Code extension install is incomplete: lib/ is missing.")
            }

            this.RefreshRuntimeVsix(vsixPath)
            profilesChanged := editor.found ? this.InstallIntoProfilesIfNeeded(editor.path) : false
            this.RestoreSourceInstallAfterProfileUpdate(sourceDir, installTargets, profilesChanged)
            ; CLI install can recreate older folders from a stale package — scrub again.
            cleanupChanged := this.RemoveOldExtensionVersions() || cleanupChanged
            if (editor.found)
                this.MarkInstalled(editor.path, true)
            this.ScheduleNextCheck(true)
            this.NotifyInstalledIfNeeded()
            return true
        } catch as err {
            this.MarkFailed(err.Message)
            this.ScheduleNextCheck(false)
            return false
        }
    }

    static ScheduleNextCheck(installed) {
        if !IsObject(this.checkTimerCallback)
            return

        interval := installed ? this.installedCheckIntervalMs : this.missingCheckIntervalMs
        SetTimer(this.checkTimerCallback, interval)
    }

    static InstallFromSource(sourceDir, targetDir) {
        SplitPath targetDir, , &parentDir
        if (parentDir = "")
            throw Error("VS Code extensions directory is unavailable.")

        DirCreate(parentDir)
        DirCreate(targetDir)
        this.SyncExtensionDirectory(sourceDir, targetDir)
    }

    static SyncExtensionDirectory(sourceDir, targetDir) {
        if (sourceDir = "" || !DirExist(sourceDir))
            throw Error("TypeMate VS Code extension source is unavailable.")
        if (targetDir = "")
            throw Error("VS Code extensions directory is unavailable.")

        DirCreate(targetDir)
        command := A_ComSpec ' /c robocopy "'
            . sourceDir '" "'
            . targetDir '" /E /IS /IT /NFL /NDL /NJH /NJS /NC /NS /NP'
        exitCode := HiddenProcess.RunWait(command)
        if (exitCode > 7)
            throw Error("TypeMate VS Code extension sync failed (code " exitCode "). Close VS Code and retry if files are locked.")
    }

    static InstallFromVsix(vsixPath, targetDir) {
        vsixPath := Trim(vsixPath)
        if (vsixPath = "" || !FileExist(vsixPath))
            throw Error("TypeMate VS Code extension package not found.")

        SplitPath targetDir, , &parentDir
        if (parentDir = "")
            throw Error("VS Code extensions directory is unavailable.")

        DirCreate(parentDir)
        stagingDir := AppPaths.UserDataFile("vscode-extension-staging")
        if DirExist(stagingDir)
            DirDelete(stagingDir, true)
        DirCreate(stagingDir)

        psCommand := "Add-Type -AssemblyName System.IO.Compression.FileSystem; "
            . "[System.IO.Compression.ZipFile]::ExtractToDirectory('"
            . AppUtil.EscapePowerShellSingleQuoted(vsixPath)
            . "', '"
            . AppUtil.EscapePowerShellSingleQuoted(stagingDir)
            . "')"
        command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' . psCommand . '"'
        if (HiddenProcess.RunWait(command) != 0)
            throw Error("Failed to unpack TypeMate VS Code extension.")

        extractedDir := stagingDir "\extension"
        if !DirExist(extractedDir) || !FileExist(extractedDir "\lib\document-decorations.js")
            throw Error("TypeMate VS Code extension package is invalid.")

        DirCreate(targetDir)
        this.SyncExtensionDirectory(extractedDir, targetDir)
        try DirDelete(stagingDir, true)
    }

    static RemoveOldExtensionVersions() {
        currentName := this.TargetName()
        changed := this.RemoveCursorExtensionInstalls()
        if ProcessExist("Code.exe")
            return changed
        for parentDir in this.ExtensionsDirs() {
            if (parentDir = "" || !DirExist(parentDir))
                continue

            Loop Files parentDir "\" this.publisher "." this.name "-*", "D" {
                if (A_LoopFileName = currentName)
                    continue

                try {
                    DirDelete(A_LoopFileFullPath, true)
                    changed := true
                }
            }
        }
        return changed
    }

    static ExtensionIsCurrent(sourceDir, targetDir) {
        if !this.ExtensionInstallLooksComplete(targetDir)
            return false

        if (sourceDir = "")
            return this.SourceVersion(targetDir) = this.version

        for fileName in this.AssetFiles() {
            sourcePath := sourceDir "\" fileName
            targetPath := targetDir "\" fileName

            if !FileExist(sourcePath) || !FileExist(targetPath)
                return false

            if (FileRead(sourcePath, "UTF-8") != FileRead(targetPath, "UTF-8"))
                return false
        }

        for fileName in this.LibAssetFiles(sourceDir) {
            sourcePath := sourceDir "\lib\" fileName
            targetPath := targetDir "\lib\" fileName

            if !FileExist(sourcePath) || !FileExist(targetPath)
                return false

            if (FileRead(sourcePath, "UTF-8") != FileRead(targetPath, "UTF-8"))
                return false
        }

        return true
    }

    static LibAssetFiles(sourceDir) {
        libDir := sourceDir "\lib"
        if !DirExist(libDir)
            return []

        files := []
        Loop Files, libDir "\*.js", "F" {
            files.Push(A_LoopFileName)
        }
        return files
    }

    static ExtensionInstallLooksComplete(targetDir) {
        return DirExist(targetDir)
            && FileExist(targetDir "\extension.js")
            && FileExist(targetDir "\lib\document-decorations.js")
            && FileExist(targetDir "\media\problem-review.js")
            && FileExist(targetDir "\dictionaries\ru_RU.bin")
            && FileExist(targetDir "\tenge.woff")
    }

    ; `code --install-extension --force` replaces the live extension directory with
    ; the VSIX payload. In source mode that package can lag behind current files, so
    ; always restore source after the one-time profile registration. Otherwise every
    ; five-minute health check sees a mismatch and deletes/reinstalls the extension.
    static RestoreSourceInstallAfterProfileUpdate(sourceDir, installTargets, profilesChanged) {
        if !profilesChanged || sourceDir = ""
            return false

        for targetDir in installTargets {
            this.InstallFromSource(sourceDir, targetDir)
            if !this.ExtensionInstallLooksComplete(targetDir)
                throw Error("TypeMate VS Code extension source restore is incomplete: lib/ is missing.")
        }
        return true
    }

    static InstallIntoProfilesIfNeeded(vscodePath) {
        vsixPath := this.VsixPath()
        codeCli := this.CodeCliPath(vscodePath)
        if (vsixPath = "" || codeCli = "")
            return false

        profileNames := this.ProfileNames()
        fingerprint := this.ProfileInstallFingerprint(profileNames, vsixPath)
        lastFingerprint := IniRead(this.SettingsPath(), this.settingsSection, "profileInstallFingerprint", "")
        if (lastFingerprint = fingerprint)
            return false

        if (!this.ContainsValue(profileNames, "Transcriber") && !this.ContainsValue(profileNames, "TypeMate"))
            this.TryInstallVsixBestEffort(codeCli, vsixPath, "")
        else if this.DefaultProfileHasExtension()
            this.TryInstallVsixBestEffort(codeCli, vsixPath, "")
        this.EnableExtensionInProfiles(this.TargetDir())

        DirCreate(AppPaths.UserDataDir())
        IniWrite(fingerprint, this.SettingsPath(), this.settingsSection, "profileInstallFingerprint")
        IniWrite(this.JoinValues(profileNames, "|"), this.SettingsPath(), this.settingsSection, "profileNames")
        return true
    }

    static DefaultProfileHasExtension() {
        registry := this.ExtensionsDir() "\extensions.json"
        try return InStr(FileRead(registry, "UTF-8"), '"' this.publisher "." this.name '"') > 0
        return false
    }

    static ProfileInstallFingerprint(profileNames, vsixPath := "") {
        if (vsixPath = "")
            vsixPath := this.VsixPath()
        helperPath := this.ProfileInstallerPath()
        return this.version "|" this.JoinValues(profileNames, "|") "|" this.FileStamp(vsixPath) "|" this.FileStamp(helperPath)
    }

    static FileStamp(path) {
        path := Trim(path)
        if (path = "" || !FileExist(path))
            return ""

        try modified := FileGetTime(path, "M")
        catch
            modified := ""
        try size := FileGetSize(path)
        catch
            size := ""
        return modified ":" size
    }

    static TryInstallVsixBestEffort(codeCli, vsixPath, profileName) {
        if (codeCli = "" || vsixPath = "")
            return

        if (profileName = "")
            command := this.QuoteArg(codeCli) " --install-extension " this.QuoteArg(vsixPath) " --force"
        else
            command := this.QuoteArg(codeCli) " --profile " this.QuoteArg(profileName) " --install-extension " this.QuoteArg(vsixPath) " --force"

        exitCode := HiddenProcess.RunWait(A_ComSpec ' /d /s /c "' command '"')
        if (exitCode = 0)
            return

        if this.ExtensionInstallLooksComplete(this.TargetDir())
            return

        target := profileName = "" ? "default profile" : "profile " profileName
        throw Error("VS Code CLI failed to install TypeMate extension into " target ".")
    }

    static EnableExtensionInProfiles(extensionDir) {
        helperPath := this.ProfileInstallerPath()
        if (helperPath = "")
            return false

        extensionId := this.publisher "." this.name
        command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File '
            . this.QuoteArg(helperPath)
            . " -ExtensionDir " this.QuoteArg(extensionDir)
            . " -ExtensionId " this.QuoteArg(extensionId)
            . " -Version " this.QuoteArg(this.version)

        exitCode := HiddenProcess.RunWait(command)
        if (exitCode != 0)
            throw Error("VS Code profile extension merge failed.")

        return true
    }

    static CodeCliPath(vscodePath) {
        candidates := []
        vscodePath := Trim(vscodePath)

        if (vscodePath != "") {
            SplitPath(vscodePath, , &vscodeDir)
            this.AddCodeCliCandidate(candidates, vscodeDir "\bin\code.cmd")
        }

        localAppData := AppPaths.LocalAppDataDir()
        programFiles := EnvGet("ProgramFiles")
        programFilesX86 := EnvGet("ProgramFiles(x86)")

        this.AddCodeCliCandidate(candidates, localAppData "\Programs\Microsoft VS Code\bin\code.cmd")
        this.AddCodeCliCandidate(candidates, localAppData "\Programs\cursor\resources\app\bin\cursor.cmd")
        if (programFiles != "")
            this.AddCodeCliCandidate(candidates, programFiles "\Microsoft VS Code\bin\code.cmd")
        if (programFilesX86 != "")
            this.AddCodeCliCandidate(candidates, programFilesX86 "\Microsoft VS Code\bin\code.cmd")

        for path in candidates {
            if FileExist(path)
                return path
        }

        return ""
    }

    static AddCodeCliCandidate(candidates, path) {
        path := Trim(path)
        lowerPath := StrLower(path)
        if (path = ""
            || (!InStr(lowerPath, "\microsoft vs code\bin\code.cmd")
                && !InStr(lowerPath, "\cursor\resources\app\bin\cursor.cmd")))
            return

        for existing in candidates {
            if (StrLower(existing) = StrLower(path))
                return
        }

        candidates.Push(path)
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static ProfileNames() {
        names := []
        storagePath := A_AppData "\Code\User\globalStorage\storage.json"
        if !FileExist(storagePath)
            return names

        try text := FileRead(storagePath, "UTF-8")
        catch
            return names

        start := InStr(text, '"userDataProfiles"')
        if (start <= 0)
            return names

        start := InStr(text, "[", , start)
        end := InStr(text, "]", , start)
        if (start <= 0 || end <= start)
            return names

        profilesJson := SubStr(text, start, end - start + 1)
        pos := 1
        while RegExMatch(profilesJson, '"name"\s*:\s*"((?:\\.|[^"\\])*)"', &match, pos) {
            name := this.JsonUnescape(match[1])
            if (name != "" && !this.ContainsValue(names, name))
                names.Push(name)
            pos := match.Pos + match.Len
        }

        return names
    }

    static JsonUnescape(value) {
        return AppUtil.JsonUnescape(value)
    }

    static ContainsValue(values, needle) {
        for value in values {
            if (value = needle)
                return true
        }
        return false
    }

    static JoinValues(values, separator) {
        result := ""
        for value in values {
            if (A_Index > 1)
                result .= separator
            result .= value
        }
        return result
    }

    static FindCursor() {
        localAppData := AppPaths.LocalAppDataDir()
        candidates := [
            localAppData "\Programs\cursor\Cursor.exe",
            localAppData "\Programs\Cursor\Cursor.exe"
        ]

        for path in candidates {
            if FileExist(path)
                return { found: true, path: path, kind: "cursor" }
        }

        return { found: false, path: "", kind: "" }
    }

    static FindStableVSCode() {
        candidates := []
        localAppData := AppPaths.LocalAppDataDir()
        programFiles := EnvGet("ProgramFiles")
        programFilesX86 := EnvGet("ProgramFiles(x86)")

        this.AddCodeCandidate(candidates, localAppData "\Programs\Microsoft VS Code\Code.exe")
        if (programFiles != "")
            this.AddCodeCandidate(candidates, programFiles "\Microsoft VS Code\Code.exe")
        if (programFilesX86 != "")
            this.AddCodeCandidate(candidates, programFilesX86 "\Microsoft VS Code\Code.exe")

        for key in this.AppPathRegistryKeys() {
            try this.AddCodeCandidate(candidates, RegRead(key))
            try this.AddCodeCandidate(candidates, RegRead(key, "Path") "\Code.exe")
        }

        for path in candidates {
            if FileExist(path)
                return { found: true, path: path, kind: "vscode" }
        }

        return { found: false, path: "", kind: "" }
    }

    static AddCodeCandidate(candidates, path) {
        path := this.NormalizeCodePath(path)
        if (path = "" || !InStr(StrLower(path), "\microsoft vs code\code.exe"))
            return

        for existing in candidates {
            if (StrLower(existing) = StrLower(path))
                return
        }

        candidates.Push(path)
    }

    static NormalizeCodePath(path) {
        path := Trim(path)
        if (path = "")
            return ""

        if (SubStr(path, 1, 1) = '"') {
            endQuote := InStr(path, '"', , 2)
            if (endQuote > 2)
                path := SubStr(path, 2, endQuote - 2)
        }

        commaPos := InStr(path, ",")
        if (commaPos > 0)
            path := SubStr(path, 1, commaPos - 1)

        path := Trim(path)
        if InStr(FileExist(path), "D")
            return path "\Code.exe"

        return path
    }

    static SourceDir() {
        candidates := [
            A_ScriptDir "\vscode-extension\typemate-vscode",
            A_ScriptDir "\..\vscode-extension\typemate-vscode",
            A_ScriptDir "\..\..\vscode-extension\typemate-vscode",
            AppPaths.RuntimeFile("vscode-extension\typemate-vscode")
        ]

        for dir in candidates {
            if (dir != "" && DirExist(dir) && FileExist(dir "\lib\document-decorations.js"))
                return dir
        }

        return ""
    }

    static SourceVersion(sourceDir := "") {
        if (sourceDir = "")
            sourceDir := this.SourceDir()

        manifestPath := sourceDir != "" ? sourceDir "\package.json" : ""
        if (manifestPath != "" && FileExist(manifestPath)) {
            try {
                manifest := FileRead(manifestPath, "UTF-8")
                if RegExMatch(manifest, '"version"\s*:\s*"([^"]+)"', &match)
                    return match[1]
            }
        }

        return this.version
    }

    static VsixPath() {
        ; Prefer the newest package. A stale Runtime copy used to win and
        ; `code --install-extension` quietly downgraded VS Code back to 0.2.x.
        candidates := [
            A_ScriptDir "\resources\vscode\typemate-vscode.vsix",
            A_ScriptDir "\..\resources\vscode\typemate-vscode.vsix",
            A_ScriptDir "\..\..\resources\vscode\typemate-vscode.vsix",
            AppPaths.RuntimeFile("vscode-extension\typemate-vscode.vsix")
        ]

        bestPath := ""
        bestTime := ""
        for path in candidates {
            if !FileExist(path)
                continue
            try modified := FileGetTime(path, "M")
            catch
                modified := ""
            if (bestPath = "" || modified > bestTime) {
                bestPath := path
                bestTime := modified
            }
        }

        return bestPath
    }

    static RefreshRuntimeVsix(vsixPath := "") {
        if (vsixPath = "")
            vsixPath := this.VsixPath()
        if (vsixPath = "" || !FileExist(vsixPath))
            return false

        runtimeVsix := AppPaths.RuntimeFile("vscode-extension\typemate-vscode.vsix")
        if (StrLower(vsixPath) = StrLower(runtimeVsix))
            return true

        try {
            DirCreate(AppPaths.RuntimeFile("vscode-extension"))
            FileCopy(vsixPath, runtimeVsix, 1)
            return true
        } catch {
            return false
        }
    }

    static ProfileInstallerPath() {
        candidates := [
            AppPaths.RuntimeFile("vscode-extension\install-profile-extension.ps1"),
            A_ScriptDir "\resources\vscode\install-profile-extension.ps1"
        ]

        for path in candidates {
            if FileExist(path)
                return path
        }

        return ""
    }

    static ExtensionInstallTargets() {
        targets := []
        for extensionsDir in this.ExtensionsDirs() {
            if (extensionsDir != "")
                targets.Push(extensionsDir "\" this.TargetName())
        }
        return targets
    }

    static TargetDir() {
        return this.ExtensionsDirs()[1] "\" this.TargetName()
    }

    static ExtensionsDirs() {
        dirs := []
        userProfile := EnvGet("USERPROFILE")
        if (userProfile = "")
            return dirs

        ; Install into VS Code only. Cursor must not load TypeMate (typing load + duplicate VLC/Sage work).
        dirs.Push(userProfile "\.vscode\extensions")
        return dirs
    }

    static CursorExtensionsDir() {
        userProfile := EnvGet("USERPROFILE")
        if (userProfile = "")
            return ""
        return userProfile "\.cursor\extensions"
    }

    static RemoveCursorExtensionInstalls() {
        parentDir := this.CursorExtensionsDir()
        if (parentDir = "" || !DirExist(parentDir))
            return false

        changed := false
        Loop Files parentDir "\" this.publisher "." this.name "-*", "D" {
            try {
                DirDelete(A_LoopFileFullPath, true)
                changed := true
            }
        }
        return changed
    }

    static ExtensionsDir() {
        dirs := this.ExtensionsDirs()
        return dirs.Length > 0 ? dirs[1] : ""
    }

    static TargetName() {
        return this.publisher "." this.name "-" this.version
    }

    static AssetFiles() {
        return ["package.json", "extension.js", "README.md", "media\problem-review.js"]
    }

    static AppPathRegistryKeys() {
        return [
            "HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\Code.exe",
            "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\Code.exe",
            "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\Code.exe"
        ]
    }

    static ReadActiveExtensionVersion() {
        markerPath := AppPaths.UserDataDir() "\vscode-extension-active.json"
        if !FileExist(markerPath)
            return ""
        try {
            markerText := FileRead(markerPath, "UTF-8")
            if RegExMatch(markerText, '"version"\s*:\s*"([^"]+)"', &match)
                return match[1]
        } catch {
        }
        return ""
    }

    static NotifyInstalledIfNeeded(version := "") {
        if this.ReadActiveExtensionVersion() = (version != "" ? version : this.version)
            return

        if !ProcessExist("Code.exe")
            return

        if this.installedNoticeShown
            return

        this.installedNoticeShown := true
        DirCreate(AppPaths.UserDataDir())
        NotificationCenter.Show(
            "Расширение TypeMate обновлено",
            "VS Code загрузит новую версию при следующем запуске.",
            "success"
        )
    }

    static MarkInstalled(vscodePath, changed) {
        DirCreate(AppPaths.UserDataDir())
        IniWrite(this.version, this.SettingsPath(), this.settingsSection, "installedVersion")
        IniWrite(vscodePath, this.SettingsPath(), this.settingsSection, "vscodePath")
        IniWrite(changed ? "1" : "0", this.SettingsPath(), this.settingsSection, "changedOnLastCheck")
        IniWrite("0", this.SettingsPath(), this.settingsSection, "lastInstallFailed")
        IniWrite("", this.SettingsPath(), this.settingsSection, "lastError")
        this.failedNoticeShown := false
    }

    static MarkFailed(message) {
        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.settingsSection, "lastInstallFailed")
        IniWrite(message, this.SettingsPath(), this.settingsSection, "lastError")

        if !this.failedNoticeShown {
            this.failedNoticeShown := true
            NotificationCenter.Show("Не удалось установить расширение", message, "error")
        }
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}

class VSCodeExtensionSettings {
    static section := "VSCodeExtensionSettings"
    static syncDebounceMs := 300
    static syncTimerCallback := ""

    static BooleanSettings() {
        return [
            {
                id: "inlineAutocompleteEnabled",
                key: "typemate.inlineAutocompleteEnabled",
                title: "Подсказки по текущей расшифровке",
                description: "Подсказывает продолжение реплики серым текстом. Tab вставляет подсказку.",
                default: true
            },
            {
                id: "participantDictionaryAutocompleteEnabled",
                key: "typemate.participantDictionaryAutocompleteEnabled",
                title: "Подсказывать имена из всего словаря",
                description: "Добавлять к подсказкам имена, которые сейчас не назначены участникам.",
                default: false
            },
            {
                id: "wrongLayoutCorrectionEnabled",
                key: "typemate.wrongLayoutCorrectionEnabled",
                title: "Исправлять слова, набранные в неверной раскладке",
                description: "Исправляет русские и английские слова, набранные в соседней раскладке, после пробела или Enter.",
                default: true
            },
            {
                id: "hotstringHintStatusBarEnabled",
                key: "typemate.hotstringHintStatusBarEnabled",
                title: "Подсказки сокращений в статус-баре",
                description: "Показывает полную фразу для сокращения внизу VS Code.",
                default: true
            },
            {
                id: "hotstringHintEditorBadgeEnabled",
                key: "typemate.hotstringHintEditorBadgeEnabled",
                title: "Сокращения рядом со словом",
                description: "Показывает варианты раскрытия рядом с тем, что вы печатаете.",
                default: false
            },
            {
                id: "repeatedWordHighlightEnabled",
                key: "typemate.repeatedWordHighlightEnabled",
                title: "Подсветка повторов слов",
                description: "Отмечать соседние повторы вроде «не не» прямо в редакторе.",
                default: true
            },
            {
                id: "timecodeHighlightEnabled",
                key: "typemate.timecodeHighlightEnabled",
                title: "Подсветка тайм-кодов",
                description: "Выделять тайм-коды и интервалы в расшифровке.",
                default: true
            },
            {
                id: "speakerLabelHighlightEnabled",
                key: "typemate.speakerLabelHighlightEnabled",
                title: "Подсветка имён спикеров",
                description: "Выделять подписи модератора, интервьюера и респондентов в начале строк.",
                default: true
            },
            {
                id: "duplicateSpeakerHighlightEnabled",
                key: "typemate.duplicateSpeakerHighlightEnabled",
                title: "Проверка разметки спикеров",
                description: "Подсвечивать заливкой абзацы без имени спикера и соседние реплики с одинаковым именем.",
                default: true
            },
            {
                id: "problemStatusBarEnabled",
                key: "typemate.problemStatusBarEnabled",
                title: "Индикатор замечаний в статус-баре",
                description: "Показывать количество найденных текстовых замечаний в правой части VS Code.",
                default: true
            },
            {
                id: "capitalizationCorrectionEnabled",
                key: "typemate.capitalizationCorrectionEnabled",
                title: "Автоисправление регистра",
                description: "Включает все выбранные ниже правила для заглавных и строчных букв.",
                default: true
            },
            {
                id: "capitalizationCorrectionNamesEnabled",
                key: "typemate.capitalizationCorrectionNamesEnabled",
                title: "Имена участников",
                description: "Пишет имена из словаря и списка участников с заглавной буквы.",
                default: true
            },
            {
                id: "capitalizationCorrectionSentenceStartsEnabled",
                key: "typemate.capitalizationCorrectionSentenceStartsEnabled",
                title: "Начало предложения",
                description: "Пишет первое слово предложения с заглавной буквы после точки, вопроса или восклицания.",
                default: true
            },
            {
                id: "capitalizationCorrectionTwoInitialCapsEnabled",
                key: "typemate.capitalizationCorrectionTwoInitialCapsEnabled",
                title: "Две заглавные в начале слова",
                description: "Исправлять опечатки вроде «ПРивет» на «Привет».",
                default: true
            },
            {
                id: "capitalizationCorrectionApostropheCapsEnabled",
                key: "typemate.capitalizationCorrectionApostropheCapsEnabled",
                title: "Заглавная после апострофа",
                description: "Исправляет регистр после апострофа, например don'T → don't.",
                default: true
            },
            {
                id: "capitalizationCorrectionTrailingUppercaseBeforeCommaEnabled",
                key: "typemate.capitalizationCorrectionTrailingUppercaseBeforeCommaEnabled",
                title: "Заглавные перед запятой",
                description: "Исправлять случайные русские заглавные перед запятой.",
                default: true
            },
            {
                id: "doubleSpaceCommaEnabled",
                key: "typemate.doubleSpaceCommaEnabled",
                title: "Запятая по двойному пробелу",
                description: "Два быстрых пробела после слова, числа или времени вроде 02:00 ставят запятую и оставляют пробел.",
                default: true
            },
            {
                id: "formatAdjacentTimecodes",
                key: "typemate.formatAdjacentTimecodes",
                title: "Объединение соседних тайм-кодов",
                description: "Преобразовывать (01:22:56)(01:23:10) в один интервал.",
                default: true
            },
            {
                id: "expandParticipantDigitsOnBlankLine",
                key: "typemate.expandParticipantDigitsOnBlankLine",
                title: "Цифры участников в начале строки",
                description: "В начале строки клавиши 1–9, 0, − и = вставляют назначенные имена с двоеточием.",
                default: true
            },
            {
                id: "expandSpeakerRolesOnBlankLine",
                key: "typemate.expandSpeakerRolesOnBlankLine",
                title: "Модератор, респондент и интервьюер в начале строки",
                description: "В начале строки заглавные М, Р и И вставляют метки «Модератор», «Респондент» и «Интервьюер».",
                default: true
            },
            {
                id: "paragraphEndPeriodOnEnterEnabled",
                key: "typemate.paragraphEndPeriodOnEnterEnabled",
                title: "Точка при переходе на новую строку",
                description: "В TXT Enter добавляет точку в конце реплики. Знак внутри закрывающих кавычек уже завершает реплику.",
                default: true
            },
            {
                id: "russianQuoteCorrectionEnabled",
                key: "typemate.russianQuoteCorrectionEnabled",
                title: "Кавычки-ёлочки в прямой речи",
                description: "Оформляет внешние и вложенные кавычки при наборе и сохранении.",
                default: true
            },
            {
                id: "typingPunctuationEnabled",
                key: "typemate.typingPunctuationEnabled",
                title: "Пунктуация при наборе",
                description: "Исправляет пробелы вокруг знаков и оформляет многоточие при наборе текста.",
                default: true
            },
            {
                id: "emDashCorrectionEnabled",
                key: "typemate.emDashCorrectionEnabled",
                title: "Длинное тире после пробела",
                description: "Заменять дефис на —, если перед ним стоит пробел. Слова вроде «кто-то» не трогать.",
                default: true
            },
            {
                id: "hyphenCorrectionEnabled",
                key: "typemate.hyphenCorrectionEnabled",
                title: "Дефисы в составных словах",
                description: "Подставлять дефисы в русских словах вроде «ктон» → «кто-нибудь» по словарю TypeMate.",
                default: true
            },
            {
                id: "russianSpellingEnabled",
                key: "typemate.russianSpellingEnabled",
                title: "Русская орфография",
                description: "Исправляет опечатку при завершении слова, если найден один вариант. Правый Shift открывает варианты для подчёркнутых слов.",
                default: true
            },
            {
                id: "transcriptAutocorrectRulesEnabled",
                key: "typemate.transcriptAutocorrectRulesEnabled",
                title: "Подсказки по правилам расшифровок",
                description: "Показывает, где можно применить правила подготовки автосубтитров к рабочему тексту.",
                default: false
            },
            {
                id: "sageCorrectionEnabled",
                key: "typemate.sageCorrectionEnabled",
                title: "Проверка Sage",
                description: "Добавляет внизу VS Code кнопку «ИИ-проверка». Sage работает на вашем компьютере.",
                default: true
            },
            {
                id: "paragraphPunctuationCheckEnabled",
                key: "typemate.paragraphPunctuationCheckEnabled",
                title: "Пунктуация и пробелы",
                description: "Показывает ошибки в пробелах и проверяет знак или таймкод в конце абзаца.",
                default: true
            },
            {
                id: "workbenchNavMenuEnabled",
                key: "typemate.workbenchNavMenuEnabled",
                title: "Меню навигации VS Code",
                description: "Добавляет слева внизу меню для перехода к разделам VS Code.",
                default: true
            },
            {
                id: "centeredLayoutOnStartup",
                key: "typemate.centeredLayoutOnStartup",
                title: "Центрированный редактор при запуске",
                description: "При первом открытии папки в VS Code выравнивает область текста по центру.",
                default: true
            }
        ]
    }

    static ColorSettings() {
        return [
            {
                id: "staffSpeakerLabelColor",
                key: "typemate.staffSpeakerLabelColor",
                title: "Модератор и интервьюер",
                description: "Цвет подписи «Модератор:» и «Интервьюер:» в расшифровке.",
                default: "#b8a4ee"
            },
            {
                id: "respondentSpeakerLabelColor",
                key: "typemate.respondentSpeakerLabelColor",
                title: "Имена респондентов",
                description: "Цвет подписей вроде «R1:» и имён участников в начале строки.",
                default: "#9c7cf5"
            },
            {
                id: "timecodeHighlightColor",
                key: "typemate.timecodeHighlightColor",
                title: "Тайм-коды",
                description: "Цвет тайм-кодов и интервалов в скобках.",
                default: "#f8cf6d"
            },
            {
                id: "duplicateSpeakerParagraphFillColor",
                key: "typemate.duplicateSpeakerParagraphFillColor",
                title: "Заливка ошибок разметки",
                description: "Фон абзацев без имени спикера и соседних реплик с одинаковым именем.",
                default: "#E848C8"
            }
        ]
    }

    static NumberSettings() {
        return [
            {
                id: "minAutocompletePrefixLength",
                key: "typemate.minAutocompletePrefixLength",
                title: "Минимум букв для подсказки расшифровки",
                description: "Сколько букв нужно набрать до появления подсказки из записи.",
                default: 1,
                min: 1,
                max: 8,
                step: 1,
                suffix: "букв"
            },
            {
                id: "hotstringHintMinPrefixLength",
                key: "typemate.hotstringHintMinPrefixLength",
                title: "Минимум букв для подсказки сокращений",
                description: "Сколько букв нужно набрать, чтобы увидеть подходящие сокращения.",
                default: 2,
                min: 1,
                max: 8,
                step: 1,
                suffix: "букв"
            },
            {
                id: "hotstringHintBadgeMaxMatches",
                key: "typemate.hotstringHintBadgeMaxMatches",
                title: "Вариантов рядом со словом",
                description: "Остальные варианты свернуты в счётчик рядом со словом.",
                default: 2,
                min: 1,
                max: 6,
                step: 1,
                suffix: "вариантов"
            },
            {
                id: "sageBatchSize",
                key: "typemate.sageBatchSize",
                title: "Размер пачки Sage",
                description: "Сколько фрагментов Sage проверяет за раз. Большая группа требует больше памяти.",
                default: 4,
                min: 1,
                max: 32,
                step: 1,
                suffix: "предл."
            }
        ]
    }

    static SyncSettingIds() {
        ids := []
        for setting in this.BooleanSettings()
            ids.Push(setting.id)
        for setting in this.NumberSettings()
            ids.Push(setting.id)
        ids.Push("repeatedWordIgnorePairs")
        ids.Push("sageCorrectionIgnoreWords")
        ids.Push("capitalizationExceptions")
        for setting in this.ColorSettings()
            ids.Push(setting.id)
        return ids
    }

    static SetBool(id, enabled) {
        setting := this.BooleanSetting(id)
        if !IsObject(setting)
            return { ok: false, message: "Неизвестная настройка VS Code." }

        DirCreate(AppPaths.UserDataDir())
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, id)
        return this.ScheduleSyncToProfiles()
    }

    static SetNumber(id, value) {
        setting := this.NumberSetting(id)
        if !IsObject(setting)
            return { ok: false, message: "Неизвестная числовая настройка VS Code." }

        number := this.ClampNumber(value, setting.min, setting.max, setting.default)
        DirCreate(AppPaths.UserDataDir())
        IniWrite(number, this.SettingsPath(), this.section, id)
        this.MarkNumberSettingMigrated(id)
        result := this.ScheduleSyncToProfiles()
        result.value := number
        return result
    }

    static SetText(id, value) {
        if (id = "repeatedWordIgnorePairs") {
            normalized := this.NormalizeIgnorePairsText(value)
            if !AppUtil.WriteTextAtomic(this.IgnorePairsPath(), normalized, "UTF-8")
                return { ok: false, message: "Не удалось сохранить исключения повторов." }

            result := this.ScheduleSyncToProfiles()
            result.value := normalized
            return result
        }

        if (id = "capitalizationExceptions") {
            normalized := this.NormalizeCapitalizationExceptionsText(value)
            if !AppUtil.WriteTextAtomic(this.CapitalizationExceptionsPath(), normalized, "UTF-8")
                return { ok: false, message: "Не удалось сохранить исключения капитализации." }

            result := this.ScheduleSyncToProfiles()
            result.value := normalized
            return result
        }

        if (id = "sageCorrectionIgnoreWords") {
            normalized := this.NormalizeSageCorrectionIgnoreWordsText(value)
            if !AppUtil.WriteTextAtomic(this.SageCorrectionIgnoreWordsPath(), normalized, "UTF-8")
                return { ok: false, message: "Не удалось сохранить исключения Sage." }

            result := this.ScheduleSyncToProfiles()
            result.value := normalized
            return result
        }

        setting := this.ColorSetting(id)
        if IsObject(setting) {
            normalized := this.NormalizeColorText(value, setting.default)
            DirCreate(AppPaths.UserDataDir())
            IniWrite(normalized, this.SettingsPath(), this.section, id)
            result := this.ScheduleSyncToProfiles()
            result.value := normalized
            return result
        }

        return { ok: false, message: "Неизвестная текстовая настройка VS Code." }
    }

    static ResetToDefaults() {
        DirCreate(AppPaths.UserDataDir())
        for setting in this.BooleanSettings()
            IniWrite(setting.default ? "1" : "0", this.SettingsPath(), this.section, setting.id)
        for setting in this.BooleanSettings()
            this.MarkBooleanSettingMigrated(setting.id)
        for setting in this.NumberSettings()
            IniWrite(setting.default, this.SettingsPath(), this.section, setting.id)
        this.MarkNumberSettingMigrated("hotstringHintMinPrefixLength")
        for setting in this.ColorSettings()
            IniWrite(setting.default, this.SettingsPath(), this.section, setting.id)
        AppUtil.WriteTextAtomic(this.IgnorePairsPath(), "", "UTF-8")
        AppUtil.WriteTextAtomic(this.SageCorrectionIgnoreWordsPath(), "", "UTF-8")
        AppUtil.WriteTextAtomic(this.CapitalizationExceptionsPath(), "", "UTF-8")
        return this.SyncToProfiles()
    }

    static ReadBool(setting) {
        value := IniRead(this.SettingsPath(), this.section, setting.id, "__TYPEMATE_MISSING__")
        value := this.MigrateBooleanSettingDefault(setting, value)
        if (value = "__TYPEMATE_MISSING__")
            value := setting.default ? "1" : "0"
        enabled := value != "0"
        DirCreate(AppPaths.UserDataDir())
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, setting.id)
        return enabled
    }

    static MigrateBooleanSettingDefault(setting, value) {
        if !IsObject(setting)
            return value

        migrationKey := ""
        oldDefaultValue := ""
        switch setting.id {
            case "hotstringHintStatusBarEnabled":
                migrationKey := setting.id ".defaultOnMigrated"
                oldDefaultValue := "0"
            case "hotstringHintEditorBadgeEnabled":
                migrationKey := setting.id ".defaultOffMigrated"
                oldDefaultValue := "1"
            default:
                return value
        }

        migrated := IniRead(this.SettingsPath(), this.section, migrationKey, "0") = "1"
        if migrated
            return value

        if (value = "__TYPEMATE_MISSING__" || value = oldDefaultValue)
            value := setting.default ? "1" : "0"

        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.section, migrationKey)
        return value
    }

    static ReadNumber(setting) {
        value := IniRead(this.SettingsPath(), this.section, setting.id, "__TYPEMATE_MISSING__")
        value := this.MigrateNumberSettingDefault(setting, value)
        if (value = "__TYPEMATE_MISSING__")
            value := setting.default
        number := this.ClampNumber(value, setting.min, setting.max, setting.default)
        DirCreate(AppPaths.UserDataDir())
        IniWrite(number, this.SettingsPath(), this.section, setting.id)
        return number
    }

    static MigrateNumberSettingDefault(setting, value) {
        if (!IsObject(setting) || setting.id != "hotstringHintMinPrefixLength")
            return value

        migrationKey := setting.id ".default2Migrated"
        migrated := IniRead(this.SettingsPath(), this.section, migrationKey, "0") = "1"
        if migrated
            return value

        number := (value = "__TYPEMATE_MISSING__") ? setting.default : this.ClampNumber(value, setting.min, setting.max, setting.default)
        if (number = 1)
            number := setting.default

        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.section, migrationKey)
        return number
    }

    static MarkNumberSettingMigrated(id) {
        if (id != "hotstringHintMinPrefixLength")
            return

        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.section, id ".default2Migrated")
    }

    static MarkBooleanSettingMigrated(id) {
        switch id {
            case "hotstringHintStatusBarEnabled":
                migrationKey := id ".defaultOnMigrated"
            case "hotstringHintEditorBadgeEnabled":
                migrationKey := id ".defaultOffMigrated"
            default:
                return
        }

        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.section, migrationKey)
    }

    static IgnorePairsText() {
        path := this.IgnorePairsPath()
        if !FileExist(path)
            return ""

        try return this.NormalizeIgnorePairsText(FileRead(path, "UTF-8"))
        catch
            return ""
    }

    static IgnorePairsArray() {
        text := this.IgnorePairsText()
        result := []
        seen := Map()
        for rawLine in StrSplit(StrReplace(text, "`r", "`n"), "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                value := Trim(rawValue)
                if (value = "")
                    continue

                key := StrLower(value)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(value)
            }
        }
        return result
    }

    static NormalizeIgnorePairsText(value) {
        result := []
        seen := Map()
        normalized := StrReplace(String(value), "`r", "`n")
        normalized := RegExReplace(normalized, "\n+", "`n")
        for rawLine in StrSplit(normalized, "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                item := RegExReplace(Trim(rawValue), "\s+", " ")
                if (item = "")
                    continue

                key := StrLower(item)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(item)
            }
        }
        return AppUtil.JoinText(result, "`n")
    }

    static UserSettingsJson() {
        json := "{"
        first := true
        seenBooleanKeys := Map()

        for setting in this.BooleanSettings() {
            if seenBooleanKeys.Has(setting.key)
                continue
            seenBooleanKeys[setting.key] := true
            this.AppendJsonPair(&json, &first, setting.key, this.ReadBool(setting) ? "true" : "false")
        }

        for setting in this.NumberSettings()
            this.AppendJsonPair(&json, &first, setting.key, this.ReadNumber(setting))

        this.AppendJsonPair(&json, &first, "typemate.sageCheckScope", '"speakerTurn"')
        this.AppendJsonPair(&json, &first, "typemate.repeatedWordIgnorePairs", this.StringArrayJson(this.IgnorePairsArray()))
        this.AppendJsonPair(&json, &first, "typemate.sageCorrectionIgnoreWords", this.StringArrayJson(this.SageCorrectionIgnoreWordsArray()))
        this.AppendJsonPair(&json, &first, "typemate.capitalizationExceptions", this.StringArrayJson(this.CapitalizationExceptionsArray()))

        for setting in this.ColorSettings()
            this.AppendJsonPair(&json, &first, setting.key, '"' this.JsonEscape(this.ReadColor(setting)) '"')

        json .= "}"
        return json
    }

    static AppendJsonPair(&json, &first, key, value) {
        json .= (first ? "" : ",") '"' this.JsonEscape(key) '":' value
        first := false
    }

    static CancelScheduledSync() {
        if IsObject(VSCodeExtensionSettings.syncTimerCallback)
            SetTimer(VSCodeExtensionSettings.syncTimerCallback, 0)
    }

    static ScheduleSyncToProfiles() {
        if !IsObject(VSCodeExtensionSettings.syncTimerCallback)
            VSCodeExtensionSettings.syncTimerCallback := ObjBindMethod(VSCodeExtensionSettings, "RunScheduledSyncToProfiles")
        SetTimer(VSCodeExtensionSettings.syncTimerCallback, -VSCodeExtensionSettings.syncDebounceMs)
        return { ok: true, message: "Настройки VS Code сохраняются…" }
    }

    static RunScheduledSyncToProfiles(*) {
        result := VSCodeExtensionSettings.SyncToProfiles()
        try DashboardBridge.PostVSCodeSettingsResult(result)
    }

    static SyncToProfiles() {
        VSCodeExtensionSettings.CancelScheduledSync()
        helperPath := VSCodeExtensionSetup.ProfileInstallerPath()
        if (helperPath = "")
            return { ok: false, message: "Не найден helper синхронизации VS Code." }

        jsonPath := this.UserSettingsJsonPath()
        if !AppUtil.WriteTextAtomic(jsonPath, this.UserSettingsJson(), "UTF-8")
            return { ok: false, message: "Не удалось подготовить настройки VS Code." }

        sourceDir := VSCodeExtensionSetup.SourceDir()
        if (sourceDir = "")
            sourceDir := A_ScriptDir
        version := VSCodeExtensionSetup.SourceVersion(sourceDir)
        extensionId := VSCodeExtensionSetup.publisher "." VSCodeExtensionSetup.name
        command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File '
            . AppUtil.QuoteArg(helperPath)
            . " -ExtensionDir " AppUtil.QuoteArg(sourceDir)
            . " -ExtensionId " AppUtil.QuoteArg(extensionId)
            . " -Version " AppUtil.QuoteArg(version)
            . " -OnlyUserSettings"
            . " -UserSettingsJsonPath " AppUtil.QuoteArg(jsonPath)

        exitCode := HiddenProcess.RunWait(command)
        if (exitCode != 0)
            return { ok: false, message: "Настройки сохранены, но VS Code settings.json не удалось обновить." }

        return { ok: true, message: "Настройки VS Code синхронизированы." }
    }

    static BooleanSetting(id) {
        for setting in this.BooleanSettings() {
            if (setting.id = id)
                return setting
        }
        return ""
    }

    static NumberSetting(id) {
        for setting in this.NumberSettings() {
            if (setting.id = id)
                return setting
        }
        return ""
    }

    static ColorSetting(id) {
        for setting in this.ColorSettings() {
            if (setting.id = id)
                return setting
        }
        return ""
    }

    static ReadColor(setting) {
        value := IniRead(this.SettingsPath(), this.section, setting.id, setting.default)
        normalized := this.NormalizeColorText(value, setting.default)
        DirCreate(AppPaths.UserDataDir())
        IniWrite(normalized, this.SettingsPath(), this.section, setting.id)
        return normalized
    }

    static NormalizeColorText(value, defaultValue) {
        cleaned := Trim(String(value))
        if RegExMatch(cleaned, "i)^#?([0-9A-F]{6})$", &match)
            return "#" StrUpper(match[1])
        return defaultValue
    }

    static ClampNumber(value, minValue, maxValue, fallback) {
        try parsed := Number(value)
        catch
            parsed := fallback
        return Floor(Max(minValue, Min(parsed, maxValue)))
    }

    static StringArrayJson(values) {
        json := "["
        for value in values {
            if (A_Index > 1)
                json .= ","
            json .= '"' this.JsonEscape(value) '"'
        }
        return json "]"
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static IgnorePairsPath() {
        return AppPaths.UserDataFile("vscode-repeated-word-ignore-pairs.txt")
    }

    static CapitalizationExceptionsPath() {
        return AppPaths.UserDataFile("vscode-capitalization-exceptions.txt")
    }

    static SageCorrectionIgnoreWordsPath() {
        return AppPaths.UserDataFile("vscode-sage-correction-ignore-words.txt")
    }

    static SageCorrectionIgnoreWordsText() {
        path := this.SageCorrectionIgnoreWordsPath()
        if !FileExist(path)
            return ""

        try return this.NormalizeSageCorrectionIgnoreWordsText(FileRead(path, "UTF-8"))
        catch
            return ""
    }

    static SageCorrectionIgnoreWordsArray() {
        text := this.SageCorrectionIgnoreWordsText()
        result := []
        seen := Map()
        for rawLine in StrSplit(StrReplace(text, "`r", "`n"), "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                value := Trim(rawValue)
                if (value = "")
                    continue

                key := StrLower(value)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(value)
            }
        }
        return result
    }

    static NormalizeSageCorrectionIgnoreWordsText(value) {
        result := []
        seen := Map()
        normalized := StrReplace(String(value), "`r", "`n")
        normalized := RegExReplace(normalized, "\n+", "`n")
        for rawLine in StrSplit(normalized, "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                item := RegExReplace(Trim(rawValue), "\s+", " ")
                if (item = "")
                    continue

                key := StrLower(item)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(item)
            }
        }
        return AppUtil.JoinText(result, "`n")
    }

    static CapitalizationExceptionsText() {
        path := this.CapitalizationExceptionsPath()
        if !FileExist(path)
            return ""

        try return this.NormalizeCapitalizationExceptionsText(FileRead(path, "UTF-8"))
        catch
            return ""
    }

    static CapitalizationExceptionsArray() {
        text := this.CapitalizationExceptionsText()
        result := []
        seen := Map()
        for rawLine in StrSplit(StrReplace(text, "`r", "`n"), "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                value := Trim(rawValue)
                if (value = "")
                    continue

                key := StrLower(value)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(value)
            }
        }
        return result
    }

    static NormalizeCapitalizationExceptionsText(value) {
        result := []
        seen := Map()
        normalized := StrReplace(String(value), "`r", "`n")
        normalized := RegExReplace(normalized, "\n+", "`n")
        for rawLine in StrSplit(normalized, "`n") {
            for rawValue in StrSplit(rawLine, ",") {
                item := RegExReplace(Trim(rawValue), "\s+", " ")
                if (item = "")
                    continue

                key := StrLower(item)
                if seen.Has(key)
                    continue

                seen[key] := true
                result.Push(item)
            }
        }
        return AppUtil.JoinText(result, "`n")
    }

    static UserSettingsJsonPath() {
        return AppPaths.UserDataFile("vscode-extension-user-settings.json")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }
}
