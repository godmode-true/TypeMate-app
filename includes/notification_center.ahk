#Include %A_LineFile%\..\notification_surface.ahk
#Include %A_LineFile%\..\speaker_block_sound.ahk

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
        if !enabled {
            TaskNotificationSound.Clear()
            SpeakerBlockSound.Release()
        }
        return this.taskSoundsValue
    }

    static SetDurationSeconds(value) {
        if !this.initialized
            this.Init()

        seconds := this.NormalizeDuration(value, this.displayDurationSeconds)
        IniWrite(seconds, this.SettingsPath(), this.section, "durationSeconds")
        this.displayDurationSeconds := seconds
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

    static NormalizeDuration(value, fallback) {
        return IsNumber(value) ? Max(1, Min(30, Round(value))) : fallback
    }

    static ReadDurationSeconds(key, defaultValue) {
        raw := IniRead(this.SettingsPath(), this.section, key, defaultValue)
        seconds := this.NormalizeDuration(raw, defaultValue)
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
    static lastManualFixAt := 0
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
        if this.Play(path)
            this.nextPlayAt := A_TickCount + 3000
    }

    static TryPlayManualFix(stamp, now) {
        ; A late acknowledgement would seem to confirm a different edit. Never queue it.
        if (stamp > now || now - stamp > 350 || now - this.lastManualFixAt < 300
            || !NotificationSettings.TaskSoundsEnabled())
            return false
        if !this.Play(AppPaths.TaskSoundPath("manual-fix"))
            return false
        this.lastManualFixAt := now
        return true
    }

    static TryPlaySpeakerBlock(stamp, now) {
        if (stamp > now || now - stamp > 100 || !NotificationSettings.TaskSoundsEnabled())
            return false
        ; A blocked key is direct feedback. Retrigger even during key repeat.
        return this.Play(AppPaths.TaskSoundPath("speaker-blocked"), true)
    }

    static Play(path, restart := false) {
        if restart
            return SpeakerBlockSound.Play(path)
        ; SND_FILENAME | SND_NODEFAULT | SND_ASYNC | SND_NOSTOP.
        return DllCall("winmm\PlaySoundW", "Str", path, "Ptr", 0, "UInt", 0x00020013, "Int")
    }
}

class NotificationCenter {
    static queue := []
    static visible := []
    static maxVisible := 3
    static maxQueued := 18
    static tickTimer := ""
    static tickPeriod := 0
    static monitor := 0
    static area := ""
    static dpi := 0
    static nextAreaCheck := 0
    static corner := ""
    static motion := false
    static editorFeedback := ""
    static progressItem := ""

