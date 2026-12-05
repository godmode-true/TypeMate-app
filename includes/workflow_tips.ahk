class WorkflowTips {
    static settingsSection := "WorkflowTips"
    static enabledValue := ""
    static timer := ""
    static window := ""
    static activeSeconds := 0
    static nextTipAt := 120
    static editorHwnd := 0
    static cardId := ""
    static visibleMs := 0
    static lastTick := 0

    static Enabled() {
        if (this.enabledValue = "")
            this.enabledValue := IniRead(AppPaths.UserDataFile("settings.ini"), this.settingsSection, "enabled", "0") = "1"
        return this.enabledValue
    }

    static SetEnabled(enabled) {
        IniWrite(enabled ? "1" : "0", AppPaths.UserDataFile("settings.ini"), this.settingsSection, "enabled")
        this.enabledValue := !!enabled
        this.Start()
        return this.enabledValue
    }

    static Start() {
        if !IsObject(this.timer)
            this.timer := ObjBindMethod(this, "Tick")
        if this.Enabled() {
            this.lastTick := A_TickCount
            SetTimer(this.timer, 1000)
        } else {
            SetTimer(this.timer, 0)
            this.Hide()
        }
    }

    static Lessons() {
        static tips := [
            {id: "play", hotkey: "vlcPlayPause", text: "Короткое нажатие ставит VLC на паузу. Удержание перематывает вперёд."},
            {id: "inline", key: "Tab", text: "Нажмите, чтобы принять серую подсказку из записи."},
            {id: "speaker", key: "1–9, 0, −, =", text: "В начале строки вставляют имя участника с двоеточием."},
            {id: "timecode", hotkey: "insertTimecode", text: "Вставляет время из открытой записи VLC в ваш текст."},
            {id: "search", hotkey: "workflowSearch", text: "Открывает поиск по командам, именам и сокращениям TypeMate."},
            {id: "abbreviation", hotkey: "openHotstringCreateDialog", text: "Сохраните часто повторяющуюся фразу как сокращение."},
            {id: "replace", hotkey: "findReplaceTranscript", text: "Откройте поиск и замену, чтобы исправить слово в автосубтитрах."},
            {id: "name", text: "В вариантах исправления выберите «В словарь…», чтобы запомнить имя."}
        ]
        return tips
    }

    static Tick(*) {
        now := A_TickCount
        elapsed := Max(0, Min(1250, now - this.lastTick))
        this.lastTick := now
        hwnd := DllCall("GetForegroundWindow", "Ptr")
        if IsObject(this.window) {
            if (hwnd != this.editorHwnd || A_TimeIdleKeyboard < 190) {
                this.Hide()
                return
            }
            MouseGetPos(, , &underMouse)
            if (underMouse != this.window.Hwnd)
                this.visibleMs += elapsed
            if (this.visibleMs >= 8000)
                this.Hide()
            return
        }
        if !EditorContext.IsEditorForeground(hwnd) || A_TimeIdlePhysical >= 20000
            return
        try name := WinGetTitle(hwnd)
        catch
            return
        if !RegExMatch(name, "i)\.txt(?:\s|$)")
            return

        this.activeSeconds += elapsed / 1000
        if (this.activeSeconds < this.nextTipAt || A_TimeIdlePhysical < 2300 || WorkflowSearch.visible)
            return
        monitor := WindowBounds.MonitorForWindow(hwnd)
        MonitorGet(monitor, &left, &top, &right, &bottom)
        try WinGetPos(&x, &y, &width, &height, hwnd)
        catch
            return
        if (x <= left && y <= top && x + width >= right && y + height >= bottom)
            return

        ; Try again in a minute if all lessons available today were shown already.
        this.nextTipAt := this.activeSeconds + 60
        path := AppPaths.UserDataFile("settings.ini")
        today := SubStr(A_Now, 1, 8)
        stored := StrSplit(IniRead(path, this.settingsSection, "daily", ""), "|")
        dailyCount := stored.Length = 2 && stored[1] = today && IsInteger(stored[2]) ? Integer(stored[2]) : 0
        if (dailyCount >= 3)
            return
        for tip in this.Lessons() {
            if ((tip.id = "play" || tip.id = "timecode") && !ProcessExist("vlc.exe"))
                continue
            if (tip.id = "inline" && FindReplaceDialog.ReadInlineCompletionFindWord() = "")
                continue
            last := IniRead(path, this.settingsSection, tip.id, "")
            if (last = "learned" || (RegExMatch(last, "^\d{14}$") && DateDiff(A_Now, last, "Days") < 3))
                continue
            key := tip.HasOwnProp("hotkey") ? WorkflowSearch.Shortcut(tip) : (tip.HasOwnProp("key") ? tip.key : "")
            this.Show(tip.id, key, tip.text, hwnd, monitor)
            IniWrite(A_Now, path, this.settingsSection, tip.id)
            IniWrite(today "|" (dailyCount + 1), path, this.settingsSection, "daily")
            this.nextTipAt := this.activeSeconds + 1500
            return
        }
    }

    static Show(id, key, text, hwnd, monitor) {
        this.Hide()
        MonitorGetWorkArea(monitor, &left, &top, &right)
        dpi := NotificationCenter.MonitorDpi(monitor)
        dpi := dpi > 0 ? dpi : A_ScreenDPI
        scale := dpi / 96
        px := value => Round(value * scale)
        fontSize := 10.5 * dpi / A_ScreenDPI
        height := px(42)
        pad := px(13)
        gap := px(12)
        row := "x0 y0 w1 h" height " +0x200"
        card := Gui("-DPIScale -Caption +AlwaysOnTop +ToolWindow -SysMenu +E0x08000000", "Подсказка TypeMate")
        card.BackColor := UiNative.SurfaceModal
        contentX := pad
        if (key != "") {
            card.SetFont("s" fontSize " w700 c" UiNative.Accent, "Segoe UI")
            shortcut := card.AddText(row, key)
            keyWidth := UiNative.SingleLineWidth(shortcut) + px(2)
            shortcut.Move(pad, 0, keyWidth)
            contentX += keyWidth + gap
        }
        card.SetFont("s" fontSize " w400 c" UiNative.Text, "Segoe UI")
        caption := card.AddText(row " +0x4000", text) ; SS_ENDELLIPSIS on unusually narrow monitors
        captionWidth := UiNative.SingleLineWidth(caption) + px(3)
        card.SetFont("s" (9 * dpi / A_ScreenDPI) " w600 c" UiNative.Accent, "Segoe UI")
        learn := card.AddText(row " Center", "Понятно")
        learnWidth := UiNative.SingleLineWidth(learn) + px(7)
        learn.OnEvent("Click", ObjBindMethod(this, "Learn"))
        card.SetFont("s" (14 * dpi / A_ScreenDPI) " w400 c" UiNative.Muted, "Segoe UI")
        close := card.AddText(row " Center", "×")
        closeWidth := px(22)
        close.OnEvent("Click", ObjBindMethod(this, "Hide"))
        actionsWidth := gap + learnWidth + gap + closeWidth + pad
        width := Min(contentX + captionWidth + actionsWidth, right - left - px(32))
        caption.Move(contentX, 0, Max(1, width - contentX - actionsWidth))
        learn.Move(width - actionsWidth + gap, 0, learnWidth)
        close.Move(width - pad - closeWidth, 0, closeWidth)
        region := DllCall("gdi32\CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", width, "Int", height, "Int", px(14), "Int", px(14), "Ptr")
        if region && !DllCall("SetWindowRgn", "Ptr", card.Hwnd, "Ptr", region, "Int", false)
            DllCall("gdi32\DeleteObject", "Ptr", region)
        this.editorHwnd := hwnd
        this.cardId := id
        this.window := card
        this.visibleMs := 0
        card.Show("NoActivate x" (left + (right - left - width) // 2) " y" (top + px(44)) " w" width " h" height)
        if IsObject(this.timer)
            SetTimer(this.timer, 150)
    }

    static Learn(*) {
        if (this.cardId != "")
            try IniWrite("learned", AppPaths.UserDataFile("settings.ini"), this.settingsSection, this.cardId)
        this.Hide()
    }

    static Hide(*) {
        if IsObject(this.window)
            this.window.Destroy()
        this.window := ""
        this.cardId := ""
        if (this.Enabled() && IsObject(this.timer))
            SetTimer(this.timer, 1000)
    }
}
