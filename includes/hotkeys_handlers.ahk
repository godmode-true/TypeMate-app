QuickFix() {
    if RegExMatch(A_ThisHotkey, "i)RShift Up$") && (A_PriorKey != "RShift"
        || GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P") || GetKeyState("LShift", "P")
        || GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
        return
    ; The extension's editor-focus context controls whether the tap reaches the text.
    Send("{F20}")
}

AcceptSkippedWordInlineCompletion() {
    try VscodeIpc.RequestEditorCommand("typemate.acceptSkippedWordInlineCompletion")
}

ActivateWindow(winTitle) {
    hwnd := WinExist(winTitle)
    if !hwnd
        return false

    if (WinGetMinMax("ahk_id " hwnd) = -1)
        WinRestore("ahk_id " hwnd)

    WinActivate("ahk_id " hwnd)
    return true
}

class ExplorerTranscription {
    static ActiveWindow() {
        hwnd := WinActive("ahk_exe explorer.exe")
        if !hwnd
            return 0
        try {
            target := "ahk_id " hwnd
            className := WinGetClass(target)
            if (className != "CabinetWClass" && className != "Progman" && className != "WorkerW")
                return 0
            focus := ControlGetFocus(target)
            if (focus && WinGetClass("ahk_id " focus) = "Edit")
                return 0
            return hwnd
        }
        return 0
    }

    static SelectedItems(hwnd) {
        windows := ComObject("Shell.Application").Windows
        if (WinGetClass("ahk_id " hwnd) != "CabinetWClass") {
            ; ShellWindows.Item takes SWC_DESKTOP as VT_UI4, not a window index.
            return windows.Item(ComValue(0x13, 8)).Document.SelectedItems()
        }

        ; All Explorer tabs share the top-level HWND. Only the visible tab owns the selection.
        shellBrowserId := "{000214E2-0000-0000-C000-000000000046}"
        view := ""
        for browser in windows {
            if (browser.HWND != hwnd)
                continue
            shellBrowser := ComObjQuery(browser, shellBrowserId, shellBrowserId)
            ComCall(3, shellBrowser, "Ptr*", &tabHwnd := 0) ; IOleWindow.GetWindow
            if !DllCall("IsWindowVisible", "Ptr", tabHwnd, "Int")
                continue
            if IsObject(view)
                return ""
            view := browser.Document
        }
        return IsObject(view) ? view.SelectedItems() : ""
    }

    static MediaPath(items) {
        if !IsObject(items) || items.Count != 1
            return ""
        item := items.Item(0)
        if !item.IsFileSystem || item.IsFolder
            return ""
        path := item.Path
        return AppUtil.IsMediaFile(path) && FileExist(path) && !DirExist(path) ? path : ""
    }

    static Start(*) {
        hwnd := this.ActiveWindow()
        if !hwnd || TranscriptionSetupDialog.promptActive
            return
        try path := this.MediaPath(this.SelectedItems(hwnd))
        catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("ExplorerTranscription.Start", err))
            NotificationCenter.Show("Расшифровка", "Не удалось прочитать выделение в Проводнике.", "error", 3500)
            return
        }
        if (hwnd != this.ActiveWindow())
            return
        if (path = "") {
            NotificationCenter.Show("Расшифровка", "Выделите один аудио- или видеофайл.", "info", 3000)
            return
        }
        AppBootstrap.ScheduleTranscribeLaunch(path)
    }
}

class ActiveWindowAlwaysOnTop {
    static Toggle(*) {
        hwnd := this.TargetWindow()
        if !hwnd
            return false

        enabled := !this.IsAlwaysOnTop(hwnd)
        if !this.SetAlwaysOnTop(hwnd, enabled)
            return false

        this.Notify(hwnd, enabled)
        return true
    }

