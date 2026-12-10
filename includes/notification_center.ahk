class NotificationSettings {
    static section := "Notifications"
    static initialized := false
    static cornerValue := "bottomRight"
    static displayDurationSeconds := 5
    static taskSoundsValue := true

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.cornerValue := this.NormalizeCorner(IniRead(this.SettingsPath(), this.section, "corner", this.cornerValue))
        this.displayDurationSeconds := this.ReadDurationSeconds("durationSeconds", 5)
        this.taskSoundsValue := IniRead(this.SettingsPath(), this.section, "taskSoundsEnabled", "1") = "1"
        IniWrite(this.cornerValue, this.SettingsPath(), this.section, "corner")
        this.initialized := true
    }

    static Corner() {
        if !this.initialized
            this.Init()
        return this.cornerValue
    }

    static SetCorner(value) {
        if !this.initialized
            this.Init()

        this.cornerValue := this.NormalizeCorner(value)
        IniWrite(this.cornerValue, this.SettingsPath(), this.section, "corner")
        return this.cornerValue
    }

    static DurationSeconds() {
        if !this.initialized
            this.Init()
        return this.displayDurationSeconds
    }

    static DurationMs() {
        return this.DurationSeconds() * 1000
    }

    static TaskSoundsEnabled() {
        if !this.initialized
            this.Init()
        return this.taskSoundsValue
    }

    static SetTaskSoundsEnabled(enabled) {
        if !this.initialized
            this.Init()
        IniWrite(enabled ? 1 : 0, this.SettingsPath(), this.section, "taskSoundsEnabled")
        this.taskSoundsValue := !!enabled
        if !enabled
            TaskNotificationSound.Clear()
        return this.taskSoundsValue
    }

    static SetDurationSeconds(value) {
        if !this.initialized
            this.Init()

        seconds := Max(1, Min(30, Round(value + 0)))
        this.displayDurationSeconds := seconds
        IniWrite(seconds, this.SettingsPath(), this.section, "durationSeconds")
        return this.displayDurationSeconds
    }

    static ResetToDefaults() {
        if !this.initialized
            this.Init()

        this.SetCorner("bottomRight")
        this.SetDurationSeconds(5)
        this.SetTaskSoundsEnabled(true)
    }

    static NormalizeCorner(value) {
        switch value {
            case "topLeft", "topRight", "bottomLeft", "bottomRight":
                return value
            default:
                return "bottomRight"
        }
    }

    static ReadDurationSeconds(key, defaultValue) {
        raw := IniRead(this.SettingsPath(), this.section, key, defaultValue)
        seconds := Max(1, Min(30, Round(raw + 0)))
        IniWrite(seconds, this.SettingsPath(), this.section, key)
        return seconds
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}

class TaskNotificationSound {
    static kind := ""
    static expiresAt := 0
    static nextPlayAt := 0
    static timer := (*) => TaskNotificationSound.TryPlay()

    static Queue(kind) {
        if !NotificationSettings.TaskSoundsEnabled()
            return

        if (this.kind = "" || kind = "error") {
            this.kind := kind
            this.expiresAt := A_TickCount + 12000
        }
        SetTimer(this.timer, -350)
    }

    static Clear() {
        SetTimer(this.timer, 0)
        this.kind := ""
    }

    static TryPlay() {
        if (this.kind = "" || A_TickCount >= this.expiresAt) {
            this.Clear()
            return
        }
        if (A_TimeIdlePhysical < 700 || A_TickCount < this.nextPlayAt) {
            SetTimer(this.timer, -750)
            return
        }
        if ProcessExist("vlc.exe") {
            status := VlcController.GetStatus()
            state := status.Get("state", "")
            if (state = "playing" || A_TimeIdlePhysical < 700) {
                SetTimer(this.timer, -1500)
                return
            }
            if (state != "paused" && state != "stopped") {
                this.Clear()
                return
            }
        }
        if (this.kind = "")
            return
        path := AppPaths.TaskSoundPath(this.kind)
        this.Clear()
        ; Preserve any current waveform, including the reward chime.
        if DllCall("winmm\PlaySoundW", "Str", path, "Ptr", 0, "UInt", 0x00020013, "Int")
            this.nextPlayAt := A_TickCount + 3000
    }
}

class NotificationCenter {
    static queue := []
    static visible := []
    static maxVisible := 3
    static maxQueued := 18
    static tickTimer := ""
    static monitor := 0
    static corner := ""
    static motion := false
    static editorFeedback := ""
    static progressItem := ""

