class VlcSetup {
    static settingsSection := "VLC"
    static requiredVersion := "3.0.24"
    static httpPassword := "0000"
    static installPromptShownThisRun := false
    static installing := false
    static installerPathEnvVar := "TYPEMATE_VLC_INSTALLER"
    static installerNames := Map(
        "x64", "vlc-3.0.24-win64.exe",
        "arm64", "vlc-3.0.24-winarm64.exe"
    )
    static installerUrls := Map(
        "x64", "https://download.videolan.org/pub/videolan/vlc/3.0.24/win64/vlc-3.0.24-win64.exe",
        "arm64", "https://download.videolan.org/pub/videolan/vlc/3.0.24/winarm64/vlc-3.0.24-winarm64.exe"
    )

    static Init(background := false) {
        installed := this.FindInstallation()
        if installed.found {
            this.MarkInstalled(installed)
            this.InstallTimeExtension()
            this.ApplyConfig(true)
            return true
        }

        if this.ShouldOfferInstall() {
            if background {
                this.installPromptShownThisRun := true
                this.MarkMissingPromptShown()
                NotificationCenter.Show("VLC не найден", "Для работы с таймкодами установите VLC в разделе «Компоненты».", "warning")
                return false
            }
            return this.OfferInstall()
        }

        return false
    }

    static FindInstallation() {
        candidates := []
        for version in [this.requiredVersion, "3.0.23"] {
            bundledPlayer := A_ScriptDir "\player\vlc-" version "\vlc.exe"
            if RegExMatch(this.GetFileVersion(bundledPlayer), "^" this.RegexEscape(version) "(?:\.0)?$")
                this.AddCandidate(candidates, bundledPlayer)
        }

        for key in this.RegistryKeys() {
            try this.AddCandidate(candidates, RegRead(key, "InstallLocation"))
            try this.AddCandidate(candidates, RegRead(key, "DisplayIcon"))
        }

        this.AddCandidate(candidates, EnvGet("ProgramFiles") "\VideoLAN\VLC\vlc.exe")
        programFilesX86 := EnvGet("ProgramFiles(x86)")
        if (programFilesX86 != "")
            this.AddCandidate(candidates, programFilesX86 "\VideoLAN\VLC\vlc.exe")

        installed := { found: false, path: "", version: "" }
        for path in candidates {
            if !FileExist(path)
                continue
            version := this.GetFileVersion(path)
            if !installed.found || (version != "" && (installed.version = "" || VerCompare(version, installed.version) > 0))
                installed := { found: true, path: path, version: version }
        }
        return installed
    }

