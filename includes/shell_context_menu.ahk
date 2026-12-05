class ShellContextMenu {
    static verbName := "TypeMateTranscribe"
    static menuLabel := "Расшифровать через ИИ"
    static createTextVerb := "TypeMateTranscribeTextFile"
    static createTextLabel := "Создать одноимённый TXT (ФГ)"
    static createInterviewTextLabel := "Создать одноимённый TXT (ГИ)"
    static telegramMediaVerb := "TypeMatePrepareTelegramMedia"
    static telegramMediaLabel := "Сжать для Telegram (до 2 ГБ)"
    static initialized := false
    static win11Applied := false

    static Init() {
        if this.initialized
            return

        this.Apply()
        this.initialized := true
    }

    static Apply() {
        if (!A_IsCompiled && A_AhkPath = "")
            return

        icon := this.IconPath()
        for ext in this.TelegramMenuExtensions() {
            keyPath := this.VerbKeyPath(ext, "TypeMate")
            try {
                RegWrite("TypeMate", "REG_SZ", keyPath, "MUIVerb")
                RegWrite("", "REG_SZ", keyPath, "SubCommands")
                if (icon != "")
                    RegWrite(icon, "REG_SZ", keyPath, "Icon")
            }
            for entry in this.MenuEntries(ext) {
                try {
                    child := keyPath "\shell\" entry.id
                    RegWrite(entry.label, "REG_SZ", child, "MUIVerb")
                    RegWrite(this.LaunchCommand(entry.argument), "REG_SZ", child "\command")
                    if (icon != "")
                        RegWrite(icon, "REG_SZ", child, "Icon")
                    if entry.single
                        RegWrite("Single", "REG_SZ", child, "MultiSelectModel")
                }
            }
            try RegDeleteKey(keyPath "\shell\05CreateText")
            this.RemoveLegacyVerbs(ext)
        }

        SetTimer(ObjBindMethod(this, "ApplyWin11ContextMenu"), -3500)
    }

    static Remove() {
        for ext in this.TelegramMenuExtensions() {
            try RegDeleteKey(this.VerbKeyPath(ext, "TypeMate"))
            this.RemoveLegacyVerbs(ext)
        }

        this.RemoveWin11ContextMenu()
    }

    static RemoveLegacyVerbs(ext) {
        for verb in [this.verbName, this.createTextVerb, this.telegramMediaVerb]
            try RegDeleteKey(this.VerbKeyPath(ext, verb))
    }

    static MenuEntries(ext) {
        entries := []
        isMedia := AppUtil.IsMediaExtension(ext)
        if isMedia {
            entries.Push({ id: "00CreateText", label: this.createTextLabel, argument: "--open-or-create-text", single: false })
            entries.Push({ id: "00CreateTextInterview", label: this.createInterviewTextLabel, argument: "--open-or-create-text-interview", single: false })
            entries.Push({ id: "01Transcribe", label: this.menuLabel, argument: "--transcribe", single: false })
        }
        entries.Push({ id: "02Compress", label: this.telegramMediaLabel, argument: "--prepare-for-telegram", single: true })
        if RegExMatch(ext, AppUtil.AudioExtensionsPattern()) {
            entries.Push({ id: "03BlackVideo", label: "Сделать MP4 с чёрным экраном", argument: "--media-tool blackVideo", single: true })
            entries.Push({ id: "04CleanAudio", label: "Убрать шум из аудио", argument: "--media-tool cleanAudio", single: true })
        } else if RegExMatch(ext, AppUtil.VideoExtensionsPattern()) {
            entries.Push({ id: "03CleanVideo", label: "Убрать шум из видео", argument: "--media-tool cleanVideo", single: true })
            entries.Push({ id: "04CompressVlc", label: "Облегчить видео для VLC", argument: "--media-tool compressVlc", single: true })
        }
        return entries
    }

    static ApplyWin11ContextMenu(*) {
        if this.win11Applied
            return

        external := this.ExternalLocation()
        if (external = "")
            return

        script := this.RegisterScriptPath()
        assets := this.Win11AssetsDir()
        if (script = "" || !FileExist(script) || assets = "" || !DirExist(assets))
            return

        if !FileExist(assets "\TypeMate.ContextMenu.msix") || !FileExist(assets "\TypeMateContextMenu.dll")
            return

        command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File '
            . this.QuoteArg(script)
            . " -ExternalLocation " this.QuoteArg(external)
            . " -AssetsDir " this.QuoteArg(assets)

        try {
            this.win11Applied := HiddenProcess.Run(command)
        } catch as err {
            try AppErrorHandler.WriteLog(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")
                " [ShellContextMenu.ApplyWin11ContextMenu] failed | error=" err.Message)
        }
    }

    static RemoveWin11ContextMenu() {
        external := this.ExternalLocation()
        if (external = "")
            return

        script := this.RegisterScriptPath()
        if (script = "" || !FileExist(script))
            return

        command := 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File '
            . this.QuoteArg(script)
            . " -ExternalLocation " this.QuoteArg(external)
            . " -Unregister"

        try HiddenProcess.RunWait(command, , 60000)
        this.win11Applied := false
    }

    static ExternalLocation() {
        if A_IsCompiled {
            if FileExist(A_ScriptDir "\TypeMate.exe") || FileExist(A_ScriptFullPath)
                return A_ScriptDir
            return ""
        }

        distDir := A_ScriptDir "\dist"
        if FileExist(distDir "\TypeMate.exe")
            return distDir

        return ""
    }

    static Win11AssetsDir() {
        if A_IsCompiled {
            runtimeAssets := AppPaths.RuntimeFile("win11-context-menu")
            if DirExist(runtimeAssets)
                return runtimeAssets
        }

        repoAssets := A_ScriptDir "\resources\win11-context-menu"
        if DirExist(repoAssets)
            return repoAssets

        return ""
    }

    static RegisterScriptPath() {
        if A_IsCompiled {
            runtimeScript := AppPaths.RuntimeFile("scripts\register-win11-context-menu.ps1")
            if FileExist(runtimeScript)
                return runtimeScript
        }

        repoScript := A_ScriptDir "\scripts\register-win11-context-menu.ps1"
        if FileExist(repoScript)
            return repoScript

        return ""
    }

    static QuoteArg(value) {
        return '"' StrReplace(value, '"', '""') '"'
    }

    static LaunchCommand(action := "--transcribe") {
        if A_IsCompiled
            return '"' A_ScriptFullPath '" ' action ' "%1"'

        if (A_AhkPath = "")
            return ""

        return '"' A_AhkPath '" "' A_ScriptFullPath '" ' action ' "%1"'
    }

    static CreateCompanionText(argument, interview := false, offerExisting := false) {
        mediaPath := AppController.LaunchArgumentMediaPath(argument)
        if (mediaPath = "" || InStr(FileExist(mediaPath), "D"))
            return 1

        textPath := AppUtil.CompanionTextPath(mediaPath)
        attributes := FileExist(textPath)
        if (offerExisting && attributes != "" && !InStr(attributes, "D")) {
            if !ThemedDialog.Confirm("Текст уже есть", AppUtil.FileName(textPath), "Открыть текст", "Отмена")
                return 0
            try {
                Run(AppUtil.QuoteArg(textPath))
                return 0
            } catch as err {
                MsgBox("Не удалось открыть файл.`n`n" err.Message, "TypeMate", 0x10)
                return 1
            }
        }
        introduction := interview ? "Вступление интервьюера." : "Вступление модератора."
        if AppUtil.EnsureTextFile(textPath, introduction "`r`n`r`n")
            return 0
        MsgBox("Не удалось создать файл.`n`n" textPath, "TypeMate", 0x10)
        return 1
    }

    static IconPath() {
        try {
            iconFile := AppPaths.AppIconPath()
            if (iconFile != "" && FileExist(iconFile))
                return iconFile
        }

        if A_IsCompiled && FileExist(A_ScriptFullPath)
            return A_ScriptFullPath ",0"

        return ""
    }

    static VerbKeyPath(ext, verb) {
        return "HKCU\Software\Classes\SystemFileAssociations\." ext "\shell\" verb
    }

    static MediaExtensions() {
        return [
            "aac", "aif", "aiff", "avi", "flac", "m2t", "m2ts", "m4a", "m4v", "mkv", "mov",
            "mp3", "mp4", "mpeg", "mpg", "mts", "oga", "ogg", "opus", "wav", "webm", "wma"
        ]
    }

    static TelegramMenuExtensions() {
        extensions := this.MediaExtensions()
        extensions.Push(AppUtil.TelegramExtraExtensions()*)
        return extensions
    }
}
