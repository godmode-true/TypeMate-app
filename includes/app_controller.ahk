#Include <WatchFolder>
#Include <WinEvent>

class AppController {
    static vlcRunning := false
    static vlcProcessId := 0
    static vlcProcessSeenTick := 0
    static vlcMainHwnd := 0
    static vlcUserMinimizedHwnd := 0
    static vlcDashboardMinimizedHwnd := 0
    static vlcLinkedEditorHwnd := 0
    static vlcMinimizedWithEditor := false
    static vlcParkedForEditorFocus := false
    static vlcCompanionTopmost := false
    static vlcMediaWindowFileName := ""
    static vlcMediaWindowAwaitingSession := false
    static vlcMediaLayoutExplorerHwnd := 0
    static vlcEditorOverlayActive := -1
    static vlcLinkedMinimizeHwnd := 0
    static vlcLinkedMinimizeUntil := 0
    static vlcForegroundHwnd := 0
    static vlcUserFocusGraceUntil := 0
    static vlcUserControlGraceUntil := 0
    ; Bumped on every CapsLock/Esc/timecode control so deferred soft-load timers
    ; from earlier presses cannot pile up and freeze the next hotkey.
    static vlcUserControlResumeToken := 0
    static vlcSubtitleLoadKey := ""
    static vlcSubtitleTrackId := ""
    static vlcSubtitleLoadToken := 0
    static vlcSubtitleFallbackPending := false
    static vlcSubtitleLoadGenerationAllowsFallback := false
    static vlcSubtitleLoadPending := false
    static vlcSubtitleTypingDeferredTick := 0
    static vlcSubtitleTypingQuietMs := 700
    static vlcSubtitleTypingMaxDeferralMs := 6000
    static vlcSubtitleLoadErrorKey := ""
    static vlcSubtitleLoadErrorTick := 0
    static vlcSubtitleSoftFailedKey := ""
    static vlcSubtitleLoadFailedKey := ""
    static vlcSubtitleLateProbeKey := ""
    static vlcSubtitleLateProbeTick := 0
    static vlcSubtitleLateProbeIntervalMs := 2500
    static vlcPlaybackChoiceSuppressPath := ""
    static vlcPlaybackChoiceSuppressTick := 0
    static vlcPreparedMediaIdentityKey := ""
    static vlcPlaybackPositionWriteKey := ""
    static vlcPlaybackPositionWriteSecond := -1
    static vlcPlaybackPositionWriteTick := 0
    static vlcPlaybackPositionTickMs := 2000
    static vlcPlaybackPositionWriteDebounceMs := 900
    static vlcPlaybackPositionRestoreDriftSeconds := 1
    ; Startup/reopen samples near 0 must not erase a real per-file checkpoint.
    static vlcTransientStartupPlaybackSeconds := 1.5
    static vlcMeaningfulPlaybackSeconds := 5
    static vlcStableStartupHoldMs := 8000
    static vlcStableStartupSessionKey := ""
    static vlcStableStartupSinceTick := 0
    static vlcMediaSwitchSuppressRememberUntil := 0
    static vlcLastObservedMediaSessionKey := ""
    static vlcSessionAdoptionToken := 0
    static vlcLastObservedSecond := -1
    static vlcLastObservedPath := ""
    static vlcRecoveryMarkedPath := ""
    static vlcSubtitleRefreshToken := 0
    static vlcLiveLinkedSecond := -1
    static vlcLiveLinkedTimelineKey := ""
    static vlcLiveLinkedAt := ""
    static vlcLiveLinkedJobId := ""
    static vlcLiveLinkedMediaPath := ""
    static vlcLiveLinkedSharedKey := ""
    static vlcTimelineRestoreToken := 0
    static vlcMediaSwitchToken := 0
    static vlcLastSwitchTimecode := ""
    static vlcMediaSwitchLockJobId := ""
    static vlcMediaSwitchLockUntil := 0
    static vlcSubtitleEnsureCallback := ""
    static vlcPipelineFinalizeJobId := ""
    static vlcPipelineFinalizeToken := 0
    static vlcPipelineAnchorJobId := ""
    static vlcPipelineAnchorSecond := -1
    static vlcPlaybackTickCallback := ""
    static vlcSessionPollCallback := ""
    static workspaceSyncCallback := ""
    static transcriberWindowTitle := "(?:^| - )(?:Transcriber|TypeMate) - Visual Studio Code$"
    static initializedTranscriberWindows := Map()
    static trayConfigured := false
    static initialized := false

    static Init() {
        if this.initialized
            return

        this.ConfigureTrayIcon()
        DirCreate(AppPaths.JobsDir())
        WatchFolder(AppPaths.JobsDir(), ObjBindMethod(this, "_OnJobsChange"), true, 0x13)
        this.vlcProcessId := ProcessExist("vlc.exe")
        this.vlcProcessSeenTick := A_TickCount
        this.vlcRunning := this.vlcProcessId != 0
        ; VS Code
        this.WatchTranscriberWindows()
        WinEvent.Active(this._OnVscodeActive.Bind(this), "ahk_exe Code.exe")
        WinEvent.NotActive(this._OnVscodeInactive.Bind(this), "ahk_exe Code.exe")
        WinEvent.Minimize(this._OnVscodeMinimize.Bind(this), "ahk_exe Code.exe")
        WinEvent.Restore(this._OnVscodeRestore.Bind(this), "ahk_exe Code.exe")
        ; VLC
        WinEvent.Exist(this._OnVlcExistAndCreate.Bind(this), "ahk_exe vlc.exe")
        WinEvent.Create(this._OnVlcExistAndCreate.Bind(this), "ahk_exe vlc.exe")
        WinEvent.Show(this._OnVlcExistAndShow.Bind(this), "ahk_exe vlc.exe")
        WinEvent.Active(this._OnVlcActive.Bind(this), "ahk_exe vlc.exe")
        WinEvent.Minimize(this._OnVlcMinimize.Bind(this), "ahk_exe vlc.exe")
        WinEvent.Restore(this._OnVlcRestore.Bind(this), "ahk_exe vlc.exe")
        WinEvent.NotExist(this._OnVlcNotExist.Bind(this), "ahk_exe vlc.exe")
        WinEvent.NotActive(this._OnVlcNotActive.Bind(this), "ahk_exe vlc.exe")

        if this.vlcRunning
            this.InitExistingVlc()

        this.workspaceSyncCallback := (*) => AppController.SyncWorkspaceState()
        SetTimer(this.workspaceSyncCallback, 500)
        SetTimer(() => AppController.SyncWorkspaceState(), -50)
        this.vlcSubtitleEnsureCallback := (*) => AppController.EnsureActiveSubtitleLoaded()
        SetTimer(this.vlcSubtitleEnsureCallback, 12000)
        SetTimer(() => AppController.EnsureActiveSubtitleLoaded(), -800)
        this.vlcPlaybackTickCallback := (*) => AppController.TickVlcPlaybackPosition()
        SetTimer(this.vlcPlaybackTickCallback, this.vlcPlaybackPositionTickMs)
        SetTimer(() => AppController.TickVlcPlaybackPosition(), -400)
        this.vlcSessionPollCallback := (*) => AppController.PollVlcMediaSession()
        SetTimer(this.vlcSessionPollCallback, 3000)
        SetTimer(() => AppController.PollVlcMediaSession(), -600)
        this.initialized := true
    }

    static ConfigureTrayIcon() {
        if this.trayConfigured
            return

        try {
            TraySetIcon(AppPaths.AppIconPath())
            A_TrayMenu.Add("Дашборд", (*) => Dashboard.Toggle())
            A_TrayMenu.Default := "Дашборд"
            A_TrayMenu.ClickCount := 1
            this.trayConfigured := true
            ; Force-killed rebuilds leave ghost NotifyIcons; clear them once we own the live icon.
            SetTimer(() => AppController.RefreshOrphanTrayIcons(), -250)
        }
    }

    static HideTrayIcon(*) {
        try A_IconHidden := true
    }

    ; Windows keeps tray buttons for processes killed without Shell_NotifyIcon(NIM_DELETE).
    ; Hovering each button forces Explorer to drop dead icons (including overflow ghosts).
    static RefreshOrphanTrayIcons(*) {
        previousDetectHiddenWindows := DetectHiddenWindows(true)
        try {
            for className in [
                "Shell_TrayWnd",
                "Shell_SecondaryTrayWnd",
                "NotifyIconOverflowWindow",
                "TopLevelWindowForOverflowXamlIsland"
            ] {
                try hwnds := WinGetList("ahk_class " className)
                catch
                    continue

                for hwnd in hwnds
                    this.RefreshTrayToolbars(hwnd)
            }
        } finally {
            DetectHiddenWindows(previousDetectHiddenWindows)
        }
    }