    static ApplyConfig(allowWhileRunning := false) {
        vlcRunning := ProcessExist("vlc.exe")
        if !allowWhileRunning && vlcRunning
            return false

        configPath := this.ConfigPath()
        DirCreate(this.ConfigDir())
        DirCreate(AppPaths.VlcSubtitlesDir())
        toolbarChanged := !vlcRunning ? this.ApplyToolbarProfile() : false

        if FileExist(configPath) && !FileExist(configPath ".typemate.bak") {
            try FileCopy(configPath, configPath ".typemate.bak", false)
        }

        config := FileExist(configPath)
            ? FileRead(configPath, "UTF-8")
            : ""

        desired := Map(
            "http-host", "127.0.0.1",
            "http-port", "8080",
            "http-password", this.httpPassword,
            "extraintf", "http:luaintf",
            "lua-intf", "time_intf",
            "bookmark10", 'config={["TIME"]={["osd_position"]="top-left",["stop"]=false,["Thm"]=false,["Enoms"]=true,["time_format"]="[E] / [D]",},}',
            "start-paused", "1",
            ; DirectSound follows the Windows default device when headphones are
            ; unplugged / switched to laptop speakers. WASAPI (mmdevice) often keeps
            ; the old headphone endpoint open, so VLC goes silent on speakers.
            "aout", "directsound",
            "mmdevice-passthrough", "0",
            "spdif", "0",
            "audio-desync", "0",
            "file-caching", "100",
            "live-caching", "100",
            "disc-caching", "100",
            "network-caching", "300",
            "clock-jitter", "0",
            ; VLC 3 compares subtitle basenames byte-by-byte and drops Cyrillic while
            ; normalizing them, so unrelated Russian names can look like exact matches.
            ; TypeMate resolves and attaches the exact subtitle itself.
            "sub-autodetect-file", "0",
            "sub-autodetect-fuzzy", "0",
            ; Keep the path conservative in case autodetection is enabled manually.
            ; TypeMate's content-addressed directory must never be scanned implicitly.
            "sub-autodetect-path", "., .\subtitles, .\subs",
            "qt-opacity", "1.000000",
            "qt-fs-opacity", "1.000000",
            "qt-dark-palette", "1",
            "qt-bgcone", "0",
            "qt-bgcone-expands", "0",
            ; Keep the Qt controller visible. ApplyToolbarProfile trims its contents.
            "qt-minimal-view", "0",
            "qt-recentplay", "1",
            "qt-continue", "0",
            "qt-video-autoresize", "0",
            "video-on-top", "0",
            "video-title-show", "0"
        )
        if (config = "") {
            ; Start new profiles with the playback and subtitle preferences used for transcription.
            for key, value in Map(
                "play-and-pause", "1",
                "qt-auto-raise", "3",
                "qt-privacy-ask", "0",
                "metadata-network-access", "0",
                "freetype-font", "Calibri",
                "freetype-monofont", "JetBrains Mono",
                "freetype-background-opacity", "128",
                "sub-margin", "-5",
                "mouse-hide-timeout", "100",
                "extrashort-jump-size", "1",
                "short-jump-size", "1",
                "medium-jump-size", "1",
                "long-jump-size", "1",
                "key-jump-short", "",
                "key-jump-medium", "",
                "key-jump-long", ""
            )
                desired[key] := value
        }

        lines := StrSplit(this.NormalizeLineEndings(config), "`n", "`r")
        written := Map()
        output := []

        for line in lines {
            replaced := false
            for key, value in desired {
                ; Only touch live (uncommented) keys. Matching `#key=` used to "consume"
                ; a commented template and leave a later live `key=old` value untouched.
                if RegExMatch(line, "^\s*" this.RegexEscape(key) "=") {
                    if !written.Has(key) {
                        output.Push(key "=" value)
                        written[key] := true
                    }
                    ; Drop duplicate live assignments for the same key.
                    replaced := true
                    break
                }
            }

            if !replaced
                output.Push(line)
        }

        missing := []
        for key, value in desired {
            if !written.Has(key)
                missing.Push({ key: key, value: value })
        }

        if (missing.Length > 0) {
            if (output.Length > 0 && output[output.Length] != "")
                output.Push("")

            output.Push("# TypeMate VLC defaults")
            for item in missing
                output.Push(item.key "=" item.value)
        }

        newConfig := this.JoinLines(output)
        if (newConfig = this.NormalizeLineEndings(config))
            return toolbarChanged

        tempPath := configPath ".typemate.tmp"
        try {
            if FileExist(tempPath)
                FileDelete(tempPath)
            FileAppend(newConfig, tempPath, "UTF-8")
            FileMove(tempPath, configPath, true)
        } catch as err {
            try AppErrorHandler.Report("VlcSetup.ApplyConfig", err)
            try {
                if FileExist(tempPath)
                    FileDelete(tempPath)
            }
            return false
        }
        return true
    }

    static ApplyToolbarProfile() {
        path := this.ConfigDir() "\vlc-qt-interface.ini"
        config := FileExist(path) ? FileRead(path, "UTF-8") : ""
        normalized := this.NormalizeLineEndings(config)
        desired := Map(
            "ToolbarPos", "false",
            "adv-controls", "0",
            "MainToolbar1", "",
            ; VLC 3.0.24 Qt's time label, seek slider and speed label.
            "MainToolbar2", '"34-4;33-4;42-4;"',
            "InputToolbar", ""
        )
        if RegExMatch(normalized, "(?ms)^\[MainWindow\][ \t]*(?:\n|$)(.*?)(?=^\[|\z)", &section) {
            body := section[1]
            for key in desired
                body := RegExReplace(body, "(?m)^" key "=.*(?:\n|$)", "")
        } else {
            body := ""
        }

        windowSection := "[MainWindow]" Chr(10) body
        if (SubStr(windowSection, -1) != Chr(10))
            windowSection .= Chr(10)
        for key, value in desired
            windowSection .= key "=" value Chr(10)

        if IsSet(section) && IsObject(section)
            updated := SubStr(normalized, 1, section.Pos - 1) windowSection SubStr(normalized, section.Pos + section.Len)
        else
            updated := RTrim(normalized, Chr(10)) (normalized != "" ? Chr(10) Chr(10) : "") windowSection
        if (updated = normalized)
            return false

        if (config != "" && !FileExist(path ".typemate.bak"))
            try FileCopy(path, path ".typemate.bak", false)
        return AppUtil.WriteTextAtomic(path, updated, "UTF-8-RAW")
    }

