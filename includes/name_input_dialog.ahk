class NameInputDialog {
    static shell := {}

    static OnShellMessage(message) {
        if IsObject(this.activePromptState) && this.activePromptState.result = ""
            this.OnMessage(this.activePromptState, message)
    }

    static CancelShell(*) {
        this.Resolve(this.activePromptState, "cancel")
    }

    static activePromptState := ""

    static Prompt(index, currentName, suggestions) {
        if IsObject(this.activePromptState)
            return ""
        if !this.CanUseWebView()
            return this.FallbackPrompt(index, currentName)

        state := { result: "", value: "", layoutHeight: 0, layoutSeq: 0, revealed: false }
        dialog := ""
        escHotkey := ""
        dialogHwnd := 0
        referenceHwnd := 0
        focusMonitor := ""
        this.activePromptState := state
        try {
            referenceHwnd := WinExist("A")
            html := this.Html(index, currentName, suggestions)
            script := this.Script(this.SuggestionsJson(suggestions))
            dialog := this.ReuseDialog(this.shell, html, "", script,
                ObjBindMethod(this, "OnShellMessage"), ObjBindMethod(this, "CancelShell"))
            dialog.Gui.Title := "Изменение имени участника №" index
            dialogHwnd := dialog.Hwnd
            escHotkey := this.InstallEscHotkey(dialogHwnd, state)

            if !this.ShowPrepared(dialog, 360, 124, referenceHwnd, state,
                () => this.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd)) {
                if (state.result != "")
                    return ""
                return this.FallbackPrompt(index, currentName)
            }
            focusMonitor := this.StartFocusLossMonitor(dialogHwnd, state)
            ; The editable field and personal names are ready before the large reference list.
            if state.HasOwnProp("needsNames")
                try dialog.PostWebMessageAsJson(NamesManager.GivenNamesJson())

            lastSeq := state.layoutSeq
            while (state.result = "" && IsObject(dialog)) {
                if (state.layoutSeq != lastSeq) {
                    lastSeq := state.layoutSeq
                    this.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd)
                }
                this.WaitForEvent()
            }

            return state.result = "save" ? state.value : ""
        } catch {
            return this.FallbackPrompt(index, currentName)
        } finally {
            this.StopFocusLossMonitor(focusMonitor)
            this.UninstallEscHotkey(dialogHwnd, escHotkey)
            if (IsObject(this.activePromptState) && ObjPtr(this.activePromptState) = ObjPtr(state))
                this.activePromptState := ""
            restoreEditorHwnd := this.CaptureEditorFocusTarget(dialogHwnd, referenceHwnd)
            this.ReleaseDialog(dialog, state)
            this.RestoreEditorFocus(restoreEditorHwnd)
        }
    }

    static CanUseWebView() {
        try return WebView2Runtime.IsInstalled() && FileExist(AppPaths.WebView2LoaderDll())
        return false
    }

    static FallbackPrompt(index, currentName) {
        result := InputBox("Введите имя участника.", "Изменение имени участника №" index, "w360 h125", currentName)
        return result.Result = "OK" ? NamesManager.CleanNameInput(result.Value) : ""
    }

    static OnMessage(state, message) {
        if this.ReadMeasuredWebViewLayout(state, message)
            return
        parts := StrSplit(message, "|", , 2)
        action := parts.Length >= 1 ? parts[1] : ""
        switch action {
            case "loadNames":
                state.needsNames := true
            case "save":
                state.value := parts.Length >= 2 ? NamesManager.CleanNameInput(this.UrlDecode(parts[2])) : ""
                state.result := "save"
            case "cancel":
                state.result := "cancel"
        }
    }

    static Resolve(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
    }

    static Html(index, currentName, suggestions) {
        html := "
        (
        <style>
            __DIALOG_TOKENS__
        </style>
        <main>
            <form id='form'>
                <span class='input-shell'>
                    <span class='inline-hint' id='inlineHint' aria-hidden='true'></span>
                    <input id='nameInput' type='text' maxlength='80' autocomplete='off' spellcheck='false' placeholder='Имя участника' aria-label='Имя участника' value='__CURRENT_NAME__'>
                </span>
            </form>
            <footer>
                <span class='footer-actions footer-actions--fill'>
                    <button class='primary' id='saveButton' form='form' type='submit'>Сохранить</button>
                </span>
            </footer>
        </main>
        )"
        html := StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
        return StrReplace(html, "__CURRENT_NAME__", this.HtmlEscape(currentName))
    }

    static InputScript() {
        return "
        (
        function cleanParticipantNameInput(value, batch = false) {
            return value.normalize('NFC').replace(/[\p{Pd}−]/gu, '-')
                .replace(/\t/gu, batch ? '\n' : ' ')
                .replace(/\p{Zs}/gu, ' ')
                .replace(batch ? /[^\p{L}\p{M}\p{Nd} ,;\n-]/gu : /[^\p{L}\p{M}\p{Nd} -]/gu, '');
        }

        function filterParticipantNameInput(input, batch = false) {
            function clean() {
                const value = input.value;
                const cleaned = cleanParticipantNameInput(value, batch);
                if (value === cleaned) return false;
                const start = cleanParticipantNameInput(value.slice(0, input.selectionStart), batch).length;
                const end = cleanParticipantNameInput(value.slice(0, input.selectionEnd), batch).length;
                input.value = cleaned;
                input.setSelectionRange(start, end);
                return true;
            }
            input.addEventListener('input', function (event) {
                if (!event.isComposing) clean();
            });
            input.addEventListener('compositionend', function () {
                if (clean()) input.dispatchEvent(new Event('input', { bubbles: true }));
            });
        }

        function participantNameInputValue(value) {
            const clean = cleanParticipantNameInput(value).trim().replace(/ +/g, ' ');
            return /[\p{L}\p{Nd}]/u.test(clean) ? clean : '';
        }

        function indexReferenceNames(text) {
            const index = new Map();
            for (const name of String(text || '').split(/\r?\n/u)) {
                if (!name) continue;
                const key = inlineCompletionKey(name);
                if (!index.has(key[0])) index.set(key[0], []);
                index.get(key[0]).push({ name, key });
            }
            return index;
        }

        function participantNameCompletions(value, localNames, referenceIndex, limit = 1) {
            const key = inlineCompletionKey(value);
            if (!key || value !== value.trim()) return [];
            const local = localNames.map(participantNameInputValue).filter(Boolean)
                .map(name => ({ name, key: inlineCompletionKey(name) }));
            const reference = referenceIndex.get(key[0]) || [];
            if (limit === 1 && (local.some(entry => entry.key === key) || reference.some(entry => entry.key === key))) return [];
            const result = new Map();
            for (const entries of [local, reference]) {
                for (const entry of entries) {
                    if (entry.key.startsWith(key) && !result.has(entry.key)) result.set(entry.key, entry.name);
                    if (result.size >= limit) return Array.from(result.values());
                }
            }
            return Array.from(result.values());
        }

        )"
    }

    static Script(suggestionsJson) {
        script := "
        (
        const suggestions = __SUGGESTIONS__;
        const store = window.parent;
        const input = document.getElementById('nameInput');
        const form = document.getElementById('form');
        const saveButton = document.getElementById('saveButton');
        const inlineHint = document.getElementById('inlineHint');

        function syncSaveButton() {
            saveButton.disabled = !participantNameInputValue(input.value);
        }

        function findInlineSuggestion(value) {
            return participantNameCompletions(value, suggestions, store.referenceIndex || new Map())[0] || '';
        }

        filterParticipantNameInput(input);
        const refreshHint = attachInlineInputCompletion(input, findInlineSuggestion, { hint: inlineHint, arrowRight: true });
        chrome.webview.addEventListener('message', function (event) {
            if (typeof event.data !== 'string') return;
            store.referenceIndex = indexReferenceNames(event.data);
            refreshHint();
        });
        if (!store.referenceIndex) chrome.webview.postMessage('loadNames');
        input.addEventListener('input', syncSaveButton);
        form.addEventListener('submit', function (event) {
            event.preventDefault();
            const value = participantNameInputValue(input.value);
            if (!value) {
                syncSaveButton();
                input.focus();
                return;
            }
            chrome.webview.postMessage('save|' + encodeURIComponent(value));
        });
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                event.preventDefault();
                chrome.webview.postMessage('cancel');
            }
        }, true);
        syncSaveButton();
        input.focus();
        input.select();
        )"
        return UiWebView.InlineCompletionScript() . this.InputScript()
            . StrReplace(script, "__SUGGESTIONS__", StrReplace(suggestionsJson, "<", "\u003c"))
            . UiWebView.ObserveDialogHeightScript()
    }

    static SuggestionsJson(values) {
        json := "["
        seen := Map()
        for value in values {
            name := Trim(value)
            if (name = "")
                continue
            key := StrLower(StrReplace(name, "ё", "е"))
            if seen.Has(key)
                continue
            seen[key] := true
            json .= (json = "[" ? "" : ",") '"' AppUtil.JsonEscape(name) '"'
        }
        return json "]"
    }

    static Bounds(width, height, referenceHwnd := 0) {
        monitor := this.MonitorForReference(referenceHwnd)

        try MonitorGet(monitor, &left, &top, &right, &bottom)
        catch {
            left := 0
            top := 0
            right := A_ScreenWidth
            bottom := A_ScreenHeight
        }

        scale := this.DpiScale(referenceHwnd)
        margin := 48
        width := Min(Round(width * scale), Max(420, (right - left) - margin * 2))
        height := Min(Round(height * scale), Max(260, (bottom - top) - margin * 2))

        return {
            x: left + Floor(((right - left) - width) / 2),
            y: top + Floor(((bottom - top) - height) / 2),
            w: width,
            h: height
        }
    }

    ; A single idle renderer serves the local forms. Never put a visible or
    ; half-loaded dialog back into circulation. Nested prompts get their own host.
    static idleHost := ""

    static PrepareHost(*) {
        if IsObject(this.idleHost) || !Dashboard.HasWindow()
            return
        try {
            dialog := this.CreateHost()
            if IsObject(this.idleHost)
                this.DestroyDialog(dialog)
            else
                this.idleHost := dialog
        }
    }

    static CreateHost(page := "", prefix := "", onMessage := "", cancel := "") {
        WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
        environment := 0
        try environment := Dashboard.HasWindow() ? Dashboard.window.Environment : 0
        host := "
        (
        const frame = document.querySelector('iframe');
        chrome.webview.addEventListener('message', ({data}) => {
            if (typeof data?.page === 'string') frame.srcdoc = data.page;
            else frame.contentWindow.dispatchEvent(new MessageEvent('message', {data}));
        });
        chrome.webview.postMessage('host-ready');
        )"
        dialog := WebViewToo("<iframe title='TypeMate' srcdoc='" this.HtmlEscape(page) "'></iframe>",
            "body{margin:0;background:#111318}iframe{display:block;border:none;width:100%;height:100vh}", host, false, environment, 4500)
        try {
            ; No caption, taskbar entry or activation while the empty host is idle.
            dialog.Opt("-DPIScale +ToolWindow -Caption -Resize -MinimizeBox -MaximizeBox")
            try dialog.DefaultBackgroundColor := "111318"
            dialog.Gui.BackColor := "111318"
            messages := {prefix: prefix, ready: false, receive: onMessage, cancel: cancel}
            dialog.dialogMessages := messages
            dialog.WebMessageReceived(ObjBindMethod(this, "DispatchDialogMessage", messages))
            close := (*) => IsObject(messages.cancel) && messages.cancel.Call()
            dialog.Gui.OnEvent("Close", close)
            dialog.Gui.OnEvent("Escape", close)
            return dialog
        } catch as err {
            this.DestroyDialog(dialog)
            throw err
        }
    }

    static ReuseDialog(shell, html, css, script, onMessage, cancel) {
        static sequence := 0
        prefix := ++sequence "|"
        ; A fresh document resets input, undo, timers and handlers. A late event
        ; from the previous document cannot submit or resize the next one.
        script := "((chrome) => {`n" script "`n})({webview: {"
            . "postMessage: value => parent.chrome.webview.postMessage('" prefix "' + value),"
            . "addEventListener: (type, callback) => window.addEventListener(type, callback)}});"
        page := Format(WebViewToo.Template.Framework, html, css, script)
        dialog := this.idleHost
        this.idleHost := ""
        if IsObject(dialog) {
            try {
                if !dialog.dialogMessages.ready
                    throw Error("WebView is not ready")
                dialog.dialogMessages.prefix := prefix
                dialog.dialogMessages.receive := onMessage
                dialog.dialogMessages.cancel := cancel
                dialog.PostWebMessageAsJson('{"page":"' AppUtil.JsonEscape(page) '"}')
            } catch {
                this.DestroyDialog(dialog)
                dialog := ""
            }
        }
        if !IsObject(dialog)
            dialog := this.CreateHost(page, prefix, onMessage, cancel)
        try {
            dialog.layoutCache := shell
            if !dialog.HasOwnProp("hasCaption") {
                previousDelay := A_WinDelay
                SetWinDelay(-1)
                try {
                    dialog.Opt("+AlwaysOnTop +SysMenu +Caption -ToolWindow -MinimizeBox -MaximizeBox -Resize +Border")
                    this.ApplyWindowChrome(dialog.Hwnd)
                    dialog.hasCaption := true
                } finally SetWinDelay(previousDelay)
            }
            return dialog
        } catch as err {
            this.DestroyDialog(dialog)
            throw err
        }
    }

    static ReleaseDialog(dialog, state) {
        if !IsObject(dialog)
            return
        messages := dialog.dialogMessages
        messages.prefix := ""
        messages.receive := ""
        messages.cancel := ""
        this.HideDialog(dialog)
        if state.revealed && !IsObject(this.idleHost) && !DllCall("IsWindowVisible", "Ptr", dialog.Hwnd) {
            try {
                dialog.PostWebMessageAsJson('{"page":""}')
                this.idleHost := dialog
                return
            }
        }
        this.DestroyDialog(dialog)
    }

    static DispatchDialogMessage(messages, sender, args) {
        try message := args.TryGetWebMessageAsString()
        catch
            return
        if (message = "host-ready") {
            messages.ready := true
            return
        }
        prefix := messages.prefix
        if (prefix != "" && InStr(message, prefix) = 1)
            messages.receive.Call(SubStr(message, StrLen(prefix) + 1))
    }

    ; Keep composing the WebView on its target monitor while its first layout settles.
    static ShowPrepared(dialog, width, height, referenceHwnd, state, applyLayout := "") {
        bounds := this.Bounds(width, height, referenceHwnd)
        hwnd := dialog.Hwnd
        originalHeight := bounds.h
        cache := dialog.HasOwnProp("layoutCache") ? dialog.layoutCache : ""
        if IsObject(cache) && cache.HasOwnProp("size") && cache.size.w = bounds.w && cache.size.h = bounds.h
            bounds.h := cache.size.measured
        cloaked := this.SetCloaked(hwnd, true)
        previousDelay := A_WinDelay
        SetWinDelay(-1)
        try {
            try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 3, "Int*", 1, "UInt", 4)
            x := cloaked ? bounds.x : -32000
            y := cloaked ? bounds.y : -32000
            if (dialog.Gui.BackColor = "000000")
                dialog.Gui.BackColor := "111318"
            dialog.Gui.Show("x" x " y" y " w" bounds.w " h" bounds.h " NoActivate")
            try dialog.Fill()
            if !this.WaitForInitialLayout(state, applyLayout)
                return false

            if IsObject(cache) {
                WinGetClientPos(, , , &measuredHeight, hwnd)
                cache.size := {w: bounds.w, h: originalHeight, measured: measuredHeight}
            }
            this.CenterWindow(hwnd, referenceHwnd)
            if cloaked {
                try DllCall("dwmapi\DwmFlush", "Int")
                if !this.SetCloaked(hwnd, false)
                    return false
                cloaked := false
            }
            state.revealed := true
            this.ActivateAndFocus(dialog)
            return true
        } finally {
            SetWinDelay(previousDelay)
            if !state.HasOwnProp("revealed") || !state.revealed {
                try dialog.Gui.Hide()
                if cloaked
                    this.SetCloaked(hwnd, false)
            }
        }
    }

    static SetCloaked(hwnd, cloaked) {
        try return DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 13, "Int*", !!cloaked, "UInt", 4, "Int") = 0
        return false
    }

    ; Pump AHK callbacks as soon as a WebView or window event arrives, without
    ; polling a busy loop. The timeout keeps timers and focus checks responsive.
    static WaitForEvent() {
        DllCall("MsgWaitForMultipleObjectsEx", "UInt", 0, "Ptr", 0, "UInt", 25, "UInt", 0x04FF, "UInt", 0)
        Sleep(-1)
    }

    static WaitForInitialLayout(state, applyLayout := "") {
        deadline := A_TickCount + 1500
        lastSeq := 0
        settledSince := 0
        while (state.result = "" && A_TickCount < deadline) {
            if (lastSeq != state.layoutSeq) {
                lastSeq := state.layoutSeq
                if (IsObject(applyLayout) && applyLayout.Call())
                    settledSince := A_TickCount
            }
            ; Allow the renderer to paint the resized client area before uncloaking.
            if (lastSeq && (!settledSince || A_TickCount - settledSince >= 32))
                return true
            this.WaitForEvent()
        }
        return false
    }

    static MonitorForReference(referenceHwnd := 0) {
        try return WindowBounds.MonitorForWindow(referenceHwnd)
        try return MonitorGetPrimary()
        return 1
    }

    static CenterWindow(hwnd, referenceHwnd := 0) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        monitor := this.MonitorForReference(referenceHwnd)
        try MonitorGet(monitor, &left, &top, &right, &bottom)
        catch {
            left := 0
            top := 0
            right := A_ScreenWidth
            bottom := A_ScreenHeight
        }

        try WinGetPos(, , &width, &height, hwnd)
        catch
            return

        x := left + Floor(((right - left) - width) / 2)
        y := top + Floor(((bottom - top) - height) / 2)
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", -1 ; HWND_TOPMOST
            , "Int", x
            , "Int", y
            , "Int", 0
            , "Int", 0
            , "UInt", 0x1 | 0x10) ; NOSIZE | NOACTIVATE
    }

    static ReadMeasuredWebViewLayout(state, message) {
        if !RegExMatch(message, "^layout\|([1-9][0-9]{0,8})$", &match)
            return false
        state.layoutHeight := Integer(match[1])
        state.layoutSeq += 1
        return true
    }

    static ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd := 0) {
        if !IsObject(dialog) || state.layoutHeight <= 0
            return false
        try hwnd := dialog.Hwnd
        catch
            return false
        height := state.layoutHeight
        try {
            MonitorGetWorkArea(this.MonitorForReference(referenceHwnd ? referenceHwnd : hwnd), , &top, , &bottom)
            height := Min(height, Floor((bottom - top) * 0.90))
        }
        return this.ResizeClientAtomic(dialog, 0, height, referenceHwnd, state.revealed ? "center" : "preserve")
    }

    static ResizeClientAtomic(dialog, targetClientWidth, targetClientHeight, referenceHwnd := 0, anchor := "preserve") {
        if !IsObject(dialog)
            return false
        try hwnd := dialog.Hwnd
        catch
            return false
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return false

        currentClientWidth := 0
        currentClientHeight := 0
        try WinGetClientPos(, , &currentClientWidth, &currentClientHeight, hwnd)
        catch
            return false
        if (currentClientWidth <= 0 || currentClientHeight <= 0)
            return false

        targetClientWidth := IsNumber(targetClientWidth) && targetClientWidth > 0
            ? Round(targetClientWidth)
            : currentClientWidth
        targetClientHeight := IsNumber(targetClientHeight) && targetClientHeight > 0
            ? Round(targetClientHeight)
            : currentClientHeight
        if (Abs(currentClientWidth - targetClientWidth) <= 1
            && Abs(currentClientHeight - targetClientHeight) <= 1)
            return false

        windowX := 0
        windowY := 0
        windowWidth := 0
        windowHeight := 0
        try WinGetPos(&windowX, &windowY, &windowWidth, &windowHeight, hwnd)
        catch
            return false
        if (windowWidth <= 0 || windowHeight <= 0)
            return false

        targetWindowWidth := Max(1, windowWidth + targetClientWidth - currentClientWidth)
        targetWindowHeight := Max(1, windowHeight + targetClientHeight - currentClientHeight)
        targetWindowX := windowX
        targetWindowY := windowY

        anchor := StrLower(Trim(anchor))
        if (anchor = "center" || anchor = "top") {
            monitor := this.MonitorForReference(referenceHwnd ? referenceHwnd : hwnd)
            try MonitorGetWorkArea(monitor, &workLeft, &workTop, &workRight, &workBottom)
            catch {
                workLeft := 0
                workTop := 0
                workRight := A_ScreenWidth
                workBottom := A_ScreenHeight
            }

            if (anchor = "center") {
                targetWindowX := workLeft + Round(((workRight - workLeft) - targetWindowWidth) / 2)
                targetWindowY := workTop + Round(((workBottom - workTop) - targetWindowHeight) / 2)
            }
            if (targetWindowWidth <= workRight - workLeft)
                targetWindowX := Max(workLeft, Min(targetWindowX, workRight - targetWindowWidth))
            else
                targetWindowX := workLeft
            if (targetWindowHeight <= workBottom - workTop)
                targetWindowY := Max(workTop, Min(targetWindowY, workBottom - targetWindowHeight))
            else
                targetWindowY := workTop
        }

        flags := 0x4 | 0x10 ; SWP_NOZORDER | SWP_NOACTIVATE
        if !DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", targetWindowX
            , "Int", targetWindowY
            , "Int", targetWindowWidth
            , "Int", targetWindowHeight
            , "UInt", flags)
            return false
        try dialog.Fill()
        return true
    }

    static ClearTopmost(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        try DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
    }

    static ApplyWindowChrome(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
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
        style := (style | caption | sysMenu) & ~thickFrame & ~minimizeBox & ~maximizeBox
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
        try Dashboard.ApplyModernTitleBar(hwnd)
        try Dashboard.ApplyWindowIcon(hwnd)
    }

    static ActivateAndFocus(dialog, *) {
        if !IsObject(dialog)
            return

        try hwnd := dialog.Hwnd
        catch
            return

        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        try WinSetAlwaysOnTop(1, "ahk_id " hwnd)
        try WinActivate("ahk_id " hwnd)
        try dialog.MoveFocus(0)
    }

    static StartFocusLossMonitor(hwnd, state) {
        if !hwnd
            return ""

        monitor := ObjBindMethod(this, "MonitorFocusLoss", hwnd, state, A_TickCount)
        SetTimer(monitor, 70)
        return monitor
    }

    static StopFocusLossMonitor(monitor) {
        if IsObject(monitor)
            SetTimer(monitor, 0)
    }

    static MonitorFocusLoss(hwnd, state, openedAt, *) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd) {
            this.Resolve(state, "cancel")
            return
        }

        if (A_TickCount - openedAt < 250)
            return

        foregroundHwnd := DllCall("GetForegroundWindow", "Ptr")
        if !foregroundHwnd
            return

        rootForegroundHwnd := this.RootWindow(foregroundHwnd)
        rootDialogHwnd := this.RootWindow(hwnd)
        if (rootForegroundHwnd = rootDialogHwnd || DllCall("IsChild", "Ptr", rootDialogHwnd, "Ptr", foregroundHwnd))
            return

        this.Resolve(state, "cancel")
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
        return root || hwnd
    }

    static CaptureEditorFocusTarget(dialogHwnd, referenceHwnd := 0) {
        if !dialogHwnd || !this.IsDialogHotkeyScope(dialogHwnd)
            return 0

        referenceHwnd := this.RootWindow(referenceHwnd)
        try {
            if AppController.IsUsableVscodeWindow(referenceHwnd)
                return referenceHwnd
            return AppController.ResolveVlcReferenceEditor(referenceHwnd)
        } catch {
            return 0
        }
    }

    static RestoreEditorFocus(editorHwnd) {
        editorHwnd := this.RootWindow(editorHwnd)
        try {
            if !AppController.IsUsableVscodeWindow(editorHwnd)
                return false

            this.ActivateEditorWindow(editorHwnd)
            ; Seelen can briefly take foreground after a window disappears.
            ; Recheck only for known transient owners so a real user switch is preserved.
            for delay in [90, 240]
                SetTimer(ObjBindMethod(this, "RestoreEditorFocusIfTransient", editorHwnd), -delay)
            return true
        } catch {
            return false
        }
    }

    static RestoreEditorFocusIfTransient(editorHwnd, *) {
        editorHwnd := this.RootWindow(editorHwnd)
        try {
            if !AppController.IsUsableVscodeWindow(editorHwnd)
                return false

            foregroundHwnd := this.RootWindow(WinExist("A"))
            if (foregroundHwnd = editorHwnd)
                return true
            if foregroundHwnd
                && !AppController.IsTypeMateOwnedWindow(foregroundHwnd)
                && !AppController.IsTransientSystemWindow(foregroundHwnd)
                && !AppController.IsVlcWindowForeground(foregroundHwnd)
                return false

            return this.ActivateEditorWindow(editorHwnd)
        } catch {
            return false
        }
    }

    static ActivateEditorWindow(editorHwnd) {
        WinActivate("ahk_id " editorHwnd)
        if WinActive("ahk_id " editorHwnd)
            return true

        DllCall("SetForegroundWindow", "Ptr", editorHwnd)
        return !!WinActive("ahk_id " editorHwnd)
    }

    static DpiScale(referenceHwnd := 0) {
        dpi := 96
        if referenceHwnd {
            try dpi := DllCall("GetDpiForWindow", "Ptr", referenceHwnd, "UInt")
        }
        if !dpi || dpi = 96 {
            try dpi := A_ScreenDPI
        }
        if !dpi || dpi = 96 {
            try {
                hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
                if hdc {
                    dpi := DllCall("GetDeviceCaps", "Ptr", hdc, "Int", 88, "Int") ; LOGPIXELSX
                    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
                }
            }
        }
        if !dpi
            dpi := 96
        return Max(1, dpi / 96)
    }

    static InstallEscHotkey(hwnd, state) {
        if !hwnd
            return ""

        handler := ObjBindMethod(this, "ResolveIfDialogActive", hwnd, state, "cancel")
        try {
            HotIf (*) => this.IsDialogHotkeyScope(hwnd)
            Hotkey("~Esc", handler, "On")
            HotIf
            return handler
        } catch {
            return ""
        }
    }

    static IsDialogHotkeyScope(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return false

        foregroundHwnd := DllCall("GetForegroundWindow", "Ptr")
        if !foregroundHwnd
            return false

        rootForegroundHwnd := this.RootWindow(foregroundHwnd)
        rootDialogHwnd := this.RootWindow(hwnd)
        return rootForegroundHwnd = rootDialogHwnd || DllCall("IsChild", "Ptr", rootDialogHwnd, "Ptr", foregroundHwnd)
    }

    static UninstallEscHotkey(hwnd, handler) {
        if !hwnd || !IsObject(handler)
            return

        try {
            HotIf (*) => this.IsDialogHotkeyScope(hwnd)
            Hotkey("~Esc", "Off")
            HotIf
        }
    }

    static ResolveIfDialogActive(hwnd, state, result, *) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        foregroundHwnd := DllCall("GetForegroundWindow", "Ptr")
        if !foregroundHwnd
            return

        rootForegroundHwnd := this.RootWindow(foregroundHwnd)
        rootDialogHwnd := this.RootWindow(hwnd)
        if (rootForegroundHwnd = rootDialogHwnd || DllCall("IsChild", "Ptr", rootDialogHwnd, "Ptr", foregroundHwnd))
            this.Resolve(state, result)
    }

    static HideDialog(dialog) {
        if !IsObject(dialog)
            return

        try hwnd := dialog.Hwnd
        catch
            hwnd := 0

        if hwnd && DllCall("IsWindow", "Ptr", hwnd) {
            this.ClearTopmost(hwnd)
            try DllCall("SetWindowPos"
                , "Ptr", hwnd
                , "Ptr", 0
                , "Int", -32000
                , "Int", -32000
                , "Int", 0
                , "Int", 0
                , "UInt", 0x1 | 0x4 | 0x10 | 0x80) ; NOSIZE | NOZORDER | NOACTIVATE | HIDEWINDOW
            try DllCall("ShowWindow", "Ptr", hwnd, "Int", 0) ; SW_HIDE
        }
        try dialog.Hide()
    }

    static DestroyDialog(dialog, *) {
        if IsObject(dialog)
            try dialog.Destroy()
    }

    static HtmlEscape(value) {
        value := StrReplace(value, "&", "&amp;")
        value := StrReplace(value, "<", "&lt;")
        value := StrReplace(value, ">", "&gt;")
        value := StrReplace(value, '"', "&quot;")
        return StrReplace(value, "'", "&#39;")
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
}