    static RefreshTrayToolbars(rootHwnd) {
        if !rootHwnd
            return

        try controlHwnds := WinGetControlsHwnd("ahk_id " rootHwnd)
        catch
            return

        for ctrlHwnd in controlHwnds {
            try className := WinGetClass("ahk_id " ctrlHwnd)
            catch
                continue
            if (className != "ToolbarWindow32")
                continue

            try ControlGetPos(, , &width, &height, ctrlHwnd)
            catch
                continue
            if (width <= 0 || height <= 0)
                continue

            iconSize := 24
            cy := Max(1, height - (iconSize // 2))
            while (cy > 0) {
                cx := Max(1, width - (iconSize // 2))
                while (cx > 0) {
                    point := (cy << 16) | (cx & 0xFFFF)
                    try DllCall("PostMessage", "Ptr", ctrlHwnd, "UInt", 0x0200, "Ptr", 0, "Ptr", point)
                    cx -= iconSize
                }
                cy -= iconSize
            }
        }
    }

    static SyncWorkspaceState() {
        try NamesManager.RefreshExternalChanges(true)

        activeHwnd := VlcController.RootWindow(WinExist("A"))
        this.ObserveVlcMediaWindowTitle(activeHwnd)
        if EditorContext.IsTypingTargetActive() {
            this.vlcMediaLayoutExplorerHwnd := 0
            this.TrackLinkedEditor(activeHwnd)
            ; Auto-park restore only — double-Esc (user-minimized) stays hidden.
            this.RestoreVlcParkedForEditorFocus()
            this.PublishVlcEditorOverlay(activeHwnd)
            return
        }
        this.PublishVlcEditorOverlay()

        ; TypeMate modals / system chrome must not park/unpark VLC — that causes flicker.
        if this.ShouldKeepCompanionVlcForForeground(activeHwnd)
            return

        ; Hide companion VLC over any non-VS Code app. Control grace must not
        ; block this: CapsLock/seek grace used to keep AlwaysOnTop VLC stuck.
        this.MinimizeVlcForEditorFocusLoss()
    }

    static PublishVlcEditorOverlay(editorHwnd := 0) {
        vlcHwnd := this.vlcMainHwnd
        covered := editorHwnd && vlcHwnd && !this.IsUserMinimizedVlc(vlcHwnd)
            && VlcController.OverlapsEditor(vlcHwnd, editorHwnd)
        if covered = this.vlcEditorOverlayActive
            return

        marker := AppPaths.PersistentUserDataDir() "\vlc-editor-overlay.pid"
        try {
            if covered {
                if !AppUtil.WriteTextAtomic(marker, String(ProcessExist()), "UTF-8-RAW", 1)
                    return
            } else if FileExist(marker) {
                FileDelete(marker)
            }
            this.vlcEditorOverlayActive := covered
        }
    }

    static IsVlcForeground() {
        try return !!WinActive("ahk_exe vlc.exe")
        return false
    }

    static ShouldKeepCompanionVlcForForeground(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            hwnd := VlcController.RootWindow(WinExist("A"))
        if !hwnd
            return true

        if this.IsTypeMateOwnedWindow(hwnd) || this.IsTransientSystemWindow(hwnd)
            return true

        if hwnd = this.vlcMediaLayoutExplorerHwnd
            return true
        this.vlcMediaLayoutExplorerHwnd := 0
        return EditorContext.IsEditorForeground(hwnd) || this.IsVlcWindowForeground(hwnd)
    }

    static ObserveVlcMediaWindowTitle(activeHwnd := 0, initialize := false) {
        hwnd := this.vlcMainHwnd
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false
        try title := WinGetTitle("ahk_id " hwnd)
        catch
            return false

        ; VLC updates its title even if single-instance file opening leaves the
        ; player minimized. This gives Explorer a path that needs no HTTP wait.
        if !RegExMatch(title, "i)^(.+) - (?:.*\b)?VLC\b.*$", &match)
            return false
        fileName := match[1]
        if !AppUtil.IsMediaFile(fileName) || fileName = this.vlcMediaWindowFileName
            return false

        this.vlcMediaWindowFileName := fileName
        this.vlcMediaWindowAwaitingSession := !initialize
        return initialize ? false : this.ShowOpenedVlcMediaWindow(hwnd, activeHwnd)
    }

    static ShowAdoptedVlcMediaWindow(currentMedia) {
        ; A later playlist sample for the title already handled must not reopen
        ; the window after the user has hidden it with Esc.
        titleHandled := this.vlcMediaWindowAwaitingSession
            && currentMedia.fileName = this.vlcMediaWindowFileName
        this.vlcMediaWindowAwaitingSession := false
        if AppUtil.IsMediaFile(currentMedia.fileName)
            this.vlcMediaWindowFileName := currentMedia.fileName
        if titleHandled || currentMedia.path = "" || !AppUtil.IsMediaFile(currentMedia.path)
            return false
        return this.ShowOpenedVlcMediaWindow()
    }

    static ShowOpenedVlcMediaWindow(hwnd := 0, activeHwnd := 0) {
        if !VlcBehaviorSettings.IsLayoutWithVscodeEnabled() || this.IsVlcMediaSwitchLocked()
            || VlcController.IsSubtitleFallbackTimelineActive()
            return false
        if !hwnd
            hwnd := VlcController.FindMainWindow()
        if !VlcController.IsUsableWindow(hwnd)
            return false

        if !activeHwnd
            activeHwnd := VlcController.RootWindow(WinExist("A"))
        fromExplorer := false
        if activeHwnd {
            try fromExplorer := WinGetClass("ahk_id " activeHwnd) = "CabinetWClass"
                && WinGetProcessName("ahk_id " activeHwnd) = "explorer.exe"
        }
        if !this.ShouldKeepCompanionVlcForForeground(activeHwnd) && !fromExplorer
            return false

        if !VlcController.IsFocusLayout(hwnd) && !VlcController.FocusLayout(hwnd)
            return false

        ; Keep the new window visible over the Explorer window that opened it
        ; until the next real app switch. FocusLayout itself never takes focus.
        this.vlcMediaLayoutExplorerHwnd := fromExplorer ? activeHwnd : 0
        this.vlcMainHwnd := hwnd
        this.vlcParkedForEditorFocus := false
        this.vlcCompanionTopmost := false
        if this.IsDashboardMinimizedVlc(hwnd)
            this.vlcDashboardMinimizedHwnd := 0
        this.ClearUserMinimizedVlc(hwnd)
        this.ReleaseVlcEditorMinimizeLock()
        this.PublishVlcEditorOverlay(EditorContext.IsTypingTargetActive() ? activeHwnd : 0)
        return true
    }

    static IsVlcWindowForeground(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            return this.IsVlcForeground()

        try return StrLower(WinGetProcessName("ahk_id " hwnd)) = "vlc.exe"
        return false
    }

    static IsTypeMateOwnedWindow(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            return false

        try {
            if WinGetPID("ahk_id " hwnd) = ProcessExist()
                return true
        } catch {
        }

        try {
            if StrLower(WinGetProcessName("ahk_id " hwnd)) = "typemate.exe"
                return true
        } catch {
        }

        return false
    }

    static IsTransientSystemWindow(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            return false

        className := ""
        try className := WinGetClass("ahk_id " hwnd)
        catch
            return false

        classKey := StrLower(className)
        static shellClasses := Map(
            "shell_traywnd", true,
            "shell_secondarytraywnd", true,
            "notifyiconoverflowwindow", true,
            "toplevelwindowforoverflowxamlisland", true,
            "progman", true,
            "workerw", true,
            "multitaskingviewframe", true,
            "foregroundstaging", true,
            "tasklistthumbnailwnd", true,
            "xamlexplorerhostislandwindow", true,
            "xaml_windowedpopupclass", true,
            "tooltips_class32", true,
            "ime", true,
            "msctfime ui", true,
            "#32768", true
        )
        if shellClasses.Has(classKey)
            return true

        try {
            exStyle := WinGetExStyle("ahk_id " hwnd)
            ; WS_EX_NOACTIVATE — Start flyouts, toasts, some shell popups.
            if (exStyle & 0x08000000)
                return true
            ; WS_EX_TOOLWINDOW without WS_EX_APPWINDOW — tray helpers, not real apps.
            if (exStyle & 0x80) && !(exStyle & 0x40000)
                return true
        } catch {
        }

        ; Seelen UI dock/toolbar steals focus briefly when switching apps.
        try {
            processName := StrLower(WinGetProcessName("ahk_id " hwnd))
            if InStr(processName, "seelen")
                return true
        } catch {
        }

        return false
    }

    static IsVlcUserControlProtected() {
        return A_TickCount < this.vlcUserControlGraceUntil
    }

    static IsVlcUserFocusProtected() {
        return A_TickCount < this.vlcUserFocusGraceUntil || this.IsVlcForeground()
    }

    static MarkVlcUserFocusGrace(durationMs := 8000) {
        this.vlcUserFocusGraceUntil := A_TickCount + Max(1000, durationMs)
        return true
    }

    static MarkVlcUserControlGrace(durationMs := 8000) {
        this.vlcUserControlGraceUntil := A_TickCount + Max(1000, durationMs)
        return true
    }

    ; Call at the start of every VLC hotkey. Keeps pollers/soft-load off long enough
    ; that a later CapsLock never waits behind Critical+status.xml from a resume timer.
    static NoteVlcUserControl(graceMs := 10000, resumeDelayMs := 10000) {
        this.MarkVlcUserFocusGrace(graceMs)
        this.MarkVlcUserControlGrace(graceMs)
        this.vlcUserControlResumeToken += 1
        resumeToken := this.vlcUserControlResumeToken
        this.vlcSubtitleLoadToken += 1
        this.vlcSubtitleLoadGenerationAllowsFallback := false
        this.vlcSubtitleFallbackPending := false
        this.vlcSubtitleTypingDeferredTick := 0
        this.vlcSubtitleLoadPending := true
        try VlcController.AbortSubtitleWait()
        SetTimer(
            ObjBindMethod(this, "FlushPendingSubtitleLoadAfterHotkey", resumeToken),
            -Max(3000, resumeDelayMs)
        )
        return resumeToken
    }

    static ReleaseVlcEditorMinimizeLock(*) {
        this.vlcMinimizedWithEditor := false
        this.vlcLinkedMinimizeHwnd := 0
        this.vlcLinkedMinimizeUntil := 0
        return true
    }

    static _OnVscodeActive(hwnd, eventHook, time) {
        this.MaximizeTranscriberWindowOnce(hwnd)
        this.TrackLinkedEditor(hwnd)
        SetTimer(() => AppController.RestoreVlcParkedForEditorFocus(), -1)
        SetTimer(() => AppController.RestoreVlcParkedForEditorFocus(), -120)
        this.SyncWorkspaceState()
    }

    static WatchTranscriberWindows() {
        titleMode := A_TitleMatchMode
        SetTitleMatchMode("RegEx")
        try WinEvent.Exist(this.MaximizeTranscriberWindowOnce.Bind(this), this.transcriberWindowTitle " ahk_exe i)^Code\.exe$")
        finally SetTitleMatchMode(titleMode)

        WinEvent.Close(this.ForgetTranscriberWindow.Bind(this), "ahk_exe Code.exe")
        if hwnd := WinActive("ahk_exe Code.exe")
            this.MaximizeTranscriberWindowOnce(hwnd)
    }

    static MaximizeTranscriberWindowOnce(hwnd, *) {
        if this.initializedTranscriberWindows.Has(hwnd) || !this.IsUsableVscodeWindow(hwnd)
            return
        try {
            if !RegExMatch(WinGetTitle(hwnd), this.transcriberWindowTitle)
                return
            ; VS Code restores old bounds on a cold open before newWindowDimensions applies.
            if WinGetMinMax(hwnd) = 0
                WinMaximize(hwnd)
            if WinGetMinMax(hwnd) = 1
                this.initializedTranscriberWindows[hwnd] := true
        }
    }

    static ForgetTranscriberWindow(hwnd, *) {
        if this.initializedTranscriberWindows.Has(hwnd) && !DllCall("IsWindow", "Ptr", hwnd)
            this.initializedTranscriberWindows.Delete(hwnd)
    }

    static _OnVscodeInactive(hwnd, eventHook, time) {
        ; Run hide immediately — do not wait for the 500ms workspace poll, and do
        ; not let subtitle/hotkey grace suppress AlwaysOnTop companion VLC.
        SetTimer(() => AppController.MinimizeVlcForEditorFocusLoss(), -1)
        SetTimer(() => AppController.MinimizeVlcForEditorFocusLoss(), -120)
        this.SyncWorkspaceState()
    }

    static _OnVscodeMinimize(hwnd, eventHook, time) {
        hwnd := VlcController.RootWindow(hwnd)
        if this.IsLinkedEditor(hwnd)
            this.MinimizeVlcWithEditor(hwnd)
        this.SyncWorkspaceState()
    }

    static _OnVscodeRestore(hwnd, eventHook, time) {
        hwnd := VlcController.RootWindow(hwnd)
        this.TrackLinkedEditor(hwnd)
        SetTimer(() => AppController.RestoreVlcParkedForEditorFocus(), -1)
        SetTimer(() => AppController.RestoreVlcParkedForEditorFocus(), -120)
        SetTimer(() => AppController.SyncWorkspaceState(), -80)
    }

    static VlcProcessIdForWindow(hwnd := 0) {
        pid := 0
        hwnd := VlcController.RootWindow(hwnd)
        if hwnd {
            try pid := WinGetPID("ahk_id " hwnd)
        }
        if !pid {
            try pid := ProcessExist("vlc.exe")
        }
        return pid ? pid + 0 : 0
    }

    static ObserveVlcProcessGeneration(hwnd := 0) {
        pid := this.VlcProcessIdForWindow(hwnd)
        if !pid || pid = this.vlcProcessId
            return false

        ; Preserve the last sample from the old process without querying the new
        ; HTTP endpoint under the old session identity.
        if this.vlcProcessId {
            try this.FlushObservedVlcPlaybackOnSwitch()
            try this.FlushLiveLinkedPlayback()
        }
        this.ResetVlcProcessGenerationState(pid)
        return true
    }

    static ResetVlcProcessGenerationState(processId := 0) {
        this.vlcRunning := processId != 0
        this.vlcProcessId := processId ? processId + 0 : 0
        this.vlcProcessSeenTick := A_TickCount
        this.vlcMainHwnd := 0
        this.vlcUserMinimizedHwnd := 0
        this.vlcDashboardMinimizedHwnd := 0
        this.vlcMinimizedWithEditor := false
        this.vlcParkedForEditorFocus := false
        this.vlcCompanionTopmost := false
        this.vlcMediaWindowFileName := ""
        this.vlcMediaWindowAwaitingSession := false
        this.vlcMediaLayoutExplorerHwnd := 0
        this.vlcLinkedMinimizeHwnd := 0
        this.vlcLinkedMinimizeUntil := 0
        this.vlcForegroundHwnd := 0
        this.vlcUserFocusGraceUntil := 0
        this.vlcUserControlGraceUntil := 0

        this.vlcSubtitleLoadToken += 1
        this.vlcSubtitleLoadKey := ""
        this.vlcSubtitleTrackId := ""
        this.vlcSubtitleFallbackPending := false
        this.vlcSubtitleLoadGenerationAllowsFallback := false
        this.vlcSubtitleLoadPending := false
        this.vlcSubtitleTypingDeferredTick := 0
        this.vlcSubtitleLoadErrorKey := ""
        this.vlcSubtitleLoadErrorTick := 0
        this.vlcSubtitleSoftFailedKey := ""
        this.vlcSubtitleLoadFailedKey := ""
        this.vlcSubtitleLateProbeKey := ""
        this.vlcSubtitleLateProbeTick := 0

        this.vlcSessionAdoptionToken += 1
        this.vlcTimelineRestoreToken += 1
        this.vlcMediaSwitchToken += 1
        this.vlcMediaSwitchLockJobId := ""
        this.vlcMediaSwitchLockUntil := 0
        this.vlcMediaSwitchSuppressRememberUntil := 0
        this.vlcLastSwitchTimecode := ""
        this.vlcPreparedMediaIdentityKey := ""
        this.vlcLastObservedMediaSessionKey := ""

        this.vlcPlaybackChoiceSuppressPath := ""
        this.vlcPlaybackChoiceSuppressTick := 0
        this.vlcPlaybackPositionWriteKey := ""
        this.vlcPlaybackPositionWriteSecond := -1
        this.vlcPlaybackPositionWriteTick := 0
        this.vlcLastObservedSecond := -1
        this.vlcLastObservedPath := ""
        this.vlcLiveLinkedSecond := -1
        this.vlcLiveLinkedTimelineKey := ""
        this.vlcLiveLinkedAt := ""
        this.vlcLiveLinkedJobId := ""
        this.vlcLiveLinkedMediaPath := ""
        this.vlcLiveLinkedSharedKey := ""

        VlcController.ResetProcessSessionState()
        return true
    }

    static _OnVlcExistAndCreate(hwnd, eventHook, time) {
        processChanged := this.ObserveVlcProcessGeneration(hwnd)
        if (this.vlcRunning && !processChanged)
            return

        this.vlcRunning := true
        this.vlcProcessId := this.VlcProcessIdForWindow(hwnd)
        this.vlcMainHwnd := 0
        VlcController.ApplyWindowDefaults(hwnd)
        this.SyncWorkspaceState()
        try JobManager.PublishState()
        this.ScheduleActiveSubtitleLoad()
    }

    static _OnVlcExistAndShow(hwnd, eventHook, time) {
        mainHwnd := VlcController.FindMainWindow(hwnd)
        if mainHwnd && (!this.HasKnownVlcMainWindow() || this.vlcMainHwnd != mainHwnd)
            this.vlcMainHwnd := mainHwnd

        ; Show notifications can arrive during both kinds of minimize.
        if !this.IsVlcForeground() && (this.vlcParkedForEditorFocus || this.IsUserMinimizedVlc(mainHwnd)) {
            SetTimer(() => AppController.SyncWorkspaceState(), -300)
            return
        }

        this.MarkVlcUserFocusGrace()
        this.ReleaseVlcEditorMinimizeLock()
        this.vlcParkedForEditorFocus := false
        this.ClearUserMinimizedVlc(mainHwnd)
        ; Do not re-arm soft-load on every Show/Activate — that freezes Esc/CapsLock via HTTP Sleep.
        if (this.vlcSubtitleLoadKey = "")
            this.ScheduleActiveSubtitleLoad()
        SetTimer(() => AppController.SyncWorkspaceState(), -300)
    }

    static _OnVlcActive(hwnd, eventHook, time) {
        if !this.IsVlcForeground()
            return
        hwnd := VlcController.RootWindow(hwnd)
        isNewForegroundSession := hwnd && hwnd != this.vlcForegroundHwnd
        this.vlcForegroundHwnd := hwnd
        VlcController.ApplyWindowDefaults(hwnd)
        this.MarkVlcUserFocusGrace()
        ; User deliberately focused VLC — cancel auto-park so we do not fight them.
        this.vlcParkedForEditorFocus := false
        this.ReleaseVlcEditorMinimizeLock()
        this.ClearUserMinimizedVlc(hwnd)
        ; WinEvent also reports title changes of an already-active VLC as Active.
        ; Cancel only on a real foreground transition, otherwise every title update
        ; can postpone the exact subtitle forever.
        if isNewForegroundSession
            this.CancelActiveSubtitleLoad(true)
        if (this.vlcPipelineFinalizeJobId != "")
            SetTimer(() => AppController.TryFinalizePipelineVlcPlayback(this.vlcPipelineFinalizeJobId), -200)
        SetTimer(() => AppController.SyncWorkspaceState(), -50)
    }

    static _OnVlcMinimize(hwnd, eventHook, time) {
        SetTimer(() => AppController.RememberCurrentVlcPlaybackPosition(), -30)
        ; Companion auto-hide sets park/minimized-with-editor before WinMinimize. Do not
        ; reinterpret that as a manual double-Esc hide when the linked hwnd marker
        ; misses (common with VLC root vs event hwnd under Seelen/custom shells).
        if this.IsLinkedVlcMinimize(hwnd) || this.vlcParkedForEditorFocus || this.vlcMinimizedWithEditor {
            this.vlcMinimizedWithEditor := true
        } else {
            this.vlcMinimizedWithEditor := false
            this.vlcParkedForEditorFocus := false
            this.MarkVlcUserMinimized(hwnd)
        }
        SetTimer(() => AppController.SyncWorkspaceState(), -50)
    }

    static _OnVlcRestore(hwnd, eventHook, time) {
        if this.IsVlcWindowMinimized(hwnd)
            return
        if this.vlcParkedForEditorFocus && !this.IsVlcForeground() {
            SetTimer(() => AppController.SyncWorkspaceState(), -50)
            return
        }
        this.vlcMinimizedWithEditor := false
        this.vlcParkedForEditorFocus := false
        this.vlcLinkedMinimizeHwnd := 0
        this.vlcLinkedMinimizeUntil := 0
        if this.IsDashboardMinimizedVlc(hwnd)
            this.vlcDashboardMinimizedHwnd := 0
        if this.IsVlcForeground()
            this.ClearUserMinimizedVlc(hwnd)
        SetTimer(() => AppController.SyncWorkspaceState(), -300)
    }

    static _OnVlcNotExist(hwnd, eventHook, time, props) {
        try this.FlushVlcPlaybackPosition()
        SetTimer(HandleVlcClose, -500)

        HandleVlcClose() {
            pid := ProcessExist("vlc.exe")
            if pid {
                ; A rapid restart can replace VLC before this delayed close callback.
                ; Treat the new PID as a new generation even if no process-free sample
                ; was observed between the two window events.
                if this.ObserveVlcProcessGeneration()
                    this.InitExistingVlc()
                return
            }

            this.ResetVlcProcessGenerationState(0)
            this.ClearVlcRecoveryMedia()
            try VlcSetup.ApplyConfig()
            this.SyncWorkspaceState()
            try JobManager.PublishState()
        }
    }

    static _OnJobsChange(folder, changes) {
        subtitleChanged := false
        playbackChanged := false
        for i, change in changes {
            if change.IsDir
                continue

            changeName := StrLower(change.Name)
            SplitPath(changeName, , , &ext)
            ext := StrLower(ext)
            if (ext = "srt")
                subtitleChanged := true
            if (ext = "mp4" || ext = "m4a")
                playbackChanged := true
        }

        if subtitleChanged {
            this.vlcSubtitleRefreshToken += 1
            token := this.vlcSubtitleRefreshToken
            SetTimer(ObjBindMethod(this, "RunDebouncedSubtitleRefresh", token), -3000)
        }

        if playbackChanged
            SetTimer(() => AppController.EnsureActiveSubtitleLoaded(), -400)
    }

    static _OnVlcNotActive(hwnd, eventHook, time) {
        hwnd := VlcController.RootWindow(hwnd)
        if hwnd && hwnd = this.vlcForegroundHwnd
            this.vlcForegroundHwnd := 0
        SetTimer(() => AppController.FlushObservedVlcPlaybackOnSwitch(), -1)
        SetTimer(() => AppController.RememberCurrentVlcPlaybackPosition(), -30)
        SetTimer(() => AppController.MinimizeVlcForEditorFocusLoss(), -1)
        SetTimer(() => AppController.MinimizeVlcForEditorFocusLoss(), -120)
        SetTimer(() => AppController.SyncWorkspaceState(), -300)
    }

    static InitExistingVlc() {
        hwnd := VlcController.FindMainWindow()
        if !hwnd
            return

        if VlcController.IsUsableWindow(hwnd)
            this.vlcMainHwnd := hwnd

        VlcController.ApplyWindowDefaults(hwnd)
        this.ObserveVlcMediaWindowTitle(0, true)
        try JobManager.PublishState()
        if VlcController.IsControlBusy()
            return
        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            && this.TrackVlcMediaSessionChange(currentMedia, snapshot.status, false)) {
            return
        }

        ; Startup may inspect or softly attach the exact track, but it must never
        ; replace an already-running VLC item. VLC 3 can silently drop sub-file on
        ; that fallback; the explicit dashboard action owns the guarded reopen.
        this.ScheduleActiveSubtitleLoad()
        SetTimer(() => AppController.RestoreVlcSessionPositionIfNeeded(), -500)
    }

    static RunDebouncedSubtitleRefresh(token, *) {
        if (token != this.vlcSubtitleRefreshToken)
            return false
        return this.RefreshJobsAfterSubtitleChange()
    }

    static IsTypingWithLinkedVlc() {
        return EditorContext.IsTypingTargetActive()
            && ProcessExist("vlc.exe")
            && A_TimeIdleKeyboard < this.vlcSubtitleTypingQuietMs
    }

    static ShouldDeferSubtitleHttpLoad() {
        if !this.IsTypingWithLinkedVlc() {
            this.vlcSubtitleTypingDeferredTick := 0
            return false
        }

        now := A_TickCount
        if (this.vlcSubtitleTypingDeferredTick = 0)
            this.vlcSubtitleTypingDeferredTick := now
        if (now - this.vlcSubtitleTypingDeferredTick < this.vlcSubtitleTypingMaxDeferralMs)
            return true

        ; A continuously active editor must not postpone a completed subtitle forever.
        this.vlcSubtitleTypingDeferredTick := 0
        return false
    }

    static RefreshJobsAfterSubtitleChange() {
        JobManager.PublishState()
        try Dashboard.PostJobSummary()
        ; A new content-addressed sidecar gets one guarded fallback-capable generation.
        this.ScheduleActiveSubtitleLoad(true)
    }

    static SuspendVlcForDashboardOpen(*) {
        ; Cancel in-flight subtitle loads so their Sleep/HTTP loops do not freeze the dashboard.
        this.CancelActiveSubtitleLoad(true)

        vlcHwnd := VlcController.FindMainWindow()
        if !AppUtil.IsWindowHandle(vlcHwnd)
            return false

        if this.IsVlcUserFocusProtected()
            return false

        if (AppUtil.SafeWinGetMinMax(vlcHwnd) = -1)
            return false

        this.vlcDashboardMinimizedHwnd := VlcController.RootWindow(vlcHwnd)
        this.MarkVlcUserMinimized(vlcHwnd)
        try WinMinimize("ahk_id " vlcHwnd)
        return true
    }

    static RestoreVlcAfterDashboardHide(*) {
        vlcHwnd := VlcController.RootWindow(this.vlcDashboardMinimizedHwnd)
        this.vlcDashboardMinimizedHwnd := 0
        if !vlcHwnd || !WinExist("ahk_id " vlcHwnd)
            return false

        try {
            if WinGetMinMax("ahk_id " vlcHwnd) != -1
                return false
        } catch {
            return false
        }

        this.ClearUserMinimizedVlc(vlcHwnd)
        VlcController.RestoreNoActivate(vlcHwnd)
        SetTimer(() => AppController.SyncWorkspaceState(), -120)
        ; Dashboard cancelled in-flight Sleep/HTTP loads — flush pending soft-load now.
        try this.ScheduleActiveSubtitleLoad(this.vlcSubtitleFallbackPending)
        this.vlcSubtitleLoadPending := false
        return true
    }

    static ScheduleActiveSubtitleLoad(allowFallback := false) {
        this.ObserveVlcProcessGeneration()
        if !ProcessExist("vlc.exe")
            return false

        ; A newer soft schedule must not silently downgrade an unfinished guarded one.
        if this.vlcSubtitleLoadGenerationAllowsFallback
            this.vlcSubtitleFallbackPending := true
        if allowFallback
            this.vlcSubtitleFallbackPending := true

        try {
            if Dashboard.IsOpen() {
                this.vlcSubtitleLoadPending := true
                ; Still drop sibling .srt next to the playing file while UI is busy.
                try this.EnsureActiveSubtitleSidecarFiles()
                return false
            }
        } catch {
        }

        ; Consume fallback permission into this one bounded generation. Periodic ensure
        ; remains soft-only and cannot reopen VLC forever after a terminal failure.
        allowFallback := this.vlcSubtitleFallbackPending
        this.vlcSubtitleFallbackPending := false
        VlcController.AbortSubtitleWait()
        this.vlcSubtitleLoadToken += 1
        token := this.vlcSubtitleLoadToken
        this.vlcSubtitleLoadGenerationAllowsFallback := allowFallback
        ; Few short retries — long fan-out kept the UI thread in HTTP Sleep and froze Esc/CapsLock.
        delays := allowFallback ? [150, 900, 2500] : [250, 1200, 3000]
        for delay in delays
            SetTimer(ObjBindMethod(this, "TryLoadActiveSubtitleIntoVlc", token, allowFallback), -delay)

        return true
    }

    static CancelActiveSubtitleLoad(keepPending := true) {
        preserveFallback := keepPending
            && (this.vlcSubtitleFallbackPending || this.vlcSubtitleLoadGenerationAllowsFallback)
        this.vlcSubtitleLoadToken += 1
        this.vlcSubtitleLoadGenerationAllowsFallback := false
        this.vlcSubtitleFallbackPending := preserveFallback
        this.vlcSubtitleTypingDeferredTick := 0
        try VlcController.AbortSubtitleWait()
        if keepPending {
            this.vlcSubtitleLoadPending := true
            ; Single deferred resume owned by the latest control generation.
            this.vlcUserControlResumeToken += 1
            resumeToken := this.vlcUserControlResumeToken
            resumeDelay := this.IsVlcUserFocusProtected() ? 10000 : 8000
            SetTimer(
                ObjBindMethod(this, "FlushPendingSubtitleLoadAfterHotkey", resumeToken),
                -resumeDelay
            )
        }
        return true
    }

    static CancelPendingVlcTimelineRestoreForUserAction() {
        ; Explicit playback controls outrank every delayed TypeMate seek/state
        ; callback owned by either the app or VLC controller layer.
        this.vlcTimelineRestoreToken += 1
        this.vlcMediaSwitchToken += 1
        this.ReleaseVlcMediaSwitchLock()
        ; A direct playback action consumes any destructive subtitle budget. The
        ; deferred retry remains in-place only, even if the interrupted generation
        ; returns through the token-mismatch fast path below.
        this.vlcSubtitleFallbackPending := false
        this.vlcSubtitleLoadGenerationAllowsFallback := false
        VlcController.CancelScheduledSeek(true)
        ; Also drop an active fallback timeline that has no pending seek token.
        ; Otherwise CapsLock play/pause and scrub keep queueing into a virtual
        ; timeline (phase != predispatch) instead of talking to VLC HTTP.
        VlcController.ReleaseSubtitleFallbackTimelineForUserControl()
        return true
    }

    static FlushPendingSubtitleLoadAfterHotkey(resumeToken := 0, *) {
        ; Stale timers from earlier CapsLock presses must not start soft-load.
        if (resumeToken && resumeToken != this.vlcUserControlResumeToken)
            return false
        if !this.vlcSubtitleLoadPending
            return false
        if (this.vlcSubtitleLoadKey != "" && this.vlcSubtitleTrackId != "") {
            this.vlcSubtitleLoadPending := false
            return true
        }
        try {
            if Dashboard.IsOpen()
                return false
        } catch {
        }
        if this.IsVlcUserControlProtected() || VlcController.IsControlBusy() {
            this.vlcUserControlResumeToken += 1
            nextToken := this.vlcUserControlResumeToken
            SetTimer(
                ObjBindMethod(this, "FlushPendingSubtitleLoadAfterHotkey", nextToken),
                -2500
            )
            return false
        }
        return this.ScheduleActiveSubtitleLoad(false)
    }

    static TryLoadActiveSubtitleIntoVlc(token := 0, allowFallback := false, *) {
        if this.ObserveVlcProcessGeneration()
            return this.ScheduleActiveSubtitleLoad(allowFallback)
        if token && token != this.vlcSubtitleLoadToken
            return false

        ; Sleep/HTTP in LoadSubtitle must never run while the dashboard owns the UI thread.
        try {
            if Dashboard.IsOpen() {
                this.vlcSubtitleLoadPending := true
                if allowFallback
                    this.vlcSubtitleFallbackPending := true
                return false
            }
        } catch {
        }

        ; CapsLock and native VLC controls share the HTTP interface. Respect the
        ; bounded control grace, but foreground VLC alone must not postpone an
        ; exact subtitle forever.
        if this.IsVlcUserControlProtected() {
            this.vlcSubtitleLoadPending := true
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            SetTimer(ObjBindMethod(this, "TryLoadActiveSubtitleIntoVlc", token, allowFallback), -1500)
            return false
        }

        if this.ShouldDeferSubtitleHttpLoad() {
            this.vlcSubtitleLoadPending := true
            SetTimer(ObjBindMethod(this, "TryLoadActiveSubtitleIntoVlc", token, allowFallback), -800)
            return false
        }

        if !ProcessExist("vlc.exe")
            return false

        if VlcController.IsControlBusy() {
            this.vlcSubtitleLoadPending := true
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "") {
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status) {
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }

        ; A destructive reopen fallback must not cancel an exact timeline restore
        ; that is still settling for this same playlist item.
        if (allowFallback
            && VlcController.IsScheduledSeekPendingFor(currentMedia.path, currentMedia.playlistId)) {
            this.vlcSubtitleLoadPending := true
            this.vlcSubtitleFallbackPending := true
            return false
        }

        ; Session adoption always precedes persistence. Otherwise this faster timer
        ; can save VLC's transient startup zero before the session poll arms T.
        if this.TrackVlcMediaSessionChange(currentMedia, snapshot.status) {
            this.vlcSubtitleLoadPending := true
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }
        if !this.IsTrackedVlcMediaSession(currentMedia) {
            this.vlcSubtitleLoadPending := true
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }

        this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)

        target := this.SubtitleTargetForVlcMedia(currentMedia)
        if !IsObject(target) || target.subtitlePath = "" {
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }

        subtitlePath := target.subtitlePath
        loadKey := this.SubtitleLoadKeyForTarget(currentMedia, target)
        if (loadKey = "") {
            if allowFallback
                this.vlcSubtitleFallbackPending := true
            return false
        }

        ; Same media+SRT already loaded: trust the latch — no status.xml / re-select spam.
        if (loadKey = this.vlcSubtitleLoadKey && this.vlcSubtitleTrackId != "") {
            this.vlcSubtitleLoadPending := false
            this.vlcSubtitleTypingDeferredTick := 0
            if token {
                this.vlcSubtitleFallbackPending := false
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                this.vlcSubtitleLoadToken += 1
            }
            return true
        }
        ; A terminal failure is final for this exact media session + subtitle revision.
        ; A new currentplid or content-addressed SRT produces a different key and retries.
        if (loadKey = this.vlcSubtitleLoadFailedKey) {
            if this.TryRecoverLateObservedSubtitle(loadKey, currentMedia, target, token) {
                this.vlcSubtitleFallbackPending := false
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                if token
                    this.vlcSubtitleLoadToken += 1
                return true
            }
            this.vlcSubtitleLoadPending := false
            if token {
                this.vlcSubtitleFallbackPending := false
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                this.vlcSubtitleLoadToken += 1
            }
            return false
        }
        if (!allowFallback && loadKey = this.vlcSubtitleSoftFailedKey) {
            if this.TryRecoverLateObservedSubtitle(loadKey, currentMedia, target, token) {
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                if token
                    this.vlcSubtitleLoadToken += 1
                return true
            }
            this.vlcSubtitleLoadPending := false
            if token {
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                this.vlcSubtitleLoadToken += 1
            }
            return false
        }

        try {
            mediaPathHint := currentMedia.path
            if ((mediaPathHint = "" || !FileExist(mediaPathHint)) && IsObject(target)) {
                job := this.SubtitleJobForVlcMedia(currentMedia)
                if IsObject(job) {
                    if (job.sourcePath != "" && FileExist(job.sourcePath))
                        mediaPathHint := job.sourcePath
                    else if (job.mediaPath != "" && FileExist(job.mediaPath))
                        mediaPathHint := job.mediaPath
                }
            }

            loadResult := VlcController.LoadSubtitle(subtitlePath, allowFallback, mediaPathHint, currentMedia)
            if !IsObject(loadResult) || loadResult.trackId = "" || loadResult.playlistId = ""
                throw Error("VLC не подтвердил дорожку субтитров.")
            ; LoadSubtitle yields during bounded VLC polling. A process restart or a
            ; newer media observation can invalidate this generation while it sleeps;
            ; never commit process-local playlist/track ids after that boundary.
            if this.ObserveVlcProcessGeneration()
                return false
            if token && token != this.vlcSubtitleLoadToken
                return false
            if !this.CommitSubtitleLoadIfCurrent(loadKey, loadResult, currentMedia, target, token)
                return false
            if token && token != this.vlcSubtitleLoadToken
                return true
            ; Drop remaining retry timers for this schedule.
            this.vlcSubtitleFallbackPending := false
            this.vlcSubtitleLoadGenerationAllowsFallback := false
            this.vlcSubtitleLoadToken += 1
            return true
        } catch as err {
            ; LoadSubtitle yields while polling VLC. An older request must not write
            ; failure/adoption state after a process restart or newer schedule won.
            if this.ObserveVlcProcessGeneration()
                return false
            if token && token != this.vlcSubtitleLoadToken
                return false

            fallbackPlaylistId := allowFallback
                ? VlcController.SubtitleFallbackPlaylistIdFromError(err)
                : ""
            if VlcController.IsSubtitleOperationCancelledError(err) {
                this.vlcSubtitleLoadPending := true
                ; Once VLC confirmed a replacement, that destructive budget is
                ; consumed. A retry may only select/attach in place on the exact
                ; current item; it must never start a reopen chain after a hotkey.
                if allowFallback && fallbackPlaylistId = ""
                    this.vlcSubtitleFallbackPending := true
                else
                    this.vlcSubtitleFallbackPending := false
                this.vlcSubtitleLoadGenerationAllowsFallback := false
                return false
            }

            if this.IsTransientVlcHttpError(err) && fallbackPlaylistId = "" {
                this.vlcSubtitleLoadPending := true
                if allowFallback
                    this.vlcSubtitleFallbackPending := true
                return false
            }

            failedKey := this.RecordSubtitleLoadFailure(loadKey, currentMedia, target, allowFallback, err, token)
            if (failedKey = "" || this.ObserveVlcProcessGeneration())
                return false
            if token && token != this.vlcSubtitleLoadToken
                return false
            this.vlcSubtitleLoadPending := false
            this.vlcSubtitleTypingDeferredTick := 0
            this.vlcSubtitleFallbackPending := false
            this.vlcSubtitleLoadGenerationAllowsFallback := false
            if token
                this.vlcSubtitleLoadToken += 1
            this.ReportSubtitleLoadError(loadKey, subtitlePath, err)
        }

        return false
    }

    static TryRecoverLateObservedSubtitle(loadKey, currentMedia, target, expectedLoadToken := 0) {
        now := A_TickCount
        if (loadKey = this.vlcSubtitleLateProbeKey
            && now - this.vlcSubtitleLateProbeTick < this.vlcSubtitleLateProbeIntervalMs) {
            return false
        }

        this.vlcSubtitleLateProbeKey := loadKey
        this.vlcSubtitleLateProbeTick := now
        try {
            loadResult := VlcController.SelectObservedSubtitleTrack(target.subtitlePath, 180, currentMedia)
            if !IsObject(loadResult)
                return false
            return this.CommitSubtitleLoadIfCurrent(
                loadKey,
                loadResult,
                currentMedia,
                target,
                expectedLoadToken
            )
        }
        return false
    }

    static RecordSubtitleLoadFailure(loadKey, attemptedMedia, attemptedTarget, allowFallback, err := "",
        expectedLoadToken := 0) {
        if this.ObserveVlcProcessGeneration()
            return ""
        if expectedLoadToken && expectedLoadToken != this.vlcSubtitleLoadToken
            return ""

        failedKey := loadKey
        replacementSessionKey := ""
        fallbackPlaylistId := allowFallback
            ? VlcController.SubtitleFallbackPlaylistIdFromError(err)
            : ""
        if (fallbackPlaylistId != "" && IsObject(attemptedMedia) && IsObject(attemptedTarget)) {
            replacementMedia := {
                name: attemptedMedia.name,
                fileName: attemptedMedia.fileName,
                path: attemptedMedia.path,
                uri: attemptedMedia.uri,
                playlistId: fallbackPlaylistId
            }
            ; Preserve the exact target/source/content suffix that was attempted.
            ; Re-hashing here could incorrectly latch a newer SRT revision as failed.
            attemptedMediaKey := this.CurrentMediaLoadKey(attemptedMedia)
            replacementMediaKey := this.CurrentMediaLoadKey(replacementMedia)
            if (attemptedMediaKey != "" && replacementMediaKey != ""
                && SubStr(loadKey, 1, StrLen(attemptedMediaKey) + 1) = attemptedMediaKey "|") {
                failedKey := replacementMediaKey SubStr(loadKey, StrLen(attemptedMediaKey) + 1)
            }

            snapshot := VlcController.GetCurrentSessionSnapshot()
            currentMedia := snapshot.media
            sameReplacement := (this.IsExactVlcSessionSample(currentMedia, snapshot.status)
                && this.ManagedVlcMediaIdentityKey(currentMedia) != ""
                && this.ManagedVlcMediaIdentityKey(currentMedia)
                    = this.ManagedVlcMediaIdentityKey(attemptedMedia)
                && currentMedia.playlistId = fallbackPlaylistId)
            if sameReplacement {
                ; A failed guarded reopen owns this exact replacement session. Adopting it
                ; prevents the session poll from granting another fallback budget.
                replacementSessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
            }
        }

        ; GetCurrentSessionSnapshot is a synchronous HTTP boundary. Recheck before
        ; committing any process-local failure or adoption latch.
        if this.ObserveVlcProcessGeneration()
            return ""
        if expectedLoadToken && expectedLoadToken != this.vlcSubtitleLoadToken
            return ""

        if (replacementSessionKey != "") {
            this.vlcLastObservedMediaSessionKey := replacementSessionKey
            this.vlcSessionAdoptionToken += 1
            try {
                if InStr(err.Message, "VLC не сохранил позицию воспроизведения") = 1
                    this.ScheduleLinkedTimelineRestore(currentMedia)
            }
        }

        if allowFallback
            this.vlcSubtitleLoadFailedKey := failedKey
        else
            this.vlcSubtitleSoftFailedKey := failedKey
        return failedKey
    }

    static SubtitleLoadKeyForTarget(currentMedia, target) {
        if !IsObject(currentMedia) || !IsObject(target) || target.subtitlePath = ""
            return ""

        mediaKey := this.CurrentMediaLoadKey(currentMedia)
        if (mediaKey = "" || currentMedia.playlistId = "")
            return ""

        ; Coarse filesystem timestamps can stay unchanged when a subtitle is replaced.
        ; The content revision is the only safe latch/failure boundary for an SRT.
        revision := JobManager.SubtitleFileRevision(target.subtitlePath)
        if (revision = "")
            return ""
        return StrLower(mediaKey "|" target.sourceKey "|" target.subtitlePath "|" revision)
    }

    static CommitSubtitleLoadIfCurrent(loadKey, loadResult, attemptedMedia := "", attemptedTarget := "",
        expectedLoadToken := 0) {
        if (loadKey = "" || !IsObject(loadResult)
            || loadResult.trackId = "" || loadResult.playlistId = "") {
            return false
        }
        if this.ObserveVlcProcessGeneration()
            return false
        if expectedLoadToken && expectedLoadToken != this.vlcSubtitleLoadToken
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (!this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            || currentMedia.playlistId != loadResult.playlistId) {
            return false
        }

        target := this.SubtitleTargetForVlcMedia(currentMedia)
        if !IsObject(target)
            return false
        if !IsObject(attemptedMedia) || !IsObject(attemptedTarget)
            return false
        attemptedMediaKey := this.CurrentMediaLoadKey(attemptedMedia)
        currentMediaKey := this.CurrentMediaLoadKey(currentMedia)
        sameIdentity := this.ManagedVlcMediaIdentityKey(currentMedia) != ""
            && this.ManagedVlcMediaIdentityKey(currentMedia)
                = this.ManagedVlcMediaIdentityKey(attemptedMedia)
        sameTarget := this.PathsMatch(target.subtitlePath, attemptedTarget.subtitlePath)
            && StrLower(target.sourceKey) = StrLower(attemptedTarget.sourceKey)
        if (!sameIdentity || !sameTarget || attemptedMediaKey = "" || currentMediaKey = ""
            || SubStr(loadKey, 1, StrLen(attemptedMediaKey) + 1) != attemptedMediaKey "|") {
            return false
        }

        ; A guarded fallback is allowed to replace only the playlist-session prefix.
        ; The exact target path/source/content revision captured before the yielding
        ; VLC call must still be current when the result is committed.
        expectedLoadKey := currentMediaKey SubStr(loadKey, StrLen(attemptedMediaKey) + 1)
        currentLoadKey := this.SubtitleLoadKeyForTarget(currentMedia, target)
        if (currentLoadKey = "" || currentLoadKey != expectedLoadKey)
            return false
        if !VlcController.SubtitleTrackExists(loadResult.trackId, 180)
            return false
        ; The exact-track verification above is another synchronous HTTP boundary.
        ; Reconfirm path+currentplid and subtitle bytes before assigning latches.
        if this.ObserveVlcProcessGeneration()
            return false
        if expectedLoadToken && expectedLoadToken != this.vlcSubtitleLoadToken
            return false
        confirmation := VlcController.GetCurrentSessionSnapshot()
        if (!this.IsExactVlcSessionSample(confirmation.media, confirmation.status)
            || confirmation.media.playlistId != loadResult.playlistId
            || this.ManagedVlcMediaIdentityKey(confirmation.media)
                != this.ManagedVlcMediaIdentityKey(currentMedia)
            || this.SubtitleLoadKeyForTarget(confirmation.media, target) != expectedLoadKey) {
            return false
        }
        if this.ObserveVlcProcessGeneration()
            return false
        if expectedLoadToken && expectedLoadToken != this.vlcSubtitleLoadToken
            return false
        currentMedia := confirmation.media

        ; A successful guarded fallback creates a new playlist item for the same
        ; exact file. Adopt only that confirmed replacement so the session poll does
        ; not classify TypeMate's own transaction as another external media switch.
        attemptedPlaylistId := attemptedMedia.HasOwnProp("playlistId") ? attemptedMedia.playlistId : ""
        if (attemptedPlaylistId != "" && attemptedPlaylistId != currentMedia.playlistId) {
            replacementSessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
            if (replacementSessionKey != "") {
                this.vlcLastObservedMediaSessionKey := replacementSessionKey
                this.vlcSessionAdoptionToken += 1
            }
        }

        this.vlcSubtitleLoadKey := currentLoadKey
        this.vlcSubtitleTrackId := loadResult.trackId
        this.vlcSubtitleSoftFailedKey := ""
        this.vlcSubtitleLoadFailedKey := ""
        this.vlcSubtitleLoadPending := false
        this.vlcSubtitleTypingDeferredTick := 0
        return true
    }

    static IsTransientVlcHttpError(err) {
        try return InStr(err.Message, "VLC HTTP недоступен") = 1
        return false
    }

    static ReportSubtitleLoadError(loadKey, subtitlePath, err) {
        now := A_TickCount
        if (loadKey = this.vlcSubtitleLoadErrorKey && now - this.vlcSubtitleLoadErrorTick < 15000)
            return

        this.vlcSubtitleLoadErrorKey := loadKey
        this.vlcSubtitleLoadErrorTick := now
        AppErrorHandler.Report("AppController.TryLoadActiveSubtitleIntoVlc: " subtitlePath, err)
    }

    static EnsureActiveSubtitleLoaded(*) {
        this.ObserveVlcProcessGeneration()
        if VlcController.IsControlBusy()
            return false
        ; Native arrow/seek and CapsLock must not compete with status HTTP during
        ; the bounded control grace. Plain foreground playback remains observable.
        if this.IsVlcUserControlProtected()
            return false

        if ProcessExist("vlc.exe") {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            currentMedia := snapshot.media
            if this.IsExactVlcSessionSample(currentMedia, snapshot.status) {
                if (!this.TrackVlcMediaSessionChange(currentMedia, snapshot.status)
                    && !this.IsTypingWithLinkedVlc()) {
                    this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)
                }
            }
        }

        ; Periodic ensure must not re-enter LoadSubtitle once the latch is set.
        if (this.vlcSubtitleLoadKey != "" && this.vlcSubtitleTrackId != "")
            return true

        return this.ScheduleActiveSubtitleLoad(false)
    }

    static PollVlcMediaSession(*) {
        this.ObserveVlcProcessGeneration()
        if !ProcessExist("vlc.exe")
            return false
        if VlcController.IsControlBusy()
            return false
        if this.IsVlcUserControlProtected()
            return false
        if this.IsVlcMediaSwitchGraceActive() || this.IsVlcMediaSwitchLocked()
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false

        if this.TrackVlcMediaSessionChange(currentMedia, snapshot.status)
            return true

        if this.IsTypingWithLinkedVlc()
            return this.SampleVlcPlaybackWhileTyping(currentMedia, snapshot.status)

        return false
    }

    static SampleVlcPlaybackWhileTyping(currentMedia, status := "") {
        if !this.IsExactVlcSessionSample(currentMedia, status)
            return false
        if !this.IsTrackedVlcMediaSession(currentMedia)
            return false
        if VlcController.IsScheduledSeekPendingFor(currentMedia.path, currentMedia.playlistId)
            return false

        seconds := this.CurrentVlcSecondFromStatus(status)
        if (seconds < 0)
            return false

        mediaPath := currentMedia.path
        if (mediaPath = "" && currentMedia.HasOwnProp("uri"))
            mediaPath := currentMedia.uri
        if (mediaPath = "")
            return false

        job := this.PlaybackPositionJobForVlcMedia(currentMedia)
        existingSecond := IsObject(job)
            ? this.ResolveStoredPlaybackSecond(job, currentMedia)
            : this.ResolveSharedPlaybackSecond(currentMedia)
        sessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
        if this.IsPlaybackCheckpointRegression(seconds, existingSecond) {
            if !this.ObserveStableStartupPlaybackHold(sessionKey, seconds)
                return false
        } else {
            this.ClearStableStartupPlaybackHold()
        }
        this.NoteVlcPlaybackSample(mediaPath, seconds)

        timelineKey := this.LinkedMediaTimelineKey(mediaPath)
        if (timelineKey != "")
            this.UpdateLiveLinkedPlayback(timelineKey, seconds, job, mediaPath)

        sharedKey := this.SharedMediaTimelineKey(mediaPath)
        if (sharedKey = "" || !this.IsValidVlcPlaybackSecond(seconds))
            return false

        if this.RememberSharedPlaybackPosition(sharedKey, seconds, mediaPath, true) {
            return true
        }

        return false
    }

    static TrackVlcMediaSessionChange(currentMedia, status := "", showWindow := true) {
        if !this.IsExactVlcSessionSample(currentMedia, status)
            return false
        if this.IsVlcMediaSwitchGraceActive() || this.IsVlcMediaSwitchLocked()
            return false

        sessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
        if (sessionKey = "")
            return false

        if (sessionKey = this.vlcLastObservedMediaSessionKey)
            return false

        ; Protect the saved position immediately. VLC often reports a transient zero
        ; before the new item's duration/position metadata becomes ready.
        this.BeginVlcMediaSwitchGrace(12000)
        this.FlushObservedVlcPlaybackOnSwitch()
        this.FlushLiveLinkedPlayback()
        this.ClearLiveLinkedPlaybackContext()
        VlcController.CancelScheduledSeek()
        VlcController.InvalidateMediaCache()
        this.vlcLastObservedMediaSessionKey := sessionKey
        this.vlcPreparedMediaIdentityKey := ""
        if showWindow
            this.ShowAdoptedVlcMediaWindow(currentMedia)
        ; Write sibling .srt immediately (file IO only); HTTP soft-load may wait if dashboard is open.
        try this.EnsureActiveSubtitleSidecarFiles(currentMedia)
        try this.ScheduleActiveSubtitleLoad(true)
        this.ScheduleLinkedTimelineRestore(currentMedia, status)
        return true
    }

    static ScheduleVlcMediaSessionAdoption(mediaPath, expectedPlaylistId := "", previousPlaylistId := "",
        startupSecond := -1) {
        if (mediaPath = "")
            return false

        this.vlcSessionAdoptionToken += 1
        token := this.vlcSessionAdoptionToken
        for delay in [250, 700, 1500, 3000, 5000]
            SetTimer(ObjBindMethod(this, "TryAdoptVlcMediaSession", token, mediaPath, expectedPlaylistId,
                previousPlaylistId, startupSecond), -delay)
        return true
    }

    static TryAdoptVlcMediaSession(token, mediaPath, expectedPlaylistId := "", previousPlaylistId := "",
        startupSecond := -1, *) {
        if this.ObserveVlcProcessGeneration() {
            ; A shell launch commonly schedules adoption before the new vlc.exe PID
            ; exists. Reset invalidates the old token, so re-arm only the path-bound
            ; launch form (no process-local expected id) under the new generation.
            if (expectedPlaylistId = "" && ProcessExist("vlc.exe"))
                return this.ScheduleVlcMediaSessionAdoption(mediaPath, "", "", startupSecond)
            return false
        }
        if (token != this.vlcSessionAdoptionToken || !ProcessExist("vlc.exe"))
            return false

        VlcController.InvalidateMediaCache()
        snapshot := VlcController.GetCurrentSessionSnapshot()
        if this.ObserveVlcProcessGeneration() {
            if (expectedPlaylistId = "" && ProcessExist("vlc.exe"))
                return this.ScheduleVlcMediaSessionAdoption(mediaPath, "", "", startupSecond)
            return false
        }
        if (token != this.vlcSessionAdoptionToken)
            return false
        currentMedia := snapshot.media
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false
        if (currentMedia.path = "" || !this.PathsMatch(currentMedia.path, mediaPath)) {
            if (expectedPlaylistId != "" && currentMedia.path != "")
                this.CancelVlcSessionBoundActions(token)
            return false
        }
        ; currentplid is the session boundary. Waiting for it prevents a later poll from
        ; treating TypeMate's own open as a second, external media switch.
        if (currentMedia.playlistId = "")
            return false
        if (expectedPlaylistId != "" && currentMedia.playlistId != expectedPlaylistId) {
            this.CancelVlcSessionBoundActions(token)
            return false
        }
        if (expectedPlaylistId = "" && previousPlaylistId != ""
            && currentMedia.playlistId = previousPlaylistId) {
            return false
        }

        sessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
        if (sessionKey = "")
            return false
        if this.ObserveVlcProcessGeneration() || token != this.vlcSessionAdoptionToken
            return false

        if startupSecond > this.vlcPlaybackPositionRestoreDriftSeconds {
            timeline := VlcController.PlaybackTimelineSnapshotFromSession(currentMedia, snapshot.status)
            if !IsObject(timeline) || timeline.playbackSecond < 0
                return false
            ; VLC 3 can ignore :start-time on a fresh paused input. Seek only
            ; while that exact item is still paused at the transient beginning.
            if (timeline.playbackState = "paused"
                && this.IsTransientStartupPlaybackSecond(timeline.playbackSecond)
                && !VlcController.ScheduleSeekToSecond(mediaPath, startupSecond, true, false,
                    currentMedia.playlistId, "", timeline)) {
                return false
            }
        }

        newlyObserved := sessionKey != this.vlcLastObservedMediaSessionKey
        this.vlcLastObservedMediaSessionKey := sessionKey
        if newlyObserved
            this.ShowAdoptedVlcMediaWindow(currentMedia)
        this.MarkManagedVlcMediaPrepared(currentMedia)
        this.vlcSessionAdoptionToken += 1
        this.ScheduleActiveSubtitleLoad(true)
        return true
    }

    static CancelVlcSessionBoundActions(adoptionToken := 0) {
        if adoptionToken && adoptionToken != this.vlcSessionAdoptionToken
            return false

        this.vlcSessionAdoptionToken += 1
        this.vlcMediaSwitchToken += 1
        VlcController.CancelScheduledSeek()
        return true
    }

    static EnsureActiveSubtitleSidecarFiles(currentMedia := "") {
        if !IsObject(currentMedia) {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            currentMedia := snapshot.media
            if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
                return false
        }
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false

        job := this.SubtitleJobForVlcMedia(currentMedia)
        if !IsObject(job)
            return false

        subtitlePath := JobManager.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return false

        if (currentMedia.path != "" && FileExist(currentMedia.path))
            try JobManager.SyncSubtitleSidecarForMedia(job, currentMedia.path, subtitlePath)

        try JobManager.SyncSubtitleSidecars(job, subtitlePath)
        return true
    }

    static ScheduleLinkedTimelineRestore(currentMedia := "", status := "") {
        if !IsObject(currentMedia) || !IsObject(status) {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            liveMedia := snapshot.media
            if !this.IsExactVlcSessionSample(liveMedia, snapshot.status)
                return false
            if IsObject(currentMedia) {
                if (this.ManagedVlcMediaIdentityKey(currentMedia) != this.ManagedVlcMediaIdentityKey(liveMedia)
                    || currentMedia.playlistId != liveMedia.playlistId) {
                    return false
                }
            }
            currentMedia := liveMedia
            status := snapshot.status
        }

        mediaPath := currentMedia.path
        expectedPlaylistId := currentMedia.playlistId
        baselineSecond := this.CurrentVlcSecondFromStatus(status)
        baselineState := this.CurrentVlcPlaybackState(status)
        if (mediaPath = "" || expectedPlaylistId = "") {
            return false
        }

        ; Exact path/currentplid can become visible before VLC exposes an active
        ; position/state. Bound retries capture the first coherent baseline instead
        ; of permanently adopting a transient startup zero.
        if (baselineSecond < 0 || (!baselineState.isPlaying && !baselineState.isPaused)) {
            baselineSecond := -1
            baselineState := { state: "", isPlaying: false, isPaused: false }
        }

        this.BeginVlcMediaSwitchGrace(22000)
        this.vlcTimelineRestoreToken += 1
        token := this.vlcTimelineRestoreToken
        scheduledTick := A_TickCount
        for delay in [250, 700, 1500, 3000, 5500, 9000, 13000, 18000]
            SetTimer(ObjBindMethod(this, "TryRestoreLinkedTimeline", token, mediaPath,
                expectedPlaylistId, baselineSecond, baselineState.state, scheduledTick), -delay)
        return true
    }

    static RestoreVlcSessionPositionIfNeeded(*) {
        return this.ScheduleLinkedTimelineRestore()
    }

    static TryRestoreLinkedTimeline(token, mediaPath, expectedPlaylistId, baselineSecond,
        baselineState, scheduledTick, *) {
        if this.ObserveVlcProcessGeneration()
            return false
        if (token != this.vlcTimelineRestoreToken)
            return false
        if !ProcessExist("vlc.exe")
            return false
        snapshot := VlcController.GetCurrentSessionSnapshot()
        if this.ObserveVlcProcessGeneration() || token != this.vlcTimelineRestoreToken
            return false
        currentMedia := snapshot.media
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false
        if (currentMedia.path = "" || !this.PathsMatch(currentMedia.path, mediaPath)
            || currentMedia.playlistId != expectedPlaylistId) {
            if (token = this.vlcTimelineRestoreToken && currentMedia.playlistId != "") {
                this.vlcTimelineRestoreToken += 1
                this.vlcMediaSwitchSuppressRememberUntil := 0
            }
            return false
        }

        currentSecond := this.CurrentVlcSecondFromStatus(snapshot.status)
        currentState := this.CurrentVlcPlaybackState(snapshot.status)
        if (currentSecond < 0 || (!currentState.isPlaying && !currentState.isPaused))
            return false

        ; The first exact path/currentplid sample may still be opening. Once VLC
        ; exposes a coherent timeline, start a fresh bound generation from it.
        if (baselineSecond < 0 || (baselineState != "playing" && baselineState != "paused"))
            return this.ScheduleLinkedTimelineRestore(currentMedia, snapshot.status)

        if this.IsManagedVlcMediaPrepared(currentMedia) {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return true
        }

        mediaPath := currentMedia.path
        if (mediaPath != "" && this.ShouldSuppressPlaybackChoiceForPath(mediaPath)) {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return this.MarkManagedVlcMediaPrepared(currentMedia)
        }

        ; Native VLC controls do not increment our tokens. Detect any state change or
        ; non-natural position jump since scheduling and let the user own the item.
        elapsedSeconds := Max(0, (A_TickCount - scheduledTick) / 1000)
        userChangedTimeline := false
        if (baselineState = "playing") {
            expectedSecond := baselineSecond + elapsedSeconds
            userChangedTimeline := !currentState.isPlaying || Abs(currentSecond - expectedSecond) > 1.5
        } else if (baselineState = "paused") {
            userChangedTimeline := !currentState.isPaused || Abs(currentSecond - baselineSecond) > 1.0
        }
        if userChangedTimeline {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return this.MarkManagedVlcMediaPrepared(currentMedia)
        }

        job := this.PlaybackPositionJobForVlcMedia(currentMedia)

        targetSecond := IsObject(job)
            ? this.ResolveStoredPlaybackSecond(job, currentMedia)
            : this.ResolveSharedPlaybackSecond(currentMedia)
        if !this.IsValidVlcPlaybackSecond(targetSecond) {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return this.MarkManagedVlcMediaPrepared(currentMedia)
        }

        if (mediaPath = "")
            return false
        if !this.ShouldRestoreVlcPlaybackSecond(targetSecond) {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return this.MarkManagedVlcMediaPrepared(currentMedia)
        }

        if (currentSecond >= 0 && Abs(currentSecond - targetSecond) <= this.vlcPlaybackPositionRestoreDriftSeconds) {
            this.vlcTimelineRestoreToken += 1
            this.vlcMediaSwitchSuppressRememberUntil := 0
            return this.MarkManagedVlcMediaPrepared(currentMedia)
        }

        if (token != this.vlcTimelineRestoreToken || this.ObserveVlcProcessGeneration())
            return false
        timelinePrecondition := VlcController.PlaybackTimelineSnapshotFromSession(
            currentMedia,
            snapshot.status
        )
        scheduled := VlcController.ScheduleSeekToSecond(
            mediaPath,
            targetSecond,
            !currentState.isPlaying,
            currentState.isPlaying,
            currentMedia.playlistId,
            "",
            timelinePrecondition
        )
        if !scheduled
            return false
        this.vlcTimelineRestoreToken += 1
        this.vlcMediaSwitchSuppressRememberUntil := 0
        return this.MarkManagedVlcMediaPrepared(currentMedia)
    }

    static NoteVlcPlaybackSample(mediaPath, seconds) {
        if (mediaPath = "" || seconds < 0)
            return false

        seconds := this.NormalizePlaybackSecond(seconds)
        if (seconds < 0)
            return false

        this.vlcLastObservedSecond := seconds
        this.vlcLastObservedPath := mediaPath
        if (this.PathKey(mediaPath) != this.vlcRecoveryMarkedPath && AppUtil.IsMediaFile(mediaPath)
            && FileExist(mediaPath) && AppUtil.WriteTextAtomic(this.VlcRecoveryMediaPath(), mediaPath, "UTF-8-RAW", 1, true)) {
            this.vlcRecoveryMarkedPath := this.PathKey(mediaPath)
        }
        return true
    }

    static VlcRecoveryMediaPath() {
        return AppPaths.UserDataFile("vlc-open.txt")
    }

    static ClearVlcRecoveryMedia() {
        this.vlcRecoveryMarkedPath := ""
        path := this.VlcRecoveryMediaPath()
        if FileExist(path)
            try FileDelete(path)
    }

    static RestoreVlcAfterWindowsStartup() {
        if this.VlcProcessIdForWindow() || !FileExist(this.VlcRecoveryMediaPath())
            return false

        mediaPath := Trim(FileRead(this.VlcRecoveryMediaPath(), "UTF-8"), " " Chr(9) Chr(10) Chr(13))
        if !AppUtil.IsMediaFile(mediaPath) || !FileExist(mediaPath) {
            this.ClearVlcRecoveryMedia()
            return false
        }

        SplitPath(mediaPath, &fileName)
        startSecond := this.ResolvePlaybackStartSecond({
            name: fileName, fileName: fileName, path: mediaPath, uri: "", playlistId: ""
        })
        if !this.IsValidVlcPlaybackSecond(startSecond)
            return false

        subtitlePath := this.VlcSubtitlePathForMedia(mediaPath)
        if this.VlcProcessIdForWindow()
            return false
        if !this.LaunchVlcMedia(mediaPath, startSecond, subtitlePath, true)
            return false

        this.ScheduleVlcMediaSessionAdoption(mediaPath, "", "", startSecond)
        return true
    }

    static FlushObservedVlcPlaybackOnSwitch() {
        if !this.IsValidVlcPlaybackSecond(this.vlcLastObservedSecond) || this.vlcLastObservedPath = ""
            return false

        sharedKey := this.SharedMediaTimelineKey(this.vlcLastObservedPath)
        if (sharedKey = "")
            return false

        return this.SetSharedMediaPlaybackPosition(sharedKey, this.vlcLastObservedSecond, this.vlcLastObservedPath)
    }

    static BeginPipelineTracking(jobId) {
        if !JobManager.IsValidJobId(jobId)
            return false

        this.AnchorPipelineVlcPlayback(jobId)
        return true
    }

    static AnchorPipelineVlcPlayback(jobId) {
        if !JobManager.IsValidJobId(jobId) || !ProcessExist("vlc.exe")
            return false

        job := JobManager.JobById(jobId)
        if !IsObject(job)
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false

        if !this.JobMatchesVlcMedia(job, currentMedia)
            return false

        second := this.CurrentVlcSecondFromStatus(snapshot.status)
        if (second < 0)
            second := this.ResolveStoredPlaybackSecond(job, currentMedia)
        if !this.IsValidVlcPlaybackSecond(second)
            return false

        this.vlcPipelineAnchorJobId := jobId
        this.vlcPipelineAnchorSecond := second
        this.RememberJobPlaybackPositionIfUseful(job, second, currentMedia, true)
        return true
    }

    static PipelineAnchoredPlaybackSecond(job) {
        jobId := IsObject(job) ? job.id : job
        if !JobManager.IsValidJobId(jobId) || jobId != this.vlcPipelineAnchorJobId
            return -1

        second := this.NormalizePlaybackSecond(this.vlcPipelineAnchorSecond)

        return this.IsValidVlcPlaybackSecond(second) ? second : -1
    }

    static TickVlcPlaybackPosition(*) {
        if !ProcessExist("vlc.exe")
            return false
        if VlcController.IsControlBusy()
            return false
        if this.IsVlcUserControlProtected()
            return false
        if this.IsVlcMediaSwitchGraceActive() || this.IsVlcMediaSwitchLocked()
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false
        if this.TrackVlcMediaSessionChange(currentMedia, snapshot.status)
            return true

        if this.IsTypingWithLinkedVlc()
            return this.SampleVlcPlaybackWhileTyping(currentMedia, snapshot.status)

        return this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)
    }