    static InstallTimeExtension() {
        targets := Map(
            "vlc\lua\extensions\time_ext.lua", this.ConfigDir() "\lua\extensions\time_ext.lua",
            "vlc\lua\intf\time_intf.lua", this.ConfigDir() "\lua\intf\time_intf.lua",
            "vlc\lua\intf\modules\time_intf.lua", this.ConfigDir() "\lua\intf\modules\time_intf.lua"
        )

        for relativePath, targetPath in targets {
            sourcePath := this.FindRuntimeAsset(relativePath)
            if (sourcePath = "")
                continue

            SplitPath(targetPath, , &targetDir)
            DirCreate(targetDir)
            try FileCopy(sourcePath, targetPath, true)
        }
    }

    static FindRuntimeAsset(relativePath) {
        candidates := [
            AppPaths.RuntimeFile(relativePath),
            A_ScriptDir "\resources\" relativePath
        ]

        for path in candidates {
            if FileExist(path)
                return path
        }

        return ""
    }

    static ShouldOfferInstall() {
        if this.installPromptShownThisRun
            return false

        lastKnownInstalled := IniRead(this.SettingsPath(), this.settingsSection, "lastKnownInstalled", "0")
        missingPromptShown := IniRead(this.SettingsPath(), this.settingsSection, "missingInstallPromptShown", "0")
        return lastKnownInstalled = "1" || missingPromptShown != "1"
    }

    static OfferInstall() {
        this.installPromptShownThisRun := true
        this.MarkMissingPromptShown()

        result := ThemedDialog.Confirm(
            "VLC не найден",
            "VLC не найден на этом компьютере.`n`n"
            . "TypeMate умеет сам установить VLC " this.requiredVersion " и сразу включить нужный HTTP-интерфейс для таймкодов, перемотки и автоподгрузки субтитров.`n`n"
            . "Установить VLC сейчас?",
            "Установить",
            "Не сейчас"
        )

        if !result
            return false

        if !this.Install()
            return false

        installed := this.FindInstallation()
        if installed.found
            this.MarkInstalled(installed)

        this.InstallTimeExtension()
        this.ApplyConfig()
        ThemedDialog.Alert("VLC", "VLC установлен и настроен для TypeMate.")
        return true
    }

    static Install(background := false) {
        if this.installing
            return false
        this.installing := true
        try {
            installerPath := this.FindInstaller()
            if (installerPath = "")
                installerPath := this.DownloadInstaller(background)

            if (installerPath = "")
                return false

            try {
                exitCode := HiddenProcess.RunWait('"' installerPath '" /S', "", 900000)
            } catch as err {
                this.InstallError(background, "Не удалось запустить установщик VLC.`n`n" err.Message)
                return false
            }

            if (exitCode != 0) {
                this.InstallError(background, "Установщик VLC завершился с кодом " exitCode ".")
                return false
            }

            deadline := A_TickCount + 30000
            while (A_TickCount < deadline) {
                if this.FindInstallation().found
                    return true
                Sleep(250)
            }

            this.InstallError(background,
                "Установщик VLC завершился, но TypeMate пока не нашел vlc.exe.`n"
                . "Если установка все еще идет, перезапусти TypeMate после завершения."
            )
            return false
        } finally {
            this.installing := false
        }
    }

    static InstallError(background, message) {
        if background
            NotificationCenter.Show("VLC", "Не удалось установить VLC. Повторите установку в разделе «Компоненты».", "error")
        else
            ThemedDialog.Alert("VLC", message)
    }