    static TargetWindow() {
        hwnd := this.RootWindow(WinExist("A"))
        if !this.IsToggleableWindow(hwnd)
            return 0
        return hwnd
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try root := DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr")
        catch
            return hwnd
        return root ? root : hwnd
    }

    static IsToggleableWindow(hwnd) {
        if !hwnd || !DllCall("IsWindow", "ptr", hwnd, "int")
            return false
        if !DllCall("IsWindowVisible", "ptr", hwnd, "int")
            return false

        try exeName := StrLower(WinGetProcessName("ahk_id " hwnd))
        catch
            exeName := ""
        try title := WinGetTitle("ahk_id " hwnd)
        catch
            title := ""
        return exeName != "explorer.exe" || title != ""
    }

    static IsAlwaysOnTop(hwnd) {
        try exStyle := WinGetExStyle("ahk_id " hwnd)
        catch
            return false
        return !!(exStyle & 0x00000008) ; WS_EX_TOPMOST
    }

    static SetAlwaysOnTop(hwnd, enabled) {
        target := "ahk_id " hwnd
        try WinSetAlwaysOnTop(enabled ? 1 : 0, target)
        catch
            return false

        flags := 0x1 | 0x2 | 0x10 | 0x40 ; NOSIZE | NOMOVE | NOACTIVATE | SHOWWINDOW
        zOrder := enabled ? -1 : -2 ; HWND_TOPMOST | HWND_NOTOPMOST
        try DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", zOrder, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", flags)
        return true
    }

    static Notify(hwnd, enabled) {
        try title := WinGetTitle("ahk_id " hwnd)
        catch
            title := "Активное окно"
        title := Trim(title) != "" ? Trim(title) : "Активное окно"
        message := enabled ? "Always on Top включен." : "Always on Top выключен."
        try NotificationCenter.Show("Окно поверх остальных", message " " title, enabled ? "success" : "info", 1800)
    }
}

class WindowsScreenshotCloser {
    static Init() {
        static initialized := false
        if initialized
            return

        initialized := true
        SetTimer(ObjBindMethod(this, "TrackActiveWindow"), 150)
        this.TrackActiveWindow()
    }

    static IsActive() {
        return this.FindWindow() != 0
    }

    static Close(triggerKey := "Esc") {
        hwnd := this.FindWindow()
        if !hwnd
            return false

        restoreHwnd := this.LastNormalWindow()
        if !this.IsRestorableWindow(restoreHwnd)
            restoreHwnd := 0

        this.CloseWindow(hwnd, true)
        for delay in [60, 180, 360]
            SetTimer(ObjBindMethod(this, "ReinforceClose", restoreHwnd), -delay)
        this.ScheduleFocusRestore(restoreHwnd)
        return true
    }

    static ReinforceClose(restoreHwnd := 0, *) {
        hwnd := this.FindWindow()
        if hwnd
            this.CloseWindow(hwnd, false)
        if restoreHwnd
            this.RestoreFocusWhenClosed(restoreHwnd)
    }

    static TrackActiveWindow(*) {
        if this.FindWindow()
            return

        hwnd := this.RootWindow(WinExist("A"))
        if this.IsRestorableWindow(hwnd) {
            this.LastNormalWindow(hwnd)
            this.LastNormalTick(A_TickCount)
        }
    }

    static LastNormalWindow(value := "__GET__") {
        static hwnd := 0
        if (value != "__GET__")
            hwnd := value
        return hwnd
    }

    static LastNormalTick(value := "__GET__") {
        static tick := 0
        if (value != "__GET__")
            tick := value
        return tick
    }

    static ScheduleFocusRestore(restoreHwnd) {
        if !restoreHwnd
            return

        for delay in [90, 240, 520, 850]
            SetTimer(ObjBindMethod(this, "RestoreFocusWhenClosed", restoreHwnd), -delay)
    }

