class Dashboard {
    static window := ""
    static isVisible := false
    static syncTimer := ""
    static smallIcon := 0
    static largeIcon := 0
    static documentReady := false
    static loadedDocumentStamp := ""
    static pendingDocumentStamp := ""
    static documentBootToken := 0
    static documentBootTimer := ""
    static jobRefreshTimer := ""
    static namesRefreshTimer := ""
    static isCreating := false
    static isOpening := false
    static pendingOpen := false
    static pendingHide := false
    static pendingReferenceHwnd := 0
    static hideRequestPending := false
    static hideGeneration := 0
    static layoutPrimed := false
    static nativeDialogActive := false
    static nativeDialogMonitorCallback := ""
    static namesConfirmPending := false
    static newJobFromFilePending := false
    static newJobFromFileCallback := ""

    static pendingWorkflowPanel := ""

    static OpenWorkflowPanel(panel, query := "", target := "") {
        this.pendingWorkflowPanel := { panel: panel, query: query, target: target }
        return this.Open(WinExist("A"))
    }

    static ShowPendingWorkflowPanel() {
        if !IsObject(this.pendingWorkflowPanel)
            return
        route := this.pendingWorkflowPanel
        json := '{"type":"workflowPanel","panel":"' AppUtil.JsonEscape(route.panel)
            . '","query":"' AppUtil.JsonEscape(route.query) '","target":"' AppUtil.JsonEscape(route.target) '"}'
        this.window.PostWebMessageAsJson(json)
        this.pendingWorkflowPanel := ""
    }

    static Toggle() {
        referenceHwnd := WinExist("A")
        hwnd := this.WindowHwnd()
        isOpen := hwnd && this.isVisible && this.IsWindowActuallyVisible(hwnd) && WinActive("ahk_id " hwnd)

        if this.IsBusy() || this.pendingOpen || this.pendingHide {
            if this.pendingOpen || (isOpen && !this.pendingHide)
                this.QueueHide()
            else
                this.QueueOpen(referenceHwnd)
            return
        }

        if isOpen {
            ; Never block toggle on WebView ExecuteScript / names prompts.
            this.Hide(true)
            return
        }

        this.Open(referenceHwnd)
    }

    static Open(referenceHwnd := 0) {
        if this.IsBusy() {
            this.QueueOpen(referenceHwnd)
            return this.isVisible
        }

        this.isOpening := true
        try {
            if !this.Create(false)
                return false

            this.Show(referenceHwnd)
            return this.isVisible
        } finally {
            this.isOpening := false
            this.FlushPendingOpen()
        }
    }

    static Show(referenceHwnd := 0) {
        if !this.HasWindow()
            return

        if !this.EnsureDocumentReady() {
            this.ResetWindowState()
            return
        }
        if !this.documentReady {
            this.QueueOpen(referenceHwnd)
            return
        }

        bounds := this.DefaultBounds(referenceHwnd)
        this.ApplyWindowStyles()
        guiHwnd := this.PeekGuiHwnd()
        if !guiHwnd {
            AppErrorHandler.Report("Dashboard.Show", Error("Dashboard window handle is not available before show."))
            return
        }

        try this.window.Gui.Title := "TypeMate"

        try {
            if !this.isVisible || !this.IsWindowActuallyVisible(guiHwnd) {
                ; Seed the target monitor and WebView size while hidden.
                this.ClearTopmost(guiHwnd)
                hiddenFlags := WindowBounds.SWP_NOZORDER | WindowBounds.SWP_NOACTIVATE | WindowBounds.SWP_FRAMECHANGED | WindowBounds.SWP_HIDEWINDOW
                WindowBounds.SetVisibleBounds(guiHwnd, bounds, hiddenFlags)
                this.SyncWebViewBounds(true)
                this.window.Gui.Show("Maximize")
            } else if this.IsWindowMinimized(guiHwnd) {
                this.window.Gui.Show("Maximize")
            }
        } catch as err {
            AppErrorHandler.Report("Dashboard.Show.Reveal", err)
            this.ResetWindowState()
            return
        }

        hwnd := this.PeekWindowHwnd()
        if !hwnd {
            AppErrorHandler.Report("Dashboard.Show", Error("Dashboard window handle is not available after show."))
            return
        }

        this.hideGeneration += 1
        this.isVisible := true
        this.layoutPrimed := true
        this.QueueNamesSnapshotRefresh()
        try this.ShowPendingWorkflowPanel()
        try DashboardTaskbarHost.Hide()
        this.QueueWebViewSync()
        this.QueueJobSummaryRefresh()
        this.EnsureTopmost(hwnd)
        try WinActivate("ahk_id " hwnd)
        SetTimer(ObjBindMethod(this, "FocusWebView"), -80)
        SetTimer(ObjBindMethod(this, "ReleaseOpeningTopmost", hwnd, this.hideGeneration), -350)
        this.StartSyncTimer()
        ; Park VLC after the dashboard is already on-screen — WinMinimize must not gate reveal.
        SetTimer(ObjBindMethod(this, "SuspendVlcAfterShow"), -1)
    }

    static ReleaseOpeningTopmost(hwnd, generation, *) {
        if generation = this.hideGeneration && hwnd = this.PeekWindowHwnd()
            this.ClearTopmost(hwnd)
    }

    static SuspendVlcAfterShow(*) {
        if !this.isVisible
            return
        try AppController.SuspendVlcForDashboardOpen()
    }

    static OpenOnStartup() {
        if this.IsOpen()
            return true
        if !WebView2Runtime.EnsureInstalled()
            return false
        if !this.HasWindow() && !this.Create(true)
            return false
        if !this.EnsureDocumentReady()
            return false

        this.PrimeLayoutWhileHidden()
        this.Show(0)
        return this.isVisible || this.pendingOpen
    }

    static Preload(*) {
        if this.HasWindow() {
            if this.documentReady
                this.PrimeLayoutWhileHidden()
            return true
        }
        if !WebView2Runtime.IsInstalled()
            return false

        if !this.Create(true)
            return false

        if !this.EnsureDocumentReady()
            return false

        this.PrimeLayoutWhileHidden()
        return true
    }

