class ThemedDialog {
    static activeGui := ""
    static activeState := ""
    static numberError := "Укажите число минут больше нуля в пределах записи."

    static WebViewDesignTokensCss() {
        return UiWebView.StylesForDialog()
    }

    static Alert(title, message, buttonText := "ОК", details := "") {
        this.Confirm(title, message, buttonText, "", details)
    }

    static Confirm(title, message, primaryText := "Да", secondaryText := "Нет", details := "", preferCancel := false, referenceHwnd := 0) {
        if this.CanUseWebView()
            return this.ConfirmWebView(title, message, primaryText, secondaryText, details, preferCancel, referenceHwnd)
        return this.ConfirmNative(title, message, primaryText, secondaryText, details, preferCancel)
    }

    static CanUseWebView() {
        try return WebView2Runtime.IsInstalled() && FileExist(AppPaths.WebView2LoaderDll())
        return false
    }

    static PromptNumber(title, label, submitText, numberInput) {
        if IsObject(this.activeState)
            return ""

        if this.CanUseWebView() {
            try {
                state := this.ShowWebView(title, label, submitText, "Отмена", "", false, numberInput)
                return state.value
            } catch as err {
                AppErrorHandler.Report("ThemedDialog.PromptNumber", err)
            }
        }
        return this.PromptNumberNative(title, label, submitText, numberInput)
    }

    static PromptNumberNative(title, label, submitText, numberInput) {
        state := { result: "", value: "" }
        dialog := Gui("+AlwaysOnTop +ToolWindow +Border", title)
        dialog.BackColor := UiNative.SurfaceModal
        dialog.MarginX := UiNative.DialogPadding
        dialog.MarginY := UiNative.DialogPadding
        this.activeGui := dialog
        this.activeState := state

        try {
            dialog.SetFont("s11 c" UiNative.Text, "Segoe UI")
            dialog.AddText("xm ym w360 BackgroundTrans", numberInput.source != "" ? numberInput.source : "Запись в VLC")
            dialog.AddText("xm y+8 w360 BackgroundTrans", label)
            input := dialog.AddEdit("xm y+7 w360 h32 Limit12 Background" UiNative.Panel)
            dialog.SetFont("s10 c" UiNative.Muted)
            feedback := dialog.AddText("xm y+8 w360 r2 BackgroundTrans", "")
            progress := dialog.AddProgress("xm y+4 w360 h4 Range0-1000")
            dialog.SetFont("s10 c" UiNative.Text)
            cancel := dialog.AddButton("xm+124 y+10 w110 h32", "Отмена")
            submit := dialog.AddButton("x+8 yp w118 h32 Default", submitText)
            cancel.OnEvent("Click", (*) => this.Resolve(dialog, state, "cancel"))
            dialog.OnEvent("Escape", (*) => this.Resolve(dialog, state, "cancel"))
            dialog.OnEvent("Close", (*) => this.Resolve(dialog, state, "cancel"))
            submit.OnEvent("Click", (*) => this.SubmitNumber(dialog, state, input, feedback, numberInput.parse))
            update := (*) => this.UpdateNumberPreview(numberInput, input, feedback, progress, submit)
            input.OnEvent("Change", update)
            update()

            dialog.Show("AutoSize Center")
            input.Focus()
            while (state.result = "")
                Sleep(20)
            return state.value
        } finally {
            this.activeState := ""
            this.activeGui := ""
            try dialog.Destroy()
        }
    }

    static UpdateNumberPreview(numberInput, input, feedback, progress, submit) {
        target := numberInput.parse.Call(input.Value)
        valid := IsNumber(target)
        progress.Value := valid ? Round(1000 * target / numberInput.duration) : 0
        submit.Enabled := valid
        feedback.Text := valid
            ? "Позиция в VLC  " numberInput.format.Call(target) " / " numberInput.format.Call(numberInput.duration)
            : (Trim(input.Value) = "" ? "Позиция в VLC появится после ввода минут." : this.numberError)
    }