    static RestoreFocusWhenClosed(restoreHwnd, *) {
        if !this.IsRestorableWindow(restoreHwnd)
            return
        if this.FindWindow()
            return

        active := this.RootWindow(WinExist("A"))
        if (active = restoreHwnd)
            return

        target := "ahk_id " restoreHwnd
        try {
            if (WinGetMinMax(target) = -1)
                WinRestore(target)
        }
        try WinActivate(target)
    }

    static IsRestorableWindow(hwnd) {
        hwnd := this.RootWindow(hwnd)
        return hwnd
            && this.IsVisibleWindow(hwnd)
            && !this.IsCaptureWindow(hwnd)
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try root := DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr")
        catch
            return hwnd
        return root ? root : hwnd
    }

    static FindWindow() {
        active := this.RootWindow(WinExist("A"))
        if this.IsCaptureWindow(active)
            return active

        for exeName in ["ScreenClippingHost.exe", "SnippingTool.exe", "SnipAndSketch.exe", "ApplicationFrameHost.exe"] {
            try windows := WinGetList("ahk_exe " exeName)
            catch {
                continue
            }
            for hwnd in windows {
                if this.IsCaptureWindow(hwnd)
                    return hwnd
            }
        }

        return 0
    }

    static IsCaptureWindow(hwnd) {
        if !this.IsVisibleWindow(hwnd)
            return false

        try exeName := StrLower(WinGetProcessName("ahk_id " hwnd))
        catch {
            return false
        }

        if (exeName = "screenclippinghost.exe")
            return true

        if (exeName = "snippingtool.exe" || exeName = "snipandsketch.exe")
            return this.IsFullscreenLike(hwnd) && this.IsBorderlessWindow(hwnd)

        if (exeName = "applicationframehost.exe")
            return this.IsFullscreenLike(hwnd)
                && this.IsBorderlessWindow(hwnd)
                && this.TitleLooksLikeSnipping(hwnd)

        return false
    }

    static TitleLooksLikeSnipping(hwnd) {
        try title := StrLower(WinGetTitle("ahk_id " hwnd))
        catch {
            return false
        }

        if (title = "")
            return false

        for token in ["snipping", "screen snip", "screen clipping", "snip & sketch", "фрагмент", "ножниц", "снимок экрана"] {
            if InStr(title, token)
                return true
        }
        return false
    }

    static CloseWindow(hwnd, allowForceClose) {
        target := "ahk_id " hwnd

        try PostMessage(0x0100, 0x1B, 0x00010001, , target) ; WM_KEYDOWN Esc
        try PostMessage(0x0101, 0x1B, 0xC0010001, , target) ; WM_KEYUP Esc
        Sleep(20)

        if !this.IsVisibleWindow(hwnd)
            return

        try WinClose(target)
        Sleep(50)

        if allowForceClose && this.IsVisibleWindow(hwnd) && this.IsDedicatedCaptureHost(hwnd) {
            try ProcessClose(WinGetPID(target))
        }
    }

    static IsDedicatedCaptureHost(hwnd) {
        try return StrLower(WinGetProcessName("ahk_id " hwnd)) = "screenclippinghost.exe"
        catch
            return false
    }

    static IsVisibleWindow(hwnd) {
        if !hwnd || !DllCall("IsWindow", "ptr", hwnd, "int")
            return false
        if !DllCall("IsWindowVisible", "ptr", hwnd, "int")
            return false

        try {
            WinGetPos(&x, &y, &width, &height, "ahk_id " hwnd)
            return width > 0 && height > 0
        } catch {
            return false
        }
    }

    static IsFullscreenLike(hwnd) {
        try WinGetPos(&x, &y, &width, &height, "ahk_id " hwnd)
        catch
            return false

        Loop MonitorGetCount() {
            MonitorGet(A_Index, &left, &top, &right, &bottom)
            monitorWidth := right - left
            monitorHeight := bottom - top
            if (width >= monitorWidth - 8 && height >= monitorHeight - 8
                && x <= left + 8 && y <= top + 8)
                return true
        }

        return false
    }