    static Create(hidden := false) {
        if this.HasWindow()
            return true
        if this.isCreating {
            if !hidden
                this.QueueOpen()
            return false
        }
        this.ResetWindowState()

        if hidden && !WebView2Runtime.IsInstalled()
            return false
        if !hidden && !WebView2Runtime.EnsureInstalled()
            return false

        WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
        dllSize := 0
        if FileExist(WebViewToo.DllPath) {
            try dllSize := FileGetSize(WebViewToo.DllPath)
        }
        if (dllSize <= 0) {
            message := dllSize = 0 && FileExist(WebViewToo.DllPath)
                ? "WebView2Loader.dll повреждён (0 байт). Перезапустите TypeMate или переустановите сборку.`n`n" WebViewToo.DllPath
                    : "Не найден WebView2Loader.dll:`n" WebViewToo.DllPath
            ThemedDialog.Alert("TypeMate", message)
            return false
        }

        created := false
        this.isCreating := true
        try {
            this.window := WebViewToo("<div></div>", "", "", false)
            this.window.Opt("+Resize +MinimizeBox +MaximizeBox +SysMenu +Caption -ToolWindow")
            this.ApplyWindowStyles()
            this.window.WebMessageReceived(ObjBindMethod(DashboardBridge, "OnWebMessage"))
            this.ConfigureWebViewResources()
            this.window.Gui.OnEvent("Close", ObjBindMethod(this, "OnClose"), 1)
            this.window.Gui.OnEvent("Size", ObjBindMethod(this, "OnWindowSize"), 1)
            if hidden {
                this.window.Hide()
                this.ApplyHiddenWindowStyles()
            }
            created := true
            return true
        } catch as err {
            failedWindow := this.window
            this.window := ""
            if IsObject(failedWindow)
                try failedWindow.Destroy()
            AppErrorHandler.Report("Dashboard.Create", err)
            if !hidden
                ThemedDialog.ConfirmNative("TypeMate", "Не удалось открыть настройки.`n`n" err.Message, "ОК", "")
            return false
        } finally {
            this.isCreating := false
            if created
                this.FlushPendingOpen()
        }
    }

    static PrimeLayoutWhileHidden() {
        if this.isVisible
            return

        guiHwnd := this.PeekGuiHwnd()
        if !guiHwnd
            return

        bounds := this.DefaultBounds(0)
        this.ApplyWindowStyles()
        flags := WindowBounds.SWP_NOZORDER | WindowBounds.SWP_NOACTIVATE | WindowBounds.SWP_FRAMECHANGED | WindowBounds.SWP_HIDEWINDOW
        WindowBounds.SetVisibleBounds(guiHwnd, bounds, flags)
        this.SyncWebViewBounds(true)
        this.layoutPrimed := true
    }

    static RequestHide(reason := "hide") {
        if !this.HasWindow() || !this.documentReady {
            this.Hide(true)
            return true
        }

        if this.hideRequestPending
            return true

        this.hideRequestPending := true
        try {
            ; Close/toggle/queued must stay non-blocking: ExecuteScript can deadlock the UI thread.
            if (reason != "close" && reason != "toggle" && reason != "queued") {
                if this.HasUnsavedNames()
                    this.ResolvePendingNamesChanges()
            }
            this.Hide(true)
            return true
        } catch as err {
            AppErrorHandler.Report("Dashboard.RequestHide", err)
            this.Hide(true)
            return true
        } finally {
            this.hideRequestPending := false
        }
    }

    static ResolvePendingNamesChanges(changesJson := "") {
        if !this.HasWindow() || !this.documentReady
            return false

        if !NamesManager.IsFeatureEnabled() {
            this.RevertNamesInWebView()
            return false
        }

        if (changesJson = "")
            changesJson := this.GetNamesChangesJsonFromWebView()
        else
            changesJson := this.NormalizeExecuteScriptJson(changesJson)

        if NamesConfirmDialog.Prompt(changesJson) {
            payload := this.GetNamesPayloadFromWebView()
            if (payload != "") {
                payload := this.MergeNamesPayloadWithCurrentCollection(payload)
                result := NamesManager.SetNamesFromText(payload)
                result.syncOnly := false
                result.preserveDrafts := false
                DashboardBridge.PostNamesResult(result)
                DashboardBridge.NotifyNamesResult(result, "save")
                this.MarkNamesSavedInWebView()
            }
            return true
        }

        this.RevertNamesInWebView()
        try NotificationCenter.Show("Изменения не сохранены", "Список участников восстановлен.", "info")
        return false
    }

    static GetNamesChangesJsonFromWebView() {
        if !this.HasWindow() || !this.documentReady
            return "[]"

        try {
            json := this.window.ExecuteScript("window.TypeMateNamesChangesSummary ? window.TypeMateNamesChangesSummary() : []")
            return this.NormalizeExecuteScriptJson(json)
        } catch as err {
            AppErrorHandler.Report("Dashboard.GetNamesChangesJsonFromWebView", err)
            return "[]"
        }
    }