    static SubmitNumber(dialog, state, input, feedback, parseValue) {
        value := parseValue.Call(input.Value)
        if !IsNumber(value) {
            feedback.Text := this.numberError
            input.Focus()
            return
        }
        state.value := value
        this.Resolve(dialog, state, "confirm")
    }

    static ConfirmWebView(title, message, primaryText := "Да", secondaryText := "Нет", details := "", preferCancel := false, referenceHwnd := 0) {
        try {
            state := this.ShowWebView(title, message, primaryText, secondaryText, details, preferCancel, "", referenceHwnd)
            return state.result = "confirm"
        } catch as err {
            AppErrorHandler.Report("ThemedDialog.ConfirmWebView", err)
            return this.ConfirmNative(title, message, primaryText, secondaryText, details, preferCancel)
        }
    }

    static ShowWebView(title, message, primaryText, secondaryText, details, preferCancel, numberInput := "", referenceHwnd := 0) {
        state := { result: "", value: "", layoutBottom: 0, layoutInner: 0, layoutSeq: 0, revealed: false }
        dialog := ""
        escHotkey := ""
        dialogHwnd := 0
        focusMonitor := ""
        try {
            this.CloseActive("cancel")
            try Dashboard.BeginNativeDialog()
            if !referenceHwnd && !IsObject(numberInput)
                try referenceHwnd := Dashboard.WindowHwnd()
            if !referenceHwnd
                referenceHwnd := WinExist("A")

            WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
            dialog := WebViewToo(this.Html(title, message, primaryText, secondaryText, details, numberInput), this.HostCss(), this.Script(preferCancel), false)
            try dialog.DefaultBackgroundColor := "111318"
            dialog.Opt("-DPIScale +AlwaysOnTop +SysMenu +Caption -ToolWindow -MinimizeBox -MaximizeBox -Resize +Border")
            dialog.Gui.Title := title != "" ? title : "TypeMate"
            dialog.WebMessageReceived(ObjBindMethod(this, "OnWebMessage", state, dialog, numberInput))
            dialog.Gui.OnEvent("Close", (*) => this.ResolveWeb(state, "cancel"), 1)
            dialog.Gui.OnEvent("Escape", (*) => this.ResolveWeb(state, "cancel"), 1)
            dialogHwnd := dialog.Hwnd
            escHotkey := NameInputDialog.InstallEscHotkey(dialogHwnd, state)

            this.activeGui := dialog
            this.activeState := state

            NameInputDialog.ApplyWindowChrome(dialog.Hwnd)
            if !NameInputDialog.ShowPrepared(dialog, 560, this.ContentHeight(message, details), referenceHwnd, state,
                () => this.ApplyLayoutFromState(dialog, state, referenceHwnd)) {
                if (state.result != "")
                    return state
                throw Error("Не удалось отобразить диалог WebView.")
            }
            lastSeq := state.layoutSeq
            focusMonitor := NameInputDialog.StartFocusLossMonitor(dialogHwnd, state)

            while (state.result = "" && IsObject(dialog)) {
                if (state.layoutSeq != lastSeq) {
                    lastSeq := state.layoutSeq
                    this.ApplyLayoutFromState(dialog, state, referenceHwnd)
                }
                Sleep(25)
            }

            return state
        } finally {
            try Dashboard.EndNativeDialog()
            NameInputDialog.StopFocusLossMonitor(focusMonitor)
            NameInputDialog.UninstallEscHotkey(dialogHwnd, escHotkey)
            if (IsObject(this.activeGui) && IsObject(dialog) && ObjPtr(this.activeGui) = ObjPtr(dialog))
                this.activeGui := ""
            if (IsObject(this.activeState) && ObjPtr(this.activeState) = ObjPtr(state))
                this.activeState := ""
            try {
                if IsObject(dialog) {
                    try NameInputDialog.HideDialog(dialog)
                    NameInputDialog.DestroyDialog(dialog)
                }
            }
        }
    }