    static IsBorderlessWindow(hwnd) {
        try style := WinGetStyle("ahk_id " hwnd)
        catch
            return false

        return !(style & 0x00C00000) && !(style & 0x00040000)
    }
}

BeginVlcUserControl() {
    ; Pause pollers/soft-load for a long grace window and invalidate older resume
    ; timers so control stays scalpel-fast after the first few presses too.
    AppController.NoteVlcUserControl(10000, 10000)
    AppController.CancelPendingVlcTimelineRestoreForUserAction()
    VlcController.BeginUserControlSession(1500)
}

RefreshVlcUserControl() {
    AppController.MarkVlcUserFocusGrace(10000)
    VlcController.BeginUserControlSession(1500)
}

ToggleRibbonAndVlcWindow(triggerKey := "Esc") {
    static LastTapTick := 0
    static LastTapKey := ""

    if WinActive("ahk_exe WINWORD.EXE") {
        SendEvent "{Ctrl Down}{F1}{Ctrl Up}"
        return
    }

    vlcHwnd := VlcController.FindMainWindow()
    if !vlcHwnd
        return

    ; First Esc already cancels soft-load so the second tap is not stuck behind HTTP Sleep.
    BeginVlcUserControl()

    isDoubleTap := LastTapKey = triggerKey && (A_TickCount - LastTapTick <= 380)
    LastTapTick := A_TickCount
    LastTapKey := triggerKey

    if !isDoubleTap
        return

    LastTapTick := 0
    LastTapKey := ""

    AppController.ToggleVlcFocusLayout(vlcHwnd)
}

ToggleVlcPlayback() {
    try {
        BeginVlcUserControl()
        VlcController.PlayPauseWithBackstep()
    } catch as err {
        VlcController.NotifyUnavailable(err.Message)
        SendMessage(0x319, 0, 0xE0000, , "ahk_exe vlc.exe") ; APPCOMMAND_MEDIA_PLAY_PAUSE
    } finally {
        HotkeySettings.ForceNormalLockStates(true)
    }
}

ToggleOrForwardScrubVlc(triggerKey := "CapsLock", holdModifier := "") {
    static isHandling := false
    static pendingToggle := false
    if (VlcController.transportGesture = "rewind")
        return
    if isHandling {
        ; Never drop a CapsLock tap on the floor while a previous gesture is busy.
        pendingToggle := true
        HotkeySettings.ForceNormalLockStates(true)
        return
    }

    isHandling := true
    VlcController.transportGesture := "forward"
    ; Block soft-load/poll timers for the whole CapsLock gesture — their WinHttp
    ; is what makes play/pause feel sticky even after user-control grace is set.
    Thread "NoTimers", true
    try {
        BeginVlcUserControl()
        if !WaitForHotkeyHold(triggerKey, holdModifier, VlcController.forwardScrubHoldThresholdMs) {
            ; Release re-entry lock before play/pause so rapid taps stay snappy.
            isHandling := false
            pendingToggle := false
            ToggleVlcPlayback()
            return
        }

        ; Hold became scrub — a queued tap from key chatter must not fire after.
        pendingToggle := false
        ForwardScrubVlc(triggerKey, holdModifier)
    } finally {
        Thread "NoTimers", false
        isHandling := false
        VlcController.transportGesture := ""
        HotkeySettings.ForceNormalLockStates(true)
        if pendingToggle {
            pendingToggle := false
            ToggleVlcPlayback()
        }
    }
}