    static CompletePipelineSession(*) {
        return true
    }

    static ShouldRestoreVlcPlaybackSecond(seconds) {
        return this.IsValidVlcPlaybackSecond(seconds)
    }

    static IsValidVlcPlaybackSecond(seconds) {
        return this.NormalizePlaybackSecond(seconds) >= 0
    }

    static IsTransientStartupPlaybackSecond(seconds) {
        seconds := this.NormalizePlaybackSecond(seconds)
        return seconds >= 0 && seconds < this.vlcTransientStartupPlaybackSeconds
    }

    static IsMeaningfulStoredPlaybackSecond(seconds) {
        seconds := this.NormalizePlaybackSecond(seconds)
        return seconds >= this.vlcMeaningfulPlaybackSeconds
    }

    static ClearStableStartupPlaybackHold() {
        this.vlcStableStartupSessionKey := ""
        this.vlcStableStartupSinceTick := 0
        return true
    }

    static ObserveStableStartupPlaybackHold(sessionKey, seconds) {
        if (sessionKey = "" || !this.IsTransientStartupPlaybackSecond(seconds)) {
            this.ClearStableStartupPlaybackHold()
            return false
        }

        if (sessionKey != this.vlcStableStartupSessionKey) {
            this.vlcStableStartupSessionKey := sessionKey
            this.vlcStableStartupSinceTick := A_TickCount
            return false
        }

        return (A_TickCount - this.vlcStableStartupSinceTick) >= this.vlcStableStartupHoldMs
    }

