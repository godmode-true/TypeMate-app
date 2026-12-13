class TranscriptionSetupDialog {
    static shell := {}
    static promptActive := false
    static siblingNote := "Рядом уже есть SRT. TypeMate возьмёт подсказки из него и пропустит распознавание."

    static Prompt(fileName := "", defaults := "", sourcePath := "", contextNote := "") {
        if this.promptActive
            return ""

        this.promptActive := true
        try return this.WebViewPrompt(fileName, defaults, sourcePath, contextNote)
        finally this.promptActive := false
    }

    static WebViewPrompt(fileName := "", defaults := "", sourcePath := "", contextNote := "") {
        offerTopic := this.OfferTopic(defaults)
        if !this.CanUseWebView()
            return this.FallbackPrompt(defaults, fileName, contextNote, offerTopic)

        state := {
            result: "",
            topic: "",
            enhanceAudioEnabled: PipelineSettings.IsEnhanceAudioEnabled(),
            layoutHeight: 0,
            layoutSeq: 0,
            revealed: false
        }
        dialog := ""
        try {
            referenceHwnd := 0
            try referenceHwnd := Dashboard.WindowHwnd()
            if !referenceHwnd
                referenceHwnd := WinExist("A")
            topic := IsObject(defaults) && defaults.HasOwnProp("topic") ? defaults.topic : ""
            html := this.Html(fileName, topic, contextNote, state.enhanceAudioEnabled, sourcePath, offerTopic)
            script := this.Script(offerTopic ? this.TopicCategoriesJson() : "[]")
            dialog := NameInputDialog.ReuseDialog(this.shell, html, "", script,
                value => this.OnMessage(state, dialog, value), (*) => this.Resolve(state, "cancel"))
            dialog.Gui.Title := this.WindowTitle(contextNote)
            metrics := this.LayoutMetrics()
            if !NameInputDialog.ShowPrepared(dialog, metrics.windowWidth, metrics.windowHeight, referenceHwnd, state,
                () => NameInputDialog.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd)) {
                if (state.result != "")
                    return ""
                return this.FallbackPrompt(defaults, fileName, contextNote, offerTopic)
            }
            ; WebView2 can move focus back to the document when the hidden window is revealed.
            try dialog.PostWebMessageAsString("focus-setup")
            ; Media inspection can require a slow shell handler or FFmpeg. Keep
            ; the form usable and the preview box the same size throughout.
            if sourcePath != "" && state.result = "" {
                state.loadingPreview := dialog
                try this.LoadPreview(dialog, state, fileName, sourcePath)
                catch as err
                    AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.LoadPreview", err))
                finally state.loadingPreview := ""
            }
            lastSeq := state.layoutSeq
            while (state.result = "" && IsObject(dialog)) {
                if (state.layoutSeq != lastSeq) {
                    lastSeq := state.layoutSeq
                    NameInputDialog.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd)
                }
                NameInputDialog.WaitForEvent()
            }

            if (state.result != "start")
                return ""

            return this.SetupResult(state.topic, state.enhanceAudioEnabled)
        } catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.WebViewPrompt", err))
            return this.FallbackPrompt(defaults, fileName, contextNote, offerTopic)
        } finally {
            NameInputDialog.ReleaseDialog(dialog, state)
        }
    }

    static CanUseWebView() {
        try return WebView2Runtime.IsInstalled() && FileExist(AppPaths.WebView2LoaderDll())
        return false
    }

    static OfferTopic(defaults) {
        if IsObject(defaults) && defaults.HasOwnProp("topic") && defaults.topic != ""
            return true
        try {
            ; Sona uses the topic in its prompt. The ensemble uses it only to filter corrections.
            if !IsObject(JobManager.LocalEnsembleConfig())
                return true
            for entry in JobManager.TranscriptAutocorrectEntries(false) {
                if !JobManager.TranscriptAutocorrectAppliesToTopic(entry)
                    return true
            }
            return false
        } catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.OfferTopic", err))
            return true
        }
    }

    static FallbackPrompt(defaults, fileName, contextNote, offerTopic) {
        state := { result: "" }
        native := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", this.WindowTitle(contextNote))
        try {
            native.SetFont("s10", "Segoe UI")
            native.MarginX := native.MarginY := 16
            native.AddText("w380 +0x80", fileName)
            reuse := InStr(contextNote, this.siblingNote)
            if reuse
                native.AddText("xm y+10 w380", this.siblingNote)
            enhance := native.AddCheckbox("xm y+14 w380", "Убрать фоновый шум")
            enhance.Value := PipelineSettings.IsEnhanceAudioEnabled()
            if offerTopic {
                topic := IsObject(defaults) && defaults.HasOwnProp("topic") ? defaults.topic : ""
                native.AddText("xm y+12 w380", "Тема беседы (необязательно)")
                input := native.AddEdit("xm y+4 w380 Limit48", topic)
            }
            cancel := native.AddButton("xm+150 y+16 w90 h32", "Отмена")
            submit := native.AddButton("x+8 yp w132 h32 Default", reuse ? "Продолжить" : "Расшифровать")
            submit.OnEvent("Click", (*) => this.Resolve(state, "start"))
            cancel.OnEvent("Click", (*) => this.Resolve(state, "cancel"))
            native.OnEvent("Close", (*) => this.Resolve(state, "cancel"))
            native.OnEvent("Escape", (*) => this.Resolve(state, "cancel"))
            native.Show("AutoSize Center")
            enhance.Focus()
            while state.result = ""
                Sleep(25)
            if state.result != "start"
                return ""
            enhanceAudioEnabled := enhance.Value
            topic := offerTopic ? this.NormalizeTopic(input.Value) : ""
            if (topic = "")
                return this.SetupResult("", enhanceAudioEnabled)
            category := this.ResolveTopicCategory(topic)
            if !IsObject(category) {
                ThemedDialog.Alert("Настройка расшифровки", "Не удалось добавить тему. Проверьте название и попробуйте ещё раз.")
                return ""
            }
            return this.SetupResult(category.name, enhanceAudioEnabled)
        } finally {
            native.Destroy()
        }
    }

    static OnMessage(state, dialog, message) {
        if state.result != ""
            return
        if NameInputDialog.ReadMeasuredWebViewLayout(state, message)
            return

        parts := StrSplit(message, "|")
        action := parts.Length >= 1 ? parts[1] : ""
        switch action {
            case "start":
                if (state.result != "" || parts.Length < 2)
                    return
                topic := this.NormalizeTopic(this.UrlDecode(parts[2]))
                if (topic != "") {
                    category := ""
                    try category := this.ResolveTopicCategory(topic)
                    catch as err
                        AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.ResolveTopicCategory", err))
                    if !IsObject(category) {
                        try dialog.PostWebMessageAsString("topic-error")
                        return
                    }
                    topic := category.name
                }
                state.topic := topic
                state.enhanceAudioEnabled := parts.Length < 3 || parts[3] != "0"
                this.Resolve(state, "start")
            case "cancel":
                this.Resolve(state, "cancel")
        }
    }

    static Resolve(state, result, *) {
        if !IsObject(state) || state.result != ""
            return
        state.result := result
        if state.HasOwnProp("loadingPreview") && IsObject(state.loadingPreview)
            NameInputDialog.HideDialog(state.loadingPreview)
    }

    static SetupResult(topic, enhanceAudioEnabled := true) {
        return {
            topic: this.NormalizeTopic(topic),
            setupSkipped: false,
            enhanceAudioEnabled: !!enhanceAudioEnabled
        }
    }

    static SkippedSetupResult() {
        return {
            topic: "",
            setupSkipped: true,
            enhanceAudioEnabled: PipelineSettings.IsEnhanceAudioEnabled()
        }
    }


    static TopicCategories() {
        categories := []
        seenNames := Map()
        try {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            for category in HotstringSettings.categories {
                if !IsObject(category)
                    continue
                name := category.HasOwnProp("name") ? this.NormalizeTopic(category.name) : ""
                id := category.HasOwnProp("id") ? category.id : ""
                if (name = "" || id = "")
                    continue
                nameKey := this.TopicMatchKey(name)
                if (nameKey = "" || seenNames.Has(nameKey))
                    continue
                seenNames[nameKey] := true
                description := category.HasOwnProp("description") ? this.NormalizeTopic(category.description) : ""
                categories.Push({ id: id, name: name, description: description })
            }

            ; Keep recent job topics available for Tab/dropdown even if category metadata was lost.
            for job in JobManager.Jobs() {
                if !IsObject(job)
                    continue
                name := this.NormalizeTopic(job.HasOwnProp("topic") ? job.topic : "")
                nameKey := this.TopicMatchKey(name)
                if (name = "" || nameKey = "" || seenNames.Has(nameKey))
                    continue
                seenNames[nameKey] := true
                id := HotstringSettings.Slugify(name)
                if (id = "")
                    id := "topic"
                categories.Push({ id: id, name: name, description: "Из прошлых записей" })
            }
        }
        return categories
    }

    static TopicCategoriesJson() {
        json := "["
        for index, category in this.TopicCategories() {
            if (index > 1)
                json .= ","
            json .= "{"
            json .= '"id":"' AppUtil.JsonEscape(category.id) '",'
            json .= '"name":"' AppUtil.JsonEscape(category.name) '",'
            json .= '"description":"' AppUtil.JsonEscape(category.description) '"'
            json .= "}"
        }
        return json "]"
    }

    static FindTopicCategory(topic) {
        topicKey := this.TopicMatchKey(topic)
        if (topicKey = "")
            return ""

        for category in this.TopicCategories() {
            if (this.TopicMatchKey(category.name) = topicKey || this.TopicMatchKey(category.id) = topicKey)
                return category
        }
        return ""
    }

    static ResolveTopicCategory(topic) {
        topic := this.NormalizeTopic(topic)
        if (topic = "")
            return ""

        category := this.FindTopicCategory(topic)
        if IsObject(category)
            return category

        created := HotstringEditor.CreateCategoryResult(topic)
        if !(IsObject(created) && created.ok && created.HasOwnProp("category"))
            return ""
        return created.category
    }

    static TopicMatchKey(value) {
        value := this.NormalizeTopic(value)
        value := StrLower(StrReplace(value, "ё", "е"))
        value := StrReplace(value, "_", " ")
        return RegExReplace(value, "\s+", " ")
    }

    static LoadPreview(dialog, state, fileName, sourcePath) {
        if !FileExist(sourcePath)
            return
        preview := this.BuildVideoPreview(sourcePath)
        try {
            if state.result != ""
                return
            seconds := 0
            try seconds := TranscriptMediaDuration.Read(sourcePath, 800)
            if state.result = "" && (preview.uri != "" || seconds > 0) {
                html := this.PreviewHtml(fileName, preview.uri, seconds)
                dialog.PostWebMessageAsJson('{"preview":"' AppUtil.JsonEscape(html) '"}')
            }
        } finally this.DeletePreview(preview)
    }

    static BuildVideoPreview(sourcePath) {
        result := { uri: "", path: "" }
        if !AppUtil.IsVideoFile(sourcePath) || !FileExist(sourcePath)
            return result
        previewPath := AppPaths.UserDataFile("previews") "\transcription-setup-" A_TickCount "-" Random(100000, 999999) ".jpg"
        try {
            if MediaActions.ExtractVideoPoster(sourcePath, previewPath, 320, 180, 1500) {
                dataUri := AppUtil.ImageDataUri(previewPath, "image/jpeg")
                if (dataUri != "")
                    return { uri: dataUri, path: previewPath }
            }
        } catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.BuildVideoPreview", err))
        }
        try FileDelete(previewPath)
        return result
    }

    static DeletePreview(preview) {
        if IsObject(preview) && preview.HasOwnProp("path") && preview.path != ""
            try FileDelete(preview.path)
    }

    static LayoutMetrics() {
        return { windowWidth: 520, windowHeight: 224 }
    }

    static WindowTitle(contextNote := "") {
        if InStr(contextNote, "Найден автоматически")
            return "Новый медиафайл для авторасшифровки"
        return "Добавление записи"
    }

    static PreviewHtml(fileName, previewUri := "", seconds := 0) {
        duration := seconds > 0 ? "<span class='duration'>" JobManager.FormatMediaClock(Round(seconds)) "</span>" : ""
        if previewUri != ""
            previewHtml := "<img src='" previewUri "' alt='Превью видео'>"
        else {
            icon := AppUtil.IsVideoFile(fileName)
                ? "<rect x='2' y='5' width='14' height='14' rx='3'/><path d='M16 10l6-3v10l-6-3'/>"
                : "<path d='M2 10v4m4-7v10m4-14v18m4-15v12m4-10v8m4-6v4'/>"
            previewHtml := "<svg class='media-icon' viewBox='0 0 24 24' aria-hidden='true'>" icon "</svg>"
        }
        return previewHtml duration
    }

    static Html(fileName, topic, contextNote, enhanceAudioEnabled, sourcePath, offerTopic) {
        fileName := fileName != "" ? fileName : "Медиафайл"
        SplitPath(fileName, , , &extension, &stem)
        meta := StrUpper(extension)
        if sourcePath != "" && FileExist(sourcePath) {
            sizeLabel := MediaActions.OutputSizeLabel(sourcePath)
            if sizeLabel != ""
                meta .= (meta != "" ? " · " : "") sizeLabel
        }
        fileLabel := InStr(contextNote, "Найден автоматически") ? "Обнаруженный файл" : "Файл для расшифровки"
        html := "
        (
        <style>
            __DIALOG_TOKENS__
            :root {
                --control-height: 34px;
            }
            form {
                display: grid;
                grid-template-columns: minmax(0, 1fr);
                gap: var(--space-3);
                align-content: start;
                min-width: 0;
            }
            .setup-hero {
                display: grid;
                grid-template-columns: min(36%, 148px) minmax(0, 1fr);
                align-items: center;
                border: 1px solid var(--line);
                background: var(--panel);
                border-radius: var(--radius-card);
                overflow: hidden;
            }
            .media-preview {
                position: relative;
                display: grid;
                place-items: center;
                width: 100%;
                aspect-ratio: 16/9;
                align-self: stretch;
                background: var(--surface-input);
            }
            .media-preview img {
                position: absolute;
                width: 100%;
                height: 100%;
                object-fit: contain;
            }
            .media-icon {
                width: 32px;
                height: 32px;
                stroke: var(--muted);
                stroke-width: 1.65;
                stroke-linecap: round;
                fill: none;
            }
            .duration {
                position: absolute;
                top: 6px;
                left: 6px;
                padding: 3px 6px;
                border-radius: 5px;
                background: rgba(8, 10, 14, .82);
                color: var(--text);
                font: 600 12px/1.15 var(--font);
                font-variant-numeric: tabular-nums;
            }
            .file-detected {
                min-width: 0;
                padding: 10px var(--space-4);
            }
            .setup-title {
                margin: 0;
                display: -webkit-box;
                -webkit-box-orient: vertical;
                -webkit-line-clamp: 2;
                overflow: hidden;
                overflow-wrap: anywhere;
                color: var(--text);
                font: 600 15px/1.32 var(--font);
            }
            .file-meta:not(:empty) {
                margin-top: var(--space-1);
                color: var(--text-secondary);
                font-size: var(--text-caption);
            }
            .subtitle-note {
                color: var(--text-secondary);
                font: 13px/1.4 var(--font);
            }
            .field-label-row {
                min-width: 0;
                display: flex;
                align-items: center;
                gap: var(--space-2);
                min-height: 16px;
                margin: 0;
                padding: 0;
            }
            .field-label-row > label {
                flex: 0 0 auto;
                font: 12px/16px Segoe UI, system-ui, sans-serif;
            }
            .topic-field[hidden] {
                display: none;
            }
            .topic-field {
                display: grid;
                gap: 6px;
                width: 100%;
                min-width: 0;
                margin: 0;
            }
            .topic-combo {
                position: relative;
                width: 100%;
                height: var(--control-height);
                display: grid;
                grid-template-columns: minmax(0, 1fr) 40px;
                grid-template-rows: 1fr;
                align-items: stretch;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background: var(--surface-input);
                overflow: hidden;
                transition: border-color .12s ease, background .12s ease, box-shadow .12s ease;
            }
            .topic-combo:focus-within,
            .topic-combo.is-open {
                border-color: var(--accent);
                background: var(--surface-hover);
                box-shadow: var(--focus-ring);
            }
            .topic-combo-shell {
                grid-column: 1;
                grid-row: 1;
                position: relative;
                display: grid;
                align-items: center;
                width: 100%;
                min-width: 0;
                height: 100%;
                --shell-text-line-height: var(--control-height);
                --shell-input-padding-left: 10px;
                --shell-input-padding-right: 10px;
                border: 0;
                border-radius: 0;
                background: transparent;
                overflow: hidden;
            }
            .topic-combo-shell .inline-hint,
            .topic-combo-shell input[type='text'] {
                grid-area: 1 / 1;
                position: relative;
                box-sizing: border-box;
                width: 100%;
                min-width: 0;
                min-height: 0;
                height: 100%;
                margin: 0;
                border: 0;
                box-shadow: none;
                background: transparent;
                font: 600 15px/var(--shell-text-line-height) Segoe UI, system-ui, sans-serif;
                padding-block: 0;
                padding-left: var(--shell-input-padding-left);
                padding-right: var(--shell-input-padding-right);
                outline: none;
                white-space: nowrap;
                text-align: left;
            }
            .topic-combo-shell input[type='text'] {
                z-index: 2;
                color: var(--text);
                -webkit-text-fill-color: var(--text);
                caret-color: var(--text);
                appearance: none;
                -webkit-appearance: none;
            }
            .topic-combo-shell input[type='text']::placeholder {
                color: var(--hint);
                -webkit-text-fill-color: var(--hint);
                opacity: 1;
            }
            .topic-combo-shell .inline-hint {
                z-index: 1;
                display: flex;
                align-items: center;
                pointer-events: none;
                overflow: hidden;
            }
            .topic-combo-shell .inline-hint-line {
                display: inline-flex;
                align-items: center;
                flex-wrap: nowrap;
                white-space: pre;
                line-height: 1;
            }
            .topic-combo-shell .inline-hint-prefix,
            .topic-combo-shell .inline-hint .completion,
            .topic-combo-shell .inline-hint .tab-badge {
                padding-block: 0;
                line-height: 1;
            }
            .topic-combo-shell .inline-hint-prefix {
                color: transparent;
                -webkit-text-fill-color: transparent;
            }
            .topic-combo-shell .inline-hint .completion {
                color: var(--inline-suggest-color);
                -webkit-text-fill-color: var(--inline-suggest-color);
                opacity: var(--inline-suggest-opacity);
            }
            .topic-combo-shell .inline-hint .tab-badge {
                display: inline-flex;
                align-items: center;
                justify-content: center;
                height: var(--inline-suggest-badge-height);
                margin-inline-start: var(--inline-suggest-badge-gap);
                padding: var(--inline-suggest-badge-padding);
                border: var(--inline-suggest-badge-border);
                border-radius: var(--inline-suggest-badge-radius);
                background: var(--inline-suggest-badge-bg);
                color: var(--inline-suggest-color);
                font: var(--inline-suggest-badge-font-weight) var(--inline-suggest-badge-font-size)/1 var(--font);
            }
            .topic-menu-button {
                grid-column: 2;
                grid-row: 1;
                width: 40px;
                height: 100%;
                min-width: 40px;
                border: 0;
                border-left: 1px solid rgba(125, 144, 169, .16);
                border-radius: 0;
                padding: 0;
                background: transparent;
                color: var(--text);
                cursor: pointer;
                display: inline-flex;
                align-items: center;
                justify-content: center;
            }
            .topic-menu-icon {
                display: block;
                flex: 0 0 auto;
                transition: transform .12s ease;
            }
            .topic-combo.is-open .topic-menu-icon {
                transform: rotate(180deg);
            }
            form > .dialog-actions {
                display: flex;
                flex-wrap: wrap;
                gap: var(--space-2);
                align-items: stretch;
                justify-content: flex-end;
                min-width: 0;
                width: 100%;
            }
            .dialog-actions button {
                box-sizing: border-box;
                flex: 0 0 auto;
                width: auto;
                min-width: 0;
                height: var(--control-height);
                min-height: var(--control-height);
                max-height: var(--control-height);
                padding: 0 14px;
                line-height: 1;
                text-align: center;
                white-space: nowrap;
            }
            .dialog-actions .topic-toggle {
                margin-right: auto;
                padding: 0 6px;
                background: transparent;
                border-color: transparent;
                color: var(--text-secondary);
            }
            .dialog-actions .topic-toggle:is(:hover, :focus-visible) {
                color: var(--text);
                background: var(--surface-hover);
                border-color: var(--line);
            }
            .dialog-actions button[hidden] {
                display: none;
            }
            .validation-message {
                min-width: 0;
                flex: 1 1 auto;
                margin: 0;
                padding: 0;
                color: var(--hint);
                font: 11px/16px Segoe UI, system-ui, sans-serif;
                transform: translateY(1px);
                white-space: nowrap;
                overflow: hidden;
                text-overflow: ellipsis;
            }
            .validation-message:empty {
                display: none;
            }
            .validation-message.is-error {
                color: var(--danger);
            }
            .validation-message.is-new {
                color: var(--accent-text);
            }
            .setup-option {
                display: flex;
                align-items: center;
                justify-content: space-between;
                min-height: 36px;
                gap: var(--space-3);
                cursor: pointer;
                font: 500 14px/1.35 var(--font);
                color: var(--text);
            }
            .feature-switch {
                position: relative;
                width: 32px;
                height: 20px;
                display: inline-grid;
                place-items: center;
                flex: 0 0 auto;
            }
            .feature-toggle {
                position: absolute;
                inset: 0;
                width: 100%;
                height: 100%;
                margin: 0;
                opacity: 0;
                cursor: pointer;
            }
            .feature-switch-track {
                width: 32px;
                height: 20px;
                display: block;
                border: 1px solid var(--line);
                border-radius: 5px;
                background: rgba(15, 19, 26, .92);
                transition: border-color .14s ease, background .14s ease, box-shadow .14s ease;
            }
            .feature-switch-thumb {
                width: 14px;
                height: 14px;
                display: block;
                margin: 2px 0 0 2px;
                border-radius: 3px;
                background: var(--muted);
                transition: transform .14s ease, background .14s ease;
            }
            .feature-toggle:checked + .feature-switch-track {
                border-color: rgba(114, 224, 106, .55);
                background: rgba(114, 224, 106, .18);
            }
            .feature-toggle:checked + .feature-switch-track .feature-switch-thumb {
                transform: translateX(12px);
                background: var(--accent-text);
            }
            .feature-switch:focus-within .feature-switch-track {
                box-shadow: var(--focus-ring);
            }
        </style>
        <main>
            <form id='form'>
                <div class='setup-hero' role='group' aria-label='__FILE_LABEL__' title='__FILE_NAME__'>
                    <div class='media-preview'>__PREVIEW_HTML__</div>
                    <div class='file-detected'>
                        <h1 class='setup-title'>__STEM__</h1>
                        <div class='file-meta'>__META__</div>
                    </div>
                </div>
                __SUBTITLE_NOTE__
                <div class='topic-field' id='topicField' hidden>
                    <span class='field-label-row'>
                        <label for='topicInput'>Тема беседы (необязательно)</label>
                        <span class='validation-message' id='validationMessage' role='status' aria-live='polite'></span>
                    </span>
                    <span class='topic-combo' id='topicCombo'>
                        <span class='topic-combo-shell'>
                            <span class='inline-hint' id='inlineHint' aria-hidden='true'></span>
                            <input id='topicInput' type='text' maxlength='48' autocomplete='off' spellcheck='false' placeholder='Введите или выберите тему' aria-describedby='validationMessage' value='__TOPIC__'>
                        </span>
                        <button class='topic-menu-button' id='topicMenuButton' type='button' aria-label='Открыть список тем' aria-haspopup='listbox' aria-expanded='false'>
                            <svg class='topic-menu-icon' width='12' height='12' viewBox='0 0 12 12' aria-hidden='true'>
                                <path d='M3 4.5 6 7.5 9 4.5' fill='none' stroke='currentColor' stroke-width='1.75' stroke-linecap='round' stroke-linejoin='round'></path>
                            </svg>
                        </button>
                    </span>
                </div>
                <label class='setup-option' for='enhanceAudioToggle' title='Обработанный звук сохранится отдельной дорожкой'>
                    <span id='enhanceAudioLabel'>Убрать фоновый шум</span>
                    <span class='feature-switch'>
                        <input class='feature-toggle' id='enhanceAudioToggle' type='checkbox' aria-labelledby='enhanceAudioLabel'__ENHANCE_AUDIO_CHECKED__>
                        <span class='feature-switch-track' aria-hidden='true'><span class='feature-switch-thumb'></span></span>
                    </span>
                </label>
                <div class='dashboard-select-layer' id='topicDropdown' role='listbox' aria-label='Темы беседы'></div>
                <div class='dialog-actions'>
                    <button class='secondary topic-toggle' id='topicToggle' type='button' aria-controls='topicField' aria-expanded='false'__TOPIC_HIDDEN__>Указать тему</button>
                    <button class='secondary' id='cancelButton' type='button'>Отмена</button>
                    <button class='primary' id='startButton' form='form' type='submit'>__START__</button>
                </div>
            </form>
        </main>
        )"
        reuse := InStr(contextNote, this.siblingNote)
        note := reuse ? "<div class='subtitle-note' role='note'>" this.HtmlEscape(this.siblingNote) "</div>" : ""
        html := StrReplace(html, "__SUBTITLE_NOTE__", note)
        html := StrReplace(html, "__START__", reuse ? "Продолжить" : "Расшифровать")
        html := StrReplace(html, "__TOPIC_HIDDEN__", offerTopic ? "" : " hidden")
        html := StrReplace(html, "__ENHANCE_AUDIO_CHECKED__", enhanceAudioEnabled ? " checked" : "")
        html := StrReplace(html, "__PREVIEW_HTML__", this.PreviewHtml(fileName))
        html := StrReplace(html, "__FILE_LABEL__", fileLabel)
        html := StrReplace(html, "__META__", this.HtmlEscape(meta))
        html := StrReplace(html, "__TOPIC__", this.HtmlEscape(topic))
        html := StrReplace(html, "__STEM__", this.HtmlEscape(stem != "" ? stem : fileName))
        html := StrReplace(html, "__FILE_NAME__", this.HtmlEscape(fileName))
        html := StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
        return html
    }

    static Script(categoriesJson) {
        script := "
        (
        const categories = __CATEGORIES__;
        const form = document.getElementById('form');
        const topicInput = document.getElementById('topicInput');
        const topicField = document.getElementById('topicField');
        const topicToggle = document.getElementById('topicToggle');
        const topicCombo = document.getElementById('topicCombo');
        const topicMenuButton = document.getElementById('topicMenuButton');
        const topicDropdown = document.getElementById('topicDropdown');
        const topicComboShell = topicCombo.querySelector('.topic-combo-shell');
        const cancelButton = document.getElementById('cancelButton');
        const startButton = document.getElementById('startButton');
        const inlineHint = document.getElementById('inlineHint');
        const validationMessage = document.getElementById('validationMessage');
        const enhanceAudioToggle = document.getElementById('enhanceAudioToggle');
        let dropdownOpen = false;
        let activeCategoryId = '';

        function escapeHtml(value) {
            return String(value || '')
                .replace(/&/g, '&amp;')
                .replace(/</g, '&lt;')
                .replace(/>/g, '&gt;')
                .replace(new RegExp(String.fromCharCode(34), 'g'), '&quot;')
                .replace(/'/g, '&#39;');
        }

        function topicKey(value) {
            return String(value || '')
                .trim()
                .replace(/_/g, ' ')
                .replace(/\s+/g, ' ')
                .toLocaleLowerCase('ru-RU')
                .replace(/ё/g, 'е');
        }

        function categoryById(id) {
            return categories.find((category) => String(category.id || '') === String(id || '')) || null;
        }

        function exactCategory() {
            const key = topicKey(topicInput.value);
            if (!key) {
                return null;
            }
            return categories.find((category) => topicKey(category.name) === key || topicKey(category.id) === key) || null;
        }

        function matchingCategories() {
            const typed = topicKey(topicInput.value);
            if (!typed) {
                return categories.slice();
            }

            const starts = [];
            const contains = [];
            categories.forEach((category) => {
                const nameKey = topicKey(category.name);
                const idKey = topicKey(category.id);
                if (nameKey.startsWith(typed) || idKey.startsWith(typed)) {
                    starts.push(category);
                } else if (nameKey.indexOf(typed) !== -1 || idKey.indexOf(typed) !== -1) {
                    contains.push(category);
                }
            });
            return starts.concat(contains);
        }

        function findInlineSuggestion() {
            const raw = topicInput.value || '';
            const typed = topicKey(raw);
            if (dropdownOpen || !typed || raw !== raw.trim() || exactCategory()) {
                return '';
            }
            const match = categories.find((category) => {
                const candidate = topicKey(category.name);
                return candidate.startsWith(typed) && candidate.length > typed.length;
            });
            return match ? match.name : '';
        }

        function selectedCategoryId() {
            const category = exactCategory();
            return category ? category.id : '';
        }

        function renderDropdown() {
            const items = matchingCategories();
            const selectedId = selectedCategoryId();
            if (!items.length) {
                topicDropdown.innerHTML = '<div class=\'dashboard-select-group-label\'>Нет вариантов</div>';
                activeCategoryId = '';
                return;
            }

            topicDropdown.innerHTML = items.map((category) => {
                const id = String(category.id || '');
                const selectedClass = id === selectedId ? ' is-selected' : '';
                const activeClass = id === activeCategoryId ? ' is-active' : '';
                return '<button class=\'dashboard-select-option' + selectedClass + activeClass + '\' type=\'button\' role=\'option\' data-id=\'' + escapeHtml(id) + '\' aria-selected=\'' + (id === selectedId ? 'true' : 'false') + '\'>'
                    + escapeHtml(category.name || id)
                    + '</button>';
            }).join('');

            if (!activeCategoryId || !items.some((category) => category.id === activeCategoryId)) {
                activeCategoryId = (selectedId && items.some((category) => category.id === selectedId))
                    ? selectedId
                    : String(items[0].id || '');
            }
            setActiveCategory(activeCategoryId, false);
        }

        function positionDropdown() {
            if (!dropdownOpen || !topicComboShell) {
                return;
            }

            const rect = topicComboShell.getBoundingClientRect();
            const viewportWidth = Math.max(document.documentElement.clientWidth, window.innerWidth || 0);
            const viewportHeight = Math.max(document.documentElement.clientHeight, window.innerHeight || 0);
            const width = Math.min(Math.max(rect.width, 180), Math.max(180, viewportWidth - 16));
            const below = viewportHeight - rect.bottom - 8;
            const above = rect.top - 8;
            const openAbove = below < 180 && above > below;
            const available = openAbove ? above : below;
            let maxHeight = Math.min(300, Math.max(96, available));
            if (available < 96) {
                maxHeight = Math.min(300, Math.max(96, viewportHeight - 16));
            }
            const left = Math.max(8, Math.min(rect.left, viewportWidth - width - 8));
            let top = openAbove ? rect.top - maxHeight - 4 : rect.bottom + 4;
            top = Math.max(8, Math.min(top, viewportHeight - maxHeight - 8));

            topicDropdown.style.width = Math.round(width) + 'px';
            topicDropdown.style.maxHeight = Math.round(maxHeight) + 'px';
            topicDropdown.style.transform = 'translate(' + Math.round(left) + 'px, ' + Math.round(top) + 'px)';
        }

        function openDropdown() {
            dropdownOpen = true;
            topicCombo.classList.add('is-open');
            topicMenuButton.setAttribute('aria-expanded', 'true');
            renderDropdown();
            topicDropdown.classList.add('is-open');
            positionDropdown();
            refreshTopicCompletion();
        }

        function closeDropdown() {
            dropdownOpen = false;
            topicCombo.classList.remove('is-open');
            topicMenuButton.setAttribute('aria-expanded', 'false');
            topicDropdown.classList.remove('is-open');
            topicDropdown.innerHTML = '';
            activeCategoryId = '';
            refreshTopicCompletion();
        }

        function toggleDropdown() {
            if (dropdownOpen) {
                closeDropdown();
            } else {
                openDropdown();
            }
        }

        function setActiveCategory(id, scrollIntoView) {
            let activeButton = null;
            Array.prototype.slice.call(topicDropdown.querySelectorAll('.dashboard-select-option')).forEach((button) => {
                const active = String(button.dataset.id || '') === String(id || '');
                button.classList.toggle('is-active', active);
                if (active) {
                    activeButton = button;
                }
            });
            activeCategoryId = activeButton ? String(id || '') : '';
            if (activeButton && scrollIntoView) {
                activeButton.scrollIntoView({ block: 'nearest' });
            }
        }

        function moveActiveCategory(delta, wrap) {
            const buttons = Array.prototype.slice.call(topicDropdown.querySelectorAll('.dashboard-select-option'));
            if (!buttons.length) {
                return;
            }
            let current = buttons.findIndex((button) => String(button.dataset.id || '') === String(activeCategoryId || ''));
            let next = current < 0 ? (delta < 0 ? buttons.length - 1 : 0) : current + delta;
            if (wrap) {
                if (next < 0) {
                    next = buttons.length - 1;
                } else if (next >= buttons.length) {
                    next = 0;
                }
            } else {
                next = Math.max(0, Math.min(buttons.length - 1, next));
            }
            setActiveCategory(buttons[next].dataset.id || '', true);
        }

        function chooseCategory(category) {
            if (!category) {
                return;
            }
            topicInput.value = category.name || '';
            topicInput.setSelectionRange(topicInput.value.length, topicInput.value.length);
            closeDropdown();
            syncInputState();
            topicInput.focus();
        }

        function chooseActiveCategory() {
            chooseCategory(categoryById(activeCategoryId));
        }

        function syncInputState() {
            const category = exactCategory();
            const topic = topicInput.value.trim();
            validationMessage.classList.remove('is-error', 'is-new');
            if (!topic) {
                validationMessage.textContent = '';
                return;
            }
            if (!category) {
                validationMessage.textContent = 'Будет добавлена тема «' + topic + '»';
                validationMessage.classList.add('is-new');
                return;
            }
            validationMessage.textContent = '';
        }

        window.TypeMateShowTopicError = function () {
            startButton.disabled = false;
            validationMessage.classList.remove('is-new');
            validationMessage.classList.add('is-error');
            validationMessage.textContent = 'Не удалось сохранить тему. Проверьте название.';
            topicInput.focus();
        };

        function showTopic(visible) {
            topicField.hidden = !visible;
            topicToggle.setAttribute('aria-expanded', String(visible));
            topicToggle.textContent = visible ? 'Убрать тему' : 'Указать тему';
            if (!visible) {
                topicInput.value = '';
                closeDropdown();
            }
            syncInputState();
        }
        window.TypeMateFocusSetup = function () {
            if (topicField.hidden) enhanceAudioToggle.focus();
            else topicInput.select();
        };
        topicToggle.addEventListener('click', function () {
            showTopic(topicField.hidden);
            window.TypeMateFocusSetup();
        });
        enhanceAudioToggle.addEventListener('keydown', function (event) {
            if (event.key === 'Enter' && !event.isComposing) {
                event.preventDefault();
                form.requestSubmit();
            }
        });
        form.addEventListener('submit', function (event) {
            event.preventDefault();
            if (startButton.disabled) return;
            const category = exactCategory();
            const topic = topicInput.value.trim();
            startButton.disabled = true;
            chrome.webview.postMessage('start|' + encodeURIComponent(category ? category.name : topic)
                + '|' + (enhanceAudioToggle.checked ? '1' : '0'));
        });
        const refreshTopicCompletion = attachInlineInputCompletion(topicInput, findInlineSuggestion, {
            hint: inlineHint,
            arrowRight: true,
            onAccept: function () {
                if (!startButton.disabled) {
                    startButton.focus();
                }
            }
        });
        topicInput.addEventListener('input', function () {
            syncInputState();
            if (dropdownOpen) {
                renderDropdown();
                positionDropdown();
            }
        });
        topicInput.addEventListener('keydown', function (event) {
            if (event.isComposing || event.defaultPrevented) return;
            if (event.key === 'Tab' && dropdownOpen) {
                closeDropdown();
                return;
            }
            if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
                event.preventDefault();
                if (!dropdownOpen) {
                    openDropdown();
                    return;
                }
                moveActiveCategory(event.key === 'ArrowDown' ? 1 : -1, false);
                return;
            }
            if (event.key === 'Home' || event.key === 'End') {
                if (!dropdownOpen) {
                    return;
                }
                event.preventDefault();
                const buttons = Array.prototype.slice.call(topicDropdown.querySelectorAll('.dashboard-select-option'));
                if (buttons.length) {
                    setActiveCategory(buttons[event.key === 'Home' ? 0 : buttons.length - 1].dataset.id || '', true);
                }
                return;
            }
            if (event.key === 'Enter' && dropdownOpen && activeCategoryId) {
                event.preventDefault();
                chooseActiveCategory();
                return;
            }
        });
        topicMenuButton.addEventListener('click', function (event) {
            event.preventDefault();
            event.stopPropagation();
            toggleDropdown();
        });
        topicDropdown.addEventListener('mousedown', function (event) {
            event.preventDefault();
        });
        topicDropdown.addEventListener('click', function (event) {
            const button = event.target.closest ? event.target.closest('.dashboard-select-option') : null;
            if (!button) {
                return;
            }
            chooseCategory(categoryById(button.dataset.id || ''));
        });
        document.addEventListener('mousedown', function (event) {
            if (!dropdownOpen || topicCombo.contains(event.target) || topicDropdown.contains(event.target)) {
                return;
            }
            closeDropdown();
        }, true);
        document.addEventListener('scroll', positionDropdown, true);
        window.addEventListener('resize', positionDropdown);
        cancelButton.addEventListener('click', function () {
            chrome.webview.postMessage('cancel');
        });
        document.addEventListener('keydown', function (event) {
            if (event.key !== 'Escape' || event.isComposing || event.repeat) return;
            event.preventDefault();
            if (dropdownOpen) closeDropdown();
            else cancelButton.click();
        }, true);
        chrome.webview.addEventListener('message', ({data}) => {
            if (data === 'focus-setup' && document.activeElement === document.body) window.TypeMateFocusSetup();
            if (data === 'topic-error') window.TypeMateShowTopicError();
            if (typeof data?.preview === 'string') document.querySelector('.media-preview').innerHTML = data.preview;
        });
        showTopic(!!topicInput.value.trim());
        window.TypeMateFocusSetup();
        )"
        return UiWebView.InlineCompletionScript() . StrReplace(script, "__CATEGORIES__", categoriesJson)
            . UiWebView.ObserveDialogHeightScript()
    }

    static NormalizeTopic(value) {
        value := Trim(value)
        value := RegExReplace(value, "\s+", " ")
        return Trim(value)
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
        return root || hwnd
    }

    static InstallEscHotkey(hwnd, state) {
        if !hwnd
            return ""

        handler := ObjBindMethod(this, "ResolveIfDialogActive", hwnd, state, "cancel")
        try {
            HotIf (*) => NameInputDialog.IsDialogHotkeyScope(hwnd)
            Hotkey("~Esc", handler, "On")
            HotIf
            return handler
        } catch {
            return ""
        }
    }

    static UninstallEscHotkey(hwnd, handler) {
        if !hwnd || !IsObject(handler)
            return

        try {
            HotIf (*) => NameInputDialog.IsDialogHotkeyScope(hwnd)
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
