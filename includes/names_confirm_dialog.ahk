class NamesConfirmDialog {
    static Prompt(changesJson := "[]", primaryText := "Сохранить", secondaryText := "Оставить как было") {
        if !this.CanUseWebView()
            return this.FallbackPrompt(changesJson, primaryText, secondaryText)

        changesJson := this.NormalizeChangesJson(changesJson)
        state := { result: "", layoutBottom: 0, layoutInner: 0, layoutSeq: 0, revealed: false }
        dialog := ""
        escHotkey := ""
        dialogHwnd := 0
        focusMonitor := ""
        try {
            try Dashboard.BeginNativeDialog()
            referenceHwnd := 0
            try referenceHwnd := Dashboard.WindowHwnd()
            if !referenceHwnd
                referenceHwnd := WinExist("A")

            WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
            dialog := WebViewToo(this.Html(changesJson, primaryText, secondaryText), this.HostCss(), this.Script(), false)
            try dialog.DefaultBackgroundColor := "111318"
            dialog.Opt("-DPIScale +AlwaysOnTop +SysMenu +Caption -ToolWindow -MinimizeBox -MaximizeBox -Resize +Border")
            dialog.Gui.Title := "Имена участников"
            dialog.WebMessageReceived(ObjBindMethod(this, "OnMessage", state))
            dialog.Gui.OnEvent("Close", (*) => this.Resolve(state, "cancel"), 1)
            dialog.Gui.OnEvent("Escape", (*) => this.Resolve(state, "cancel"), 1)
            dialogHwnd := dialog.Hwnd
            escHotkey := NameInputDialog.InstallEscHotkey(dialogHwnd, state)

            NameInputDialog.ApplyWindowChrome(dialog.Hwnd)
            if !NameInputDialog.ShowPrepared(dialog, 520, this.ContentHeight(changesJson), referenceHwnd, state,
                () => this.ApplyLayoutFromState(dialog, state, referenceHwnd)) {
                if (state.result != "")
                    return false
                return this.FallbackPrompt(changesJson, primaryText, secondaryText)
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

            return state.result = "confirm"
        } catch as err {
            AppErrorHandler.Report("NamesConfirmDialog.Prompt", err)
            return this.FallbackPrompt(changesJson, primaryText, secondaryText)
        } finally {
            try Dashboard.EndNativeDialog()
            NameInputDialog.StopFocusLossMonitor(focusMonitor)
            NameInputDialog.UninstallEscHotkey(dialogHwnd, escHotkey)
            try {
                if IsObject(dialog) {
                    try NameInputDialog.HideDialog(dialog)
                    NameInputDialog.DestroyDialog(dialog)
                }
            }
        }
    }

    static NormalizeChangesJson(changesJson) {
        if (Type(changesJson) != "String" || changesJson = "")
            return "[]"
        return Dashboard.NormalizeExecuteScriptJson(changesJson)
    }

    static ChangeCount(changesJson) {
        count := 0
        pos := 1
        while RegExMatch(changesJson, '"kind"', , pos) {
            count += 1
            pos += 6
        }
        return count
    }

    static ContentHeight(changesJson) {
        chipCount := Max(1, this.ChangeCount(changesJson))
        listHeight := chipCount > 6 ? 256 : chipCount * 46 + Max(0, chipCount - 1) * 8
        return 216 + listHeight
    }

    static ApplyLayoutFromState(dialog, state, referenceHwnd := 0) {
        anchor := IsObject(state) && state.HasOwnProp("revealed") && state.revealed
            ? "center"
            : "preserve"
        return NameInputDialog.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd, anchor)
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
        .main {
            flex-grow: 0;
            overflow: visible;
            height: fit-content;
            max-height: fit-content;
        }
        )"
    }

    static CanUseWebView() {
        try return WebView2Runtime.IsInstalled() && FileExist(AppPaths.WebView2LoaderDll())
        return false
    }

    static FallbackPrompt(changesJson, primaryText, secondaryText) {
        message := "Имена участников были изменены. Сохранить новые значения для быстрых вставок и подсказок?"
        summary := this.PlainChangesSummary(changesJson)
        if (summary != "")
            message := summary "`n`n" message
        return ThemedDialog.Confirm("Имена участников", message, primaryText, secondaryText)
    }

    static PlainChangesSummary(changesJson) {
        summary := ""
        pos := 1
        while RegExMatch(changesJson, '"index":"((?:\\.|[^"\\])*)"[\s\S]*?"from":"((?:\\.|[^"\\])*)"', &match, pos) {
            toText := ""
            if RegExMatch(changesJson, '"to":"((?:\\.|[^"\\])*)"', &toMatch, match.Pos(0))
                toText := this.JsonUnescape(toMatch[2])
            indexText := this.JsonUnescape(match[1])
            fromText := this.JsonUnescape(match[2])
            line := "Участник " indexText ": " fromText (toText != "" ? " → " toText : "")
            summary .= (summary = "" ? "" : "`n") line
            pos := match.Pos(0) + match.Len(0)
        }
        return summary
    }

    static JsonUnescape(value) {
        value := StrReplace(value, '\\"', '"')
        value := StrReplace(value, '\\n', "`n")
        return StrReplace(value, '\\\\', '\')
    }

    static OnMessage(state, sender, args) {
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

        switch message {
            case "confirm":
                this.Resolve(state, "confirm")
            case "cancel":
                this.Resolve(state, "cancel")
        }
    }

    static Resolve(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
    }

    static Html(changesJson, primaryText, secondaryText) {
        scrollable := this.ChangeCount(changesJson) > 6 ? " is-scrollable" : ""
        html := "
        (
        <style>
            __DIALOG_TOKENS__
            html, body {
                margin: 0;
                height: auto;
                min-height: 0;
                overflow: hidden;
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
            footer {
                margin: 0;
            }
            header h1 {
                margin: 0;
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
            }
            .lead-note {
                margin: 0;
                color: var(--muted);
                font-size: 13px;
                line-height: 1.4;
            }
            .name-changes-list {
                display: grid;
                gap: var(--space-2);
                width: 100%;
                min-width: 0;
            }
            .name-changes-list.is-scrollable {
                max-height: 252px;
                overflow-y: auto;
                padding-right: var(--space-1);
            }
            .name-change-chip {
                display: grid;
                grid-template-columns: 108px minmax(0, 1fr);
                align-items: center;
                gap: 10px;
                width: 100%;
                box-sizing: border-box;
                border: 1px solid rgba(114, 224, 106, .32);
                border-radius: var(--radius-control);
                padding: 8px 10px;
                background: rgba(15, 19, 26, .72);
                font: 600 13px/1.35 Segoe UI, system-ui, sans-serif;
            }
            .name-change-meta {
                display: grid;
                gap: 2px;
                min-width: 0;
            }
            .name-change-kind {
                color: var(--muted);
                font-size: 11px;
                font-weight: 600;
                line-height: 1.2;
            }
            .name-change-index {
                color: var(--accent);
                font-size: 13px;
                font-weight: 700;
                line-height: 1.2;
            }
            .name-change-body {
                display: inline-flex;
                align-items: center;
                flex-wrap: wrap;
                gap: 8px;
                min-width: 0;
            }
            .name-change-label {
                color: var(--muted);
                font-size: 12px;
                font-weight: 600;
            }
            .name-change-from {
                color: var(--muted);
                text-decoration: line-through;
                text-decoration-color: rgba(255, 255, 255, .24);
            }
            .name-change-arrow {
                color: var(--accent);
            }
            .name-change-to {
                color: var(--text);
            }
            .name-change-chip.is-add,
            .name-change-chip.is-remove {
                grid-template-columns: 108px minmax(0, 1fr);
            }
            .name-change-chip.is-add {
                border-color: rgba(114, 224, 106, .42);
                background: rgba(114, 224, 106, .08);
            }
            .name-change-chip.is-add .name-change-index::before {
                content: '+ ';
                color: var(--accent);
            }
            .name-change-chip.is-remove {
                border-color: rgba(255, 102, 102, .28);
                background: rgba(255, 102, 102, .06);
            }
            .name-change-chip.is-remove .name-change-index::before {
                content: '− ';
                color: #ff8f8f;
            }
            .name-changes-empty {
                color: var(--muted);
                font-size: 13px;
                line-height: 1.4;
            }
            footer button {
                min-width: 148px;
            }
        </style>
        <main>
            <header>
                <h1>Сохранить изменения?</h1>
            </header>
            <section class='body'>
                <p class='lead'>Имена участников были изменены.</p>
                <p class='lead-note'>Сохранить новые значения для быстрых вставок Alt + цифра и подсказок в редакторе?</p>
                <div id='changesRoot' class='name-changes-list__SCROLLABLE_CLASS__'></div>
            </section>
            <footer>
                <button class='secondary' id='cancelButton' type='button'>__SECONDARY__</button>
                <button class='primary' id='confirmButton' type='button'>__PRIMARY__</button>
            </footer>
        </main>
        <script type='application/json' id='namesChangesData'>__CHANGES_JSON__</script>
        )"
        html := StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
        html := StrReplace(html, "__SCROLLABLE_CLASS__", scrollable)
        html := StrReplace(html, "__CHANGES_JSON__", this.EmbedJson(changesJson))
        html := StrReplace(html, "__PRIMARY__", this.HtmlEscape(primaryText))
        return StrReplace(html, "__SECONDARY__", this.HtmlEscape(secondaryText))
    }

    static EmbedJson(changesJson) {
        changesJson := this.NormalizeChangesJson(changesJson)
        changesJson := StrReplace(changesJson, "&", "\u0026")
        changesJson := StrReplace(changesJson, "<", "\u003c")
        return StrReplace(changesJson, ">", "\u003e")
    }

    static Script() {
        return "
        (
        const confirmButton = document.getElementById('confirmButton');
        const cancelButton = document.getElementById('cancelButton');
        const changesRoot = document.getElementById('changesRoot');
        const changesData = document.getElementById('namesChangesData');
        let resolved = false;

        function escapeHtml(value) {
            return String(value || '')
                .replace(/&/g, '&amp;')
                .replace(/</g, '&lt;')
                .replace(/>/g, '&gt;')
                .replace(/"/g, '&quot;');
        }

        function readChanges() {
            try {
                return JSON.parse(changesData ? changesData.textContent || '[]' : '[]');
            } catch (error) {
                return [];
            }
        }

        function participantMeta(change) {
            return '<div class=\"name-change-meta\">'
                + '<span class=\"name-change-kind\">Участник</span>'
                + '<span class=\"name-change-index\">№ ' + escapeHtml(change.index || '—') + '</span>'
                + '</div>';
        }

        function dictionaryMeta(label) {
            return '<div class=\"name-change-meta\">'
                + '<span class=\"name-change-kind\">' + escapeHtml(label || 'Словарь') + '</span>'
                + '<span class=\"name-change-index\">имя</span>'
                + '</div>';
        }

        function renderChanges() {
            if (!changesRoot) {
                return;
            }

            const changes = readChanges();
            if (!changes.length) {
                changesRoot.innerHTML = '<div class=\"name-changes-empty\">Список изменений пуст.</div>';
                return;
            }

            changesRoot.innerHTML = changes.map(function (change) {
                if (change.kind === 'rename') {
                    return '<article class=\"name-change-chip\">'
                        + participantMeta(change)
                        + '<span class=\"name-change-body\">'
                        + '<span class=\"name-change-from\">' + escapeHtml(change.from) + '</span>'
                        + '<span class=\"name-change-arrow\" aria-hidden=\"true\">→</span>'
                        + '<span class=\"name-change-to\">' + escapeHtml(change.to) + '</span>'
                        + '</span>'
                        + '</article>';
                }
                if (change.kind === 'add') {
                    return '<article class=\"name-change-chip is-add\">'
                        + dictionaryMeta(change.label)
                        + '<span class=\"name-change-body\">'
                        + '<span class=\"name-change-to\">' + escapeHtml(change.name) + '</span>'
                        + '</span>'
                        + '</article>';
                }
                if (change.kind === 'remove') {
                    return '<article class=\"name-change-chip is-remove\">'
                        + dictionaryMeta(change.label)
                        + '<span class=\"name-change-body\">'
                        + '<span class=\"name-change-from\">' + escapeHtml(change.name) + '</span>'
                        + '</span>'
                        + '</article>';
                }
                return '';
            }).join('');
        }

        function submitChoice(choice) {
            if (resolved) {
                return;
            }
            resolved = true;
            confirmButton.disabled = true;
            cancelButton.disabled = true;
            chrome.webview.postMessage(choice);
        }

        renderChanges();
        function reportLayout() {
            const root = document.querySelector('main');
            if (!root) {
                return;
            }
            const bottom = Math.ceil(root.getBoundingClientRect().bottom);
            const inner = Math.max(1, Math.round(window.innerHeight));
            if (bottom > 0) {
                chrome.webview.postMessage('layout|' + bottom + '|' + inner);
            }
        }
        function scheduleLayoutReport() {
            setTimeout(reportLayout, 0);
        }
        scheduleLayoutReport();
        window.addEventListener('resize', scheduleLayoutReport);
        if (document.fonts && document.fonts.ready) {
            document.fonts.ready.then(scheduleLayoutReport);
        }
        confirmButton.addEventListener('click', function () {
            submitChoice('confirm');
        });
        cancelButton.addEventListener('click', function () {
            submitChoice('cancel');
        });
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                event.preventDefault();
                submitChoice('cancel');
            }
            if (event.key === 'Enter' && !event.target.closest?.('button')) {
                event.preventDefault();
                submitChoice('confirm');
            }
        }, true);
        requestAnimationFrame(function () {
            confirmButton.focus();
        });
        )"
    }

    static HtmlEscape(value) {
        value := StrReplace(value, "&", "&amp;")
        value := StrReplace(value, "<", "&lt;")
        value := StrReplace(value, ">", "&gt;")
        value := StrReplace(value, '"', "&quot;")
        return StrReplace(value, "'", "&#39;")
    }
}