    static IsPlaybackCheckpointRegression(newSeconds, existingSeconds) {
        newSeconds := this.NormalizePlaybackSecond(newSeconds)
        existingSeconds := this.NormalizePlaybackSecond(existingSeconds)
        if !this.IsTransientStartupPlaybackSecond(newSeconds)
            return false
        if !this.IsMeaningfulStoredPlaybackSecond(existingSeconds)
            return false
        return (existingSeconds - newSeconds) >= 3
    }

    static NormalizePlaybackSecond(seconds) {
        try seconds := seconds + 0
        catch
            return -1
        return seconds >= 0 ? Round(seconds, 3) : -1
    }

    static IsManagedVlcMediaPrepared(currentMedia) {
        identityKey := this.ManagedVlcMediaIdentityKey(currentMedia)
        return identityKey != "" && identityKey = this.vlcPreparedMediaIdentityKey
    }

    static JobHasVlcSubtitle(job) {
        return IsObject(job) && JobManager.SubtitlePathForJob(job) != ""
    }

    static MarkManagedVlcMediaPrepared(currentMedia) {
        identityKey := this.ManagedVlcMediaIdentityKey(currentMedia)
        if (identityKey = "")
            return false

        this.vlcPreparedMediaIdentityKey := identityKey
        return true
    }

