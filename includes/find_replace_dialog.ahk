class FindReplaceDialog {
    static activeState := ""
    static activeHwnd := 0
    static activeDialog := ""
    static shell := ""
    static draft := { find: "", replacement: "", saveAsAutocorrect: true, flags: "i,w,p" }
    static suggestionWorkerRunning := false

    static OnShellMessage(message) {
        if IsObject(this.activeState) && this.activeState.result = ""
            this.OnMessage(this.activeState, message)
    }

    static CancelShell(*) {
        this.Resolve(this.activeState, "cancel")
    }

    static Open(*) {
        return this.OpenWithSeed()
    }

    static OpenWithSeed(seed := "") {
        if !this.CanUseWebView()
            return this.FallbackPrompt(seed)

        if this.IsOpen() {
            this.Resolve(this.activeState, "toggle")
            return false
        }

        request := this.Prompt(seed)
        if !IsObject(request)
            return false

        if request.HasOwnProp("topics")
            result := JobManager.ReplaceInActiveSubtitle(
                request.find,
                request.replacement,
                request.saveAsAutocorrect,
                request.flags,
                request.HasOwnProp("selectedForms") ? request.selectedForms : "",
                request.topics
            )
        else
            result := JobManager.ReplaceInActiveSubtitle(
                request.find,
                request.replacement,
                request.saveAsAutocorrect,
                request.flags,
                request.HasOwnProp("selectedForms") ? request.selectedForms : ""
            )
        if !IsObject(result)
            result := { ok: false, kind: "error", message: "Не удалось выполнить замену." }

        if result.ok
            this.StoreDraft("", "", true, "i,w,p")

        title := result.ok
            ? (result.HasOwnProp("count") && result.count = 0 ? "Автозамены добавлены" : "Текст заменён")
            : "Замена не выполнена"
        kind := result.HasOwnProp("kind") ? result.kind : (result.ok ? "success" : "error")
        try NotificationCenter.Show(title, result.message, kind)
        return result.ok
    }

    static IsOpen() {
        return IsObject(this.activeState) && this.activeState.result = ""
    }

    static IsDialogForeground() {
        return this.activeHwnd && WinActive("ahk_id " this.activeHwnd)
    }

    static Prompt(seed := "") {
        if !this.CanUseWebView()
            return this.FallbackPrompt(seed)

        hintFind := this.ReadInlineCompletionFindWord()
        seedFind := IsObject(seed) && seed.HasOwnProp("find") ? Trim(seed.find) : ""
        seedReplacement := IsObject(seed) && seed.HasOwnProp("replacement") ? seed.replacement : ""
        seedHasReplacement := IsObject(seed) && seed.HasOwnProp("replacement")
        focusReplace := (seedFind != "") || (hintFind != "")
        if IsObject(seed) && seed.HasOwnProp("focusReplace")
            focusReplace := !!seed.focusReplace
        state := {
            result: "",
            find: seedFind != "" ? seedFind : (hintFind != "" ? hintFind : this.draft.find),
            replacement: seedHasReplacement ? seedReplacement : this.draft.replacement,
            saveAsAutocorrect: this.draft.saveAsAutocorrect,
            flags: this.draft.flags,
            focusReplace: focusReplace,
            contentH: 0,
            contentW: 0,
            layoutSeq: 0,
            revealed: false,
            suggestions: Map()
        }
        dialog := ""
        escHotkey := ""
        dialogHwnd := 0
        referenceHwnd := 0
        focusMonitor := ""
        this.activeState := state
        try {
            referenceHwnd := WinExist("A")
            state.referenceHwnd := referenceHwnd
            state.subtitlePath := JobManager.ActiveSubtitlePath()
            dataJson := this.DialogDataJson(state)
            html := this.Html()
            css := this.HostCss()
            script := this.Script(dataJson)
            dialog := this.shell := NameInputDialog.ReuseDialog(this.shell, html, css, script,
                ObjBindMethod(this, "OnShellMessage"), ObjBindMethod(this, "CancelShell"))
            dialog.Gui.Title := this.WindowTitle(state.subtitlePath)
            dialogHwnd := dialog.Hwnd
            this.activeHwnd := dialogHwnd
            this.activeDialog := dialog
            escHotkey := NameInputDialog.InstallEscHotkey(dialogHwnd, state)

            if !NameInputDialog.ShowPrepared(dialog, this.ContentWidth(), this.ContentHeight(), referenceHwnd, state,
                () => this.ApplyMeasuredSize(state, state.contentH, state.contentW)) {
                if (state.result != "")
                    return ""
                return this.FallbackPrompt()
            }
            focusMonitor := NameInputDialog.StartFocusLossMonitor(dialogHwnd, state)
            this.ScheduleSuggestions(state)

            while (state.result = "" && IsObject(dialog))
                Sleep(25)

            if (state.result != "apply")
                return ""
            return {
                find: state.find,
                replacement: state.replacement,
                saveAsAutocorrect: state.saveAsAutocorrect,
                flags: state.flags,
                selectedForms: state.HasOwnProp("selectedForms") ? state.selectedForms : "",
                topics: state.HasOwnProp("topics") ? state.topics : ""
            }
        } catch as err {
            AppErrorHandler.Report("FindReplaceDialog.Prompt", err)
            return this.FallbackPrompt()
        } finally {
            if (IsObject(this.activeState) && ObjPtr(this.activeState) = ObjPtr(state))
                this.activeState := ""
            if (this.activeHwnd = dialogHwnd)
                this.activeHwnd := 0
            if IsObject(this.activeDialog) && IsObject(dialog) && ObjPtr(this.activeDialog) = ObjPtr(dialog)
                this.activeDialog := ""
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

    static ContentHeight() {
        ; Compact base height; live layout reports shrink/grow to content.
        return 148
    }

    static MaxContentHeight(hwnd) {
        try {
            MonitorGetWorkArea(NameInputDialog.MonitorForReference(hwnd), , &top, , &bottom)
            return Floor((bottom - top) * 0.90)
        }
        return 600
    }

    static MaxContentWidth(hwnd) {
        try {
            MonitorGetWorkArea(NameInputDialog.MonitorForReference(hwnd), &left, , &right)
            return Floor((right - left) * 0.92)
        }
        return 1200
    }

    static ContentWidth() {
        return 460
    }

    static WindowTitle(subtitlePath := "") {
        fileName := ""
        if (subtitlePath != "")
            SplitPath(subtitlePath, &fileName)
        else if VlcController.HasRecentMediaInfo()
            fileName := VlcController.cachedMediaInfo.fileName
        if (fileName = "")
            return "Поиск и замена в авторасшифровке"
        return 'Поиск и замена в авторасшифровке "' fileName '"'
    }

    static HostCss() {
        return "
        (
        html, body {
            width: 100%;
            height: 100%;
            margin: 0;
            padding: 0;
        }
        html {
            overflow: hidden;
        }
        body {
            display: block;
            height: 100%;
            overflow-x: hidden;
            overflow-y: auto;
            overscroll-behavior: contain;
        }
        main {
            width: 100%;
            min-height: 0;
            max-height: 100%;
            overflow: visible;
        }
        )"
    }

    static CanUseWebView() {
        return NameInputDialog.CanUseWebView()
    }

    static FallbackPrompt(seed := "") {
        ThemedDialog.Alert(
            this.WindowTitle(),
            "Для поиска и замены нужен Microsoft Edge WebView2 Runtime. Установите WebView2 и повторите попытку."
        )
        return false
    }

    static StoreDraft(find, replacement, saveAsAutocorrect, flags) {
        this.draft := {
            find: find,
            replacement: replacement,
            saveAsAutocorrect: !!saveAsAutocorrect,
            flags: Trim(flags) != "" ? flags : "i,w,p"
        }
    }

    static OnMessage(state, message) {
        if (message = "brand-names") {
            HotstringBrandSuggestions.PostDictionary(this.activeDialog)
            return
        }

        if InStr(message, "layout|") = 1 {
            parts := StrSplit(message, "|")
            if (parts.Length >= 2 && IsNumber(parts[2]) && Integer(parts[2]) >= 100) {
                state.contentH := Integer(parts[2])
                state.contentW := parts.Length >= 3 && IsNumber(parts[3]) ? Integer(parts[3]) : 0
                state.layoutSeq += 1
                if state.revealed
                    this.ApplyMeasuredSize(state, state.contentH, state.contentW)
            }
            return
        }

        if InStr(message, "wordforms|") = 1 || InStr(message, "similar|") = 1 {
            parts := StrSplit(message, "|")
            kind := parts[1]
            if (parts.Length < (kind = "wordforms" ? 4 : 3))
                return
            state.suggestions[kind] := parts
            this.ScheduleSuggestions(state)
            return
        }

        if InStr(message, "draft|") = 1 {
            parts := StrSplit(message, "|")
            if (parts.Length < 5)
                return
            find := NameInputDialog.UrlDecode(parts[2])
            replacement := NameInputDialog.UrlDecode(parts[3])
            saveAs := parts[4] = "1"
            flags := parts.Length >= 5 ? NameInputDialog.UrlDecode(parts[5]) : "i,w,p"
            this.StoreDraft(find, replacement, saveAs, flags)
            if IsObject(state) {
                state.find := find
                state.replacement := replacement
                state.saveAsAutocorrect := saveAs
                state.flags := flags
            }
            return
        }

        if (message = "cancel") {
            this.Resolve(state, "cancel")
            return
        }
        if (InStr(message, "apply|") != 1)
            return

        parts := StrSplit(message, "|")
        if (parts.Length < 4)
            return

        find := Trim(NameInputDialog.UrlDecode(parts[2]))
        if (find = "")
            return

        state.find := find
        state.replacement := NameInputDialog.UrlDecode(parts[3])
        state.saveAsAutocorrect := parts[4] = "1"
        state.flags := parts.Length >= 5 ? NameInputDialog.UrlDecode(parts[5]) : "i,w,p"
        if (Trim(state.flags) = "")
            state.flags := "i,w,p"
        state.selectedForms := parts.Length >= 6 ? NameInputDialog.UrlDecode(parts[6]) : ""
        state.topics := parts.Length >= 7 ? NameInputDialog.UrlDecode(parts[7]) : ""
        this.StoreDraft(state.find, state.replacement, state.saveAsAutocorrect, state.flags)
        state.result := "apply"
    }

    static IsCurrent(state) {
        return IsObject(this.activeState) && ObjPtr(this.activeState) = ObjPtr(state) && state.result = ""
    }

    static ScheduleSuggestions(state) {
        if (state.revealed && state.suggestions.Count && !this.suggestionWorkerRunning)
            SetTimer(ObjBindMethod(this, "LoadSuggestions", state), -1)
    }

    static LoadSuggestions(state, *) {
        if this.suggestionWorkerRunning || !this.IsCurrent(state) || !state.suggestions.Count
            return
        this.suggestionWorkerRunning := true
        try {
            for suggestionKind, suggestionParts in state.suggestions {
                kind := suggestionKind
                parts := suggestionParts
                break
            }
            state.suggestions.Delete(kind)
            requestId := AppUtil.JsonEscape(Trim(parts[2]))
            findBlob := NameInputDialog.UrlDecode(parts[3])
            terms := StrSplit(findBlob, "||")
            if (kind = "wordforms") {
                pairs := this.ProposeWordForms(terms, NameInputDialog.UrlDecode(parts[4]))
                json := '{"type":"wordForms","requestId":"' requestId '","pairs":' RussianMorph.PairsToJson(pairs) "}"
            } else {
                candidates := RussianMorph.ProposeSimilarWords(terms, state.subtitlePath, 5)
                json := '{"type":"similarWords","requestId":"' requestId '","candidates":'
                    . RussianMorph.SimilarCandidatesToJson(candidates) "}"
            }
            if this.IsCurrent(state) && !state.suggestions.Has(kind)
                this.activeDialog.PostWebMessageAsJson(json)
        } catch as err {
            AppErrorHandler.Report("FindReplaceDialog.LoadSuggestions", err)
        } finally {
            this.suggestionWorkerRunning := false
            if IsObject(this.activeState) && this.activeState.result = ""
                this.ScheduleSuggestions(this.activeState)
        }
    }

    static ProposeWordForms(terms, replacement) {
        pairs := []
        seen := Map()
        for term in terms {
            term := Trim(term)
            if (term = "")
                continue
            for pair in RussianMorph.ProposeWordForms(term, replacement) {
                find := Trim(pair.find)
                key := this.SuggestionKey(term) "|" this.SuggestionKey(find)
                if (find = "" || seen.Has(key))
                    continue
                seen[key] := true
                label := pair.HasOwnProp("label") ? pair.label : pair.find " → " pair.replacement
                pairs.Push({sourceTerm: term, find: pair.find, replacement: pair.replacement, label: label})
            }
        }
        return pairs
    }

    static Resolve(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
    }

    static ApplyMeasuredSize(state, contentH, contentW := 0) {
        if !IsObject(this.activeDialog)
            return false
        hwnd := this.activeHwnd
        if (!hwnd)
            return false

        if (!IsNumber(contentH))
            return false
        contentH := Integer(contentH)
        if (contentH < 100)
            return false
        if !IsNumber(contentW)
            contentW := 0
        contentW := Integer(contentW)

        dpiScale := NameInputDialog.DpiScale(hwnd)
        contentH := Round(contentH * dpiScale)
        if (contentW > 0)
            contentW := Round(contentW * dpiScale)

        minClientH := Round(120 * dpiScale)
        maxClientH := this.MaxContentHeight(hwnd)
        targetClientH := Min(maxClientH, Max(minClientH, contentH))

        minClientW := Round(this.ContentWidth() * dpiScale)
        maxClientW := this.MaxContentWidth(hwnd)
        currentClientW := 0
        try WinGetClientPos(, , &currentClientW, , hwnd)
        catch
            return false
        if (currentClientW <= 0)
            return false

        targetClientW := contentW > 0
            ? Min(maxClientW, Max(minClientW, contentW))
            : currentClientW
        referenceHwnd := IsObject(state) && state.HasOwnProp("referenceHwnd")
            ? state.referenceHwnd
            : hwnd
        anchor := IsObject(state) && state.HasOwnProp("revealed") && state.revealed
            ? "center"
            : "preserve"
        return NameInputDialog.ResizeClientAtomic(
            this.activeDialog,
            targetClientW,
            targetClientH,
            referenceHwnd,
            anchor
        )
    }

    static ReadInlineCompletionFindWord() {
        signalPath := AppPaths.UserDataFile("inline-completion.txt")
        if !FileExist(signalPath)
            return ""

        try {
            modifiedAt := FileGetTime(signalPath, "M")
            ageSeconds := DateDiff(A_Now, modifiedAt, "Seconds")
            if (ageSeconds < 0 || ageSeconds > 120)
                return ""

            content := FileRead(signalPath, "UTF-8")
            lines := StrSplit(content, "`n", "`r")
            if (lines.Length < 1)
                return ""

            findWord := Trim(lines[1])
            if (findWord = "" || StrLen(findWord) > 80)
                return ""
            return findWord
        } catch {
            return ""
        }
    }

    static TouchInlineCompletionSignal() {
        signalPath := AppPaths.UserDataFile("inline-completion.txt")
        if !FileExist(signalPath)
            return false
        try {
            FileSetTime(A_Now, signalPath)
            return true
        } catch {
            return false
        }
    }

    static DialogDataJson(state := "") {
        catalogEntries := HotstringRuntime.CatalogEntries()
        cards := []
        cardKeys := Map()
        for entry in catalogEntries {
            if !IsObject(entry) || !entry.HasOwnProp("abbr") || !entry.HasOwnProp("replacement")
                continue
            abbr := Trim(entry.abbr)
            replacement := Trim(entry.replacement)
            if (abbr = "" || replacement = "")
                continue
            key := this.SuggestionKey(abbr) "|" this.SuggestionKey(replacement)
            if cardKeys.Has(key)
                continue
            cardKeys[key] := true
            cards.Push({ abbr: abbr, replacement: replacement })
        }

        subtitlePath := IsObject(state) && state.HasOwnProp("subtitlePath") ? state.subtitlePath : JobManager.ActiveSubtitlePath()
        searchText := this.CollectActiveSubtitleSearchText(subtitlePath)

        replaceSuggestions := []
        seen := Map()
        for entry in catalogEntries {
            if IsObject(entry) && entry.HasOwnProp("abbr")
                this.PushSuggestion(replaceSuggestions, seen, entry.abbr)
        }
        for entry in catalogEntries {
            if IsObject(entry) && entry.HasOwnProp("replacement")
                this.PushSuggestion(replaceSuggestions, seen, entry.replacement)
        }
        for entry in NamesManager.Entries() {
            if entry.isCustom
                this.PushSuggestion(replaceSuggestions, seen, entry.name)
        }
        for entry in NamesManager.CollectionEntries()
            this.PushSuggestion(replaceSuggestions, seen, entry.name)

        draftFind := IsObject(state) && state.HasOwnProp("find") ? state.find : this.draft.find
        draftReplacement := IsObject(state) && state.HasOwnProp("replacement") ? state.replacement : this.draft.replacement
        draftSave := IsObject(state) && state.HasOwnProp("saveAsAutocorrect") ? state.saveAsAutocorrect : this.draft.saveAsAutocorrect
        draftFlags := IsObject(state) && state.HasOwnProp("flags") ? state.flags : this.draft.flags
        focusReplace := IsObject(state) && state.HasOwnProp("focusReplace") ? !!state.focusReplace : false
        ; Default is «Все темы» — do not preselect the active media topic.
        draftTopics := []

        json := '{"hotstrings":['
        for index, card in cards {
            if (index > 1)
                json .= ","
            json .= '{"abbr":"' AppUtil.JsonEscape(card.abbr) '",'
            json .= '"replacement":"' AppUtil.JsonEscape(card.replacement) '"}'
        }
        json .= '],"replaceSuggestions":' this.StringArrayJson(replaceSuggestions)
        json .= ',"topicCategories":' TranscriptionSetupDialog.TopicCategoriesJson()
        json .= ',"draftTopics":' DashboardBridge.TranscriptAutocorrectTopicsJson(draftTopics)
        json .= ',"searchText":"' AppUtil.JsonEscape(searchText) '"'
        json .= ',"focusReplace":' (focusReplace ? "true" : "false")
        json .= ',"draft":{'
        json .= '"find":"' AppUtil.JsonEscape(draftFind) '"'
        json .= ',"replacement":"' AppUtil.JsonEscape(draftReplacement) '"'
        json .= ',"saveAsAutocorrect":' (draftSave ? "true" : "false")
        json .= ',"flags":"' AppUtil.JsonEscape(draftFlags) '"}'
        json .= "}"
        return json
    }

    static CollectActiveSubtitleSearchText(path) {
        static lastContent := "", lastText := ""
        if (path = "" || !FileExist(path))
            return ""

        try content := FileRead(path, "UTF-8")
        catch
            return ""
        if (content == lastContent)
            return lastText

        text := ""
        for rawLine in StrSplit(content, "`n", "`r") {
            line := Trim(rawLine)
            if (line = "" || RegExMatch(line, "^\d+$") || RegExMatch(line, "^\d\d:\d\d:\d\d"))
                continue
            text .= (text = "" ? "" : "`n") line
        }
        lastContent := content
        lastText := text
        return lastText
    }

    static PushSuggestion(values, seen, value) {
        value := Trim(value)
        key := this.SuggestionKey(value)
        if (value = "" || seen.Has(key))
            return
        seen[key] := true
        values.Push(value)
    }

    static SuggestionKey(value) {
        return StrLower(StrReplace(Trim(value), "ё", "е"))
    }

    static StringArrayJson(values) {
        json := "["
        for index, value in values {
            if (index > 1)
                json .= ","
            json .= '"' AppUtil.JsonEscape(value) '"'
        }
        return json "]"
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
                --quick-option-size: calc(var(--control-height) - 12px);
                --quick-option-gap: 4px;
                --quick-options-width: calc((var(--quick-option-size) * 4) + (var(--quick-option-gap) * 3));
                box-sizing: border-box;
                width: 100%;
                height: auto !important;
                min-height: 0;
                max-height: none;
                display: grid;
                grid-template-rows: auto auto !important;
                gap: var(--space-2);
                padding: var(--dialog-padding);
                align-content: start;
                overflow: visible;
            }
            form {
                min-height: 0;
                width: 100%;
                display: grid;
                align-content: start;
                gap: 8px;
                overflow: visible;
            }
            label,
            .field {
                display: grid;
                gap: 4px;
                min-width: 0;
                overflow: visible;
            }
            .field-title {
                color: var(--text);
                font-size: 13px;
                font-weight: 700;
            }
            .find-field {
                display: grid;
                gap: 6px;
                min-width: 0;
                overflow: visible;
            }
            .input-shell {
                position: relative;
                display: block;
                width: 100%;
                min-width: 0;
            }
            .input-shell input {
                position: relative;
                z-index: 1;
                width: 100%;
                box-sizing: border-box;
                background: transparent;
            }
            .input-shell--find {
                --find-badge-inset: 5px;
                --find-badge-gap: var(--quick-option-gap);
                --find-badge-size: var(--quick-option-size);
                --find-topics-min-width: calc((var(--find-badge-size) * 2) + var(--find-badge-gap));
                --find-chip-height: 24px;
                box-sizing: border-box;
                display: flex !important;
                align-items: center;
                gap: 6px;
                width: 100%;
                min-height: var(--control-height) !important;
                height: var(--control-height) !important;
                padding: 5px 6px;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background: var(--surface-input);
                overflow: hidden !important;
            }
            .input-shell--find.topics-open {
                z-index: var(--z-dropdown, 1200);
                overflow: visible !important;
            }
            .input-shell--find:focus-within {
                border-color: var(--accent);
                box-shadow: var(--focus-ring);
            }
            .find-editor {
                flex: 1 1 auto;
                display: flex;
                flex-wrap: nowrap;
                align-items: center;
                gap: 4px;
                min-width: 0;
                overflow: hidden;
            }
            .find-input-wrap {
                position: relative;
                flex: 1 1 88px;
                min-width: 88px;
                height: var(--find-chip-height);
            }
            .input-shell--find .find-input-wrap input,
            .input-shell--find .find-input-wrap .inline-hint {
                position: absolute;
                inset: 0;
                width: 100%;
                height: 100%;
                box-sizing: border-box;
                margin: 0;
                border: 0 !important;
                border-radius: 0;
                padding: 0 2px !important;
                background: transparent !important;
                box-shadow: none !important;
                font: 15px/var(--find-chip-height) var(--font);
                line-height: var(--find-chip-height) !important;
            }
            .input-shell--find .find-input-wrap .inline-hint {
                z-index: 0;
                display: flex;
                align-items: center;
                overflow: hidden;
                white-space: pre;
                color: var(--muted);
                pointer-events: none;
            }
            .input-shell--find .find-input-wrap input {
                z-index: 1;
                color: var(--text);
                outline: none;
            }
            .input-shell--find .search-options {
                position: static;
                top: auto;
                right: auto;
                bottom: auto;
                display: grid;
                grid-template-columns: repeat(2, var(--find-badge-size)) var(--find-topics-min-width);
                flex: 0 0 var(--quick-options-width);
                width: var(--quick-options-width);
                min-width: var(--quick-options-width);
                max-width: var(--quick-options-width);
                align-self: center;
            }
            .input-shell--find .find-topics {
                grid-column: auto;
                flex: none;
                width: 100%;
                min-width: 0;
                max-width: 100%;
            }
            .input-shell--find .find-topics-summary {
                width: 100%;
                min-width: 0;
                max-width: 100%;
                height: var(--find-badge-size);
                min-height: var(--find-badge-size);
                padding-inline: 8px;
                font-size: 10px;
                overflow: hidden;
                text-overflow: ellipsis;
            }
            .input-shell--replace {
                --replace-badge-inset: 6px;
                --replace-badge-gap: var(--quick-option-gap);
                --replace-badge-size: var(--quick-option-size);
                overflow: visible;
            }
            .input-shell--replace input,
            .input-shell--replace .inline-hint {
                padding-right: calc((var(--replace-badge-inset) * 2) + var(--quick-options-width));
            }
            .inline-hint {
                z-index: 0;
            }
            .search-options {
                position: absolute;
                top: var(--find-badge-inset, var(--replace-badge-inset, 6px));
                right: var(--find-badge-inset, var(--replace-badge-inset, 6px));
                bottom: var(--find-badge-inset, var(--replace-badge-inset, 6px));
                z-index: 2;
                display: inline-flex;
                align-items: center;
                gap: var(--find-badge-gap, var(--replace-badge-gap, 4px));
            }
            .replace-field-tools {
                position: absolute;
                top: var(--replace-badge-inset);
                right: var(--replace-badge-inset);
                bottom: var(--replace-badge-inset);
                z-index: 3;
                display: inline-flex;
                align-items: center;
                gap: var(--replace-badge-gap);
                width: var(--quick-options-width);
                min-width: var(--quick-options-width);
                max-width: calc(100% - 12px);
                pointer-events: none;
            }
            .replace-field-tools > * {
                pointer-events: auto;
            }
            .input-shell--replace .replace-field-tools .search-options {
                position: static;
                top: auto;
                right: auto;
                bottom: auto;
                z-index: auto;
                display: grid;
                grid-template-columns: repeat(4, var(--replace-badge-size));
                width: 100%;
                gap: var(--replace-badge-gap);
            }
            .input-shell--replace .search-options .search-option {
                flex: 0 0 var(--replace-badge-size);
                width: var(--replace-badge-size);
                min-width: var(--replace-badge-size);
                max-width: var(--replace-badge-size);
                height: var(--replace-badge-size);
                min-height: var(--replace-badge-size);
                max-height: var(--replace-badge-size);
            }
            main button.search-option {
                box-sizing: border-box;
                flex: 0 0 var(--find-badge-size);
                width: var(--find-badge-size) !important;
                min-width: var(--find-badge-size) !important;
                max-width: var(--find-badge-size) !important;
                height: var(--find-badge-size) !important;
                min-height: var(--find-badge-size) !important;
                max-height: var(--find-badge-size) !important;
                aspect-ratio: 1 / 1;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                border: 1px solid var(--line-control);
                border-radius: var(--radius-control, 6px);
                margin: 0;
                padding: 0 0 1px !important;
                background: rgba(154, 164, 178, .14);
                color: var(--muted);
                font-family: ui-monospace, Consolas, monospace;
                font-size: 11px;
                font-weight: 700;
                font-style: normal;
                letter-spacing: 0;
                line-height: 1 !important;
                text-align: center;
                vertical-align: middle;
                cursor: pointer;
                transition: border-color .12s ease, background .12s ease, color .12s ease;
            }
            main button.search-option:hover {
                border-color: var(--line-hover, var(--line-control));
                color: var(--text);
                background: var(--surface-hover);
            }
            main button.search-option:focus-visible {
                border-color: var(--accent);
                outline: none;
                box-shadow: var(--focus-ring);
            }
            main button.search-option.is-active {
                border-color: var(--accent-border-soft);
                background: rgba(114, 224, 106, .16);
                color: var(--text);
            }
            footer {
                margin: 0;
                display: flex;
                align-items: stretch;
                justify-content: stretch;
                flex-wrap: nowrap;
                gap: 0;
                border-top: 0;
                padding-top: 0;
                padding-bottom: 0;
                position: sticky;
                bottom: 0;
                z-index: 4;
                background: var(--bg);
            }
            .footer-actions,
            .footer-actions--fill {
                display: flex;
                flex: 1 1 auto;
                width: 100%;
                min-width: 0;
            }
            .footer-actions > .primary,
            .footer-actions--fill > .primary {
                flex: 1 1 auto;
                width: 100%;
                min-width: 0;
            }
            .find-topics {
                position: relative;
                display: inline-flex;
                align-items: center;
                flex: 0 1 var(--replace-topics-width, 128px);
                max-width: var(--replace-topics-width, 128px);
                min-width: 0;
                z-index: 4;
            }
            .find-topics[hidden] {
                display: none !important;
            }
            .find-topics[open] {
                z-index: calc(var(--z-dropdown, 1200) + 1);
            }
            .find-topics-summary {
                box-sizing: border-box;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                width: 100%;
                max-width: 100%;
                height: var(--replace-badge-size, 26px);
                min-height: var(--replace-badge-size, 26px);
                padding: 0 8px;
                border: 1px solid var(--line-control);
                border-radius: var(--radius-control);
                background: rgba(154, 164, 178, .14);
                color: var(--muted);
                font: 600 11px/1 var(--font);
                line-height: 1;
                white-space: nowrap;
                overflow: hidden;
                text-overflow: ellipsis;
                cursor: pointer;
                list-style: none;
            }
            .find-topics-summary::-webkit-details-marker {
                display: none;
            }
            .find-topics.is-restricted > .find-topics-summary {
                color: var(--accent-text, var(--accent));
                background: rgba(114, 224, 106, .16);
                border-color: var(--accent-border-soft);
            }
            .find-topics[open] > .find-topics-summary {
                border-color: var(--accent-border-soft);
                box-shadow: var(--focus-ring);
            }
            .find-topics-menu {
                position: fixed;
                z-index: calc(var(--z-dropdown, 1200) + 2);
                box-sizing: border-box;
                min-width: 220px;
                max-width: min(280px, calc(100vw - 24px));
                max-height: calc(100vh - 24px);
                overflow-x: hidden;
                overflow-y: auto;
                overscroll-behavior: contain;
                display: grid;
                align-content: start;
                gap: 2px;
                padding: 8px;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background-color: rgb(21, 25, 34);
                background-image: none;
                opacity: 1;
                -webkit-backdrop-filter: none;
                backdrop-filter: none;
                box-shadow: var(--modal-shadow, 0 24px 70px rgba(0, 0, 0, .55));
                pointer-events: auto;
                isolation: isolate;
                scrollbar-width: thin;
                scrollbar-color: rgba(154, 164, 178, .55) rgba(15, 18, 23, .45);
            }
            .find-topics-menu::-webkit-scrollbar {
                width: 10px;
            }
            .find-topics-menu::-webkit-scrollbar-track {
                border-radius: 999px;
                background: rgba(15, 18, 23, .45);
            }
            .find-topics-menu::-webkit-scrollbar-thumb {
                border: 2px solid rgba(15, 18, 23, .45);
                border-radius: 999px;
                background: rgba(154, 164, 178, .55);
            }
            .find-topics-clear {
                justify-self: stretch;
                margin-bottom: 4px;
                padding: 7px 8px;
                border: 0;
                border-radius: var(--radius-control);
                background: rgba(154, 164, 178, .16);
                color: var(--text);
                font: 600 12px/1.2 var(--font);
                text-align: left;
                cursor: pointer;
            }
            .find-topics-clear:hover {
                background: rgba(154, 164, 178, .24);
            }
            .find-topics-option {
                display: grid;
                grid-template-columns: auto minmax(0, 1fr);
                align-items: center;
                gap: 8px;
                padding: 7px 8px;
                border-radius: var(--radius-control);
                color: var(--text);
                font: 500 12px/1.25 var(--font);
                cursor: pointer;
                user-select: none;
            }
            .find-topics-option:hover {
                background: rgba(154, 164, 178, .14);
            }
            .find-topics-option input {
                width: 15px;
                height: 15px;
                margin: 0;
                accent-color: var(--accent);
                pointer-events: auto;
            }
            .word-forms {
                display: grid;
                gap: 8px;
                border: 1px solid var(--line-control);
                border-radius: var(--radius-control);
                padding: 8px 10px;
                background: var(--surface-input);
            }
            .word-forms.is-hidden {
                display: none;
            }
            .word-forms-table {
                display: block;
                width: 100%;
                max-height: none;
                overflow-x: auto;
                overflow-y: visible;
                scrollbar-width: thin;
            }
            .word-form-grid {
                display: grid;
                align-items: center;
                gap: 4px;
                min-width: max-content;
                margin-bottom: 4px;
                color: var(--text);
                font-size: 12px;
            }
            .word-form-grid:last-child {
                margin-bottom: 0;
            }
            .word-form-grid--head {
                color: var(--muted);
                font-size: 11px;
                font-weight: 700;
            }
            .word-form-head,
            .word-form-target,
            main .word-form-cell {
                box-sizing: border-box;
                min-width: 118px;
                min-height: 30px;
                margin: 0;
                padding: 6px 8px;
                border: 1px solid var(--line-control);
                border-radius: 6px;
                overflow: hidden;
                text-overflow: ellipsis;
                white-space: nowrap;
            }
            .word-form-head {
                background: rgba(154, 164, 178, .08);
            }
            main .word-form-cell {
                display: flex;
                align-items: center;
                justify-content: flex-start;
                background: rgba(114, 224, 106, .11);
                color: var(--text);
                font: 600 12px/1.2 var(--font);
                text-align: left;
            }
            main button.word-form-cell {
                cursor: pointer;
            }
            .word-form-cell-text {
                min-width: 0;
                overflow: hidden;
                text-overflow: ellipsis;
                white-space: nowrap;
            }
            main .word-form-cell .find-chip-count {
                margin-left: 8px;
            }
            main .word-form-cell::before {
                content: '✓';
                flex: 0 0 auto;
                margin-right: 6px;
                color: var(--accent);
                font-weight: 800;
            }
            main button.word-form-cell[aria-pressed='false'] {
                border-color: rgba(154, 164, 178, .14);
                background: rgba(154, 164, 178, .05);
                color: var(--muted);
                opacity: .68;
            }
            main button.word-form-cell[aria-pressed='false']::before {
                content: '−';
                color: var(--muted);
            }
            main button.word-form-cell:hover,
            main button.word-form-cell:focus-visible {
                border-color: var(--accent-border-soft);
                outline: none;
                box-shadow: var(--focus-ring);
            }
            .word-form-empty {
                min-width: 118px;
                min-height: 30px;
                border: 1px dashed rgba(154, 164, 178, .12);
                border-radius: 6px;
            }
            .word-form-target {
                background: rgba(154, 164, 178, .11);
                color: var(--text);
                font-weight: 650;
            }
            .similar-suggestions {
                display: flex;
                flex-wrap: wrap;
                align-items: center;
                gap: 5px;
                min-height: 0;
            }
            .similar-suggestions.is-hidden {
                display: none;
            }
            .similar-suggestions::before {
                content: 'Похожие в документе:';
                color: var(--muted);
                font-size: 11px;
                font-weight: 650;
            }
            .similar-chip {
                display: inline-flex;
                align-items: center;
                gap: 2px;
                min-width: 0;
                padding: 2px;
                border: 1px solid rgba(154, 164, 178, .18);
                border-radius: 6px;
                background: rgba(154, 164, 178, .06);
            }
            main button.similar-chip-main,
            main button.similar-chip-edit {
                box-sizing: border-box;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                min-height: 24px;
                margin: 0;
                border: 0;
                border-radius: 4px;
                background: transparent;
                color: var(--muted);
                font: 600 12px/1 var(--font);
                cursor: pointer;
            }
            main button.similar-chip-main {
                gap: 5px;
                max-width: 190px;
                padding: 0 6px;
            }
            main button.similar-chip-main:hover,
            main button.similar-chip-main:focus-visible,
            main button.similar-chip-edit:hover,
            main button.similar-chip-edit:focus-visible {
                background: rgba(154, 164, 178, .14);
                color: var(--text);
                outline: none;
            }
            .similar-chip-word {
                overflow: hidden;
                text-overflow: ellipsis;
                white-space: nowrap;
            }
            .similar-chip-count {
                flex: 0 0 auto;
                min-width: 15px;
                padding: 2px 4px;
                border-radius: 4px;
                background: rgba(154, 164, 178, .14);
                color: #aeb6c3;
                font-size: 10px;
                text-align: center;
            }
            main button.similar-chip-edit {
                width: 24px;
                min-width: 24px;
                padding: 0;
                font-size: 0;
            }
            main button.similar-chip-edit::before {
                content: '✎';
                font-size: 13px;
            }
            .similar-chip-input {
                box-sizing: border-box;
                width: 150px;
                height: 24px;
                min-height: 24px;
                margin: 0;
                padding: 2px 6px;
                border: 1px solid var(--accent-border-soft);
                border-radius: 4px;
                background: var(--surface-input);
                color: var(--text);
                font: 600 12px/1 var(--font);
                outline: none;
            }
            .find-chips {
                display: contents;
                min-width: 0;
            }
            .find-chips.is-hidden {
                display: none;
            }
            .find-chip {
                box-sizing: border-box;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                flex: 0 0 auto;
                gap: 4px;
                max-width: 220px;
                height: var(--find-chip-height, 24px);
                padding: 0 3px 0 7px;
                border: 1px solid rgba(154, 164, 178, .22);
                border-radius: 5px;
                background: rgba(154, 164, 178, .12);
                color: var(--text);
                font: 600 12px/1 var(--font);
            }
            .find-chip.is-empty {
                border-color: rgba(154, 164, 178, .14);
                background: rgba(154, 164, 178, .05);
                color: #8a93a3;
            }
            main button.find-chip-text {
                display: inline-flex;
                align-items: center;
                justify-content: center;
                overflow: hidden;
                text-overflow: ellipsis;
                white-space: nowrap;
                min-width: 0;
                max-width: 140px;
                height: 100%;
                margin: 0;
                padding: 0 0 1px;
                font: inherit;
                line-height: 1;
                color: inherit;
                -webkit-text-fill-color: currentColor;
                border: 0;
                background: transparent;
                cursor: text;
            }
            main button.find-chip-text:hover,
            main button.find-chip-text:focus-visible {
                color: var(--text);
                outline: none;
                text-decoration: underline;
                text-decoration-style: dotted;
                text-underline-offset: 2px;
            }
            main .find-chip.is-empty button.find-chip-text {
                color: #8a93a3 !important;
                -webkit-text-fill-color: #8a93a3 !important;
            }
            .find-chip-count {
                flex: 0 0 auto;
                box-sizing: border-box;
                display: inline-flex;
                align-items: center;
                justify-content: center;
                min-width: 15px;
                height: 15px;
                margin: 0;
                padding: 0 3px 1px;
                border-radius: 4px;
                background: rgba(114, 224, 106, .18);
                color: var(--accent);
                font-size: 10px;
                font-weight: 700;
                font-variant-numeric: tabular-nums;
                line-height: 1;
                text-align: center;
            }
            main .find-chip.is-empty .find-chip-count {
                background: rgba(154, 164, 178, .14);
                color: #8a93a3 !important;
                -webkit-text-fill-color: #8a93a3 !important;
            }
            main button.find-chip-remove {
                box-sizing: border-box;
                position: relative;
                flex: 0 0 15px !important;
                width: 15px !important;
                min-width: 15px !important;
                max-width: 15px !important;
                height: 15px !important;
                min-height: 15px !important;
                max-height: 15px !important;
                margin: 0 !important;
                padding: 0 !important;
                border: 0 !important;
                border-radius: 3px;
                background: transparent !important;
                color: transparent;
                font: 0/0 var(--font) !important;
                letter-spacing: 0;
                line-height: 0 !important;
                cursor: pointer;
                transition: background .12s ease;
            }
            main button.find-chip-remove::before,
            main button.find-chip-remove::after {
                content: '';
                position: absolute;
                top: 50%;
                left: 50%;
                width: 8px;
                height: 1.5px;
                border-radius: 1px;
                background: var(--muted);
                transform: translate(-50%, -50%) rotate(45deg);
            }
            main button.find-chip-remove::after {
                transform: translate(-50%, -50%) rotate(-45deg);
            }
            main button.find-chip-remove:hover,
            main button.find-chip-remove:focus-visible {
                background: rgba(154, 164, 178, .16) !important;
                outline: none;
            }
            main button.find-chip-remove:hover::before,
            main button.find-chip-remove:hover::after,
            main button.find-chip-remove:focus-visible::before,
            main button.find-chip-remove:focus-visible::after {
                background: var(--text);
            }
            main .find-chip.is-empty button.find-chip-remove::before,
            main .find-chip.is-empty button.find-chip-remove::after {
                background: #8a93a3;
            }
        </style>
        <main>
            <form id='form'>
                <div class='find-field'>
                    <span class='input-shell input-shell--find' id='findShell'>
                        <span class='find-editor' id='findEditor'>
                            <span class='find-chips' id='findChips' aria-label='Варианты поиска'></span>
                            <span class='find-input-wrap'>
                                <span class='inline-hint' id='findHint' aria-hidden='true'></span>
                                <input id='findInput' type='text' maxlength='400' autocomplete='off' spellcheck='false' placeholder='Найти' aria-label='Найти'>
                            </span>
                        </span>
                        <span class='search-options' role='group' aria-label='Параметры поиска'>
                            <button class='search-option' type='button' tabindex='-1' data-option='exactForm' aria-pressed='false' aria-label='Искать только введённую форму' title='Только введённая форма: не добавлять падежи и другие словоформы'>1</button>
                            <button class='search-option' type='button' tabindex='-1' data-option='matchCase' aria-pressed='false' aria-label='Учитывать регистр при поиске' title='Учитывать регистр: «слово» и «Слово» считать разными вариантами'>Aa</button>
                            <details class='find-topics' id='findTopics'>
                                <summary class='find-topics-summary' id='findTopicsSummary' title='Сохранять правило для всех тем'>Все темы</summary>
                                <div class='find-topics-menu' id='findTopicsMenu' data-ui-paint-toggle></div>
                            </details>
                        </span>
                    </span>
                    <div class='similar-suggestions is-hidden' id='similarSuggestions' aria-label='Похожие слова в документе' aria-live='polite'></div>
                </div>
                <div class='field'>
                    <span class='input-shell input-shell--replace'>
                        <span class='inline-hint' id='replaceHint' aria-hidden='true'></span>
                        <input id='replaceInput' type='text' maxlength='300' autocomplete='off' spellcheck='false' placeholder='Заменить' aria-label='Заменить'>
                        <span class='replace-field-tools'>
                            <span class='search-options' role='group' aria-label='Параметры замены'>
                                <button class='search-option' type='button' tabindex='-1' data-option='singleForm' aria-pressed='false' aria-label='Одинаковая замена для всех форм' title='Одна форма замены: каждую выбранную словоформу заменять ровно текстом из поля «Заменить на»'>1</button>
                                <button class='search-option is-active' type='button' tabindex='-1' data-option='preserveCase' aria-pressed='true' aria-label='Подстраивать регистр замены' title='Подстраивать регистр: «слово» → «замена», «Слово» → «Замена»'>A=a</button>
                                <button class='search-option' type='button' tabindex='-1' data-option='properCase' aria-pressed='false' aria-label='Всегда начинать с заглавной' title='Всегда начинать замену с заглавной буквы'>A.</button>
                                <button class='search-option' type='button' tabindex='-1' data-option='typedCase' aria-pressed='false' aria-label='Сохранять введённый регистр' title='Вставлять замену точно в том регистре, как она введена в поле'>aA</button>
                            </span>
                        </span>
                    </span>
                </div>
                <section class='word-forms is-hidden' id='wordFormsSection' aria-label='Словоформы'>
                    <div class='word-forms-table' id='wordFormsTable' role='group' data-ui-drag-scroll='x' data-ui-paint-toggle aria-label='Таблица словоформ; щёлкните пункт или проведите мышью вертикально для быстрого выбора, горизонтально — для прокрутки'></div>
                </section>
            </form>
            <footer>
                <span class='footer-actions footer-actions--fill'>
                    <button class='primary' id='applyButton' form='form' type='submit' disabled>Произвести замену</button>
                </span>
            </footer>
        </main>
        )"
        return StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
    }

    static Script(dataJson) {
        script := UiWebView.DragScrollScript() . UiWebView.PaintToggleScript()
            . UiWebView.InlineCompletionScript() . HotstringBrandSuggestions.Script() . "
        (
        const dialogData = __DIALOG_DATA__;
        const findSuggestions = Array.isArray(dialogData.findSuggestions) ? dialogData.findSuggestions : null;
        const replaceSuggestions = Array.isArray(dialogData.replaceSuggestions) ? dialogData.replaceSuggestions : [];
        const hotstrings = Array.isArray(dialogData.hotstrings) ? dialogData.hotstrings : [];
        const searchText = String(dialogData.searchText || '');
        const draft = dialogData.draft && typeof dialogData.draft === 'object' ? dialogData.draft : {};
        const focusReplaceOnOpen = dialogData.focusReplace === true;
        const form = document.getElementById('form');
        const findInput = document.getElementById('findInput');
        const findShell = document.getElementById('findShell');
        const findChips = document.getElementById('findChips');
        const replaceInput = document.getElementById('replaceInput');
        const findTopics = document.getElementById('findTopics');
        const findTopicsSummary = document.getElementById('findTopicsSummary');
        const findTopicsMenu = document.getElementById('findTopicsMenu');
        const applyButton = document.getElementById('applyButton');
        const wordFormsSection = document.getElementById('wordFormsSection');
        const wordFormsTable = document.getElementById('wordFormsTable');
        const similarSuggestions = document.getElementById('similarSuggestions');
        installUiDragScroll(document);
        installUiPaintToggle(document);
        const optionButtons = Array.from(document.querySelectorAll('.search-option'));
        const topicCategories = Array.isArray(dialogData.topicCategories) ? dialogData.topicCategories : [];
        const draftTopics = Array.isArray(dialogData.draftTopics) ? dialogData.draftTopics : [];
        const options = {
            matchCase: false,
            wholeWord: true,
            preserveCase: true,
            properCase: false,
            typedCase: false,
            singleForm: false,
            exactForm: false
        };
        let proposedWordForms = [];
        let rawWordFormPairs = [];
        let wordFormsRequestId = 0;
        let wordFormsTimer = 0;
        let wordFormsQuery = '';
        let similarCandidates = [];
        let similarWordsRequestId = 0;
        let similarWordsTimer = 0;
        let similarWordsQuery = '';
        let similarSuggestionsEnabled = focusReplaceOnOpen;
        const matchCountCache = new Map();
        const inputStates = new Map([
            [findInput, { hint: document.getElementById('findHint'), source: findSuggestions }],
            [replaceInput, { hint: document.getElementById('replaceHint'), source: replaceSuggestions }]
        ]);
        let resolved = false;
        let draftTimer = 0;
        let layoutFrame = 0;
        let allowLayoutReports = false;
        let replacementWasQuoted = false;
        let properCaseAutoFromQuotes = false;

        function applyFlags(flags) {
            const parts = String(flags || 'i,w,p').toLowerCase().split(',').map(function (part) {
                return part.trim();
            }).filter(Boolean);
            options.matchCase = parts.indexOf('c') !== -1;
            options.wholeWord = parts.indexOf('w') !== -1;
            options.preserveCase = parts.indexOf('p') !== -1;
            options.properCase = parts.indexOf('n') !== -1;
            options.typedCase = parts.indexOf('t') !== -1;
            options.singleForm = parts.indexOf('s') !== -1;
            options.exactForm = parts.indexOf('e') !== -1;
            if (options.properCase) {
                options.preserveCase = false;
                options.typedCase = false;
            }
            if (options.typedCase) {
                options.preserveCase = false;
                options.properCase = false;
            }
            if (options.exactForm) {
                options.singleForm = false;
            }
        }

        applyFlags(draft.flags || 'i,w,p');
        // Quick rules always use whole-word matching. The advanced dashboard editor
        // remains the place where substring matching can be enabled deliberately.
        options.wholeWord = true;
        let committedFindTerms = [];
        replaceInput.value = String(draft.replacement || '');

        function key(value) {
            return String(value || '').trim().toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
        }

        function flagsFromOptions() {
            const parts = [options.matchCase ? 'c' : 'i'];
            if (options.wholeWord) {
                parts.push('w');
            }
            if (options.preserveCase) {
                parts.push('p');
            }
            if (options.properCase) {
                parts.push('n');
            }
            if (options.typedCase) {
                parts.push('t');
            }
            if (options.singleForm) {
                parts.push('s');
            }
            if (options.exactForm) {
                parts.push('e');
            }
            return parts.join(',');
        }

        function stripWrappingQuotes(value) {
            let text = String(value || '').trim();
            const quoted = text.match(/^["“”]([^"“”]+)["“”]$/) || text.match(/^«([^»]+)»$/);
            if (quoted) {
                return String(quoted[1] || '').trim();
            }
            return text;
        }

        function bareLemma(value) {
            let text = stripWrappingQuotes(value);
            text = text.toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
            return text.replace(/[^а-яa-z\-]+/g, '');
        }

        function stemKey(value) {
            const word = bareLemma(value);
            if (!word) {
                return '';
            }
            const endings = ['ами', 'ями', 'ах', 'ях', 'ам', 'ям', 'ов', 'ев', 'ей', 'ой', 'ою', 'ею', 'ом', 'ем', 'а', 'я', 'у', 'ю', 'е', 'ы', 'и'];
            for (let i = 0; i < endings.length; i += 1) {
                const ending = endings[i];
                if (word.length > ending.length + 2 && word.slice(-ending.length) === ending) {
                    return word.slice(0, word.length - ending.length);
                }
            }
            return word;
        }

        function isSingleCyrillicWord(value) {
            return /^[а-яё]+(?:-[а-яё]+)*$/iu.test(stripWrappingQuotes(value));
        }

        function isFixedForeignReplacement(value) {
            const raw = String(value || '').trim();
            const bare = stripWrappingQuotes(raw);
            if (!bare || /\s/.test(bare) || isSingleCyrillicWord(bare)) {
                return false;
            }
            return /[A-Za-z]/.test(bare);
        }

        function isFixedCasingReplacement(value) {
            const bare = stripWrappingQuotes(value);
            if (!bare) {
                return false;
            }
            // ALL CAPS abbreviations (FODMAP, ЖКТ) and fixed Latin brands.
            if (/\p{L}/u.test(bare) && !/\p{Ll}/u.test(bare)) {
                return true;
            }
            return isFixedForeignReplacement(bare);
        }

        function canProposeWordForms(find, replacement) {
            if (options.exactForm) {
                return false;
            }
            return isSingleCyrillicWord(find)
                && (isSingleCyrillicWord(replacement) || isFixedForeignReplacement(replacement));
        }

        function parseFindTerms(raw) {
            const text = String(raw || '');
            const seen = new Set();
            const terms = [];
            text.split(/[,;]+/).forEach(function (part) {
                const term = String(part || '').trim();
                if (!term) {
                    return;
                }
                const termKey = key(term);
                if (!termKey || seen.has(termKey)) {
                    return;
                }
                seen.add(termKey);
                terms.push(term);
            });
            return terms;
        }

        function currentFindTerms() {
            const terms = committedFindTerms.slice();
            parseFindTerms(findInput.value).forEach(function (part) {
                if (!terms.some(function (term) { return key(term) === key(part); })) {
                    terms.push(part);
                }
            });
            return terms;
        }

        function getFindRaw() {
            return currentFindTerms().join(', ');
        }

        function findTermsPayload(terms) {
            return (Array.isArray(terms) ? terms : currentFindTerms())
                .map(function (term) {
                    return stripWrappingQuotes(term);
                })
                .filter(Boolean)
                .join('||');
        }

        function writeFindTerms(terms) {
            const list = Array.isArray(terms) ? terms.slice() : [];
            committedFindTerms = list;
            findInput.value = '';
        }

        function commitFindBuffer() {
            const parts = parseFindTerms(findInput.value);
            if (!parts.length) {
                findInput.value = '';
                return false;
            }
            parts.forEach(function (part) {
                if (!committedFindTerms.some(function (term) { return key(term) === key(part); })) {
                    committedFindTerms.push(part);
                }
            });
            findInput.value = '';
            return true;
        }

        function editFindTerm(index) {
            if (index < 0 || index >= committedFindTerms.length) {
                return;
            }
            const term = committedFindTerms[index];
            committedFindTerms.splice(index, 1);
            findInput.value = term;
            wordFormsQuery = '';
            similarWordsQuery = '';
            syncState();
            findInput.focus();
            findInput.setSelectionRange(0, findInput.value.length);
        }

        function removeFindTerm(termKey) {
            writeFindTerms(currentFindTerms().filter(function (term) {
                return key(term) !== termKey;
            }));
            wordFormsQuery = '';
            syncState();
            findInput.focus();
        }

        function paintFindChips() {
            if (!findChips) {
                return;
            }
            findChips.innerHTML = '';
            if (!committedFindTerms.length) {
                findChips.classList.add('is-hidden');
                if (findShell) {
                    findShell.classList.toggle('has-chips', false);
                }
                findInput.placeholder = 'Найти';
                return;
            }
            findChips.classList.remove('is-hidden');
            if (findShell) {
                findShell.classList.add('has-chips');
            }
            committedFindTerms.forEach(function (term, termIndex) {
                const match = countMatches(term);
                const isEmpty = !!(match.error || match.count === 0);
                const chip = document.createElement('span');
                chip.className = 'find-chip' + (isEmpty ? ' is-empty' : '');
                if (isEmpty) {
                    chip.title = match.error
                        ? match.error
                        : 'Нет совпадений в открытом файле — вариант будет добавлен в автозамены';
                }
                const text = document.createElement('button');
                text.type = 'button';
                text.className = 'find-chip-text';
                text.textContent = term;
                text.title = 'Изменить вариант';
                text.setAttribute('aria-label', 'Изменить «' + term + '»');
                text.addEventListener('click', function (event) {
                    event.preventDefault();
                    event.stopPropagation();
                    editFindTerm(termIndex);
                });
                const count = document.createElement('span');
                count.className = 'find-chip-count';
                count.textContent = match.error ? '!' : String(match.count);
                count.title = match.error || matchCountTitle(match.count);
                const remove = document.createElement('button');
                remove.type = 'button';
                remove.className = 'find-chip-remove';
                remove.setAttribute('aria-label', 'Убрать «' + term + '»');
                remove.textContent = '';
                remove.addEventListener('click', function (event) {
                    event.preventDefault();
                    event.stopPropagation();
                    removeFindTerm(key(term));
                });
                chip.appendChild(text);
                chip.appendChild(count);
                chip.appendChild(remove);
                findChips.appendChild(chip);
            });
            findInput.placeholder = committedFindTerms.length ? '' : 'Найти';
        }

        function canSuggestSimilarWords() {
            if (!similarSuggestionsEnabled) {
                return false;
            }
            const finds = currentFindTerms();
            return finds.length > 0 && isSingleCyrillicWord(finds[0]) && bareLemma(finds[0]).length >= 4;
        }

        function scheduleSimilarWordsRequest() {
            if (!canSuggestSimilarWords()) {
                clearTimeout(similarWordsTimer);
                similarWordsRequestId += 1;
                similarWordsQuery = '';
                similarCandidates = [];
                paintSimilarSuggestions();
                return;
            }
            const finds = currentFindTerms();
            const query = findTermsPayload(finds);
            if (query === similarWordsQuery) {
                paintSimilarSuggestions();
                return;
            }
            similarWordsQuery = query;
            clearTimeout(similarWordsTimer);
            similarCandidates = [];
            paintSimilarSuggestions();
            const requestId = ++similarWordsRequestId;
            similarWordsTimer = setTimeout(function () {
                chrome.webview.postMessage('similar|' + requestId + '|' + encodeURIComponent(query));
            }, 160);
        }

        function applyHostSimilarWords(requestId, candidates) {
            if (Number(requestId) !== similarWordsRequestId) {
                return;
            }
            similarCandidates = (Array.isArray(candidates) ? candidates : []).map(function (candidate) {
                return {
                    word: String(candidate && candidate.word || '').trim(),
                    count: Number(candidate && candidate.count || 0),
                    score: Number(candidate && candidate.score || 0)
                };
            }).filter(function (candidate) {
                return !!candidate.word && candidate.count > 0;
            }).slice(0, 5);
            paintSimilarSuggestions();
            scheduleLayoutReport();
        }

        function activateSimilarCandidate(word) {
            const value = String(word || '').trim();
            if (!value || currentFindTerms().some(function (term) { return key(term) === key(value); })) {
                return;
            }
            commitFindBuffer();
            committedFindTerms.push(value);
            findInput.value = '';
            wordFormsQuery = '';
            syncState();
            replaceInput.focus();
            replaceInput.setSelectionRange(replaceInput.value.length, replaceInput.value.length);
        }

        function editSimilarCandidate(candidate, chip) {
            if (!chip) {
                return;
            }
            chip.innerHTML = '';
            const input = document.createElement('input');
            input.type = 'text';
            input.className = 'similar-chip-input';
            input.value = candidate.word;
            input.setAttribute('aria-label', 'Изменить похожий вариант');
            let finished = false;
            function finish(accept) {
                if (finished) {
                    return;
                }
                finished = true;
                const value = input.value.trim();
                if (accept && value) {
                    activateSimilarCandidate(value);
                } else {
                    paintSimilarSuggestions();
                }
            }
            input.addEventListener('keydown', function (event) {
                if (event.key === 'Enter') {
                    event.preventDefault();
                    finish(true);
                } else if (event.key === 'Escape') {
                    event.preventDefault();
                    finish(false);
                }
            });
            input.addEventListener('blur', function () {
                finish(false);
            });
            chip.appendChild(input);
            input.focus();
            input.setSelectionRange(0, input.value.length);
        }

        function paintSimilarSuggestions() {
            if (!similarSuggestions) {
                return;
            }
            similarSuggestions.innerHTML = '';
            const selected = new Set(currentFindTerms().map(key));
            const replacementKey = key(stripWrappingQuotes(replaceInput.value));
            const visible = similarCandidates.filter(function (candidate) {
                const candidateKey = key(candidate.word);
                return candidateKey && !selected.has(candidateKey) && candidateKey !== replacementKey;
            }).slice(0, 5);
            similarSuggestions.classList.toggle('is-hidden', !visible.length);
            visible.forEach(function (candidate) {
                const chip = document.createElement('span');
                chip.className = 'similar-chip';

                const main = document.createElement('button');
                main.type = 'button';
                main.className = 'similar-chip-main';
                main.title = 'Добавить этот вариант в замену';
                main.setAttribute('aria-label', 'Добавить «' + candidate.word + '», ' + candidate.count + ' вхождений');
                const word = document.createElement('span');
                word.className = 'similar-chip-word';
                word.textContent = candidate.word;
                const count = document.createElement('span');
                count.className = 'similar-chip-count';
                count.textContent = String(candidate.count);
                main.appendChild(word);
                main.appendChild(count);
                main.addEventListener('click', function () {
                    activateSimilarCandidate(candidate.word);
                });

                const edit = document.createElement('button');
                edit.type = 'button';
                edit.className = 'similar-chip-edit';
                edit.title = 'Подредактировать перед добавлением';
                edit.setAttribute('aria-label', 'Изменить «' + candidate.word + '»');
                edit.addEventListener('click', function () {
                    editSimilarCandidate(candidate, chip);
                });
                chip.appendChild(main);
                chip.appendChild(edit);
                similarSuggestions.appendChild(chip);
            });
        }

        ;(function initFindTermsFromDraft() {
            const draftFind = String(draft.find || '');
            committedFindTerms = parseFindTerms(draftFind);
            findInput.value = '';
        })();

        function capitalizeStart(value) {
            const text = String(value || '').trim();
            if (!text) {
                return '';
            }
            const first = text.charAt(0);
            if (/[а-яё]/i.test(first) && first === first.toLocaleLowerCase('ru-RU')) {
                return first.toLocaleUpperCase('ru-RU') + text.slice(1);
            }
            return text;
        }

        function preserveTypedCase(template, form) {
            const raw = stripWrappingQuotes(template);
            const text = String(form || '');
            if (!text) {
                return '';
            }
            if (!raw) {
                return text.toLocaleLowerCase('ru-RU');
            }
            if (/\p{L}/u.test(raw) && raw === raw.toLocaleUpperCase('ru-RU')) {
                return text.toLocaleUpperCase('ru-RU');
            }
            const rawLetters = Array.from(raw).filter(function (ch) {
                return /\p{L}/u.test(ch);
            });
            const chars = Array.from(text);
            let letterIndex = 0;
            for (let i = 0; i < chars.length; i += 1) {
                if (!/\p{L}/u.test(chars[i])) {
                    continue;
                }
                if (letterIndex < rawLetters.length) {
                    const tmpl = rawLetters[letterIndex];
                    const upper = tmpl.toLocaleUpperCase('ru-RU');
                    const lower = tmpl.toLocaleLowerCase('ru-RU');
                    chars[i] = tmpl === upper && tmpl !== lower
                        ? chars[i].toLocaleUpperCase('ru-RU')
                        : chars[i].toLocaleLowerCase('ru-RU');
                    letterIndex += 1;
                } else {
                    chars[i] = chars[i].toLocaleLowerCase('ru-RU');
                }
            }
            return chars.join('');
        }

        function quotedSurface(raw) {
            return /^["“”].*["“”]$/.test(raw) || /^«.*»$/.test(raw);
        }

        function syncQuotedProperCase() {
            const quotedNow = quotedSurface(String(replaceInput.value || '').trim());
            let changed = false;
            if (quotedNow && !replacementWasQuoted && !options.properCase) {
                options.properCase = true;
                options.preserveCase = false;
                options.typedCase = false;
                properCaseAutoFromQuotes = true;
                changed = true;
            } else if (!quotedNow && replacementWasQuoted && properCaseAutoFromQuotes) {
                options.properCase = false;
                options.preserveCase = true;
                options.typedCase = false;
                properCaseAutoFromQuotes = false;
                changed = true;
            }
            replacementWasQuoted = quotedNow;
            if (changed) {
                syncOptionButtons();
            }
            return changed;
        }

        function fixedReplacementSurface(template) {
            const raw = String(template || '').trim();
            if (!raw) {
                return '';
            }
            if (options.typedCase) {
                const bare = stripWrappingQuotes(raw);
                return quotedSurface(raw) ? ('«' + bare + '»') : bare;
            }
            if (quotedSurface(raw)) {
                return '«' + capitalizeStart(stripWrappingQuotes(raw).toLocaleLowerCase('ru-RU')) + '»';
            }
            if (isFixedCasingReplacement(raw)) {
                return stripWrappingQuotes(raw);
            }
            if (options.properCase) {
                return capitalizeStart(stripWrappingQuotes(raw).toLocaleLowerCase('ru-RU'));
            }
            // Keep the typed replacement exactly — do not decline it.
            return stripWrappingQuotes(raw);
        }

        function formatFindForm(morphFind, sourceTerm) {
            const bare = String(morphFind || '').trim();
            if (!bare) {
                return '';
            }
            if (!options.matchCase) {
                return bare.toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
            }
            const terms = currentFindTerms();
            if (!terms.length) {
                return bare;
            }
            const morphKey = key(bare);
            let template = String(sourceTerm || terms[0] || '');
            for (let index = 0; index < terms.length; index += 1) {
                if (key(terms[index]) === morphKey) {
                    template = terms[index];
                    break;
                }
            }
            return preserveTypedCase(template, bare);
        }

        function wrapLike(template, bareForm, find) {
            if (options.singleForm) {
                return fixedReplacementSurface(template);
            }
            const form = String(bareForm || '').trim();
            if (!form) {
                return '';
            }
            const raw = String(template || '').trim();
            if (options.typedCase) {
                const mapped = preserveTypedCase(raw, form);
                return quotedSurface(raw) ? ('«' + mapped + '»') : mapped;
            }
            if (quotedSurface(raw)) {
                return '«' + capitalizeStart(form.toLocaleLowerCase('ru-RU')) + '»';
            }
            if (isFixedCasingReplacement(raw)) {
                return stripWrappingQuotes(raw);
            }
            if (options.properCase) {
                return capitalizeStart(form.toLocaleLowerCase('ru-RU'));
            }
            if (options.preserveCase) {
                return preserveTypedCase(find, form);
            }
            if (options.matchCase && !options.preserveCase) {
                // Match-case find with a plain replacement: keep typed replacement casing.
                return preserveTypedCase(raw, form);
            }
            return form.toLocaleLowerCase('ru-RU');
        }

        function surfaceProposedWordForms() {
            const previous = new Map(proposedWordForms.map(function (pair) {
                return [key(pair.sourceTerm) + '|' + key(pair.find), pair.checked];
            }));
            const template = replaceInput.value.trim();
            proposedWordForms = (Array.isArray(rawWordFormPairs) ? rawWordFormPairs : []).map(function (pair) {
                const sourceTerm = String(pair && pair.sourceTerm || currentFindTerms()[0] || '').trim();
                const findForm = formatFindForm(pair && pair.find, sourceTerm);
                const replaceForm = wrapLike(template, String(pair && pair.replacement || '').trim(), findForm);
                const previousChecked = previous.get(key(sourceTerm) + '|' + key(findForm));
                return {
                    sourceTerm: sourceTerm,
                    find: findForm,
                    replacement: replaceForm,
                    label: findForm + ' -> ' + replaceForm,
                    checked: typeof previousChecked === 'boolean' ? previousChecked : true
                };
            }).filter(function (pair) {
                return !!pair.find;
            });
        }

        function scheduleWordFormsRequest() {
            const finds = currentFindTerms();
            const replacement = replaceInput.value.trim();
            const query = finds.join('||') + '|' + replacement
                + '|' + (options.singleForm ? '1' : '0')
                + '|' + (options.exactForm ? '1' : '0');
            if (query === wordFormsQuery) {
                surfaceProposedWordForms();
                return;
            }
            wordFormsQuery = query;
            clearTimeout(wordFormsTimer);
            wordFormsTimer = setTimeout(function () {
                requestWordForms(finds, replacement);
            }, 180);
        }

        function requestWordForms(finds, replacement) {
            const terms = Array.isArray(finds) ? finds : parseFindTerms(finds);
            const canPropose = terms.length > 0 && terms.every(function (term) {
                return canProposeWordForms(term, replacement);
            });
            if (!canPropose) {
                applyHostWordForms(++wordFormsRequestId, []);
                return;
            }
            const requestId = ++wordFormsRequestId;
            // Send bare words: quotes in the replace field are presentation-only.
            chrome.webview.postMessage('wordforms|' + requestId
                + '|' + encodeURIComponent(findTermsPayload(terms))
                + '|' + encodeURIComponent(stripWrappingQuotes(replacement)));
        }

        function applyHostWordForms(requestId, pairs) {
            if (Number(requestId) !== wordFormsRequestId) {
                return;
            }
            rawWordFormPairs = (Array.isArray(pairs) ? pairs : []).map(function (pair) {
                return {
                    sourceTerm: String(pair && pair.sourceTerm || currentFindTerms()[0] || '').trim(),
                    find: String(pair && pair.find || '').trim(),
                    replacement: String(pair && pair.replacement || '').trim()
                };
            }).filter(function (pair) {
                return !!pair.find;
            });
            surfaceProposedWordForms();
            paintWordForms();
            paintFindChips();
            const match = countSelectedMatches();
            syncApplyButton(match);
            scheduleLayoutReport();
        }

        function checkedWordFormCount() {
            return proposedWordForms.filter(function (pair) {
                return pair.checked;
            }).length;
        }

        function selectedFormsPayload() {
            if (options.exactForm) {
                return '';
            }
            if (proposedWordForms.length) {
                return proposedWordForms.filter(function (pair) {
                    return pair.checked;
                }).map(function (pair) {
                    return pair.find + '=>' + pair.replacement;
                }).join('||');
            }
            const allFinds = currentFindTerms();
            if (allFinds.length <= 1) {
                return '';
            }
            const template = replaceInput.value.trim();
            const bareReplacement = stripWrappingQuotes(template);
            return allFinds.map(function (term) {
                return term + '=>' + wrapLike(template, bareReplacement, term);
            }).join('||');
        }

        function topicKey(value) {
            return String(value || '').trim().toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
        }

        function selectedFindTopics() {
            if (!findTopicsMenu) {
                return [];
            }
            return Array.from(findTopicsMenu.querySelectorAll('input[type="checkbox"]'))
                .filter(function (box) { return box.checked; })
                .map(function (box) { return String(box.value || '').trim(); })
                .filter(Boolean);
        }

        function findTopicsLabel(topics) {
            topics = Array.isArray(topics) ? topics : [];
            if (!topics.length) {
                return 'Все темы';
            }
            if (topics.length === 1) {
                return topics[0];
            }
            if (topics.length === 2) {
                return topics[0] + ', ' + topics[1];
            }
            return topics.length + ' тем';
        }

        function syncFindTopicsSummary() {
            if (!findTopics || !findTopicsSummary) {
                return;
            }
            const topics = selectedFindTopics();
            const label = findTopicsLabel(topics);
            findTopicsSummary.textContent = label;
            findTopicsSummary.title = topics.length
                ? 'Сохранять правило только для выбранных тем: ' + topics.join(', ')
                : 'Сохранять правило для всех тем';
            findTopics.classList.toggle('is-restricted', topics.length > 0);
            scheduleLayoutReport();
            if (findTopics.open) {
                requestAnimationFrame(positionFindTopicsMenu);
            }
        }

        function syncSaveTopicsVisibility() {
            if (!findTopics) {
                return;
            }
            findTopics.hidden = false;
        }

        function clearFindTopicsMenuPosition() {
            if (!findTopicsMenu) {
                return;
            }
            findTopicsMenu.style.left = '';
            findTopicsMenu.style.right = '';
            findTopicsMenu.style.top = '';
            findTopicsMenu.style.bottom = '';
            findTopicsMenu.style.maxHeight = '';
            findTopicsMenu.style.width = '';
        }

        function positionFindTopicsMenu() {
            if (!findTopics || !findTopicsMenu || !findTopicsSummary || !findTopics.open || findTopics.hidden) {
                return;
            }
            const margin = 12;
            const gap = 6;
            const viewportW = window.innerWidth || document.documentElement.clientWidth || 0;
            const viewportH = window.innerHeight || document.documentElement.clientHeight || 0;
            if (viewportW < 40 || viewportH < 40) {
                return;
            }

            clearFindTopicsMenuPosition();
            findTopicsMenu.style.maxHeight = 'none';
            findTopicsMenu.style.left = '-10000px';
            findTopicsMenu.style.top = '0';

            const anchor = findTopicsSummary.getBoundingClientRect();
            const natural = findTopicsMenu.getBoundingClientRect();
            const menuWidth = Math.min(Math.max(natural.width || 220, 220), Math.max(160, viewportW - margin * 2));
            const naturalHeight = Math.max(natural.height || 0, 48);
            const availableHeight = Math.max(96, viewportH - margin * 2);
            const maxHeight = Math.min(naturalHeight, availableHeight);

            let left = Math.round(anchor.right - menuWidth);
            left = Math.max(margin, Math.min(left, viewportW - menuWidth - margin));

            const spaceBelow = viewportH - anchor.bottom - margin - gap;
            const spaceAbove = anchor.top - margin - gap;
            let top;
            if (naturalHeight <= spaceBelow || spaceBelow >= spaceAbove) {
                top = Math.round(anchor.bottom + gap);
                if (top + maxHeight > viewportH - margin) {
                    top = Math.max(margin, viewportH - margin - maxHeight);
                }
            } else {
                top = Math.round(anchor.top - gap - maxHeight);
                if (top < margin) {
                    top = margin;
                }
            }
            if (top < margin) {
                top = margin;
            }
            if (top + maxHeight > viewportH - margin) {
                top = Math.max(margin, viewportH - margin - maxHeight);
            }

            findTopicsMenu.style.left = left + 'px';
            findTopicsMenu.style.top = top + 'px';
            findTopicsMenu.style.width = Math.round(menuWidth) + 'px';
            findTopicsMenu.style.maxHeight = Math.round(maxHeight) + 'px';
        }

        function paintFindTopicsMenu() {
            if (!findTopicsMenu) {
                return;
            }
            const selected = {};
            draftTopics.forEach(function (topic) {
                const key = topicKey(topic);
                if (key) {
                    selected[key] = true;
                }
            });
            findTopicsMenu.innerHTML = '';
            const clearButton = document.createElement('button');
            clearButton.type = 'button';
            clearButton.className = 'find-topics-clear';
            clearButton.setAttribute('data-ui-paint-toggle-ignore', '');
            clearButton.textContent = 'Все темы';
            clearButton.addEventListener('click', function (event) {
                event.preventDefault();
                Array.from(findTopicsMenu.querySelectorAll('input[type="checkbox"]')).forEach(function (box) {
                    box.checked = false;
                });
                syncFindTopicsSummary();
            });
            findTopicsMenu.appendChild(clearButton);
            topicCategories.forEach(function (category) {
                const name = String(category && category.name || '').trim();
                if (!name) {
                    return;
                }
                const label = document.createElement('label');
                label.className = 'find-topics-option';
                label.setAttribute('data-ui-paint-toggle-item', '');
                const input = document.createElement('input');
                input.type = 'checkbox';
                input.value = name;
                input.checked = !!selected[topicKey(name)];
                input.addEventListener('change', syncFindTopicsSummary);
                const text = document.createElement('span');
                text.textContent = name;
                label.appendChild(input);
                label.appendChild(text);
                findTopicsMenu.appendChild(label);
            });
            syncFindTopicsSummary();
            syncSaveTopicsVisibility();
        }

        function selectedTopicsPayload() {
            return selectedFindTopics().join('|');
        }

        function finalWordFormsPreview() {
            if (proposedWordForms.length) {
                return { pairs: proposedWordForms, selectable: true };
            }
            const template = replaceInput.value.trim();
            const bareReplacement = stripWrappingQuotes(template);
            const pairs = currentFindTerms().map(function (term) {
                const findForm = formatFindForm(term, term);
                return {
                    sourceTerm: term,
                    find: findForm,
                    replacement: wrapLike(template, bareReplacement, findForm),
                    checked: true
                };
            });
            return { pairs: pairs, selectable: false };
        }

        function paintWordForms() {
            const preview = finalWordFormsPreview();
            const displayedWordForms = preview.pairs;
            if (!displayedWordForms.length) {
                wordFormsSection.classList.add('is-hidden');
                wordFormsTable.replaceChildren();
                return;
            }

            const previousScrollLeft = wordFormsTable.scrollLeft;
            const fragment = document.createDocumentFragment();
            wordFormsSection.classList.remove('is-hidden');
            const sources = [];
            const sourceKeys = new Set();
            currentFindTerms().forEach(function (term) {
                const termKey = key(term);
                if (termKey && !sourceKeys.has(termKey)) {
                    sourceKeys.add(termKey);
                    sources.push(term);
                }
            });
            displayedWordForms.forEach(function (pair) {
                const termKey = key(pair.sourceTerm);
                if (termKey && !sourceKeys.has(termKey)) {
                    sourceKeys.add(termKey);
                    sources.push(pair.sourceTerm);
                }
            });
            if (!sources.length) {
                sources.push('Найти');
            }

            const columns = sources.map(function () { return 'minmax(118px, 1fr)'; })
                .concat(['minmax(130px, 1fr)']).join(' ');
            const header = document.createElement('div');
            header.className = 'word-form-grid word-form-grid--head';
            header.style.gridTemplateColumns = columns;
            sources.forEach(function (source) {
                const cell = document.createElement('span');
                cell.className = 'word-form-head';
                cell.textContent = sources.length === 1 ? (preview.selectable ? 'Словоформа' : 'Найти') : source;
                cell.title = preview.selectable
                    ? 'Формы варианта «' + source + '»'
                    : 'Итоговый вариант поиска «' + source + '»';
                header.appendChild(cell);
            });
            const targetHead = document.createElement('span');
            targetHead.className = 'word-form-head';
            targetHead.textContent = 'Заменить на';
            header.appendChild(targetHead);
            fragment.appendChild(header);

            const rows = [];
            const rowsByReplacement = new Map();
            displayedWordForms.forEach(function (pair, pairIndex) {
                const sourceKey = key(pair.sourceTerm);
                const replacementKey = key(pair.replacement);
                let candidates = rowsByReplacement.get(replacementKey);
                if (!candidates) {
                    candidates = [];
                    rowsByReplacement.set(replacementKey, candidates);
                }
                let row = candidates.find(function (candidate) {
                    return !candidate.cells.has(sourceKey);
                });
                if (!row) {
                    row = { replacementKey: replacementKey, replacement: pair.replacement, cells: new Map() };
                    candidates.push(row);
                    rows.push(row);
                }
                row.cells.set(sourceKey, pairIndex);
            });

            rows.forEach(function (matrixRow) {
                const row = document.createElement('div');
                row.className = 'word-form-grid';
                row.style.gridTemplateColumns = columns;
                sources.forEach(function (source) {
                    const pairIndex = matrixRow.cells.get(key(source));
                    if (typeof pairIndex !== 'number') {
                        const empty = document.createElement('span');
                        empty.className = 'word-form-empty';
                        empty.setAttribute('aria-hidden', 'true');
                        row.appendChild(empty);
                        return;
                    }
                    const pair = displayedWordForms[pairIndex];
                    const cell = document.createElement(preview.selectable ? 'button' : 'span');
                    if (preview.selectable) {
                        cell.type = 'button';
                    }
                    cell.className = 'word-form-cell';
                    if (preview.selectable) {
                        cell.setAttribute('data-ui-paint-toggle-item', '');
                    } else {
                        cell.classList.add('word-form-cell--final');
                    }
                    const cellText = document.createElement('span');
                    cellText.className = 'word-form-cell-text';
                    cellText.textContent = pair.find;
                    cell.appendChild(cellText);
                    const occurrence = countMatches(pair.find);
                    if (!occurrence.error && occurrence.count > 0) {
                        const count = document.createElement('span');
                        count.className = 'find-chip-count';
                        count.textContent = String(occurrence.count);
                        count.title = matchCountTitle(occurrence.count);
                        count.setAttribute('aria-hidden', 'true');
                        cell.appendChild(count);
                    }
                    const occurrenceText = occurrence.count > 0 ? ', ' + matchCountTitle(occurrence.count) : '';
                    if (preview.selectable) {
                        cell.title = (pair.checked ? 'Искать' : 'Не искать') + ': ' + pair.find + ' → ' + pair.replacement
                            + occurrenceText;
                        cell.setAttribute('aria-pressed', pair.checked ? 'true' : 'false');
                        cell.setAttribute('aria-label', (pair.checked ? 'Отключить ' : 'Включить ')
                            + pair.find + ' → ' + pair.replacement + occurrenceText);
                        cell.addEventListener('click', function () {
                            proposedWordForms[pairIndex].checked = !proposedWordForms[pairIndex].checked;
                            syncStateWithoutWordForms();
                        });
                    } else {
                        cell.title = 'Будет добавлено: ' + pair.find + ' → ' + pair.replacement + occurrenceText;
                    }
                    row.appendChild(cell);
                });
                const target = document.createElement('span');
                target.className = 'word-form-target';
                target.textContent = matrixRow.replacement;
                target.title = matrixRow.replacement;
                row.appendChild(target);
                fragment.appendChild(row);
            });
            wordFormsTable.replaceChildren(fragment);
            wordFormsTable.scrollLeft = previousScrollLeft;
        }

        function renderWordForms() {
            scheduleWordFormsRequest();
            paintWordForms();
        }

        function escapeRegExp(value) {
            return String(value).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        }

        function matchCountTitle(count) {
            if (count === 0) {
                return 'Нет совпадений';
            }
            if (count === 1) {
                return '1 совпадение';
            }
            return count < 5 ? count + ' совпадения' : count + ' совпадений';
        }

        function countMatches(find) {
            const typed = String(find || '');
            if (!typed.trim()) {
                return { count: 0, error: '' };
            }
            const cacheKey = (options.matchCase ? 'c' : 'i')
                + '|' + (options.wholeWord ? 'w' : 's')
                + '|' + typed;
            if (matchCountCache.has(cacheKey)) {
                return matchCountCache.get(cacheKey);
            }
            const body = escapeRegExp(typed);
            const flags = options.matchCase ? 'gu' : 'giu';
            try {
                const boundary = '[^A-Za-zА-Яа-яЁё0-9_]';
                const pattern = options.wholeWord
                    ? new RegExp('(^|' + boundary + ')(' + body + ')(?=$|' + boundary + ')', flags)
                    : new RegExp('()' + '(' + body + ')', flags);
                let count = 0;
                let match;
                while ((match = pattern.exec(searchText)) !== null) {
                    count += 1;
                    if (match[0].length === 0) {
                        pattern.lastIndex += 1;
                    }
                }
                const result = { count: count, error: '' };
                matchCountCache.set(cacheKey, result);
                return result;
            } catch (error) {
                const result = { count: 0, error: 'Ошибка поиска' };
                matchCountCache.set(cacheKey, result);
                return result;
            }
        }

        function selectedFindTerms() {
            if (proposedWordForms.length) {
                return proposedWordForms.filter(function (pair) {
                    return pair.checked;
                }).map(function (pair) {
                    return pair.find;
                });
            }
            return currentFindTerms();
        }

        function countSelectedMatches() {
            const finds = selectedFindTerms();
            if (!finds.length) {
                return { count: 0, error: '', emptySelection: proposedWordForms.length > 0 };
            }
            let total = 0;
            for (let index = 0; index < finds.length; index += 1) {
                const result = countMatches(finds[index]);
                if (result.error) {
                    return { count: 0, error: result.error, emptySelection: false };
                }
                total += result.count;
            }
            return { count: total, error: '', emptySelection: false };
        }

        function syncApplyButton(match) {
            const hasFind = currentFindTerms().length > 0;
            const formsOk = !proposedWordForms.length || checkedWordFormCount() > 0;
            const noCurrentMatches = hasFind && !match.error && match.count === 0;
            applyButton.textContent = noCurrentMatches
                ? 'Добавить в автозамены'
                : 'Произвести замену';
            applyButton.disabled = !hasFind || !!match.error || !formsOk || resolved;
        }

        function syncOptionButtons() {
            optionButtons.forEach(function (button) {
                const name = button.getAttribute('data-option');
                const active = !!options[name];
                button.classList.toggle('is-active', active);
                button.setAttribute('aria-pressed', active ? 'true' : 'false');
            });
        }

        function findInputPrefixAndSegment(raw) {
            return { prefix: '', segment: String(raw || '') };
        }

        function inlineSuggestionFor(input) {
            const state = inputStates.get(input);
            const raw = input.value || '';
            if (input === findInput) {
                const parts = findInputPrefixAndSegment(raw);
                const typed = key(parts.segment);
                if (!typed || /\s$/.test(parts.segment)) {
                    return '';
                }
                if (state.source === null) {
                    const seen = new Set();
                    state.source = (searchText.match(/[A-Za-zА-Яа-яЁё][A-Za-zА-Яа-яЁё'-]+/g) || []).filter(function (word) {
                        const normalized = key(word);
                        if (seen.has(normalized)) return false;
                        seen.add(normalized);
                        return true;
                    });
                }
                const hit = state.source.find(function (value) {
                    const candidate = key(value);
                    return candidate.startsWith(typed) && candidate.length > typed.length;
                });
                return hit ? parts.prefix + hit : '';
            }
            const typed = key(raw);
            if (!typed || raw !== raw.trim()) {
                return '';
            }
            const exact = hotstrings.find((entry) => key(entry.abbr) === typed);
            if (exact?.replacement && exact.replacement !== raw) return exact.replacement;
            if (state.source.some((value) => key(value) === typed)) return '';
            const prefix = state.source.find(function (value) {
                const candidate = key(value);
                return candidate.startsWith(typed) && candidate.length > typed.length;
            });
            const shortcut = typed.length >= 2 ? hotstrings.find((entry) => key(entry.abbr).startsWith(typed)) : null;
            return prefix || shortcut?.replacement || (typed.length >= 3 ? suggestReplacementBrand(raw) : '');
        }

        function syncStateWithoutWordForms() {
            syncQuotedProperCase();
            refreshFindCompletion();
            refreshReplaceCompletion();
            surfaceProposedWordForms();
            paintWordForms();
            scheduleSimilarWordsRequest();
            paintSimilarSuggestions();
            paintFindChips();
            const match = countSelectedMatches();
            syncApplyButton(match);
            scheduleDraftSync();
            scheduleLayoutReport();
        }

        function syncState() {
            syncQuotedProperCase();
            refreshFindCompletion();
            refreshReplaceCompletion();
            renderWordForms();
            scheduleSimilarWordsRequest();
            paintSimilarSuggestions();
            paintFindChips();
            const match = countSelectedMatches();
            syncApplyButton(match);
            scheduleDraftSync();
            scheduleLayoutReport();
        }

        function draftPayload() {
            return 'draft|' + encodeURIComponent(getFindRaw())
                + '|' + encodeURIComponent(replaceInput.value)
                + '|1'
                + '|' + encodeURIComponent(flagsFromOptions());
        }

        function syncDraftNow() {
            if (resolved) {
                return;
            }
            chrome.webview.postMessage(draftPayload());
        }

        function scheduleDraftSync() {
            clearTimeout(draftTimer);
            draftTimer = setTimeout(syncDraftNow, 40);
        }

        function preferredContentWidth() {
            const base = 460;
            const main = document.querySelector('main');
            const shell = findShell || document.getElementById('findShell');
            const editor = document.getElementById('findEditor');
            if (!main || !shell) {
                return base;
            }
            const mainStyle = window.getComputedStyle(main);
            const padX = (parseFloat(mainStyle.paddingLeft) || 0) + (parseFloat(mainStyle.paddingRight) || 0);
            const shellStyle = window.getComputedStyle(shell);
            const shellPad = (parseFloat(shellStyle.paddingLeft) || 0) + (parseFloat(shellStyle.paddingRight) || 0);
            const shellGap = parseFloat(shellStyle.columnGap || shellStyle.gap || '0') || 0;
            let chipsWidth = 0;
            let chipCount = 0;
            if (editor) {
                Array.prototype.forEach.call(editor.querySelectorAll('.find-chip'), function (chip) {
                    chipsWidth += Math.ceil(chip.getBoundingClientRect().width);
                    chipCount += 1;
                });
                chipsWidth += Math.max(0, chipCount - 1) * 4;
            }
            const optionsEl = shell.querySelector('.search-options');
            const optionsWidth = optionsEl ? Math.ceil(optionsEl.getBoundingClientRect().width) : 0;
            const inputMin = 88;
            const shellNeeded = Math.ceil(padX + shellPad + shellGap + chipsWidth + inputMin + optionsWidth + 8);
            const matrixNeeded = wordFormsTable && !wordFormsSection.classList.contains('is-hidden')
                ? Math.ceil(padX + wordFormsTable.scrollWidth)
                : 0;
            return Math.max(base, shellNeeded, matrixNeeded);
        }

        function reportLayout() {
            const main = document.querySelector('main');
            const width = preferredContentWidth();
            if (!main) {
                chrome.webview.postMessage('layout|148|' + width);
                return;
            }
            const style = window.getComputedStyle(main);
            const gap = parseFloat(style.rowGap || style.gap || '0') || 0;
            const paddingTop = parseFloat(style.paddingTop || '0') || 0;
            const paddingBottom = parseFloat(style.paddingBottom || '0') || 0;
            const children = Array.from(main.children).filter(function (child) {
                return !!child && child.nodeType === 1 && window.getComputedStyle(child).display !== 'none';
            });
            let measured = paddingTop + paddingBottom;
            children.forEach(function (child, index) {
                measured += Math.ceil(child.getBoundingClientRect().height);
                if (index < children.length - 1) {
                    measured += gap;
                }
            });
            chrome.webview.postMessage('layout|' + Math.max(120, Math.ceil(measured)) + '|' + width);
        }

        function scheduleLayoutReport() {
            if (!allowLayoutReports || layoutFrame) {
                return;
            }
            layoutFrame = requestAnimationFrame(function () {
                layoutFrame = 0;
                reportLayout();
            });
        }

        function submit(choice) {
            if (resolved) {
                return;
            }
            if (choice === 'cancel') {
                resolved = true;
                syncDraftNow();
                chrome.webview.postMessage('cancel');
                return;
            }

            commitFindBuffer();
            const finds = currentFindTerms();
            if (!finds.length) {
                findInput.focus();
                syncState();
                return;
            }
            const match = countSelectedMatches();
            if (match.error) {
                findInput.focus();
                syncState();
                return;
            }
            resolved = true;
            applyButton.disabled = true;
            syncDraftNow();
            const formsText = selectedFormsPayload();
            const payload = 'apply|' + encodeURIComponent(getFindRaw().trim())
                + '|' + encodeURIComponent(replaceInput.value)
                + '|1'
                + '|' + encodeURIComponent(flagsFromOptions())
                + '|' + encodeURIComponent(formsText)
                + '|' + encodeURIComponent(selectedTopicsPayload());
            chrome.webview.postMessage(payload);
        }

        optionButtons.forEach(function (button) {
            button.addEventListener('click', function () {
                const name = button.getAttribute('data-option');
                if (name === 'preserveCase' || name === 'properCase' || name === 'typedCase') {
                    properCaseAutoFromQuotes = false;
                }
                options[name] = !options[name];
                if (name === 'preserveCase' && options.preserveCase) {
                    options.properCase = false;
                    options.typedCase = false;
                }
                if (name === 'properCase' && options.properCase) {
                    options.preserveCase = false;
                    options.typedCase = false;
                }
                if (name === 'typedCase' && options.typedCase) {
                    options.preserveCase = false;
                    options.properCase = false;
                }
                if (name === 'exactForm' && options.exactForm) {
                    options.singleForm = false;
                }
                if (name === 'singleForm' && options.singleForm) {
                    options.exactForm = false;
                }
                if (name === 'properCase' || name === 'typedCase' || name === 'singleForm' || name === 'exactForm'
                    || name === 'matchCase' || name === 'preserveCase') {
                    surfaceProposedWordForms();
                }
                syncOptionButtons();
                syncState();
            });
        });

        if (findShell) {
            findShell.addEventListener('mousedown', function (event) {
                const target = event.target;
                if (!target) {
                    return;
                }
                if (target.closest('.search-option, .find-topics, .find-chip-remove, .find-chip-count, .find-chip-text')) {
                    return;
                }
                if (target === findInput || (findInput && findInput.contains(target))) {
                    return;
                }
                event.preventDefault();
                findInput.focus();
            });
        }

        const suggestReplacementBrand = createHotstringBrandSource('brand-names', () => refreshReplaceCompletion());
        const refreshFindCompletion = attachInlineInputCompletion(findInput, () => inlineSuggestionFor(findInput), {
            hint: inputStates.get(findInput).hint
        });
        const refreshReplaceCompletion = attachInlineInputCompletion(replaceInput, () => inlineSuggestionFor(replaceInput), {
            hint: inputStates.get(replaceInput).hint
        });

        findInput.addEventListener('keydown', function (event) {
            if (event.isComposing || event.defaultPrevented) return;
            if (event.key === ',' || event.key === ';' || event.key === 'Enter') {
                event.preventDefault();
                if (commitFindBuffer()) {
                    wordFormsQuery = '';
                    syncState();
                }
                return;
            }
            if (event.key === 'Backspace' && !String(findInput.value || '') && committedFindTerms.length) {
                event.preventDefault();
                findInput.value = committedFindTerms.pop() || '';
                wordFormsQuery = '';
                syncState();
                return;
            }
            if (!isInlineCompletionKey(event)) return;
            event.preventDefault();
            commitFindBuffer();
            replaceInput.focus();
            replaceInput.setSelectionRange(replaceInput.value.length, replaceInput.value.length);
            syncState();
        });

        replaceInput.addEventListener('keydown', function (event) {
            if (!isInlineCompletionKey(event) || applyButton.disabled) return;
            event.preventDefault();
            applyButton.focus();
        });

        replaceInput.addEventListener('focus', function () {
            similarSuggestionsEnabled = true;
            scheduleSimilarWordsRequest();
            paintSimilarSuggestions();
            scheduleLayoutReport();
        });

        for (const input of [findInput, replaceInput]) {
            input.addEventListener('input', function () {
                if (input === findInput && /[,;]/.test(findInput.value)) {
                    commitFindBuffer();
                }
                syncState();
            });
        }
        paintFindTopicsMenu();
        if (findTopics) {
            findTopics.addEventListener('toggle', function () {
                findShell.classList.toggle('topics-open', findTopics.open);
                if (findTopics.open) {
                    requestAnimationFrame(function () {
                        positionFindTopicsMenu();
                    });
                } else {
                    clearFindTopicsMenuPosition();
                }
            });
        }
        function closeFindTopicsMenu() {
            if (!findTopics || !findTopics.open) {
                return false;
            }
            findTopics.open = false;
            findShell.classList.remove('topics-open');
            clearFindTopicsMenuPosition();
            return true;
        }
        document.addEventListener('pointerdown', function (event) {
            if (!findTopics || !findTopics.open) {
                return;
            }
            const target = event.target;
            if (target && findTopics.contains(target)) {
                return;
            }
            closeFindTopicsMenu();
        }, true);
        window.addEventListener('resize', function () {
            if (findTopics && findTopics.open) {
                positionFindTopicsMenu();
            }
            scheduleLayoutReport();
        });
        form.addEventListener('submit', function (event) {
            event.preventDefault();
            submit('apply');
        });
        document.addEventListener('keydown', function (event) {
            if (event.key === 'Escape') {
                event.preventDefault();
                if (closeFindTopicsMenu()) {
                    return;
                }
                submit('cancel');
                return;
            }
            if (event.ctrlKey && event.altKey && !event.shiftKey && String(event.key || '').toLowerCase() === 'f') {
                event.preventDefault();
                submit('cancel');
            }
        }, true);

        syncOptionButtons();
        if (window.chrome && chrome.webview && chrome.webview.addEventListener) {
            chrome.webview.addEventListener('message', function (event) {
                const data = event && event.data;
                if (!data) {
                    return;
                }
                if (data.type === 'wordForms') {
                    applyHostWordForms(data.requestId, data.pairs || []);
                } else if (data.type === 'similarWords') {
                    applyHostSimilarWords(data.requestId, data.candidates || []);
                }
            });
        }
        syncState();
        requestAnimationFrame(function () {
            requestAnimationFrame(function () {
                if (focusReplaceOnOpen && getFindRaw().trim()) {
                    replaceInput.focus();
                    replaceInput.setSelectionRange(replaceInput.value.length, replaceInput.value.length);
                } else {
                    findInput.focus();
                    findInput.setSelectionRange(findInput.value.length, findInput.value.length);
                }
                syncDraftNow();
                allowLayoutReports = true;
                reportLayout();
            });
        });
        )"
        return StrReplace(script, "__DIALOG_DATA__", StrReplace(dataJson, "<", "\u003c"))
    }
}
