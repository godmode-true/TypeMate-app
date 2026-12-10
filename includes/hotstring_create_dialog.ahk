class HotstringCreateDialog {
    static activeState := ""
    static activeHwnd := 0
    static activeDialog := ""
    static shell := ""

    static ContentWidth() {
        return 400
    }

    static ContentHeight() {
        return 180
    }

    static MinContentHeight() {
        return 180
    }

    static MaxContentHeight(hwnd) {
        try {
            MonitorGetWorkArea(NameInputDialog.MonitorForReference(hwnd), , &top, , &bottom)
            return Floor((bottom - top) * 0.90)
        }
        return 720
    }

    static OnShellMessage(message) {
        if IsObject(this.activeState) && this.activeState.result = ""
            this.OnMessage(this.activeState, message)
    }

    static CancelShell(*) {
        this.Resolve(this.activeState, "cancel")
    }

    static IsOpen() {
        return IsObject(this.activeState) && this.activeState.result = ""
    }

    static IsDialogForeground() {
        return this.activeHwnd && WinActive("ahk_id " this.activeHwnd)
    }

    static Open(*) {
        if !HotstringSettings.IsFeatureEnabled() {
            NotificationCenter.Show("Сокращения выключены", "Включите раздел «Сокращения», чтобы добавить новую запись.", "error")
            return false
        }

        if this.IsOpen() {
            this.Resolve(this.activeState, "cancel")
            return false
        }

        request := this.Prompt()
        if !IsObject(request)
            return false

        result := this.Save(request)
        NotificationCenter.Show(result.ok ? "Сокращение добавлено" : "Сохранение не выполнено", result.message, result.ok ? "success" : "error")
        return result.ok
    }

    static Prompt() {
        if !NameInputDialog.CanUseWebView()
            return false

        state := { result: "", layoutSeq: 0, contentH: 0, revealed: false }
        dialog := ""
        escHotkey := ""
        dialogHwnd := 0
        referenceHwnd := 0
        focusMonitor := ""
        this.activeState := state
        this.activeDialog := ""
        try {
            referenceHwnd := WinExist("A")
            html := this.Html()
            css := this.HostCss()
            script := this.Script(this.SuggestionEntriesJson())
            dialog := this.shell := NameInputDialog.ReuseDialog(this.shell, html, css, script,
                ObjBindMethod(this, "OnShellMessage"), ObjBindMethod(this, "CancelShell"))
            dialog.Gui.Title := "Создание сокращения"
            dialogHwnd := dialog.Hwnd
            this.activeHwnd := dialogHwnd
            this.activeDialog := dialog
            escHotkey := NameInputDialog.InstallEscHotkey(dialogHwnd, state)

            if !NameInputDialog.ShowPrepared(dialog, this.ContentWidth(), this.ContentHeight(), referenceHwnd, state,
                () => this.ApplyMeasuredHeight(state.contentH, state)) {
                if (state.result = "")
                    NotificationCenter.Show("Создание сокращения", "Форма не загрузилась. Откройте её ещё раз.", "error")
                return false
            }
            focusMonitor := NameInputDialog.StartFocusLossMonitor(dialogHwnd, state)

            while (state.result = "" && IsObject(dialog))
                Sleep(25)

            return state.result = "submit" ? state.payload : false
        } catch as err {
            AppErrorHandler.Report("HotstringCreateDialog.Prompt", err)
            return false
        } finally {
            if (this.activeHwnd = dialogHwnd)
                this.activeHwnd := 0
            if (IsObject(this.activeDialog) && IsObject(dialog) && ObjPtr(this.activeDialog) = ObjPtr(dialog))
                this.activeDialog := ""
            if (IsObject(this.activeState) && ObjPtr(this.activeState) = ObjPtr(state))
                this.activeState := ""
            NameInputDialog.StopFocusLossMonitor(focusMonitor)
            NameInputDialog.UninstallEscHotkey(dialogHwnd, escHotkey)
            restoreEditorHwnd := NameInputDialog.CaptureEditorFocusTarget(dialogHwnd, referenceHwnd)
            try {
                if IsObject(dialog) {
                    try NameInputDialog.HideDialog(dialog)
                    if !state.revealed && state.result = "" {
                        NameInputDialog.DestroyDialog(dialog)
                        this.shell := ""
                    }
                }
            }
            NameInputDialog.RestoreEditorFocus(restoreEditorHwnd)
        }
    }

    static ApplyMeasuredHeight(contentH, state := "") {
        if !IsObject(this.activeDialog)
            return false
        hwnd := this.activeHwnd
        if !hwnd
            return false
        if !IsNumber(contentH)
            return false
        contentH := Integer(contentH)
        if (contentH < 100)
            return false

        dpiScale := NameInputDialog.DpiScale(hwnd)
        contentH := Round(contentH * dpiScale)
        minClientH := Round(this.MinContentHeight() * dpiScale)
        maxClientH := this.MaxContentHeight(hwnd)
        targetClientH := Min(maxClientH, Max(minClientH, contentH))
        clientW := 0
        try WinGetClientPos(, , &clientW, , hwnd)
        catch
            return false
        if (clientW <= 0)
            return false
        anchor := IsObject(state) && state.HasOwnProp("revealed") && state.revealed
            ? "center"
            : "preserve"
        return NameInputDialog.ResizeClientAtomic(
            this.activeDialog,
            clientW,
            targetClientH,
            hwnd,
            anchor
        )
    }

    static Save(request) {
        json := HotstringEditor.AddDashboardEntry(
            "",
            HotstringEditor.UrlEncode(request.abbr),
            HotstringEditor.UrlEncode(request.replacement),
            ""
        )

        ok := RegExMatch(json, '"ok"\s*:\s*true')
        if ok
            DashboardBridge.PostHotstringEditorResult(json)
        message := this.JsonMessage(json)
        if (message = "")
            message := ok ? "Сокращение сохранено." : "Не удалось сохранить сокращение."
        return { ok: ok, message: message }
    }

    static OnMessage(state, message) {
        if (message = "cancel")
            return this.Resolve(state, "cancel")

        if (message = "brand-names") {
            HotstringBrandSuggestions.PostDictionary(this.activeDialog)
            return
        }

        if InStr(message, "layout|") = 1 {
            parts := StrSplit(message, "|")
            if (parts.Length >= 2 && IsNumber(parts[2]) && Integer(parts[2]) >= 100) {
                state.contentH := Integer(parts[2])
                state.layoutSeq += 1
                if state.revealed
                    this.ApplyMeasuredHeight(state.contentH, state)
            }
            return
        }

        if (InStr(message, "submit|") != 1)
            return

        parts := StrSplit(message, "|")
        if (parts.Length != 3)
            return
        payload := {
            abbr: Trim(HotstringEditor.UrlDecode(parts[2])),
            replacement: HotstringEditor.UrlDecode(parts[3])
        }
        if (payload.abbr = "" || Trim(payload.replacement) = "")
            return
        state.payload := payload
        state.result := "submit"
    }

    static Resolve(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
    }

    static JsonMessage(json) {
        if RegExMatch(json, '"message"\s*:\s*"((?:\\.|[^"\\])*)"', &match)
            return this.JsonUnescape(match[1])
        return ""
    }

    static JsonUnescape(value) {
        value := StrReplace(value, '\\"', '"')
        value := StrReplace(value, '\\n', "`n")
        value := StrReplace(value, '\\r', "`r")
        value := StrReplace(value, '\\t', "`t")
        return StrReplace(value, '\\\\', '\')
    }

    static SuggestionEntriesJson() {
        try {
            entries := HotstringEditor.SearchableEntries(HotstringEditor.AllEntries())
            return HotstringEditor.DashboardEntriesJson(entries)
        } catch {
            return "[]"
        }
    }

    static HostCss() {
        return "
        (
        html, body {
            width: 100%;
            height: 100%;
            margin: 0;
            padding: 0;
            overflow: hidden;
        }
        body {
            display: block;
            height: 100%;
        }
        main {
            width: 100%;
            min-height: 0;
            max-height: 100%;
            overflow: visible;
        }
        )"
    }

    static Html() {
        html := "
        (
        <style>
            __DIALOG_TOKENS__
            html, body {
                width: 100%;
                margin: 0;
                padding: 0;
            }
            body {
                display: block;
            }
            main {
                grid-template-rows: auto auto;
                height: auto;
                min-height: 0;
                overflow: visible;
            }
            form {
                overflow: visible;
            }
            .hotstring-add-fields {
                display: grid;
                gap: 8px;
                min-width: 0;
            }
            .hotstring-add-fields input[type='text'] {
                box-sizing: border-box;
                height: var(--control-height);
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                padding: 0 var(--space-3);
                background: var(--surface-input);
                color: var(--text);
                font: 15px/var(--control-height) var(--font);
                outline: none;
            }
            .hotstring-add-fields input[type='text']:focus {
                border-color: var(--accent);
                box-shadow: var(--focus-ring);
            }
            .hotstring-abbr-input-shell {
                display: block;
            }
            .hotstring-add-fields .hotstring-abbr-input-shell input[type='text'],
            .hotstring-add-fields .hotstring-abbr-input-shell input[type='text']:focus {
                position: absolute;
                inset: 0;
                height: 100%;
                border: 0;
                box-shadow: none;
                background: transparent;
            }
            .hotstring-abbr-input-shell .inline-hint,
            .hotstring-abbr-input-shell input[type='text'] {
                font: 15px/var(--control-height) var(--font);
            }
            .hotstring-abbr-input-shell.is-conflict {
                border-color: var(--danger);
                box-shadow: 0 0 0 2px rgba(255, 102, 102, .12);
            }
            .hotstring-abbr-input-shell.is-conflict .completion {
                color: var(--danger);
                -webkit-text-fill-color: var(--danger);
            }
            .hotstring-abbr-hint-status {
                position: absolute;
                width: 1px;
                height: 1px;
                margin: -1px;
                border: 0;
                padding: 0;
                overflow: hidden;
                clip: rect(0, 0, 0, 0);
                white-space: nowrap;
            }
            footer .footer-actions,
            footer .footer-actions--fill {
                display: flex;
                flex: 1 1 auto;
                width: 100%;
            }
            footer .footer-actions > .primary,
            footer .footer-actions--fill > .primary {
                flex: 1 1 auto;
                width: 100%;
                min-width: 0;
            }
            footer .message:empty {
                display: none;
            }
            footer .message:not(:empty) {
                margin: 0;
                color: var(--muted);
                font-size: 12px;
            }
            footer .message.is-error {
                color: var(--danger);
            }
        </style>
        <main>
            <form id='hotstringGlobalForm'>
                <div class='hotstring-add-fields'>
                    <span class='input-shell hotstring-abbr-input-shell'>
                        <span class='inline-hint' id='hotstringGlobalAbbrHint' aria-hidden='true'></span>
                        <input id='hotstringGlobalAbbr' type='text' autocomplete='off' spellcheck='false' placeholder='Сокращение' aria-label='Сокращение' aria-describedby='hotstringGlobalAbbrHintStatus'>
                    </span>
                    <span class='hotstring-abbr-hint-status' id='hotstringGlobalAbbrHintStatus' role='status' aria-live='polite'></span>
                    <div class='inline-completion-field'>
                        <input id='hotstringGlobalReplacement' type='text' autocomplete='off' spellcheck='false' placeholder='Текст замены' aria-label='Текст замены'>
                    </div>
                </div>
            </form>
            <footer>
                <span class='footer-actions footer-actions--fill'>
                    <button class='primary' id='hotstringGlobalSave' type='submit' form='hotstringGlobalForm' disabled>Добавить</button>
                </span>
                <span class='message' id='hotstringGlobalModalMessage' role='status' aria-live='polite'></span>
            </footer>
        </main>
        )"
        return StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
    }

    static Script(entriesJson := "[]") {
        encodedEntries := HotstringEditor.UrlEncode(entriesJson)
        script := "
        (
        const hotstringEntries = JSON.parse(decodeURIComponent('__HOTSTRING_ENTRIES__'));
        const hotstringGlobalForm = document.getElementById('hotstringGlobalForm');
        const hotstringGlobalAbbr = document.getElementById('hotstringGlobalAbbr');
        const hotstringGlobalReplacement = document.getElementById('hotstringGlobalReplacement');
        const hotstringGlobalSave = document.getElementById('hotstringGlobalSave');
        const hotstringGlobalMessage = document.getElementById('hotstringGlobalModalMessage');
        const hotstringGlobalAbbrHint = document.getElementById('hotstringGlobalAbbrHint');
        const hotstringGlobalAbbrHintStatus = document.getElementById('hotstringGlobalAbbrHintStatus');
        const hotstringGlobalAbbrShell = hotstringGlobalAbbr.closest('.hotstring-abbr-input-shell');
        const dialogMain = document.querySelector('main');
        let layoutTimer = 0;
        let allowLayoutReports = false;
        function enc(value) { return encodeURIComponent(String(value || '')); }
        function setMessage(text, isError) {
            if (!hotstringGlobalMessage) return;
            hotstringGlobalMessage.textContent = text || '';
            hotstringGlobalMessage.classList.toggle('is-error', !!isError);
            scheduleLayoutReport(16);
        }
        function normalizeHotstringAbbrKey(value) {
            return String(value || '')
                .trim()
                .toLocaleLowerCase('ru-RU')
                .replace(/ё/g, 'е');
        }
        function findHotstringAbbrSuggestion() {
            const raw = String(hotstringGlobalAbbr.value || '');
            const typed = raw.trim();
            if (!typed || typed !== raw || /[,;\n]/.test(raw)) return null;

            const typedKey = normalizeHotstringAbbrKey(typed);
            const matches = hotstringEntries.filter(function (entry) {
                if (!entry || entry.disabled) return false;
                const candidate = String(entry.abbr || '').trim();
                const candidateKey = normalizeHotstringAbbrKey(candidate);
                return candidateKey.indexOf(typedKey) === 0 && candidateKey.length >= typedKey.length;
            }).map(function (entry) {
                return {
                    entry: entry,
                    exact: normalizeHotstringAbbrKey(entry.abbr) === typedKey
                };
            });

            matches.sort(function (left, right) {
                if (left.exact !== right.exact) return left.exact ? -1 : 1;
                const lengthDiff = String(left.entry.abbr || '').length - String(right.entry.abbr || '').length;
                if (lengthDiff) return lengthDiff;
                return String(left.entry.abbr || '').localeCompare(String(right.entry.abbr || ''), 'ru');
            });
            return matches.length ? matches[0] : null;
        }
        function syncHotstringAbbrHintLayout(hasSuggestion) {
            const line = hotstringGlobalAbbrHint && hotstringGlobalAbbrHint.querySelector('.inline-hint-line');
            if (!line) return;
            line.style.transform = hasSuggestion
                ? 'translate3d(' + (-hotstringGlobalAbbr.scrollLeft) + 'px, 0, 0)'
                : '';
        }
        function renderHotstringAbbrHint() {
            const match = findHotstringAbbrSuggestion();
            hotstringGlobalAbbrHint.textContent = '';
            hotstringGlobalAbbrShell.classList.toggle('is-conflict', !!(match && match.exact));
            hotstringGlobalAbbr.setAttribute('aria-invalid', match && match.exact ? 'true' : 'false');
            hotstringGlobalAbbr.removeAttribute('title');
            if (!match) {
                if (hotstringGlobalAbbrHintStatus.textContent)
                    hotstringGlobalAbbrHintStatus.textContent = '';
                syncHotstringAbbrHintLayout(false);
                return null;
            }

            const entry = match.entry;
            const line = document.createElement('span');
            line.className = 'inline-hint-line';
            const prefix = document.createElement('span');
            prefix.className = 'inline-hint-prefix';
            prefix.textContent = hotstringGlobalAbbr.value;
            const completion = document.createElement('span');
            completion.className = 'completion';
            const suffix = String(entry.abbr || '').slice(hotstringGlobalAbbr.value.length);
            const replacement = String(entry.replacement || '').replace(/\s+/g, ' ').trim();
            completion.textContent = suffix + ' → ' + replacement;
            line.appendChild(prefix);
            line.appendChild(completion);
            hotstringGlobalAbbrHint.appendChild(line);
            if (match.exact) {
                const message = 'Сокращение «' + entry.abbr + '» уже существует: ' + replacement;
                if (hotstringGlobalAbbrHintStatus.textContent !== message)
                    hotstringGlobalAbbrHintStatus.textContent = message;
                hotstringGlobalAbbr.setAttribute('title', message);
            } else if (hotstringGlobalAbbrHintStatus.textContent) {
                hotstringGlobalAbbrHintStatus.textContent = '';
            }
            syncHotstringAbbrHintLayout(true);
            return match;
        }
        function formIsComplete(abbrSuggestion) {
            const abbr = String(hotstringGlobalAbbr.value || '').trim();
            const replacement = String(hotstringGlobalReplacement.value || '').trim();
            return !!(abbr && replacement && !abbrSuggestion?.exact);
        }
        function syncSaveState() {
            if (!hotstringGlobalSave) return;
            const abbrSuggestion = renderHotstringAbbrHint();
            hotstringGlobalSave.disabled = !formIsComplete(abbrSuggestion);
        }
        function reportLayout() {
            if (!dialogMain) {
                chrome.webview.postMessage('layout|180');
                return;
            }
            const measured = Math.ceil(dialogMain.getBoundingClientRect().height);
            chrome.webview.postMessage('layout|' + Math.max(180, measured));
        }
        function scheduleLayoutReport(delay) {
            if (!allowLayoutReports)
                return;
            clearTimeout(layoutTimer);
            layoutTimer = setTimeout(function () {
                reportLayout();
            }, typeof delay === 'number' ? delay : 0);
        }
        function cancel() {
            chrome.webview.postMessage('cancel');
        }
        function submitForm() {
            const abbrSuggestion = renderHotstringAbbrHint();
            if (abbrSuggestion && abbrSuggestion.exact) {
                setMessage('Такое сокращение уже существует. Придумайте другой ярлык.', true);
                return;
            }
            if (!formIsComplete(abbrSuggestion)) {
                setMessage('Введите сокращение и текст замены.', true);
                return;
            }
            const abbrValue = String(hotstringGlobalAbbr.value || '').trim();
            const replacementValue = String(hotstringGlobalReplacement.value || '').trim();
            chrome.webview.postMessage('submit|' + enc(abbrValue) + '|' + enc(replacementValue));
        }

        __BRAND_SUGGESTIONS__
        const suggestBrand = createHotstringBrandSource('brand-names', () => refreshBrandCompletion());
        const refreshBrandCompletion = attachInlineInputCompletion(hotstringGlobalReplacement, suggestBrand);

        ['input', 'change'].forEach(function (eventName) {
            hotstringGlobalAbbr.addEventListener(eventName, function () { setMessage('', false); syncSaveState(); });
            hotstringGlobalReplacement.addEventListener(eventName, function () { syncSaveState(); });
        });
        hotstringGlobalForm.addEventListener('submit', function (event) { event.preventDefault(); submitForm(); });
        hotstringGlobalAbbr.addEventListener('scroll', function () { syncHotstringAbbrHintLayout(!!findHotstringAbbrSuggestion()); });
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                event.preventDefault();
                cancel();
                return;
            }
            if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) { event.preventDefault(); submitForm(); }
        }, true);
        window.addEventListener('resize', function () {
            scheduleLayoutReport(32);
        });
        requestAnimationFrame(function () {
            requestAnimationFrame(function () {
                hotstringGlobalAbbr.focus();
                syncSaveState();
                allowLayoutReports = true;
                reportLayout();
            });
        });
        )"
        script := StrReplace(script, "__HOTSTRING_ENTRIES__", encodedEntries)
        script := StrReplace(script, "__BRAND_SUGGESTIONS__", HotstringBrandSuggestions.Script())
        return UiWebView.InlineCompletionScript() . script
    }

}