    static ConfirmNative(title, message, primaryText := "Да", secondaryText := "Нет", details := "", preferCancel := false) {
        state := { result: "" }
        dialog := ""

        try {
            this.CloseActive("cancel")
            dialog := Gui("+AlwaysOnTop +ToolWindow +Border", "TypeMate")
            dialog.BackColor := UiNative.SurfaceModal
            dialog.MarginX := UiNative.DialogPadding
            dialog.MarginY := UiNative.DialogPadding
            this.activeGui := dialog
            this.activeState := state

            defaultButton := this.BuildNative(dialog, state, title, message, primaryText, secondaryText, details, preferCancel)
            dialog.OnEvent("Close", (*) => ThemedDialog.Resolve(dialog, state, "cancel"), 1)

            dialog.Show("Hide AutoSize")
            try WinGetPos(, , &width, &height, "ahk_id " dialog.Hwnd)
            catch {
                width := 620
                height := 360
            }
            bounds := this.CenterBounds(width, height)
            dialog.Show("x" bounds.x " y" bounds.y)
            defaultButton.Focus()
            this.Pin(dialog, bounds)

            while (state.result = "" && IsObject(dialog))
                Sleep(30)

            return state.result = "confirm"
        } catch as err {
            try {
                if IsObject(dialog)
                    dialog.Destroy()
            }
            try NotificationCenter.Show("Не удалось открыть диалог", err.Message, "error")
            return false
        } finally {
            if (IsObject(this.activeGui) && IsObject(dialog) && ObjPtr(this.activeGui) = ObjPtr(dialog))
                this.activeGui := ""
            if (IsObject(this.activeState) && ObjPtr(this.activeState) = ObjPtr(state))
                this.activeState := ""
            try {
                if IsObject(dialog)
                    dialog.Destroy()
            }
        }
    }

    static ContentHeight(message, details := "") {
        lines := StrSplit(StrReplace(StrReplace(message, "`r`n", "`n"), "`r", "`n"), "`n").Length
        height := 220 + Max(0, lines - 1) * 22
        if IsObject(details)
            height += 96
        return Min(520, Max(240, height))
    }