    static HandleMediaLaunch(mediaPath, startSecond := -1, *) {
        try {
            mediaPath := this.LaunchArgumentMediaPath(mediaPath)
            if (mediaPath = "")
                return false

            if this.OpenVlcPlaybackChoice(mediaPath, "", false, false, startSecond)
                return true
            NotificationCenter.Show("VLC", "Не удалось открыть запись. Проверьте, что VLC установлен.", "error")
            return false
        } catch as err {
            AppErrorHandler.Report("AppController.HandleMediaLaunch", err)
            return false
        }
    }

    static OpenJobInVSCode(jobId, resumePlayback := false) {
        job := JobManager.JobById(jobId)
        if !IsObject(job) || JobManager.SubtitlePathForJob(job) = ""
            return { ok: false, message: "Выберите запись с готовой расшифровкой." }

        editor := VSCodeExtensionSetup.FindStableVSCode()
        if !editor.found
            return { ok: false, message: "Microsoft VS Code не найден. Установите его и повторите." }

        try {
            path := JobManager.WorkingTranscriptPath(job)
            if (path = "")
                return { ok: false, message: "Не удалось подготовить ваш текст для этой записи." }
            if resumePlayback {
                mediaPath := JobManager.JobPlaybackPath(job)
                try opened := this.OpenVlcPlaybackChoice(mediaPath, this.VlcSubtitlePathForJob(job, mediaPath), false, true)
                catch as err
                    return { ok: false, message: "Не удалось открыть запись в VLC. " err.Message }
                if !opened
                    return { ok: false, message: "Файл записи недоступен. Текст можно открыть через меню карточки." }
            }
            duration := JobManager.JobMediaDuration(job.id)
            if (duration > 0)
                TranscriptMediaDuration.Remember(path, duration, job.mediaPath)
            VSCodeExtensionSetup.OpenTranscript(path, editor)
        } catch as err {
            return { ok: false, message: "Не удалось открыть VS Code: " err.Message }
        }
        if (JobManager.activeJobId != jobId)
            JobManager.SetActiveJob(jobId)
        try Dashboard.Hide(true)
        return { ok: true, message: resumePlayback ? "Текст открыт, запись в VLC на паузе." : "Ваш текст открыт в VS Code." }
    }

    static OpenJobMediaInVlc(jobId, forceSubtitle := false) {
        job := JobManager.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не найден." }

        mediaPath := JobManager.JobPlaybackPath(job)
        if (mediaPath = "" || !FileExist(mediaPath))
            return { ok: false, message: "Медиафайл не найден в папке работы." }

        subtitlePath := this.VlcSubtitlePathForJob(job, mediaPath)
        if forceSubtitle && (subtitlePath = "" || !FileExist(subtitlePath))
            return { ok: false, message: "Готовый файл субтитров для этой записи не найден." }

        try {
            if !this.OpenVlcPlaybackChoice(mediaPath, subtitlePath, forceSubtitle)
                throw Error("VLC не принял медиафайл.")
        } catch as err {
            return { ok: false, message: "Не удалось открыть VLC: " err.Message }
        }

        try Dashboard.Hide(true)
        if forceSubtitle {
            try NotificationCenter.Show(
                "VLC: субтитры привязаны",
                job.name,
                "success",
                3600
            )
            return { ok: true, message: "VLC открыт с точным файлом субтитров." }
        }
        return {
            ok: true,
            message: subtitlePath != ""
                ? "Медиафайл открыт в VLC с субтитрами."
                : "Медиафайл открыт в VLC."
        }
    }

    static ResolveVlcSwitchSecond(job, currentMedia := "", status := "") {
        if !IsObject(job)
            return -1

        liveMedia := currentMedia
        liveStatus := status
        if !IsObject(liveStatus) {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            liveMedia := snapshot.media
            liveStatus := snapshot.status
        }

        if IsObject(liveMedia) && this.JobMatchesVlcMedia(job, liveMedia) {
            liveSecond := this.CurrentVlcSecondFromStatus(liveStatus)
            if (liveSecond >= 0) {
                liveSecond := this.NormalizePlaybackSecond(liveSecond)
                this.RememberJobPlaybackPositionIfUseful(job, liveSecond, liveMedia, true)
                return liveSecond
            }
        }

        storedSecond := this.ResolveStoredPlaybackSecond(job, currentMedia)
        if (storedSecond >= 0)
            return this.NormalizePlaybackSecond(storedSecond)

        return this.PipelineAnchoredPlaybackSecond(job)
    }

    static RestoreEnhancedPlaybackPosition(job, currentMedia, targetSecond, shouldResume := true) {
        if !IsObject(job) || !IsObject(currentMedia)
            return false

        mediaPath := currentMedia.path
        expectedPlaylistId := currentMedia.playlistId
        if (mediaPath = "" || expectedPlaylistId = "" || !this.IsValidVlcPlaybackSecond(targetSecond))
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        liveMedia := snapshot.media
        if (!this.IsExactVlcSessionSample(liveMedia, snapshot.status)
            || liveMedia.path = "" || !this.PathsMatch(liveMedia.path, mediaPath)
            || liveMedia.playlistId != expectedPlaylistId) {
            return false
        }

        currentSecond := this.CurrentVlcSecondFromStatus(snapshot.status)
        if (currentSecond >= 0 && Abs(currentSecond - targetSecond) <= this.vlcPlaybackPositionRestoreDriftSeconds) {
            return VlcController.SetPlaybackState(shouldResume, snapshot.status)
        }

        timelinePrecondition := VlcController.PlaybackTimelineSnapshotFromSession(
            liveMedia,
            snapshot.status
        )
        return VlcController.ScheduleSeekToSecond(
            mediaPath,
            targetSecond,
            !shouldResume,
            shouldResume,
            expectedPlaylistId,
            "",
            timelinePrecondition
        )
    }

    static SwitchJobToEnhancedPlayback(job, requireCurrentMediaMatch := true) {
        if !IsObject(job) || !VlcBehaviorSettings.IsAutoSwitchEnhancedPlaybackEnabled()
            return false

        this.ObserveVlcProcessGeneration()
        if !ProcessExist("vlc.exe")
            return false

        playbackPath := JobManager.VlcEnhancedPlaybackPath(job)
        if (playbackPath = "" || !VlcController.WaitForMediaFileReady(playbackPath))
            return false
        this.ObserveVlcProcessGeneration()
        if !ProcessExist("vlc.exe")
            return false
        ; A subtitle fallback may already have an accepted in_play whose new
        ; currentplid has not surfaced yet. Do not race it with enhanced in_play.
        if VlcController.IsSubtitleFallbackTimelineActive()
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false

        if requireCurrentMediaMatch && !this.JobOriginalMediaMatchesVlcMedia(job, currentMedia)
            return false
        if (this.IsVlcMediaSwitchGraceActive()
            || VlcController.IsScheduledSeekPendingFor(currentMedia.path, currentMedia.playlistId)) {
            return false
        }

        switchSecond := this.ResolveVlcSwitchSecond(job, currentMedia, snapshot.status)
        state := this.CurrentVlcPlaybackState(snapshot.status)
        if !this.ShouldRestoreVlcPlaybackSecond(switchSecond)
            return false
        if !state.isPlaying && !state.isPaused
            return false
        shouldResume := state.isPlaying

        if this.JobAlreadyOnEnhancedPlayback(job, currentMedia) {
            return this.RestoreEnhancedPlaybackPosition(job, currentMedia, switchSecond, shouldResume)
        }

        if (currentMedia.path != "" && this.PathsMatch(currentMedia.path, playbackPath)) {
            return this.RestoreEnhancedPlaybackPosition(job, currentMedia, switchSecond, shouldResume)
        }

        if this.IsVlcMediaSwitchLocked(job.id)
            return false

        this.vlcPreparedMediaIdentityKey := ""
        ; A prior open may still have adoption polls queued for up to five seconds.
        ; Invalidate them before this transaction owns the media/switch generation;
        ; otherwise an old poll can cancel this switch and its bound seek.
        this.vlcSessionAdoptionToken += 1
        this.BeginVlcMediaSwitchLock(job.id, 20000)
        this.CancelActiveSubtitleLoad(false)

        ; Allocate ownership before the first yielding HTTP boundary. A hotkey that
        ; cancels this generation during capture must not be followed by a new token.
        this.vlcMediaSwitchToken += 1
        switchProcessId := this.vlcProcessId
        switchGeneration := this.vlcMediaSwitchToken

        ; Rebind T and play/pause after every readiness/INI operation. OpenMedia
        ; validates this same source snapshot again immediately before in_play.
        sourcePrecondition := VlcController.CapturePlaybackPositionSnapshot(
            VlcController.subtitleTrackProbeTimeoutMs
        )
        processChanged := this.ObserveVlcProcessGeneration()
        if (processChanged
            || switchProcessId = 0
            || switchProcessId != this.vlcProcessId
            || switchGeneration != this.vlcMediaSwitchToken
            || !this.IsVlcMediaSwitchLocked(job.id)) {
            this.ReleaseVlcMediaSwitchLock(job.id)
            return false
        }
        currentMediaKey := VlcController.MediaIdentityKey(currentMedia.path)
        if (sourcePrecondition.mediaKey = ""
            || sourcePrecondition.mediaKey != currentMediaKey
            || sourcePrecondition.playlistId != currentMedia.playlistId
            || sourcePrecondition.playbackSecond < 0
            || (sourcePrecondition.playbackState != "playing"
                && sourcePrecondition.playbackState != "paused")) {
            this.ReleaseVlcMediaSwitchLock(job.id)
            return false
        }
        switchSecond := this.NormalizePlaybackSecond(sourcePrecondition.playbackSecond)
        shouldResume := sourcePrecondition.playbackState = "playing"
        switchTimecode := VlcController.FormatTimecode(switchSecond)
        switchGuard := ObjBindMethod(
            this,
            "IsVlcMediaSwitchOperationCurrent",
            job.id,
            switchProcessId,
            switchGeneration
        )

        openedMedia := ""
        try openedMedia := VlcController.OpenMedia(
            playbackPath,
            switchSecond,
            true,
            shouldResume,
            sourcePrecondition,
            switchGuard
        )
        catch {
        }

        processChanged := this.ObserveVlcProcessGeneration()
        if (processChanged
            || switchProcessId = 0
            || switchProcessId != this.vlcProcessId
            || switchGeneration != this.vlcMediaSwitchToken) {
            this.ReleaseVlcMediaSwitchLock(job.id)
            return false
        }

        if !IsObject(openedMedia) || openedMedia.playlistId = "" {
            this.ReleaseVlcMediaSwitchLock(job.id)
            return false
        }
        handoffTimeline := openedMedia.HasOwnProp("timeline") ? openedMedia.timeline : ""

        ; OpenMedia yields while VLC answers HTTP. The user can switch playlist
        ; items in that interval without changing the VLC PID, so bind the commit
        ; to a fresh exact path + currentplid observation.
        confirmation := VlcController.GetCurrentSessionSnapshot()
        processChanged := this.ObserveVlcProcessGeneration()
        if (processChanged
            || switchProcessId != this.vlcProcessId
            || switchGeneration != this.vlcMediaSwitchToken
            || !this.IsExactVlcSessionSample(confirmation.media, confirmation.status)
            || confirmation.media.playlistId != openedMedia.playlistId
            || confirmation.media.path = ""
            || !this.PathsMatch(confirmation.media.path, playbackPath)) {
            this.ReleaseVlcMediaSwitchLock(job.id)
            return false
        }
        openedMedia := confirmation.media
        liveTimeline := VlcController.PlaybackTimelineSnapshotFromSession(
            confirmation.media,
            confirmation.status
        )
        activeHandoffTimeline := VlcController.SubtitleFallbackLogicalTimeline()
        if IsObject(activeHandoffTimeline)
            committedTimeline := activeHandoffTimeline
        else if (VlcController.IsSubtitleFallbackTimelineActive()
            && IsObject(handoffTimeline))
            committedTimeline := VlcController.PlaybackPositionSnapshotAtTick(handoffTimeline)
        else
            committedTimeline := liveTimeline
        if (IsObject(committedTimeline) && committedTimeline.playbackSecond >= 0) {
            switchSecond := this.NormalizePlaybackSecond(committedTimeline.playbackSecond)
            shouldResume := committedTimeline.playbackState = "playing"
            switchTimecode := VlcController.FormatTimecode(switchSecond)
        }

        this.vlcSubtitleLoadKey := ""
        this.vlcSubtitleTrackId := ""
        this.vlcSubtitleFallbackPending := false
        this.vlcSubtitleLoadGenerationAllowsFallback := false
        this.vlcSubtitleLoadPending := false
        this.vlcSubtitleTypingDeferredTick := 0
        this.vlcSubtitleSoftFailedKey := ""
        this.vlcSubtitleLoadFailedKey := ""
        JobManager.SetJobVlcPlaybackPosition(job.id, switchSecond, playbackPath)
        this.MarkManagedVlcMediaPrepared(openedMedia)
        this.vlcLastObservedMediaSessionKey := this.ManagedVlcMediaSessionKey(openedMedia)
        this.vlcSessionAdoptionToken += 1
        this.ScheduleActiveSubtitleLoad(true)
        this.ReleaseVlcMediaSwitchLock(job.id)
        this.vlcLastSwitchTimecode := switchTimecode
        return true
    }

