class TranscriptionSetupDialog {
    static promptActive := false

    static Prompt(fileName := "", defaults := "", sourcePath := "", contextNote := "") {
        if this.promptActive
            return ""

        this.promptActive := true
        try return this.WebViewPrompt(fileName, defaults, sourcePath, contextNote)
        finally this.promptActive := false
    }

    static WebViewPrompt(fileName := "", defaults := "", sourcePath := "", contextNote := "") {
        if !this.CanUseWebView()
            return this.FallbackPrompt(defaults)

        state := {
            result: "",
            topic: "",
            enhanceAudioEnabled: PipelineSettings.IsEnhanceAudioEnabled(),
            layoutBottom: 0,
            layoutInner: 0,
            layoutSeq: 0,
            revealed: false
        }
        dialog := ""
        dialogHwnd := 0
        preview := { uri: "", path: "" }
        try {
            referenceHwnd := 0
            try referenceHwnd := Dashboard.WindowHwnd()
            if !referenceHwnd
                referenceHwnd := WinExist("A")
            topic := IsObject(defaults) && defaults.HasOwnProp("topic") ? defaults.topic : ""
            WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
            preview := this.BuildVideoPreview(sourcePath)
            environment := 0
            if Dashboard.HasWindow()
                try environment := Dashboard.window.Environment
            dialog := WebViewToo(
                this.Html(fileName, topic, preview.uri, contextNote, state.enhanceAudioEnabled),
                "",
                this.Script(this.TopicCategoriesJson()),
                false, environment, 4500)
            try dialog.DefaultBackgroundColor := "111318"
            dialog.Opt("-DPIScale +AlwaysOnTop +SysMenu +Caption -ToolWindow -MinimizeBox -MaximizeBox -Resize +Border")
            dialog.Gui.Title := this.WindowTitle(contextNote)
            dialog.WebMessageReceived(ObjBindMethod(this, "OnMessage", state, dialog))
            dialog.Gui.OnEvent("Close", (*) => this.Resolve(state, "cancel"), 1)
            dialogHwnd := dialog.Hwnd

            NameInputDialog.ApplyWindowChrome(dialog.Hwnd)
            metrics := this.LayoutMetrics(preview.uri)
            if !NameInputDialog.ShowPrepared(dialog, metrics.windowWidth, metrics.windowHeight, referenceHwnd, state,
                () => this.ApplyLayoutFromState(dialog, state, referenceHwnd)) {
                if (state.result != "")
                    return ""
                return this.FallbackPrompt(defaults)
            }
            lastSeq := state.layoutSeq
            while (state.result = "" && IsObject(dialog)) {
                if (state.layoutSeq != lastSeq) {
                    lastSeq := state.layoutSeq
                    this.ApplyLayoutFromState(dialog, state, referenceHwnd)
                }
                Sleep(25)
            }

            if (state.result != "start")
                return ""

            return this.SetupResult(state.topic, state.enhanceAudioEnabled)
        } catch as err {
            AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.WebViewPrompt", err))
            return this.FallbackPrompt(defaults)
        } finally {
            try {
                if IsObject(dialog) {
                    try this.HideDialog(dialog)
                    this.DestroyDialog(dialog)
                }
            }
            this.DeletePreview(preview)
        }
    }

    static CanUseWebView() {
        try return WebView2Runtime.IsInstalled() && FileExist(AppPaths.WebView2LoaderDll())
        return false
    }

    static FallbackPrompt(defaults := "") {
        topic := IsObject(defaults) && defaults.HasOwnProp("topic") ? defaults.topic : ""
        enhanceAudioEnabled := PipelineSettings.IsEnhanceAudioEnabled()

        try {
            topicResult := InputBox("Введите тему беседы. Если темы нет, она будет добавлена.", "Настройка расшифровки", "w520 h160", topic)
            if (topicResult.Result = "Cancel")
                return ""
            topic := topicResult.Value
            if (this.NormalizeTopic(topic) = "") {
                ThemedDialog.Alert("Настройка расшифровки", "Укажите тему беседы.")
                return ""
            }

            category := this.ResolveTopicCategory(topic)
            if !IsObject(category) {
                ThemedDialog.Alert("Настройка расшифровки", "Не удалось добавить тему. Проверьте название и попробуйте ещё раз.")
                return ""
            }
            topic := category.name
        } catch {
            return ""
        }

        return this.SetupResult(topic, enhanceAudioEnabled)
    }

