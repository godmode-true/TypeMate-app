class DashboardBridge {
    static pendingNamesConfirmJson := ""
    static dashboardActionPending := false
    static dashboardActionName := ""
    static dashboardActionArg := ""
    static dashboardActionCallback := ""
    static dashboardActionWatchdogCallback := ""
    static dashboardActionStartedTick := 0
    static dashboardActionGeneration := 0
    static userConfigBusy := false
    static dashboardActionTimeoutMs := 10000

    static OnWebMessage(sender, args) {
        message := ""
        try {
            message := args.TryGetWebMessageAsString()
            parts := StrSplit(message, "|", , 4)
            kind := parts.Length >= 1 ? parts[1] : ""
            switch kind {
                case "set":
                    if (parts.Length = 3)
                        HotstringSettings.SetEnabled(parts[2], parts[3] = "1")
                case "hotstring":
                    if (parts.Length >= 3)
                        DashboardBridge.HandleHotstringMessage(StrSplit(message, "|"))
                case "userConfig":
                    if (parts.Length = 3 && (parts[2] = "import" || parts[2] = "export"))
                        SetTimer(ObjBindMethod(this, "HandleUserConfig", parts[2], parts[3]), -1)
                case "setting":
                    if (parts.Length = 3) {
                        if (JobManager.PunctuationCommaRuleIdFromSettingId(parts[2]) != "")
                            DashboardBridge.PostSettingsActionResult(JobManager.SetPunctuationCommaRuleEnabled(
                                JobManager.PunctuationCommaRuleIdFromSettingId(parts[2]), parts[3] = "1"), false)
                        else
                            DashboardBridge.HandleSettingMessage(parts[2], parts[3])
                    }
                case "settingNumber":
                    if (parts.Length = 3)
                        DashboardBridge.HandleSettingNumberMessage(parts[2], parts[3])
                case "settingText":
                    if (parts.Length = 3)
                        DashboardBridge.HandleSettingTextMessage(parts[2], Dashboard.UrlDecode(parts[3]))
                case "vscodeSetting":
                    if (parts.Length = 3)
                        DashboardBridge.HandleVSCodeSettingMessage(parts[2], parts[3])
                case "vscodeSettingNumber":
                    if (parts.Length = 3)
                        DashboardBridge.HandleVSCodeSettingNumberMessage(parts[2], parts[3])
                case "vscodeSettingText":
                    if (parts.Length = 3)
                        DashboardBridge.HandleVSCodeSettingTextMessage(parts[2], parts[3])
                case "vscodeAction":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleVSCodeActionMessage(parts.Length >= 3 ? parts[2] : "")
                case "spellingReplacement":
                    DashboardBridge.HandleSpellingReplacementMessage(StrSplit(message, "|"))
                case "feature":
                    if (parts.Length = 3)
                        DashboardBridge.HandleFeatureMessage(parts[2], parts[3])
                case "action":
                    if (parts.Length >= 2) {
                        ; The file chooser and setup WebView must run after this COM callback returns.
                        if (parts[2] = "newJobFromFile")
                            Critical("On")
                        DashboardBridge.HandleActionMessage(parts[2], parts.Length >= 3 ? parts[3] : "")
                    }
                case "transcriptStyle":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleTranscriptStyleMessage(StrSplit(message, "|"))
                case "transcriptFiller":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleTranscriptFillerMessage(StrSplit(message, "|"))
                case "transcriptAutocorrect":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleTranscriptAutocorrectMessage(StrSplit(message, "|"))
                case "subtitleCorrection":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleSubtitleCorrectionMessage(StrSplit(message, "|"))
                case "names":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleNamesMessage(parts)
                case "hotkey":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleHotkeyMessage(parts)
                case "dashboard":
                    if (parts.Length >= 2)
                        DashboardBridge.HandleDashboardMessage(parts)
            }
        } catch as err {
            DashboardBridge.HandleWebMessageError(message, err)
        }
    }

    static HandleDashboardMessage(parts) {
        action := parts.Length >= 2 ? parts[2] : ""
        token := parts.Length >= 3 ? parts[3] : ""
        switch action {
            case "hide":
                Dashboard.Hide(true)
            case "initialJobs":
                if Dashboard.AwaitingDocument(token)
                    Dashboard.QueueJobSummaryRefresh()
            case "ready":
                Dashboard.CompleteDocumentBoot(token)
                AppUpdate.PostState()
                this.PostUserConfigState()
            case "typeMateUpdate":
                if AppUpdate.IsManaged()
                    SetTimer(() => AppUpdate.OnAction(), -1)
                else
                    Run("https://github.com/godmode-true/TypeMate-app/releases/latest")
            case "brandNames":
                HotstringBrandSuggestions.PostDictionary(Dashboard.window)
            case "dependencies":
                SetTimer(() => DashboardBridge.PostSettingsActionResult({
                    ok: true,
                    message: "",
                    dependencyStatuses: Dashboard.DependencyStatuses()
                }, false), -1)
        }
    }

    static HandleUserConfig(action, encodedQuery) {
        if this.userConfigBusy {
            this.PostUserConfigState()
            return
        }
        this.userConfigBusy := true
        this.PostUserConfigState()
        message := ""
        ok := false
        try {
            result := action = "import" ? UserConfig.ImportFromFile() : UserConfig.ExportToFile()
            if !result.HasOwnProp("canceled") || !result.canceled {
                message := result.message
                ok := result.ok
                if (ok && action = "import")
                    this.PostHotstringEditorResult(HotstringEditor.DashboardJson(encodedQuery, true, "", "userConfig"))
            }
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.HandleUserConfig", err)
            message := "Не удалось обработать конфиг."
            ok := false
        } finally {
            this.userConfigBusy := false
            this.PostUserConfigState(message, ok)
        }
    }

    static PostUserConfigState(message := "", ok := true) {
        if !Dashboard.HasWindow()
            return
        json := '{"type":"userConfigState","busy":' (this.userConfigBusy ? "true" : "false")
            . ',"ok":' (ok ? "true" : "false") ',"message":"' Dashboard.JsonEscape(message) '"}'
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static HandleFeatureMessage(id, value) {
        enabled := value = "1"

        switch id {
            case "hotstrings":
                enabled := HotstringSettings.SetFeatureEnabled(enabled)
                DashboardBridge.PostFeatureChanged("hotstrings", enabled)
            case "names":
                enabled := NamesManager.SetFeatureEnabled(enabled)
                DashboardBridge.PostFeatureChanged("names", enabled)
        }
    }

    static HandleWebMessageError(message, err) {
        AppErrorHandler.Report("DashboardBridge.OnWebMessage", err)

        parts := StrSplit(message, "|")
        if (parts.Length >= 3 && parts[1] = "hotstring") {
            action := parts[2]
            if (DashboardBridge.IsHotstringDashboardAction(action)) {
                encodedQuery := DashboardBridge.HotstringDashboardQueryFromParts(parts, action)
                DashboardBridge.PostHotstringEditorResult(HotstringEditor.DashboardJson(encodedQuery, false,
                    "Не удалось обновить сокращения: " err.Message))
                return
            }

            if (action = "create") {
                DashboardBridge.PostHotstringEditorResult(HotstringEditor.CategoryCreatedJson(false,
                    "Не удалось создать категорию: " err.Message))
                return
            }

            if (action = "archiveCategory" || action = "restoreCategory" || action = "deleteArchivedCategory") {
                DashboardBridge.PostHotstringEditorResult(HotstringEditor.DashboardJson("", false,
                    "Не удалось обновить категории: " err.Message))
                return
            }

            if (DashboardBridge.IsHotstringCategoryAction(action)) {
                categoryId := parts.Length >= 3 ? parts[3] : ""
                DashboardBridge.PostHotstringEditorResult(HotstringEditor.CategoryJson(categoryId, false, "Не удалось сохранить: " err
                    .Message))
            }
        }
    }

    static HandleHotstringMessage(parts) {
        if (parts.Length < 3)
            return

        action := parts[2]
        if (!HotstringSettings.IsFeatureEnabled() && action != "dashboard") {
            DashboardBridge.PostHotstringEditorResult(DashboardBridge.DisabledHotstringMessageJson(action, parts))
            return
        }

        if (action = "create") {
            if (parts.Length < 3)
                json := HotstringEditor.CategoryCreatedJson(false, "Введите название категории.")
            else
                json := HotstringEditor.CreateCategory(parts[3], parts.Length >= 4 ? parts[4] : "")

            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "archiveCategory") {
            if (parts.Length < 3)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для архивации.")
            else
                json := HotstringEditor.ArchiveCategory(parts[3], parts.Length >= 4 ? parts[4] : "")

            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "restoreCategory") {
            if (parts.Length < 3)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для восстановления.")
            else
                json := HotstringEditor.RestoreCategory(parts[3], parts.Length >= 4 ? parts[4] : "")

            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "deleteArchivedCategory") {
            if (parts.Length < 3)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для удаления.")
            else
                json := HotstringEditor.DeleteArchivedCategory(parts[3], parts.Length >= 4 ? parts[4] : "")

            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "dashboard") {
            json := HotstringEditor.DashboardJson(parts.Length >= 3 ? parts[3] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "addDashboard") {
            if (parts.Length < 7)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для добавления.")
            else
                json := HotstringEditor.AddDashboardEntry(parts[3], parts[4], parts[5], parts[6], parts.Length >= 8 ?
                    parts[7] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "addDashboardWithCategory") {
            if (parts.Length < 8)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для добавления.")
            else
                json := HotstringEditor.CreateCategoryAndAddEntry(parts[3], parts[4], parts[5], parts[6], parts[7],
                    parts.Length >= 9 ? parts[8] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "updateDashboard") {
            if (parts.Length < 8)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для изменения.")
            else
                json := HotstringEditor.UpdateDashboardEntry(parts[3], parts[4], parts[5], parts[6], parts[7], parts.Length >=
                    9 ? parts[8] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "moveDashboard") {
            if (parts.Length < 9)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для переноса.")
            else
                json := HotstringEditor.MoveDashboardEntry(parts[3], parts[4], parts[5], parts[6], parts[7], parts[8],
                    parts.Length >= 10 ? parts[9] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "deleteDashboard") {
            if (parts.Length < 4)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для удаления.")
            else
                json := HotstringEditor.DeleteDashboardEntry(parts[3], parts[4], parts.Length >= 5 ? parts[5] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "syncDashboard") {
            if (parts.Length < 8)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для изменения.")
            else
                json := HotstringEditor.SyncDashboardGroup(parts[3], parts[4], parts[5], parts[6], parts[7], parts.Length >= 9 ?
                    parts[8] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "deleteDashboardGroup") {
            if (parts.Length < 4)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для удаления.")
            else
                json := HotstringEditor.DeleteDashboardGroup(parts[3], parts[4], parts.Length >= 5 ? parts[5] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        if (action = "moveDashboardGroup") {
            if (parts.Length < 9)
                json := HotstringEditor.DashboardJson("", false, "Не хватает данных для переноса.")
            else
                json := HotstringEditor.MoveDashboardGroup(parts[3], parts[4], parts[5], parts[6], parts[7], parts[8],
                    parts.Length >= 10 ? parts[9] : "")
            DashboardBridge.PostHotstringEditorResult(json)
            return
        }

        categoryId := parts.Length >= 3 ? parts[3] : ""

        switch action {
            case "list":
                json := HotstringEditor.CategoryJson(categoryId)
            case "add":
                if (parts.Length < 6)
                    json := HotstringEditor.CategoryJson(categoryId, false, "Не хватает данных для добавления.")
                else
                    json := HotstringEditor.AddEntry(categoryId, parts[4], parts[5], parts[6])
            case "update":
                if (parts.Length < 7)
                    json := HotstringEditor.CategoryJson(categoryId, false, "Не хватает данных для изменения.")
                else
                    json := HotstringEditor.UpdateEntry(categoryId, parts[4], parts[5], parts[6], parts[7])
            case "delete":
                if (parts.Length < 4)
                    json := HotstringEditor.CategoryJson(categoryId, false, "Не хватает данных для удаления.")
                else
                    json := HotstringEditor.DeleteEntry(categoryId, parts[4])
            case "sync":
                if (parts.Length < 7)
                    json := HotstringEditor.CategoryJson(categoryId, false, "Не хватает данных для изменения.")
                else
                    json := HotstringEditor.SyncGroup(categoryId, parts[4], parts[5], parts[6], parts[7])
            case "deleteGroup":
                if (parts.Length < 4)
                    json := HotstringEditor.CategoryJson(categoryId, false, "Не хватает данных для удаления.")
                else
                    json := HotstringEditor.DeleteGroup(categoryId, parts[4])
            default:
                json := HotstringEditor.CategoryJson(categoryId, false, "Неизвестное действие.")
        }

        DashboardBridge.PostHotstringEditorResult(json)
    }

    static IsHotstringDashboardAction(action) {
        return action = "dashboard"
            || action = "addDashboard"
            || action = "addDashboardWithCategory"
            || action = "updateDashboard"
            || action = "moveDashboard"
            || action = "deleteDashboard"
            || action = "syncDashboard"
            || action = "deleteDashboardGroup"
            || action = "moveDashboardGroup"
    }

    static IsHotstringCategoryAction(action) {
        return action = "list"
            || action = "add"
            || action = "update"
            || action = "delete"
            || action = "sync"
            || action = "deleteGroup"
    }

    static HotstringDashboardQueryFromParts(parts, action) {
        if (action = "archiveCategory" || action = "restoreCategory" || action = "deleteArchivedCategory")
            return parts.Length >= 4 ? parts[4] : ""
        if (action = "dashboard")
            return parts.Length >= 3 ? parts[3] : ""
        if (action = "addDashboard")
            return parts.Length >= 8 ? parts[7] : ""
        if (action = "addDashboardWithCategory")
            return parts.Length >= 9 ? parts[8] : ""
        if (action = "updateDashboard")
            return parts.Length >= 9 ? parts[8] : ""
        if (action = "moveDashboard")
            return parts.Length >= 10 ? parts[9] : ""
        if (action = "deleteDashboard")
            return parts.Length >= 5 ? parts[5] : ""
        if (action = "syncDashboard")
            return parts.Length >= 9 ? parts[8] : ""
        if (action = "deleteDashboardGroup")
            return parts.Length >= 5 ? parts[5] : ""
        if (action = "moveDashboardGroup")
            return parts.Length >= 10 ? parts[9] : ""
        return ""
    }

    static DisabledHotstringMessageJson(action, parts) {
        message := "Раздел «Сокращения» выключен."

        if (action = "create")
            return HotstringEditor.CategoryCreatedJson(false, message)

        if (DashboardBridge.IsHotstringCategoryAction(action)) {
            categoryId := parts.Length >= 3 ? parts[3] : ""
            return HotstringEditor.CategoryJson(categoryId, false, message)
        }

        return HotstringEditor.DashboardJson(DashboardBridge.HotstringDashboardQueryFromParts(parts, action), false, message)
    }

    static HandleSettingMessage(id, value) {
        enabled := value = "1"

        switch id {
            case "workflowTipsEnabled":
                try WorkflowTips.SetEnabled(enabled)
                catch as err
                    AppErrorHandler.Report("DashboardBridge.SetWorkflowTipsEnabled", err)
                DashboardBridge.PostSettingChanged(id, WorkflowTips.Enabled() ? "1" : "0")
            case "autoStartWithWindows":
                StartupSettings.SetEnabled(enabled)
            case "dashboardOpenOnActiveMonitor":
                DashboardWindowSettings.SetOpenOnActiveMonitorEnabled(enabled)
            case "taskSoundsEnabled":
                DashboardBridge.PostSettingChanged(id, NotificationSettings.SetTaskSoundsEnabled(enabled) ? "1" : "0")
            case "vlcLayoutWithVscode":
                VlcBehaviorSettings.SetLayoutWithVscodeEnabled(enabled)
                AppController.ApplyVlcBehaviorSettings()
            case "vlcAutoSwitchEnhancedPlayback":
                VlcBehaviorSettings.SetAutoSwitchEnhancedPlaybackEnabled(enabled)
            case "pipelineEnhanceAudio":
                PipelineSettings.SetEnhanceAudioEnabled(enabled)
            case "mediaWatcherEnabled":
                MediaFolderWatcher.SetEnabled(enabled)
        }
    }

    static HandleSettingNumberMessage(id, value) {
        switch id {
            case "notificationDurationSeconds":
                seconds := NotificationSettings.SetDurationSeconds(value)
                DashboardBridge.PostSettingChanged(id, String(seconds))
            case "vlcPauseBackstepSeconds":
                seconds := VlcBehaviorSettings.SetPauseBackstepSeconds(value)
                DashboardBridge.PostSettingChanged(id, VlcBehaviorSettings.FormatSeconds(seconds))
            case "vlcLayoutTopOffset":
                offset := VlcBehaviorSettings.SetLayoutTopOffset(value)
                DashboardBridge.PostSettingChanged(id, String(offset))
                AppController.ApplyVlcBehaviorSettings()
            case "vlcLayoutWidthPercent":
                percent := VlcBehaviorSettings.SetLayoutWidthPercent(value)
                DashboardBridge.PostSettingChanged(id, VlcBehaviorSettings.FormatPercent(percent))
                AppController.ApplyVlcBehaviorSettings()
            case "vlcLayoutHeightPercent":
                percent := VlcBehaviorSettings.SetLayoutHeightPercent(value)
                DashboardBridge.PostSettingChanged(id, VlcBehaviorSettings.FormatPercent(percent))
                AppController.ApplyVlcBehaviorSettings()
        }
    }

    static HandleSettingTextMessage(id, value) {
        switch id {
            case "notificationCorner":
                corner := NotificationSettings.SetCorner(value)
                DashboardBridge.PostSettingChanged(id, corner)
                try NotificationCenter.Show("Положение уведомлений изменено", Dashboard.NotificationCornerLabel(corner),
                "success")
        }
    }

    static HandleVSCodeSettingMessage(id, value) {
        enabled := value = "1"
        result := VSCodeExtensionSettings.SetBool(id, enabled)
        result.id := id
        result.value := enabled ? "1" : "0"
        DashboardBridge.PostVSCodeSettingsResult(result)
    }

    static HandleVSCodeSettingNumberMessage(id, value) {
        result := VSCodeExtensionSettings.SetNumber(id, value)
        result.id := id
        DashboardBridge.PostVSCodeSettingsResult(result)
    }

    static HandleVSCodeSettingTextMessage(id, value) {
        result := VSCodeExtensionSettings.SetText(id, Dashboard.UrlDecode(value))
        result.id := id
        DashboardBridge.PostVSCodeSettingsResult(result)
    }

    static HandleVSCodeActionMessage(action) {
        switch action {
            case "sync":
                result := VSCodeExtensionSettings.SyncToProfiles()
            default:
                return
        }

        DashboardBridge.PostVSCodeSettingsResult(result)
    }

    static HandleSpellingReplacementMessage(parts) {
        result := { ok: true, message: "" }
        if (parts.Length = 5 && (parts[2] = "save" || parts[2] = "delete")) {
            try result := SpellingReplacementManager.Change(parts[2], Dashboard.UrlDecode(parts[3]),
                Dashboard.UrlDecode(parts[4]), Dashboard.UrlDecode(parts[5]))
            catch as err {
                AppErrorHandler.Report("DashboardBridge.HandleSpellingReplacementMessage", err)
                result := { ok: false, message: "Не удалось изменить автозамену. Повторите попытку." }
            }
        }
        rules := "["
        for rule in SpellingReplacementManager.List()
            rules .= (A_Index > 1 ? "," : "") '{"original":"' AppUtil.JsonEscape(rule.original)
                . '","replacement":"' AppUtil.JsonEscape(rule.replacement) '"}'
        json := '{"type":"spellingReplacements","ok":' (result.ok ? "true" : "false")
            . ',"message":"' AppUtil.JsonEscape(result.message) '","rules":' rules ']}'
        Dashboard.window.PostWebMessageAsJson(json)
    }

    static HandleTranscriptStyleMessage(parts) {
        if (parts.Length < 2)
            return

        action := parts[2]
        switch action {
            case "add":
                if (parts.Length < 4)
                    result := JobManager.TranscriptStyleResult(false,
                        "Введите распознанное и правильное написание.")
                else
                    result := JobManager.AddTranscriptStyleVariant(parts[3], parts[4])
            case "update":
                if (parts.Length < 6)
                    result := JobManager.TranscriptStyleResult(false, "Не хватает данных для сохранения правила.")
                else
                    result := JobManager.UpdateTranscriptStyleVariant(parts[3], parts[4], parts[5], parts[6])
            case "delete":
                if (parts.Length < 4)
                    result := JobManager.TranscriptStyleResult(false, "Не хватает данных для удаления правила.")
                else
                    result := JobManager.DeleteTranscriptStyleVariant(parts[3], parts[4])
            case "deleteCanonical":
                if (parts.Length < 3)
                    result := JobManager.TranscriptStyleResult(false, "Не удалось определить название.")
                else
                    result := JobManager.DeleteTranscriptStyleCanonicalVariants(parts[3])
            case "setAutomaticEnabled":
                if (parts.Length < 5)
                    result := JobManager.TranscriptStyleResult(false, "Не хватает данных для изменения варианта.")
                else
                    result := JobManager.SetTranscriptStyleAutomaticVariantEnabled(parts[3], parts[4], parts[5] = "1")
            case "list":
                result := JobManager.TranscriptStyleResult(true, "")
                result.transcriptStyleEntries := JobManager.TranscriptStyleDisplayRecords()
            default:
                result := JobManager.TranscriptStyleResult(false, "Неизвестное действие словаря названий.")
        }

        DashboardBridge.PostSettingsActionResult(result)
    }

    static HandleTranscriptFillerMessage(parts) {
        if (parts.Length < 2)
            return

        action := parts[2]
        switch action {
            case "add":
                result := parts.Length >= 3
                    ? JobManager.AddTranscriptFillerPhrase(parts[3], parts.Length >= 4 ? parts[4] : "m,s,t,w")
                    : JobManager.TranscriptFillerResult(false, "Введите фразу для очистки.")
            case "update":
                result := parts.Length >= 5
                    ? JobManager.UpdateTranscriptFillerPhrase(parts[3], parts[4], parts[5])
                    : parts.Length >= 4
                        ? JobManager.UpdateTranscriptFillerPhrase(parts[3], parts[4])
                        : JobManager.TranscriptFillerResult(false, "Не хватает данных для изменения фразы.")
            case "delete":
                result := parts.Length >= 3
                    ? JobManager.DeleteTranscriptFillerPhrase(parts[3])
                    : JobManager.TranscriptFillerResult(false, "Не хватает данных для удаления фразы.")
            case "list":
                result := JobManager.TranscriptFillerResult(true, "")
            default:
                result := JobManager.TranscriptFillerResult(false, "Неизвестное действие списка мусорных фраз.")
        }

        DashboardBridge.PostSettingsActionResult(result)
    }

    static HandleTranscriptAutocorrectMessage(parts) {
        if (parts.Length < 2)
            return

        action := parts[2]
        switch action {
            case "add":
                result := parts.Length >= 4
                    ? JobManager.AddTranscriptAutocorrectRule(parts[3], parts[4], parts.Length >= 5 ? parts[5] : "", true,
                        parts.Length >= 6 ? parts[6] : "")
                    : JobManager.TranscriptAutocorrectResult(false, "Введите слово и текст замены.")
            case "update":
                result := parts.Length >= 8
                    ? JobManager.UpdateTranscriptAutocorrectRule(parts[3], parts[4], parts[5], parts[6], parts[7],
                        parts[8])
                    : parts.Length >= 6
                        ? JobManager.UpdateTranscriptAutocorrectRule(parts[3], parts[4], parts[5], parts[6])
                        : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для изменения автоправки.")
            case "updateBatch":
                result := parts.Length >= 3
                    ? JobManager.UpdateTranscriptAutocorrectRulesBatch(parts[3])
                    : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для изменения строки словоформ.")
            case "delete":
                result := parts.Length >= 4
                    ? JobManager.DeleteTranscriptAutocorrectRule(parts[3], parts[4], parts.Length >= 5 ? parts[5] : "")
                    : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для удаления автоправки.")
            case "deleteGroup":
                result := parts.Length >= 3
                    ? JobManager.DeleteTranscriptAutocorrectGroup(parts[3])
                    : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для удаления группы.")
            case "setGroupTopics":
                result := parts.Length >= 3
                    ? JobManager.SetTranscriptAutocorrectGroupTopics(parts[3], parts.Length >= 4 ? parts[4] : "")
                    : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для тем группы.")
            case "setEntryTopics":
                result := parts.Length >= 5
                    ? JobManager.SetTranscriptAutocorrectEntryTopics(parts[3], parts[4], parts[5], parts.Length >= 6 ? parts[6] : "")
                    : JobManager.TranscriptAutocorrectResult(false, "Не хватает данных для тем автоправки.")
            case "resetSystem":
                result := JobManager.ResetTranscriptAutocorrectSystemRules()
            case "list":
                result := JobManager.TranscriptAutocorrectResult(true, "")
            default:
                result := JobManager.TranscriptAutocorrectResult(false, "Неизвестное действие списка автоправок.")
        }

        DashboardBridge.PostSettingsActionResult(result)
    }

    static HandleSubtitleCorrectionMessage(parts) {
        if !Dashboard.HasWindow()
            return
        records := []
        try {
            if (parts[2] = "approve" && parts.Length = 5) {
                result := SubtitleCorrectionSuggestions.Approve(parts[3], parts[4], parts[5])
                DashboardBridge.PostSettingsActionResult(result, false)
            } else if (parts[2] != "list") {
                return
            }
            for proposal in SubtitleCorrectionSuggestions.Read() {
                records.Push('{"documentKey":"' proposal.documentKey '","documentName":"' Dashboard.JsonEscape(proposal.documentName)
                    . '","source":"' Dashboard.JsonEscape(proposal.source) '","replacement":"' Dashboard.JsonEscape(proposal.replacement)
                    . '","count":' proposal.count '}')
            }
            json := '{"type":"subtitleCorrectionSuggestions","entries":[' AppUtil.JoinText(records, ",") ']}'
        } catch as err {
            try AppErrorHandler.Report("DashboardBridge.HandleSubtitleCorrectionMessage", err)
            json := '{"type":"subtitleCorrectionSuggestions","error":true}'
        }
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static HandleActionMessage(action, arg := "") {
        if (action = "newJobFromFile") {
            DashboardBridge.PostSettingsActionResult(DashboardBridge.ExecuteDashboardAction(action, arg), false)
            return
        }

        if (action = "refreshJobs") {
            DashboardBridge.PostJobSummary()
            return
        }

        ; Pause must pierce a long-running polishJobSubtitle: the deferred queue would
        ; otherwise answer «Дождитесь…» while EnsureServerRunning is still blocked.
        if (action = "pausePolishJob" && DashboardBridge.dashboardActionPending
            && DashboardBridge.IsLongRunningDashboardPolishAction(DashboardBridge.dashboardActionName)) {
            result := JobManager.PausePolishJob(arg)
            DashboardBridge.PostSettingsActionResult(result)
            if result.HasOwnProp("refreshJobs") && result.refreshJobs
                DashboardBridge.PostJobSummary()
            return
        }

        if DashboardBridge.IsDeferredDashboardAction(action) {
            result := DashboardBridge.QueueDashboardAction(action, arg)
            DashboardBridge.PostSettingsActionResult(result)
            return
        }

        result := DashboardBridge.ExecuteDashboardAction(action, arg)
        DashboardBridge.FinishDashboardActionResult(result, action)
    }

    static DeferredDashboardActionNames() {
        return [
            "stopJob", "restartJob", "resumeJob", "polishJobSubtitle", "pausePolishJob", "deleteJob",
            "mediaBlackVideo", "mediaCompressVlc", "mediaCleanAudio", "mediaCleanAudioMp4", "mediaCleanVideo",
            "stopActiveJob", "restartActiveJob", "polishActiveTranscript",
            "deleteActiveJob", "deleteAllJobs",
            "installWebView2", "installVlc", "chooseWatchFolder", "resetFactorySettings",
            "seekVlcSecond", "openErrorLog", "showPolishReview", "previewSubtitlePreparation"
        ]
    }

    static IsDeferredDashboardAction(action) {
        for name in DashboardBridge.DeferredDashboardActionNames()
            if (name = action)
                return true
        return false
    }

    static DeferredDashboardActionMessage(action) {
        switch action {
            case "restartJob", "restartActiveJob":
                return "Перезапускаю распознавание…"
            case "resumeJob":
                return "Продолжаю распознавание…"
            case "newJobFromFile":
                return "Открываю выбор медиафайла…"
            case "polishJobSubtitle", "polishActiveTranscript":
                ; Progress X/X lives on the card / sidebar — no redundant header banner.
                return ""
            case "pausePolishJob":
                return "Ставлю ИИ-проверку на паузу…"
            case "showPolishReview":
                return "Открываю правки ИИ…"
            case "previewSubtitlePreparation":
                return "Сравниваю субтитры с результатом подготовки…"
            case "stopJob", "stopActiveJob":
                return "Останавливаю задачу…"
            case "deleteJob", "deleteActiveJob":
                return "Удаляю работу…"
            case "deleteAllJobs":
                return "Удаляю все работы…"
            case "mediaBlackVideo":
                return "Создаю чёрное видео…"
            case "mediaCompressVlc":
                return "Сжимаю медиа для VLC…"
            case "mediaCleanAudio":
                return "Очищаю звук…"
            case "mediaCleanAudioMp4":
                return "Готовлю видео с очищенным звуком…"
            case "mediaCleanVideo":
                return "Очищаю звук в видео…"
            case "installWebView2":
                return "Устанавливаю WebView2…"
            case "installVlc":
                return "Устанавливаю VLC…"
            case "chooseWatchFolder":
                return "Открываю выбор папки…"
            case "resetFactorySettings":
                return "Сбрасываю настройки…"
            case "seekVlcSecond":
                return "Перематываю VLC…"
            case "openErrorLog":
                return "Открываю журнал ошибок…"
            default:
                return "Выполняю действие…"
        }
    }

    static QueueDashboardAction(action, arg := "") {
        if DashboardBridge.dashboardActionPending || Dashboard.newJobFromFilePending {
            if !DashboardBridge.TryPreemptDashboardAction(action)
                return { ok: false, message: "Дождитесь завершения текущего действия." }
        }

        DashboardBridge.dashboardActionGeneration += 1
        DashboardBridge.dashboardActionPending := true
        DashboardBridge.dashboardActionName := action
        DashboardBridge.dashboardActionArg := arg
        DashboardBridge.dashboardActionStartedTick := A_TickCount
        if !IsObject(DashboardBridge.dashboardActionCallback)
            DashboardBridge.dashboardActionCallback := ObjBindMethod(DashboardBridge, "RunQueuedDashboardAction")
        if !IsObject(DashboardBridge.dashboardActionWatchdogCallback)
            DashboardBridge.dashboardActionWatchdogCallback := ObjBindMethod(DashboardBridge, "WatchDashboardActionTimeout")
        SetTimer(DashboardBridge.dashboardActionWatchdogCallback, -DashboardBridge.dashboardActionTimeoutMs)
        SetTimer(DashboardBridge.dashboardActionCallback, -10)
        return { ok: true, message: DashboardBridge.DeferredDashboardActionMessage(action) }
    }

    static AbortDashboardAction(reason := "") {
        if IsObject(DashboardBridge.dashboardActionWatchdogCallback)
            SetTimer(DashboardBridge.dashboardActionWatchdogCallback, 0)
        DashboardBridge.dashboardActionGeneration += 1
        DashboardBridge.dashboardActionPending := false
        DashboardBridge.dashboardActionName := ""
        DashboardBridge.dashboardActionArg := ""
        DashboardBridge.dashboardActionStartedTick := 0
        Dashboard.newJobFromFilePending := false
        if (reason != "")
            AppErrorHandler.Report("DashboardBridge.AbortDashboardAction", Error(reason))
    }

    static TryPreemptDashboardAction(incomingAction) {
        ; A newer VLC seek should replace an in-flight seek instead of being rejected.
        if (incomingAction = "seekVlcSecond" && DashboardBridge.dashboardActionName = "seekVlcSecond") {
            if IsObject(DashboardBridge.dashboardActionWatchdogCallback)
                SetTimer(DashboardBridge.dashboardActionWatchdogCallback, 0)
            DashboardBridge.dashboardActionGeneration += 1
            DashboardBridge.dashboardActionPending := false
            DashboardBridge.dashboardActionName := ""
            DashboardBridge.dashboardActionArg := ""
            DashboardBridge.dashboardActionStartedTick := 0
            return true
        }

        ; Delete must never stay blocked behind a slow «Правки Sage» scan.
        if !DashboardBridge.IsLongRunningDashboardDeleteAction(incomingAction)
            return false

        current := DashboardBridge.dashboardActionName
        if (current = "" && !Dashboard.newJobFromFilePending)
            return false
        if DashboardBridge.IsLongRunningDashboardDeleteAction(current)
            return false

        DashboardBridge.AbortDashboardAction(
            "Preempted by " incomingAction ": previous action was "
            (current != "" ? current : "newJobFromFile")
        )
        return true
    }

    static IsLongRunningDashboardDeleteAction(action) {
        return action = "deleteJob" || action = "deleteActiveJob" || action = "deleteAllJobs"
    }

    static IsSoftTimeoutDashboardAction(action) {
        return DashboardBridge.IsLongRunningDashboardDeleteAction(action)
            || DashboardBridge.IsLongRunningDashboardPolishAction(action)
            || action = "showPolishReview"
    }

    static IsLongRunningDashboardPolishAction(action) {
        return action = "polishJobSubtitle" || action = "polishActiveTranscript"
    }

    static SoftTimeoutDashboardActionMessage(action) {
        if DashboardBridge.IsLongRunningDashboardDeleteAction(action)
            return "Удаление ещё выполняется… Для больших файлов это может занять минуту."
        if DashboardBridge.IsLongRunningDashboardPolishAction(action)
            return ""
        if (action = "showPolishReview")
            return "Открывается таблица ИИ-автоисправлений…"
        return "Действие ещё выполняется…"
    }

    static SoftTimeoutHardLimitMs(action) {
        if DashboardBridge.IsLongRunningDashboardDeleteAction(action)
            return 300000
        ; Let a manually started Sage scan finish without losing its checkpoint to a timeout.
        if DashboardBridge.IsLongRunningDashboardPolishAction(action)
            return 0
        if (action = "showPolishReview")
            return 120000
        return 0
    }

    static SoftTimeoutHardLimitMessage(action) {
        if DashboardBridge.IsLongRunningDashboardDeleteAction(action)
            return "Удаление прервано по таймауту. Закройте файл в VLC/Проводнике и повторите."
        if DashboardBridge.IsLongRunningDashboardPolishAction(action)
            return "ИИ-проверка на паузе после долгой работы. Нажмите «Продолжить»."
        if (action = "showPolishReview")
            return "Не удалось открыть таблицу ИИ-автоисправлений вовремя. Повторите ещё раз."
        return "Действие прервано по таймауту. Повторите ещё раз."
    }

    static WatchDashboardActionTimeout(*) {
        if !DashboardBridge.dashboardActionPending
            return

        started := DashboardBridge.dashboardActionStartedTick
        if !started || (A_TickCount - started) < DashboardBridge.dashboardActionTimeoutMs
            return

        action := DashboardBridge.dashboardActionName
        ; Soft-notify and keep waiting. Hard-abort bumps generation and discards the
        ; real result — that left the UI stuck on «Дождитесь…» / empty Sage dialog.
        if DashboardBridge.IsSoftTimeoutDashboardAction(action) {
            elapsed := A_TickCount - started
            hardLimit := DashboardBridge.SoftTimeoutHardLimitMs(action)
            if (hardLimit > 0 && elapsed >= hardLimit) {
                DashboardBridge.AbortDashboardAction("Dashboard action timed out hard: " action)
                DashboardBridge.FinishDashboardActionResult({
                    ok: false,
                    message: DashboardBridge.SoftTimeoutHardLimitMessage(action),
                    refreshJobs: true
                }, action)
                return
            }

            keepAliveMessage := DashboardBridge.SoftTimeoutDashboardActionMessage(action)
            ; Empty keep-alive: progress is already on the card; avoid spam banners.
            if (keepAliveMessage != "") {
                DashboardBridge.PostSettingsActionResult({
                    ok: true,
                    message: keepAliveMessage
                })
            }
            if IsObject(DashboardBridge.dashboardActionWatchdogCallback)
                SetTimer(DashboardBridge.dashboardActionWatchdogCallback, -30000)
            return
        }

        DashboardBridge.AbortDashboardAction("Dashboard action timed out: " (action != "" ? action : "unknown"))
        DashboardBridge.FinishDashboardActionResult({
            ok: false,
            message: "Действие прервано по таймауту. Повторите ещё раз.",
            refreshJobs: true
        }, action != "" ? action : "timeout")
    }

    static RunQueuedDashboardAction(*) {
        action := DashboardBridge.dashboardActionName
        arg := DashboardBridge.dashboardActionArg
        generation := DashboardBridge.dashboardActionGeneration
        result := { ok: false, message: "Не удалось выполнить действие." }
        try {
            result := DashboardBridge.ExecuteDashboardAction(action, arg)
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.RunQueuedDashboardAction", err)
            result := { ok: false, message: "Ошибка: " err.Message }
        } finally {
            if IsObject(DashboardBridge.dashboardActionWatchdogCallback)
                SetTimer(DashboardBridge.dashboardActionWatchdogCallback, 0)
            if (generation = DashboardBridge.dashboardActionGeneration) {
                DashboardBridge.dashboardActionPending := false
                DashboardBridge.dashboardActionName := ""
                DashboardBridge.dashboardActionArg := ""
                DashboardBridge.dashboardActionStartedTick := 0
            }
        }

        if (generation != DashboardBridge.dashboardActionGeneration)
            return

        if !IsObject(result)
            result := { ok: false, message: "Не удалось выполнить действие." }
        DashboardBridge.FinishDashboardActionResult(result, action)
    }

    static ExecuteDashboardAction(action, arg := "") {
        switch action {
            case "newJobFromFile":
                return DashboardBridge.QueueNewJobFromFile()
            case "openActiveJobDir":
                return JobManager.OpenActiveJobDir()
            case "selectJob":
                return JobManager.SelectJob(arg)
            case "openJobDir":
                return JobManager.OpenJobDir(arg)
            case "openJobInVSCode":
                return AppController.OpenJobInVSCode(arg)
            case "continueTranscriptWork":
                return AppController.OpenJobInVSCode(arg, true)
            case "openJobSubtitle":
                return JobManager.OpenJobSubtitle(arg)
            case "openJobLog":
                return JobManager.OpenJobLog(arg)
            case "openJobTranscriptionPrompt":
                return JobManager.OpenJobTranscriptionPrompt(arg)
            case "openJobMedia":
                return AppController.OpenJobMediaInVlc(arg)
            case "exportJobToDesktop":
                return JobManager.ExportJobToDesktop(arg)
            case "forceJobSubtitleToVlc":
                return AppController.OpenJobMediaInVlc(arg, true)
            case "stopJob":
                return JobManager.StopJob(arg)
            case "restartJob":
                return JobManager.RestartJob(arg)
            case "resumeJob":
                return JobManager.ResumeJob(arg)
            case "polishJobSubtitle":
                return JobManager.PolishJobSubtitle(arg)
            case "pausePolishJob":
                return JobManager.PausePolishJob(arg)
            case "showPolishReview":
                return JobManager.ShowPolishReview(arg)
            case "previewSubtitlePreparation":
                return JobManager.ShowSubtitlePreparationPreview(arg)
            case "seekVlcSecond":
                return DashboardBridge.SeekVlcSecond(arg)
            case "deleteJob":
                return JobManager.DeleteJob(arg)
            case "reorderPipelineQueue":
                return JobManager.SetPipelineQueueOrder(arg)
            case "openJobsDir":
                return JobManager.OpenJobsDir()
            case "mediaBlackVideo":
                return MediaActions.CreateBlackVideo()
            case "mediaCompressVlc":
                return MediaActions.CompressForVlc()
            case "mediaCleanAudio":
                return MediaActions.CleanAudio()
            case "mediaCleanAudioMp4":
                return MediaActions.CleanAudioToVideo()
            case "mediaCleanVideo":
                return MediaActions.CleanVideoSound()
            case "mediaStop":
                return MediaActions.StopActive()
            case "openMediaOutput":
                return MediaActions.OpenLastOutput()
            case "openMediaLog":
                return MediaActions.OpenLastLog()
            case "openDesktop":
                return MediaActions.OpenDesktop()
            case "stopActiveJob":
                return JobManager.StopActiveTranscription()
            case "restartActiveJob":
                return JobManager.RestartActiveTranscription()
            case "openActiveTranscriptionPrompt":
                return JobManager.OpenActiveTranscriptionPrompt()
            case "polishActiveTranscript":
                return JobManager.PolishActiveTranscript()
            case "deleteActiveJob":
                return JobManager.DeleteActiveJob()
            case "deleteAllJobs":
                return JobManager.DeleteAllJobs()
            case "openTranscriptStyleDictionary":
                return JobManager.OpenTranscriptStyleDictionary()
            case "openTranscriptStyleOverrides":
                return JobManager.OpenTranscriptStyleOverrides()
            case "resetTranscriptFillers":
                return JobManager.ResetTranscriptFillerPhrases()
            case "resetTranscriptAutocorrect":
                return JobManager.ResetTranscriptAutocorrectRules()
            case "resetPunctuationComma":
                return JobManager.ResetPunctuationCommaRules()
            case "checkDependencies":
                return DashboardBridge.DependencyActionResult(true, "Статус зависимостей обновлен.")
            case "installWebView2":
                return DashboardBridge.InstallWebView2Dependency()
            case "installVlc":
                return DashboardBridge.InstallVlcDependency()
            case "installVibe":
                return DashboardBridge.StartVibeDependencyInstall(false)
            case "reinstallVibe":
                return DashboardBridge.StartVibeDependencyInstall(true)
            case "downloadVibeModel":
                return DashboardBridge.StartVibeModelDownload(false)
            case "redownloadVibeModel":
                return DashboardBridge.StartVibeModelDownload(true)
            case "installDeepFilter":
                return DashboardBridge.StartDeepFilterDownload()
            case "installSage":
                return DashboardBridge.StartSageSetup(false)
            case "reinstallSage":
                return DashboardBridge.StartSageSetup(true)
            case "defaultMediaApp":
                return ShellContextMenu.OpenDefaultAppSettings(true)
            case "defaultTextApp":
                return ShellContextMenu.OpenDefaultAppSettings(false)
            case "openDataDir":
                return DashboardBridge.OpenDataDir()
            case "openErrorLog":
                return DashboardBridge.OpenErrorLog()
            case "openAcceptedWordsFile":
                return AcceptedWordsManager.OpenFile()
            case "chooseWatchFolder":
                return MediaFolderWatcher.ChooseFolder()
            case "openWatchFolder":
                return MediaFolderWatcher.OpenFolder()
            case "resetFactorySettings":
                return DashboardBridge.ResetSettingsToDefaults()
            default:
                return { ok: false, message: "Неизвестное действие." }
        }
    }

    static SkipJobSummaryActionNames() {
        return [
            "openActiveJobDir", "openJobDir", "openJobInVSCode", "continueTranscriptWork", "openJobSubtitle", "openJobLog", "openJobTranscriptionPrompt",
            "openJobMedia", "forceJobSubtitleToVlc", "openJobsDir", "openMediaOutput", "openMediaLog", "openDesktop",
            "openTranscriptStyleDictionary", "openTranscriptStyleOverrides",
            "openDataDir", "openWatchFolder", "checkDependencies", "defaultMediaApp", "defaultTextApp",
            "installWebView2", "installVlc",
            "installVibe", "reinstallVibe", "downloadVibeModel", "redownloadVibeModel",
            "installDeepFilter", "installSage", "reinstallSage", "openErrorLog", "openAcceptedWordsFile"
        ]
    }

    static MediaSummaryActionNames() {
        return [
            "mediaBlackVideo", "mediaCompressVlc", "mediaCleanAudio", "mediaCleanAudioMp4", "mediaCleanVideo",
            "mediaStop", "openMediaOutput", "openMediaLog"
        ]
    }

    static ActionInList(action, names) {
        for name in names
            if (name = action)
                return true
        return false
    }

    static ShouldPostJobSummary(action, result) {
        if (action = "selectJob")
            return false

        if IsObject(result) {
            if result.HasOwnProp("refreshJobs") && result.refreshJobs
                return true
            if result.HasOwnProp("dependencyStatuses")
                return false
            if result.HasOwnProp("settingsReset") && result.settingsReset
                return true
            if result.HasOwnProp("textView")
                return false
        }

        return !DashboardBridge.ActionInList(action, DashboardBridge.SkipJobSummaryActionNames())
    }

    static ShouldPostMediaSummary(action) {
        return DashboardBridge.ActionInList(action, DashboardBridge.MediaSummaryActionNames())
    }

    static FinishDashboardActionResult(result, action) {
        willPostJobSummary := DashboardBridge.ShouldPostJobSummary(action, result)
        ; Avoid building JobSummariesJson twice when PostJobSummary will refresh the list.
        DashboardBridge.PostSettingsActionResult(result, !willPostJobSummary)
        if willPostJobSummary
            DashboardBridge.PostJobSummary()
        if DashboardBridge.ShouldPostMediaSummary(action)
            DashboardBridge.PostMediaActionSummary()
    }

    static QueueNewJobFromFile() {
        if Dashboard.newJobFromFilePending || DashboardBridge.dashboardActionPending
            return { ok: false, message: "Выбор медиафайла уже открыт. Завершите текущее действие." }

        Dashboard.newJobFromFilePending := true
        DashboardBridge.dashboardActionPending := true
        if !IsObject(Dashboard.newJobFromFileCallback)
            Dashboard.newJobFromFileCallback := ObjBindMethod(DashboardBridge, "RunNewJobFromFile")
        SetTimer(Dashboard.newJobFromFileCallback, -10)
        return { ok: true, message: "Открываю выбор медиафайла..." }
    }

    static RunNewJobFromFile(*) {
        result := ""
        try {
            result := JobManager.CreateFromFile()
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.RunNewJobFromFile", err)
            result := { ok: false, message: "Не удалось добавить медиа: " err.Message }
        } finally {
            Dashboard.newJobFromFilePending := false
            DashboardBridge.dashboardActionPending := false
        }

        if !IsObject(result)
            result := { ok: false, message: "Не удалось добавить медиа." }
        DashboardBridge.FinishDashboardActionResult(result, "newJobFromFile")
    }

    static SeekVlcSecond(value) {
        seconds := 0
        try {
            seconds := Number(value)
        } catch {
            return { ok: false, message: "Не удалось понять время фрагмента." }
        }
        if !IsNumber(seconds) || seconds < 0
            return { ok: false, message: "Не удалось понять время фрагмента." }
        seconds := Integer(Floor(seconds))

        try {
            ; Explicit dashboard playback controls outrank every delayed automatic
            ; restore, exactly like the keyboard controls.
            AppController.CancelPendingVlcTimelineRestoreForUserAction()
            if !VlcController.SeekAbsoluteSeconds(seconds, true)
                throw Error("VLC HTTP недоступен.")
            if !VlcController.ForceResume(true)
                throw Error("VLC HTTP недоступен.")
            return { ok: true, message: "VLC воспроизводит фрагмент с " JobManager.FormatMediaClock(seconds) "." }
        } catch as err {
            return { ok: false, message: "Не удалось перемотать VLC: " err.Message }
        }
    }

    static DependencyActionResult(ok, message) {
        return {
            ok: ok,
            message: message,
            dependencyStatuses: Dashboard.DependencyStatuses()
        }
    }

    static InstallWebView2Dependency() {
        try {
            if WebView2Runtime.IsInstalled()
                return DashboardBridge.DependencyActionResult(true, "WebView2 Runtime уже установлен.")

            WebView2Runtime.installPromptShown := false
            if !WebView2Runtime.EnsureInstalled()
                return DashboardBridge.DependencyActionResult(false, "WebView2 Runtime не установлен.")

            return DashboardBridge.DependencyActionResult(true, "WebView2 Runtime установлен.")
        } catch as err {
            return DashboardBridge.DependencyActionResult(false, "Не удалось установить WebView2: " err.Message)
        }
    }

    static InstallVlcDependency() {
        try {
            if !VlcSetup.Install()
                return DashboardBridge.DependencyActionResult(false, "VLC не установлен.")

            installed := VlcSetup.FindInstallation()
            if installed.found
                VlcSetup.MarkInstalled(installed)
            VlcSetup.InstallTimeExtension()
            VlcSetup.ApplyConfig()
            return DashboardBridge.DependencyActionResult(true, "VLC установлен и настроен.")
        } catch as err {
            return DashboardBridge.DependencyActionResult(false, "Не удалось установить VLC: " err.Message)
        }
    }

    static StartVibeDependencyInstall(force) {
        ok := VibeSetup.StartInstall(force)
        return DashboardBridge.DependencyActionResult(
            ok,
            ok ? (force ? "Переустановка модуля распознавания запущена." : "Установка модуля распознавания запущена.") :
                "Не удалось запустить установку модуля распознавания."
        )
    }

    static StartVibeModelDownload(force) {
        ok := VibeSetup.StartModelDownload(force)
        return DashboardBridge.DependencyActionResult(
            ok,
            ok ? (force ? "Повторная загрузка модели запущена." : "Загрузка языковой модели запущена.") :
                "Не удалось запустить загрузку модели."
        )
    }

    static StartDeepFilterDownload() {
        if DeepFilterSetup.FindInstallation().found
            return DashboardBridge.DependencyActionResult(true, "Модуль очистки звука уже установлен.")

        ok := DeepFilterSetup.StartDownload()
        return DashboardBridge.DependencyActionResult(
            ok,
            ok ? "Загрузка модуля очистки звука запущена." : "Не удалось запустить загрузку модуля очистки звука."
        )
    }

    static StartSageSetup(force) {
        ok := SageSetup.StartSetup(force)
        return DashboardBridge.DependencyActionResult(
            ok,
            ok ? (force ? "Переустановка Sage запущена." : "Установка Sage запущена.") :
                SageSetup.FailureMessage("Не удалось запустить настройку Sage.")
        )
    }

    static OpenDataDir() {
        try DirCreate(AppPaths.UserDataDir())
        catch as err {
            return { ok: false, message: "Не удалось создать папку данных: " err.Message }
        }

        return DashboardBridge.OpenPath(AppPaths.UserDataDir(), "Папка данных открыта.")
    }

    static OpenErrorLog() {
        try {
            DirCreate(AppPaths.UserDataDir())
            if !FileExist(AppErrorHandler.LogPath()) {
                file := FileOpen(AppErrorHandler.LogPath(), "a", "UTF-8")
                if IsObject(file)
                    file.Close()
            }
            content := FileRead(AppErrorHandler.LogPath(), "UTF-8")
            return {
                ok: true,
                message: "Лог ошибок открыт в дашборде.",
                textView: {
                    title: "Журнал ошибок",
                    description: "Журнал ошибок приложения для диагностики сбоев.",
                    path: AppErrorHandler.LogPath(),
                    content: content,
                    emptyText: "Лог ошибок пуст."
                }
            }
        } catch as err {
            return { ok: false, message: "Не удалось подготовить лог: " err.Message }
        }
    }

    static ResetSettingsToDefaults() {
        try {
            StartupSettings.ResetToDefault()
            DashboardWindowSettings.ResetToDefaults()
            NotificationSettings.ResetToDefaults()
            WorkflowTips.SetEnabled(false)
            VlcBehaviorSettings.ResetToDefaults()
            try VlcSetup.ApplyConfig()
            MediaFolderWatcher.ResetToDefaults()
            PipelineSettings.ResetToDefaults()
            HotstringSettings.ResetEnabledToDefaults()
            vscodeResult := VSCodeExtensionSettings.ResetToDefaults()
            HotkeySettings.ResetAll()
            try JobManager.WriteDisabledPunctuationCommaRuleIds(Map())
            AppController.ApplyVlcBehaviorSettings()
            AppController.SyncWorkspaceState()
            try DashboardBridge.PostHotkeysSnapshot("Клавиши сброшены.")
            message := "Настройки сброшены. Пользовательские категории и файлы работ не удалены."
            if !vscodeResult.ok
                return { ok: false, message: message " " vscodeResult.message, settingsReset: true, watchFolder: MediaFolderWatcher
                    .Folder() }

            return { ok: true, message: message, settingsReset: true, watchFolder: MediaFolderWatcher.Folder() }
        } catch as err {
            return { ok: false, message: "Не удалось сбросить настройки: " err.Message }
        }
    }

    static OpenPath(path, successMessage) {
        try {
            Run('"' path '"')
            return { ok: true, message: successMessage }
        } catch as err {
            return { ok: false, message: "Не удалось открыть: " err.Message }
        }
    }

    static HandleHotkeyMessage(parts) {
        if (parts[2] = "snapshot") {
            DashboardBridge.PostHotkeysSnapshot()
            return
        }

        if (parts[2] = "set" && parts.Length = 4) {
            DashboardBridge.PostHotkeyResult(HotkeySettings.SetBinding(parts[3], parts[4]))
            return
        }

        if (parts[2] = "reset" && parts.Length = 3) {
            DashboardBridge.PostHotkeyResult(HotkeySettings.ResetBinding(parts[3]))
            return
        }

        if (parts[2] = "resetAll") {
            result := HotkeySettings.ResetAll()
            DashboardBridge.PostHotkeysSnapshot(result.message)
        }
    }

    static PostHotkeyResult(result) {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"hotkeyChanged",'
        json .= '"ok":' (result.ok ? "true" : "false") ","
        json .= '"id":"' Dashboard.JsonEscape(result.id) '",'
        json .= '"binding":"' Dashboard.JsonEscape(result.binding) '",'
        json .= '"display":"' Dashboard.JsonEscape(result.display) '",'
        json .= '"isCustom":' (result.isCustom ? "true" : "false") ","
        json .= '"message":"' Dashboard.JsonEscape(result.message) '",'
        json .= '"records":' HotkeySettings.RecordsJson() ","
        json .= '"status":"' Dashboard.JsonEscape(result.status) '"'
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static HandleNamesMessage(parts) {
        action := parts.Length >= 2 ? parts[2] : ""
        if (action = "confirm") {
            DashboardBridge.pendingNamesConfirmJson := parts.Length >= 3 ? Dashboard.UrlDecode(parts[3]) : ""
            DashboardBridge.QueueNamesConfirmRequest()
            return
        }

        if (action = "history") {
            result := NamesManager.Snapshot()
            result.history := NamesManager.HistoryEntries()
            result.syncOnly := true
            DashboardBridge.PostNamesResult(result)
            return
        }

        if (!NamesManager.IsFeatureEnabled()) {
            result := NamesManager.Snapshot(false, "Раздел «Участники» выключен.")
            result.syncOnly := false
            result.preserveDrafts := false
            DashboardBridge.PostNamesResult(result)
            return
        }

        switch action {
            case "sync":
                NamesManager.RefreshExternalChanges(false)
                changed := NamesManager.PurgeLegacyDictionary()
                if NamesManager.SyncCustomParticipantsToCollection()
                    changed := true
                if changed
                    NamesManager.SaveNames()
                result := NamesManager.Snapshot(true, "")
            case "save":
                result := parts.Length >= 3
                    ? NamesManager.SetNamesFromText(Dashboard.MergeNamesPayloadWithCurrentCollection(
                        Dashboard.UrlDecode(parts[3])))
                    : NamesManager.Snapshot(false, "Не хватает данных для сохранения.")
            case "updateParticipant":
                index := parts.Length >= 3 ? parts[3] + 0 : 0
                name := parts.Length >= 4 ? Dashboard.UrlDecode(parts[4]) : ""
                result := NamesManager.UpdateParticipant(index, name)
            case "addCollection":
                result := parts.Length >= 3
                    ? NamesManager.AddCollectionNames(Dashboard.UrlDecode(parts[3]))
                    : NamesManager.Snapshot(false, "Не хватает данных для добавления.")
            case "removeCollection":
                result := parts.Length >= 3
                    ? NamesManager.RemoveCollectionName(Dashboard.UrlDecode(parts[3]))
                    : NamesManager.Snapshot(false, "Не хватает данных для удаления.")
            case "renameCollection":
                result := parts.Length >= 4
                    ? NamesManager.RenameCollectionName(Dashboard.UrlDecode(parts[3]), Dashboard.UrlDecode(parts[4]))
                    : NamesManager.Snapshot(false, "Не хватает данных для переименования.")
            case "reset":
                index := parts.Length >= 3 ? parts[3] + 0 : 0
                result := NamesManager.ResetName(index)
            case "resetAll":
                result := NamesManager.ResetAll()
            case "import":
                result := NamesManager.ImportFromFile()
            case "export":
                result := NamesManager.ExportToFile()
            case "restoreVersion":
                try result := NamesManager.RestoreHistoryVersion(parts.Length >= 3 ? parts[3] : "")
                catch as err
                    result := NamesManager.Snapshot(false, err.Message)
            case "exportVersion":
                result := parts.Length >= 3 && parts[3] != ""
                    ? NamesManager.ExportToFile(parts[3])
                    : NamesManager.Snapshot(false, "Версия не указана.")
            case "open":
                result := NamesManager.OpenNamesFile()
            default:
                result := NamesManager.Snapshot(false, "Неизвестное действие.")
        }

        result.syncOnly := action = "sync"
        result.preserveDrafts := action = "sync"
        DashboardBridge.PostNamesResult(result)
        DashboardBridge.NotifyNamesResult(result, action)
    }

    static NotifyNamesResult(result, action := "") {
        if !IsObject(result)
            return

        message := result.HasOwnProp("message") ? Trim(result.message) : ""
        if (action = "sync")
            return
        if (result.ok) {
            title := "Имена участников"
            switch action {
                case "save", "updateParticipant":
                    title := "Участники сохранены"
                case "addCollection", "renameCollection":
                    title := "Словарь имён обновлён"
                case "removeCollection":
                    title := "Имя удалено"
                case "reset":
                    title := "Участник сброшен"
                case "resetAll":
                    title := "Список участников сброшен"
                case "import":
                    title := "Имена импортированы"
                case "export", "exportVersion":
                    title := "Имена экспортированы"
                case "restoreVersion":
                    title := "Назначения восстановлены"
            }
            if (message = "")
                message := "Изменения сохранены."
            try NotificationCenter.Show(title, message, "success")
            return
        }

        if (message != "" && action != "open")
            try NotificationCenter.Show("Имена участников", message, "error")
    }

    static PostNamesConfirmResult() {
        if !Dashboard.HasWindow()
            return

        json := '{"type":"namesConfirmResult","ok":true}'
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static QueueNamesConfirmRequest() {
        SetTimer(ObjBindMethod(DashboardBridge, "ProcessQueuedNamesConfirmRequest"), -1)
    }

    static ProcessQueuedNamesConfirmRequest(*) {
        changesJson := DashboardBridge.pendingNamesConfirmJson
        DashboardBridge.pendingNamesConfirmJson := ""
        try {
            if Dashboard.HasUnsavedNames()
                Dashboard.ResolvePendingNamesChanges(changesJson)
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.ProcessQueuedNamesConfirmRequest", err)
        }

        DashboardBridge.PostNamesConfirmResult()
    }

    static PostNamesSnapshot(*) {
        if !Dashboard.HasWindow()
            return

        try NamesManager.RefreshExternalChanges(false)
        result := NamesManager.Snapshot(true, "")
        result.syncOnly := true
        result.preserveDrafts := true
        DashboardBridge.PostNamesResult(result)
    }

    static PostNamesResult(result) {
        if !Dashboard.HasWindow()
            return

        names := result.HasOwnProp("names") ? result.names : NamesManager.Entries()
        syncOnly := result.HasOwnProp("syncOnly") ? !!result.syncOnly : false
        preserveDrafts := result.HasOwnProp("preserveDrafts") ? !!result.preserveDrafts : syncOnly
        json := "{"
        json .= '"type":"namesResult",'
        json .= '"ok":' (result.ok ? "true" : "false") ","
        json .= '"message":"' Dashboard.JsonEscape(result.message) '",'
        json .= '"status":"' Dashboard.JsonEscape(result.HasOwnProp("status") ? result.status : NamesManager.StatusText()) '",'
        json .= '"legend":"' Dashboard.JsonEscape(result.HasOwnProp("legend") ? result.legend : NamesManager.LegendText()) '",'
        json .= '"path":"' Dashboard.JsonEscape(result.HasOwnProp("path") ? result.path : NamesManager.namesPath) '",'
        json .= '"names":' DashboardBridge.NamesJson(names)
        json .= ',"collection":' DashboardBridge.NameCollectionJson(result.HasOwnProp("collection") ? result.collection :
            NamesManager.CollectionEntries())
        json .= ',"collectionCount":' (result.HasOwnProp("collectionCount") ? result.collectionCount : NamesManager.CollectionCount())
        json .= ',"syncOnly":' (syncOnly ? "true" : "false")
        json .= ',"preserveDrafts":' (preserveDrafts ? "true" : "false")
        if (result.HasOwnProp("duplicates") && IsObject(result.duplicates) && result.duplicates.Length > 0)
            json .= ',"duplicates":' DashboardBridge.TextArrayJson(result.duplicates)
        if (result.HasOwnProp("textView"))
            json .= ',"textView":' DashboardBridge.TextViewJson(result.textView)
        if (result.HasOwnProp("history")) {
            json .= ',"history":['
            for index, version in result.history {
                json .= (index > 1 ? "," : "") '{"id":"' version.id '","time":' version.time
                    . ',"fileName":"' Dashboard.JsonEscape(version.fileName) '","source":"' Dashboard.JsonEscape(version.source) '"'
                    . ',"labels":' DashboardBridge.TextArrayJson(version.labels) '}'
            }
            json .= "]"
        }
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static TextViewJson(view) {
        title := IsObject(view) && view.HasOwnProp("title") ? view.title : "Файл"
        description := IsObject(view) && view.HasOwnProp("description") ? view.description : ""
        path := IsObject(view) && view.HasOwnProp("path") ? view.path : ""
        content := IsObject(view) && view.HasOwnProp("content") ? view.content : ""
        emptyText := IsObject(view) && view.HasOwnProp("emptyText") ? view.emptyText : "Файл пуст."
        jobId := IsObject(view) && view.HasOwnProp("jobId") ? view.jobId : ""
        variant := IsObject(view) && view.HasOwnProp("variant") ? view.variant : ""
        polishRunning := IsObject(view) && view.HasOwnProp("polishRunning") && view.polishRunning
        hasSageCorrections := IsObject(view) && view.HasOwnProp("hasSageCorrections") && view.hasSageCorrections
        sageCheckDone := IsObject(view) && view.HasOwnProp("sageCheckDone") && view.sageCheckDone
        needsAiCheck := IsObject(view) && view.HasOwnProp("needsAiCheck") && view.needsAiCheck
        hidePath := IsObject(view) && view.HasOwnProp("hidePath") && view.hidePath
        hideJobActions := IsObject(view) && view.HasOwnProp("hideJobActions") && view.hideJobActions

        json := "{"
        json .= '"title":"' Dashboard.JsonEscape(title) '",'
        json .= '"description":"' Dashboard.JsonEscape(description) '",'
        json .= '"path":"' Dashboard.JsonEscape(path) '",'
        json .= '"content":"' Dashboard.JsonEscape(content) '",'
        json .= '"emptyText":"' Dashboard.JsonEscape(emptyText) '",'
        json .= '"jobId":"' Dashboard.JsonEscape(jobId) '",'
        json .= '"variant":"' Dashboard.JsonEscape(variant) '",'
        json .= '"polishRunning":' (polishRunning ? "true" : "false") ","
        json .= '"hasSageCorrections":' (hasSageCorrections ? "true" : "false") ","
        json .= '"sageCheckDone":' (sageCheckDone ? "true" : "false") ","
        json .= '"needsAiCheck":' (needsAiCheck ? "true" : "false") ","
        json .= '"hidePath":' (hidePath ? "true" : "false") ","
        json .= '"hideJobActions":' (hideJobActions ? "true" : "false")
        if (IsObject(view) && view.HasOwnProp("table"))
            json .= ',"table":' DashboardBridge.TextTableJson(view.table)
        json .= "}"
        return json
    }

    static TextArrayJson(values) {
        json := "["
        if IsObject(values) {
            for index, value in values {
                if (index > 1)
                    json .= ","
                json .= '"' Dashboard.JsonEscape(value) '"'
            }
        }
        json .= "]"
        return json
    }

    static PunctuationCommaEntriesJson(entries) {
        json := "["
        if IsObject(entries) {
            for index, entry in entries {
                if (index > 1)
                    json .= ","
                json .= "{"
                json .= '"ruleId":"' Dashboard.JsonEscape(entry.HasOwnProp("ruleId") ? entry.ruleId : "") '",'
                json .= '"settingId":"' Dashboard.JsonEscape(entry.HasOwnProp("settingId") ? entry.settingId : "") '",'
                json .= '"connector":"' Dashboard.JsonEscape(entry.HasOwnProp("connector") ? entry.connector : "") '",'
                json .= '"kind":"' Dashboard.JsonEscape(entry.HasOwnProp("kind") ? entry.kind : "") '",'
                json .= '"title":"' Dashboard.JsonEscape(entry.HasOwnProp("title") ? entry.title : "") '",'
                json .= '"description":"' Dashboard.JsonEscape(entry.HasOwnProp("description") ? entry.description : "") '",'
                json .= '"category":"' Dashboard.JsonEscape(entry.HasOwnProp("category") ? entry.category : "") '",'
                json .= '"enabled":' ((entry.HasOwnProp("enabled") && entry.enabled) ? "true" : "false")
                json .= "}"
            }
        }
        json .= "]"
        return json
    }

    static TranscriptFillerEntriesJson(entries) {
        json := "["
        if IsObject(entries) {
            for index, entry in entries {
                if (index > 1)
                    json .= ","
                entry := JobManager.TranscriptFillerEntry(entry)
                json .= "{"
                json .= '"phrase":"' Dashboard.JsonEscape(entry.phrase) '",'
                json .= '"flags":"' Dashboard.JsonEscape(JobManager.TranscriptFillerFlags(entry)) '",'
                json .= '"modeLabel":"' Dashboard.JsonEscape(JobManager.TranscriptFillerModeLabel(entry)) '",'
                json .= '"commaMid":' (entry.commaMid ? "true" : "false") ","
                json .= '"commaStart":' (entry.commaStart ? "true" : "false") ","
                json .= '"commaEnd":' (entry.commaEnd ? "true" : "false") ","
                json .= '"commaEdge":' (entry.commaEdge ? "true" : "false") ","
                json .= '"comma":' (entry.comma ? "true" : "false") ","
                json .= '"word":' (entry.word ? "true" : "false")
                json .= "}"
            }
        }
        json .= "]"
        return json
    }

    static TranscriptStyleEntriesJson(entries) {
        json := "["
        if IsObject(entries) {
            for index, entry in entries {
                if (index > 1)
                    json .= ","
                json .= "{"
                json .= '"canonical":"' Dashboard.JsonEscape(entry.HasOwnProp("canonical") ? entry.canonical : "") '",'
                json .= '"variants":"' Dashboard.JsonEscape(entry.HasOwnProp("variants") ? entry.variants : "") '",'
                json .= '"variantCount":' (entry.HasOwnProp("variantCount") ? entry.variantCount : 0) ','
                json .= '"automaticVariants":"' Dashboard.JsonEscape(entry.HasOwnProp("automaticVariants") ? entry.automaticVariants : "") '",'
                json .= '"automaticVariantCount":' (entry.HasOwnProp("automaticVariantCount") ? entry.automaticVariantCount : 0) ','
                json .= '"activeAutomaticVariantCount":' (entry.HasOwnProp("activeAutomaticVariantCount") ? entry.activeAutomaticVariantCount : 0) ','
                json .= '"disabledAutomaticVariants":"' Dashboard.JsonEscape(entry.HasOwnProp("disabledAutomaticVariants") ? entry.disabledAutomaticVariants : "") '",'
                json .= '"disabledAutomaticVariantCount":' (entry.HasOwnProp("disabledAutomaticVariantCount") ? entry.disabledAutomaticVariantCount : 0) ','
                json .= '"categories":"' Dashboard.JsonEscape(entry.HasOwnProp("categories") ? entry.categories : "") '",'
                json .= '"sources":"' Dashboard.JsonEscape(entry.HasOwnProp("sources") ? entry.sources : "") '",'
                json .= '"primaryCategory":"' Dashboard.JsonEscape(entry.HasOwnProp("primaryCategory") ? entry.primaryCategory : "") '",'
                json .= '"categoryDescription":"' Dashboard.JsonEscape(entry.HasOwnProp("categoryDescription") ? entry.categoryDescription : "") '",'
                json .= '"manualEntries":' DashboardBridge.TranscriptStyleManualEntriesJson(
                    entry.HasOwnProp("manualEntries") ? entry.manualEntries : [])
                json .= "}"
            }
        }
        json .= "]"
        return json
    }

    static TranscriptStyleManualEntriesJson(entries) {
        json := "["
        if IsObject(entries) {
            for index, entry in entries {
                if (index > 1)
                    json .= ","
                json .= "{"
                json .= '"variant":"' Dashboard.JsonEscape(entry.HasOwnProp("variant") ? entry.variant : "") '",'
                json .= '"canonical":"' Dashboard.JsonEscape(entry.HasOwnProp("canonical") ? entry.canonical : "") '"'
                json .= "}"
            }
        }
        json .= "]"
        return json
    }

    static TranscriptAutocorrectEntriesJson(entries) {
        json := "["
        if IsObject(entries) {
            for index, entry in entries {
                if (index > 1)
                    json .= ","
                source := IsObject(entry) && entry.HasOwnProp("source") ? entry.source : ""
                replacement := IsObject(entry) && entry.HasOwnProp("replacement") ? entry.replacement : ""
                flags := IsObject(entry) ? JobManager.TranscriptAutocorrectFlags(entry) : ""
                modeLabel := IsObject(entry) ? JobManager.TranscriptAutocorrectModeLabel(entry) : ""
                options := IsObject(entry) ? JobManager.NormalizeTranscriptAutocorrectOptions(entry) : JobManager.DefaultTranscriptAutocorrectOptions()
                json .= "{"
                json .= '"source":"' Dashboard.JsonEscape(source) '",'
                json .= '"replacement":"' Dashboard.JsonEscape(replacement) '",'
                json .= '"flags":"' Dashboard.JsonEscape(flags) '",'
                json .= '"modeLabel":"' Dashboard.JsonEscape(modeLabel) '",'
                json .= '"matchCase":' (options.matchCase ? "true" : "false") ","
                json .= '"wholeWord":' (options.wholeWord ? "true" : "false") ","
                json .= '"regex":' (options.regex ? "true" : "false") ","
                json .= '"preserveCase":' (options.preserveCase ? "true" : "false") ","
                json .= '"groupId":"' Dashboard.JsonEscape(IsObject(entry) && entry.HasOwnProp("groupId") ? entry.groupId : "") '",'
                json .= '"groupLemma":"' Dashboard.JsonEscape(IsObject(entry) && entry.HasOwnProp("groupLemma") ? entry.groupLemma : "") '",'
                json .= '"topics":' DashboardBridge.TranscriptAutocorrectTopicsJson(IsObject(entry) && entry.HasOwnProp("topics") ? entry.topics : [])
                json .= "}"
            }
        }
        json .= "]"
        return json
    }

    static TranscriptAutocorrectTopicsJson(topics) {
        topics := JobManager.NormalizeTranscriptAutocorrectTopics(topics)
        json := "["
        for index, topic in topics {
            if (index > 1)
                json .= ","
            json .= '"' Dashboard.JsonEscape(topic) '"'
        }
        json .= "]"
        return json
    }

    static TranscriptTopicCategoriesJson() {
        return TranscriptionSetupDialog.TopicCategoriesJson()
    }

    static TextTableJson(table) {
        columns := IsObject(table) && table.HasOwnProp("columns") ? table.columns : []
        rows := IsObject(table) && table.HasOwnProp("rows") ? table.rows : []
        groups := IsObject(table) && table.HasOwnProp("groups") ? table.groups : []
        variant := IsObject(table) && table.HasOwnProp("variant") ? table.variant : ""

        json := "{"
        json .= '"variant":"' Dashboard.JsonEscape(variant) '",'
        json .= '"columns":['
        for index, column in columns {
            if (index > 1)
                json .= ","
            json .= '"' Dashboard.JsonEscape(column) '"'
        }
        json .= '],"rows":['
        for rowIndex, row in rows {
            if (rowIndex > 1)
                json .= ","
            json .= "["
            for cellIndex, cell in row {
                if (cellIndex > 1)
                    json .= ","
                json .= '"' Dashboard.JsonEscape(cell) '"'
            }
            json .= "]"
        }
        json .= '],"groups":['
        for groupIndex, group in groups {
            if (groupIndex > 1)
                json .= ","

            title := IsObject(group) && group.HasOwnProp("title") ? group.title : ""
            groupRows := IsObject(group) && group.HasOwnProp("rows") ? group.rows : []
            json .= "{"
            json .= '"title":"' Dashboard.JsonEscape(title) '",'
            json .= '"rows":['
            for rowIndex, row in groupRows {
                if (rowIndex > 1)
                    json .= ","
                json .= "["
                for cellIndex, cell in row {
                    if (cellIndex > 1)
                        json .= ","
                    json .= '"' Dashboard.JsonEscape(cell) '"'
                }
                json .= "]"
            }
            json .= "]}"
        }
        json .= "]}"
        return json
    }

    static NamesJson(entries) {
        json := "["
        for index, entry in entries {
            if (index > 1)
                json .= ","
            json .= "{"
            json .= '"index":' entry.index ","
            json .= '"key":"' Dashboard.JsonEscape(entry.key) '",'
            json .= '"name":"' Dashboard.JsonEscape(entry.name) '",'
            json .= '"defaultName":"' Dashboard.JsonEscape(entry.defaultName) '",'
            json .= '"isCustom":' (entry.isCustom ? "true" : "false")
            json .= "}"
        }
        json .= "]"
        return json
    }

    static NameCollectionJson(entries) {
        json := "["
        for index, entry in entries {
            if (index > 1)
                json .= ","
            json .= "{"
            json .= '"index":' entry.index ","
            json .= '"name":"' Dashboard.JsonEscape(entry.name) '"'
            json .= "}"
        }
        json .= "]"
        return json
    }

    static PostSettingChanged(id, value) {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"settingChanged",'
        json .= '"id":"' Dashboard.JsonEscape(id) '",'
        json .= '"value":"' Dashboard.JsonEscape(value) '"'
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static PostFeatureChanged(id, enabled) {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"featureChanged",'
        json .= '"id":"' Dashboard.JsonEscape(id) '",'
        json .= '"enabled":' (enabled ? "true" : "false")
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static PostSettingsActionResult(result, includeJobs := true) {
        if !IsObject(result)
            result := { ok: false, message: "Не удалось выполнить действие." }
        message := result.HasOwnProp("message") ? result.message : ""
        if !result.ok && message != "" {
            try {
                DirCreate(AppPaths.UserDataDir())
                AppUtil.WriteTextAtomic(
                    AppPaths.UserDataFile("last-action-error.txt"),
                    FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "`r`n" message "`r`n"
                )
            }
            try AppErrorHandler.WriteLog(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") " [DashboardAction] " message)
        }
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"settingsActionResult",'
        json .= '"ok":' (result.ok ? "true" : "false") ","
        json .= '"message":"' Dashboard.JsonEscape(message) '"'
        if (result.HasOwnProp("settingsReset"))
            json .= ',"settingsReset":' (result.settingsReset ? "true" : "false")
        if (result.HasOwnProp("watchFolder"))
            json .= ',"watchFolder":"' Dashboard.JsonEscape(result.watchFolder) '"'
        if (result.HasOwnProp("transcriptStyleCount"))
            json .= ',"transcriptStyleCount":' result.transcriptStyleCount
        if (result.HasOwnProp("transcriptStylePreview"))
            json .= ',"transcriptStylePreview":"' Dashboard.JsonEscape(result.transcriptStylePreview) '"'
        if (result.HasOwnProp("transcriptStyleEntries"))
            json .= ',"transcriptStyleEntries":' DashboardBridge.TranscriptStyleEntriesJson(result.transcriptStyleEntries)
        if (result.HasOwnProp("transcriptStyleClearForm"))
            json .= ',"transcriptStyleClearForm":' (result.transcriptStyleClearForm ? "true" : "false")
        if (result.HasOwnProp("transcriptFillerCount"))
            json .= ',"transcriptFillerCount":' result.transcriptFillerCount
        if (result.HasOwnProp("transcriptFillerPreview"))
            json .= ',"transcriptFillerPreview":"' Dashboard.JsonEscape(result.transcriptFillerPreview) '"'
        if (result.HasOwnProp("transcriptFillerEntries"))
            json .= ',"transcriptFillerEntries":' DashboardBridge.TranscriptFillerEntriesJson(result.transcriptFillerEntries)
        if (result.HasOwnProp("transcriptFillerClearForm"))
            json .= ',"transcriptFillerClearForm":' (result.transcriptFillerClearForm ? "true" : "false")
        if (result.HasOwnProp("transcriptAutocorrectCount"))
            json .= ',"transcriptAutocorrectCount":' result.transcriptAutocorrectCount
        if (result.HasOwnProp("transcriptAutocorrectPreview"))
            json .= ',"transcriptAutocorrectPreview":"' Dashboard.JsonEscape(result.transcriptAutocorrectPreview) '"'
        if (result.HasOwnProp("transcriptAutocorrectEntries"))
            json .= ',"transcriptAutocorrectEntries":' DashboardBridge.TranscriptAutocorrectEntriesJson(result.transcriptAutocorrectEntries
            )
        if (result.HasOwnProp("transcriptAutocorrectClearForm"))
            json .= ',"transcriptAutocorrectClearForm":' (result.transcriptAutocorrectClearForm ? "true" : "false")
        if (result.HasOwnProp("transcriptAutocorrectEntries") || result.HasOwnProp("transcriptAutocorrectCount")) {
            if !(result.HasOwnProp("omitTranscriptTopicCategories") && result.omitTranscriptTopicCategories)
                json .= ',"transcriptTopicCategories":' DashboardBridge.TranscriptTopicCategoriesJson()
        }
        if (result.HasOwnProp("punctuationCommaCount"))
            json .= ',"punctuationCommaCount":' result.punctuationCommaCount
        if (result.HasOwnProp("punctuationCommaEnabledCount"))
            json .= ',"punctuationCommaEnabledCount":' result.punctuationCommaEnabledCount
        if (result.HasOwnProp("punctuationCommaPreview"))
            json .= ',"punctuationCommaPreview":"' Dashboard.JsonEscape(result.punctuationCommaPreview) '"'
        if (result.HasOwnProp("punctuationCommaEntries"))
            json .= ',"punctuationCommaEntries":' DashboardBridge.PunctuationCommaEntriesJson(result.punctuationCommaEntries)
        if (result.HasOwnProp("dependencyStatuses"))
            json .= ',"dependencies":' Dashboard.DependencyStatusesJson(result.dependencyStatuses)
        if (result.HasOwnProp("textView"))
            json .= ',"textView":' DashboardBridge.TextViewJson(result.textView)
        if (result.HasOwnProp("mediaAction"))
            json .= ',"mediaAction":' DashboardBridge.MediaActionJson(result.mediaAction)
        if includeJobs && result.HasOwnProp("refreshJobs") && result.refreshJobs
            json .= ',"jobs":' JobManager.JobSummariesJson()
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static PostVSCodeSettingsResult(result) {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"vscodeSettingsResult",'
        json .= '"ok":' (result.ok ? "true" : "false") ","
        json .= '"message":"' Dashboard.JsonEscape(result.message) '"'
        if (result.HasOwnProp("id"))
            json .= ',"id":"' Dashboard.JsonEscape(result.id) '"'
        if (result.HasOwnProp("value"))
            json .= ',"value":"' Dashboard.JsonEscape(result.value) '"'
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static PostMediaActionSummary() {
        try DashboardTaskbarHost.Refresh()

        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"mediaActionSummary",'
        json .= '"mediaAction":' DashboardBridge.MediaActionJson(MediaActions.Summary())
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static MediaActionJson(summary) {
        if !IsObject(summary)
            summary := MediaActions.Summary()

        json := "{"
        json .= '"active":' (summary.active ? "true" : "false") ","
        json .= '"title":"' Dashboard.JsonEscape(summary.title) '",'
        json .= '"state":"' Dashboard.JsonEscape(summary.state) '",'
        json .= '"description":"' Dashboard.JsonEscape(summary.description) '",'
        json .= '"outputPath":"' Dashboard.JsonEscape(summary.outputPath) '",'
        json .= '"outputName":"' Dashboard.JsonEscape(summary.outputName) '",'
        json .= '"outputSize":"' Dashboard.JsonEscape(AppUtil.ObjectField(summary, "outputSize", "")) '",'
        json .= '"logPath":"' Dashboard.JsonEscape(summary.logPath) '",'
        json .= '"progressVisible":' (summary.progressVisible ? "true" : "false") ","
        json .= '"progressMode":"' Dashboard.JsonEscape(summary.progressMode) '",'
        json .= '"progressPercent":' summary.progressPercent ","
        json .= '"canStop":' (summary.canStop ? "true" : "false") ","
        json .= '"hasOutput":' (summary.hasOutput ? "true" : "false") ","
        json .= '"hasLog":' (summary.hasLog ? "true" : "false")
        json .= "}"
        return json
    }

    static PostDependencySummary() {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"dependenciesSummary",'
        json .= '"dependencies":' Dashboard.DependencyStatusesJson(Dashboard.DependencyStatuses())
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static SummaryField(summary, propertyName, defaultValue := "") {
        return AppUtil.ObjectField(summary, propertyName, defaultValue)
    }

    static SummaryBool(summary, propertyName) {
        value := DashboardBridge.SummaryField(summary, propertyName, false)
        return value ? "true" : "false"
    }

    static SummaryNumber(summary, propertyName, defaultValue := 0) {
        value := DashboardBridge.SummaryField(summary, propertyName, defaultValue)
        try return value + 0
        return defaultValue
    }

    static PostJobSummary() {
        try DashboardTaskbarHost.Refresh()

        if !Dashboard.HasWindow()
            return

        try {
            summary := JobManager.Summary()
            globalProgress := DashboardBridge.GlobalProgressSummary(summary)
            json := "{"
            json .= '"type":"jobSummary",'
            json .= '"hasActive":' DashboardBridge.SummaryBool(summary, "hasActive") ","
            json .= '"title":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "title")) '",'
            json .= '"description":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "description")) '",'
            json .= '"state":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "state")) '",'
            json .= '"jobDir":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "jobDir")) '",'
            json .= '"mediaPath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "mediaPath")) '",'
            json .= '"preparedPlaybackPath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "preparedPlaybackPath")) '",'
            json .= '"playbackPath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "playbackPath")) '",'
            json .= '"enhancedAudioPath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "enhancedAudioPath")) '",'
            json .= '"enhancedPlaybackPath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "enhancedPlaybackPath")) '",'
            json .= '"hasEnhancedAudio":' DashboardBridge.SummaryBool(summary, "hasEnhancedAudio") ","
            json .= '"subtitlePath":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "subtitlePath")) '",'
            json .= '"progressVisible":' DashboardBridge.SummaryBool(summary, "progressVisible") ","
            json .= '"progressMode":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "progressMode")) '",'
            json .= '"progressPercent":' DashboardBridge.SummaryNumber(summary, "progressPercent") ","
            json .= '"progressText":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "progressText")) '",'
            json .= '"progressPhase":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "progressPhase")) '",'
            json .= '"polishRunning":' DashboardBridge.SummaryBool(summary, "polishRunning") ","
            json .= '"polishPaused":' DashboardBridge.SummaryBool(summary, "polishPaused") ","
            json .= '"sageCheckDone":' DashboardBridge.SummaryBool(summary, "sageCheckDone") ","
            json .= '"needsAiCheck":' DashboardBridge.SummaryBool(summary, "needsAiCheck") ","
            json .= '"transcriptPolished":' DashboardBridge.SummaryBool(summary, "transcriptPolished") ","
            json .= '"transcriptPolishedAt":"' Dashboard.JsonEscape(DashboardBridge.SummaryField(summary, "transcriptPolishedAt")) '",'
            json .= '"hasSageCorrections":' DashboardBridge.SummaryBool(summary, "hasSageCorrections") ","
            json .= '"globalProgressVisible":' (globalProgress.visible ? "true" : "false") ","
            json .= '"globalProgressTitle":"' Dashboard.JsonEscape(globalProgress.title) '",'
            json .= '"globalProgressText":"' Dashboard.JsonEscape(globalProgress.text) '",'
            json .= '"globalProgressMode":"' Dashboard.JsonEscape(globalProgress.mode) '",'
            json .= '"globalProgressPercent":' globalProgress.percent ","
            json .= '"globalProgressTarget":"' Dashboard.JsonEscape(globalProgress.targetPanel) '",'
            json .= '"canStop":' DashboardBridge.SummaryBool(summary, "canStop") ","
            json .= '"canRestart":' DashboardBridge.SummaryBool(summary, "canRestart") ","
            json .= '"canDelete":' DashboardBridge.SummaryBool(summary, "canDelete") ","
            json .= '"jobs":' JobManager.JobSummariesJson()
            json .= "}"
            Dashboard.window.PostWebMessageAsJson(json)
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.PostJobSummary", err)
        }
    }

    static PostTranscriptAutocorrectRefresh() {
        if !Dashboard.HasWindow()
            return

        try {
            result := JobManager.TranscriptAutocorrectResult(true, "")
            DashboardBridge.PostSettingsActionResult(result, false)
        } catch as err {
            AppErrorHandler.Report("DashboardBridge.PostTranscriptAutocorrectRefresh", err)
        }
    }

    static GlobalProgressSummary(jobSummary := "") {
        if !IsObject(jobSummary)
            jobSummary := JobManager.Summary()

        runningJob := JobManager.RunningJob()
        if IsObject(runningJob) {
            runningSummary := JobManager.SummaryForJob(runningJob)
            if (runningSummary.progressVisible) {
                text := runningSummary.progressText != ""
                    ? runningSummary.progressText
                        : (runningSummary.progressPercent >= 0
                            ? runningSummary.state ": " runningSummary.progressPercent "%"
                                : runningSummary.state)
                return {
                    visible: true,
                    title: "Медиа",
                    text: text,
                    mode: runningSummary.progressMode,
                    percent: runningSummary.progressPercent,
                    targetPanel: "jobPanel"
                }
            }
        }

        if (jobSummary.hasActive && jobSummary.progressVisible) {
            if (jobSummary.progressMode = "running" || jobSummary.progressMode = "failed" || jobSummary.progressMode =
                "cancelled") {
                text := jobSummary.progressText != ""
                    ? jobSummary.progressText
                        : (jobSummary.progressPercent >= 0
                            ? jobSummary.state ": " jobSummary.progressPercent "%"
                                : jobSummary.state)
                return {
                    visible: true,
                    title: "Медиа",
                    text: text,
                    mode: jobSummary.progressMode,
                    percent: jobSummary.progressPercent,
                    targetPanel: "jobPanel"
                }
            }
        }

        mediaProgress := MediaActions.ProgressSummary()
        if mediaProgress.visible
            return mediaProgress

        setupProgress := VibeSetup.ProgressSummary()
        if setupProgress.visible
            return setupProgress

        deepFilterProgress := DeepFilterSetup.ProgressSummary()
        if deepFilterProgress.visible
            return deepFilterProgress

        sageProgress := SageSetup.ProgressSummary()
        if sageProgress.visible
            return sageProgress

        return {
            visible: false,
            title: "",
            text: "",
            mode: "idle",
            percent: 0,
            targetPanel: "jobPanel"
        }
    }

    static PostHotstringEditorResult(json) {
        if !Dashboard.HasWindow()
            return

        try Dashboard.window.PostWebMessageAsJson(json)
    }

    static PostHotkeysSnapshot(message := "") {
        if !Dashboard.HasWindow()
            return

        json := "{"
        json .= '"type":"hotkeysSnapshot",'
        json .= '"ok":true,'
        json .= '"bindings":' HotkeySettings.BindingsJson() ","
        json .= '"message":"' Dashboard.JsonEscape(message) '",'
        json .= '"records":' HotkeySettings.RecordsJson() ","
        json .= '"status":"' Dashboard.JsonEscape(HotkeySettings.StatusText()) '"'
        json .= "}"
        try Dashboard.window.PostWebMessageAsJson(json)
    }
}