    static FormatTenge(tenths) {
        whole := RegExReplace(String(tenths // 10), "\B(?=(?:\d{3})+$)", Chr(0x202F))
        fraction := Mod(tenths, 10)
        return whole (fraction ? "," fraction : "") " ₸"
    }

    static Show(title, message := "", kind := "info", durationMs := 0, editorStatusBar := "",
        action := "", progress := 0) {
        previousCritical := A_IsCritical
        Critical("On")
        try {
            now := this.Now()
            item := {
                title: Trim(title) != "" ? Trim(title) : "TypeMate",
                message: Trim(message),
                kind: StrLower(Trim(kind)),
                duration: durationMs > 0 ? durationMs : NotificationSettings.DurationMs(),
                createdAt: now,
                count: 1,
                editorAnchor: "",
                action: action,
                progress: progress
            }
            if (item.kind = "reward") {
                try DllCall("winmm\PlaySoundW", "Str", AppPaths.TranscriptRewardSoundPath(), "Ptr", 0,
                    "UInt", 0x00020003, "Int")
                if IsObject(editorStatusBar)
                    item.editorAnchor := this.RewardStatusBarAnchor(editorStatusBar)
            }
            if IsObject(item.editorAnchor)
                this.DismissEditorFeedback()
            if (item.kind = "progress") {
                if IsObject(this.progressItem) {
                    current := this.progressItem
                    if (current.title = item.title && current.message = item.message && current.progress = item.progress)
                        return true
                    current.title := item.title
                    current.message := item.message
                    current.progress := item.progress
                } else {
                    this.progressItem := item
                    this.queue.InsertAt(1, item)
                }
            } else if !this.Coalesce(item, now)
                this.Enqueue(item)

            if !this.monitor {
                this.monitor := this.TargetMonitor()
                this.motion := this.ClientAnimationEnabled()
            }
            this.LayoutStack()
            this.StartTickTimer()
            return true
        } catch {
            return false
        } finally {
            Critical(previousCritical ? previousCritical : "Off")
        }
    }

    static ShowProgress(title, message, percent := 0) {
        return this.Show(title, message, "progress", , , , Min(100, Max(0, percent)))
    }

    static FinishProgress() {
        if !IsObject(this.progressItem)
            return
        item := this.progressItem
        this.progressItem := ""
        for index, pending in this.queue {
            if (ObjPtr(pending) = ObjPtr(item)) {
                this.queue.RemoveAt(index)
                break
            }
        }
        for card in this.visible {
            if (ObjPtr(card.item) = ObjPtr(item)) {
                this.CloseCard(card)
                break
            }
        }
    }

    static StartTickTimer() {
        if !IsObject(this.tickTimer) {
            this.tickTimer := ObjBindMethod(this, "Tick")
            SetTimer(this.tickTimer, 50)
        }
    }

    static ShowEditorFeedback(hwnd, zoom, height, kind, original, replacement, previewSignal := "") {
        previousCritical := A_IsCritical
        previewPath := ""
        Critical("On")
        try {
            if (DllCall("GetForegroundWindow", "Ptr") != hwnd || this.HasAnchoredReward())
                return
            anchor := this.EditorStatusBarBounds(hwnd, zoom, height)
            if !IsObject(anchor)
                return
            now := this.Now()
            card := this.editorFeedback
            if previewSignal != "" {
                if IsObject(card) && card.item.kind = "correction"
                    return false
                ; Claim a preview only when it can be displayed. The extension removes it when the input changes.
                previewPath := previewSignal ".preview"
                try FileMove(previewSignal, previewPath)
                catch
                    return false
            }
            if previewPath = "" && IsObject(card) && !card.closingAt && card.item.kind = kind && card.item.editorAnchor.hwnd = hwnd {
                card.item.editorAnchor := anchor
                card.titleControl.Text := original
                card.messageControl.Text := replacement
                card.deadline := now + card.item.duration
            } else {
                this.DismissEditorFeedback()
                card := this.editorFeedback := NotificationToast({
                    title: original, message: replacement, kind: kind, count: 1,
                    duration: previewPath = "" ? 1750 : 30000, editorAnchor: anchor, previewPath: previewPath
                })
            }
            this.LayoutEditorCard(card)
            card.ShowAt(this.EditorCardBounds(card, anchor), now, this.ClientAnimationEnabled(), 0)
            this.StartTickTimer()
            return true
        } catch {
            if previewPath != ""
                try FileDelete(previewPath)
            this.DismissEditorFeedback()
            return false
        } finally {
            Critical(previousCritical ? previousCritical : "Off")
        }
    }

    static DismissEditorFeedback() {
        card := this.editorFeedback
        if IsObject(card) {
            card.Destroy()
            if card.item.previewPath != ""
                try FileDelete(card.item.previewPath)
        }
        this.editorFeedback := ""
    }

    static Coalesce(item, now) {
        if (item.kind = "reward")
            return false
        for card in this.visible {
            if !card.closingAt && this.SameMessage(card.item, item, now) {
                card.item.count += 1
                card.deadline := now + Max(card.item.duration, item.duration)
                if card.pausedAt
                    card.pausedAt := now
                return true
            }
        }
        for pending in this.queue {
            if this.SameMessage(pending, item, now) {
                pending.count += 1
                pending.duration := Max(pending.duration, item.duration)
                return true
            }
        }
        return false
    }

    static SameMessage(first, second, now) {
        return first.kind = second.kind
            && first.title == second.title
            && first.message == second.message
            && now - first.createdAt <= 3000
    }

    static Enqueue(item) {
        if (item.kind = "error") {
            index := 1
            while (index <= this.queue.Length && this.queue[index].kind = "error")
                index += 1
            this.queue.InsertAt(index, item)
        } else {
            this.queue.Push(item)
        }
        this.TrimQueue()
    }

    static TrimQueue() {
        while (this.queue.Length > this.maxQueued) {
            index := this.queue.Length
            while (index > 1 && this.queue[index].kind = "error")
                index -= 1
            this.queue.RemoveAt(index)
        }
    }

    static RewardStatusBarAnchor(bar) {
        if this.HasAnchoredReward()
            return ""
        hwnd := DllCall("GetForegroundWindow", "Ptr")
        return this.EditorStatusBarBounds(hwnd, bar.zoom, bar.height)
    }

    static HasAnchoredReward() {
        for card in this.visible {
            if IsObject(card.item.editorAnchor)
                return true
        }
        for item in this.queue {
            if IsObject(item.editorAnchor)
                return true
        }
        return false
    }

    static EditorStatusBarBounds(hwnd, zoom, logicalHeight) {
        if !EditorContext.IsEditorForeground(hwnd) || zoom < 250 || zoom > 4000
            return ""
        rect := Buffer(16, 0)
        origin := Buffer(8, 0)
        if !DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect) || !DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", origin)
            return ""
        dpi := DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt")
        scale := (dpi ? dpi : A_ScreenDPI) / 96 * zoom / 1000
        width := NumGet(rect, 8, "Int")
        height := Round(logicalHeight * scale)
        if width < Round(680 * scale) || height < 12 || NumGet(rect, 12, "Int") <= height
            return ""
        return {
            hwnd: hwnd, x: NumGet(origin, 0, "Int"), y: NumGet(origin, 4, "Int") + NumGet(rect, 12, "Int") - height,
            width: width, height: height, scale: scale, zoom: zoom, logicalHeight: logicalHeight
        }
    }

    static EditorCardBounds(card, anchor) {
        return {
            x: anchor.x + (anchor.width - card.width) // 2, y: anchor.y + (anchor.height - card.height) // 2,
            w: card.width, h: card.height
        }
    }

    static LayoutEditorCard(card) {
        anchor := card.item.editorAnchor
        card.Layout(Min(Round(anchor.width * .45), Round(480 * anchor.scale)), anchor.height, anchor.scale)
    }

    static LayoutStack() {
        if (this.monitor > MonitorGetCount())
            this.monitor := WindowBounds.PrimaryMonitor()
        this.corner := NotificationSettings.Corner()
        area := this.SafeArea(this.monitor)
        dpi := this.MonitorDpi(this.monitor)
        scale := (dpi > 0 ? dpi : A_ScreenDPI) / 96
        margin := Round(16 * scale)
        gap := Round(9 * scale)
        availableWidth := Max(1, area.right - area.left - 2 * margin)
        width := Min(Round(354 * scale), availableWidth)
        rewardWidth := Min(Round(480 * scale), availableWidth)
        remaining := Max(1, area.bottom - area.top - 2 * margin)
        heightLimit := Round(200 * scale)
        minHeight := Round(74 * scale)

        ; A smaller work area can move the upper cards back into the queue.
        keep := 0
        for card in this.visible {
            if IsObject(card.item.editorAnchor) {
                this.LayoutEditorCard(card)
                keep += 1
                continue
            }
            reward := card.item.kind = "reward"
            if (keep > 0 && remaining < (reward ? Round(44 * scale) : minHeight))
                break
            card.Layout(reward ? rewardWidth : width, Min(heightLimit, Max(1, remaining)), scale)
            remaining -= card.height + gap
            keep += 1
        }
        while (this.visible.Length > keep) {
            card := this.visible.Pop()
            if !card.closingAt
                this.queue.InsertAt(1, card.item)
            card.Destroy()
        }
        this.TrimQueue()
        while (this.queue.Length && this.visible.Length < this.maxVisible) {
            item := this.queue[1]
            reward := item.kind = "reward"
            anchor := item.editorAnchor
            if IsObject(anchor) {
                item.editorAnchor := DllCall("GetForegroundWindow", "Ptr") = anchor.hwnd
                    ? this.EditorStatusBarBounds(anchor.hwnd, anchor.zoom, anchor.logicalHeight)
                    : ""
            }
            anchored := IsObject(item.editorAnchor)
            if (!anchored && this.visible.Length && remaining < (reward ? Round(44 * scale) : minHeight))
                break
            card := NotificationToast(item)
            try {
                if anchored
                    this.LayoutEditorCard(card)
                else
                    card.Layout(reward ? rewardWidth : width, Min(heightLimit, Max(1, remaining)), scale)
            } catch as err {
                card.Destroy()
                throw err
            }
            if !anchored
                remaining -= card.height + gap
            this.visible.Push(card)
            this.queue.RemoveAt(1)
        }

        stack := []
        for card in this.visible {
            if !IsObject(card.item.editorAnchor)
                stack.Push(card)
        }
        bounds := this.StackBounds(stack, area, this.corner, margin, gap)
        now := this.Now()
        stackIndex := 0
        for card in this.visible {
            anchor := card.item.editorAnchor
            if IsObject(anchor)
                card.ShowAt(this.EditorCardBounds(card, anchor), now, this.motion, 0)
            else {
                stackIndex += 1
                card.ShowAt(bounds[stackIndex], now, this.motion, stackIndex = 1 ? this.queue.Length : 0)
            }
        }
    }

    static StackBounds(cards, area, corner, margin, gap) {
        bottom := InStr(corner, "bottom")
        edge := bottom ? area.bottom - margin : area.top + margin
        positions := []
        for card in cards {
            left := InStr(corner, "right") ? area.right - margin - card.width : area.left + margin
            top := bottom ? edge - card.height : edge
            positions.Push({ x: left, y: top, w: card.width, h: card.height })
            edge := bottom ? top - gap : top + card.height + gap
        }
        return positions
    }

    static Now() {
        return DllCall("GetTickCount64", "UInt64")
    }

    static Tick(*) {
        previousCritical := A_IsCritical
        Critical("On")
        try {
            now := this.Now()
            mouseWindow := 0
            mouseControl := 0
            try MouseGetPos(, , &mouseWindow, &mouseControl, 2)
            mouseWindow := IsSet(mouseWindow) ? mouseWindow : 0
            mouseControl := IsSet(mouseControl) ? mouseControl : 0
            feedback := this.editorFeedback
            if IsObject(feedback) {
                anchor := feedback.item.editorAnchor
                current := DllCall("GetForegroundWindow", "Ptr") = anchor.hwnd
                    ? this.EditorStatusBarBounds(anchor.hwnd, anchor.zoom, anchor.logicalHeight) : ""
                if !IsObject(current) || (feedback.item.previewPath != "" && !FileExist(feedback.item.previewPath))
                    || feedback.Tick(now, mouseWindow, mouseControl) {
                    this.DismissEditorFeedback()
                } else if (current.x != anchor.x || current.y != anchor.y || current.width != anchor.width
                    || current.height != anchor.height || current.scale != anchor.scale) {
                    feedback.item.editorAnchor := current
                    this.LayoutEditorCard(feedback)
                    feedback.ShowAt(this.EditorCardBounds(feedback, current), now, this.ClientAnimationEnabled(), 0)
                }
            }
            changed := false
            index := this.visible.Length
            while (index > 0) {
                card := this.visible[index]
                anchor := card.item.editorAnchor
                anchorLost := IsObject(anchor) && DllCall("GetForegroundWindow", "Ptr") != anchor.hwnd
                if !anchorLost && IsObject(anchor) {
                    current := this.EditorStatusBarBounds(anchor.hwnd, anchor.zoom, anchor.logicalHeight)
                    anchorLost := !IsObject(current)
                    if !anchorLost && (current.x != anchor.x || current.y != anchor.y
                        || current.width != anchor.width || current.height != anchor.height || current.scale != anchor.scale) {
                        card.item.editorAnchor := current
                        changed := true
                    }
                }
                if anchorLost || card.Tick(now, mouseWindow, mouseControl) {
                    this.visible.RemoveAt(index)
                    card.Destroy()
                    changed := true
                }
                index -= 1
            }
            if (!this.visible.Length && !this.queue.Length) {
                if !IsObject(this.editorFeedback)
                    this.Shutdown()
                return
            }
            if (changed || this.corner != NotificationSettings.Corner())
                this.LayoutStack()
        } finally {
            Critical(previousCritical ? previousCritical : "Off")
        }
    }

    static CloseCard(card, *) {
        if !card.closingAt
            card.closingAt := this.Now()
    }

    static Shutdown(*) {
        this.DismissEditorFeedback()
        if IsObject(this.tickTimer)
            SetTimer(this.tickTimer, 0)
        this.tickTimer := ""
        for card in this.visible
            card.Destroy()
        this.visible := []
        this.queue := []
        this.progressItem := ""
        this.monitor := 0
    }

    static TargetMonitor() {
        return WindowBounds.MonitorForWindow(WinExist("A"))
    }

    static ClientAnimationEnabled() {
        value := Buffer(4)
        return DllCall("user32\SystemParametersInfoW", "UInt", 0x1042, "UInt", 0, "Ptr", value, "UInt", 0)
            && NumGet(value, 0, "Int") != 0
    }

    static MonitorDpi(monitor) {
        try MonitorGet(monitor, &left, &top, &right, &bottom)
        catch
            return 0

        point := Buffer(8)
        NumPut("Int", left + ((right - left) // 2), "Int", top + ((bottom - top) // 2), point)
        hmon := DllCall("user32\MonitorFromPoint", "Int64", NumGet(point, 0, "Int64"), "UInt", 2, "Ptr")
        if !hmon
            return 0

        dpiX := 0
        dpiY := 0
        try {
            hr := DllCall("shcore\GetDpiForMonitor", "Ptr", hmon, "Int", 0, "UInt*", &dpiX, "UInt*", &dpiY, "Int")
            return hr = 0 ? dpiX : 0
        }
        return 0
    }

    static SafeArea(monitor) {
        try MonitorGet(monitor, &screenLeft, &screenTop, &screenRight, &screenBottom)
        catch {
            screenLeft := 0
            screenTop := 0
            screenRight := A_ScreenWidth
            screenBottom := A_ScreenHeight
        }

        try MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
        catch {
            left := screenLeft
            top := screenTop
            right := screenRight
            bottom := screenBottom
        }

        area := { left: left, top: top, right: right, bottom: bottom }
        this.ApplyVisibleTaskbars(area, {
            left: screenLeft,
            top: screenTop,
            right: screenRight,
            bottom: screenBottom
        })

        return area
    }

    static ApplyVisibleTaskbars(area, screen) {
        for className in ["Shell_TrayWnd", "Shell_SecondaryTrayWnd"] {
            try hwnds := WinGetList("ahk_class " className)
            catch
                continue

            for hwnd in hwnds {
                if !DllCall("IsWindowVisible", "Ptr", hwnd)
                    continue

                try WinGetPos(&x, &y, &w, &h, "ahk_id " hwnd)
                catch
                    continue

                taskbar := { left: x, top: y, right: x + w, bottom: y + h }
                if !this.RectsOverlap(taskbar, screen)
                    continue

                edge := this.TaskbarEdge(taskbar, screen)
                switch edge {
                    case "top":
                        area.top := Max(area.top, taskbar.bottom)
                    case "bottom":
                        area.bottom := Min(area.bottom, taskbar.top)
                    case "left":
                        area.left := Max(area.left, taskbar.right)
                    case "right":
                        area.right := Min(area.right, taskbar.left)
                }
            }
        }
    }

    static TaskbarEdge(taskbar, screen) {
        tolerance := 10
        if (taskbar.right - taskbar.left >= taskbar.bottom - taskbar.top) {
            if (Abs(taskbar.top - screen.top) <= tolerance)
                return "top"
            if (Abs(taskbar.bottom - screen.bottom) <= tolerance)
                return "bottom"
            return taskbar.top < screen.top + ((screen.bottom - screen.top) / 2) ? "top" : "bottom"
        }

        if (Abs(taskbar.left - screen.left) <= tolerance)
            return "left"
        if (Abs(taskbar.right - screen.right) <= tolerance)
            return "right"
        return taskbar.left < screen.left + ((screen.right - screen.left) / 2) ? "left" : "right"
    }

    static RectsOverlap(a, b) {
        return a.left < b.right
            && a.right > b.left
            && a.top < b.bottom
            && a.bottom > b.top
    }
}

class NotificationToast {
    static fadeMs := 145
    static compactHeight := 20

    __New(item) {
        this.item := item
        this.shownAt := 0
        this.deadline := 0
        this.pausedAt := 0
        this.closingAt := 0
        this.closeHovered := false
        this.hasLayer := false
        this.motion := false
        this.scale := 0
        this.bounds := ""
        this.editorFeedback := item.kind = "hotstring" || item.kind = "correction"
        this.statusBarCard := item.HasOwnProp("editorAnchor") && IsObject(item.editorAnchor)
        this.compactReward := item.kind = "reward" && this.statusBarCard
        styles := "-DPIScale -Caption +AlwaysOnTop +ToolWindow -SysMenu -Border +E0x08000000"
        if this.statusBarCard
            styles .= " +E0x20" ; The transient strip is click-through once layered.
        this.window := Gui(styles,
            "TypeMate — уведомление")
        try this.BuildWindow()
        catch as err {
            this.Destroy()
            throw err
        }
    }

    BuildWindow() {
        gui := this.window
        this.reward := this.item.kind = "reward"
        this.surface := this.reward ? "173426" : this.item.kind = "hotstring" ? "202E4B"
            : this.editorFeedback ? "3B2E24" : UiNative.Panel
        gui.BackColor := this.surface
        gui.MarginX := 0
        gui.MarginY := 0
        bounds := "x0 y0 w1 h1"
        ; Fluent Emoji's color rendering of U+1F911, bundled with its MIT license.
        this.emojiPath := this.reward ? AppPaths.TranscriptRewardEmojiPath() : ""
        if this.emojiPath != "" && FileExist(this.emojiPath) {
            this.iconControl := gui.AddPicture(bounds " BackgroundTrans")
        } else {
            this.emojiPath := ""
            iconColor := UiNative.KindColor(this.reward ? "success" : this.item.kind)
            this.iconControl := gui.AddText(bounds " Center +0x200 Background" (this.reward ? this.surface : UiNative.Panel2)
                " c" iconColor, this.StatusGlyph())
        }
        this.closeControl := gui.AddText(bounds " Center +0x200 Background" this.surface, Chr(0xE711))
        this.closeControl.OnEvent("Click", ObjBindMethod(NotificationCenter, "CloseCard", this))
        this.queueBadgeControl := gui.AddText(bounds " Right +0x200 Background" UiNative.Panel)
        this.queueBadgeControl.Visible := false
        if this.reward {
            options := bounds " +0x200 Background" this.surface
            this.titleControl := gui.AddText(options, this.item.title)
            this.messageControl := gui.AddText(options, this.item.message)
            this.rewardCaption := gui.AddText(options, "за документ")
            gui.Title := "TypeMate — " this.item.message " за документ · " this.item.title
        } else if this.editorFeedback {
            options := bounds " +0x4280 Background" this.surface
            this.titleControl := gui.AddText(options, this.item.title)
            this.messageControl := gui.AddText(options, this.item.message)
            this.iconControl.Visible := false
            this.closeControl.Visible := false
            gui.Title := "TypeMate — " (this.item.kind = "hotstring" ? "Подсказка сокращения" : "Текст исправлен")
        } else {
            options := bounds " Multi ReadOnly -VScroll -Border -E0x200 -TabStop Background" this.surface
            this.titleControl := gui.AddEdit(options)
            this.messageControl := gui.AddEdit(options)
        }
        if (this.item.kind = "progress") {
            this.closeControl.Visible := false
            this.progressControl := gui.AddProgress(bounds " Range0-100 -Theme c" UiNative.Accent
                " Background" UiNative.LineStrong)
        }
        if this.item.HasOwnProp("action") && IsObject(this.item.action) {
            this.actionControl := gui.AddButton(bounds, this.item.action.label)
            this.actionControl.OnEvent("Click", ObjBindMethod(this, "InvokeAction"))
        }
        gui.OnEvent("Close", ObjBindMethod(NotificationCenter, "CloseCard", this))
        gui.Show("NA Hide x-32000 y-32000 w1 h1")
    }

    StatusGlyph() {
        switch this.item.kind {
            case "reward": return "🤑"
            case "success": return Chr(0xE73E)
            case "warning": return Chr(0xE7BA)
            case "error": return Chr(0xEA39)
            default: return Chr(0xE946)
        }
    }

    Layout(width, heightLimit, scale) {
        this.UpdateScale(scale)
        if this.reward {
            this.LayoutReward(width, heightLimit)
            return
        }
        if this.editorFeedback {
            this.LayoutEditorFeedback(width, heightLimit)
            return
        }
        this.width := width
        pad := this.Px(14)
        extraHeight := this.HasOwnProp("progressControl") ? this.Px(12)
            : this.HasOwnProp("actionControl") ? this.Px(34) : 0
        contentLimit := Max(1, heightLimit - extraHeight)
        icon := this.Px(28)
        closeSize := this.Px(28)
        closeX := Max(pad, width - pad - closeSize)
        badgeWidth := this.Px(47)
        badgeX := Max(pad, closeX - badgeWidth - this.Px(4))
        textX := Min(pad + icon + this.Px(10), closeX)
        titleY := pad + this.Px(4)
        titleLimit := Max(1, Min(this.titleLineHeight * 2 + this.Px(4), contentLimit - titleY - pad))
        titleWidth := Max(1, badgeX - textX - this.Px(6))
        titleHeight := this.MeasureEditText(this.titleControl, this.item.title, titleWidth,
            titleLimit, this.titleLineHeight)
        this.titleControl.Move(textX, titleY, titleWidth, titleHeight)
        this.iconControl.Move(pad, pad, icon, icon)
        this.closeControl.Move(closeX, pad, closeSize, closeSize)
        this.queueBadgeControl.Move(badgeX, pad, badgeWidth, closeSize)
        headerBottom := Max(pad + closeSize, titleY + titleHeight)
        hasMessage := this.item.message != ""
        this.height := Min(contentLimit, headerBottom + pad)
        if hasMessage {
            messageY := headerBottom + this.Px(5)
            messageWidth := Max(1, width - textX - pad)
            messageLimit := Max(1, contentLimit - messageY - pad)
            messageHeight := this.MeasureEditText(this.messageControl, this.item.message, messageWidth,
                messageLimit, this.messageLineHeight)
            this.messageControl.Move(textX, messageY, messageWidth, messageHeight)
            this.height := Min(contentLimit, messageY + messageHeight + pad)
        }
        this.messageControl.Visible := hasMessage
        if this.HasOwnProp("progressControl") {
            rowY := Max(0, this.height - pad + this.Px(6))
            this.progressControl.Move(textX, rowY, Max(1, width - textX - pad), this.Px(6))
            this.progressControl.Value := this.item.progress
            this.height := rowY + this.Px(6) + pad
        }
        if this.HasOwnProp("actionControl") {
            rowY := Max(0, this.height - pad + this.Px(6))
            this.actionControl.Move(textX, rowY, Max(1, Min(this.Px(108), width - textX - pad)), this.Px(28))
            this.height := rowY + this.Px(28) + pad
        }
    }

    InvokeAction(*) {
        NotificationCenter.CloseCard(this)
        this.item.action.callback.Call()
    }

    LayoutReward(limit, heightLimit) {
        pad := this.Px(this.compactReward ? 8 : 12)
        icon := this.Px(this.compactReward ? 14 : 20)
        closeSize := this.compactReward ? 0 : this.Px(22)
        iconGap := this.Px(9)
        amountGap := this.Px(this.compactReward ? 11 : 15)
        captionGap := this.Px(6)
        closeGap := this.compactReward ? 0 : this.Px(7)
        increase := this.SingleLineWidth(this.titleControl)
        total := this.SingleLineWidth(this.messageControl)
        this.rewardCaption.Text := "за документ"
        caption := this.SingleLineWidth(this.rewardCaption)
        width := 2 * pad + icon + iconGap + total + captionGap + caption + amountGap + increase + closeGap + closeSize
        if (width > limit) {
            this.rewardCaption.Text := "итого"
            shortCaption := this.SingleLineWidth(this.rewardCaption)
            width -= caption - shortCaption
            caption := shortCaption
        }
        if (width > limit) {
            width -= caption + captionGap
            caption := 0
            captionGap := 0
        }
        this.width := Min(width, limit)
        this.height := Min(heightLimit, this.Px(this.compactReward ? NotificationToast.compactHeight : 44))
        closeX := Max(pad, this.width - pad - closeSize)
        increaseX := closeX - closeGap - increase
        totalX := pad + icon + iconGap
        this.iconControl.Move(pad, (this.height - icon) // 2, icon, icon)
        this.messageControl.Move(totalX, 0, Max(1, Min(total, increaseX - amountGap - totalX)), this.height)
        captionX := totalX + total + captionGap
        this.rewardCaption.Visible := caption > 0
        this.rewardCaption.Move(captionX, 0, Max(1, caption), this.height)
        this.titleControl.Move(increaseX, 0, increase, this.height)
        this.closeControl.Visible := !this.compactReward
        if !this.compactReward
            this.closeControl.Move(closeX, Max(0, (this.height - closeSize) // 2), closeSize, Min(closeSize, this.height))
    }

    LayoutEditorFeedback(limit, heightLimit) {
        this.height := Min(heightLimit, this.Px(NotificationToast.compactHeight))
        pad := Round(this.height / 3)
        gap := this.Px(5)
        before := this.SingleLineWidth(this.titleControl)
        after := this.SingleLineWidth(this.messageControl)
        this.width := Min(limit, 2 * pad + before + gap + after)
        budget := this.width - 2 * pad - gap
        left := Min(before, Max(budget // 2, budget - after))
        right := Min(after, budget - left)
        this.titleControl.Move(pad, 0, left, this.height)
        this.messageControl.Move(pad + left + gap, 0, right, this.height)
    }

    ShowAt(bounds, now, motion, pending) {
        badge := this.item.count > 1 ? "×" this.item.count : ""
        if (pending > 0)
            badge .= (badge != "" ? " " : "") "+" pending
        this.queueBadgeControl.Text := badge
        this.queueBadgeControl.Visible := badge != "" && !this.reward
        if !this.shownAt {
            this.shownAt := now
            this.deadline := now + this.item.duration
            this.motion := motion
            if this.motion {
                try {
                    WinSetTransparent(56, this.window.Hwnd)
                    this.hasLayer := true
                } catch {
                    this.motion := false
                }
            }
            if this.statusBarCard && !this.hasLayer
                try WinSetTransparent(255, this.window.Hwnd)
        }
        previous := this.bounds
        if IsObject(previous) && previous.x = bounds.x && previous.y = bounds.y
            && previous.w = bounds.w && previous.h = bounds.h
            return
        if !IsObject(previous) || previous.w != bounds.w || previous.h != bounds.h
            this.ApplyWindowShape(this.window.Hwnd, bounds.w, bounds.h)
        this.bounds := bounds
        this.window.Show("NoActivate x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
    }

    Tick(now, mouseWindow, mouseControl) {
        hovering := !this.statusBarCard && mouseWindow = this.window.Hwnd
        closeHover := hovering && mouseControl = this.closeControl.Hwnd
        if (this.closeHovered != closeHover) {
            this.closeHovered := closeHover
            hoverColor := this.reward ? "2C5740" : UiNative.LineStrong
            this.closeControl.Opt("Background" (closeHover ? hoverColor : this.surface))
            this.closeControl.Redraw()
        }
        if hovering {
            if !this.pausedAt
                this.pausedAt := now
        } else if this.pausedAt {
            this.deadline += now - this.pausedAt
            this.pausedAt := 0
        }
        if (this.item.kind != "progress" && !this.closingAt && !hovering && now >= this.deadline)
            this.closingAt := now
        if this.closingAt {
            elapsed := now - this.closingAt
            if (!this.motion || elapsed >= NotificationToast.fadeMs)
                return true
            try WinSetTransparent(Max(1, Round(255 * (1 - elapsed / NotificationToast.fadeMs))), this.window.Hwnd)
        } else if this.hasLayer {
            elapsed := now - this.shownAt
            if (elapsed >= NotificationToast.fadeMs) {
                try WinSetTransparent(this.statusBarCard ? 255 : "Off", this.window.Hwnd)
                this.hasLayer := false
            } else {
                try WinSetTransparent(Round(56 + 199 * elapsed / NotificationToast.fadeMs), this.window.Hwnd)
            }
        }
        return false
    }

    Destroy() {
        try this.window.Destroy()
    }

    UpdateScale(scale) {
        if (this.scale = scale)
            return
        this.scale := scale
        ratio := scale * 96 / A_ScreenDPI
        if this.editorFeedback {
            this.titleControl.SetFont("s" Round(9.5 * ratio, 2) " c" (this.item.kind = "hotstring" ? "B5C7EB" : "DBC0A4"), "Segoe UI")
            this.messageControl.SetFont("s" Round(10 * ratio, 2) " w600 c" (this.item.kind = "hotstring" ? "ECF3FF" : "FFE4B9"), "Segoe UI")
            return
        }
        if this.reward {
            this.titleControl.SetFont("s" Round((this.compactReward ? 9.5 : 11) * ratio, 2) " w600 cB3E8C7", "Segoe UI")
            this.messageControl.SetFont("s" Round((this.compactReward ? 10.5 : 13) * ratio, 2) " w700 cE3FFF0", "Segoe UI")
            this.rewardCaption.SetFont("s" Round((this.compactReward ? 8.5 : 9.5) * ratio, 2) " cB0D1BD", "Segoe UI")
            if this.emojiPath != "" {
                size := this.Px(this.compactReward ? 14 : 20)
                this.iconControl.Value := "*w" size " *h" size " " this.emojiPath
            } else {
                this.iconControl.SetFont("s" Round((this.compactReward ? 9.5 : 13) * ratio, 2), "Segoe UI Emoji")
            }
            this.closeControl.SetFont("s" Round(9.5 * ratio, 2) " cB3E8C7", "Segoe MDL2 Assets")
            return
        }
        this.titleControl.SetFont("s" Round(11 * ratio, 2) " w600 c" UiNative.Text, "Segoe UI")
        this.messageControl.SetFont("s" Round(10 * ratio, 2) " c" UiNative.Muted, "Segoe UI")
        this.iconControl.SetFont("s" Round(11 * ratio, 2), "Segoe MDL2 Assets")
        this.closeControl.SetFont("s" Round(10 * ratio, 2) " c" UiNative.Text, "Segoe MDL2 Assets")
        this.queueBadgeControl.SetFont("s" Round(9 * ratio, 2) " c" UiNative.Muted, "Segoe UI")
        if this.HasOwnProp("actionControl")
            this.actionControl.SetFont("s" Round(10 * ratio, 2), "Segoe UI")
        this.titleLineHeight := this.EditLineHeight(this.titleControl)
        this.messageLineHeight := this.EditLineHeight(this.messageControl)
    }

    Px(value) {
        return Round(value * this.scale)
    }

    SingleLineWidth(control) {
        width := UiNative.SingleLineWidth(control)
        return width ? width + this.Px(2) : StrLen(control.Text) * this.Px(8)
    }

    MeasureEditText(control, text, width, heightLimit, lineHeight) {
        hwnd := control.Hwnd
        DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 1, "Int", false) ; SB_VERT
        control.Move(, , width, heightLimit)
        control.Value := StrReplace(RegExReplace(text, "\r\n?|\n", "`n"), "`n", "`r`n")
        this.SendControlMessage(hwnd, 0xD3, 3) ; EM_SETMARGINS, both sides to zero
        lines := this.SendControlMessage(hwnd, 0xBA) ; EM_GETLINECOUNT includes soft wraps
        wantedHeight := Max(1, lines) * lineHeight + this.Px(4)
        if (wantedHeight > heightLimit)
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 1, "Int", true)
        this.SendControlMessage(hwnd, 0xB1) ; EM_SETSEL at start
        this.SendControlMessage(hwnd, 0xB7) ; EM_SCROLLCARET
        return Min(wantedHeight, heightLimit)
    }

    EditLineHeight(control) {
        hwnd := control.Hwnd
        hdc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
        if !hdc
            return this.Px(20)

        font := this.SendControlMessage(hwnd, 0x31) ; WM_GETFONT
        oldFont := font ? DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", font, "Ptr") : 0
        try {
            metrics := Buffer(60, 0) ; TEXTMETRICW
            if DllCall("gdi32\GetTextMetricsW", "Ptr", hdc, "Ptr", metrics)
                return NumGet(metrics, 0, "Int")
        } finally {
            if oldFont
                DllCall("gdi32\SelectObject", "Ptr", hdc, "Ptr", oldFont)
            DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", hdc)
        }
        return this.Px(20)
    }

    SendControlMessage(hwnd, message, wParam := 0) {
        return DllCall("SendMessageW", "Ptr", hwnd, "UInt", message, "UPtr", wParam, "Ptr", 0, "Ptr")
    }

    ApplyWindowShape(hwnd, width, height) {
        cornerDiameter := this.Px(20)
        region := DllCall("gdi32\CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", width, "Int", height,
            "Int", cornerDiameter, "Int", cornerDiameter, "Ptr")
        if region && !DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", region, "Int", false)
            DllCall("gdi32\DeleteObject", "Ptr", region)
    }
}