    static BeginVlcMediaSwitchGrace(durationMs := 5000) {
        this.vlcMediaSwitchSuppressRememberUntil := A_TickCount + Max(1000, durationMs)
    }

    static BeginVlcMediaSwitchLock(jobId, durationMs := 15000) {
        this.vlcMediaSwitchLockJobId := JobManager.IsValidJobId(jobId) ? jobId : ""
        this.vlcMediaSwitchLockUntil := A_TickCount + Max(3000, durationMs)
        this.BeginVlcMediaSwitchGrace(durationMs)
        return true
    }

    static ReleaseVlcMediaSwitchLock(jobId := "") {
        if (jobId != "" && jobId != this.vlcMediaSwitchLockJobId)
            return false

        this.vlcMediaSwitchLockJobId := ""
        this.vlcMediaSwitchLockUntil := 0
        this.vlcMediaSwitchSuppressRememberUntil := 0
        return true
    }

    static IsVlcMediaSwitchLocked(jobId := "") {
        if A_TickCount >= this.vlcMediaSwitchLockUntil
            return false
        if (jobId != "" && jobId != this.vlcMediaSwitchLockJobId)
            return false
        return this.vlcMediaSwitchLockJobId != ""
    }

    static IsVlcMediaSwitchOperationCurrent(jobId, processId, generation) {
        return processId != 0
            && processId = this.vlcProcessId
            && processId = ProcessExist("vlc.exe")
            && generation = this.vlcMediaSwitchToken
            && this.IsVlcMediaSwitchLocked(jobId)
    }

    static IsVlcMediaSwitchGraceActive() {
        return A_TickCount < this.vlcMediaSwitchSuppressRememberUntil
    }

    static JobAlreadyOnEnhancedPlayback(job, currentMedia) {
        if !IsObject(job)
            return false

        for mediaPath in [
            JobManager.VlcEnhancedPlaybackPath(job),
            JobManager.EnhancedPlaybackPath(job),
            JobManager.DesktopEnhancedPath(job),
        ] {
            if (mediaPath = "" || !FileExist(mediaPath))
                continue
            if IsObject(currentMedia) && currentMedia.path != "" && this.PathsMatch(currentMedia.path, mediaPath)
                return true
        }

        return false
    }

    static FinalizePipelineVlcPlayback(job) {
        if !IsObject(job) || !ProcessExist("vlc.exe")
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false

        if !this.JobMatchesVlcMedia(job, currentMedia)
            return false

        this.RememberVlcPlaybackPosition(currentMedia, false, snapshot.status)

        playbackPath := JobManager.VlcEnhancedPlaybackPath(job)
        if (playbackPath != "" && VlcController.WaitForMediaFileReady(playbackPath, 5000)) {
            ; File readiness polling yields for several seconds. Rebind every action
            ; below to the exact media/playlist/state that is current now.
            snapshot := VlcController.GetCurrentSessionSnapshot()
            currentMedia := snapshot.media
            if (!this.IsExactVlcSessionSample(currentMedia, snapshot.status)
                || !this.JobMatchesVlcMedia(job, currentMedia)) {
                return false
            }

            if this.PathsMatch(currentMedia.path, playbackPath) {
                switchSecond := this.ResolveVlcSwitchSecond(job, currentMedia, snapshot.status)
                state := this.CurrentVlcPlaybackState(snapshot.status)
                if !this.RestoreEnhancedPlaybackPosition(job, currentMedia, switchSecond, state.isPlaying)
                    return false
                this.ClearPipelineVlcPlaybackFinalize(job.id)
                this.ScheduleActiveSubtitleLoad()
                return true
            }

            if this.SwitchJobToEnhancedPlayback(job, true) {
                this.ClearPipelineVlcPlaybackFinalize(job.id)
                notifyDetail := JobManager.FileName(playbackPath)
                if (this.vlcLastSwitchTimecode != "")
                    notifyDetail := this.vlcLastSwitchTimecode " · " notifyDetail
                TypeMateNotificationShow("VLC: улучшенный звук", notifyDetail, "success", 3600)
                return true
            }
            return false
        }

        this.ScheduleActiveSubtitleLoad()
        return true
    }

    static SchedulePipelineVlcPlaybackFinalize(jobId) {
        if !JobManager.IsValidJobId(jobId)
            return false

        this.vlcPipelineFinalizeJobId := jobId
        this.vlcPipelineFinalizeToken += 1
        token := this.vlcPipelineFinalizeToken
        for delay in [0, 2000, 8000, 30000]
            SetTimer(ObjBindMethod(this, "TryFinalizePipelineVlcPlayback", jobId, token), -delay)

        return true
    }

    static TryFinalizePipelineVlcPlayback(jobId, token := 0, *) {
        if token && token != this.vlcPipelineFinalizeToken
            return false
        if (jobId != this.vlcPipelineFinalizeJobId)
            return false
        if this.IsVlcMediaSwitchLocked(jobId)
            return false

        job := JobManager.JobById(jobId)
        if !IsObject(job)
            return false

        return this.FinalizePipelineVlcPlayback(job)
    }

    static ClearPipelineVlcPlaybackFinalize(jobId := "") {
        if (jobId != "" && jobId != this.vlcPipelineFinalizeJobId)
            return false

        this.vlcPipelineFinalizeJobId := ""
        this.vlcPipelineFinalizeToken += 1
        return true
    }

    static NeedsPipelineVlcSwitch(job) {
        if !IsObject(job) || !ProcessExist("vlc.exe")
            return false
        if !VlcBehaviorSettings.IsAutoSwitchEnhancedPlaybackEnabled()
            return false

        playbackPath := JobManager.PreferredVlcEnhancedPlaybackPath(job)
        if (playbackPath = "" || !FileExist(playbackPath))
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if !this.IsExactVlcSessionSample(currentMedia, snapshot.status)
            return false

        if !this.JobMatchesVlcMedia(job, currentMedia)
            return false

        return !this.PathsMatch(currentMedia.path, playbackPath)
    }

    static PlaybackPositionJobForVlcMedia(currentMedia) {
        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return ""

        return this.UniqueJobForVlcMedia(currentMedia)
    }

    static LaunchPlaybackStartSecond(currentMedia, job := "") {
        return this.ResolvePlaybackStartSecond(currentMedia, job)
    }

    static ResolveSharedPlaybackSecond(currentMedia := "", job := "") {
        mediaPath := ""
        if IsObject(currentMedia) {
            try mediaPath := currentMedia.path
            if (mediaPath = "" && currentMedia.HasOwnProp("uri"))
                mediaPath := currentMedia.uri
        }

        sharedKey := this.SharedMediaTimelineKey(mediaPath)
        if (sharedKey = "" && IsObject(job))
            sharedKey := this.SharedMediaTimelineKey(job.sourcePath != "" ? job.sourcePath : job.mediaPath)
        if (sharedKey = "")
            return -1

        if (sharedKey = this.vlcLiveLinkedSharedKey && this.IsValidVlcPlaybackSecond(this.vlcLiveLinkedSecond))
            return this.vlcLiveLinkedSecond

        snapshot := this.SharedMediaPlaybackSnapshot(sharedKey)
        if this.IsValidVlcPlaybackSecond(snapshot.second)
            return snapshot.second

        return -1
    }

    static ResolvePlaybackStartSecond(currentMedia, job := "") {
        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        if !IsObject(job)
            job := this.PlaybackPositionJobForVlcMedia(currentMedia)

        if !IsObject(job) {
            sharedSecond := this.ResolveSharedPlaybackSecond(currentMedia)
            if this.IsValidVlcPlaybackSecond(sharedSecond)
                return sharedSecond
        }

        if ProcessExist("vlc.exe") && IsObject(job) {
            snapshot := VlcController.GetCurrentSessionSnapshot()
            vlcMedia := snapshot.media
            if this.IsExactVlcSessionSample(vlcMedia, snapshot.status)
                && this.JobMatchesVlcMedia(job, vlcMedia) {
                targetPath := currentMedia.path
                if (targetPath = "" || !this.PathsMatch(vlcMedia.path, targetPath))
                    return this.ResolveVlcSwitchSecond(job, vlcMedia, snapshot.status)
            }
        }

        return IsObject(job)
            ? this.ResolveStoredPlaybackSecond(job, currentMedia)
            : -1
    }

    static ResolveStoredPlaybackSecond(job, currentMedia := "") {
        candidates := []

        seenKeys := Map()
        paths := []
        if IsObject(currentMedia) && currentMedia.path != ""
            paths.Push(currentMedia.path)
        if IsObject(job)
            for mediaPath in this.JobLinkedPlaybackPaths(job)
                paths.Push(mediaPath)

        for mediaPath in paths {
            timelineKey := this.LinkedMediaTimelineKey(mediaPath)
            if (timelineKey = "" || seenKeys.Has(timelineKey))
                continue
            seenKeys[timelineKey] := true
            snapshot := this.LinkedMediaPlaybackSnapshot(timelineKey)
            if (snapshot.second >= 0)
                candidates.Push(snapshot)
        }

        if (this.vlcLiveLinkedSecond >= 0
            && this.vlcLiveLinkedTimelineKey != ""
            && seenKeys.Has(this.vlcLiveLinkedTimelineKey)) {
            candidates.Push({
                second: this.vlcLiveLinkedSecond,
                at: this.vlcLiveLinkedAt
            })
        }

        if IsObject(job) && JobManager.IsValidJobId(job.id) {
            snapshot := this.JobVlcPlaybackSnapshot(job)
            if (snapshot.second >= 0)
                candidates.Push(snapshot)
        }

        sharedKey := this.SharedMediaTimelineKey(IsObject(currentMedia) ? currentMedia.path : "")
        if (sharedKey = "" && IsObject(job))
            sharedKey := this.SharedMediaTimelineKey(job.sourcePath != "" ? job.sourcePath : job.mediaPath)
        if (sharedKey != "") {
            snapshot := this.SharedMediaPlaybackSnapshot(sharedKey)
            if (snapshot.second >= 0)
                candidates.Push(snapshot)
        }

        return this.PickNewestPlaybackSecond(candidates)
    }

    static PickNewestPlaybackSecond(candidates) {
        meaningful := []
        all := []
        for candidate in candidates {
            if !IsObject(candidate)
                continue
            second := candidate.HasOwnProp("second") ? candidate.second : -1
            if (second < 0)
                continue
            all.Push(candidate)
            if !this.IsTransientStartupPlaybackSecond(second) || candidate.HasOwnProp("durable")
                meaningful.Push(candidate)
        }

        ; Prefer real progress over a newer startup-zero that clobbered storage.
        pool := meaningful.Length ? meaningful : all
        bestSecond := -1
        bestAt := ""

        for candidate in pool {
            second := candidate.HasOwnProp("second") ? candidate.second : -1
            if (second < 0)
                continue

            at := candidate.HasOwnProp("at") ? candidate.at : ""
            if (bestSecond < 0) {
                bestSecond := second
                bestAt := at
                continue
            }

            if (at != "" && (bestAt = "" || StrCompare(at, bestAt) >= 0)) {
                bestAt := at
                bestSecond := second
            } else if (at = "" && bestAt = "") {
                bestSecond := second
            }
        }

        return bestSecond
    }

    static JobVlcPlaybackSnapshot(jobOrId) {
        jobId := IsObject(jobOrId) ? jobOrId.id : jobOrId
        if !JobManager.IsValidJobId(jobId)
            return { second: -1, at: "" }

        infoPath := JobManager.JobInfoPath(jobId)
        value := IniRead(infoPath, "Job", "vlcLastPlaybackSecond", "-1")
        seconds := this.NormalizePlaybackSecond(value)
        if (seconds < 0)
            return { second: -1, at: "" }

        at := IniRead(infoPath, "Job", "vlcLastPlaybackAt", "")
        return {
            second: seconds >= 0 ? seconds : -1,
            at: at
        }
    }

    static LinkedMediaPlaybackSettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static LinkedMediaTimelineKey(mediaPath) {
        pathKey := this.PathKey(mediaPath)
        return pathKey != "" ? "path|" pathKey : ""
    }

    static SharedMediaTimelineKey(mediaPath) {
        pathKey := this.PathKey(mediaPath)
        return pathKey != "" ? "path|" pathKey : ""
    }

    static SharedMediaPlaybackSnapshot(sharedKey) {
        if (sharedKey = "")
            return { second: -1, at: "" }

        checkpoint := this.ReadVlcPlaybackCheckpoint(sharedKey)
        if checkpoint.second >= 0
            return checkpoint

        settingsPath := this.LinkedMediaPlaybackSettingsPath()
        value := IniRead(settingsPath, "VlcSharedPlayback", sharedKey, "-1")
        seconds := this.NormalizePlaybackSecond(value)
        if (seconds < 0)
            return { second: -1, at: "" }

        at := IniRead(settingsPath, "VlcSharedPlayback", sharedKey "_at", "")
        return {
            second: seconds >= 0 ? seconds : -1,
            at: at
        }
    }

    static SetSharedMediaPlaybackPosition(sharedKey, seconds, mediaPath := "") {
        if (sharedKey = "" || seconds < 0 || (mediaPath != "" && sharedKey != this.SharedMediaTimelineKey(mediaPath)))
            return false

        seconds := this.NormalizePlaybackSecond(seconds)
        if (seconds < 0)
            return false

        path := this.VlcPlaybackCheckpointPath(sharedKey)
        if (path = "")
            return false

        at := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "." A_MSec
        return AppUtil.WriteTextAtomic(path, seconds Chr(10) at Chr(10) sharedKey,
            "UTF-8-RAW", 1, true)
    }

    static VlcPlaybackCheckpointPath(key) {
        algorithm := 0
        if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &algorithm, "Str", "SHA256", "Ptr", 0, "UInt", 0, "Int")
            return ""

        bytes := Buffer(StrPut(key, "UTF-8"))
        StrPut(key, bytes, "UTF-8")
        digest := Buffer(32)
        try {
            status := DllCall("bcrypt\BCryptHash", "Ptr", algorithm, "Ptr", 0, "UInt", 0,
                "Ptr", bytes, "UInt", bytes.Size - 1, "Ptr", digest, "UInt", digest.Size, "Int")
        } finally {
            DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", algorithm, "UInt", 0)
        }
        if status
            return ""