RewindVlc(triggerKey := "CapsLock", holdModifier := "") {
    ; Keep ownership until the physical key is released, even if Shift is released first.
    if (VlcController.transportGesture != "")
        return

    VlcController.transportGesture := "rewind"
    Thread "NoTimers", true
    try {
        BeginVlcUserControl()
        VlcController.ReleaseSubtitleFallbackTimelineForUserControl()
        VlcController.BeginScrubSession()
        snapshot := VlcController.GetScrubSeekSnapshot(false)
        if !snapshot.canUseHttp {
            if (snapshot.error != "")
                VlcController.NotifyUnavailable(snapshot.error)
            return
        }

        position := snapshot.position
        startTick := A_TickCount
        lastSeekTick := startTick
        lastRefreshTick := startTick
        needsResume := snapshot.playbackState = "paused"
        first := true
        while (first || (triggerKey != "" && ShouldContinueHotkeyHold(triggerKey, holdModifier))) {
            tick := A_TickCount
            if (tick - lastRefreshTick >= 500) {
                RefreshVlcUserControl()
                lastRefreshTick := tick
            }

            if snapshot.canSeekByPosition {
                stepSeconds := ScrubStepSeconds(startTick, tick,
                    VlcController.rewindBaseStepSeconds, VlcController.rewindMaxStepSeconds)
                heardUntil := needsResume ? tick : lastSeekTick
                target := AdvanceScrubPosition(position, snapshot.length, heardUntil, tick, -stepSeconds)
                if !VlcController.SeekScrubPosition(target)
                    break
                position := target
            } else if !VlcController.SendScrubCommand("seek&val=-1", 35) {
                break
            }

            if needsResume && VlcController.ForceResumeScrub() {
                VlcController.RememberPlaybackState("playing")
                needsResume := false
            }
            lastSeekTick := A_TickCount
            first := false
            if (triggerKey = "" || !ShouldContinueHotkeyHold(triggerKey, holdModifier))
                break
            if (position <= 0 && snapshot.canSeekByPosition) || !SleepScrubPlayWindow(triggerKey, holdModifier, VlcController.rewindPlayWindowMs)
                break
        }
        if first
            VlcController.NotifyUnavailable("Не удалось перемотать запись назад.")
        else if needsResume && VlcController.SendControlCommand("pl_forceresume", 75)
            VlcController.RememberPlaybackState("playing")
    } finally {
        VlcController.EndScrubSession()
        Thread "NoTimers", false
        try {
            if (triggerKey != "" && GetKeyState(triggerKey, "P"))
                KeyWait(triggerKey)
        } finally {
            VlcController.transportGesture := ""
            HotkeySettings.ForceNormalLockStates(true)
        }
    }
}

ForwardScrubVlc(triggerKey := "CapsLock", holdModifier := "") {
    static isHandling := false
    if isHandling {
        HotkeySettings.ForceNormalLockStates(true)
        return
    }

    isHandling := true
    try {
        BeginVlcUserControl()
        VlcController.ReleaseSubtitleFallbackTimelineForUserControl()
        VlcController.BeginScrubSession()
        snapshot := VlcController.GetScrubSeekSnapshot()
        if !snapshot.canUseHttp {
            if (snapshot.error != "")
                VlcController.NotifyUnavailable(snapshot.error)
            return
        }

        try VlcController.ForceResumeScrub()
        VlcController.RememberPlaybackState("playing")
        startTick := A_TickCount
        baseStepSeconds := VlcController.forwardScrubBaseStepSeconds
        maxStepSeconds := VlcController.forwardScrubMaxStepSeconds
        if !snapshot.canSeekByPosition {
            while ShouldContinueHotkeyHold(triggerKey, holdModifier) {
                tick := A_TickCount
                stepSeconds := Max(1, Integer(Round(ScrubStepSeconds(startTick, tick, baseStepSeconds, maxStepSeconds))))
                try VlcController.SendScrubCommand("seek&val=%2B" stepSeconds, 35)
                SleepScrubInterval(tick, VlcController.forwardScrubIntervalMs)
            }
            FinishVlcScrub()
            return
        }

        position := snapshot.position
        lastTick := A_TickCount
        while ShouldContinueHotkeyHold(triggerKey, holdModifier) {
            RefreshVlcUserControl()
            tick := A_TickCount
            stepSeconds := ScrubStepSeconds(startTick, tick, baseStepSeconds, maxStepSeconds)
            position := AdvanceScrubPosition(
                position,
                snapshot.length,
                lastTick,
                tick,
                stepSeconds
            )
            lastTick := tick
            try VlcController.SeekScrubPosition(position)
            VlcController.RememberScrubPosition(position, snapshot.length)
            VlcController.RememberPlaybackState("playing")
            if (position >= 1)
                break
            SleepScrubInterval(tick, VlcController.forwardScrubIntervalMs)
        }
        FinishVlcScrub()
    } finally {
        isHandling := false
        HotkeySettings.ForceNormalLockStates(true)
    }
}

