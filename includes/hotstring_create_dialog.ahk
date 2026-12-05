class HotstringCreateDialog {
    static activeState := ""
    static activeHwnd := 0
    static activeDialog := ""
    static shell := ""

    static ContentWidth() {
        return 400
    }

    static ContentHeight() {
        return 220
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
        optionsEncoded := HotstringEditor.UrlEncode(request.options)
        json := request.categoryId = "__new__"
            ? HotstringEditor.CreateCategoryAndAddEntry(
                HotstringEditor.UrlEncode(request.newCategoryName),
                HotstringEditor.UrlEncode(request.newCategoryDescription),
                HotstringEditor.UrlEncode(request.abbr),
                HotstringEditor.UrlEncode(request.replacement),
                optionsEncoded,
                ""
            )
            : HotstringEditor.AddDashboardEntry(
                request.categoryId,
                HotstringEditor.UrlEncode(request.abbr),
                HotstringEditor.UrlEncode(request.replacement),
                optionsEncoded,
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
        if (parts.Length < 7)
            return
        payload := {
            abbr: Trim(NameInputDialog.UrlDecode(parts[2])),
            replacement: NameInputDialog.UrlDecode(parts[3]),
            categoryId: NameInputDialog.UrlDecode(parts[4]),
            newCategoryName: Trim(NameInputDialog.UrlDecode(parts[5])),
            newCategoryDescription: Trim(NameInputDialog.UrlDecode(parts[6])),
            options: NameInputDialog.UrlDecode(parts[7])
        }
        if (payload.abbr = "" || Trim(payload.replacement) = "")
            return
        if (payload.categoryId = "__new__" && payload.newCategoryName = "")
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
            .hotstring-add-new-category-row.is-hidden,
            .field-as-placeholder.is-hidden {
                display: none !important;
            }
            .hotstring-add-fields input[type='text'],
            .hotstring-add-fields select {
                width: 100%;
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
            .hotstring-add-fields select {
                color-scheme: dark;
                cursor: pointer;
            }
            .hotstring-category-field {
                display: grid;
                gap: var(--space-1);
                min-width: 0;
            }
            .hotstring-category-field label {
                color: var(--text-secondary);
                font: 500 var(--text-caption)/var(--leading-secondary) var(--font);
            }
            .hotstring-add-fields input[type='text']:focus,
            .hotstring-add-fields select:focus {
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
            .hotstring-options-panel {
                min-width: 0;
            }
            .hotstring-settings-group {
                margin: 0;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background: rgba(154, 164, 178, .06);
                overflow: hidden;
            }
            .hotstring-settings-group-label {
                display: flex;
                align-items: center;
                justify-content: space-between;
                gap: 12px;
                list-style: none;
                cursor: pointer;
                box-sizing: border-box;
                min-height: var(--control-height);
                padding: 0 12px;
                color: var(--text);
                font: 600 13px/1 var(--font);
                user-select: none;
            }
            .hotstring-settings-group-label::-webkit-details-marker {
                display: none;
            }
            .hotstring-settings-group-title {
                min-width: 0;
            }
            .hotstring-settings-group-value {
                color: var(--muted);
                font-weight: 600;
                white-space: nowrap;
            }
            .hotstring-settings-group-value.is-default {
                color: var(--accent-text);
            }
            .hotstring-settings-group-list {
                display: grid;
                gap: 2px;
                padding: 6px;
                border-top: 1px solid var(--line);
            }
            .hotstring-option {
                display: grid;
                grid-template-columns: minmax(0, 1fr) auto;
                align-items: center;
                gap: 10px;
                width: 100%;
                min-width: 0;
                margin: 0;
                padding: 8px 10px;
                border: 1px solid transparent;
                border-radius: var(--radius-control);
                background: transparent;
                color: var(--text);
                text-align: left;
                cursor: pointer;
            }
            .hotstring-option:hover,
            .hotstring-option:focus-visible {
                border-color: var(--line-hover);
                background: rgba(154, 164, 178, .08);
                outline: none;
            }
            .hotstring-option.is-active {
                border-color: var(--accent-border-soft);
                background: rgba(114, 224, 106, .08);
            }
            .hotstring-option-copy {
                display: grid;
                gap: 2px;
                min-width: 0;
            }
            .hotstring-option-label {
                color: var(--text);
                font: 600 13px/1.2 var(--font);
            }
            .hotstring-option-code {
                color: var(--accent-text);
                font: 700 11px/1 var(--font-mono);
            }
            .hotstring-option-hint {
                color: var(--muted);
                font: 400 11px/1.35 var(--font);
            }
            .hotstring-option-marker,
            .feature-switch {
                flex: 0 0 auto;
                width: 18px;
                height: 18px;
            }
            .hotstring-option-marker {
                border: 1px solid var(--line-control);
                border-radius: 999px;
                background: transparent;
            }
            .hotstring-option.is-active .hotstring-option-marker {
                border-color: var(--accent);
                background: var(--accent);
                box-shadow: inset 0 0 0 3px var(--bg);
            }
            .feature-switch-track {
                display: block;
                width: 28px;
                height: 16px;
                border-radius: 999px;
                background: rgba(154, 164, 178, .28);
                position: relative;
            }
            .feature-switch-thumb {
                position: absolute;
                top: 2px;
                left: 2px;
                width: 12px;
                height: 12px;
                border-radius: 999px;
                background: var(--text);
                transition: left .12s ease;
            }
            .hotstring-option.is-active .feature-switch-track {
                background: rgba(114, 224, 106, .55);
            }
            .hotstring-option.is-active .feature-switch-thumb {
                left: 14px;
            }
            footer {
                display: flex;
                flex-direction: column;
                align-items: stretch;
                gap: var(--space-2);
                border-top: 0;
                padding-top: 0;
                padding-bottom: 0;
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
                <div class='hotstring-add-fields hotstring-add-fields-primary'>
                    <span class='input-shell hotstring-abbr-input-shell'>
                        <span class='inline-hint' id='hotstringGlobalAbbrHint' aria-hidden='true'></span>
                        <input id='hotstringGlobalAbbr' type='text' autocomplete='off' spellcheck='false' placeholder='Сокращение' aria-label='Сокращение' aria-describedby='hotstringGlobalAbbrHintStatus'>
                    </span>
                    <span class='hotstring-abbr-hint-status' id='hotstringGlobalAbbrHintStatus' role='status' aria-live='polite'></span>
                    <div class='inline-completion-field'>
                        <input id='hotstringGlobalReplacement' type='text' autocomplete='off' spellcheck='false' placeholder='Текст замены' aria-label='Текст замены'>
                    </div>
                    <div class='hotstring-category-field'>
                        <label id='hotstringGlobalCategoryLabel' for='hotstringGlobalCategory'>Категория</label>
                        <select id='hotstringGlobalCategory' aria-labelledby='hotstringGlobalCategoryLabel' data-dashboard-select-fill-viewport='1'>
                            __HOTSTRING_CATEGORY_OPTIONS__
                        </select>
                    </div>
                </div>
                <div class='hotstring-add-fields hotstring-add-fields-secondary'>
                    <div class='hotstring-options-panel' id='hotstringGlobalOptionsPanel'></div>
                    <input id='hotstringGlobalOptions' type='hidden' value=''>
                </div>
                <div class='hotstring-add-fields hotstring-add-new-category-row is-hidden'>
                    <input id='hotstringGlobalNewCategory' class='hotstring-global-new-category-name field-as-placeholder is-hidden' type='text' maxlength='48' autocomplete='off' spellcheck='false' placeholder='Новая категория' aria-label='Новая категория'>
                    <input id='hotstringGlobalNewCategoryDescription' class='hotstring-global-new-category-description field-as-placeholder is-hidden' type='text' maxlength='120' autocomplete='off' spellcheck='false' placeholder='Описание (необязательно)' aria-label='Описание категории'>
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
        html := StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
        return StrReplace(html, "__HOTSTRING_CATEGORY_OPTIONS__", DashboardPanels.HotstringCategoryOptionsHtml())
    }

    static Script(entriesJson := "[]") {
        encodedEntries := HotstringEditor.UrlEncode(entriesJson)
        script := "
        (
        const hotstringEntries = JSON.parse(decodeURIComponent('__HOTSTRING_ENTRIES__'));
        const hotstringGlobalForm = document.getElementById('hotstringGlobalForm');
        const hotstringGlobalCategory = document.getElementById('hotstringGlobalCategory');
        const hotstringGlobalAbbr = document.getElementById('hotstringGlobalAbbr');
        const hotstringGlobalReplacement = document.getElementById('hotstringGlobalReplacement');
        const hotstringGlobalOptions = document.getElementById('hotstringGlobalOptions');
        const hotstringGlobalOptionsPanel = document.getElementById('hotstringGlobalOptionsPanel');
        const hotstringGlobalNewCategory = document.getElementById('hotstringGlobalNewCategory');
        const hotstringGlobalNewCategoryDescription = document.getElementById('hotstringGlobalNewCategoryDescription');
        const hotstringGlobalSave = document.getElementById('hotstringGlobalSave');
        const hotstringGlobalMessage = document.getElementById('hotstringGlobalModalMessage');
        const hotstringGlobalAbbrHint = document.getElementById('hotstringGlobalAbbrHint');
        const hotstringGlobalAbbrHintStatus = document.getElementById('hotstringGlobalAbbrHintStatus');
        const hotstringGlobalAbbrShell = hotstringGlobalAbbr.closest('.hotstring-abbr-input-shell');
        const dialogMain = document.querySelector('main');
        const newCategoryNameWrap = hotstringGlobalNewCategory;
        const newCategoryDescriptionWrap = hotstringGlobalNewCategoryDescription;
        const newCategoryRow = document.querySelector('.hotstring-add-new-category-row');
        let layoutTimer = 0;
        let allowLayoutReports = false;
        let dashboardSelectRefreshTimer = 0;
        const dashboardSelectState = {
            layer: null,
            openSelect: null,
            activeOptionIndex: -1,
            buttons: new WeakMap(),
            rootObserver: null,
            patched: false
        };

        const optionDefs = [
            { kind: 'standard', key: 'standard', label: 'Стандартный', hint: 'Пробел, Enter или знак препинания запускает замену; регистр подстраивается под набор', title: 'Обычное сокращение: завершите набор пробелом или Enter, регистр замены следует за набором' },
            { kind: 'flag', key: '*', code: '*', label: 'Мгновенный', hint: 'Замена сработает сразу после последней буквы сокращения', title: 'Завершающий символ (пробел, точка, Enter) не нужен для срабатывания' },
            { kind: 'flag', key: '?', code: '?', label: 'Внутри слова', hint: 'Сработает, даже если перед сокращением стоит буква или цифра', title: 'Сокращение срабатывает внутри другого слова' },
            { kind: 'flag', key: 'B0', code: 'B0', label: 'Без стирания', hint: 'Сокращение остаётся в тексте, замена добавляется после него', title: 'AutoHotkey не стирает набранное сокращение перед вставкой' },
            { kind: 'case', key: 'C', code: 'C', label: 'Точный регистр', hint: 'Сработает только если регистр совпадает с записью', title: 'Сокращение должно точно совпадать с записью по регистру' },
            { kind: 'flag', key: 'O', code: 'O', label: 'Без символа после', hint: 'Пробел или Enter запускает замену, но сам не попадает в текст', title: 'Завершающий символ нужен для срабатывания, но не появится в документе' }
        ];

        function esc(value) {
            return String(value || '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&#39;');
        }
        function escapeHtml(value) { return esc(value); }
        function enc(value) { return encodeURIComponent(String(value || '')); }
        function visibleElement(element) {
            if (!element || element.hidden || element.disabled) return false;
            if (element.closest && element.closest('.is-hidden, [aria-hidden="true"]')) return false;
            return !!(element.offsetWidth || element.offsetHeight || element.getClientRects().length);
        }
        function setMessage(text, isError) {
            if (!hotstringGlobalMessage) return;
            hotstringGlobalMessage.textContent = text || '';
            hotstringGlobalMessage.classList.toggle('is-error', !!isError);
            scheduleLayoutReport(16);
        }
        function parseOptions(options) {
            const value = String(options || '').replace(/\s/g, '').toUpperCase();
            return {
                star: value.includes('*'),
                q: value.includes('?'),
                b0: value.includes('B0'),
                c: value.includes('C'),
                o: value.includes('O')
            };
        }
        function buildOptions(state) {
            let value = '';
            if (state.star) value += '*';
            if (state.q) value += '?';
            if (state.b0) value += 'B0';
            if (state.c) value += 'C';
            if (state.o) value += 'O';
            return value;
        }
        function isStandard(state) {
            return !state.star && !state.q && !state.b0 && !state.c && !state.o;
        }
        function optionsLabel(state) {
            const modifiers = [];
            if (state.q) modifiers.push('внутри слова');
            if (state.b0) modifiers.push('без стирания');
            if (state.c) modifiers.push('точный регистр');
            if (state.o) modifiers.push('без символа после');
            if (state.star) {
                if (!modifiers.length) return 'Мгновенный';
                return 'Мгновенный · ' + modifiers.join(' · ');
            }
            if (!modifiers.length) return 'Стандартный';
            if (modifiers.length === 1)
                return modifiers[0].charAt(0).toUpperCase() + modifiers[0].slice(1);
            return 'Стандартный · ' + modifiers.join(' · ');
        }
        function setOptionButton(button, active) {
            button.classList.toggle('is-active', !!active);
            button.setAttribute('aria-pressed', active ? 'true' : 'false');
        }
        function normalizeHotstringAbbrKey(value) {
            return String(value || '')
                .trim()
                .toLocaleLowerCase('ru-RU')
                .replace(/ё/g, 'е');
        }
        function hotstringAbbrConflict(abbrA, optionsA, abbrB, optionsB) {
            const left = String(abbrA || '');
            const right = String(abbrB || '');
            if (!left || !right) return false;
            return normalizeHotstringAbbrKey(left) === normalizeHotstringAbbrKey(right);
        }
        function findHotstringAbbrSuggestion() {
            const raw = String(hotstringGlobalAbbr.value || '');
            const typed = raw.trim();
            if (!typed || typed !== raw || /[,;\n]/.test(raw)) return null;

            const typedKey = normalizeHotstringAbbrKey(typed);
            const options = String(hotstringGlobalOptions.value || '');
            const matches = hotstringEntries.filter(function (entry) {
                if (!entry || entry.disabled) return false;
                const candidate = String(entry.abbr || '').trim();
                const candidateKey = normalizeHotstringAbbrKey(candidate);
                return candidateKey.indexOf(typedKey) === 0 && candidateKey.length >= typedKey.length;
            }).map(function (entry) {
                return {
                    entry: entry,
                    exact: hotstringAbbrConflict(typed, options, entry.abbr, entry.options || '')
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
            const categoryId = String(hotstringGlobalCategory.value || '').trim();
            if (!abbr || !replacement) return false;
            if (abbrSuggestion && abbrSuggestion.exact) return false;
            if (categoryId === '__new__' && !String(hotstringGlobalNewCategory.value || '').trim())
                return false;
            return true;
        }
        function syncSaveState() {
            if (!hotstringGlobalSave) return;
            const abbrSuggestion = renderHotstringAbbrHint();
            hotstringGlobalSave.disabled = !formIsComplete(abbrSuggestion);
        }
        function reportLayout() {
            if (!dialogMain) {
                chrome.webview.postMessage('layout|220');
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
        function renderOptionsPanel(options) {
            const state = parseOptions(options);
            let items = '';
            optionDefs.forEach(function (def) {
                const active = def.kind === 'standard'
                    ? isStandard(state)
                    : def.key === '*'
                        ? state.star
                        : def.key === '?'
                            ? state.q
                            : def.key === 'B0'
                                ? state.b0
                                : def.key === 'C'
                                    ? state.c
                                    : state.o;
                const hint = def.hint ? def.hint + '. ' : '';
                const code = def.code ? '<code class=\"hotstring-option-code\">' + esc(def.code) + '</code> ' : '';
                const switchHtml = def.kind === 'standard'
                    ? '<span class=\"hotstring-option-marker\" aria-hidden=\"true\"></span>'
                    : '<span class=\"feature-switch hotstring-option-switch\" aria-hidden=\"true\"><span class=\"feature-switch-track\"><span class=\"feature-switch-thumb\"></span></span></span>';
                items += '<button class=\"hotstring-option' + (def.kind === 'standard' ? ' hotstring-option--standard' : '') + (active ? ' is-active' : '') + '\"'
                    + ' type=\"button\" data-hotstring-option-kind=\"' + esc(def.kind) + '\" data-hotstring-option-key=\"' + esc(def.key) + '\"'
                    + ' aria-pressed=\"' + (active ? 'true' : 'false') + '\" title=\"' + esc(hint + (def.title || '')) + '\">'
                    + '<span class=\"hotstring-option-copy\"><span class=\"hotstring-option-label\">' + code + esc(def.label) + '</span><span class=\"hotstring-option-hint\">' + esc(def.hint) + '</span></span>'
                    + switchHtml
                    + '</button>';
            });

            hotstringGlobalOptionsPanel.innerHTML =
                '<details class=\"hotstring-settings-group hotstring-settings-group--advanced\">'
                + '<summary class=\"hotstring-settings-group-label\">'
                + '<span class=\"hotstring-settings-group-title\">Режим срабатывания</span>'
                + '<span class=\"hotstring-settings-group-value' + (isStandard(state) ? ' is-default' : '') + '\" data-hotstring-options-summary>' + esc(optionsLabel(state)) + '</span>'
                + '</summary>'
                + '<div class=\"hotstring-settings-group-list\">' + items + '</div>'
                + '</details>';

            hotstringGlobalOptions.value = buildOptions(state);
            const details = hotstringGlobalOptionsPanel.querySelector('.hotstring-settings-group--advanced');
            if (details) {
                details.open = false;
                details.addEventListener('toggle', function () { scheduleLayoutReport(16); });
            }
        }
        function readState() {
            const state = { star: false, q: false, b0: false, c: false, o: false };
            hotstringGlobalOptionsPanel.querySelectorAll('.hotstring-option').forEach(function (button) {
                const kind = button.dataset.hotstringOptionKind || '';
                const key = button.dataset.hotstringOptionKey || '';
                const active = button.classList.contains('is-active');
                if (kind === 'standard' || !active) return;
                if (key === '*') state.star = true;
                else if (key === '?') state.q = true;
                else if (key === 'B0') state.b0 = true;
                else if (key === 'C') state.c = true;
                else if (key === 'O') state.o = true;
            });
            return state;
        }
        function applyState(state) {
            hotstringGlobalOptionsPanel.querySelectorAll('.hotstring-option').forEach(function (button) {
                const kind = button.dataset.hotstringOptionKind || '';
                const key = button.dataset.hotstringOptionKey || '';
                let active = false;
                if (kind === 'standard')
                    active = isStandard(state);
                else if (key === '*')
                    active = state.star;
                else if (key === '?')
                    active = state.q;
                else if (key === 'B0')
                    active = state.b0;
                else if (key === 'C')
                    active = state.c;
                else if (key === 'O')
                    active = state.o;
                setOptionButton(button, active);
            });
            hotstringGlobalOptions.value = buildOptions(state);
            const summary = hotstringGlobalOptionsPanel.querySelector('[data-hotstring-options-summary]');
            if (summary) {
                summary.textContent = optionsLabel(state);
                summary.classList.toggle('is-default', isStandard(state));
            }
        }
        function syncCategoryMode() {
            const isNew = hotstringGlobalCategory.value === '__new__';
            if (newCategoryRow) newCategoryRow.classList.toggle('is-hidden', !isNew);
            if (newCategoryNameWrap) newCategoryNameWrap.classList.toggle('is-hidden', !isNew);
            if (newCategoryDescriptionWrap) newCategoryDescriptionWrap.classList.toggle('is-hidden', !isNew);
            syncSaveState();
            scheduleLayoutReport(16);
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
                setMessage(hotstringGlobalCategory.value === '__new__' && hotstringGlobalAbbr.value.trim() && hotstringGlobalReplacement.value.trim()
                    ? 'Введите название новой категории.' : 'Введите сокращение и текст замены.', true);
                return;
            }
            const abbrValue = String(hotstringGlobalAbbr.value || '').trim();
            const replacementValue = String(hotstringGlobalReplacement.value || '').trim();
            const categoryId = String(hotstringGlobalCategory.value || '');
            const newName = String(hotstringGlobalNewCategory.value || '').trim();
            const newDescription = String(hotstringGlobalNewCategoryDescription.value || '').trim();
            const optionsValue = String(hotstringGlobalOptions.value || '');
            chrome.webview.postMessage('submit|' + enc(abbrValue) + '|' + enc(replacementValue) + '|' + enc(categoryId) + '|' + enc(newName) + '|' + enc(newDescription) + '|' + enc(optionsValue));
        }

        __DASHBOARD_SELECT__
        __BRAND_SUGGESTIONS__
        const suggestBrand = createHotstringBrandSource('brand-names', () => refreshBrandCompletion());
        const refreshBrandCompletion = attachInlineInputCompletion(hotstringGlobalReplacement, suggestBrand);

        renderOptionsPanel('');
        installDashboardSelectValueSync();
        observeDashboardSelects();
        refreshDashboardSelects();
        syncCategoryMode();
        hotstringGlobalOptionsPanel.addEventListener('click', function (event) {
            const button = event.target.closest('.hotstring-option');
            if (!button || button.disabled) return;
            event.preventDefault();
            const kind = button.dataset.hotstringOptionKind || '';
            const key = button.dataset.hotstringOptionKey || '';
            const isActive = button.classList.contains('is-active');
            let state = readState();
            if (kind === 'standard') {
                state = { star: false, q: false, b0: false, c: false, o: false };
            } else if (kind === 'case') {
                state.c = !isActive;
            } else if (key === '*') {
                state.star = !isActive;
            } else if (key === '?') {
                state.q = !isActive;
            } else if (key === 'B0') {
                state.b0 = !isActive;
            } else if (key === 'O') {
                state.o = !isActive;
            }
            applyState(state);
            setMessage('', false);
            syncSaveState();
        });
        hotstringGlobalCategory.addEventListener('change', function () { setMessage('', false); syncCategoryMode(); });
        ['input', 'change'].forEach(function (eventName) {
            hotstringGlobalAbbr.addEventListener(eventName, function () { setMessage('', false); syncSaveState(); });
            hotstringGlobalReplacement.addEventListener(eventName, function () { syncSaveState(); });
            hotstringGlobalNewCategory.addEventListener(eventName, function () { syncSaveState(); });
        });
        hotstringGlobalForm.addEventListener('submit', function (event) { event.preventDefault(); submitForm(); });
        hotstringGlobalSave.addEventListener('click', function (event) { event.preventDefault(); submitForm(); });
        hotstringGlobalAbbr.addEventListener('scroll', function () { syncHotstringAbbrHintLayout(!!findHotstringAbbrSuggestion()); });
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                if (dashboardSelectState.openSelect) {
                    event.preventDefault();
                    event.stopPropagation();
                    closeDashboardSelect();
                    return;
                }
                event.preventDefault();
                cancel();
                return;
            }
            if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) { event.preventDefault(); submitForm(); }
        }, true);
        window.addEventListener('resize', function () {
            scheduleLayoutReport(32);
        });
        if (hotstringGlobalOptionsPanel) {
            hotstringGlobalOptionsPanel.addEventListener('toggle', function () {
                scheduleLayoutReport(16);
            }, true);
        }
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
        return UiWebView.InlineCompletionScript()
            . StrReplace(script, "__DASHBOARD_SELECT__", DashboardScriptSelect.Part())
    }

}