    static NormalizeExecuteScriptJson(value) {
        if (Type(value) != "String" || value = "")
            return "[]"

        value := Trim(value)
        if (SubStr(value, 1, 1) = "[" || SubStr(value, 1, 1) = "{")
            return value

        if (SubStr(value, 1, 1) = '"') {
            value := SubStr(value, 2, -1)
            value := StrReplace(value, '\"', '"')
            value := StrReplace(value, '\\', '\')
        }

        if (SubStr(value, 1, 1) = "[" || SubStr(value, 1, 1) = "{")
            return value
        return "[]"
    }

    static GetNamesPayloadFromWebView() {
        if !this.HasWindow() || !this.documentReady
            return ""

        try {
            payload := this.window.ExecuteScript("window.TypeMateNamesPayload ? window.TypeMateNamesPayload() : ''")
            return Type(payload) = "String" ? this.NormalizeExecuteScriptString(payload) : ""
        } catch as err {
            AppErrorHandler.Report("Dashboard.GetNamesPayloadFromWebView", err)
            return ""
        }
    }

    static NormalizeExecuteScriptString(value) {
        if (Type(value) != "String" || value = "")
            return ""

        value := Trim(value)
        if (SubStr(value, 1, 1) = '"')
            value := SubStr(value, 2, -1)

        result := ""
        index := 1
        length := StrLen(value)
        while (index <= length) {
            char := SubStr(value, index, 1)
            if (char != "\") {
                result .= char
                index += 1
                continue
            }

            next := index < length ? SubStr(value, index + 1, 1) : ""
            if (next = "n") {
                result .= "`n"
                index += 2
            } else if (next = "r") {
                result .= "`r"
                index += 2
            } else if (next = "t") {
                result .= "`t"
                index += 2
            } else if (next = '"') {
                result .= '"'
                index += 2
            } else if (next = "\") {
                result .= "\"
                index += 2
            } else if (next = "u" && index + 5 <= length) {
                hex := SubStr(value, index + 2, 4)
                if RegExMatch(hex, "i)^[0-9a-f]{4}$") {
                    result .= Chr("0x" hex)
                    index += 6
                } else {
                    result .= char
                    index += 1
                }
            } else {
                result .= char
                index += 1
            }
        }
        return result
    }

    static MergeNamesPayloadWithCurrentCollection(participantPayload) {
        ; The WebView owns only the twelve participant drafts. The dictionary is
        ; authoritative in NamesManager and must never be replaced by a stale,
        ; hidden dashboard document when a pending participant edit is confirmed.
        try NamesManager.RefreshExternalChanges(false)

        merged := RTrim(participantPayload, "`r`n")
        for entry in NamesManager.CollectionEntries() {
            name := Trim(entry.name)
            if (name = "")
                continue
            if (merged != "")
                merged .= "`n"
            merged .= name
        }
        return merged
    }

    static RevertNamesInWebView() {
        if !this.HasWindow() || !this.documentReady
            return

        try this.window.ExecuteScript("window.TypeMateRevertNames && window.TypeMateRevertNames()")
        catch as err
            AppErrorHandler.Report("Dashboard.RevertNamesInWebView", err)
    }

    static MarkNamesSavedInWebView() {
        if !this.HasWindow() || !this.documentReady
            return

        try this.window.ExecuteScript("window.TypeMateMarkNamesSaved && window.TypeMateMarkNamesSaved()")
        catch as err
            AppErrorHandler.Report("Dashboard.MarkNamesSavedInWebView", err)
    }

    static Hide(force := false) {
        if !force {
            this.RequestHide("hide")
            return
        }

        this.hideRequestPending := false
        this.StopSyncTimer()
        this.isVisible := false
        this.pendingOpen := false
        this.pendingHide := false
        this.pendingReferenceHwnd := 0
        this.hideGeneration += 1
        hideGeneration := this.hideGeneration

        if this.HasWindow() {
            hwnd := this.WindowHwnd()
            if hwnd {
                this.ClearTopmost(hwnd)
                ; Instant visual hide — style/VLC cleanup must not gate the toggle.
                try DllCall("ShowWindow", "Ptr", hwnd, "Int", 0) ; SW_HIDE
            }
        }

        SetTimer(ObjBindMethod(this, "FinishHide", hideGeneration), -1)
    }

    static FinishHide(hideGeneration, *) {
        if (hideGeneration != this.hideGeneration) || this.isVisible
            return

        if this.HasWindow() {
            try this.window.Hide()
            this.ApplyHiddenWindowStyles()
        }
        try DashboardTaskbarHost.Refresh()
        try AppController.RestoreVlcAfterDashboardHide()
    }

    static OnClose(guiObj) {
        this.Hide(true)
        return true
    }

    static ResetWindowState() {
        this.StopSyncTimer()
        this.nativeDialogActive := false
        this.StopNativeDialogMonitor()
        this.hideGeneration += 1
        oldWindow := this.window
        this.window := ""
        this.isVisible := false
        this.documentReady := false
        this.loadedDocumentStamp := ""
        this.pendingDocumentStamp := ""
        if IsObject(this.documentBootTimer)
            SetTimer(this.documentBootTimer, 0)
        this.layoutPrimed := false
        if IsObject(oldWindow)
            try oldWindow.Destroy()
    }

    static IsBusy() {
        return this.isCreating || this.isOpening
    }

    static IsOpen() {
        hwnd := this.WindowHwnd()
        return hwnd && this.isVisible && this.IsWindowActuallyVisible(hwnd)
    }

    static QueueOpen(referenceHwnd := 0) {
        this.pendingHide := false
        this.pendingOpen := true
        if referenceHwnd
            this.pendingReferenceHwnd := referenceHwnd
    }

    static QueueHide() {
        this.pendingOpen := false
        this.pendingReferenceHwnd := 0
        this.pendingHide := true
    }

    static FlushPendingOpen(*) {
        if this.IsBusy() || (this.pendingDocumentStamp != "" && !this.documentReady)
            return

        if this.pendingHide {
            this.pendingHide := false
            this.pendingOpen := false
            this.pendingReferenceHwnd := 0
            SetTimer(ObjBindMethod(this, "RequestHide", "queued"), -1)
            return
        }

        if !this.pendingOpen
            return

        referenceHwnd := this.pendingReferenceHwnd
        this.pendingOpen := false
        this.pendingReferenceHwnd := 0
        SetTimer(ObjBindMethod(this, "Open", referenceHwnd), -1)
    }

    static ConfigureWebViewResources() {
        try DirCreate(AppPaths.UserDataDir())
        try this.window.SetVirtualHostNameToFolderMapping("typemate.local", AppPaths.UserDataDir(), WebView2.HOST_RESOURCE_ACCESS_KIND
        .ALLOW)
    }

    static DocumentStamp() {
        try {
            if A_IsCompiled
                return FileGetTime(A_ScriptFullPath, "M")
            return FileGetTime(A_ScriptFullPath, "M") "|" FileGetTime(A_AhkPath, "M")
        } catch {
            return A_Now
        }
    }

    static EnsureDocumentReady() {
        stamp := this.DocumentStamp()
        if this.documentReady && this.loadedDocumentStamp = stamp
            return true
        if (this.pendingDocumentStamp = stamp)
            return true
        if !this.HasWindow()
            return false

        try {
            ; NavigateToString rejects ~1MB+ dashboard HTML (WebView2 2MB UTF-16 cap → 0x80070057).
            ; Serve via the existing typemate.local → UserDataDir mapping instead.
            this.ConfigureWebViewResources()
            htmlPath := AppPaths.UserDataFile("dashboard.html")
            html := this.Html()
            file := FileOpen(htmlPath, "w", "UTF-8-RAW")
            if !IsObject(file)
                throw Error("Не удалось открыть dashboard.html для записи.")
            try file.Write(html)
            finally file.Close()
            url := this.FileUrl(htmlPath)
            if (url = "")
                throw Error("Не удалось записать dashboard.html.")
            this.documentReady := false
            this.pendingDocumentStamp := stamp
            this.documentBootToken += 1
            this.window.Navigate(url "?v=" this.UrlEncodePath(stamp) "&boot=" this.documentBootToken)
            this.documentBootTimer := ObjBindMethod(this, "DocumentBootTimedOut", this.documentBootToken)
            SetTimer(this.documentBootTimer, -8000)
            return true
        } catch as err {
            AppErrorHandler.Report("Dashboard.Show", err)
            this.documentReady := false
            this.loadedDocumentStamp := ""
            this.pendingDocumentStamp := ""
            return false
        }
    }

    static AwaitingDocument(token) {
        return this.pendingDocumentStamp != "" && token = String(this.documentBootToken)
    }

    static CompleteDocumentBoot(token) {
        if !this.AwaitingDocument(token)
            return

        if IsObject(this.documentBootTimer)
            SetTimer(this.documentBootTimer, 0)
        this.loadedDocumentStamp := this.pendingDocumentStamp
        this.pendingDocumentStamp := ""
        this.documentReady := true
        this.FlushPendingOpen()
    }

    static DocumentBootTimedOut(token, *) {
        if !this.AwaitingDocument(String(token))
            return
        opening := this.pendingOpen
        this.pendingOpen := false
        this.pendingReferenceHwnd := 0
        this.ResetWindowState()
        if opening
            ThemedDialog.Alert("TypeMate", "Рабочая панель не успела загрузиться. Откройте её ещё раз.")
    }

    static DefaultBounds(referenceHwnd := 0) {
        if DashboardWindowSettings.IsOpenOnActiveMonitorEnabled()
            return WindowBounds.TargetBounds(referenceHwnd, true)

        return WindowBounds.PrimaryBounds(true)
    }

    static SetWindowBounds(bounds) {
        guiHwnd := this.PeekGuiHwnd()
        if !guiHwnd
            return

        WindowBounds.SetVisibleBounds(guiHwnd, bounds, WindowBounds.RevealFlags(false))
    }

    static FocusWebView(*) {
        if !this.isVisible || !this.IsWindowActuallyVisible()
            return

        try this.window.MoveFocus(0)
    }

    static BeginNativeDialog(*) {
        if !this.HasWindow()
            return

        try this.window.Gui.Opt("+OwnDialogs")
        this.nativeDialogActive := true
        this.StartNativeDialogMonitor()
        hwnd := this.WindowHwnd()
        if hwnd && this.isVisible && this.IsWindowActuallyVisible(hwnd) && !this.IsWindowMinimized(hwnd) {
            try WinActivate("ahk_id " hwnd)
            Sleep(20)
        }
    }

    static EndNativeDialog(*) {
        this.nativeDialogActive := false
        this.StopNativeDialogMonitor()
        if !this.HasWindow() || !this.isVisible
            return

        hwnd := this.WindowHwnd()
        if hwnd && this.IsWindowActuallyVisible(hwnd) && !this.IsWindowMinimized(hwnd)
            try WinActivate("ahk_id " hwnd)
        SetTimer(ObjBindMethod(this, "FocusWebView"), -80)
    }

    static StartNativeDialogMonitor() {
        if !IsObject(this.nativeDialogMonitorCallback)
            this.nativeDialogMonitorCallback := ObjBindMethod(this, "MonitorNativeDialog")
        SetTimer(this.nativeDialogMonitorCallback, 80)
        this.MonitorNativeDialog()
    }

    static StopNativeDialogMonitor() {
        if IsObject(this.nativeDialogMonitorCallback)
            SetTimer(this.nativeDialogMonitorCallback, 0)
    }

    static MonitorNativeDialog(*) {
        if !this.nativeDialogActive
            return

        if dialogHwnd := this.FindOwnedNativeDialog()
            this.RaiseNativeDialog(dialogHwnd)
    }

    static FindOwnedNativeDialog() {
        ownerHwnds := this.OwnerHwnds()
        if !ownerHwnds.Length
            return 0

        pid := DllCall("GetCurrentProcessId", "UInt")
        try windows := WinGetList("ahk_pid " pid)
        catch
            return 0

        for hwnd in windows {
            if this.IsDashboardHwnd(hwnd)
                continue

            try className := WinGetClass("ahk_id " hwnd)
            catch
                continue

            if className != "#32770"
                continue

            if !DllCall("IsWindowVisible", "Ptr", hwnd)
                continue

            if this.IsOwnedByAny(hwnd, ownerHwnds)
                return hwnd
        }

        return 0
    }

    static RaiseNativeDialog(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return false

        activeHwnd := DllCall("GetForegroundWindow", "Ptr")
        if this.IsDashboardHwnd(activeHwnd)
            try WinActivate("ahk_id " hwnd)

        return true
    }

    static OwnerHwnds() {
        result := []
        if hwnd := this.WindowHwnd()
            result.Push(hwnd)
        if guiHwnd := this.GuiHwnd() {
            if !this.ArrayHasValue(result, guiHwnd)
                result.Push(guiHwnd)
        }
        return result
    }

    static IsDashboardHwnd(hwnd) {
        hwnd := this.RootWindow(hwnd)
        if !hwnd
            return false

        for ownerHwnd in this.OwnerHwnds() {
            if this.RootWindow(ownerHwnd) = hwnd
                return true
        }

        return false
    }

    static IsOwnedByAny(childHwnd, ownerHwnds) {
        childHwnd := this.RootWindow(childHwnd)
        if !childHwnd
            return false

        for ownerHwnd in ownerHwnds {
            ownerHwnd := this.RootWindow(ownerHwnd)
            if ownerHwnd && this.IsOwnedBy(childHwnd, ownerHwnd)
                return true
        }

        return false
    }

    static IsOwnedBy(childHwnd, ownerHwnd) {
        childHwnd := this.RootWindow(childHwnd)
        ownerHwnd := this.RootWindow(ownerHwnd)
        if !childHwnd || !ownerHwnd || childHwnd = ownerHwnd
            return false

        currentHwnd := childHwnd
        loop 12 {
            try candidate := DllCall("GetWindow", "Ptr", currentHwnd, "UInt", 4, "Ptr") ; GW_OWNER
            catch
                return false

            candidate := this.RootWindow(candidate)
            if !candidate || candidate = currentHwnd
                return false
            if candidate = ownerHwnd
                return true

            currentHwnd := candidate
        }

        return false
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        catch
            return hwnd

        return root || hwnd
    }

    static ArrayHasValue(items, value) {
        for item in items {
            if item = value
                return true
        }
        return false
    }

    static IsWindowActuallyVisible(hwnd := 0) {
        if !hwnd
            hwnd := this.WindowHwnd()
        if !hwnd
            return false

        try {
            style := DllCall(A_PtrSize = 8 ? "GetWindowLongPtr" : "GetWindowLong", "Ptr", hwnd, "Int", -16, "Ptr")
            return (style & 0x10000000) != 0 && DllCall("IsWindowVisible", "Ptr", hwnd)
        }
        return false
    }

    static IsWindowMinimized(hwnd := 0) {
        if !hwnd
            hwnd := this.WindowHwnd()
        if !hwnd
            return false

        try return WinGetMinMax("ahk_id " hwnd) = -1
        return false
    }

    static OnWindowSize(guiObj, minMax, width, height) {
        if !this.isVisible
            return
        if (minMax = -1) {
            ; Minimizing must not block on WebView script / modal confirm.
            return
        }

        this.QueueWebViewSync()
    }

    static ResolvePendingNamesChangesGuarded() {
        if this.namesConfirmPending
            return

        this.namesConfirmPending := true
        try this.ResolvePendingNamesChanges()
        finally this.namesConfirmPending := false
    }

    static HasUnsavedNames() {
        if !this.HasWindow() || !this.documentReady
            return false

        try {
            result := this.window.ExecuteScript(
                "window.TypeMateHasDirtyNames && window.TypeMateHasDirtyNames() ? '1' : '0'")
            return result = "1"
        } catch as err {
            AppErrorHandler.Report("Dashboard.HasUnsavedNames", err)
            return false
        }
    }

    static QueueWebViewSync() {
        this.SyncWebViewBounds()
        for delay in [30, 120, 300]
            SetTimer(ObjBindMethod(this, "SyncWebViewBounds"), -delay)
    }

    static QueueJobSummaryRefresh() {
        if !IsObject(this.jobRefreshTimer)
            this.jobRefreshTimer := ObjBindMethod(DashboardBridge, "PostJobSummary")
        SetTimer(this.jobRefreshTimer, -1)
    }

    static QueueNamesSnapshotRefresh() {
        if !IsObject(this.namesRefreshTimer)
            this.namesRefreshTimer := ObjBindMethod(DashboardBridge, "PostNamesSnapshot")
        SetTimer(this.namesRefreshTimer, -1)
    }

    static SyncWebViewBounds(allowHiddenPrime := false, *) {
        if !this.HasWindow()
            return
        if !this.isVisible && !allowHiddenPrime && !this.layoutPrimed
            return

        try this.window.Gui.GetClientPos(, , &width, &height)
        catch
            return

        if (width <= 0 || height <= 0)
            return

        try this.window.Gui["WebViewTooContainer"].Move(0, 0, width, height)
        try {
            if IsObject(this.window)
                this.window.Fill()
        }
    }

    static StartSyncTimer() {
        if !IsObject(this.syncTimer)
            this.syncTimer := ObjBindMethod(this, "SyncWebViewBounds")

        SetTimer(this.syncTimer, 250)
    }

    static StopSyncTimer() {
        if IsObject(this.syncTimer)
            SetTimer(this.syncTimer, 0)
    }

    static ApplyWindowStyles() {
        this.ApplyShellWindowStyles(this.PeekWindowHwnd())
    }

    static ApplyShellWindowStyles(hwnd) {
        if !hwnd
            return

        getWindowLong := A_PtrSize = 8 ? "GetWindowLongPtr" : "GetWindowLong"
        setWindowLong := A_PtrSize = 8 ? "SetWindowLongPtr" : "SetWindowLong"
        styleIndex := -16
        exStyleIndex := -20
        appWindow := 0x40000
        toolWindow := 0x80
        caption := 0x00C00000
        sysMenu := 0x00080000
        thickFrame := 0x00040000
        minimizeBox := 0x00020000
        maximizeBox := 0x00010000
        frameChanged := 0x20
        noMove := 0x2
        noSize := 0x1
        noZOrder := 0x4
        noActivate := 0x10

        style := DllCall(getWindowLong, "Ptr", hwnd, "Int", styleIndex, "Ptr")
        style := style | caption | sysMenu | thickFrame | minimizeBox | maximizeBox
        DllCall(setWindowLong, "Ptr", hwnd, "Int", styleIndex, "Ptr", style, "Ptr")

        exStyle := DllCall(getWindowLong, "Ptr", hwnd, "Int", exStyleIndex, "Ptr")
        exStyle := (exStyle & ~toolWindow) | appWindow
        DllCall(setWindowLong, "Ptr", hwnd, "Int", exStyleIndex, "Ptr", exStyle, "Ptr")
        DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "UInt", frameChanged | noMove | noSize | noZOrder | noActivate)
        this.ApplyModernTitleBar(hwnd)
        this.ApplyWindowIcon(hwnd)
    }