; Keep open-loop %-scrub aligned with live playback. Without adding elapsed
; audio time, each seek targets a stale position and scrub sticks or jumps.
AdvanceScrubPosition(position, mediaLength, lastTick, nowTick, deltaSeconds) {
    if (mediaLength <= 0)
        return VlcController.Clamp(position, 0, 1)

    elapsedSeconds := Max(0, nowTick - lastTick) / 1000
    if (deltaSeconds < 0)
        elapsedSeconds := Min(elapsedSeconds, -deltaSeconds / 2)
    position := position + (elapsedSeconds / mediaLength) + (deltaSeconds / mediaLength)
    return VlcController.Clamp(position, 0, 1)
}

ScrubStepSeconds(startTick, nowTick, baseStepSeconds, maxStepSeconds) {
    elapsedSeconds := Max(0, nowTick - startTick) / 1000
    stepSeconds := baseStepSeconds + VlcController.scrubAcceleration * elapsedSeconds * elapsedSeconds
    return Min(stepSeconds, maxStepSeconds)
}

FinishVlcScrub() {
    try VlcController.ForceResumeScrub()
    VlcController.EndScrubSession()
}

SleepScrubInterval(startTick, intervalMs) {
    remaining := intervalMs - (A_TickCount - startTick)
    if (remaining > 0)
        Sleep remaining
}

; Dense/forward scrub cadence: keep audio playing between seeks, abort on release.
SleepScrubHoldInterval(triggerKey := "", holdModifier := "", startTick := 0, intervalMs := 55) {
    if (startTick <= 0)
        startTick := A_TickCount
    deadline := startTick + Max(8, intervalMs)
    while A_TickCount < deadline {
        if !ShouldContinueHotkeyHold(triggerKey, holdModifier)
            return false
        Sleep Min(4, deadline - A_TickCount)
    }
    return ShouldContinueHotkeyHold(triggerKey, holdModifier)
}

; Full audible stutter window AFTER a seek. Starts now so HTTP latency never steals
; speech time. Returns false when the user releases mid-window (stop on heard spot).
SleepScrubPlayWindow(triggerKey := "", holdModifier := "", playWindowMs := 180) {
    return SleepScrubHoldInterval(triggerKey, holdModifier, A_TickCount, Max(80, playWindowMs))
}

ShouldContinueHotkeyHold(triggerKey := "", holdModifier := "") {
    if (triggerKey != "" && !GetKeyState(triggerKey, "P"))
        return false
    if (holdModifier != "" && !GetKeyState(holdModifier, "P"))
        return false
    return true
}

WaitForHotkeyHold(triggerKey := "", holdModifier := "", thresholdMs := 180) {
    if (triggerKey = "") {
        startTick := A_TickCount
        while ShouldContinueHotkeyHold(triggerKey, holdModifier) {
            if (A_TickCount - startTick >= thresholdMs)
                return true
            Sleep 1
        }
        return false
    }

    ; KeyWait wakes on release immediately — Sleep polling added ~8ms jitter per tap.
    timeoutSec := Max(0.02, thresholdMs / 1000)
    if !KeyWait(triggerKey, "T" timeoutSec) {
        ; Timed out still held → scrub, but only while the optional hold modifier remains.
        return holdModifier = "" || GetKeyState(holdModifier, "P")
    }
    return false
}