        hash := ""
        Loop digest.Size
            hash .= Format("{:02x}", NumGet(digest, A_Index - 1, "UChar"))
        return AppPaths.UserDataFile("vlc-playback") "\" hash ".txt"
    }

    static ReadVlcPlaybackCheckpoint(key) {
        empty := { second: -1, at: "" }
        path := this.VlcPlaybackCheckpointPath(key)
        if (path = "" || !FileExist(path))
            return empty

        try record := StrSplit(FileRead(path, "UTF-8"), Chr(10), Chr(13))
        catch
            return empty
        if (record.Length != 3 || record[3] != key
            || !RegExMatch(record[2], "^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d{3})?$")) {
            return empty
        }
        return { second: this.NormalizePlaybackSecond(record[1]), at: record[2], durable: true }
    }

    static LinkedMediaPlaybackPosition(timelineKey) {
        return this.LinkedMediaPlaybackSnapshot(timelineKey).second
    }

    static LinkedMediaPlaybackSnapshot(timelineKey) {
        if (timelineKey = "")
            return { second: -1, at: "" }

        checkpoint := this.ReadVlcPlaybackCheckpoint(timelineKey)
        if checkpoint.second >= 0
            return checkpoint

        value := IniRead(this.LinkedMediaPlaybackSettingsPath(), "VlcLinkedPlayback", timelineKey, "-1")
        seconds := this.NormalizePlaybackSecond(value)
        if (seconds < 0)
            return { second: -1, at: "" }

        at := IniRead(this.LinkedMediaPlaybackSettingsPath(), "VlcLinkedPlayback", timelineKey "_at", "")
        return {
            second: seconds >= 0 ? seconds : -1,
            at: at
        }
    }

    static UpdateLiveLinkedPlayback(timelineKey, seconds, job := "", mediaPath := "") {
        if (timelineKey = "" || seconds < 0)
            return false

        this.vlcLiveLinkedSecond := seconds
        this.vlcLiveLinkedTimelineKey := timelineKey
        this.vlcLiveLinkedAt := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")
        this.vlcLiveLinkedJobId := IsObject(job) && JobManager.IsValidJobId(job.id) ? job.id : ""
        this.vlcLiveLinkedMediaPath := mediaPath
        sharedKey := this.SharedMediaTimelineKey(mediaPath)
        this.vlcLiveLinkedSharedKey := sharedKey
        return true
    }

    static ClearLiveLinkedPlaybackContext() {
        this.vlcLiveLinkedSecond := -1
        this.vlcLiveLinkedTimelineKey := ""
        this.vlcLiveLinkedAt := ""
        this.vlcLiveLinkedJobId := ""
        this.vlcLiveLinkedMediaPath := ""
        this.vlcLiveLinkedSharedKey := ""
        return true
    }

    static FlushLiveLinkedPlayback(*) {
        if (this.vlcLiveLinkedSecond < 0 || this.vlcLiveLinkedTimelineKey = "")
            return false

        mediaPath := this.vlcLiveLinkedMediaPath
        if (mediaPath = "")
            mediaPath := IniRead(this.LinkedMediaPlaybackSettingsPath(), "VlcLinkedPlayback",
                this.vlcLiveLinkedTimelineKey "_path", "")

        saved := false
        job := (this.vlcLiveLinkedJobId != "" && JobManager.IsValidJobId(this.vlcLiveLinkedJobId))
            ? JobManager.JobById(this.vlcLiveLinkedJobId)
            : ""
        existingSecond := IsObject(job)
            ? this.ResolveStoredPlaybackSecond(job, { path: mediaPath, playlistId: "" })
            : this.ResolveSharedPlaybackSecond({ path: mediaPath })
        if this.IsPlaybackCheckpointRegression(this.vlcLiveLinkedSecond, existingSecond)
            return false

        if IsObject(job) {
            ; Broadcast the newest T across every original/enhanced alias. Restoring
            ; a different VLC item must not prefer that alias's older shared value.
            if this.PersistLinkedMediaPlaybackPosition(job, this.vlcLiveLinkedSecond, mediaPath)
                saved := true
            if JobManager.SetJobVlcPlaybackPosition(job.id, this.vlcLiveLinkedSecond, mediaPath)
                saved := true
        } else {
            if this.SetLinkedMediaPlaybackPosition(
                this.vlcLiveLinkedTimelineKey,
                this.vlcLiveLinkedSecond,
                mediaPath
            ) {
                saved := true
            }
        }

        return saved
    }

    static SetLinkedMediaPlaybackPosition(timelineKey, seconds, mediaPath := "") {
        return this.SetSharedMediaPlaybackPosition(timelineKey, seconds, mediaPath)
    }

    static PersistLinkedMediaPlaybackPosition(job, seconds, mediaPath := "") {
        if (mediaPath = "" && IsObject(job)) {
            if job.HasOwnProp("mediaPath") && job.mediaPath != ""
                mediaPath := job.mediaPath
            else if job.HasOwnProp("sourcePath") && job.sourcePath != ""
                mediaPath := job.sourcePath
        }

        saved := false
        timelineKey := this.LinkedMediaTimelineKey(mediaPath)
        if (timelineKey != "")
            saved := this.SetLinkedMediaPlaybackPosition(timelineKey, seconds, mediaPath)

        if IsObject(job) {
            for linkedPath in this.JobLinkedPlaybackPaths(job) {
                linkedTimelineKey := this.LinkedMediaTimelineKey(linkedPath)
                if (linkedTimelineKey != "" && linkedTimelineKey != timelineKey
                    && this.SetLinkedMediaPlaybackPosition(linkedTimelineKey, seconds, linkedPath))
                    saved := true
            }
        }

        return saved
    }

    static JobLinkedPlaybackPaths(job) {
        paths := []
        seen := Map()
        if !IsObject(job)
            return paths

        for mediaPath in [
            job.sourcePath,
            job.mediaPath,
            JobManager.PreparedPlaybackVideoPath(job),
            JobManager.PreparedPlaybackPath(job),
            JobManager.DesktopPreparedPlaybackPath(job),
            JobManager.EnhancedAudioPath(job),
            JobManager.EnhancedPlaybackVideoPath(job),
            JobManager.EnhancedPlaybackPath(job),
            JobManager.DesktopEnhancedPath(job),
            JobManager.VlcEnhancedPlaybackPath(job),
        ] {
            key := this.PathKey(mediaPath)
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            paths.Push(mediaPath)
        }
        return paths
    }

    static RememberCurrentVlcPlaybackPosition(force := false) {
        if !ProcessExist("vlc.exe")
            return false

        ; Skip opportunistic status.xml reads while the user is controlling VLC —
        ; CapsLock otherwise hitch on every sync WinHttp + XML parse. Forced samples
        ; after leave/minimize still proceed.
        if !force && this.IsVlcUserControlProtected()
            return false

        snapshot := VlcController.GetCurrentSessionSnapshot()
        currentMedia := snapshot.media
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return false

        return this.RememberVlcPlaybackPosition(currentMedia, force, snapshot.status)
    }

    static FlushVlcPlaybackPosition(*) {
        if ProcessExist("vlc.exe") {
            Loop 8 {
                snapshot := VlcController.GetCurrentSessionSnapshot()
                currentMedia := snapshot.media
                if !(currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
                    && this.RememberVlcPlaybackPosition(currentMedia, true, snapshot.status)
                    return true
                Sleep(80)
            }
        }

        return this.FlushLiveLinkedPlayback()
    }

    static RememberVlcPlaybackPosition(currentMedia, force := false, status := "") {
        if (this.IsVlcMediaSwitchGraceActive()
            || VlcController.IsSubtitleFallbackTimelineActive())
            return false

        if !IsObject(currentMedia)
            return false

        if IsObject(status) {
            if !this.IsExactVlcSessionSample(currentMedia, status)
                return false
        } else {
            ; Media and timeline must come from one coherent status observation.
            ; Combining cached media with a newer status can save file B's time under
            ; file A after a rapid VLC playlist switch.
            snapshot := VlcController.GetCurrentSessionSnapshot()
            liveMedia := snapshot.media
            if !this.IsExactVlcSessionSample(liveMedia, snapshot.status)
                return false
            if (this.ManagedVlcMediaIdentityKey(liveMedia) != this.ManagedVlcMediaIdentityKey(currentMedia)
                || liveMedia.playlistId != currentMedia.playlistId) {
                return false
            }
            currentMedia := liveMedia
            status := snapshot.status
        }

        if (!force && !this.IsTrackedVlcMediaSession(currentMedia))
            return false
        ; Even explicit flush/open actions must not replace the intended stored T with
        ; a replacement item's transient startup position while exact restore owns it.
        if VlcController.IsScheduledSeekPendingFor(currentMedia.path, currentMedia.playlistId) {
            return false
        }

        seconds := this.CurrentVlcSecondFromStatus(status)
        if (seconds < 0)
            return false

        mediaPath := currentMedia.path
        if (mediaPath = "" && currentMedia.HasOwnProp("uri"))
            mediaPath := currentMedia.uri
        job := this.PlaybackPositionJobForVlcMedia(currentMedia)
        existingSecond := IsObject(job)
            ? this.ResolveStoredPlaybackSecond(job, currentMedia)
            : this.ResolveSharedPlaybackSecond(currentMedia)
        sessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
        if this.IsPlaybackCheckpointRegression(seconds, existingSecond) {
            ; Intentional rewind-to-start becomes durable only after a stable hold.
            if !this.ObserveStableStartupPlaybackHold(sessionKey, seconds)
                return false
        } else {
            this.ClearStableStartupPlaybackHold()
        }
        this.NoteVlcPlaybackSample(mediaPath, seconds)

        timelineKey := this.LinkedMediaTimelineKey(mediaPath)
        if (timelineKey != "")
            this.UpdateLiveLinkedPlayback(timelineKey, seconds, job, mediaPath)

        if IsObject(job)
            return this.RememberJobPlaybackPositionIfUseful(job, seconds, currentMedia, force)

        sharedKey := this.SharedMediaTimelineKey(mediaPath)
        if (sharedKey = "" || !this.IsValidVlcPlaybackSecond(seconds))
            return false

        return this.RememberSharedPlaybackPosition(sharedKey, seconds, mediaPath, force)
    }

    static IsExactVlcSessionSample(currentMedia, status) {
        if !IsObject(currentMedia) || !IsObject(status)
            return false

        mediaIdentity := this.ManagedVlcMediaIdentityKey(currentMedia)
        mediaPlaylistId := currentMedia.HasOwnProp("playlistId") ? Trim(currentMedia.playlistId) : ""
        statusPlaylistId := status.Has("currentplid") ? Trim(status["currentplid"]) : ""
        return mediaIdentity != ""
            && mediaPlaylistId != ""
            && statusPlaylistId != ""
            && mediaPlaylistId = statusPlaylistId
    }

    static IsTrackedVlcMediaSession(currentMedia) {
        sessionKey := this.ManagedVlcMediaSessionKey(currentMedia)
        return sessionKey != "" && sessionKey = this.vlcLastObservedMediaSessionKey
    }

    static RememberSharedPlaybackPosition(sharedKey, seconds, mediaPath := "", force := false) {
        if (sharedKey = "" || !this.IsValidVlcPlaybackSecond(seconds))
            return false
        if this.IsVlcMediaSwitchGraceActive()
            return false

        now := A_TickCount
        if (sharedKey = this.vlcPlaybackPositionWriteKey && seconds = this.vlcPlaybackPositionWriteSecond)
            return true
        if (!force && sharedKey = this.vlcPlaybackPositionWriteKey
            && Abs(seconds - this.vlcPlaybackPositionWriteSecond) < 0.05
            && now - this.vlcPlaybackPositionWriteTick < this.vlcPlaybackPositionWriteDebounceMs)
            return true

        if !this.SetSharedMediaPlaybackPosition(sharedKey, seconds, mediaPath)
            return false

        this.vlcPlaybackPositionWriteKey := sharedKey
        this.vlcPlaybackPositionWriteSecond := seconds
        this.vlcPlaybackPositionWriteTick := now
        return true
    }

    static RememberJobPlaybackPositionIfUseful(job, seconds, currentMedia := "", force := false) {
        if !IsObject(job)
            return false

        if this.IsVlcMediaSwitchGraceActive()
            return false

        seconds := this.NormalizePlaybackSecond(seconds)
        if (seconds < 0)
            return false


        mediaPath := ""
        if IsObject(currentMedia) {
            try mediaPath := currentMedia.path
            if (mediaPath = "")
                try mediaPath := currentMedia.uri
        }

        mediaKey := IsObject(currentMedia) ? this.CurrentMediaLoadKey(currentMedia) : ""
        sharedKey := this.SharedMediaTimelineKey(mediaPath)
        writeKey := StrLower(job.id "|" (sharedKey != "" ? sharedKey : mediaKey))
        now := A_TickCount
        if (writeKey = this.vlcPlaybackPositionWriteKey && seconds = this.vlcPlaybackPositionWriteSecond)
            return true
        if (writeKey = this.vlcPlaybackPositionWriteKey
            && Abs(seconds - this.vlcPlaybackPositionWriteSecond) < 0.05
            && now - this.vlcPlaybackPositionWriteTick < this.vlcPlaybackPositionWriteDebounceMs)
            return true

        saved := this.SetSharedMediaPlaybackPosition(sharedKey, seconds, mediaPath)
        if force && JobManager.IsValidJobId(job.id)
            try JobManager.SetJobVlcPlaybackPosition(job.id, seconds, mediaPath)

        if saved {
            this.vlcPlaybackPositionWriteKey := writeKey
            this.vlcPlaybackPositionWriteSecond := seconds
            this.vlcPlaybackPositionWriteTick := now
            timelineKey := this.LinkedMediaTimelineKey(mediaPath)
            if (timelineKey != "")
                this.UpdateLiveLinkedPlayback(timelineKey, seconds, job, mediaPath)
            return true
        }

        return false
    }

    static CurrentVlcPlaybackState(status := "") {
        state := ""
        if !IsObject(status) {
            try status := VlcController.GetStatus()
        }
        try {
            if IsObject(status) && status.Has("state")
                state := status["state"]
        }

        return {
            status: status,
            state: state,
            isPlaying: state = "playing",
            isPaused: state = "paused"
        }
    }

    static CurrentVlcSecondFromStatus(status := "") {
        if IsObject(status) {
            try return this.NormalizePlaybackSecond(VlcController.PrecisePlaybackSecond(status))
            return -1
        }

        try return this.NormalizePlaybackSecond(VlcController.GetCurrentTime())
        return -1
    }

    static LaunchArgumentMediaPath(arg, forTelegram := false) {
        arg := Trim(arg)
        if (arg = "" || SubStr(arg, 1, 1) = "-")
            return ""

        if InStr(arg, "://") {
            if RegExMatch(arg, "i)^file:///?([a-z]:/.*)$", &match)
                arg := StrReplace(match[1], "/", "\")
            else
                return ""
        }

        if !FileExist(arg)
            return ""

        if forTelegram {
            SplitPath(arg, , , &ext)
            return AppUtil.IsTelegramMediaExtension(ext) ? arg : ""
        }
        return AppUtil.IsMediaFile(arg) ? arg : ""
    }

    static OpenVlcPlaybackChoice(mediaPath, subtitlePath := "", preserveCurrentState := false, openPaused := false, requestedSecond := -1) {
        if (mediaPath = "" || !FileExist(mediaPath))
            return false

        this.ObserveVlcProcessGeneration()

        SplitPath(mediaPath, &targetFileName)
        targetMedia := {
            name: targetFileName,
            fileName: targetFileName,
            path: mediaPath,
            uri: "",
            playlistId: ""
        }
        previousPlaylistId := ""
        startPaused := openPaused
        liveStartSecond := -1
        coldStart := !ProcessExist("vlc.exe")
        if !coldStart {
            previousSession := VlcController.GetCurrentSessionSnapshot()
            previousMedia := previousSession.media
            if this.IsExactVlcSessionSample(previousMedia, previousSession.status) {
                previousPlaylistId := previousMedia.playlistId
                this.RememberVlcPlaybackPosition(previousMedia, true, previousSession.status)
                if (preserveCurrentState
                    && previousMedia.path != ""
                    && this.PathsMatch(previousMedia.path, mediaPath)) {
                    playbackState := this.CurrentVlcPlaybackState(previousSession.status)
                    startPaused := openPaused || playbackState.isPaused
                    currentSecond := this.CurrentVlcSecondFromStatus(previousSession.status)
                    if this.IsValidVlcPlaybackSecond(currentSecond)
                        liveStartSecond := currentSecond
                }
            } else if !previousSession.status.Count && this.RecoverUnresponsiveBundledVlc() {
                coldStart := !ProcessExist("vlc.exe")
            }
        }

        ; Known TypeMate media and exact same-stem sidecars must enter VLC as an
        ; explicit input option. VLC 3 often ignores addsubtitle on Windows, while
        ; fuzzy discovery cannot safely distinguish neighbouring Cyrillic names.
        if (subtitlePath = "")
            subtitlePath := this.VlcSubtitlePathForMedia(mediaPath)

        ; Resolve only after the exact current VLC sample was force-saved. Reopening
        ; the same file (or its original/enhanced alias) must use live T, never a
        ; periodic value that can lag by a playback tick.
        if this.IsValidVlcPlaybackSecond(requestedSecond)
            startSecond := requestedSecond
        else
            startSecond := liveStartSecond >= 0
                ? liveStartSecond
                : this.ResolvePlaybackStartSecond(targetMedia)

        ; One shell launch owns one path-bound adoption. There is no HTTP-open/Run
        ; fallback fan-out that could create a second item after a partial success.
        this.CancelPendingVlcTimelineRestoreForUserAction()
        this.CancelActiveSubtitleLoad(false)
        this.vlcSessionAdoptionToken += 1
        if !this.LaunchVlcMedia(mediaPath, startSecond, subtitlePath, startPaused)
            return false

        this.vlcSubtitleLoadKey := ""
        this.vlcSubtitleTrackId := ""
        if coldStart
            this.ScheduleVlcMediaSessionAdoption(mediaPath, "", "", startSecond)
        else
            this.ScheduleVlcMediaSessionAdoption(mediaPath, "", previousPlaylistId)
        return true
    }

    static LaunchVlcMedia(mediaPath, startSecond := -1, subtitlePath := "", startPaused := false) {
        mediaPath := StrReplace(mediaPath, "/", "\")
        subtitlePath := StrReplace(subtitlePath, "/", "\")
        installed := VlcSetup.FindInstallation()
        if !installed.found || installed.path = "" || !FileExist(installed.path)
            throw Error("VLC не найден.")

        if !ProcessExist("vlc.exe")
            try VlcSetup.ApplyConfig()

        if (subtitlePath != "" && !FileExist(subtitlePath))
            subtitlePath := ""

        this.SuppressPlaybackChoiceForPath(mediaPath)
        ; Match VLC's own Windows file-association contract and force the managed
        ; launch into the existing instance that owns the configured HTTP endpoint.
        ; Disable VLC's basename matcher for an already-running process too. VLC 3
        ; drops Cyrillic while normalizing names, so unrelated SRTs can look exact.
        command := '"' installed.path '" --started-from-file --one-instance --no-playlist-enqueue'
            . ' --no-sub-autodetect-file --sub-autodetect-fuzzy=0'
        itemSubtitleOption := ""
        if (subtitlePath != "") {
            ; Global option covers a fresh VLC process. The quoted :input-option
            ; after media is what VLC's Windows one-instance IPC forwards.
            command .= ' --sub-file="' subtitlePath '"'
            itemSubtitleOption := ' ":sub-file=' subtitlePath '"'
        }
        itemPlaybackStateOption := ""
        if startPaused {
            command .= " --start-paused"
            itemPlaybackStateOption := " :start-paused"
        }
        itemStartOption := ""
        if this.ShouldRestoreVlcPlaybackSecond(startSecond) {
            formattedStartSecond := VlcController.FormatNumber(startSecond)
            command .= " --start-time=" formattedStartSecond
            itemStartOption := " :start-time=" formattedStartSecond
        }
        ; Item options after the media path are forwarded to an existing one-instance
        ; process; the global flags above only configure a freshly started process.
        command .= ' "' mediaPath '" :no-sub-autodetect-file :sub-autodetect-fuzzy=0'
            . itemSubtitleOption itemPlaybackStateOption itemStartOption
        Run(command)
        return true
    }

    static RecoverUnresponsiveBundledVlc() {
        pid := this.vlcProcessId
        if !pid || A_TickCount - this.vlcProcessSeenTick < 5000 || VlcController.FindMainWindow()
            return false

        ; The explicit file open would otherwise be sent to the stalled single-instance player.
        try playerPath := ProcessGetPath(pid)
        catch
            return false
        bundledRoot := StrLower(A_ScriptDir "\player\")
        if SubStr(StrLower(playerPath), 1, StrLen(bundledRoot)) != bundledRoot
            return false
        if VlcController.HasHttpResponse(200) || VlcController.HasHttpResponse(350)
            return false

        try this.FlushObservedVlcPlaybackOnSwitch()
        try this.FlushLiveLinkedPlayback()
        previousCritical := A_IsCritical
        Critical("On")
        try {
            if (this.vlcProcessId != pid || ProcessExist("vlc.exe") != pid
                || ProcessGetPath(pid) != playerPath || VlcController.FindMainWindow())
                return false
            ProcessClose(pid)
        } catch {
            return false
        } finally Critical(previousCritical)

        ProcessWaitClose(pid, 1)
        if ProcessExist(pid)
            return false
        if this.vlcProcessId = pid
            this.ResetVlcProcessGenerationState()
        return true
    }

    static VlcSubtitlePathForMedia(mediaPath) {
        if (mediaPath = "" || !FileExist(mediaPath))
            return ""

        SplitPath(mediaPath, &fileName)
        target := this.SubtitleTargetForVlcMedia({
            name: fileName,
            fileName: fileName,
            path: mediaPath,
            uri: "",
            playlistId: ""
        })
        return IsObject(target) && target.subtitlePath != "" && FileExist(target.subtitlePath)
            ? target.subtitlePath
            : ""
    }

    static VlcSubtitlePathForJob(job, mediaPath := "") {
        if !IsObject(job)
            return ""

        subtitlePath := JobManager.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return ""

        if (mediaPath != "" && FileExist(mediaPath))
            try JobManager.SyncSubtitleSidecarForMedia(job, mediaPath, subtitlePath)
        try JobManager.SyncSubtitleSidecars(job, subtitlePath)
        JobManager.RemoveGeneratedSourceSubtitleSidecar(job, subtitlePath)

        vlcSubtitlePath := JobManager.SyncVlcSubtitleSidecar(job, subtitlePath)
        if (vlcSubtitlePath = "") {
            vlcSubtitlePath := JobManager.VlcSubtitleSidecarPath(job, subtitlePath)
            if (vlcSubtitlePath != "" && !FileExist(vlcSubtitlePath))
                vlcSubtitlePath := ""
        }
        return vlcSubtitlePath != "" ? vlcSubtitlePath : subtitlePath
    }

    static SuppressPlaybackChoiceForPath(mediaPath) {
        this.vlcPlaybackChoiceSuppressPath := this.PathKey(mediaPath)
        this.vlcPlaybackChoiceSuppressTick := A_TickCount
    }

    static ShouldSuppressPlaybackChoiceForPath(mediaPath) {
        key := this.PathKey(mediaPath)
        return key != ""
            && key = this.vlcPlaybackChoiceSuppressPath
            && A_TickCount - this.vlcPlaybackChoiceSuppressTick < 10000
    }

    static SubtitleTargetForVlcMedia(currentMedia) {
        matchingJobs := this.JobsForVlcMedia(currentMedia)
        if (matchingJobs.Length > 0) {
            ; A known but ambiguous/unready TypeMate media must never fall through to
            ; a stale sibling left by an older transcription of the same source.
            if (matchingJobs.Length != 1)
                return ""

            job := matchingJobs[1]
            subtitlePath := this.VlcSubtitlePathForJob(job, currentMedia.path)
            if (subtitlePath != "") {
                return {
                    subtitlePath: subtitlePath,
                    sourceKey: "job:" job.id
                }
            }
            return ""
        }

        siblingSubtitle := this.SiblingSubtitleForVlcMedia(currentMedia)
        if (siblingSubtitle != "") {
            return {
                subtitlePath: siblingSubtitle,
                sourceKey: "sibling:" siblingSubtitle
            }
        }

        return ""
    }

    static SubtitleJobForVlcMedia(currentName) {
        currentMedia := this.NormalizeVlcMediaInput(currentName)
        if (currentMedia.name = "" && currentMedia.path = "" && currentMedia.uri = "")
            return ""

        return this.UniqueJobForVlcMedia(currentMedia, true)
    }


    #Include app_controller\media_match.ahk

    static ResolveVlcReferenceEditor(fallbackHwnd := 0) {
        if primaryHwnd := this.FindPrimaryMonitorVscodeWindow(fallbackHwnd)
            return primaryHwnd

        fallbackHwnd := VlcController.RootWindow(fallbackHwnd)
        if this.IsUsableVscodeWindow(fallbackHwnd)
            return fallbackHwnd

        linkedHwnd := VlcController.RootWindow(this.vlcLinkedEditorHwnd)
        if this.IsUsableVscodeWindow(linkedHwnd)
            return linkedHwnd

        activeHwnd := VlcController.RootWindow(WinExist("A"))
        if this.IsUsableVscodeWindow(activeHwnd)
            return activeHwnd

        return 0
    }

    static FindPrimaryMonitorVscodeWindow(preferredHwnd := 0) {
        preferredHwnd := VlcController.RootWindow(preferredHwnd)
        activeHwnd := VlcController.RootWindow(WinExist("A"))
        linkedHwnd := VlcController.RootWindow(this.vlcLinkedEditorHwnd)

        for candidateHwnd in [preferredHwnd, activeHwnd, linkedHwnd] {
            if this.IsPrimaryMonitorVscodeWindow(candidateHwnd)
                return candidateHwnd
        }

        bestHwnd := 0
        bestArea := 0
        seen := Map()
        try {
            for hwnd in WinGetList("ahk_exe Code.exe") {
                hwnd := VlcController.RootWindow(hwnd)
                if !hwnd || seen.Has(hwnd)
                    continue

                seen[hwnd] := true
                if !this.IsPrimaryMonitorVscodeWindow(hwnd)
                    continue

                area := VlcController.WindowArea(hwnd)
                if (area > bestArea) {
                    bestArea := area
                    bestHwnd := hwnd
                }
            }
        }

        return bestHwnd
    }

    static IsPrimaryMonitorVscodeWindow(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        if !this.IsUsableVscodeWindow(hwnd)
            return false

        try return WindowBounds.MonitorForWindow(hwnd) = WindowBounds.PrimaryMonitor()
        return false
    }

    static IsUsableVscodeWindow(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try {
            if WinGetProcessName("ahk_id " hwnd) != "Code.exe"
                return false

            if WinGetMinMax("ahk_id " hwnd) = -1
                return false

            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x10000000) = 0 ; WS_VISIBLE
                return false

            if !DllCall("IsWindowVisible", "Ptr", hwnd)
                return false

            exStyle := WinGetExStyle("ahk_id " hwnd)
            if (exStyle & 0x80) ; WS_EX_TOOLWINDOW
                return false

            return true
        } catch {
            return false
        }
    }

    static TrackLinkedEditor(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try {
            if WinGetProcessName("ahk_id " hwnd) != "Code.exe"
                return false
        } catch {
            return false
        }

        this.vlcLinkedEditorHwnd := hwnd
        if primaryHwnd := this.FindPrimaryMonitorVscodeWindow(hwnd)
            this.vlcLinkedEditorHwnd := primaryHwnd
        return true
    }

    static IsLinkedEditor(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        linkedHwnd := VlcController.RootWindow(this.vlcLinkedEditorHwnd)
        return hwnd && linkedHwnd && hwnd = linkedHwnd && WinExist("ahk_id " hwnd)
    }

    static IsLinkedEditorMinimized() {
        linkedHwnd := VlcController.RootWindow(this.vlcLinkedEditorHwnd)
        if !linkedHwnd || !WinExist("ahk_id " linkedHwnd)
            return false

        try return WinGetMinMax("ahk_id " linkedHwnd) = -1
        return false
    }

    static MinimizeVlcIfLinkedEditorMinimized() {
        if this.IsVlcForeground()
            return false
        if !this.IsLinkedEditorMinimized()
            return false

        return this.MinimizeVlcWithEditor(this.vlcLinkedEditorHwnd)
    }

    static MinimizeVlcForEditorFocusLoss() {
        if !VlcBehaviorSettings.IsLayoutWithVscodeEnabled()
            return false
        if this.ShouldKeepCompanionVlcForForeground()
            return false

        return this.MinimizeVlcCompanionWindow()
    }

    static MinimizeVlcWithEditor(editorHwnd) {
        editorHwnd := VlcController.RootWindow(editorHwnd)
        if !this.IsLinkedEditor(editorHwnd)
            return false

        return this.MinimizeVlcCompanionWindow()
    }

    static MinimizeVlcCompanionWindow() {
        vlcHwnd := VlcController.FindMainWindow()
        if !vlcHwnd || !WinExist("ahk_id " vlcHwnd)
            return false

        if this.IsUserMinimizedVlc(vlcHwnd)
            return false

        if this.IsDashboardMinimizedVlc(vlcHwnd)
            return false

        try {
            if WinGetMinMax("ahk_id " vlcHwnd) = -1 {
                this.vlcParkedForEditorFocus := true
                this.vlcMinimizedWithEditor := true
                return true
            }
        }

        this.vlcCompanionTopmost := this.vlcCompanionTopmost || VlcController.IsAlwaysOnTop(vlcHwnd)
        this.vlcLinkedMinimizeHwnd := VlcController.RootWindow(vlcHwnd)
        this.vlcLinkedMinimizeUntil := A_TickCount + 3000
        this.vlcParkedForEditorFocus := true
        this.vlcMinimizedWithEditor := true
        ; AlwaysOnTop must drop first — otherwise some shells keep painting VLC
        ; over the newly focused browser/desktop.
        if !VlcController.MinimizeFocusLayout(vlcHwnd) {
            this.vlcParkedForEditorFocus := false
            this.vlcCompanionTopmost := false
            this.ReleaseVlcEditorMinimizeLock()
            return false
        }
        SetTimer(ObjBindMethod(this, "ClearLinkedVlcMinimizeMarker", this.vlcLinkedMinimizeHwnd), -3200)
        return true
    }

    static IsVlcWindowMinimized(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            hwnd := VlcController.FindMainWindow()
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try return WinGetMinMax("ahk_id " hwnd) = -1
        return false
    }

    static RestoreVlcParkedForEditorFocus(*) {
        if !this.vlcParkedForEditorFocus
            return false
        if !EditorContext.IsTypingTargetActive()
            return false

        vlcHwnd := VlcController.FindMainWindow()
        if !vlcHwnd || !WinExist("ahk_id " vlcHwnd) {
            this.vlcParkedForEditorFocus := false
            this.vlcMinimizedWithEditor := false
            this.vlcCompanionTopmost := false
            return false
        }

        ; Double-Esc hide stays sticky across Alt-Tab away/back to VS Code.
        if this.IsUserMinimizedVlc(vlcHwnd)
            return false

        keepTopmost := this.vlcCompanionTopmost
        VlcController.RestoreNoActivate(vlcHwnd)
        if this.IsVlcWindowMinimized(vlcHwnd)
            return false
        if keepTopmost {
            try WinSetAlwaysOnTop(1, "ahk_id " vlcHwnd)
        }
        this.vlcCompanionTopmost := false
        this.vlcParkedForEditorFocus := false
        this.ReleaseVlcEditorMinimizeLock()
        return true
    }

    static RestoreVlcWithEditorIfNeeded(editorHwnd) {
        editorHwnd := VlcController.RootWindow(editorHwnd)
        if editorHwnd
            this.TrackLinkedEditor(editorHwnd)
        return this.RestoreVlcParkedForEditorFocus()
    }

    static IsLinkedVlcMinimize(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        markerHwnd := VlcController.RootWindow(this.vlcLinkedMinimizeHwnd)
        return hwnd
            && markerHwnd
            && hwnd = markerHwnd
            && A_TickCount <= this.vlcLinkedMinimizeUntil
    }

    static ClearLinkedVlcMinimizeMarker(hwnd := 0, *) {
        hwnd := VlcController.RootWindow(hwnd)
        markerHwnd := VlcController.RootWindow(this.vlcLinkedMinimizeHwnd)
        if !hwnd || !markerHwnd || hwnd = markerHwnd {
            this.vlcLinkedMinimizeHwnd := 0
            this.vlcLinkedMinimizeUntil := 0
        }
    }

    static HasKnownVlcMainWindow() {
        return this.vlcMainHwnd && WinExist("ahk_id " this.vlcMainHwnd)
    }

    static MarkVlcUserMinimized(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd
            return

        this.vlcUserMinimizedHwnd := hwnd
    }

    static ClearUserMinimizedVlc(hwnd := 0) {
        hwnd := VlcController.RootWindow(hwnd)
        if !hwnd || !this.vlcUserMinimizedHwnd || this.vlcUserMinimizedHwnd = hwnd
            this.vlcUserMinimizedHwnd := 0
    }

    static IsUserMinimizedVlc(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        return hwnd && this.vlcUserMinimizedHwnd && this.vlcUserMinimizedHwnd = hwnd
    }

    static IsDashboardMinimizedVlc(hwnd) {
        hwnd := VlcController.RootWindow(hwnd)
        dashboardHwnd := VlcController.RootWindow(this.vlcDashboardMinimizedHwnd)
        return hwnd && dashboardHwnd && hwnd = dashboardHwnd
    }

    static ToggleVlcFocusLayout(hwnd := 0) {
        if !VlcBehaviorSettings.IsDoubleEscFocusEnabled()
            return false

        hwnd := VlcController.FindMainWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        editorHwnd := VlcController.RootWindow(WinExist("A"))
        if !this.IsUsableVscodeWindow(editorHwnd)
            editorHwnd := 0

        ; Hotkeys must win over soft-load Sleep/HTTP on the UI thread.
        this.CancelActiveSubtitleLoad(true)
        VlcController.MarkControlBusy(400)
        this.vlcParkedForEditorFocus := false
        this.ReleaseVlcEditorMinimizeLock()

        if VlcController.IsFocusLayout(hwnd) || (editorHwnd && VlcController.OverlapsEditor(hwnd, editorHwnd)) {
            this.MarkVlcUserMinimized(hwnd)
            if !VlcController.MinimizeFocusLayout(hwnd) {
                this.ClearUserMinimizedVlc(hwnd)
                return false
            }
            this.PublishVlcEditorOverlay()
            return true
        }

        this.vlcMainHwnd := VlcController.RootWindow(hwnd)
        this.ClearUserMinimizedVlc(hwnd)
        this.MarkVlcUserFocusGrace()
        arranged := VlcController.FocusLayout(hwnd)
        if arranged && editorHwnd
            NameInputDialog.RestoreEditorFocus(editorHwnd)
        this.PublishVlcEditorOverlay(editorHwnd)
        return arranged
    }

    static Shutdown(*) {
        this.PublishVlcEditorOverlay()
        try this.FlushVlcPlaybackPosition()

        if IsObject(this.workspaceSyncCallback)
            SetTimer(this.workspaceSyncCallback, 0)
        if IsObject(this.vlcSubtitleEnsureCallback)
            SetTimer(this.vlcSubtitleEnsureCallback, 0)
        if IsObject(this.vlcPlaybackTickCallback)
            SetTimer(this.vlcPlaybackTickCallback, 0)
        if IsObject(this.vlcSessionPollCallback)
            SetTimer(this.vlcSessionPollCallback, 0)

        this.ResetVlcProcessGenerationState(0)
        this.vlcSubtitleEnsureCallback := ""
        try WatchFolder(AppPaths.JobsDir(), "**DEL")
    }

    static ApplyVlcBehaviorSettings() {
        this.SyncWorkspaceState()
    }
}