    static FormatTenge(tiyn) {
        whole := RegExReplace(String(tiyn // 100), "\B(?=(?:\d{3})+$)", Chr(0x202F))
        fraction := RTrim(Format("{:02}", Mod(tiyn, 100)), "0")
        return whole (fraction != "" ? "," fraction : "") " ₸"
    }

    static ReadingTime(kind, length, hasAction := false) {
        base := NotificationSettings.DurationMs()
        if (kind = "success" && !hasAction && length <= 60)
            return Max(1000, Round(base * .7))
        extra := hasAction ? 4000 : kind = "error" ? 2500 : kind = "warning" ? 1000 : 0
        return Min(30000, base + extra + Min(8000, Max(0, length - 70) * 35))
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
                duration: durationMs,
                createdAt: now,
                count: 1,
                editorAnchor: "",
                action: action,
                progress: progress
            }
            if (item.duration <= 0)
                item.duration := this.ReadingTime(item.kind, StrLen(item.title) + StrLen(item.message), IsObject(action))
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
                    if (current.title == item.title && current.message == item.message) {
                        if (current.progress != item.progress) {
                            current.progress := item.progress
                            for card in this.visible {
                                if (card.item = current)
                                    card.progressControl.Value := current.progress
                            }
                        }
                        return true
                    }
                    current.title := item.title
                    current.message := item.message
                    current.progress := item.progress
                } else {
                    this.progressItem := item
                    this.queue.InsertAt(1, item)
                    this.TrimQueue()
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
                this.LayoutStack()
                return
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
        fast := IsObject(this.editorFeedback) && this.editorFeedback.Animating()
        for card in this.visible {
            if card.Animating() {
                fast := true
                break
            }
        }
        period := fast ? 16 : 50
        if !IsObject(this.tickTimer)
            this.tickTimer := ObjBindMethod(this, "Tick")
        if (period != this.tickPeriod) {
            this.tickPeriod := period
            SetTimer(this.tickTimer, period)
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
            if IsObject(card) && kind != "speaker-block" && (card.speakerBlock || kind = "count-copy")
                && card.item.previewPath != "" && FileExist(card.item.previewPath)
                return false
            if previewSignal != "" {
                if IsObject(card) && card.item.kind = "correction" && kind != "speaker-block"
                    return false
                ; Claim a preview only when it can be displayed. The extension removes it when the input changes.
                previewPath := previewSignal ".preview"
                try FileMove(previewSignal, previewPath)
                catch
                    return false
            }
            duration := previewPath != "" ? 30000 : Min(3750, 1750 + Max(0, StrLen(original) + StrLen(replacement) - 32) * 35)
            if previewPath = "" && IsObject(card) && !card.closingAt && card.item.kind = kind && card.item.editorAnchor.hwnd = hwnd {
                card.item.editorAnchor := anchor
                card.titleControl.Text := card.item.title := original
                card.messageControl.Text := card.item.message := replacement
                card.item.duration := duration
                card.deadline := now + duration
            } else {
                this.DismissEditorFeedback()
                card := this.editorFeedback := NotificationToast({
                    title: original, message: replacement, kind: kind, count: 1,
                    duration: duration, editorAnchor: anchor, previewPath: previewPath
                })
            }
            this.LayoutEditorCard(card)
            card.ShowAt(this.EditorCardBounds(card, anchor), now, !card.speakerBlock && this.ClientAnimationEnabled())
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
        if (item.kind = "reward" || IsObject(item.action))
            return false
        for card in this.visible {
            if !card.closingAt && this.SameMessage(card.item, item, now) {
                card.item.count += 1
                card.item.createdAt := now
                card.item.duration := Max(card.item.duration, item.duration)
                card.deadline := now + card.item.duration
                if card.pausedAt
                    card.pausedAt := now
                return true
            }
        }
        for pending in this.queue {
            if this.SameMessage(pending, item, now) {
                pending.count += 1
                pending.createdAt := now
                pending.duration := Max(pending.duration, item.duration)
                return true
            }
        }
        return false
    }

    static SameMessage(first, second, now) {
        return !IsObject(first.action) && first.kind = second.kind
            && first.title == second.title
            && first.message == second.message
            && now - first.createdAt <= 3000
    }

    static Enqueue(item) {
        if (item.kind = "error") {
            index := 1
            while (index <= this.queue.Length && (this.queue[index].kind = "error" || this.queue[index].kind = "progress"))
                index += 1
            this.queue.InsertAt(index, item)
        } else {
            this.queue.Push(item)
        }
        this.TrimQueue()
    }

    static TrimQueue() {
        while (this.queue.Length > this.maxQueued) {
            ; Keep the live progress item and prefer recent results to stale confirmations.
            oldest := 0
            for index, item in this.queue {
                if (item.kind = "progress")
                    continue
                if !oldest
                    oldest := index
                if (item.kind != "error" && !IsObject(item.action)) {
                    oldest := index
                    break
                }
            }
            if !oldest
                break
            this.queue.RemoveAt(oldest)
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
        limit := Min(Round(anchor.width * .45), Round(480 * anchor.scale))
        if card.item.kind = "speaker-block"
            limit := Min(limit, Max(Round(anchor.width * .29), Round(300 * anchor.scale)))
        card.Layout(limit, anchor.height, anchor.scale)
    }

    static WorkAreaChanged(now) {
        if (now < this.nextAreaCheck)
            return false
        this.nextAreaCheck := now + 1000
        if (this.monitor > MonitorGetCount() || this.dpi != this.MonitorDpi(this.monitor))
            return true
        area := this.SafeArea(this.monitor)
        return area.left != this.area.left || area.top != this.area.top
            || area.right != this.area.right || area.bottom != this.area.bottom
    }

    static LayoutStack() {
        if (this.monitor > MonitorGetCount())
            this.monitor := WindowBounds.PrimaryMonitor()
        this.corner := NotificationSettings.Corner()
        area := this.area := this.SafeArea(this.monitor)
        dpi := this.dpi := this.MonitorDpi(this.monitor)
        this.nextAreaCheck := this.Now() + 1000
        scale := (dpi > 0 ? dpi : A_ScreenDPI) / 96
        margin := Round(16 * scale)
        gap := Round(9 * scale)
        availableWidth := Max(1, area.right - area.left - 2 * margin)
        width := Min(Round(392 * scale), availableWidth)
        rewardWidth := Min(Round(480 * scale), availableWidth)
        remaining := Max(1, area.bottom - area.top - 2 * margin)
        heightLimit := Min(Round(224 * scale), remaining)
        minHeight := Round(56 * scale)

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
            card.Layout(reward ? rewardWidth : width, heightLimit, scale, card.pending)
            if (card.height > remaining)
                break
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
                    card.Layout(reward ? rewardWidth : width, heightLimit, scale)
            } catch as err {
                card.Destroy()
                throw err
            }
            if (!anchored && card.height > remaining) {
                card.Destroy()
                break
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
        ; Only a card that can display the counter should give up any title space.
        pending := this.queue.Length
        for card in stack {
            if card.reward
                continue
            if (card.pending != pending)
                card.Layout(width, Min(heightLimit, card.height + Max(0, remaining + gap)), scale, pending)
            pending := 0
        }
        bounds := this.StackBounds(stack, area, this.corner, margin, gap)
        now := this.Now()
        stackIndex := 0
        for card in this.visible {
            anchor := card.item.editorAnchor
            if IsObject(anchor)
                card.ShowAt(this.EditorCardBounds(card, anchor), now, this.motion)
            else {
                stackIndex += 1
                card.ShowAt(bounds[stackIndex], now, this.motion)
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
                    feedback.ShowAt(this.EditorCardBounds(feedback, current), now, this.ClientAnimationEnabled())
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
                this.monitor := 0
                if !IsObject(this.editorFeedback) {
                    this.Shutdown()
                    return
                }
            } else if (changed || this.corner != NotificationSettings.Corner() || this.WorkAreaChanged(now)) {
                this.LayoutStack()
            }
            this.StartTickTimer()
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
        this.tickPeriod := 0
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
    static fadeInMs := 140
    static fadeOutMs := 120
    static compactHeight := 20

    __New(item) {
        this.item := item
        this.shownAt := 0
        this.deadline := 0
        this.pausedAt := 0
        this.pending := 0
        this.measurements := Map()
        this.closingAt := 0
        this.closeHovered := false
        this.hasLayer := false
        this.motion := false
        this.scale := 0
        this.bounds := ""
        this.speakerBlock := item.kind = "speaker-block"
        this.countCopy := item.kind = "count-copy"
        this.editorFeedback := this.speakerBlock || this.countCopy || item.kind = "hotstring" || item.kind = "correction"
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
            : this.speakerBlock ? "52242E" : this.countCopy ? "173B32" : this.editorFeedback ? "3B2E24" : "191D23"
        gui.BackColor := this.surface
        gui.MarginX := 0
        gui.MarginY := 0
        bounds := "x0 y0 w1 h1"
        ; WS_CLIPSIBLINGS makes child controls paint within their rounded regions.
        clipped := bounds " +0x04000000"
        ; Fluent Emoji's color rendering of U+1F911, bundled with its MIT license.
        this.emojiPath := this.reward ? AppPaths.TranscriptRewardEmojiPath() : ""
        if this.emojiPath != "" && FileExist(this.emojiPath) {
            this.iconControl := gui.AddPicture(bounds " BackgroundTrans")
        } else {
            this.emojiPath := ""
            iconColor := this.StatusColor()
            this.iconControl := gui.AddText(clipped " Center +0x200 Background" this.surface
                " c" iconColor, this.StatusGlyph())
        }
        this.closeControl := gui.AddText(clipped " Center +0x200 Background" this.surface, Chr(0xE711))
        this.closeControl.OnEvent("Click", ObjBindMethod(NotificationCenter, "CloseCard", this))
        this.queueBadgeControl := gui.AddText(bounds " Right +0x200 Background" this.surface)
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
            gui.Title := "TypeMate — " (this.speakerBlock ? "Повтор участника" : this.countCopy ? "Количество СБП скопировано"
                : this.item.kind = "hotstring" ? "Подсказка сокращения" : "Текст исправлен")
        } else {
            options := bounds " Multi ReadOnly -VScroll -Border -E0x200 -TabStop Background" this.surface
            this.titleControl := gui.AddEdit(options)
            this.messageControl := gui.AddEdit(options)
            for control in [this.titleControl, this.messageControl]
                DllCall("uxtheme\SetWindowTheme", "Ptr", control.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
        }
        if (this.item.kind = "progress") {
            this.closeControl.Visible := false
            this.progressControl := gui.AddProgress(clipped " Range0-100 -Theme -E0x200 +0x1 c" this.StatusColor()
                " Background" UiNative.LineStrong)
        }
        if this.item.HasOwnProp("action") && IsObject(this.item.action) {
            this.actionControl := gui.AddButton(clipped, this.item.action.label)
            this.customAction := NotificationSurface.StyleAction(this.actionControl)
            if !this.customAction
                DllCall("uxtheme\SetWindowTheme", "Ptr", this.actionControl.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
            this.actionControl.OnEvent("Click", ObjBindMethod(this, "InvokeAction"))
        }
        gui.OnEvent("Close", ObjBindMethod(NotificationCenter, "CloseCard", this))
        gui.Show("NA Hide x-32000 y-32000 w1 h1")
    }

    StatusColor() {
        switch this.item.kind {
            case "success": return "7CDBAF"
            case "progress": return "ADBDFE"
            case "warning": return "FFD166"
            case "error": return "FF998F"
            default: return "98C8FF"
        }
    }

    StatusGlyph() {
        switch this.item.kind {
            case "reward": return "🤑"
            case "success": return Chr(0xE73E)
            case "progress": return Chr(0xE896)
            case "warning": return Chr(0xE7BA)
            case "error": return Chr(0xE7BA)
            default: return this.item.HasOwnProp("action") && IsObject(this.item.action)
                ? Chr(0xE896) : Chr(0xE946)
        }
    }

    Layout(width, heightLimit, scale, pending := 0) {
        this.UpdateScale(scale)
        if this.reward {
            this.LayoutReward(width, heightLimit)
            return
        }
        if this.editorFeedback {
            this.LayoutEditorFeedback(width, heightLimit)
            return
        }
        this.pending := pending
        this.width := width
        hasMessage := this.item.message != ""
        progress := this.HasOwnProp("progressControl")
        action := this.HasOwnProp("actionControl")
        rowHeight := progress ? this.Px(4) : action ? this.Px(34) : 0
        rowGap := rowHeight ? this.Px(12) : 0
        icon := this.Px(28)
        gap := this.Px(8)
        titleOffset := Max(0, (icon - this.titleLineHeight) // 2)
        messageGap := this.Px(4)
        minBody := hasMessage ? this.messageLineHeight + messageGap : 0
        minContent := Max(icon, titleOffset + this.titleLineHeight + minBody)
        pad := Max(0, Min(this.Px(14), (heightLimit - rowHeight - rowGap - minContent) // 2))
        contentLimit := heightLimit - pad - rowHeight - rowGap
        textX := pad + icon + gap
        textWidth := Max(1, width - textX - pad)
        closeX := width - pad - icon
        headerEnd := progress ? width - pad : closeX - gap
        badge := this.item.HasOwnProp("count") && this.item.count > 1 ? "×" this.item.count : ""
        if pending
            badge .= (badge != "" ? "  " : "") "+" pending
        this.queueBadgeControl.Text := badge
        this.queueBadgeControl.Visible := badge != ""
        if (badge != "") {
            badgeWidth := this.SingleLineWidth(this.queueBadgeControl)
            this.queueBadgeControl.Move(headerEnd - badgeWidth, pad, badgeWidth, icon)
            headerEnd -= badgeWidth + gap
        }
        titleY := pad + titleOffset
        titleLimit := Max(1, Min(this.titleLineHeight * 2, contentLimit - titleY - minBody))
        titleWidth := Max(1, headerEnd - textX)
        titleHeight := this.MeasureEditText(this.titleControl, this.item.title, titleWidth,
            titleLimit, this.titleLineHeight)
        this.titleControl.Move(textX, titleY, , titleHeight)
        this.iconControl.Move(pad, pad, icon, icon)
        if !progress {
            this.closeControl.Move(closeX, pad, icon, icon)
            this.ApplyWindowShape(this.closeControl.Hwnd, icon, icon, 28)
        }
        bottom := Max(pad + icon, titleY + titleHeight)
        if hasMessage {
            messageY := Max(bottom, titleY + titleHeight + messageGap)
            messageLimit := Max(1, contentLimit - messageY)
            messageHeight := this.MeasureEditText(this.messageControl, this.item.message, textWidth,
                messageLimit, this.messageLineHeight)
            this.messageControl.Move(textX, messageY, , messageHeight)
            bottom := messageY + messageHeight
        }
        this.messageControl.Visible := hasMessage
        if progress {
            ; Clip the square system frame, preserving the native progress and button controls.
            this.progressControl.Move(textX - 2, bottom + rowGap - 2, textWidth + 4, rowHeight + 4)
            this.ApplyWindowShape(this.progressControl.Hwnd, textWidth, rowHeight, 5, 2)
            this.progressControl.Value := this.item.progress
        } else if action {
            actionWidth := Min(textWidth, Max(this.Px(96), this.SingleLineWidth(this.actionControl) + this.Px(32)))
            if this.customAction {
                this.actionControl.Move(textX, bottom + rowGap, actionWidth, rowHeight)
                this.ApplyWindowShape(this.actionControl.Hwnd, actionWidth, rowHeight, 18)
            } else {
                this.actionControl.Move(textX - 2, bottom + rowGap - 2, actionWidth + 4, rowHeight + 4)
                this.ApplyWindowShape(this.actionControl.Hwnd, actionWidth, rowHeight, 12, 2)
            }
        }
        this.height := Min(heightLimit, bottom + rowGap + rowHeight + pad)
    }

    InvokeAction(*) {
        if this.closingAt
            return
        NotificationCenter.CloseCard(this)
        this.actionControl.Enabled := false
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
        if !this.compactReward {
            this.closeControl.Move(closeX, Max(0, (this.height - closeSize) // 2), closeSize, Min(closeSize, this.height))
            this.ApplyWindowShape(this.closeControl.Hwnd, closeSize, Min(closeSize, this.height), 12)
        }
    }

    LayoutEditorFeedback(limit, heightLimit) {
        this.height := Min(heightLimit, this.Px(NotificationToast.compactHeight))
        pad := Round(this.height / 3)
        gap := this.Px(5)
        if this.speakerBlock {
            this.titleControl.Text := this.item.title
            this.messageControl.Text := this.item.message
            remaining := limit - 2 * pad - gap - this.SingleLineWidth(this.titleControl)
            if this.SingleLineWidth(this.messageControl) > remaining {
                this.messageControl.Text := "Ctrl+Backspace"
                if this.SingleLineWidth(this.messageControl) > remaining {
                    this.titleControl.Text := "Повтор имени"
                    this.messageControl.Text := "Ctrl+Backspace — убрать"
                }
            }
        }
        before := this.SingleLineWidth(this.titleControl)
        after := this.SingleLineWidth(this.messageControl)
        this.width := Min(limit, 2 * pad + before + gap + after)
        budget := this.width - 2 * pad - gap
        left := Min(before, Max(budget // 2, budget - after))
        right := Min(after, budget - left)
        this.titleControl.Move(pad, 0, left, this.height)
        this.messageControl.Move(pad + left + gap, 0, right, this.height)
    }

    ShowAt(bounds, now, motion) {
        if !this.shownAt {
            this.shownAt := now
            this.motion := motion
            if this.motion {
                try {
                    WinSetTransparent(1, this.window.Hwnd)
                    this.hasLayer := true
                } catch {
                    this.motion := false
                }
            }
            this.deadline := now + this.item.duration + (this.motion ? NotificationToast.fadeInMs : 0)
            if this.statusBarCard && !this.hasLayer
                try WinSetTransparent(255, this.window.Hwnd)
        }
        previous := this.bounds
        if IsObject(previous) && previous.x = bounds.x && previous.y = bounds.y
            && previous.w = bounds.w && previous.h = bounds.h
            return
        if !IsObject(previous) || previous.w != bounds.w || previous.h != bounds.h
            this.ApplyWindowShape(this.window.Hwnd, bounds.w, bounds.h, this.reward || this.editorFeedback ? 24 : 30)
        this.bounds := bounds
        this.window.Show("NoActivate x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
    }

    Animating() {
        return this.motion && (this.hasLayer || this.closingAt)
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
        if this.HasOwnProp("actionControl") && this.customAction {
            actionHover := hovering && mouseControl = this.actionControl.Hwnd
            if (actionHover != this.actionControl.toastHover) {
                this.actionControl.toastHover := actionHover
                this.actionControl.Redraw()
            }
        }
        if hovering {
            if !this.pausedAt
                this.pausedAt := now
        } else if this.pausedAt {
            this.deadline += now - this.pausedAt
            this.pausedAt := 0
        }
        ; A live lock renews its preview lease. An exited host cannot leave it behind.
        if this.speakerBlock && now >= this.deadline {
            try {
                if DateDiff(A_Now, FileGetTime(this.item.previewPath), "Seconds") < 25
                    this.deadline := now + 15000
            }
        }
        if (this.item.kind != "progress" && !this.closingAt && !hovering && now >= this.deadline)
            this.closingAt := now
        if this.closingAt {
            elapsed := now - this.closingAt
            if (!this.motion || elapsed >= NotificationToast.fadeOutMs)
                return true
            opacity := (1 - elapsed / NotificationToast.fadeOutMs) ** 2
            if this.hasLayer
                opacity *= this.EntranceOpacity(this.closingAt - this.shownAt)
            try WinSetTransparent(Max(1, Round(255 * opacity)), this.window.Hwnd)
        } else if this.hasLayer {
            elapsed := now - this.shownAt
            if (elapsed >= NotificationToast.fadeInMs) {
                try WinSetTransparent(this.statusBarCard ? 255 : "Off", this.window.Hwnd)
                this.hasLayer := false
            } else {
                opacity := this.EntranceOpacity(elapsed)
                try WinSetTransparent(Max(1, Round(255 * opacity)), this.window.Hwnd)
            }
        }
        return false
    }

    EntranceOpacity(elapsed) {
        return 1 - (1 - Min(1, elapsed / NotificationToast.fadeInMs)) ** 3
    }

    Destroy() {
        try this.window.Destroy()
    }

    UpdateScale(scale) {
        if (this.scale = scale)
            return
        this.scale := scale
        ratio := scale * 96 / A_ScreenDPI
        if this.speakerBlock {
            this.titleControl.SetFont("s" Round(9.5 * ratio, 2) " w600 cFFF0F2", "Segoe UI")
            this.messageControl.SetFont("s" Round(9.5 * ratio, 2) " cFFC7D2", "Segoe UI")
            return
        }
        if this.editorFeedback {
            labelColor := this.countCopy ? "A4E7CE" : this.item.kind = "hotstring" ? "B5C7EB" : "DBC0A4"
            valueColor := this.countCopy ? "EDFFF7" : this.item.kind = "hotstring" ? "ECF3FF" : "FFE4B9"
            this.titleControl.SetFont("s" Round(9.5 * ratio, 2) " c" labelColor, "Segoe UI")
            this.messageControl.SetFont("s" Round(10 * ratio, 2) " w600 c" valueColor, "Segoe UI")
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
        this.titleControl.SetFont("s" Round(12 * ratio, 2) " w600 cFBFCFF", "Segoe UI")
        this.messageControl.SetFont("s" Round(11 * ratio, 2) " cE1E6EE", "Segoe UI")
        this.iconControl.SetFont("s" Round(14 * ratio, 2), "Segoe MDL2 Assets")
        muted := "C2CBD6"
        this.closeControl.SetFont("s" Round(9.5 * ratio, 2) " c" muted, "Segoe MDL2 Assets")
        this.queueBadgeControl.SetFont("s" Round(9 * ratio, 2) " c" muted, "Segoe UI")
        if this.HasOwnProp("actionControl")
            this.actionControl.SetFont("s" Round(10.5 * ratio, 2) " w600", "Segoe UI")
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
        previous := this.measurements.Get(hwnd, "")
        sameText := IsObject(previous) && previous.text == text
        if sameText && previous.width = width && previous.limit = heightLimit && previous.lineHeight = lineHeight
            return previous.height
        DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 1, "Int", false) ; SB_VERT
        control.Move(, , width, heightLimit)
        if !sameText
            control.Value := StrReplace(RegExReplace(text, "\r\n?|\n", "`n"), "`n", "`r`n")
        this.SendControlMessage(hwnd, 0xD3, 3) ; EM_SETMARGINS, both sides to zero
        lines := this.SendControlMessage(hwnd, 0xBA) ; EM_GETLINECOUNT includes soft wraps
        height := Max(1, lines) * lineHeight
        if (height > heightLimit) {
            height := Max(1, heightLimit // lineHeight) * lineHeight
            DllCall("ShowScrollBar", "Ptr", hwnd, "Int", 1, "Int", true)
        } else if lines > 1 && !RegExMatch(text, "[\r\n]")
            this.BalanceLines(control, text, width, lines)
        if !sameText {
            this.SendControlMessage(hwnd, 0xB1) ; EM_SETSEL at start
            this.SendControlMessage(hwnd, 0xB7) ; EM_SCROLLCARET
        }
        this.measurements[hwnd] := { text: text, width: width, limit: heightLimit, lineHeight: lineHeight, height: height }
        return height
    }

    BalanceLines(control, text, width, lines) {
        ; Narrow the edit, never rewrite the selectable text or add another line.
        hwnd := control.Hwnd
        last := this.SendControlMessage(hwnd, 0xBB, lines - 1) ; EM_LINEINDEX
        if (last <= 0 || (StrLen(text) - last) * lines >= StrLen(text) * 0.65)
            return
        for fraction in [0.65, 0.4, 0.2] {
            control.Move(, , Round(width * (1 - fraction / lines)))
            if (this.SendControlMessage(hwnd, 0xBA) != lines)
                continue
            loop lines - 1 {
                split := this.SendControlMessage(hwnd, 0xBB, A_Index)
                if split <= 0 || SubStr(text, split, 1) != " "
                    || RegExMatch(SubStr(text, 1, split), "i)(^| )(в|с|к|у|о|и|а|на|из|за|по|при|от|для|не) $")
                    break
                if (A_Index = lines - 1 && split < last)
                    return
            }
        }
        control.Move(, , width)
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

    ApplyWindowShape(hwnd, width, height, diameter := 24, inset := 0) {
        cornerDiameter := Min(height, this.Px(diameter))
        region := DllCall("gdi32\CreateRoundRectRgn", "Int", inset, "Int", inset,
            "Int", width + inset + 1, "Int", height + inset + 1,
            "Int", cornerDiameter, "Int", cornerDiameter, "Ptr")
        if region && !DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", region, "Int", false)
            DllCall("gdi32\DeleteObject", "Ptr", region)
    }
}