    static ApplyLayoutFromState(dialog, state, referenceHwnd := 0) {
        anchor := IsObject(state) && state.HasOwnProp("revealed") && state.revealed
            ? "center"
            : "preserve"
        return NameInputDialog.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd, anchor)
    }

    static OnWebMessage(state, dialog, numberInput, sender, args) {
        message := ""
        try message := args.TryGetWebMessageAsString()
        catch
            return

        if InStr(message, "layout|") = 1 {
            parts := StrSplit(message, "|")
            if parts.Length >= 3 && IsObject(state) {
                bottom := 0
                inner := 0
                try bottom := Integer(parts[2])
                try inner := Integer(parts[3])
                if (bottom > 0 && inner > 0) {
                    state.layoutBottom := bottom
                    state.layoutInner := inner
                    state.layoutSeq += 1
                }
            }
            return
        }

        if (IsObject(numberInput) && InStr(message, "number-preview|") = 1 && state.result = "") {
            parts := StrSplit(message, "|", , 3)
            if (parts.Length = 3 && RegExMatch(parts[2], "^[0-9]+$")) {
                value := numberInput.parse.Call(parts[3])
                valid := IsNumber(value)
                try dialog.PostWebMessageAsJson('{"type":"numberPreview","id":' parts[2] ','
                    . '"target":' (valid ? value : "null")
                    . ',"timecode":"' (valid ? numberInput.format.Call(value) : "") '"}')
            }
            return
        }

        if (IsObject(numberInput) && InStr(message, "number|") = 1 && state.result = "") {
            value := numberInput.parse.Call(SubStr(message, 8))
            if !IsNumber(value) {
                try dialog.PostWebMessageAsString("invalid-number")
                return
            }
            state.value := value
            this.ResolveWeb(state, "confirm")
            return
        }

        switch message {
            case "confirm":
                this.ResolveWeb(state, "confirm")
            case "cancel":
                this.ResolveWeb(state, "cancel")
        }
    }

    static ResolveWeb(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
    }

    static Html(title, message, primaryText, secondaryText, details := "", numberInput := "") {
        hasDetails := IsObject(details)
        detailsHtml := ""
        if hasDetails {
            detailsHtml :=
                "<div class='file-card'>"
                . "<div class='file-badge'>" this.HtmlEscape(this.Detail(details, "badge", "Готово")) "</div>"
                . "<div class='file-name'>" this.HtmlEscape(this.Detail(details, "fileName", "Медиафайл")) "</div>"
                . "<div class='file-meta'>" this.HtmlEscape(this.DetailMeta(details)) "</div>"
                . "</div>"
        }

        secondaryButton := secondaryText != ""
            ? "<button class='secondary' id='cancelButton' type='button'>" this.HtmlEscape(secondaryText) "</button>"
            : ""

        body := IsObject(numberInput)
            ? "<label class='lead' for='numberInput'>" this.HtmlEscape(message) "</label>"
                . "<input id='numberInput' type='text' inputmode='decimal' maxlength='12' autocomplete='off'"
                . " placeholder='Например, 10' aria-describedby='numberTarget numberError'>"
                . "<div class='number-preview' data-duration='" numberInput.duration "'>"
                . "<p class='number-target' id='numberTarget' role='status' aria-live='polite'>"
                . "<span>Позиция в VLC</span><strong id='numberTimecode'>—</strong></p>"
                . "<div class='number-track' aria-hidden='true'><span id='numberTrackFill' hidden></span></div>"
                . "<div class='number-scale file-meta'><span>00:00:00</span><span>"
                . this.HtmlEscape(numberInput.format.Call(numberInput.duration)) "</span></div>"
                . "<p class='file-meta' id='numberError' hidden>" this.HtmlEscape(this.numberError) "</p></div>"
            : "<p class='lead'>" this.HtmlEscape(message) "</p>"

        html := "
        (
        <style>
            __DIALOG_TOKENS__
            html, body {
                margin: 0;
                height: auto;
                min-height: 0;
                overflow-x: hidden;
                overflow-y: auto;
            }
            main {
                grid-template-rows: auto auto auto;
                width: 100%;
                height: fit-content;
                max-height: fit-content;
                min-height: 0;
                align-content: start;
                box-sizing: border-box;
            }
            header .brand-line {
                margin: 6px 0 0;
                color: var(--muted);
                font-size: 12px;
                font-weight: 600;
                letter-spacing: .02em;
            }
            .body {
                min-height: 0;
                display: grid;
                align-content: start;
                gap: var(--space-3);
                border-top: 1px solid var(--line);
                padding-top: var(--space-3);
            }
            .lead {
                margin: 0;
                color: var(--text);
                font-size: 14px;
                line-height: 1.45;
                white-space: pre-wrap;
            }
            #numberInput { width: 100%; box-sizing: border-box; }
            .number-preview { display: grid; gap: 8px; }
            .number-target, .number-scale {
                display: flex;
                justify-content: space-between;
                align-items: baseline;
                gap: var(--space-2);
                margin: 0;
                font-variant-numeric: tabular-nums;
            }
            .number-target strong { color: var(--accent); font-size: 18px; }
            .number-track { height: 5px; border-radius: 4px; background: var(--line); }
            #numberTrackFill { display: block; position: relative; height: 100%; width: 0; border-radius: inherit; background: var(--accent); }
            #numberTrackFill[hidden] { display: none; }
            #numberTrackFill::after {
                content: '';
                position: absolute;
                right: 0;
                top: 50%;
                width: 9px;
                height: 9px;
                border-radius: 50%;
                background: var(--accent);
                transform: translate(50%, -50%);
            }
            #confirmButton:disabled { opacity: .55; cursor: default; }
            #numberError { color: var(--danger-text); margin: 0; }
            #numberInput[aria-invalid='true'] { border-color: var(--danger-border); }
            header .brand-line { overflow-wrap: anywhere; }
            .file-card {
                display: grid;
                gap: 4px;
                border: 1px solid var(--accent-border-soft);
                border-radius: var(--radius-control);
                padding: 10px 12px;
                background: var(--accent-softer);
            }
            .file-badge {
                color: var(--accent);
                font-size: 12px;
                font-weight: 700;
            }
            .file-name {
                color: var(--text);
                font-size: 16px;
                font-weight: 700;
                line-height: 1.3;
                white-space: normal;
            }
            .file-meta {
                color: var(--muted);
                font-size: 12px;
                line-height: 1.35;
            }
            footer {
                margin: 0;
            }
            footer button {
                min-width: 148px;
            }
        </style>
        <main>
            <header>
                <h1>__TITLE__</h1>
                <p class='brand-line'>__SOURCE__</p>
            </header>
            <section class='body'>
                __MESSAGE__
                __DETAILS__
            </section>
            <footer>
                __SECONDARY_BUTTON__
                <button class='primary' id='confirmButton' type='button'__NUMBER_DISABLED__>__PRIMARY__</button>
            </footer>
        </main>
        )"
        html := StrReplace(html, "__DIALOG_TOKENS__", this.WebViewDesignTokensCss())
        html := StrReplace(html, "__TITLE__", this.HtmlEscape(title != "" ? title : "TypeMate"))
        source := IsObject(numberInput) ? (numberInput.source != "" ? numberInput.source : "Запись в VLC")
            : (hasDetails ? this.Detail(details, "sourceLabel", "TypeMate") : "TypeMate")
        html := StrReplace(html, "__SOURCE__", this.HtmlEscape(source))
        html := StrReplace(html, "__NUMBER_DISABLED__", IsObject(numberInput) ? " disabled" : "")
        html := StrReplace(html, "__MESSAGE__", body)
        html := StrReplace(html, "__DETAILS__", detailsHtml)
        html := StrReplace(html, "__SECONDARY_BUTTON__", secondaryButton)
        return StrReplace(html, "__PRIMARY__", this.HtmlEscape(primaryText != "" ? primaryText : "ОК"))
    }

    static HostCss() {
        return "
        (
        html, body {
            width: 100%;
            height: fit-content;
            min-height: 0;
            max-height: fit-content;
            margin: 0;
            padding: 0;
            overflow: hidden;
        }
        body {
            display: block;
        }
        .main, main {
            flex-grow: 0;
            overflow: visible;
            height: fit-content;
            max-height: fit-content;
        }
        )"
    }

    static Script(preferCancel := false) {
        script := "
        (
        const confirmButton = document.getElementById('confirmButton');
        const cancelButton = document.getElementById('cancelButton');
        const numberInput = document.getElementById('numberInput');
        const numberError = document.getElementById('numberError');
        const defaultButton = __PREFER_CANCEL__ && cancelButton ? cancelButton : confirmButton;
        let resolved = false;

        function post(action) {
            if (resolved) {
                return;
            }
            resolved = true;
            try {
                window.chrome.webview.postMessage(action);
            } catch (error) {
                // Ignore closed host.
            }
        }

        function postLayout() {
            try {
                const main = document.querySelector('main');
                if (!main) {
                    return;
                }
                const rect = main.getBoundingClientRect();
                const bottom = Math.ceil(rect.bottom);
                const inner = Math.max(1, Math.round(window.innerHeight));
                window.chrome.webview.postMessage('layout|' + bottom + '|' + inner);
            } catch (error) {
                // Ignore closed host.
            }
        }

        if (numberInput) {
            const preview = document.querySelector('.number-preview');
            const timecode = document.getElementById('numberTimecode');
            const fill = document.getElementById('numberTrackFill');
            const duration = Number(preview.dataset.duration);
            let previewId = 0;

            function updatePreview(target, time, invalid) {
                const valid = Number.isFinite(target);
                timecode.textContent = valid ? time : '—';
                fill.hidden = !valid;
                fill.style.width = (valid ? 100 * target / duration : 0) + '%';
                confirmButton.disabled = !valid;
                numberError.hidden = !invalid;
                if (invalid) {
                    numberInput.setAttribute('aria-invalid', 'true');
                } else {
                    numberInput.removeAttribute('aria-invalid');
                }
                requestAnimationFrame(postLayout);
            }

            window.chrome.webview.addEventListener('message', function (event) {
                const reply = event.data;
                if (reply === 'invalid-number') {
                    updatePreview(null, '', true);
                    numberInput.focus();
                    numberInput.select();
                } else if (reply?.type === 'numberPreview' && reply.id === previewId) {
                    updatePreview(reply.target, reply.timecode, reply.target === null);
                }
            });
            numberInput.addEventListener('input', function () {
                previewId += 1;
                confirmButton.disabled = true;
                if (numberInput.value.trim()) {
                    window.chrome.webview.postMessage('number-preview|' + previewId + '|' + numberInput.value);
                } else {
                    updatePreview(null, '', false);
                }
            });
        }
        if (confirmButton) {
            confirmButton.addEventListener('click', function () {
                if (numberInput && !resolved) {
                    window.chrome.webview.postMessage('number|' + numberInput.value);
                } else {
                    post('confirm');
                }
            });
        }
        if (cancelButton) {
            cancelButton.addEventListener('click', function () { post('cancel'); });
        }
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                event.preventDefault();
                post('cancel');
            } else if (event.key === 'Enter' && !event.target.closest?.('button')) {
                event.preventDefault();
                if (numberInput && event.target === numberInput && numberInput.value.trim() && !resolved) {
                    window.chrome.webview.postMessage('number|' + numberInput.value);
                } else {
                    defaultButton.click();
                }
            }
        });
        (numberInput || defaultButton).focus();
        requestAnimationFrame(postLayout);
        setTimeout(postLayout, 40);
        )"
        return StrReplace(script, "__PREFER_CANCEL__", preferCancel ? "true" : "false")
    }

    static HtmlEscape(value) {
        value := value != "" ? value : ""
        value := StrReplace(value, "&", "&amp;")
        value := StrReplace(value, "<", "&lt;")
        value := StrReplace(value, ">", "&gt;")
        value := StrReplace(value, '"', "&quot;")
        return StrReplace(value, "`n", "<br>")
    }

    static DetailMeta(details) {
        ext := this.Detail(details, "extensionLabel", "Медиа")
        size := this.Detail(details, "sizeLabel", "")
        folder := this.Detail(details, "folder", "")
        modified := this.Detail(details, "modifiedLabel", "")
        meta := ext
        if (size != "")
            meta .= "  ·  " size
        if (folder != "" || modified != "")
            meta .= "  ·  " this.JoinDetailLine(folder, modified)
        return meta
    }

    static BuildNative(gui, state, title, message, primaryText, secondaryText, details := "", preferCancel := false) {
        title := title != "" ? title : "TypeMate"
        hasDetails := IsObject(details)

        gui.SetFont("s20 bold c" UiNative.Text, "Segoe UI")
        gui.AddText("xm ym w560 BackgroundTrans", title)

        gui.SetFont("s10 c" UiNative.Muted, "Segoe UI")
        gui.AddText("xm y+2 w560 BackgroundTrans", hasDetails ? this.Detail(details, "sourceLabel", "TypeMate") : "TypeMate")

        gui.AddProgress("xm y+12 w560 h1 Background" UiNative.LineStrong " c" UiNative.LineStrong, 100)

        gui.SetFont("s12 c" UiNative.Text, "Segoe UI")
        gui.AddText("xm y+14 w560 BackgroundTrans", message)

        if hasDetails {
            gui.AddProgress("xm y+16 w560 h1 Background" UiNative.LineStrong " c" UiNative.LineStrong, 100)
            this.BuildFileDetails(gui, details)
        }

        gui.AddProgress("xm y+18 w560 h1 Background" UiNative.LineStrong " c" UiNative.LineStrong, 100)

        gui.SetFont("s10 c" UiNative.Text, "Segoe UI")
        cancelIsDefault := preferCancel && secondaryText != ""
        if (secondaryText != "") {
            secondaryButton := gui.AddButton("xm+296 y+14 w124 h34" (cancelIsDefault ? " Default" : ""), secondaryText)
            secondaryButton.OnEvent("Click", (*) => ThemedDialog.Resolve(gui, state, "cancel"))
            primaryButton := gui.AddButton("x+10 yp w130 h34" (cancelIsDefault ? "" : " Default"), primaryText)
        } else {
            primaryButton := gui.AddButton("xm+430 y+14 w130 h34 Default", primaryText)
        }
        primaryButton.OnEvent("Click", (*) => ThemedDialog.Resolve(gui, state, "confirm"))

        try gui.OnEvent("Escape", (*) => ThemedDialog.Resolve(gui, state, "cancel"), 1)
        return cancelIsDefault ? secondaryButton : primaryButton
    }

    static BuildFileDetails(gui, details) {
        fileName := this.Detail(details, "fileName", "Медиафайл")
        ext := this.Detail(details, "extensionLabel", "Медиа")
        size := this.Detail(details, "sizeLabel", "")
        folder := this.Detail(details, "folder", "")
        modified := this.Detail(details, "modifiedLabel", "")

        gui.SetFont("s10 bold c" UiNative.Accent, "Segoe UI")
        gui.AddText("xm y+13 w560 BackgroundTrans", this.Detail(details, "badge", "Готово"))

        gui.SetFont("s15 bold c" UiNative.Text, "Segoe UI")
        gui.AddText("xm y+6 w560 BackgroundTrans", fileName)

        meta := ext
        if (size != "")
            meta .= "  ·  " size
        if (folder != "" || modified != "")
            meta .= "  ·  " this.JoinDetailLine(folder, modified)

        gui.SetFont("s10 c" UiNative.Muted, "Segoe UI")
        gui.AddText("xm y+4 w560 BackgroundTrans", meta)
    }

    static Detail(details, key, defaultValue := "") {
        if !IsObject(details)
            return defaultValue

        try {
            for propName, propValue in details.OwnProps() {
                if (propName = key)
                    return propValue
            }
        }

        return defaultValue
    }

    static JoinDetailLine(folder, modified) {
        if (folder != "" && modified != "")
            return folder "  ·  изменен " modified
        return folder != "" ? folder : modified
    }

    static Resolve(gui, state, result) {
        if IsObject(state) && state.result = ""
            state.result := result

        try gui.Destroy()
        return true
    }

    static CloseActive(result := "cancel") {
        if !IsObject(this.activeState)
            return
        if IsObject(this.activeGui) && this.activeGui.HasOwnProp("Gui")
            this.ResolveWeb(this.activeState, result)
        else if IsObject(this.activeGui)
            this.Resolve(this.activeGui, this.activeState, result)
        else
            this.ResolveWeb(this.activeState, result)
    }

    static CenterBounds(width, height) {
        try monitor := MonitorGetPrimary()
        catch
            monitor := 1

        try MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
        catch {
            try MonitorGet(monitor, &left, &top, &right, &bottom)
            catch {
                left := 0
                top := 0
                right := A_ScreenWidth
                bottom := A_ScreenHeight
            }
        }

        areaWidth := right - left
        areaHeight := bottom - top
        return {
            x: left + Max(0, Floor((areaWidth - width) / 2)),
            y: top + Max(0, Floor((areaHeight - height) / 2)),
            w: width,
            h: height
        }
    }

    static PopupBounds(width, height) {
        return this.CenterBounds(width, height)
    }

    static Pin(gui, bounds) {
        if !IsObject(gui)
            return

        try hwnd := gui.Hwnd
        catch
            return

        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return

        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", bounds.x
            , "Int", bounds.y
            , "Int", bounds.w
            , "Int", bounds.h
            , "UInt", 0x40) ; SHOWWINDOW
        Dashboard.EnsureTopmost(hwnd)
        try WinActivate("ahk_id " hwnd)
        Dashboard.EnsureTopmost(hwnd)
    }
}
