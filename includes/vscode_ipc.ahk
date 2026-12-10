class VscodeIpc {
    static requestSequence := 0
    static lastForeground := 0
    static editorInForeground := false
    static lastLanguageId := -1
    static nextLayoutWrite := 0

    static RequestQuickFix(action := "openMenu") {
        action := Trim(action)
        if (action = "")
            action := "openMenu"

        id := this.NextRequestId()
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' AppUtil.JsonEscape(id) '",'
        json .= '"action":"' AppUtil.JsonEscape(action) '",'
        json .= '"requestedAt":' this.UnixTimeMillis()
        json .= "}"

        path := this.RequestPath("vscode-quick-fix-request.json", id)
        return AppUtil.WriteTextAtomic(path, json, "UTF-8")
    }

    static RequestEditorCommand(command) {
        command := Trim(command)
        if (command = "")
            return false

        id := this.NextRequestId()
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' AppUtil.JsonEscape(id) '",'
        json .= '"command":"' AppUtil.JsonEscape(command) '",'
        json .= '"requestedAt":' this.UnixTimeMillis()
        json .= "}"

        path := this.RequestPath("vscode-editor-command-request.json", id)
        return AppUtil.WriteTextAtomic(path, json, "UTF-8")
    }

    static UnixTimeMillis() {
        return (DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000) + A_MSec
    }

    static NextRequestId() {
        return Format("{:013}-{:010}-{:010}", this.UnixTimeMillis(), ProcessExist(), ++this.requestSequence)
    }

    static RequestPath(name, id) {
        path := AppPaths.PersistentUserDataDir() "\" name
        try {
            marker := FileRead(AppPaths.PersistentUserDataDir() "\vscode-extension-active.json", "UTF-8")
            if RegExMatch(marker, '"requestQueue"\s*:\s*true\b')
                && RegExMatch(marker, '"pid"\s*:\s*([1-9]\d*)', &pid) && ProcessExist(Integer(pid[1]))
                return path ".queue\" id "-" pid[1] ".request"
        }
        return path
    }

    static RequestTimecodeInsert(timecode, &request) {
        payload := this.UnixTimeMillis() "|" SubStr(timecode, 2, -1)
        path := this.RequestPath("vscode-timecode-insert.txt", this.NextRequestId())
        request := { path: path, payload: payload }
        return AppUtil.WriteTextAtomic(path, payload, "UTF-8")
    }

    static PublishKeyboardLayout(*) {
        hwnd := DllCall("GetForegroundWindow", "Ptr")
        if (hwnd != this.lastForeground) {
            this.lastForeground := hwnd
            this.editorInForeground := hwnd && EditorContext.IsEditorForeground(hwnd)
        }
        languageId := 0
        if this.editorInForeground {
            thread := DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "Ptr", 0, "UInt")
            if thread
                languageId := DllCall("GetKeyboardLayout", "UInt", thread, "Ptr") & 0xFFFF
        }
        if (languageId = this.lastLanguageId || A_TickCount < this.nextLayoutWrite)
            return
        path := AppPaths.PersistentUserDataDir() "\vscode-keyboard-layout.txt"
        this.nextLayoutWrite := A_TickCount + 1000
        try {
            if AppUtil.WriteTextAtomic(path, ProcessExist() "|" languageId, "UTF-8-RAW", 1) {
                this.lastLanguageId := languageId
                this.nextLayoutWrite := 0
            }
        }
    }
}