    static FindInstaller() {
        arch := this.Architecture()
        name := this.installerNames.Has(arch) ? this.installerNames[arch] : this.installerNames["x64"]
        candidates := [
            A_ScriptDir "\installers\" name,
            A_ScriptDir "\resources\installers\" name,
            AppPaths.RuntimeFile("installers\" name),
            AppPaths.SharedRuntimeDir() "\installers\" name,
            A_ScriptDir "\..\resources\installers\" name,
            A_ScriptDir "\..\dist\installers\" name
        ]

        envInstallerPath := EnvGet(this.installerPathEnvVar)
        if (envInstallerPath != "")
            candidates.InsertAt(1, envInstallerPath)

        for path in candidates {
            if FileExist(path)
                return path
        }

        return ""
    }

    static DownloadInstaller(background := false) {
        arch := this.Architecture()
        if !this.installerUrls.Has(arch)
            arch := "x64"

        url := this.installerUrls[arch]
        name := this.installerNames[arch]
        target := A_Temp "\" name

        try {
            if FileExist(target)
                FileDelete(target)
            NotificationCenter.Show("VLC", "Скачиваю VLC " this.requiredVersion "...", "info")
            Download(url, target)
            return target
        } catch as err {
            this.InstallError(background,
                "Не удалось скачать VLC автоматически.`n`n"
                . "Ссылка: " url "`n`n"
                . err.Message
            )
            return ""
        }
    }

    static AddCandidate(candidates, rawPath) {
        path := this.NormalizeVlcPath(rawPath)
        if (path = "")
            return

        for existing in candidates {
            if (StrLower(existing) = StrLower(path))
                return
        }
        candidates.Push(path)
    }

    static NormalizeVlcPath(rawPath) {
        rawPath := Trim(rawPath)
        if (rawPath = "")
            return ""

        if (SubStr(rawPath, 1, 1) = '"') {
            endQuote := InStr(rawPath, '"', , 2)
            if (endQuote > 2)
                rawPath := SubStr(rawPath, 2, endQuote - 2)
        }

        commaPos := InStr(rawPath, ",")
        if (commaPos > 0)
            rawPath := SubStr(rawPath, 1, commaPos - 1)

        rawPath := Trim(rawPath)
        if InStr(FileExist(rawPath), "D")
            return rawPath "\vlc.exe"

        return rawPath
    }

    static MarkInstalled(installed) {
        DirCreate(AppPaths.UserDataDir())
        IniWrite("1", this.SettingsPath(), this.settingsSection, "lastKnownInstalled")
        IniWrite("0", this.SettingsPath(), this.settingsSection, "missingInstallPromptShown")
        IniWrite(installed.path, this.SettingsPath(), this.settingsSection, "path")
        IniWrite(installed.version, this.SettingsPath(), this.settingsSection, "version")
        try ShellContextMenu.RegisterFileHandler(true)
    }

    static MarkMissingPromptShown() {
        DirCreate(AppPaths.UserDataDir())
        IniWrite("0", this.SettingsPath(), this.settingsSection, "lastKnownInstalled")
        IniWrite("1", this.SettingsPath(), this.settingsSection, "missingInstallPromptShown")
    }

    static ConfigDir() {
        return A_AppData "\vlc"
    }

    static ConfigPath() {
        return this.ConfigDir() "\vlcrc"
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static RegistryKeys() {
        return [
            "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\VLC media player",
            "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\VLC media player",
            "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\VLC media player"
        ]
    }

    static Architecture() {
        arch := EnvGet("PROCESSOR_ARCHITEW6432")
        if (arch = "")
            arch := EnvGet("PROCESSOR_ARCHITECTURE")
        return StrUpper(arch) = "ARM64" ? "arm64" : "x64"
    }

    static GetFileVersion(path) {
        try return FileGetVersion(path)
        return ""
    }

    static NormalizeLineEndings(text) {
        text := StrReplace(text, "`r`n", "`n")
        return StrReplace(text, "`r", "`n")
    }

    static JoinLines(lines) {
        text := ""
        for index, line in lines {
            text .= line
            if (index < lines.Length)
                text .= "`n"
        }
        return text
    }

    static RegexEscape(value) {
        return AppUtil.RegexEscape(value)
    }
}