    static EnsureTopmost(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return false

        try WinSetAlwaysOnTop(1, "ahk_id " hwnd)
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", -1 ; HWND_TOPMOST
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "UInt", 0x1 | 0x2 | 0x10 | 0x40) ; NOSIZE | NOMOVE | NOACTIVATE | SHOWWINDOW
        return true
    }

    static ClearTopmost(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        try WinSetAlwaysOnTop(0, "ahk_id " hwnd)
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", -2 ; HWND_NOTOPMOST
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "UInt", 0x1 | 0x2 | 0x10) ; NOSIZE | NOMOVE | NOACTIVATE
    }

    static ApplyHiddenWindowStyles() {
        this.ApplyHiddenShellStyles(this.PeekWindowHwnd())
    }

    static ApplyHiddenShellStyles(hwnd) {
        if !hwnd
            return

        getWindowLong := A_PtrSize = 8 ? "GetWindowLongPtr" : "GetWindowLong"
        setWindowLong := A_PtrSize = 8 ? "SetWindowLongPtr" : "SetWindowLong"
        exStyleIndex := -20
        appWindow := 0x40000
        toolWindow := 0x80
        frameChanged := 0x20
        noMove := 0x2
        noSize := 0x1
        noZOrder := 0x4
        noActivate := 0x10

        exStyle := DllCall(getWindowLong, "Ptr", hwnd, "Int", exStyleIndex, "Ptr")
        exStyle := (exStyle & ~appWindow) | toolWindow
        DllCall(setWindowLong, "Ptr", hwnd, "Int", exStyleIndex, "Ptr", exStyle, "Ptr")
        DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "UInt", frameChanged | noMove | noSize | noZOrder | noActivate)
    }

    static ApplyModernTitleBar(hwnd) {
        dark := 1
        try {
            if (DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 20, "Int*", dark, "Int", 4, "Int") != 0)
                DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 19, "Int*", dark, "Int", 4, "Int")
        } catch {
        }

        cornerPreference := 2
        try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 33, "Int*", cornerPreference, "Int", 4, "Int")

        captionColor := this.ColorRef(0x14171D)
        borderColor := this.ColorRef(0x2A303A)
        textColor := this.ColorRef(0xEEF2F7)
        try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 35, "Int*", captionColor, "Int", 4, "Int")
        try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 34, "Int*", borderColor, "Int", 4, "Int")
        try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 36, "Int*", textColor, "Int", 4, "Int")
    }

    static ColorRef(rgb) {
        return ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF)
    }

    static ApplyWindowIcon(hwnd) {
        iconPath := AppPaths.AppIconPath()
        if (iconPath = "" || !FileExist(iconPath))
            return

        if !this.largeIcon
            this.largeIcon := this.LoadIcon(iconPath, 32)
        if !this.smallIcon
            this.smallIcon := this.LoadIcon(iconPath, 16)

        if this.largeIcon
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 1, "Ptr", this.largeIcon, "Ptr") ; WM_SETICON, ICON_BIG
        if this.smallIcon
            DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x80, "Ptr", 0, "Ptr", this.smallIcon, "Ptr") ; WM_SETICON, ICON_SMALL
    }

    static LoadIcon(iconPath, size) {
        return DllCall("LoadImage"
            , "Ptr", 0
            , "Str", iconPath
            , "UInt", 1 ; IMAGE_ICON
            , "Int", size
            , "Int", size
            , "UInt", 0x10 ; LR_LOADFROMFILE
            , "Ptr")
    }

    static HasWindow() {
        return this.PeekWindowHwnd() != 0
    }

    static PeekWindowHwnd() {
        if !IsObject(this.window)
            return 0

        try hwnd := this.window.Hwnd
        catch
            return 0

        return (hwnd && DllCall("IsWindow", "Ptr", hwnd)) ? hwnd : 0
    }

    static PeekGuiHwnd() {
        if !IsObject(this.window)
            return 0

        try hwnd := this.window.Gui.Hwnd
        catch
            return 0

        return (hwnd && DllCall("IsWindow", "Ptr", hwnd)) ? hwnd : 0
    }

    static WindowHwnd() {
        return this.PeekWindowHwnd()
    }

    static GuiHwnd() {
        return this.PeekGuiHwnd()
    }


    static PostJobSummary() {
        return DashboardBridge.PostJobSummary()
    }

    static PostMediaActionSummary() {
        return DashboardBridge.PostMediaActionSummary()
    }

    static PostDependencySummary() {
        return DashboardBridge.PostDependencySummary()
    }

    static PostNamesResult(result) {
        return DashboardBridge.PostNamesResult(result)
    }

    static PostSettingsActionResult(result) {
        return DashboardBridge.PostSettingsActionResult(result)
    }

    static GlobalProgressSummary(jobSummary := "") {
        return DashboardBridge.GlobalProgressSummary(jobSummary)
    }

    static SummaryField(summary, propertyName, defaultValue := "") {
        return DashboardBridge.SummaryField(summary, propertyName, defaultValue)
    }

    static SummaryBool(summary, propertyName) {
        return DashboardBridge.SummaryBool(summary, propertyName)
    }

    static SummaryNumber(summary, propertyName, defaultValue := 0) {
        return DashboardBridge.SummaryNumber(summary, propertyName, defaultValue)
    }

    static PostHotkeysSnapshot(message := "") {
        return DashboardBridge.PostHotkeysSnapshot(message)
    }

    static DependencyStatuses() {
        return DashboardPanels.DependencyStatuses()
    }

    static DependencyStatusesJson(statuses) {
        return DashboardPanels.DependencyStatusesJson(statuses)
    }

    static NotificationCornerLabel(value) {
        return DashboardPanels.NotificationCornerLabel(value)
    }

    static GlobalProgressHtml() {
        return DashboardPanels.GlobalProgressHtml()
    }

    static CategoriesHtml() {
        return DashboardPanels.CategoriesHtml()
    }

    static HotstringSearchPlaceholder() {
        return DashboardPanels.HotstringSearchPlaceholder()
    }

    static HotstringCategoryOptionsHtml() {
        return DashboardPanels.HotstringCategoryOptionsHtml()
    }

    static ArchiveStatusText() {
        return DashboardPanels.ArchiveStatusText()
    }

    static ArchiveHtml() {
        return DashboardPanels.ArchiveHtml()
    }

    static NamesPanelHtml() {
        return DashboardPanels.NamesPanelHtml()
    }

    static NameCollectionStatusText() {
        return DashboardPanels.NameCollectionStatusText()
    }

    static NameCollectionPanelHtml() {
        return DashboardPanels.NameCollectionPanelHtml()
    }

    static HotkeysStatusText() {
        return DashboardPanels.HotkeysStatusText()
    }

    static HotkeysHtml() {
        return DashboardPanels.HotkeysHtml()
    }

    static JobPanelHtml() {
        return DashboardPanels.JobPanelHtml()
    }

    static MediaPanelHtml() {
        return DashboardPanels.MediaPanelHtml()
    }

    static VSCodePanelHtml() {
        return DashboardPanels.VSCodePanelHtml()
    }

    static VSCodeSettingsHtml() {
        return DashboardPanels.VSCodeSettingsHtml()
    }

    static DependenciesHtml() {
        return DashboardPanels.DependenciesHtml()
    }

    static SettingsHtml() {
        return DashboardPanels.SettingsHtml()
    }

    static HelpPanelHtml() {
        return DashboardPanels.HelpPanelHtml()
    }

    static Html() {
        html := DashboardShell.Template()

        brandIcon := AppUtil.ImageDataUri(AppPaths.AppIconPngPath(), "image/png")
        brandMark := brandIcon = "" ? "<span class='brand-mark' aria-hidden='true'>T</span>"
            : "<img class='brand-mark' src='" brandIcon "' alt=''>"
        html := StrReplace(html, "__BRAND_MARK__", brandMark)
        html := StrReplace(html, "__CSS__", this.Css())
        html := StrReplace(html, "__JS__", this.JavaScript())
        html := StrReplace(html, "__HOTSTRING_BOOTSTRAP_JSON__", this.ScriptJsonEscape(HotstringEditor.BootstrapJson()))
        html := StrReplace(html, "__NAMES_BOOTSTRAP_JSON__", this.ScriptJsonEscape(NamesManager.BootstrapJson()))
        html := StrReplace(html, "__GLOBAL_PROGRESS_HTML__", this.GlobalProgressHtml())
        html := StrReplace(html, "__CATEGORIES_HTML__", this.CategoriesHtml())
        html := StrReplace(html, "__HOTSTRING_SEARCH_PLACEHOLDER__", this.HtmlEscape(this.HotstringSearchPlaceholder()))
        html := StrReplace(html, "__HOTSTRING_CATEGORY_OPTIONS__", this.HotstringCategoryOptionsHtml())
        html := StrReplace(html, "__DEFAULT_HOTSTRING_CATEGORY__", this.HtmlEscape(HotstringSettings.DefaultCategoryId()))
        html := StrReplace(html, "__ARCHIVE_STATUS__", this.ArchiveStatusText())
        html := StrReplace(html, "__ARCHIVE_DOT_CLASS__", HotstringSettings.archivedCategories.Length ? "" :
            " is-hidden")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_CHECKED__", HotstringSettings.IsFeatureEnabled() ? " checked" :
            "")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_TAB_CLASS__", HotstringSettings.IsFeatureEnabled() ? "" :
            " is-feature-disabled")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_PANEL_CLASS__", HotstringSettings.IsFeatureEnabled() ? "" :
            " is-feature-disabled")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_DOT_CLASS__", HotstringSettings.IsFeatureEnabled() ? "" :
            " is-off")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_STATE_CLASS__", HotstringSettings.IsFeatureEnabled() ? " is-on" : "")
        html := StrReplace(html, "__HOTSTRINGS_FEATURE_STATE__", HotstringSettings.IsFeatureEnabled() ? "Включено" :
            "Выключено")
        html := StrReplace(html, "__NAMES_FEATURE_CHECKED__", NamesManager.IsFeatureEnabled() ? " checked" : "")
        html := StrReplace(html, "__NAMES_FEATURE_TAB_CLASS__", NamesManager.IsFeatureEnabled() ? "" : " is-feature-disabled")
        html := StrReplace(html, "__NAMES_FEATURE_PANEL_CLASS__", NamesManager.IsFeatureEnabled() ? "" : " is-feature-disabled")
        html := StrReplace(html, "__NAMES_FEATURE_DOT_CLASS__", NamesManager.IsFeatureEnabled() ? "" : " is-off")
        html := StrReplace(html, "__NAMES_FEATURE_STATE_CLASS__", NamesManager.IsFeatureEnabled() ? " is-on" : "")
        html := StrReplace(html, "__NAMES_FEATURE_STATE__", NamesManager.IsFeatureEnabled() ? "Включено" : "Выключено")
        html := StrReplace(html, "__ARCHIVE_HTML__", this.ArchiveHtml())
        html := StrReplace(html, "__NAMES_HTML__", this.NamesPanelHtml())
        html := StrReplace(html, "__HOTKEYS_STATUS__", this.HotkeysStatusText())
        html := StrReplace(html, "__HOTKEYS_HTML__", this.HotkeysHtml())
        html := StrReplace(html, "__FIXED_HOTKEYS_HTML__", DashboardPanels.FixedHotkeysHtml())
        html := StrReplace(html, "__JOB_HTML__", this.JobPanelHtml())
        html := StrReplace(html, "__MEDIA_HTML__", this.MediaPanelHtml())
        html := StrReplace(html, "__VSCODE_SETTINGS_HTML__", this.VSCodePanelHtml())
        html := StrReplace(html, "__DEPENDENCIES_HTML__", this.DependenciesHtml())
        html := StrReplace(html, "__SETTINGS_HTML__", this.SettingsHtml())
        html := StrReplace(html, "__SETTINGS_GEAR_MEDIA__", DashboardShell.SettingsGearButton("settingsMediaSection",
            "Настройки медиа и расшифровки"))
        html := StrReplace(html, "__QUICK_START_HTML__", DashboardQuickStart.Html())
        return StrReplace(html, "__HELP_HTML__", this.HelpPanelHtml())
    }

    static HtmlEscape(value) {
        value := StrReplace(value, "&", "&amp;")
        value := StrReplace(value, "<", "&lt;")
        value := StrReplace(value, ">", "&gt;")
        value := StrReplace(value, '"', "&quot;")
        return StrReplace(value, "'", "&#039;")
    }

    static ScriptJsonEscape(value) {
        value := StrReplace(value, "&", "\u0026")
        value := StrReplace(value, "<", "\u003c")
        return StrReplace(value, ">", "\u003e")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }

    static UrlDecode(value) {
        value := StrReplace(value, "+", " ")
        dataBuffer := Buffer(StrLen(value) * 4 + 4, 0)
        length := 0
        index := 1

        while (index <= StrLen(value)) {
            char := SubStr(value, index, 1)
            if (char = "%" && index + 2 <= StrLen(value)) {
                hex := SubStr(value, index + 1, 2)
                if RegExMatch(hex, "i)^[0-9a-f]{2}$") {
                    NumPut("UChar", this.HexByte(hex), dataBuffer, length)
                    length += 1
                    index += 3
                    continue
                }
            }

            charBuffer := Buffer(StrPut(char, "UTF-8"), 0)
            byteCount := StrPut(char, charBuffer, "UTF-8") - 1
            loop byteCount {
                NumPut("UChar", NumGet(charBuffer, A_Index - 1, "UChar"), dataBuffer, length)
                length += 1
            }
            index += 1
        }

        return StrGet(dataBuffer, length, "UTF-8")
    }

    static HexByte(hex) {
        digits := "0123456789ABCDEF"
        hex := StrUpper(hex)
        high := InStr(digits, SubStr(hex, 1, 1)) - 1
        low := InStr(digits, SubStr(hex, 2, 1)) - 1
        return high * 16 + low
    }

    static FileUrl(path) {
        if (path = "" || !FileExist(path))
            return ""

        dataRoot := RTrim(AppPaths.UserDataDir(), "\/")
        pathForCompare := StrLower(StrReplace(path, "/", "\"))
        rootForCompare := StrLower(StrReplace(dataRoot, "/", "\"))
        if (SubStr(pathForCompare, 1, StrLen(rootForCompare) + 1) = rootForCompare "\") {
            relativePath := SubStr(path, StrLen(dataRoot) + 2)
            return "https://typemate.local/" this.UrlEncodePath(StrReplace(relativePath, "\", "/"))
        }

        normalized := StrReplace(path, "\", "/")
        return "file:///" this.UrlEncodePath(normalized)
    }

    static MediaPreviewType(path) {
        SplitPath(path, , , &ext)
        ext := StrLower(ext)
        switch ext {
            case "avi", "m2t", "m2ts", "m4v", "mkv", "mov", "mp4", "mpeg", "mpg", "mts", "webm", "wmv":
                return "video"
            default:
                return "audio"
        }
    }

    static SpeakerNameRangeText() {
        count := NamesManager.Entries().Length
        return count > 1 ? "1-" count : "1"
    }

    static UrlEncodePath(value) {
        encoded := ""
        index := 1

        while (index <= StrLen(value)) {
            char := SubStr(value, index, 1)
            if RegExMatch(char, "^[A-Za-z0-9._~/:()-]$") {
                encoded .= char
            } else {
                charBuffer := Buffer(StrPut(char, "UTF-8"), 0)
                byteCount := StrPut(char, charBuffer, "UTF-8") - 1
                loop byteCount
                    encoded .= "%" Format("{:02X}", NumGet(charBuffer, A_Index - 1, "UChar"))
            }
            index += 1
        }

        return encoded
    }

    static Css() {
        return UiWebView.FoundationCss() . DashboardAppCss.Content()
    }

    static JavaScript() {
        return DashboardScript.Content()
    }
}

class DashboardTaskbarHost {
    static window := ""

    static Init(*) {
        this.Hide()
    }

    static Refresh(*) {
        this.Hide()
    }

    static HasBackgroundActivity() {
        try {
            if MediaActions.IsActive()
                return true
        }

        try {
            if IsObject(JobManager.RunningJob())
                return true
        }

        return false
    }

    static Hide(*) {
        if IsObject(this.window) {
            try {
                if hwnd := this.window.Hwnd
                    DllCall("ShowWindow", "Ptr", hwnd, "Int", 0) ; SW_HIDE
            }
            try this.window.Hide()
            try this.window.Destroy()
            this.window := ""
        }
    }
}

class DashboardWindowSettings {
    static section := "Dashboard"
    static initialized := false
    static openOnActiveMonitor := false

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.openOnActiveMonitor := this.ReadBool("openOnActiveMonitor", false)
        this.initialized := true
    }

    static IsOpenOnActiveMonitorEnabled() {
        if !this.initialized
            this.Init()

        return this.openOnActiveMonitor
    }

    static SetOpenOnActiveMonitorEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.openOnActiveMonitor := !!enabled
        IniWrite(this.openOnActiveMonitor ? "1" : "0", this.SettingsPath(), this.section, "openOnActiveMonitor")
        return this.openOnActiveMonitor
    }

    static ResetToDefaults() {
        if !this.initialized
            this.Init()

        this.openOnActiveMonitor := false
        IniWrite("0", this.SettingsPath(), this.section, "openOnActiveMonitor")
        return this.openOnActiveMonitor
    }

    static ReadBool(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, defaultValue ? "1" : "0")
        enabled := value = "1"
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, key)
        return enabled
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}
