class VscodeIpc {
    static RequestQuickFix(action := "openMenu") {
        action := Trim(action)
        if (action = "")
            action := "openMenu"

        id := A_NowUTC "-" A_TickCount "-" Random(100000, 999999)
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' AppUtil.JsonEscape(id) '",'
        json .= '"action":"' AppUtil.JsonEscape(action) '",'
        json .= '"requestedAt":' this.UnixTimeMillis()
        json .= "}"

        return AppUtil.WriteTextAtomic(AppPaths.UserDataFile("vscode-quick-fix-request.json"), json, "UTF-8")
    }

    static RequestEditorCommand(command) {
        command := Trim(command)
        if (command = "")
            return false

        id := A_NowUTC "-" A_TickCount "-" Random(100000, 999999)
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' AppUtil.JsonEscape(id) '",'
        json .= '"command":"' AppUtil.JsonEscape(command) '",'
        json .= '"requestedAt":' this.UnixTimeMillis()
        json .= "}"

        return AppUtil.WriteTextAtomic(AppPaths.UserDataFile("vscode-editor-command-request.json"), json, "UTF-8")
    }

    static UnixTimeMillis() {
        return (DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000) + A_MSec
    }

    static TimecodeRequestPath() {
        return AppPaths.PersistentUserDataDir() "\vscode-timecode-insert.txt"
    }

    static RequestTimecodeInsert(timecode, &payload) {
        payload := this.UnixTimeMillis() "|" SubStr(timecode, 2, -1)
        return AppUtil.WriteTextAtomic(this.TimecodeRequestPath(), payload, "UTF-8")
    }
}