    static OnMessage(state, dialog, sender, args) {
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

        parts := StrSplit(message, "|")
        action := parts.Length >= 1 ? parts[1] : ""
        switch action {
            case "start":
                topic := parts.Length >= 2 ? this.UrlDecode(parts[2]) : ""
                if (state.result != "")
                    return
                category := ""
                try category := this.ResolveTopicCategory(topic)
                catch as err
                    AppErrorHandler.WriteLog(AppErrorHandler.FormatMessage("TranscriptionSetupDialog.ResolveTopicCategory", err))
                if !IsObject(category) {
                    try dialog.ExecuteScriptAsync("window.TypeMateShowTopicError()")
                    return
                }
                state.topic := category.name
                state.enhanceAudioEnabled := parts.Length < 3 || parts[3] != "0"
                state.result := "start"
            case "cancel":
                state.result := "cancel"
        }
    }

    static Resolve(state, result, *) {
        if IsObject(state) && state.result = ""
            state.result := result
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

    static BuildVideoPreview(sourcePath) {
        result := { uri: "", path: "" }
        if (sourcePath = "" || !FileExist(sourcePath) || !this.IsVideoPath(sourcePath))
            return result

        ffmpegPath := ""
        try ffmpegPath := MediaActions.FindFfmpeg()
        if (ffmpegPath = "" || !FileExist(ffmpegPath))
            return result

        previewDir := AppPaths.UserDataFile("previews")
        DirCreate(previewDir)
        previewPath := previewDir "\transcription-setup-" A_TickCount "-" Random(100000, 999999) ".jpg"
        if !this.ExtractVideoFrame(ffmpegPath, sourcePath, previewPath, true)
            this.ExtractVideoFrame(ffmpegPath, sourcePath, previewPath, false)

        if FileExist(previewPath) {
            try {
                if (FileGetSize(previewPath) > 800) {
                    dataUri := AppUtil.ImageDataUri(previewPath, "image/jpeg")
                    if (dataUri != "")
                        return { uri: dataUri, path: previewPath }
                }
            }
        }

        try FileDelete(previewPath)
        return result
    }

    static ExtractVideoFrame(ffmpegPath, sourcePath, previewPath, useSeek) {
        stdoutPath := previewPath ".out"
        stderrPath := previewPath ".log"
        filter := "scale=320:180:force_original_aspect_ratio=decrease,pad=320:180:(ow-iw)/2:(oh-ih)/2:color=0x0f1217"
        command := this.QuoteArg(ffmpegPath) " -nostdin -hide_banner -loglevel error -y "
        if useSeek
            command .= "-ss 00:00:02 "
        command .= "-i " this.QuoteArg(sourcePath) " -frames:v 1 -vf " this.QuoteArg(filter) " -q:v 4 " this.QuoteArg(previewPath)

        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, AppPaths.UserDataDir(), stdoutPath, stderrPath, 4000)
            try FileDelete(stdoutPath)
            try FileDelete(stderrPath)
            return exitCode = 0 && FileExist(previewPath)
        } catch {
            try FileDelete(stdoutPath)
            try FileDelete(stderrPath)
            return false
        }
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static IsVideoPath(path) {
        SplitPath(path, , , &ext)
        return RegExMatch(ext, "i)^(avi|m4v|mkv|mov|mp4|mpeg|mpg|webm)$")
    }

    static DeletePreview(preview) {
        if IsObject(preview) && preview.HasOwnProp("path") && preview.path != ""
            try FileDelete(preview.path)
    }

    static LayoutMetrics(previewUri := "") {
        hasPreview := Trim(previewUri) != ""
        contentWidth := 480
        contentHeight := hasPreview ? 252 : 224
        dialogPadding := 40 ; var(--dialog-padding) * 2
        return {
            contentWidth: contentWidth,
            contentHeight: contentHeight,
            windowWidth: contentWidth + dialogPadding,
            windowHeight: contentHeight
        }
    }

    static ApplyLayoutFromState(dialog, state, referenceHwnd := 0) {
        anchor := IsObject(state) && state.HasOwnProp("revealed") && state.revealed
            ? "center"
            : "preserve"
        return NameInputDialog.ApplyMeasuredWebViewLayout(dialog, state, referenceHwnd, anchor)
    }

    static WindowTitle(contextNote := "") {
        if Trim(contextNote) != ""
            return "Новый медиафайл для авторасшифровки"
        return "Добавление записи"
    }

