class AppErrorHandler {
    static noticeShown := false
    static reporting := false

    static Handle(err, mode) {
        this.Report("Unhandled error", err)
        return true
    }

    static Report(source, err) {
        message := this.FormatMessage(source, err)
        if this.reporting {
            this.WriteLog(message)
            return
        }

        this.reporting := true
        try {
            this.WriteLog(message)

            if !this.noticeShown && !this.IsRoutineOperationalError(err) && !this.IsLoggedOnlySource(source) {
                this.noticeShown := true
                if !TypeMateIsUtilityLaunch() {
                    try NotificationCenter.Show("Ошибка обработана", "Работа продолжается · см. лог.", "error", 6500)
                }
            }
        } finally {
            this.reporting := false
        }
    }

    static IsLoggedOnlySource(source) {
        return InStr(source, "AppAssets.InstallCompiledAsset") > 0
            || InStr(source, "AppController.TryLoadActiveSubtitleIntoVlc") > 0
    }

    static IsRoutineOperationalError(err) {
        if !IsObject(err)
            return false

        text := ""
        try text .= " " err.Message
        try text .= " " err.What
        try text .= " " err.Extra

        return InStr(text, "VLC HTTP недоступен") > 0
            || InStr(text, "VLC не добавил дорожку субтитров") > 0
            || InStr(text, 'has no method named "Call"') > 0
            || InStr(text, "Target window not found") > 0
            || InStr(text, "Invalid memory read/write") > 0
            || InStr(text, "Function recursion limit exceeded") > 0
            || InStr(text, "(0x8007139F)") > 0
            || InStr(text, "(232)") > 0
            || InStr(text, 'has no property named "wvc"') > 0
    }

    static FormatMessage(source, err) {
        text := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") " [" source "]"

        if IsObject(err) {
            try text .= " " err.Message
            try text .= " | what=" err.What
            try text .= " | file=" err.File
            try text .= " | line=" err.Line
            try text .= " | extra=" err.Extra
            return text
        }

        return text " " err
    }

    static WriteLog(message) {
        try {
            DirCreate(AppPaths.UserDataDir())
            FileAppend(message "`r`n", this.LogPath(), "UTF-8")
        }
    }

    static WriteStdOut(message) {
        try FileAppend(message "`n", "*", "UTF-8-RAW")
    }

    static LogPath() {
        return AppPaths.UserDataFile("errors.log")
    }
}