InsertNamePlain(num) {
    text := NamesManager.GetName(num)
    if !PasteText(text)
        SendInput(text)
}

JumpVlcVeryShort(forward) {
    if (VlcController.transportGesture != "")
        return
    BeginVlcUserControl()
    if !VlcController.JumpVeryShort(forward)
        VlcController.NotifyUnavailable("Не удалось перемотать запись.")
}

JumpFromVlcEnd() {
    snapshot := VlcController.GetCurrentSessionSnapshot(true)
    duration := snapshot.status.Get("length", 0) + 0
    media := snapshot.media
    mediaKey := VlcController.MediaIdentityKey(media.path != "" ? media.path : media.uri)
    if (duration <= 0 || mediaKey = "" || media.playlistId = "") {
        VlcController.NotifyUnavailable("Откройте в VLC запись с известной длительностью.")
        return
    }

    target := ThemedDialog.PromptNumber("Переход по записи", "Сколько минут оставить до конца?", "Перейти", {
        source: media.fileName != "" ? media.fileName : media.name,
        duration: duration,
        parse: ObjBindMethod(VlcController, "SecondsFromEnd", duration),
        format: (seconds) => SubStr(VlcController.FormatTimecode(seconds, true), 2, -1)
    })
    if !IsNumber(target)
        return

    if !VlcController.CurrentMediaMatchesSnapshot({ mediaKey: mediaKey, playlistId: media.playlistId }) {
        VlcController.NotifyUnavailable("Запись в VLC сменилась. Откройте переход ещё раз.")
        return
    }
    BeginVlcUserControl()
    if !VlcController.SeekAbsoluteSeconds(target, true)
        VlcController.NotifyUnavailable("Не удалось перемотать запись.")
}

InsertTimecode() {
    editorWindow := WinExist("A")
    BeginVlcUserControl()
    seconds := VlcController.GetCurrentTime()
    if (seconds < 0) {
        VlcController.NotifyUnavailable("Не удалось получить таймкод VLC.")
        return
    }

    timecode := VlcController.FormatTimecode(seconds)
    if (timecode = "") {
        VlcController.NotifyUnavailable("Не удалось получить таймкод VLC.")
        return
    }

    if !EditorContext.IsEditorForeground(editorWindow) || !WinActive("ahk_id " editorWindow)
        return

    if VscodeIpc.RequestTimecodeInsert(timecode, &request) {
        Send("{F21}")
        SetTimer(CheckTimecodeRequest.Bind(request, editorWindow), -1200)
        return
    }

    VlcController.NotifyUnavailable("Не удалось передать таймкод в VS Code. Нажмите Ctrl+Пробел ещё раз.")
}

CheckTimecodeRequest(request, editorWindow, *) {
    if !WinActive("ahk_id " editorWindow)
        return
    try {
        if (FileRead(request.path, "UTF-8") = request.payload)
            VlcController.NotifyUnavailable("VS Code не принял таймкод. Поставьте курсор в рабочий текст и повторите. Если ошибка повторится, нажмите «Перезапустить расширения» в карточке TypeMate.")
    }
}

PasteText(text) {
    clipSaved := ""
    hasClipSaved := false

    try {
        clipSaved := ClipboardAll()
        hasClipSaved := true
    } catch {
    }

    try {
        A_Clipboard := text
        if !ClipWait(0.4)
            return false

        SendEvent "{Ctrl Down}v{Ctrl Up}"
        Sleep(80)
        return true
    } finally {
        ; Ctrl Down/Up can leave a logical modifier stuck if the send is interrupted;
        ; reconcile only a confirmed stale key so real held hotkeys stay intact.
        try HotkeySettings.GuardModifierState()
        if hasClipSaved
            try A_Clipboard := clipSaved
    }
}
