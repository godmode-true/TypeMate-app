class SetupDiagnostics {
    static NewId() {
        guid := Buffer(16)
        name := Buffer(78)
        if DllCall("ole32\CoCreateGuid", "Ptr", guid, "Int") != 0
            || !DllCall("ole32\StringFromGUID2", "Ptr", guid, "Ptr", name, "Int", 39, "Int")
            throw Error("Не удалось создать идентификатор операции TypeMate.")
        return StrLower(StrReplace(SubStr(StrGet(name, "UTF-16"), 2, 36), "-", ""))
    }

    __New(version, deployment, directory) {
        this.version := version
        this.deployment := deployment
        this.directory := directory
        this.settings := directory "\reports.ini"
    }

    Enabled() {
        return this.deployment != "" && IniRead(this.settings, "Reports", "Choice", "") == this.deployment
    }

    Choose(current := false) {
        if this.deployment = "" {
            MsgBox("В этой сборке отправка отчётов не настроена.", "Установка TypeMate")
            return false
        }
        prefix := current ? "Отправить этот отчёт и автоматически отправлять следующие?"
            : (this.Enabled() ? "Отправка включена. Оставить её включённой?" : "Включить автоматическую отправку отчётов?")
        answer := this.Prompt(prefix "`n`nОтчёты о сбоях установки и обновлений поступают разработчику TypeMate через Google."
            . "`n`nВ отчёт входят время, этапы, коды ошибок, номера строк, версии Windows и компонентов, архитектура, признак запуска от администратора, объём памяти и свободное место."
            . " Личные файлы, пути и полный журнал остаются на компьютере."
            . "`n`n«Да» разрешает отправку при сбоях. Без сети повторим при следующем запуске в течение 7 дней."
            . " «Нет» отключает отправку. «Отмена» оставляет выбор без изменений."
            . "`n`nИзменить выбор можно в меню значка TypeMate или при запуске установщика с зажатой клавишей Shift.")
        if answer = "Cancel"
            return false
        DirCreate(this.directory)
        IniWrite(answer = "Yes" ? this.deployment : "off", this.settings, "Reports", "Choice")
        if answer = "No"
            this.Clean(true)
        return answer = "Yes"
    }

    Prompt(text) => MsgBox(text, "Отчёты об установке и обновлениях TypeMate", "YesNoCancel Default2 Icon?")

    ShowError(update, text, action := "") {
        return NotificationCenter.Show(update ? "Ошибка обновления TypeMate" : "Ошибка установки TypeMate",
            text, "error", IsObject(action) ? 30000 : 14000, , action)
    }

    ; No messages or raw command output are permitted, including on a retry from disk.
    static ValidFact(line) {
        return RegExMatch(line, "\A(?:(?:powershell|installed|vscode|systemVscode|windows|setup|target)=[0-9.]{1,32}"
            . "|stage=update-(?:check|signature|prepare|download|verify|test|apply|restart|rollback|recover)"
            . "|(?:win32|http|componentExit|exit|freeMiB|ramMiB|line)=-?[0-9]{1,12}|admin=[01]|arch=(?:AMD64|ARM64|x86|unknown)"
            . "|stage=(?:bootstrap|unpack|powershell|verify-archive|extract|verify-payload|preflight|self-test|ffprobe|dependencies|download-(?:VLC|Vibe|FFmpeg|vscode)|install-vscode|fonts|profile|copy|shutdown|publish|launch)"
            . "|frame=(?:install-release|extract-release|setup-transcriber-profile|typemate-shortcuts|update-release)\.ps1:\d{1,6}"
            . "|(?:category|network|languageMode)=[A-Za-z]{1,48}|rollback=incomplete"
            . "|exception=(?:System|Microsoft)\.[A-Za-z.]{1,120}:0x[A-F0-9]{8})\z")
    }

    Facts(scratch, stage, exitCode, err, extra) {
        facts := ["setup=" this.version, "stage=" stage, "exit=" exitCode, "windows=" A_OSVersion, "admin=" A_IsAdmin]
        arch := EnvGet("PROCESSOR_ARCHITECTURE")
        facts.Push("arch=" (RegExMatch(arch, "^(AMD64|ARM64|x86)$") ? arch : "unknown"))
        try facts.Push("freeMiB=" Floor(DriveGetSpaceFree(AppPaths.LocalAppDataDir())))
        try {
            memory := Buffer(64, 0)
            NumPut("UInt", memory.Size, memory)
            if DllCall("GlobalMemoryStatusEx", "Ptr", memory)
                facts.Push("ramMiB=" Round(NumGet(memory, 8, "Int64") / 1048576))
        }
        if IsObject(err) {
            try facts.Push("line=" err.Line)
            if err is OSError
                facts.Push("win32=" err.Number)
        }
        if scratch != "" {
            try {
                for line in StrSplit(FileRead(scratch "\setup-facts.txt", "UTF-8 m8192"), "`n", "`r")
                    facts.Push(line)
            }
        }
        for item in extra
            facts.Push(item)
        result := ""
        for line in facts {
            if SetupDiagnostics.ValidFact(line) && StrLen(result) + StrLen(line) < 7900
                result .= "`n" line
        }
        return result
    }

    SaveLog(scratch, id, body, message, err) {
        DirCreate(this.directory)
        path := this.directory "\" id ".log"
        content := body "`n`n" message "`n"
        if IsObject(err)
            try content .= err.Stack "`n"
        if scratch != "" {
            try content .= "`n" FileRead(scratch "\setup.log", "UTF-8")
            try content .= "`n" FileRead(scratch "\bootstrap.log", "CP" DllCall("GetOEMCP", "UInt"))
        }
        FileAppend(content, path, "UTF-8")
        return path
    }

    ReportId() => SetupDiagnostics.NewId()

    Failure(scratch, stage, exitCode, message, err := "", extra := [], localDetails := "", onQueued := "") {
        update := IsObject(onQueued)
        id := this.ReportId()
        body := "id=" id "`nutc=" A_NowUTC this.Facts(scratch, stage, exitCode, err, extra)
        path := ""
        try path := this.SaveLog(scratch, id, body, message (localDetails ? "`n" localDetails : ""), err)
        message := Trim(RegExReplace(message, "\s+", " "))
        if StrLen(message) > 90
            message := SubStr(message, 1, 88) "…"
        detail := message "`n" (path ? "Журнал · " SubStr(id, 1, 8) : "Не удалось сохранить журнал.")
        logAction := path ? {label: "Открыть журнал", callback: ObjBindMethod(this, "OpenLog", path)} : ""
        if this.deployment = "" || IniRead(this.settings, "Reports", "Choice", "") = "off" {
            if !update
                this.ShowError(false, detail, logAction)
            return false
        }
        if !this.Enabled() {
            action := { label: "Настроить отправку…", callback: ObjBindMethod(this, "ConfirmReport", id, body, onQueued) }
            return this.ShowError(update, "Отправлять отчёты разработчику?`n" detail, action)
        }
        if !update
            this.ShowError(false, detail, logAction)
        this.Submit(id, body, onQueued)
        return false
    }

    OpenLog(path) {
        try Run('"' A_WinDir '\System32\notepad.exe" "' path '"')
        catch
            NotificationCenter.Show("Журнал TypeMate", "Откройте папку %LOCALAPPDATA%\TypeMate\Setup.", "error")
    }

    ; A timeout or dismissal is never consent. Only a click opens the privacy settings.
    ConfirmReport(id, body, onQueued) {
        try {
            if this.Choose(true)
                this.Submit(id, body, onQueued)
        } catch {
            this.ShowError(IsObject(onQueued), "Не удалось сохранить выбор или передать отчёт.")
        }
    }

    Submit(id, body, onQueued) {
        if !this.Enabled()
            return
        pending := this.directory "\" id ".pending"
        saved := false
        try {
            FileAppend(this.deployment "`n" body, pending, "UTF-8-RAW")
            saved := true
        }
        ; Updates run in the editor session. Send from a short-lived helper so typing never waits for HTTPS.
        if IsObject(onQueued) {
            if saved
                onQueued.Call()
            return
        }
        if this.Deliver(body) {
            try FileDelete(pending)
            try this.Retry()
        }
    }

    Clean(disable := false) {
        loop files this.directory "\*.*", "F" {
            if !RegExMatch(A_LoopFileName, "^[a-f0-9]{32}\.(pending|log)$") || InStr(A_LoopFileAttrib, "L")
                continue
            days := DateDiff(A_Now, A_LoopFileTimeModified, "Days")
            if (A_LoopFileExt = "pending" ? (disable || days >= 7) : days >= 30)
                try FileDelete(A_LoopFileFullPath)
        }
    }

    Retry() {
        if !this.Enabled()
            return
        count := 0
        loop files this.directory "\*.pending", "F" {
            if !RegExMatch(A_LoopFileName, "^[a-f0-9]{32}\.pending$") || InStr(A_LoopFileAttrib, "L")
                || A_LoopFileSize > 8500 || DateDiff(A_Now, A_LoopFileTimeModified, "Days") >= 7
                continue
            pending := StrSplit(FileRead(A_LoopFileFullPath, "UTF-8"), "`n", , 2)
            if pending.Length != 2 || !(pending[1] == this.deployment)
                continue
            if !this.ValidBody(pending[2], &id) || !(A_LoopFileName == id ".pending")
                continue
            if !this.Deliver(pending[2])
                break
            try FileDelete(A_LoopFileFullPath)
            if ++count >= 3
                break
        }
    }

    ValidBody(body, &id) {
        if StrLen(body) > 8192
            return false
        lines := StrSplit(body, "`n")
        if lines.Length < 5 || !RegExMatch(lines[1], "^id=([0-9a-f]{32})\z", &match)
            || !RegExMatch(lines[2], "^utc=\d{14}\z") || !InStr(lines[3], "setup=")
            || !InStr(lines[4], "stage=") || !InStr(lines[5], "exit=")
            return false
        for i, line in lines {
            if i > 2 && !SetupDiagnostics.ValidFact(line)
                return false
        }
        id := match[1]
        return true
    }

    Deliver(body) {
        try {
            if !this.Enabled() || !this.ValidBody(body, &id)
                return false
            return this.Post(body) == "ok:" id
        }
        return false
    }

    Post(body) {
        url := "https://script.google.com/macros/s/" this.deployment "/exec"
        response := this.Request(url, body)
        ; ContentService returns a single-use URL. Only fetch the receipt, never repost.
        if response.Status = 302 || response.Status = 303 {
            location := response.GetResponseHeader("Location")
            if !RegExMatch(location, "\Ahttps://script\.googleusercontent\.com/macros/echo\?")
                return ""
            response := this.Request(location, "")
        }
        return response.Status = 200 ? response.ResponseText : ""
    }

    Request(url, body) {
        request := ComObject("WinHttp.WinHttpRequest.5.1")
        request.Open(body != "" ? "POST" : "GET", url, true)
        request.Option[6] := false ; Disable automatic redirects.
        request.SetAutoLogonPolicy(2)
        request.SetTimeouts(2000, 2500, 3000, 7000)
        if body != ""
            request.SetRequestHeader("Content-Type", "text/plain; charset=utf-8")
        request.Send(body)
        if !request.WaitForResponse(8) {
            request.Abort()
            throw Error("Diagnostics delivery timed out.")
        }
        return request
    }
}