    static Html(fileName, topic, previewUri := "", contextNote := "", enhanceAudioEnabled := true) {
        previewHtml := previewUri != ""
            ? "<div class='media-preview'><img src='" this.HtmlEscape(previewUri) "' alt='Превью видео'></div>"
            : ""
        isAutoDetect := Trim(contextNote) != ""
        fileLabel := isAutoDetect ? "Обнаруженный файл" : "Файл для расшифровки"
        setupClass := previewUri != "" ? "setup-dialog setup-dialog--with-preview" : "setup-dialog"
        html := "
        (
        <style>
            __DIALOG_TOKENS__
            :root {
                --control-height: 34px;
            }
            html, body {
                margin: 0;
                height: auto;
                min-height: 0;
                overflow: hidden;
            }
            main {
                width: 100%;
                height: fit-content;
                max-height: fit-content;
                min-height: 0;
                padding: var(--dialog-padding);
                display: block;
                overflow: hidden;
                box-sizing: border-box;
            }
            .setup-dialog {
                display: grid;
                grid-template-columns: minmax(0, 1fr);
                gap: var(--space-2);
                width: 100%;
                min-width: 0;
            }
            .setup-title {
                margin: 0;
                font: 600 18px/1.25 Segoe UI, system-ui, sans-serif;
                color: var(--text);
            }
            form {
                display: grid;
                gap: var(--space-2);
                align-content: start;
                width: 100%;
                min-width: 0;
                box-sizing: border-box;
            }
            .setup-hero,
            form > .topic-field,
            form > .enhance-audio-row,
            form > .dialog-actions {
                width: 100%;
                min-width: 0;
            }
            .setup-hero {
                display: grid;
                gap: var(--space-2);
                min-width: 0;
            }
            .setup-dialog--with-preview .setup-hero {
                grid-template-columns: minmax(0, 1fr) 112px;
                align-items: stretch;
            }
            .file-detected {
                display: grid;
                gap: 2px;
                width: 100%;
                min-width: 0;
                box-sizing: border-box;
                padding: 8px 10px;
                border: 1px solid rgba(114, 224, 106, .42);
                border-radius: var(--radius-control);
                background: linear-gradient(180deg, rgba(114, 224, 106, .12), rgba(114, 224, 106, .04)), rgba(15, 19, 26, .78);
                box-shadow: inset 0 1px 0 rgba(114, 224, 106, .08);
            }
            .setup-dialog:not(.setup-dialog--with-preview) .file-detected {
                grid-template-columns: auto minmax(0, 1fr);
                grid-template-rows: auto;
                align-items: baseline;
                column-gap: 8px;
            }
            .setup-dialog--with-preview .file-detected {
                align-content: center;
                min-height: 63px;
            }
            .file-detected .file-label {
                color: var(--accent-text);
                font-size: 11px;
                font-weight: 700;
                letter-spacing: 0;
                line-height: 1.2;
                text-transform: none;
            }
            .setup-dialog:not(.setup-dialog--with-preview) .file-detected .file-label {
                grid-column: 1;
                grid-row: 1;
            }
            .file-detected .file-name {
                margin: 0;
                overflow: hidden;
                color: var(--text);
                font-size: 14px;
                font-weight: 600;
                line-height: 1.3;
                text-overflow: ellipsis;
                white-space: nowrap;
            }
            .setup-dialog:not(.setup-dialog--with-preview) .file-detected .file-name {
                grid-column: 2;
                grid-row: 1;
            }
            .media-preview {
                width: 100%;
                aspect-ratio: 16 / 9;
                overflow: hidden;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background: var(--surface-input);
                box-shadow: inset 0 1px 0 rgba(255, 255, 255, .035);
            }
            .media-preview img {
                width: 100%;
                height: 100%;
                display: block;
                object-fit: cover;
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
            .dialog-actions {
                display: flex;
                gap: var(--space-2);
                align-items: stretch;
                justify-content: flex-end;
                min-width: 0;
                width: 100%;
                padding-top: 2px;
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
            button.secondary.danger {
                border-color: var(--danger-border);
                color: var(--danger-text);
            }
            button.secondary.danger:not(:disabled):hover,
            button.secondary.danger:not(:disabled):focus {
                border-color: var(--danger-border);
                color: var(--danger-text);
                background: rgba(255, 107, 107, .08);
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
            .enhance-audio-row {
                display: grid;
                grid-template-columns: minmax(0, 1fr) auto;
                gap: var(--space-2);
                align-items: center;
                width: 100%;
                min-width: 0;
                padding: 8px 10px;
                border: 1px solid var(--line);
                border-radius: var(--radius-control);
                background: var(--surface-input);
                cursor: pointer;
                box-sizing: border-box;
            }
            .enhance-audio-row:focus-within {
                border-color: var(--accent);
                background: var(--surface-hover);
                box-shadow: var(--focus-ring);
            }
            .enhance-audio-copy {
                display: grid;
                gap: 1px;
                min-width: 0;
            }
            .enhance-audio-title {
                color: var(--text);
                font: 600 12px/16px Segoe UI, system-ui, sans-serif;
            }
            .enhance-audio-hint {
                color: var(--hint);
                font: 11px/14px Segoe UI, system-ui, sans-serif;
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
            <div class='__SETUP_CLASS__'>
                <h1 class='setup-title'>Укажите тему беседы</h1>
                <form id='form'>
                <div class='setup-hero'>
                    <div class='file-detected'>
                        <span class='file-label'>__FILE_LABEL__</span>
                        <div class='file-name' title='__FILE_NAME__'>__FILE_NAME__</div>
                    </div>
                    __PREVIEW_HTML__
                </div>
                <div class='topic-field'>
                    <span class='field-label-row'>
                        <label for='topicInput'>Тема беседы</label>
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
                <label class='enhance-audio-row' for='enhanceAudioToggle'>
                    <span class='enhance-audio-copy'>
                        <span class='enhance-audio-title' id='enhanceAudioLabel'>Убрать фоновый шум</span>
                        <span class='enhance-audio-hint' id='enhanceAudioHint'>Подходит для записей с заметным фоном. Обработанный звук сохраняется отдельной дорожкой.</span>
                    </span>
                    <span class='feature-switch'>
                        <input class='feature-toggle' id='enhanceAudioToggle' type='checkbox' aria-labelledby='enhanceAudioLabel' aria-describedby='enhanceAudioHint'__ENHANCE_AUDIO_CHECKED__>
                        <span class='feature-switch-track' aria-hidden='true'><span class='feature-switch-thumb'></span></span>
                    </span>
                </label>
                <div class='dashboard-select-layer' id='topicDropdown' role='listbox' aria-label='Темы беседы'></div>
                <div class='dialog-actions'>
                    <button class='primary' id='startButton' form='form' type='submit' disabled>Продолжить</button>
                    <button class='secondary danger' id='cancelButton' type='button'>Отмена</button>
                </div>
            </form>
            </div>
        </main>
        )"
        html := StrReplace(html, "__SETUP_CLASS__", setupClass)
        html := StrReplace(html, "__FILE_NAME__", this.HtmlEscape(fileName != "" ? fileName : "Медиафайл"))
        html := StrReplace(html, "__FILE_LABEL__", this.HtmlEscape(fileLabel))
        html := StrReplace(html, "__TOPIC__", this.HtmlEscape(topic))
        html := StrReplace(html, "__PREVIEW_HTML__", previewHtml)
        html := StrReplace(html, "__ENHANCE_AUDIO_CHECKED__", enhanceAudioEnabled ? " checked" : "")
        html := StrReplace(html, "__DIALOG_TOKENS__", ThemedDialog.WebViewDesignTokensCss())
        return html
    }

    static Script(categoriesJson) {
        script := "
        (
        const categories = __CATEGORIES__;
        const form = document.getElementById('form');
        const topicInput = document.getElementById('topicInput');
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
            startButton.disabled = !topic;

            validationMessage.classList.remove('is-error', 'is-new');
            if (!topic) {
                validationMessage.textContent = 'Укажите тему';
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

        form.addEventListener('submit', function (event) {
            event.preventDefault();
            if (startButton.disabled) return;
            const category = exactCategory();
            const topic = topicInput.value.trim();
            if (!topic) {
                syncInputState();
                topicInput.focus();
                return;
            }
            startButton.disabled = true;
            chrome.webview.postMessage('start|' + encodeURIComponent(category ? category.name : topic) + '|' + (enhanceAudioToggle.checked ? '1' : '0'));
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
            if (event.key === 'Escape' && dropdownOpen) {
                event.preventDefault();
                closeDropdown();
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
            if (event.key === 'Escape' && dropdownOpen) {
                event.preventDefault();
                closeDropdown();
            }
        }, true);
        syncInputState();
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
        requestAnimationFrame(function () {
            topicInput.focus();
            topicInput.select();
            scheduleLayoutReport();
        });
        )"
        return UiWebView.InlineCompletionScript() . StrReplace(script, "__CATEGORIES__", categoriesJson)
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

    static HideDialog(dialog) {
        if !IsObject(dialog)
            return

        try hwnd := dialog.Hwnd
        catch
            hwnd := 0

        if hwnd && DllCall("IsWindow", "Ptr", hwnd) {
            try DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", -32000, "Int", -32000, "Int", 0, "Int", 0, "UInt", 0x1 | 0x4 | 0x10 | 0x80)
            try DllCall("ShowWindow", "Ptr", hwnd, "Int", 0)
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
