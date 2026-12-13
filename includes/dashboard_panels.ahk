; Dashboard WebView panel HTML builders.
class DashboardPanels {
        static CategoriesHtml() {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            html := ""
            for index, category in HotstringSettings.categories {
                enabled := HotstringSettings.IsEnabled(category.id)
                activeClass := enabled ? " is-active" : ""
                userClass := category.HasOwnProp("user") && category.user ? " is-user-category" : ""
                pressed := enabled ? "true" : "false"
                safeId := Dashboard.HtmlEscape(category.id)
                safeName := Dashboard.HtmlEscape(category.name)
                entryCount := HotstringEditor.CategoryEntryCount(category.id)
                entryCountText := entryCount " " DashboardPanels.RussianPlural(entryCount, "сокращение", "сокращения", "сокращений")
                archiveButton := category.id = HotstringSettings.DefaultCategoryId() ? "" : "<button class='topic-action topic-archive secondary-button' type='button' data-id='" safeId "' data-name='" safeName "' aria-label='Отправить категорию в архив' title='В архив'></button>"

                row := "
                (
                            <article class='topic-row ui-card ui-card--raised__ACTIVE_CLASS____USER_CLASS__' data-id='__ID__' data-enabled='__PRESSED__'>
                                <button class='topic-toggle' type='button' aria-pressed='__PRESSED__'>
                                    <span class='topic-body'>
                                        <span class='topic-title-line'><span class='topic-title'>__NAME__</span></span>
                                        <span class='topic-meta-line'><span class='topic-count'>__ENTRY_COUNT__</span><span class='topic-state-badge'>Категория неактивна</span></span>
                                        <span class='topic-description'>__DESCRIPTION__</span>
                                        __USER_BADGE__
                                    </span>
                                </button>
                                <div class='topic-actions'>
                                    <button class='topic-action topic-manage' type='button' data-id='__ID__' data-name='__NAME__' data-entry-count='__ENTRY_COUNT_VALUE__'>Открыть список</button>
                                    __ARCHIVE_BUTTON__
                                </div>
                            </article>
                )"

                row := StrReplace(row, "__ACTIVE_CLASS__", activeClass)
                row := StrReplace(row, "__USER_CLASS__", userClass)
                row := StrReplace(row, "__ID__", safeId)
                row := StrReplace(row, "__PRESSED__", pressed)
                row := StrReplace(row, "__NAME__", safeName)
                row := StrReplace(row, "__ENTRY_COUNT__", Dashboard.HtmlEscape(entryCountText))
                row := StrReplace(row, "__ENTRY_COUNT_VALUE__", entryCount)
                row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(category.description))
                row := StrReplace(row, "__USER_BADGE__", category.HasOwnProp("user") && category.user ?
                    "<span class='topic-meta'>Пользовательская</span>" : "")
                row := StrReplace(row, "__ARCHIVE_BUTTON__", archiveButton)
                html .= row
            }
            return html
        }

        static HotstringTotalEntryCount() {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            total := 0
            for category in HotstringSettings.categories
                total += HotstringEditor.CategoryEntryCount(category.id)
            return total
        }

        static HotstringSearchPlaceholder() {
            return "Сокращение, замена или категория"
        }

        static HotstringCategoryOptionsHtml() {
            defaultId := HotstringSettings.DefaultCategoryId()
            html := ""
            for category in HotstringSettings.categories {
                selected := category.id = defaultId ? " selected" : ""
                html .= "<option value='" Dashboard.HtmlEscape(category.id) "'" selected ">" Dashboard.HtmlEscape(category.name) "</option>"
            }
            html .= "<option value='__new__'>Новая категория...</option>"
            return html
        }

        static ArchiveStatusText() {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            count := HotstringSettings.archivedCategories.Length
            return count ? count " в архиве" : "Архив пуст"
        }

        static ArchiveHtml() {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            if (HotstringSettings.archivedCategories.Length = 0)
                return "<div class='archive-empty'>В архиве пока нет категорий.</div>"

            html := ""
            for category in HotstringSettings.archivedCategories
                html .= DashboardPanels.ArchiveRowHtml(category)
            return html
        }

        static ArchiveRowHtml(category) {
            count := HotstringEditor.ArchivedCategoryEntryCount(category.id)
            description := category.description != "" ? category.description : "Пользовательская категория сокращений."
            meta := count " " DashboardPanels.RussianPlural(count, "сокращение", "сокращения", "сокращений")
            row := "
            (
                                <article class='archive-row ui-card ui-card--raised'>
                                    <div class='archive-body'>
                                        <div class='archive-title-line'><span class='archive-title'>__NAME__</span><span class='topic-count'>__META__</span></div>
                                        <div class='archive-description'>__DESCRIPTION__</div>
                                    </div>
                                    <div class='archive-actions'>
                                        <button class='secondary-button archive-restore' type='button' data-id='__ID__' data-name='__NAME__'>Восстановить</button>
                                        __DELETE_BUTTON__
                                    </div>
                                </article>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(category.id))
            row := StrReplace(row, "__NAME__", Dashboard.HtmlEscape(category.name))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
            row := StrReplace(row, "__DELETE_BUTTON__", category.HasOwnProp("user") && category.user ?
                "<button class='secondary-button danger-button archive-delete' type='button' data-id='" Dashboard.HtmlEscape(
                    category.id) "' data-name='" Dashboard.HtmlEscape(category.name) "'>Удалить навсегда</button>" : "")
            return StrReplace(row, "__META__", Dashboard.HtmlEscape(meta))
        }

        static NamesPanelHtml() {
            html := ""
            for entry in NamesManager.Entries() {
                row := "
                (
                                    <article class='respondent-row ui-card ui-card--raised__CUSTOM_CLASS__' data-index='__INDEX__' data-default='__DEFAULT_NAME__'>
                                        <div class='respondent-field'>
                                            <span class='respondent-hotkey' title='Вставляет имя участника __INDEX__ в редакторе'><kbd>__KEY__</kbd></span>
                                            <span class='inline-completion-field'>
                                                <input class='respondent-input' data-inline-source='participantName' type='text' maxlength='80' autocomplete='off' spellcheck='false' data-index='__INDEX__' value='__NAME__' placeholder='__DEFAULT_NAME__' aria-label='Имя участника __INDEX__'>
                                            </span>
                                            <button class='secondary-button danger-button respondent-reset' type='button' data-index='__INDEX__'__RESET_DISABLED__>Сбросить</button>
                                        </div>
                                    </article>
                )"

                row := StrReplace(row, "__CUSTOM_CLASS__", entry.isCustom ? " is-custom" : "")
                row := StrReplace(row, "__INDEX__", entry.index)
                row := StrReplace(row, "__KEY__", Dashboard.HtmlEscape(entry.key))
                row := StrReplace(row, "__NAME__", Dashboard.HtmlEscape(entry.name))
                row := StrReplace(row, "__DEFAULT_NAME__", Dashboard.HtmlEscape(entry.defaultName))
                row := StrReplace(row, "__RESET_DISABLED__", entry.isCustom ? "" : " disabled")
                html .= row
            }
            return html
        }

        static NameCollectionStatusText() {
            count := NamesManager.CollectionCount()
            return count > 0 ? count " " DashboardPanels.RussianPlural(count, "имя", "имени", "имен") : "Пока пусто"
        }

        static NameCollectionPanelHtml() {
            entries := NamesManager.CollectionEntries()
            if (entries.Length = 0)
                return "<div class='name-collection-empty'>Дополнительных имен пока нет.</div>"

            html := ""
            for entry in entries
                html .= DashboardPanels.NameCollectionItemHtml(entry.name)
            return html
        }

        static NameCollectionItemHtml(name) {
            safeName := Dashboard.HtmlEscape(name)
            row := "
            (
                                    <article class='name-collection-item ui-card ui-card--raised' data-name='__NAME__'>
                                        <span class='name-collection-item-text'>__NAME__</span>
                                        <button class='secondary-button danger-button name-collection-remove' type='button' data-name='__NAME__'>Удалить</button>
                                    </article>
            )"

            return StrReplace(row, "__NAME__", safeName)
        }

        static MediaPanelHtml() {
            summary := MediaActions.Summary()
            html := "<p class='panel-intro'>Очистка убирает фоновый шум из записи. Ручные инструменты ниже сохраняют результат на рабочий стол. Автоматическая очистка перед расшифровкой включается в «Настройки» → «Расшифровка».</p>"
            html .= "<div class='settings-section-title'>Очистка звука</div>"
            html .= "<p class='panel-section-note'>Для аудиозаписей — два варианта. Для видео — замена звуковой дорожки без перекодирования картинки.</p>"
            html .= DashboardPanels.MediaActionToolRow(
                "mediaCleanAudio",
                "Очистить аудиозапись",
                "Сохраняет очищенный звук в M4A на рабочий стол.",
                "Выбрать аудио"
            )
            html .= DashboardPanels.MediaActionToolRow(
                "mediaCleanAudioMp4",
                "Очистить и сохранить как видео",
                "Тот же очищенный звук, но сразу в MP4 с чёрным экраном — удобно открыть в VLC.",
                "Выбрать аудио"
            )
            html .= DashboardPanels.MediaActionToolRow(
                "mediaCleanVideo",
                "Очистить звук в видео",
                "Оставляет исходную картинку, меняет только аудиодорожку на очищенную.",
                "Выбрать видео"
            )
            html .= "<div class='settings-section-title'>Подготовка для VLC</div>"
            html .= DashboardPanels.MediaActionToolRow(
                "mediaBlackVideo",
                "Аудио в MP4 для VLC",
                "Создаёт видео с чёрным экраном и исходным звуком без очистки. Если рядом лежит .srt, .vtt или .ass с тем же именем, копия субтитров появится рядом с MP4.",
                "Создать MP4"
            )
            html .= DashboardPanels.MediaActionToolRow(
                "mediaCompressVlc",
                "Облегчить видео для VLC",
                "Перекодирует видео в H.264/AAC с быстрым стартом, чтобы тяжёлые файлы проще открывались и перематывались.",
                "Облегчить"
            )
            html .= "<div class='settings-section-title'>Статус</div>"
            html .= DashboardPanels.MediaActionStatusHtml(summary)
            return html
        }

        static MediaActionToolRow(action, title, description, buttonText) {
            row := "
            (
                            <div class='settings-row settings-row--control media-tool-row'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-folder-value media-tool-description'>__DESCRIPTION__</span>
                                </span>
                                <span class='setting-folder-wrap'>
                                    <button class='secondary-button setting-action media-start-action' type='button' data-action='__ACTION__'>__BUTTON__</button>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__ACTION__", Dashboard.HtmlEscape(action))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
            return StrReplace(row, "__BUTTON__", Dashboard.HtmlEscape(buttonText))
        }

        static MediaActionStatusHtml(summary) {
            progressHidden := summary.progressVisible ? "" : " is-hidden"
            progressNow := summary.progressPercent >= 0 ? summary.progressPercent : ""
            progressWidth := summary.progressPercent >= 0 ? summary.progressPercent : 0
            outputDisabled := summary.hasOutput ? "" : " disabled"
            logDisabled := summary.hasLog ? "" : " disabled"
            stopDisabled := summary.canStop ? "" : " disabled"
            outputText := summary.outputPath != "" ? summary.outputPath : "Результатов пока нет."
            if (AppUtil.ObjectField(summary, "outputSize", "") != "")
                outputText .= " · " summary.outputSize

            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked media-status-row' id='mediaActionCard'>
                                <span class='setting-body'>
                                    <span class='setting-title' id='mediaActionTitle'>__TITLE__</span>
                                    <span class='setting-folder-value' id='mediaActionOutput'>__OUTPUT__</span>
                                    <span class='job-progress-wrap__PROGRESS_HIDDEN__' id='mediaActionProgressWrap'>
                                        <span class='job-progress-text' id='mediaActionProgressText'>__STATE__</span>
                                        <span class='job-progress job-progress--__PROGRESS_MODE____PROGRESS_CLASS__' id='mediaActionProgress' role='progressbar' aria-valuemin='0' aria-valuemax='100' aria-valuenow='__PROGRESS_NOW__'>
                                            <span class='job-progress-fill' id='mediaActionProgressFill' style='width: __PROGRESS_WIDTH__%;'></span>
                                        </span>
                                    </span>
                                </span>
                                <span class='setting-folder-wrap media-status-actions'>
                                    <button class='secondary-button setting-action' id='openMediaOutputButton' type='button' data-action='openMediaOutput'__OUTPUT_DISABLED__>Открыть результат</button>
                                    <button class='secondary-button setting-action' id='openMediaLogButton' type='button' data-action='openMediaLog'__LOG_DISABLED__>Открыть журнал</button>
                                    <button class='secondary-button setting-action' type='button' data-action='openDesktop'>Открыть рабочий стол</button>
                                    <button class='secondary-button danger-button setting-action' id='stopMediaActionButton' type='button' data-action='mediaStop'__STOP_DISABLED__>Остановить</button>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(summary.title))
            row := StrReplace(row, "__OUTPUT__", Dashboard.HtmlEscape(outputText))
            row := StrReplace(row, "__STATE__", Dashboard.HtmlEscape(summary.state))
            row := StrReplace(row, "__PROGRESS_HIDDEN__", progressHidden)
            row := StrReplace(row, "__PROGRESS_MODE__", Dashboard.HtmlEscape(summary.progressMode))
            row := StrReplace(row, "__PROGRESS_CLASS__", summary.progressPercent >= 0 ? " job-progress--determinate" : "")
            row := StrReplace(row, "__PROGRESS_NOW__", progressNow)
            row := StrReplace(row, "__PROGRESS_WIDTH__", progressWidth)
            row := StrReplace(row, "__OUTPUT_DISABLED__", outputDisabled)
            row := StrReplace(row, "__LOG_DISABLED__", logDisabled)
            return StrReplace(row, "__STOP_DISABLED__", stopDisabled)
        }

        static VSCodeSettingsHtml(_sectionClass := "settings-section-title") {
            html := DashboardPanels.VSCodeSettingsGroupOpen("Автодополнение и интерфейс", false)
            for _, id in ["hotstringHintBadgeMaxMatches", "hotstringHintEditorBadgeEnabled", "workbenchNavMenuEnabled",
                "hotstringHintMinPrefixLength", "minAutocompletePrefixLength", "inlineAutocompleteEnabled",
                "hotstringHintStatusBarEnabled", "centeredLayoutOnStartup"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
                else {
                    setting := VSCodeExtensionSettings.NumberSetting(id)
                    if IsObject(setting)
                        html .= DashboardPanels.VSCodeSettingNumberRow(setting)
                }
            }
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.VSCodeSettingsGroupOpen("Ввод при наборе", false)
            for _, id in ["wrongLayoutCorrectionEnabled", "hyphenCorrectionEnabled", "emDashCorrectionEnabled", "doubleSpaceCommaEnabled",
                "typingPunctuationEnabled", "paragraphEndPeriodOnEnterEnabled", "russianQuoteCorrectionEnabled", "formatAdjacentTimecodes"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
            }
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.VSCodeSettingsGroupOpen("Капитализация", false)
            for _, id in ["capitalizationCorrectionEnabled", "capitalizationCorrectionTwoInitialCapsEnabled",
                "capitalizationCorrectionApostropheCapsEnabled", "capitalizationCorrectionTrailingUppercaseBeforeCommaEnabled",
                "capitalizationCorrectionNamesEnabled", "capitalizationCorrectionSentenceStartsEnabled"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
            }
            html .= DashboardPanels.VSCodeCapitalizationExceptionsRow()
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.VSCodeSettingsGroupOpen("Подсветка расшифровки", false)
            for _, id in ["speakerLabelHighlightEnabled", "timecodeHighlightEnabled", "duplicateSpeakerHighlightEnabled"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
            }
            for setting in VSCodeExtensionSettings.ColorSettings()
                html .= DashboardPanels.VSCodeSettingColorRow(setting)
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.VSCodeSettingsGroupOpen("Проверка текста", false)
            for _, id in ["problemStatusBarEnabled", "repeatedWordHighlightEnabled", "russianSpellingEnabled", "sageCorrectionEnabled",
                "paragraphPunctuationCheckEnabled", "transcriptAutocorrectRulesEnabled"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
            }
            setting := VSCodeExtensionSettings.NumberSetting("sageBatchSize")
            if IsObject(setting)
                html .= DashboardPanels.VSCodeSettingNumberRow(setting)
            html .= DashboardPanels.VSCodeIgnorePairsRow()
            html .= DashboardPanels.VSCodeSageCorrectionIgnoreWordsRow()
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            html .= DashboardPanels.SpellingReplacementsHtml()

            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Роли и участники", false, "settingsParticipantNames")
            for _, id in ["participantDictionaryAutocompleteEnabled", "expandSpeakerRolesOnBlankLine", "expandParticipantDigitsOnBlankLine"] {
                setting := VSCodeExtensionSettings.BooleanSetting(id)
                if IsObject(setting)
                    html .= DashboardPanels.VSCodeSettingToggleRow(setting)
            }
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            return html
        }

        static SettingsCollapsibleGroupOpen(title, openByDefault := false, sectionId := "", badgeText := "", badgeId := "", resetAction := "", quickActionKey := "", quickFocusSelector := "") {
            openAttr := openByDefault ? " open" : ""
            idAttr := sectionId != "" ? " id='" Dashboard.HtmlEscape(sectionId) "'" : ""
            badgeHtml := ""
            if (badgeText != "" || badgeId != "") {
                badgeIdAttr := badgeId != "" ? " id='" Dashboard.HtmlEscape(badgeId) "'" : ""
                badgeHtml := "<span class='settings-group-badge'" badgeIdAttr ">" Dashboard.HtmlEscape(badgeText) "</span>"
            }
            actionsHtml := ""
            if (resetAction != "") {
                actionsHtml := "<span class='vscode-settings-group-actions'>"
                    . "<span class='settings-group-reset setting-action' role='button' tabindex='0' data-action='" Dashboard.HtmlEscape(resetAction) "' title='Сбросить' aria-label='Сбросить'></span>"
                    . "</span>"
            }
            quickAttrs := ""
            quickActionKey := StrLower(Trim(quickActionKey))
            if (quickActionKey != "") {
                quickAttrs := " data-quick-action='true' data-quick-action-key='" Dashboard.HtmlEscape(quickActionKey) "'"
                if (Trim(quickFocusSelector) != "")
                    quickAttrs .= " data-quick-focus='" Dashboard.HtmlEscape(Trim(quickFocusSelector)) "'"
            }
            return "<details class='vscode-settings-group'" idAttr openAttr ">"
                . "<summary class='vscode-settings-group-toggle'" quickAttrs ">"
                . "<span class='vscode-settings-group-toggle-row'>"
                . "<span class='vscode-settings-group-title'>" Dashboard.HtmlEscape(title) "</span>"
                . badgeHtml
                . actionsHtml
                . "</span>"
                . "</summary>"
                . "<div class='vscode-settings-group-body'>"
        }

        static VSCodeSettingsGroupOpen(title, openByDefault := false) {
            return DashboardPanels.SettingsCollapsibleGroupOpen(title, openByDefault)
        }

        static VSCodeSettingsGroupClose() {
            return "</div></details>"
        }

        static VSCodeSettingToggleRow(setting) {
            enabled := VSCodeExtensionSettings.ReadBool(setting)
            checked := enabled ? " checked" : ""
            control := DashboardPanels.SettingSwitchControl(
                "<input class='vscode-setting-checkbox feature-toggle' id='vscode-setting-__ID__' type='checkbox' role='switch'"
                . " aria-labelledby='vscode-setting-__ID__-title' aria-describedby='vscode-setting-__ID__-description'"
                . " data-id='__ID__' data-default='__DEFAULT__'__CHECKED__>"
            )
            row := "
            (
                            <label class='settings-row settings-row--toggle vscode-setting-row__ACTIVE_CLASS__' for='vscode-setting-__ID__'>
                                <span class='setting-body'>
                                    <span class='setting-title' id='vscode-setting-__ID__-title'>__TITLE__</span>
                                    <span class='setting-folder-value' id='vscode-setting-__ID__-description'>__DESCRIPTION__</span>
                                </span>
                                __SWITCH__
                            </label>
            )"

            row := StrReplace(row, "__SWITCH__", control)
            row := StrReplace(row, "__ACTIVE_CLASS__", enabled ? " is-active" : "")
            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(setting.id))
            row := StrReplace(row, "__DEFAULT__", setting.default ? "1" : "0")
            row := StrReplace(row, "__CHECKED__", checked)
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(setting.title))
            return StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(setting.description))
        }

        static VSCodeSettingNumberRow(setting) {
            value := VSCodeExtensionSettings.ReadNumber(setting)
            row := "
            (
                            <div class='settings-row settings-row--control vscode-setting-row'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-folder-value'>__DESCRIPTION__</span>
                                </span>
                                <span class='setting-number-wrap'>
                                    <input class='vscode-setting-number' id='vscode-setting-__ID__' type='number' min='__MIN__' max='__MAX__' step='__STEP__' value='__VALUE__' data-id='__ID__' data-default='__DEFAULT__' aria-label='__TITLE__'>
                                    <span class='setting-number-suffix'>__SUFFIX__</span>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(setting.id))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(setting.title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(setting.description))
            row := StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
            row := StrReplace(row, "__DEFAULT__", Dashboard.HtmlEscape(setting.default))
            row := StrReplace(row, "__MIN__", Dashboard.HtmlEscape(setting.min))
            row := StrReplace(row, "__MAX__", Dashboard.HtmlEscape(setting.max))
            row := StrReplace(row, "__STEP__", Dashboard.HtmlEscape(setting.step))
            return StrReplace(row, "__SUFFIX__", Dashboard.HtmlEscape(setting.suffix))
        }

        static VSCodeIgnorePairsRow() {
            value := VSCodeExtensionSettings.IgnorePairsText()
            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked vscode-ignore-row'>
                                <span class='setting-body'>
                                    <label class='setting-title' for='vscode-setting-repeatedWordIgnorePairs'>Исключения повторов</label>
                                    <span class='setting-folder-value' id='vscode-setting-repeatedWordIgnorePairs-description'>Слова или пары, которые не надо подсвечивать как повтор. Одна строка — одно исключение: например, «да» отключит «да да».</span>
                                </span>
                                <textarea class='vscode-setting-textarea' id='vscode-setting-repeatedWordIgnorePairs' aria-describedby='vscode-setting-repeatedWordIgnorePairs-description' data-id='repeatedWordIgnorePairs' data-default='' rows='5' spellcheck='false' placeholder='да&#10;ха ха&#10;Duran Duran'>__VALUE__</textarea>
                            </div>
            )"

            return StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
        }

        static VSCodeSageCorrectionIgnoreWordsRow() {
            value := VSCodeExtensionSettings.SageCorrectionIgnoreWordsText()
            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked vscode-ignore-row'>
                                <span class='setting-body'>
                                    <label class='setting-title' for='vscode-setting-sageCorrectionIgnoreWords'>Исключения Sage</label>
                                    <span class='setting-folder-value' id='vscode-setting-sageCorrectionIgnoreWords-description'>Слова и фразы, которые ручная проверка Sage не должна подчеркивать. Словарь имен и сокращения TypeMate учитываются автоматически; сюда добавляйте только ложные срабатывания модели.</span>
                                </span>
                                <textarea class='vscode-setting-textarea' id='vscode-setting-sageCorrectionIgnoreWords' aria-describedby='vscode-setting-sageCorrectionIgnoreWords-description' data-id='sageCorrectionIgnoreWords' data-default='' rows='5' spellcheck='false' placeholder='Русиля&#10;отъедать&#10;RRP'>__VALUE__</textarea>
                            </div>
            )"

            return StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
        }

        static SpellingReplacementsHtml() {
            return DashboardPanels.SettingsCollapsibleGroupOpen("Личные автозамены", false, "settingsSpellingReplacements")
                . "
                (
                    <div class='settings-row settings-row--control settings-row--stacked'>
                        <p class='setting-folder-value'>Здесь собраны пары из пункта «Всегда исправлять» в VS Code. Правила действуют при наборе.</p>
                        <form class='spelling-rule-form' id='spellingRuleAdd'>
                            <input class='vscode-setting-textarea' name='original' autocomplete='off' aria-label='Опечатка' placeholder='Опечатка' required maxlength='32'>
                            <input class='vscode-setting-textarea' name='replacement' autocomplete='off' aria-label='Замена' placeholder='Замена' required maxlength='32'>
                            <button class='secondary-button' type='submit'>Добавить</button>
                        </form>
                        <div id='spellingRuleList'></div>
                        <div id='spellingRuleStatus' class='section-message settings-message' role='status' aria-live='polite' hidden></div>
                    </div>
                )"
                . DashboardPanels.VSCodeSettingsGroupClose()
        }

        static VSCodeSettingColorRow(setting) {
            value := VSCodeExtensionSettings.ReadColor(setting)
            row := "
            (
                            <div class='settings-row settings-row--control vscode-setting-row vscode-color-row'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-folder-value'>__DESCRIPTION__</span>
                                </span>
                                <span class='vscode-setting-color-wrap'>
                                    <input class='vscode-setting-color' id='vscode-setting-__ID__' type='color' value='__VALUE__' data-id='__ID__' data-default='__DEFAULT__' aria-label='__TITLE__'>
                                    <span class='vscode-setting-color-value'>__VALUE__</span>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(setting.id))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(setting.title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(setting.description))
            row := StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
            return StrReplace(row, "__DEFAULT__", Dashboard.HtmlEscape(setting.default))
        }

        static VSCodeCapitalizationExceptionsRow() {
            value := VSCodeExtensionSettings.CapitalizationExceptionsText()
            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked vscode-ignore-row'>
                                <span class='setting-body'>
                                    <label class='setting-title' for='vscode-setting-capitalizationExceptions'>Исключения капитализации</label>
                                    <span class='setting-folder-value' id='vscode-setting-capitalizationExceptions-description'>Слова с особым регистром вроде iPhone и iOS. TypeMate подставит правильное написание вместо Iphone или Ios после реплики респондента и в других безопасных местах. Встроенный список уже включен; здесь можно добавить свои, по одному на строку.</span>
                                </span>
                                <textarea class='vscode-setting-textarea' id='vscode-setting-capitalizationExceptions' aria-describedby='vscode-setting-capitalizationExceptions-description' data-id='capitalizationExceptions' data-default='' rows='5' spellcheck='false' placeholder='ChatGPT&#10;Ozon&#10;Wildberries'>__VALUE__</textarea>
                            </div>
            )"

            return StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
        }

        static MediaSettingsHtml() {
            if !MediaFolderWatcher.initialized
                MediaFolderWatcher.Init()

            html := DashboardPanels.SettingToggleRow(
                "pipelineEnhanceAudio",
                "Улучшать звук перед расшифровкой",
                "Убирает шум перед распознаванием. Очистка занимает дополнительное время.",
                PipelineSettings.IsEnhanceAudioEnabled()
            )
            html .= DashboardPanels.SettingToggleRow(
                "vlcAutoSwitchEnhancedPlayback",
                "Автоматически включать улучшенную дорожку в VLC",
                "После обработки VLC переключится на запись с очищенным звуком.",
                VlcBehaviorSettings.IsAutoSwitchEnhancedPlaybackEnabled()
            )
            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Автосканирование папки", false)
            html .= DashboardPanels.SettingToggleRow(
                "mediaWatcherEnabled",
                "Автосканирование медиафайлов",
                "По умолчанию выключено. Если включить, TypeMate следит только за выбранной папкой (без подпапок) и при появлении нового аудио или видео открывает окно настройки распознавания. Запустить обработку вручную можно через TypeMate → «Расшифровать через ИИ» в меню файла. Файлы, которые уже лежали в папке при запуске, не трогаются.",
                MediaFolderWatcher.IsEnabled()
            )
            html .= DashboardPanels.SettingFolderRow(
                "Папка для медиафайлов",
                "По умолчанию — рабочий стол. Сканируется только эта папка.",
                MediaFolderWatcher.Folder()
            )
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            return html
        }

        static TranscriptTextRulesHtml() {
            punctuation := JobManager.PunctuationCommaSummary()
            autocorrect := JobManager.TranscriptAutocorrectSummary()
            fillers := JobManager.TranscriptFillerSummary()
            style := JobManager.TranscriptStyleSummary(false)
            styleBadge := style.count < 0
                ? "…"
                : (style.count = 0
                    ? "Список пуст."
                    : style.count " " JobManager.RussianCountWord(style.count, "название", "названия", "названий"))

            html := "<label class='transcript-list-search transcript-rules-global-search'>"
                . "<span class='visually-hidden'>Поиск по всем правилам расшифровки</span>"
                . "<input id='transcriptRulesSearch' type='search' autocomplete='off' spellcheck='false' placeholder='Поиск по всем правилам'>"
                . "</label>"
                . "<p class='settings-search-empty is-hidden transcript-rules-search-empty' id='transcriptRulesSearchEmpty' role='status' aria-live='polite'>Ничего не найдено.</p>"
            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Автозамены", false, "", autocorrect.preview, "transcriptAutocorrectValue", "resetTranscriptAutocorrect", "a", "#transcriptRulesSearch")
            ; Large rule editors are populated when opened or searched.
            styleEntries := style.count >= 0 && style.count <= 60 ? JobManager.TranscriptStyleDisplayRecords() : []
            autoEntries := autocorrect.entries.Length <= 60 ? autocorrect.entries : []
            html .= DashboardPanels.TranscriptAutocorrectRow(styleEntries, styleBadge, autoEntries)
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Очистка от речевого мусора", false, "", fillers.preview, "transcriptFillerValue", "resetTranscriptFillers", "s", "#transcriptRulesSearch")
            html .= DashboardPanels.TranscriptFillerRow()
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Пунктуация", false, "", punctuation.preview, "punctuationCommaValue", "resetPunctuationComma", "d", "#transcriptRulesSearch")
            html .= DashboardPanels.PunctuationCommaRulesRow(punctuation.entries)
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Предложения из VS Code", false, "subtitleCorrectionSection")
            html .= "<div class='subtitle-correction-row'>"
                . "<span class='setting-folder-value' id='subtitleCorrectionStatus' role='status' aria-live='polite'>Список появится после двух повторений в одном документе.</span>"
                . "<button id='subtitleCorrectionRefresh' class='secondary-button' type='button'>Обновить</button>"
                . "</div><div id='subtitleCorrectionList' class='transcript-autocorrect-list'></div>"
            html .= DashboardPanels.VSCodeSettingsGroupClose()
            return html
        }

        static PunctuationCommaRulesRow(entries) {
            return "<div class='punctuation-comma-settings'>"
                . "<div class='punctuation-comma-list' id='punctuationCommaList' data-ui-paint-toggle>"
                . DashboardPanels.PunctuationCommaRulesListHtml(entries)
                . "</div>"
                . "</div>"
        }

        static PunctuationCommaRulesListHtml(entries) {
            if !IsObject(entries) || entries.Length = 0
                return "<div class='transcript-autocorrect-empty'>Список пуст.</div>"

            groups := []
            groupByCategory := Map()
            for entry in entries {
                category := entry.HasOwnProp("category") ? Trim(entry.category) : ""
                if (category = "")
                    category := "Прочее"
                if !groupByCategory.Has(category) {
                    group := { title: category, entries: [] }
                    groupByCategory[category] := group
                    groups.Push(group)
                }
                groupByCategory[category].entries.Push(entry)
            }

            html := ""
            for group in groups
                html .= DashboardPanels.PunctuationCommaCategoryGroupHtml(group.title, group.entries)
            return html
        }

        static PunctuationCommaCategoryGroupHtml(title, entries) {
            count := IsObject(entries) ? entries.Length : 0
            safeTitle := Dashboard.HtmlEscape(title != "" ? title : "Правила")
            searchParts := [title]
            itemsHtml := ""
            if IsObject(entries) {
                for entry in entries {
                    itemsHtml .= DashboardPanels.PunctuationCommaToggleRow(entry)
                    searchParts.Push(entry.title " " entry.description " " entry.connector)
                }
            }
            meta := count = 1 ? "1 правило" : (count >= 2 && count <= 4 ? count " правила" : count " правил")
            safeSearch := Dashboard.HtmlEscape(DashboardPanels.JoinPlain(searchParts, " "))
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(DashboardPanels.JoinPlain(searchParts, " ")))
            return "<details class='transcript-autocorrect-group punctuation-comma-group' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
                . "<summary class='transcript-autocorrect-group-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>" safeTitle "</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items punctuation-comma-group-items'>" itemsHtml "</div>"
                . "</details>"
        }

        static PunctuationCommaToggleRow(entry) {
            checked := entry.enabled ? " checked" : ""
            activeClass := entry.enabled ? " is-active" : ""
            safeSearch := Dashboard.HtmlEscape(entry.title " " entry.description " " entry.connector)
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(entry.title " " entry.description " " entry.connector))
            return "<label class='punctuation-comma-row" activeClass "' for='setting-" Dashboard.HtmlEscape(entry.settingId) "' data-ui-paint-toggle-item data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
                . "<input class='setting-checkbox' id='setting-" Dashboard.HtmlEscape(entry.settingId) "' type='checkbox' data-id='" Dashboard.HtmlEscape(entry.settingId) "' data-off-state='Выключено' data-on-state='Включено'" checked ">"
                . "<span class='setting-body'>"
                . "<span class='setting-title'>" Dashboard.HtmlEscape(entry.title) "</span>"
                . "<span class='setting-description'>" Dashboard.HtmlEscape(entry.description) "</span>"
                . "</span>"
                . "</label>"
        }

        static VSCodePanelHtml() {
            return DashboardPanels.VSCodeSettingsHtml()
        }

        static SettingsHtml() {
            if !StartupSettings.initialized
                StartupSettings.Init()
            if !DashboardWindowSettings.initialized
                DashboardWindowSettings.Init()
            if !NotificationSettings.initialized
                NotificationSettings.Init()
            if !VlcBehaviorSettings.initialized
                VlcBehaviorSettings.Init()

            html := DashboardPanels.SettingsCollapsibleGroupOpen("VLC", false, "settingsVlcSection")
            html .= DashboardPanels.SettingToggleRow(
                "vlcLayoutWithVscode",
                "VLC по двойному Esc",
                "Двойной Esc ставит VLC на основной монитор поверх окон или сворачивает его.",
                VlcBehaviorSettings.IsLayoutWithVscodeEnabled()
            )
            html .= DashboardPanels.SettingNumberRow(
                "vlcLayoutTopOffset",
                "Отступ VLC сверху",
                "Расстояние от верхней границы рабочей области основного монитора в режиме двойного Esc.",
                VlcBehaviorSettings.LayoutTopOffsetValue(),
                "0",
                "400",
                "1",
                "px"
            )
            html .= DashboardPanels.SettingNumberRow(
                "vlcLayoutWidthPercent",
                "Ширина окна VLC",
                "Доля ширины рабочей области основного монитора в режиме двойного Esc.",
                VlcBehaviorSettings.FormatPercent(VlcBehaviorSettings.LayoutWidthPercentValue()),
                "20",
                "100",
                "0.1",
                "%"
            )
            html .= DashboardPanels.SettingNumberRow(
                "vlcLayoutHeightPercent",
                "Высота окна VLC",
                "Доля высоты рабочей области основного монитора в режиме двойного Esc.",
                VlcBehaviorSettings.FormatPercent(VlcBehaviorSettings.LayoutHeightPercentValue()),
                "20",
                "100",
                "0.1",
                "%"
            )
            html .= DashboardPanels.SettingNumberRow(
                "vlcPauseBackstepSeconds",
                "Отмотка при паузе",
                "На сколько секунд видео отматывается назад при постановке на паузу.",
                VlcBehaviorSettings.FormatSeconds(VlcBehaviorSettings.PauseBackstepSecondsValue()),
                "0",
                "10",
                "0.05",
                "сек."
            )
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Приложения по умолчанию", false)
            html .= "
            (
                                <div class='settings-actions'>
                                    <button class='secondary-button setting-action' type='button' data-action='defaultMediaApp'>Медиа в VLC</button>
                                    <button class='secondary-button setting-action' type='button' data-action='defaultTextApp'>Текст в VS Code</button>
                                </div>
            )"
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            html .= DashboardPanels.SettingsCollapsibleGroupOpen("Обслуживание", false)
            html .= "
            (
                                <div class='settings-actions'>
                                    <button class='secondary-button setting-action' type='button' data-action='openDataDir'>Открыть папку данных</button>
                                    <button class='secondary-button setting-action' type='button' data-action='openErrorLog'>Открыть лог ошибок</button>
                                    <button class='secondary-button danger-button setting-action' type='button' data-action='resetFactorySettings'>Сбросить настройки</button>
                                    <button class='secondary-button danger-button setting-action' type='button' data-action='deleteAllJobs' data-job-list-action hidden>Удалить все записи</button>
                                </div>
            )"
            html .= DashboardPanels.VSCodeSettingsGroupClose()

            everyday := DashboardPanels.SettingsCollapsibleGroupOpen("Основное", true, "settingsGeneralSection")
            everyday .= DashboardPanels.SettingToggleRow(
                "autoStartWithWindows",
                "Автозапуск с Windows",
                "Запускать TypeMate при входе в Windows.",
                StartupSettings.IsEnabled()
            )
            everyday .= DashboardPanels.SettingToggleRow(
                "dashboardOpenOnActiveMonitor",
                "Открывать дашборд на активном экране",
                "Показывать окно TypeMate на экране, с которым вы сейчас работаете.",
                DashboardWindowSettings.IsOpenOnActiveMonitorEnabled(),
                "Главный экран",
                "Активный экран"
            )
            everyday .= DashboardPanels.SettingSelectRow(
                "notificationCorner",
                "Положение уведомлений",
                "Где показывать всплывающие уведомления TypeMate.",
                NotificationSettings.Corner(),
                [{ value: "bottomRight", label: "Снизу справа" }, { value: "bottomLeft", label: "Снизу слева" }, { value: "topRight",
                    label: "Сверху справа" }, { value: "topLeft", label: "Сверху слева" }
                ]
            )
            everyday .= DashboardPanels.SettingNumberRow(
                "notificationDurationSeconds",
                "Длительность уведомлений",
                "Базовое время показа. Ошибки остаются дольше, при наведении таймер останавливается.",
                NotificationSettings.DurationSeconds(),
                "1",
                "30",
                "1",
                "сек"
            )
            everyday .= DashboardPanels.SettingToggleRow(
                "taskSoundsEnabled",
                "Звуки задач и вычитки",
                "Тихий звук после ручного исправления. Сигналы о завершении задач и сбоях ждут паузы в записи.",
                NotificationSettings.TaskSoundsEnabled()
            )
            everyday .= DashboardPanels.SettingToggleRow(
                "workflowTipsEnabled",
                "Подсказки по работе",
                "Показывать короткие подсказки TypeMate в VS Code.",
                WorkflowTips.Enabled()
            )
            everyday .= DashboardPanels.VSCodeSettingsGroupClose()
            everyday .= DashboardPanels.SettingsCollapsibleGroupOpen("Расшифровка", true, "settingsMediaSection")
            everyday .= DashboardPanels.MediaSettingsHtml()
            everyday .= DashboardPanels.VSCodeSettingsGroupClose()

            return everyday html
        }

        static DependenciesHtml() {
            pending := {mode: "checking", state: "Проверка", detail: "Статус обновится при открытии раздела."}
            statuses := Map("webview2", pending, "vlc", pending, "vibe", pending, "vibeModel", pending,
                "deepFilter", pending, "python", pending, "sage", pending)
            html := "<div class='settings-section-title'>Интерфейс</div>"
            html .= DashboardPanels.DependencyRow(
                "webview2",
                "WebView2 Runtime",
                statuses["webview2"],
                DashboardPanels.DependencyActionButton("installWebView2", "Установить", "missing,failed", statuses["webview2"].mode)
            )
            html .= "<div class='settings-section-title'>Видео и распознавание</div>"
            html .= DashboardPanels.DependencyRow(
                "vlc",
                "VLC Player",
                statuses["vlc"],
                DashboardPanels.DependencyActionButton("installVlc", "Установить", "missing", statuses["vlc"].mode)
                . DashboardPanels.DependencyActionButton("installVlc", "Переустановить", "warning,failed", statuses["vlc"].mode)
            )
            html .= DashboardPanels.DependencyRow(
                "deepFilter",
                "Модуль очистки звука",
                statuses["deepFilter"],
                DashboardPanels.DependencyActionButton("installDeepFilter", "Скачать", "missing,failed", statuses["deepFilter"].mode)
            )
            html .= DashboardPanels.DependencyRow(
                "vibeModel",
                "Модель распознавания",
                statuses["vibeModel"],
                DashboardPanels.DependencyActionButton("downloadVibeModel", "Скачать", "missing", statuses["vibeModel"].mode)
                . DashboardPanels.DependencyActionButton("redownloadVibeModel", "Перекачать", "warning,failed", statuses["vibeModel"].mode
                )
            )
            html .= DashboardPanels.DependencyRow(
                "vibe",
                "Распознавание речи",
                statuses["vibe"],
                DashboardPanels.DependencyActionButton("installVibe", "Установить", "missing", statuses["vibe"].mode)
                . DashboardPanels.DependencyActionButton("reinstallVibe", "Переустановить", "warning,failed", statuses["vibe"].mode)
            )

            html .= "<div class='settings-section-title'>Исправление текста</div>"
            html .= DashboardPanels.DependencyRow(
                "python",
                "Python 3",
                statuses["python"],
                DashboardPanels.DependencyActionButton("installSage", "Установить", "missing,failed", statuses["python"].mode)
            )
            html .= DashboardPanels.DependencyRow(
                "sage",
                "Sage",
                statuses["sage"],
                DashboardPanels.DependencyActionButton("installSage", "Установить", "missing,failed", statuses["sage"].mode)
                    . DashboardPanels.DependencyActionButton("reinstallSage", "Переустановить", "warning,failed", statuses["sage"].mode)
            )
            return html
        }

        static DependencyActionButton(action, label, visibleFor, mode) {
            visible := DashboardPanels.DependencyActionVisible(visibleFor, mode)
            row :=
                "<button class='secondary-button setting-action dependency-action-button' type='button' data-action='__ACTION__' data-visible-for='__VISIBLE_FOR__'__HIDDEN__>__LABEL__</button>"
            row := StrReplace(row, "__HIDDEN__", visible ? "" : " hidden")
            row := StrReplace(row, "__ACTION__", Dashboard.HtmlEscape(action))
            row := StrReplace(row, "__VISIBLE_FOR__", Dashboard.HtmlEscape(visibleFor))
            return StrReplace(row, "__LABEL__", Dashboard.HtmlEscape(label))
        }

        static DependencyActionVisible(visibleFor, mode) {
            for item in StrSplit(visibleFor, ",") {
                if (Trim(item) = mode)
                    return true
            }
            return false
        }

        static DependencyRow(id, title, status, actionsHtml) {
            progressVisible := status.HasOwnProp("progressVisible") ? status.progressVisible : false
            progressPercent := status.HasOwnProp("progressPercent") ? status.progressPercent : -1
            progressHidden := progressVisible ? "" : " is-hidden"
            progressWidth := progressPercent >= 0 ? progressPercent : 38
            progressNow := progressPercent >= 0 ? progressPercent : ""
            progressClass := progressPercent >= 0 ? " job-progress--determinate" : ""

            row := "
            (
                            <div class='settings-row settings-row--control dependency-row' data-dependency='__ID__'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-folder-value dependency-detail' id='dependency-__ID__-detail'>__DETAIL__</span>
                                    <span class='job-progress-wrap dependency-progress-wrap__PROGRESS_HIDDEN__' id='dependency-__ID__-progress-wrap'>
                                        <span class='job-progress job-progress--__MODE____PROGRESS_CLASS__' id='dependency-__ID__-progress' role='progressbar' aria-valuemin='0' aria-valuemax='100' aria-valuenow='__PROGRESS_NOW__'>
                                            <span class='job-progress-fill' id='dependency-__ID__-progress-fill' style='width: __PROGRESS_WIDTH__%;'></span>
                                        </span>
                                    </span>
                                </span>
                                <span class='dependency-actions'>
                                    <span class='dependency-state dependency-state--__MODE__' id='dependency-__ID__-state'>__STATE__</span>
                                    __ACTIONS__
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(id))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            row := StrReplace(row, "__DETAIL__", Dashboard.HtmlEscape(status.detail))
            row := StrReplace(row, "__MODE__", Dashboard.HtmlEscape(status.mode))
            row := StrReplace(row, "__STATE__", Dashboard.HtmlEscape(status.state))
            row := StrReplace(row, "__PROGRESS_HIDDEN__", progressHidden)
            row := StrReplace(row, "__PROGRESS_CLASS__", progressClass)
            row := StrReplace(row, "__PROGRESS_NOW__", progressNow)
            row := StrReplace(row, "__PROGRESS_WIDTH__", progressWidth)
            return StrReplace(row, "__ACTIONS__", actionsHtml)
        }

        static DependencyStatuses() {
            statuses := Map()
            statuses["webview2"] := DashboardPanels.WebView2DependencyStatus()
            statuses["vlc"] := DashboardPanels.VlcDependencyStatus()
            statuses["vibe"] := DashboardPanels.VibeDependencyStatus()
            statuses["vibeModel"] := DashboardPanels.VibeModelDependencyStatus()
            statuses["deepFilter"] := DashboardPanels.DeepFilterDependencyStatus()
            statuses["python"] := DashboardPanels.PythonDependencyStatus()
            statuses["sage"] := DashboardPanels.SageDependencyStatus()
            return statuses
        }

        static WebView2DependencyStatus() {
            loaderOk := false
            try loaderOk := FileExist(AppPaths.WebView2LoaderDll()) && FileGetSize(AppPaths.WebView2LoaderDll()) > 0
            catch
                loaderOk := false

            if WebView2Runtime.IsInstalled() && loaderOk {
                return {
                    mode: "ok",
                    state: "Установлено",
                    detail: "WebView2 Runtime найден. Рабочая панель может открываться."
                }
            }

            if WebView2Runtime.IsInstalled() && !loaderOk {
                return {
                    mode: "warning",
                    state: "Проблема",
                    detail: "Runtime найден, но отсутствует WebView2Loader.dll. Перезапустите TypeMate или переустановите программу из комплекта."
                }
            }

            return {
                mode: "missing",
                state: "Не установлен",
                detail: "Без WebView2 не откроется рабочая панель. Нужен интернет для установки."
            }
        }

        static VlcDependencyStatus() {
            installed := VlcSetup.FindInstallation()
            if installed.found {
                outdated := installed.version != "" && VibeSetup.CompareVersions(installed.version, VlcSetup.requiredVersion
                ) < 0
                return {
                    mode: outdated ? "warning" : "ok",
                    state: outdated ? "Проблема" : "Установлено",
                    detail: outdated
                        ? "Установлен VLC " installed.version ", требуется " VlcSetup.requiredVersion "+. Нажмите «Переустановить», TypeMate скачает подходящую версию."
                            : "VLC " (installed.version != "" ? installed.version : "найден") ". " installed.path
                }
            }
            return {
                mode: "missing",
                state: "Не установлен",
                detail: "VLC не найден. TypeMate может скачать и настроить его автоматически."
            }
        }

        static VibeDependencyStatus() {
            if VibeSetup.installPid && ProcessExist(VibeSetup.installPid) {
                return {
                    mode: "running",
                    state: "Установка",
                    detail: "Идёт установка модуля распознавания."
                }
            }

            installed := VibeSetup.FindInstallation()
            if installed.found {
                outdated := VibeSetup.IsOutdated(installed)
                return {
                    mode: outdated ? "warning" : "ok",
                    state: outdated ? "Проблема" : "Установлено",
                    detail: outdated
                        ? "Версия " installed.version " устарела. Нажмите «Переустановить», если распознавание работает нестабильно."
                            : "Установлено" (installed.version != "" ? ", версия " installed.version : ".")
                }
            }
            return {
                mode: "missing",
                state: "Не установлен",
                detail: "Модуль распознавания не найден. Нужен для расшифровки аудио и видео."
            }
        }

        static VibeModelDependencyStatus() {
            if VibeSetup.modelDownloadPid && ProcessExist(VibeSetup.modelDownloadPid) {
                percent := VibeSetup.ModelProgressPercent()
                return {
                    mode: "running",
                    state: "Загрузка",
                    detail: percent >= 0 ? "Скачивается модель: " percent "%." : "Скачивается модель распознавания.",
                    progressVisible: true,
                    progressPercent: percent
                }
            }

            modelPath := VibeSetup.FindModel()
            if (modelPath != "") {
                return {
                    mode: "ok",
                    state: "Установлено",
                    detail: "Модель скачана и готова к работе."
                }
            }

            modelFailure := DashboardPanels.VibeModelFailureMessage()
            if (modelFailure != "") {
                return {
                    mode: "failed",
                    state: "Проблема",
                    detail: modelFailure
                }
            }

            return {
                mode: "missing",
                state: "Не скачана",
                detail: "Модель распознавания не найдена."
            }
        }

        static VibeModelFailureMessage() {
            path := VibeSetup.ModelProgressPath()
            if !FileExist(path)
                return ""

            try text := FileRead(path, "UTF-8")
            catch
                return ""

            if !RegExMatch(text, '"status"\s*:\s*"failed"')
                return ""

            if RegExMatch(text, '"message"\s*:\s*"((?:\\"|[^"])*)"', &match)
                return StrReplace(match[1], '\"', '"')

            return "Модель не загрузилась. Нажмите «Перекачать»."
        }

        static DeepFilterDependencyStatus() {
            if DeepFilterSetup.downloadPid && ProcessExist(DeepFilterSetup.downloadPid) {
                percent := DeepFilterSetup.DownloadProgressPercent()
                message := DeepFilterSetup.DownloadProgressMessage()
                detail := message != ""
                    ? message
                    : (percent >= 0
                        ? "Скачивается очистка звука: " percent "%."
                        : "Скачивается модуль очистки звука.")
                return {
                    mode: "running",
                    state: "Загрузка",
                    detail: detail,
                    progressVisible: true,
                    progressPercent: percent
                }
            }

            installed := DeepFilterSetup.FindInstallation()
            if installed.found {
                return {
                    mode: "ok",
                    state: "Установлено",
                    detail: "Установлено" (installed.version != "" ? ", версия " installed.version : ".")
                }
            }

            progress := DeepFilterSetup.ReadDownloadProgress()
            if (progress.status = "failed") {
                return {
                    mode: "failed",
                    state: "Проблема",
                    detail: progress.message != ""
                        ? progress.message
                        : "Модуль очистки звука не загрузился. Нажмите «Скачать» ещё раз."
                }
            }

            return {
                mode: "missing",
                state: "Не скачан",
                detail: "Модуль очистки звука не найден. Скачается автоматически при первой записи с включенным улучшением звука или по кнопке «Скачать»."
            }
        }

        static PythonDependencyStatus() {
            python := SageSetup.FindPython()
            if (python != "") {
                return {
                    mode: "ok",
                    state: "Установлено",
                    detail: python
                }
            }

            setupProgress := SageSetup.DependencyProgressView()
            if IsObject(setupProgress) {
                progress := SageSetup.ReadProgress()
                detail := progress.phase = "python" || progress.phase = "bootstrap"
                    ? (progress.message != "" ? progress.message : "Устанавливаю Python 3…")
                    : "Ожидаю завершения установки Python 3…"
                return {
                    mode: "running",
                    state: "Установка",
                    detail: detail,
                    progressVisible: progress.phase = "python" || progress.phase = "bootstrap",
                    progressPercent: setupProgress.progressPercent
                }
            }

            if SageSetup.ReadyMarkerExists() {
                return {
                    mode: "warning",
                    state: "Перезапуск",
                    detail: "Python 3 установлен, но TypeMate пока не видит его. Перезапустите приложение."
                }
            }

            failure := SageSetup.FailureMessage()
            if (failure != "") {
                return {
                    mode: "failed",
                    state: "Проблема",
                    detail: failure
                }
            }

            return {
                mode: "missing",
                state: "Не найден",
                detail: "TypeMate установит Python 3 автоматически при первом запуске."
            }
        }

        static SageDependencyStatus() {
            setupProgress := SageSetup.DependencyProgressView()
            if IsObject(setupProgress)
                return setupProgress

            status := SageSetup.Status()
            if (status.mode = "ready") {
                return {
                    mode: "ok",
                    state: "Готов",
                    detail: status.detail
                }
            }
            if (status.mode = "running") {
                return {
                    mode: "running",
                    state: "Установка",
                    detail: status.detail,
                    progressVisible: true,
                    progressPercent: SageSetup.ReadProgress().percent
                }
            }
            if (status.mode = "failed") {
                return {
                    mode: "failed",
                    state: "Проблема",
                    detail: status.detail
                }
            }

            return {
                mode: "missing",
                state: "Не готов",
                detail: status.detail
            }
        }

        static SageFailureMessage() {
            return SageSetup.FailureMessage()
        }

        static DependencyStatusesJson(statuses) {
            json := "{"
            first := true
            for id, status in statuses {
                if !first
                    json .= ","
                first := false
                json .= '"' Dashboard.JsonEscape(id) '":{'
                json .= '"mode":"' Dashboard.JsonEscape(status.mode) '",'
                json .= '"state":"' Dashboard.JsonEscape(status.state) '",'
                json .= '"detail":"' Dashboard.JsonEscape(status.detail) '",'
                json .= '"progressVisible":' (status.HasOwnProp("progressVisible") && status.progressVisible ? "true" : "false") ","
                json .= '"progressPercent":' (status.HasOwnProp("progressPercent") ? status.progressPercent : -1)
                json .= "}"
            }
            json .= "}"
            return json
        }

        static SettingFolderRow(title, description, folderPath) {
            row := "
            (
                            <div class='settings-row settings-row--control'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-description'>__DESCRIPTION__</span>
                                    <span class='setting-folder-value' id='watchFolderValue'>__FOLDER__</span>
                                </span>
                                <span class='setting-folder-wrap'>
                                    <button class='secondary-button setting-action' type='button' data-action='chooseWatchFolder'>Выбрать папку</button>
                                    <button class='secondary-button setting-action' type='button' data-action='openWatchFolder'>Открыть папку</button>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
            return StrReplace(row, "__FOLDER__", Dashboard.HtmlEscape(folderPath))
        }

        static JobPanelHtml() {
            return DashboardPanels.JobListHtml()
                . DashboardPanels.SettingsCollapsibleGroupOpen("Правила автосубтитров", false, "", "", "", "", "w", "#transcriptRulesSearch")
                . "<div id='jobTranscriptRulesSection'>" DashboardPanels.TranscriptTextRulesHtml() "</div>"
                . DashboardPanels.VSCodeSettingsGroupClose()
        }

        static JobListHtml() {
            return "<div class='job-list' id='jobList' aria-busy='true'><div class='job-empty' role='status'>Загрузка записей…</div></div>"
        }

        static TranscriptStyleGroupHtml(entries := "", badgeText := "") {
            if !IsObject(entries)
                entries := JobManager.TranscriptStyleDisplayRecords()

            return "<details class='transcript-autocorrect-group transcript-style-root-group' id='transcriptStyleGroup'>"
                . "<summary class='transcript-autocorrect-group-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>Словарь названий</span>"
                . "<span class='transcript-autocorrect-group-meta' id='transcriptStyleValue'>" Dashboard.HtmlEscape(badgeText) "</span>"
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items transcript-style-root-items'>"
                . DashboardPanels.TranscriptStyleRow(entries)
                . "</div>"
                . "</details>"
        }

        static TranscriptStyleRow(entries := "") {
            if !IsObject(entries)
                entries := JobManager.TranscriptStyleDisplayRecords()

            canonicalOptions := ""
            for option in JobManager.TranscriptStyleCanonicalOptions()
                canonicalOptions .= "<option value='" Dashboard.HtmlEscape(option.value) "' label='" Dashboard.HtmlEscape(option.label
                ) "'></option>"

            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked transcript-style-settings'>
                                <section class='transcript-rules-composer' aria-label='Новое правило словаря названий'>
                                    <div class='transcript-rules-section-label'>Новое правило</div>
                                    <form class='transcript-style-form' id='transcriptStyleForm'>
                                        <label>
                                            <span class='visually-hidden'>Как распознано</span>
                                            <input id='transcriptStyleVariant' type='text' autocomplete='off' spellcheck='false' placeholder='как распознано' aria-label='Как распознано'>
                                        </label>
                                        <label>
                                            <span class='visually-hidden'>Исправить на</span>
                                            <span class='inline-completion-field'>
                                                <input id='transcriptStyleCanonical' data-inline-source='style' type='text' autocomplete='off' spellcheck='false' placeholder='исправить на' aria-label='Исправить на'>
                                            </span>
                                            <datalist id='transcriptStyleCanonicalOptions'>__CANONICAL_OPTIONS__</datalist>
                                        </label>
                                        <button class='primary-button' id='transcriptStyleAddButton' type='submit'>Добавить</button>
                                    </form>
                                </section>
                                <section class='transcript-rules-browser transcript-style-browser' aria-label='Правила словаря названий'>
                                    <div class='transcript-style-list transcript-autocorrect-list' id='transcriptStyleList'>__LIST__</div>
                                </section>
                            </div>
            )"

            row := StrReplace(row, "__CANONICAL_OPTIONS__", canonicalOptions)
            return StrReplace(row, "__LIST__", DashboardPanels.TranscriptStyleListHtml(entries))
        }

        static TranscriptStyleListHtml(entries) {
            if !IsObject(entries) || entries.Length = 0
                return "<div class='transcript-style-empty'>Список пуст.</div>"

            groups := Map()
            descriptions := Map()
            groupOrder := []
            for entry in entries {
                category := entry.HasOwnProp("primaryCategory") && Trim(entry.primaryCategory) != ""
                    ? entry.primaryCategory
                    : "Без категории"
                if !groups.Has(category) {
                    groups[category] := []
                    descriptions[category] := entry.HasOwnProp("categoryDescription") ? entry.categoryDescription : ""
                    groupOrder.Push(category)
                }
                groups[category].Push(entry)
            }

            sortedCategories := HotstringEditor.SortTextArray(groupOrder)
            orderedCategories := []
            if groups.Has("Ручные варианты")
                orderedCategories.Push("Ручные варианты")
            for category in sortedCategories {
                if (category != "Ручные варианты")
                    orderedCategories.Push(category)
            }

            html := ""
            for category in orderedCategories {
                html .= DashboardPanels.TranscriptStyleCategoryHtml(category, descriptions[category], groups[category])
            }
            return html
        }

        static TranscriptStyleCategoryHtml(category, description, entries) {
            count := IsObject(entries) ? entries.Length : 0
            if (count = 0)
                return ""

            itemsHtml := ""
            for entry in entries {
                itemsHtml .= DashboardPanels.TranscriptStyleRuleHtml(entry)
            }
            baseSearch := category " " description
            meta := count " " JobManager.RussianCountWord(count, "название", "названия", "названий")
            return "<details class='transcript-autocorrect-group transcript-style-category-group' data-category='" Dashboard.HtmlEscape(category)
                . "' data-base-search='" Dashboard.HtmlEscape(baseSearch)
                . "' data-base-search-key='" Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(baseSearch))
                . "'>"
                . "<summary class='transcript-autocorrect-group-toggle' title='" Dashboard.HtmlEscape(description) "'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>" Dashboard.HtmlEscape(category) "</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items transcript-style-category-items'>" itemsHtml "</div>"
                . "</details>"
        }

        static TranscriptStyleRuleHtml(entry) {
            canonical := entry.HasOwnProp("canonical") ? entry.canonical : ""
            automaticVariants := entry.HasOwnProp("automaticVariants") ? entry.automaticVariants : ""
            disabledAutomaticVariants := entry.HasOwnProp("disabledAutomaticVariants") ? entry.disabledAutomaticVariants : ""
            categories := entry.HasOwnProp("categories") ? entry.categories : ""
            sources := entry.HasOwnProp("sources") ? entry.sources : ""
            variantCount := entry.HasOwnProp("variantCount") ? entry.variantCount : 0
            automaticVariantCount := entry.HasOwnProp("automaticVariantCount") ? entry.automaticVariantCount : 0
            activeAutomaticVariantCount := entry.HasOwnProp("activeAutomaticVariantCount")
                ? entry.activeAutomaticVariantCount
                : automaticVariantCount
            disabledAutomaticVariantCount := entry.HasOwnProp("disabledAutomaticVariantCount")
                ? entry.disabledAutomaticVariantCount
                : 0
            manualEntries := entry.HasOwnProp("manualEntries") && IsObject(entry.manualEntries) ? entry.manualEntries : []
            manualCount := manualEntries.Length
            searchText := DashboardPanels.TranscriptStyleEntrySearchText(entry)
            baseSearch := automaticVariants " " canonical " " categories " " sources
            safeCanonical := Dashboard.HtmlEscape(canonical)
            meta := variantCount " " JobManager.RussianCountWord(variantCount, "вариант", "варианта", "вариантов")

            manualBadge := manualCount > 0
                ? "<span class='transcript-style-manual-badge'>ручных: " manualCount "</span>"
                : ""
            deleteAll := manualCount > 0
                ? "<span class='transcript-autocorrect-group-delete transcript-style-rule-delete-all' role='button' tabindex='0' data-canonical='" safeCanonical "' title='Удалить все ручные варианты' aria-label='Удалить все ручные варианты'></span>"
                : ""

            automaticHtml := ""
            if (automaticVariants != "") {
                previewLimit := 8
                toggle := automaticVariantCount > previewLimit
                    ? "<button class='secondary-button transcript-style-variants-toggle' type='button' aria-expanded='false'>Показать все</button>"
                    : ""
                disabledMeta := disabledAutomaticVariantCount > 0
                    ? "<span class='transcript-style-disabled-count'>отключено: " disabledAutomaticVariantCount "</span>"
                    : ""
                automaticHtml := "<section class='transcript-style-rule-section transcript-style-automatic-section' data-variants='" Dashboard.HtmlEscape(automaticVariants)
                    . "' data-disabled-variants='" Dashboard.HtmlEscape(disabledAutomaticVariants) "'>"
                    . "<div class='transcript-style-rule-section-title'><span class='transcript-style-section-heading'>Автоматические правила</span><span>" activeAutomaticVariantCount "</span>" disabledMeta "</div>"
                    . "<div class='transcript-style-automatic-variants'></div>"
                    . toggle
                    . "</section>"
            }

            manualItems := ""
            for manualEntry in manualEntries
                manualItems .= DashboardPanels.TranscriptStyleManualItemHtml(manualEntry)
            if (manualItems = "")
                manualItems := "<div class='transcript-style-manual-empty'>Ручных вариантов пока нет.</div>"

            sourceButton := InStr(sources, "сокращения") > 0
                ? "<button class='secondary-button transcript-style-open-source' type='button' data-canonical='" safeCanonical "'>Открыть в сокращениях</button>"
                : ""
            sourceLabel := InStr(sources, ",") > 0 ? "Источники: " : "Источник: "

            return "<details class='transcript-autocorrect-group transcript-style-rule-group' data-canonical='" safeCanonical
                . "' data-base-search='" Dashboard.HtmlEscape(baseSearch)
                . "' data-search-key='" Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(searchText)) "'>"
                . "<summary class='transcript-autocorrect-group-toggle transcript-style-rule-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>" safeCanonical "</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . manualBadge deleteAll
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items transcript-style-rule-items'>"
                . "<div class='transcript-style-rule-context'><span>" Dashboard.HtmlEscape(categories) "</span><span>" sourceLabel Dashboard.HtmlEscape(sources) "</span>"
                . DashboardPanels.TranscriptStyleMatchingOptionsHtml() "</div>"
                . automaticHtml
                . "<section class='transcript-style-rule-section transcript-style-manual-section'>"
                . "<div class='transcript-style-rule-section-title'><span class='transcript-style-section-heading'>Ручные правила</span><span>" manualCount "</span></div>"
                . "<div class='transcript-style-manual-list'>" manualItems "</div>"
                . "</section>"
                . "<div class='transcript-style-rule-actions'>"
                . "<button class='primary-button transcript-style-add-to-rule' type='button' data-canonical='" safeCanonical "'>Добавить ручной вариант</button>"
                . sourceButton
                . "</div>"
                . "</div>"
                . "</details>"
        }

        static TranscriptStyleManualItemHtml(entry) {
            variant := entry.HasOwnProp("variant") ? entry.variant : ""
            canonical := entry.HasOwnProp("canonical") ? entry.canonical : ""
            safeVariant := Dashboard.HtmlEscape(variant)
            safeCanonical := Dashboard.HtmlEscape(canonical)
            searchText := variant " " canonical " ручной вариант"
            return "<article class='transcript-autocorrect-item transcript-style-manual-item' data-original-variant='" safeVariant
                . "' data-original-canonical='" safeCanonical "' data-search='" Dashboard.HtmlEscape(searchText)
                . "' data-search-key='" Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(searchText)) "'>"
                . "<input class='transcript-autocorrect-source-input transcript-style-variant-input' type='text' autocomplete='off' spellcheck='false' value='" safeVariant "' aria-label='Как распознано'>"
                . "<span class='inline-completion-field'><input class='transcript-autocorrect-replacement-input transcript-style-canonical-input' data-inline-source='style' type='text' autocomplete='off' spellcheck='false' value='" safeCanonical "' aria-label='Исправить на'></span>"
                . "<button class='primary-button transcript-style-manual-save' type='button' disabled>Сохранить</button>"
                . "<button class='transcript-autocorrect-delete transcript-style-manual-delete' type='button' title='Удалить' aria-label='Удалить'>×</button>"
                . "</article>"
        }

        static TranscriptStyleMatchingOptionsHtml() {
            return "<span class='transcript-style-match-options' aria-label='Настройки сопоставления'>"
                . "<span class='transcript-style-match-option' title='Без учёта регистра'>Aa</span>"
                . "<span class='transcript-style-match-option' title='Только целое слово'>слово</span>"
                . "<span class='transcript-style-match-option' title='Учитываются безопасные формы слова'>формы</span>"
                . "</span>"
        }

        static TranscriptStyleEntrySearchText(entry) {
            return (entry.HasOwnProp("variants") ? entry.variants : "") " "
                . (entry.HasOwnProp("canonical") ? entry.canonical : "") " "
                . (entry.HasOwnProp("categories") ? entry.categories : "") " "
                . (entry.HasOwnProp("sources") ? entry.sources : "")
        }

        static TranscriptFillerRow() {
            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked transcript-filler-settings'>
                                <section class='transcript-rules-composer' aria-label='Новая фраза'>
                                    <div class='transcript-rules-section-label'>Новая фраза</div>
                                    <form class='transcript-filler-form' id='transcriptFillerForm'>
                                        <label>
                                            <span class='visually-hidden'>Фраза</span>
                                            <input id='transcriptFillerPhrase' type='text' autocomplete='off' spellcheck='false' placeholder='собственно говоря'>
                                        </label>
                                        <span class='transcript-filler-form-options'>
                                            <span>Режим</span>
                                            <span class='transcript-filler-form-options-row'>
                                                __FORM_OPTIONS__
                                            </span>
                                        </span>
                                        <button class='primary-button' id='transcriptFillerAddButton' type='submit'>Добавить</button>
                                    </form>
                                </section>
                                <section class='transcript-rules-browser' aria-label='Список фраз'>
                                    <div class='transcript-filler-list' id='transcriptFillerList'>__LIST__</div>
                                </section>
                            </div>
            )"

            return StrReplace(StrReplace(row, "__LIST__", DashboardPanels.TranscriptFillerListHtml(JobManager.TranscriptFillerSummary().entries
                )), "__FORM_OPTIONS__", DashboardPanels.TranscriptFillerOptionsHtml(JobManager.TranscriptFillerEntry("",
                JobManager.DefaultTranscriptFillerOptions())))
        }

        static TranscriptFillerListHtml(entries) {
            if (!IsObject(entries) || entries.Length = 0)
                return "<div class='transcript-filler-empty'>Список пуст.</div>"

            html := ""
            for entry in entries {
                entry := JobManager.TranscriptFillerEntry(entry)
                safePhrase := Dashboard.HtmlEscape(entry.phrase)
                safeFlags := Dashboard.HtmlEscape(JobManager.TranscriptFillerFlags(entry))
                html .= "<article class='transcript-filler-item' data-original='" safePhrase "' data-original-flags='" safeFlags "' data-search='" safePhrase "' data-search-key='" Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(entry.phrase)) "'>"
                html .= "<input class='transcript-filler-input' type='text' autocomplete='off' spellcheck='false' value='" safePhrase "' aria-label='Мусорная фраза'>"
                html .= DashboardPanels.TranscriptFillerOptionsHtml(entry)
                html .= "<button class='primary-button transcript-filler-save' type='button'>Сохранить</button>"
                html .=
                    "<button class='transcript-filler-delete' type='button' title='Удалить' aria-label='Удалить'>×</button>"
                html .= "</article>"
            }
            return html
        }

        static TranscriptFillerOptionsHtml(entry) {
            options := JobManager.NormalizeTranscriptFillerOptions(entry)
            html := "<span class='transcript-filler-options' role='group' aria-label='Режим удаления'>"
            html .= DashboardPanels.TranscriptFillerOptionHtml("commaStart", "фраза,", "Удалять вводные в начале (Ну, … / После точки: Как бы, …)", options.commaStart)
            html .= DashboardPanels.TranscriptFillerOptionHtml("commaMid", ", фраза ,", "Удалять вводные в запятых (…, как бы, …)", options.commaMid)
            html .= DashboardPanels.TranscriptFillerOptionHtml("commaEnd", ", фраза.", "Удалять вводные в конце (…, как бы. / …, получается?)", options.commaEnd)
            html .= DashboardPanels.TranscriptFillerOptionHtml("word", "фраза", "Удалять целое слово или фразу между любыми разделителями", options.word)
            return html "</span>"
        }

        static TranscriptFillerOptionHtml(option, label, title, active) {
            return "<button class='transcript-filler-option" (active ? " is-active" : "") "' type='button' data-filler-option='" Dashboard
                .HtmlEscape(option) "' aria-pressed='" (active ? "true" : "false") "' title='" Dashboard.HtmlEscape(title) "'>" Dashboard
                .HtmlEscape(label) "</button>"
        }

        static TranscriptAutocorrectRow(styleEntries, styleBadge, autoEntries) {
            row := "
            (
                            <div class='settings-row settings-row--control settings-row--stacked transcript-autocorrect-settings'>
                                <section class='transcript-rules-composer' aria-label='Новое правило'>
                                    <div class='transcript-rules-section-label'>Новое правило</div>
                                    <form class='transcript-autocorrect-form' id='transcriptAutocorrectForm'>
                                        <label>
                                            <span class='visually-hidden'>Искать</span>
                                            <input id='transcriptAutocorrectSource' type='text' autocomplete='off' spellcheck='false' placeholder='искать' aria-label='Искать'>
                                        </label>
                                        <label>
                                            <span class='visually-hidden'>Заменять на</span>
                                            <input id='transcriptAutocorrectReplacement' type='text' autocomplete='off' spellcheck='false' placeholder='заменять на' aria-label='Заменять на'>
                                        </label>
                                        <span class='transcript-autocorrect-form-options'>
                                            <span class='visually-hidden'>Режим</span>
                                            <span class='transcript-autocorrect-form-options-row'>
                                                __FORM_OPTIONS__
                                                <button class='transcript-autocorrect-option transcript-autocorrect-regex-help' id='transcriptAutocorrectRegexHelp' type='button' title='Памятка по регулярным выражениям' aria-label='Памятка по регулярным выражениям' aria-haspopup='dialog'>i</button>
                                            </span>
                                        </span>
                                        __FORM_TOPICS__
                                        <button class='primary-button' id='transcriptAutocorrectAddButton' type='submit'>Добавить</button>
                                    </form>
                                    <script type='application/json' id='transcriptTopicCategoriesJson'>__TOPIC_CATEGORIES__</script>
                                </section>
                                <section class='transcript-rules-browser' aria-label='Список автоправок'>
                                    __STYLE_GROUP__
                                    <div class='transcript-autocorrect-list' id='transcriptAutocorrectList'>__LIST__</div>
                                </section>
                            </div>
            )"

            row := StrReplace(row, "__STYLE_GROUP__", DashboardPanels.TranscriptStyleGroupHtml(styleEntries, styleBadge))
            initialList := autoEntries.Length
                ? DashboardPanels.TranscriptAutocorrectListHtml(autoEntries)
                : "<div class='transcript-autocorrect-empty' role='status'>Загрузка списка правил…</div>"
            row := StrReplace(row, "__LIST__", initialList)
            row := StrReplace(row, "__FORM_OPTIONS__", DashboardPanels.TranscriptAutocorrectOptionsHtml(JobManager.TranscriptAutocorrectEntry(
                "", "", JobManager.DefaultTranscriptAutocorrectOptions())))
            row := StrReplace(row, "__FORM_TOPICS__", DashboardPanels.TranscriptAutocorrectTopicsHtml([], "form", "transcriptAutocorrectFormTopics"))
            return StrReplace(row, "__TOPIC_CATEGORIES__", TranscriptionSetupDialog.TopicCategoriesJson())
        }

        static TranscriptAutocorrectListHtml(entries) {
            if !IsObject(entries) || entries.Length = 0
                return "<div class='transcript-autocorrect-empty'>Список пуст.</div>"

            entries := JobManager.SortTranscriptAutocorrectEntriesForDisplay(entries)
            groups := Map()
            singles := []
            blocks := []
            systemGroup := ""
            for entry in entries {
                groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
                if (groupId = "") {
                    singles.Push(entry)
                    continue
                }
                if JobManager.TranscriptAutocorrectIsSystemGroupId(groupId) {
                    if !IsObject(systemGroup) {
                        systemGroup := {
                            id: groupId,
                            lemma: entry.HasOwnProp("groupLemma") && entry.groupLemma != "" ? entry.groupLemma : JobManager.TranscriptAutocorrectSystemGroupLemma(),
                            entries: []
                        }
                    }
                    systemGroup.entries.Push(entry)
                    if (entry.HasOwnProp("groupLemma") && entry.groupLemma != "")
                        systemGroup.lemma := entry.groupLemma
                    continue
                }
                if !groups.Has(groupId) {
                    groups[groupId] := {
                        id: groupId,
                        lemma: entry.HasOwnProp("groupLemma") && entry.groupLemma != "" ? entry.groupLemma : entry.replacement,
                        entries: []
                    }
                    blocks.Push({ kind: "group", id: groupId })
                }
                groups[groupId].entries.Push(entry)
                if (entry.HasOwnProp("groupLemma") && entry.groupLemma != "")
                    groups[groupId].lemma := entry.groupLemma
            }

            singleFormGroups := []
            multiFormBlocks := []
            for block in blocks {
                group := groups[block.id]
                if (group.entries.Length = 1)
                    singleFormGroups.Push(group)
                else if (group.entries.Length >= 2)
                    multiFormBlocks.Push(block)
            }

            html := ""
            if IsObject(systemGroup) && systemGroup.entries.Length > 0
                html .= DashboardPanels.TranscriptAutocorrectSystemHtml(systemGroup)
            if (singles.Length > 0 || singleFormGroups.Length > 0)
                html .= DashboardPanels.TranscriptAutocorrectSinglesHtml(singles, singleFormGroups)
            for block in multiFormBlocks {
                group := groups[block.id]
                html .= DashboardPanels.TranscriptAutocorrectGroupHtml(group.lemma, group.entries, group.id)
            }
            return html
        }

        static TranscriptAutocorrectSystemHtml(group) {
            if !IsObject(group) || !IsObject(group.entries) || group.entries.Length = 0
                return ""
            count := group.entries.Length
            searchParts := []
            itemsHtml := ""
            for entry in group.entries {
                itemsHtml .= DashboardPanels.TranscriptAutocorrectItemHtml(entry)
                searchParts.Push(entry.source " " entry.replacement)
            }
            safeSearch := Dashboard.HtmlEscape(DashboardPanels.JoinPlain(searchParts, " "))
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(DashboardPanels.JoinPlain(searchParts, " ")))
            meta := count = 1 ? "1 автозамена" : (count >= 2 && count <= 4 ? count " автозамены" : count " автозамен")
            return "<details class='transcript-autocorrect-group transcript-autocorrect-system' data-group-id='" Dashboard.HtmlEscape(JobManager.TranscriptAutocorrectSystemGroupId()) "' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
                . "<summary class='transcript-autocorrect-group-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>" Dashboard.HtmlEscape(JobManager.TranscriptAutocorrectSystemGroupLemma()) "</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . "<span class='transcript-autocorrect-group-actions'>"
                . "<span class='transcript-autocorrect-group-reset' role='button' tabindex='0' title='Восстановить заводские' aria-label='Восстановить заводские'></span>"
                . "</span>"
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items'>" itemsHtml "</div>"
                . "</details>"
        }

        static TranscriptAutocorrectSinglesHtml(entries, singleFormGroups := "") {
            if !IsObject(singleFormGroups)
                singleFormGroups := []
            entryCount := IsObject(entries) ? entries.Length : 0
            groupCount := singleFormGroups.Length
            count := entryCount + groupCount
            if (count = 0)
                return ""

            itemsHtml := ""
            searchParts := []
            if IsObject(entries) {
                for entry in entries {
                    itemsHtml .= DashboardPanels.TranscriptAutocorrectItemHtml(entry)
                    searchParts.Push(entry.source " " entry.replacement)
                }
            }
            for group in singleFormGroups {
                if !IsObject(group.entries)
                    continue
                for entry in group.entries {
                    itemsHtml .= DashboardPanels.TranscriptAutocorrectItemHtml(entry)
                    searchParts.Push(entry.source " " entry.replacement)
                }
            }
            meta := count = 1 ? "1 автозамена" : (count >= 2 && count <= 4 ? count " автозамены" : count " автозамен")
            searchText := DashboardPanels.JoinPlain(searchParts, " ")
            safeSearch := Dashboard.HtmlEscape(searchText)
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(searchText))
            return "<details class='transcript-autocorrect-group transcript-autocorrect-singles' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
                . "<summary class='transcript-autocorrect-group-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>Одиночные</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items'>" itemsHtml "</div>"
                . "</details>"
        }

        static TranscriptAutocorrectGroupHtml(lemma, entries, groupId := "") {
            count := IsObject(entries) ? entries.Length : 0
            safeLemma := Dashboard.HtmlEscape(lemma != "" ? lemma : "Словоформы")
            safeGroupId := Dashboard.HtmlEscape(groupId)
            searchParts := []
            itemsHtml := ""
            if IsObject(entries) {
                for entry in entries {
                    itemsHtml .= DashboardPanels.TranscriptAutocorrectItemHtml(entry, false)
                    searchParts.Push(entry.source " " entry.replacement)
                }
            }
            matrixHtml := DashboardPanels.TranscriptAutocorrectMatrixHtml(entries)
            if (matrixHtml != "")
                itemsHtml := matrixHtml
            searchText := lemma " " DashboardPanels.JoinPlain(searchParts, " ")
            safeSearch := Dashboard.HtmlEscape(searchText)
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(searchText))
            meta := count = 1 ? "1 форма" : (count >= 2 && count <= 4 ? count " формы" : count " форм")
            deleteButton := ""
            if (groupId != "" && !JobManager.TranscriptAutocorrectIsSystemGroupId(groupId)) {
                deleteButton := "<span class='transcript-autocorrect-group-delete' role='button' tabindex='0' title='Удалить все формы' aria-label='Удалить все формы' data-group-id='" safeGroupId "'></span>"
            }
            topics := []
            if IsObject(entries) && entries.Length > 0 && entries[1].HasOwnProp("topics")
                topics := entries[1].topics
            topicsHtml := DashboardPanels.TranscriptAutocorrectTopicsHtml(topics, "group", "", groupId)
            return "<details class='transcript-autocorrect-group' data-group-id='" safeGroupId "' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
                . "<summary class='transcript-autocorrect-group-toggle'>"
                . "<span class='transcript-autocorrect-group-toggle-row'>"
                . "<span class='transcript-autocorrect-group-title'>" safeLemma "</span>"
                . "<span class='transcript-autocorrect-group-meta'>" Dashboard.HtmlEscape(meta) "</span>"
                . topicsHtml
                . deleteButton
                . "<span class='transcript-autocorrect-group-expand' aria-hidden='true'></span>"
                . "</span>"
                . "</summary>"
                . "<div class='transcript-autocorrect-group-items'>" itemsHtml "</div>"
                . "</details>"
        }

        static TranscriptAutocorrectMatrixRows(entries) {
            if !IsObject(entries) || entries.Length < 2
                return ""

            rows := []
            sourceWidthCh := 0
            replacementWidthCh := 0
            rowByReplacement := Map()
            rowByReplacement.CaseSense := "On"
            for entry in entries {
                sourceWidthCh := Max(sourceWidthCh, StrLen(entry.source))
                replacement := entry.HasOwnProp("replacement") ? entry.replacement : ""
                replacementWidthCh := Max(replacementWidthCh, StrLen(replacement != "" ? replacement : "удалить"))
                flags := JobManager.TranscriptAutocorrectFlags(entry)
                options := JobManager.NormalizeTranscriptAutocorrectOptions(entry)
                key := "replacement:" replacement
                if !rowByReplacement.Has(key) {
                    rowByReplacement[key] := rows.Length + 1
                    rows.Push({
                        replacement: replacement,
                        flags: flags,
                        options: options,
                        mixedOptions: {
                            matchCase: false,
                            wholeWord: false,
                            regex: false,
                            preserveCase: false,
                            typedCase: false
                        },
                        entries: []
                    })
                }
                row := rows[rowByReplacement[key]]
                if (row.options.matchCase != options.matchCase)
                    row.mixedOptions.matchCase := true
                if (row.options.wholeWord != options.wholeWord)
                    row.mixedOptions.wholeWord := true
                if (row.options.regex != options.regex)
                    row.mixedOptions.regex := true
                if (row.options.preserveCase != options.preserveCase)
                    row.mixedOptions.preserveCase := true
                if (row.options.typedCase != options.typedCase)
                    row.mixedOptions.typedCase := true
                row.entries.Push(entry)
            }

            return { rows: rows, sourceWidthCh: sourceWidthCh, replacementWidthCh: replacementWidthCh }
        }

        static TranscriptAutocorrectMatrixHtml(entries) {
            matrix := DashboardPanels.TranscriptAutocorrectMatrixRows(entries)
            if !IsObject(matrix)
                return ""

            sourceWidthCh := Max(1, matrix.sourceWidthCh)
            replacementWidthCh := Max(1, matrix.replacementWidthCh)
            html := "<div class='transcript-autocorrect-matrix' role='table' aria-label='Словоформы автозамены' style='--variant-min-width: max(112px, calc(" sourceWidthCh "ch + 44px)); --matrix-replacement-width: max(120px, calc(" replacementWidthCh "ch + 46px))'>"
            html .= "<div class='transcript-autocorrect-matrix-head' role='row'>"
            html .= "<span class='transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-variants-heading' role='columnheader'>Искать</span>"
            html .= "<span class='transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-correct-heading' role='columnheader'>Заменять на</span>"
            html .= "<span class='transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-settings-heading' role='columnheader'>Условия</span>"
            html .= "</div><div class='transcript-autocorrect-matrix-body' role='rowgroup'>"

            for row in matrix.rows {
                safeReplacement := Dashboard.HtmlEscape(row.replacement)
                safeFlags := Dashboard.HtmlEscape(row.flags)
                html .= "<div class='transcript-autocorrect-matrix-row' role='row' data-original-replacement='" safeReplacement "' data-original-flags='" safeFlags "'>"
                html .= "<div class='transcript-autocorrect-matrix-variants-cell' role='cell'>"
                html .= "<span class='transcript-autocorrect-matrix-cell-label'>Искать</span>"
                html .= "<div class='transcript-autocorrect-matrix-variants'>"
                for entry in row.entries
                    html .= DashboardPanels.TranscriptAutocorrectMatrixItemHtml(entry)
                html .= "</div></div>"
                html .= "<div class='transcript-autocorrect-matrix-correct-cell' role='cell'>"
                html .= "<span class='transcript-autocorrect-matrix-cell-label'>Заменять на</span>"
                html .= "<input class='transcript-autocorrect-matrix-replacement-input' type='text' autocomplete='off' spellcheck='false' value='" safeReplacement "' placeholder='удалить' aria-label='Заменять на'>"
                html .= "<button class='primary-button transcript-autocorrect-matrix-save' type='button' title='Сохранить строку (Enter); отменить изменения — Esc' aria-label='Сохранить строку словоформ' disabled>Сохранить</button>"
                html .= "</div>"
                html .= "<div class='transcript-autocorrect-matrix-settings-cell' role='cell'>"
                html .= "<span class='transcript-autocorrect-matrix-cell-label'>Условия</span>"
                html .= "<div class='transcript-autocorrect-matrix-settings'>" DashboardPanels.TranscriptAutocorrectOptionsHtml(row.options, row.mixedOptions) "</div></div>"
                html .= "</div>"
            }

            return html "</div></div>"
        }

        static TranscriptAutocorrectMatrixItemHtml(entry) {
            safeSource := Dashboard.HtmlEscape(entry.source)
            safeReplacement := Dashboard.HtmlEscape(entry.replacement)
            safeFlags := Dashboard.HtmlEscape(JobManager.TranscriptAutocorrectFlags(entry))
            searchText := entry.source " " entry.replacement " " (entry.replacement != "" ? "" : "удалить")
            safeSearch := Dashboard.HtmlEscape(searchText)
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(searchText))
            topics := entry.HasOwnProp("topics") ? entry.topics : []
            topicsText := JobManager.TranscriptAutocorrectTopicsText(topics)
            groupId := entry.HasOwnProp("groupId") ? entry.groupId : ""
            html := "<article class='transcript-autocorrect-item transcript-autocorrect-matrix-item' data-original-source='" safeSource "' data-original-replacement='" safeReplacement "' data-original-flags='" safeFlags "' data-original-topics='" Dashboard.HtmlEscape(topicsText) "' data-group-id='" Dashboard.HtmlEscape(groupId) "' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
            html .= "<input class='transcript-autocorrect-source-input' type='text' autocomplete='off' spellcheck='false' value='" safeSource "' aria-label='Искать'>"
            html .= "<input class='transcript-autocorrect-replacement-input' type='hidden' value='" safeReplacement "'>"
            html .= "<button class='transcript-autocorrect-delete' type='button' title='Удалить вариант' aria-label='Удалить вариант'>×</button>"
            return html "</article>"
        }

        static JoinPlain(parts, separator := " ") {
            text := ""
            if !IsObject(parts)
                return text
            for index, part in parts {
                if (index > 1)
                    text .= separator
                text .= part
            }
            return text
        }

        static TranscriptSectionSearchKey(value) {
            return RegExReplace(StrLower(StrReplace(Trim(String(value)), "ё", "е")), "\s+", "")
        }

        static TranscriptAutocorrectItemHtml(entry, showTopics := true) {
            safeSource := Dashboard.HtmlEscape(entry.source)
            safeReplacement := Dashboard.HtmlEscape(entry.replacement)
            safeFlags := Dashboard.HtmlEscape(JobManager.TranscriptAutocorrectFlags(entry))
            safeSearch := Dashboard.HtmlEscape(entry.source " " entry.replacement " " (entry.replacement != "" ? "" :
                "удалить"))
            safeSearchKey := Dashboard.HtmlEscape(DashboardPanels.TranscriptSectionSearchKey(entry.source " " entry.replacement " " (entry.replacement != "" ? "" : "удалить")))
            helpText := ""
            isSystem := JobManager.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
            if isSystem
                helpText := JobManager.TranscriptAutocorrectSystemRuleHelp(entry.source)
            topics := entry.HasOwnProp("topics") ? entry.topics : []
            topicsText := JobManager.TranscriptAutocorrectTopicsText(topics)
            html := "<article class='transcript-autocorrect-item' data-original-source='" safeSource "' data-original-replacement='" safeReplacement "' data-original-flags='" safeFlags "' data-original-topics='" Dashboard.HtmlEscape(topicsText) "' data-group-id='" Dashboard.HtmlEscape(entry.HasOwnProp("groupId") ? entry.groupId : "") "' data-search='" safeSearch "' data-search-key='" safeSearchKey "'>"
            html .=
                "<input class='transcript-autocorrect-source-input' type='text' autocomplete='off' spellcheck='false' value='" safeSource "' aria-label='Что искать'>"
            html .=
                "<input class='transcript-autocorrect-replacement-input' type='text' autocomplete='off' spellcheck='false' value='" safeReplacement "' placeholder='удалить' aria-label='На что заменять'>"
            html .= DashboardPanels.TranscriptAutocorrectOptionsHtml(entry)
            if (helpText != "")
                html .= "<button class='transcript-autocorrect-option transcript-autocorrect-rule-help' type='button' tabindex='-1' title='" Dashboard.HtmlEscape(helpText) "' aria-label='" Dashboard.HtmlEscape(helpText) "'>?</button>"
            if (showTopics && !isSystem)
                html .= DashboardPanels.TranscriptAutocorrectTopicsHtml(topics, "entry")
            html .= "<button class='primary-button transcript-autocorrect-save' type='button'>Сохранить</button>"
            html .=
                "<button class='transcript-autocorrect-delete' type='button' title='Удалить' aria-label='Удалить'>×</button>"
            html .= "</article>"
            return html
        }

        static TranscriptAutocorrectTopicsHtml(selectedTopics := "", scope := "entry", elementId := "", groupId := "") {
            selected := JobManager.NormalizeTranscriptAutocorrectTopics(selectedTopics)
            selectedMap := Map()
            for topic in selected
                selectedMap[JobManager.PromptMatchKey(topic)] := true
            label := JobManager.TranscriptAutocorrectTopicsLabel(selected)
            restricted := selected.Length > 0
            html := "<details class='transcript-autocorrect-topics" (restricted ? " is-restricted" : "") "'"
            if (elementId != "")
                html .= " id='" Dashboard.HtmlEscape(elementId) "'"
            html .= " data-topics-scope='" Dashboard.HtmlEscape(scope) "'"
            if (groupId != "")
                html .= " data-group-id='" Dashboard.HtmlEscape(groupId) "'"
            html .= " data-original-topics='" Dashboard.HtmlEscape(JobManager.TranscriptAutocorrectTopicsText(selected)) "'>"
            html .= "<summary class='transcript-autocorrect-topics-summary' data-tooltip='Темы записей, для которых действует автозамена'>" Dashboard.HtmlEscape(label) "</summary>"
            html .= "<div class='transcript-autocorrect-topics-menu' data-ui-paint-toggle>"
            html .= "<button type='button' class='transcript-autocorrect-topics-clear' data-ui-paint-toggle-ignore>Все темы</button>"
            for category in TranscriptionSetupDialog.TopicCategories() {
                name := category.HasOwnProp("name") ? category.name : ""
                if (name = "")
                    continue
                key := JobManager.PromptMatchKey(name)
                checked := selectedMap.Has(key)
                html .= "<label class='transcript-autocorrect-topics-option' data-ui-paint-toggle-item>"
                html .= "<input type='checkbox' value='" Dashboard.HtmlEscape(name) "'" (checked ? " checked" : "") ">"
                html .= "<span>" Dashboard.HtmlEscape(name) "</span>"
                html .= "</label>"
            }
            html .= "</div></details>"
            return html
        }

        static TranscriptAutocorrectOptionsHtml(entry, mixedOptions := "") {
            options := JobManager.NormalizeTranscriptAutocorrectOptions(entry)
            html := "<span class='transcript-autocorrect-options' role='group' aria-label='Режим автоправки'>"
            html .= DashboardPanels.TranscriptAutocorrectOptionButton("matchCase", "Aa", "Учитывать регистр", options.matchCase,
                IsObject(mixedOptions) && mixedOptions.matchCase)
            html .= DashboardPanels.TranscriptAutocorrectOptionButton("wholeWord", "ab", "Искать слово или фразу целиком", options.wholeWord,
                IsObject(mixedOptions) && mixedOptions.wholeWord
            )
            html .= DashboardPanels.TranscriptAutocorrectOptionButton("regex", ".*", "Регулярное выражение", options.regex,
                IsObject(mixedOptions) && mixedOptions.regex)
            html .= DashboardPanels.TranscriptAutocorrectOptionButton("preserveCase", "A=a", "Сохранять регистр найденного текста",
                options.preserveCase, IsObject(mixedOptions) && mixedOptions.preserveCase)
            html .= DashboardPanels.TranscriptAutocorrectOptionButton("typedCase", "аА", "Как в поле «заменять на» (без нормализации регистра)",
                options.typedCase, IsObject(mixedOptions) && mixedOptions.typedCase)
            return html "</span>"
        }

        static TranscriptAutocorrectOptionButton(option, label, title, active, mixed := false) {
            stateClass := mixed ? " is-mixed" : (active ? " is-active" : "")
            pressed := mixed ? "mixed" : (active ? "true" : "false")
            mixedAttr := mixed ? " data-mixed='true'" : ""
            baseTitle := title
            if mixed
                title .= ". У вариантов разные значения; нажатие применит один режим ко всей строке"
            return "<button class='transcript-autocorrect-option" stateClass "' type='button' data-autocorrect-option='" Dashboard
                .HtmlEscape(option) "' data-base-title='" Dashboard.HtmlEscape(baseTitle) "'" mixedAttr " aria-pressed='" pressed "' title='" Dashboard.HtmlEscape(title) "'>" Dashboard
                .HtmlEscape(label) "</button>"
        }

        static GlobalProgressHtml() {
            progress := Dashboard.GlobalProgressSummary()
            row := "
            (
                        <button class='global-progress__GLOBAL_PROGRESS_HIDDEN__' id='globalProgress' type='button' data-panel-target='__GLOBAL_PROGRESS_TARGET__'>
                            <span class='global-progress-title' id='globalProgressTitle'>__GLOBAL_PROGRESS_TITLE__</span>
                            <span class='global-progress-text' id='globalProgressText'>__GLOBAL_PROGRESS_TEXT__</span>
                            <span class='job-progress job-progress--__GLOBAL_PROGRESS_MODE____GLOBAL_PROGRESS_CLASS__ global-progress-bar' id='globalProgressBar' role='progressbar' aria-valuemin='0' aria-valuemax='100' aria-valuenow='__GLOBAL_PROGRESS_NOW__'>
                                <span class='job-progress-fill' id='globalProgressFill' style='width: __GLOBAL_PROGRESS_WIDTH__%;'></span>
                            </span>
                        </button>
            )"

            row := StrReplace(row, "__GLOBAL_PROGRESS_HIDDEN__", progress.visible ? "" : " is-hidden")
            row := StrReplace(row, "__GLOBAL_PROGRESS_TARGET__", Dashboard.HtmlEscape(progress.targetPanel))
            row := StrReplace(row, "__GLOBAL_PROGRESS_TITLE__", Dashboard.HtmlEscape(progress.title))
            row := StrReplace(row, "__GLOBAL_PROGRESS_TEXT__", Dashboard.HtmlEscape(progress.text))
            row := StrReplace(row, "__GLOBAL_PROGRESS_MODE__", Dashboard.HtmlEscape(progress.mode))
            row := StrReplace(row, "__GLOBAL_PROGRESS_CLASS__", progress.percent >= 0 ? " job-progress--determinate" : "")
            row := StrReplace(row, "__GLOBAL_PROGRESS_NOW__", progress.percent >= 0 ? progress.percent : "")
            return StrReplace(row, "__GLOBAL_PROGRESS_WIDTH__", progress.percent >= 0 ? progress.percent : 35)
        }

        static HelpPanelHtml() {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            html := "
            (
                            <details class='help-card' id='helpFirstRecording' open>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Первая расшифровка</span>
                                    <span class='help-summary-text'>От файла на рабочем столе до проверенного текста.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <ol class='help-steps help-workflow'>
                                    <li><strong>Добавьте запись.</strong> Выделите один файл в Проводнике или на рабочем столе и нажмите Ctrl+Alt+T. Также можно щёлкнуть по файлу правой кнопкой и выбрать «TypeMate → Расшифровать через ИИ».</li>
                                    <li><strong>Проверьте уведомление.</strong> TypeMate запустит расшифровку в фоне или подключит готовый SRT из той же папки. Ход работы виден в карточке записи. Чтобы настроить отдельную запись перед запуском, выберите «Добавить медиа» в панели.</li>
                                    <li><strong>Откройте рабочий TXT.</strong> Выберите «Открыть рабочий TXT» в меню карточки записи. Чтобы слушать запись, нажмите «Открыть в VLC». Caps Lock ставит плеер на паузу, Ctrl+Пробел вставляет таймкод.</li>
                                    <li><strong>Назначьте участников.</strong> Заполните нужные позиции на вкладке «Имена участников». В VS Code цифра в начале строки вставляет имя. Для нового транскрипта TypeMate предложит сбросить уже назначенные имена.</li>
                                    <li><strong>Печатайте свой текст.</strong> Tab принимает подсказку из распознавания. Если фраза часто повторяется, найдите «Создать сокращение» через Ctrl+Alt+Пробел.</li>
                                    <li><strong>Вычитайте текст.</strong> В меню «Вычитка текста» внизу VS Code выберите «Проверка перед сдачей…». Для предложений Sage нажмите «ИИ-проверка».</li>
                                    <li><strong>Сохраните копию для передачи.</strong> Для TXT выберите «Файл → Сохранить как…». Для DOCX откройте <a class='help-text-link' href='#helpWord' data-help-panel='helpPanel' data-help-target='helpWord'>инструкцию по экспорту в Word</a>.</li>
                                </ol>
                                <div class='help-actions'>
                                    <button class='secondary-button' type='button' data-help-panel='jobPanel'>Перейти к записям</button>
                                    <button class='secondary-button' type='button' data-help-panel='namesPanel'>Имена участников</button>
                                </div>
                            </details>

                            <details class='help-card' id='helpTroubleshooting'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Если что-то пошло не так</span>
                                    <span class='help-summary-text'>Быстрая помощь с распознаванием, VLC и редактором.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>Пункт Проводника пропал</strong><span>В Windows 11 откройте дополнительные параметры меню или выберите файл из TypeMate.</span></div>
                                    <div class='help-row'>
                                        <strong>Распознавание показало ошибку</strong>
                                        <span>
                                            <span>Проверьте, установлены ли распознавание и модель. При ошибке сети повторите загрузку.</span>
                                            <button class='secondary-button' type='button' data-help-panel='dependenciesPanel'>Проверить компоненты</button>
                                        </span>
                                    </div>
                                    <div class='help-row'><strong>VLC открыт, подсказок нет</strong><span>Проверьте, что в VLC и VS Code открыта одна запись, а в TypeMate она выбрана как текущая.</span></div>
                                    <div class='help-row'><strong>Не помню, где функция</strong><span>Ctrl+Alt+Пробел открывает поиск из любого окна. Попробуйте «как перемотать», «новое имя» или «проверить файл».</span></div>
                                </div>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Сокращения</span>
                                    <span class='help-summary-text'>Поиск, добавление и изменение сокращений.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <p>Общий список отсортирован по алфавиту. В режиме «Сначала новые» сокращения без известной даты идут в конце по алфавиту.</p>
                                <p>Чтобы отключить или архивировать группу, раскройте «Управление категориями» под списком.</p>
                                <p>Ctrl+Alt+S в VS Code сохраняет сокращение в «Прочее». Для выбора или создания категории нажмите «Добавить сокращение» на этой вкладке.</p>
                                __HELP_CATEGORIES__
                            </details>

                            <details class='help-card' id='helpSpeakers'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Участники</span>
                                    <span class='help-summary-text'>Список участников для быстрых вставок в редакторе.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <p>Укажите имена на карточках участников. В начале строки VS Code клавиша карточки (1–9, 0, - или =) вставляет имя с двоеточием. Alt с той же клавишей вставляет только имя, Ctrl открывает его изменение.</p>
                                <p>В строке состояния VS Code нажмите значок людей, чтобы загрузить, сохранить или сбросить назначения. Число рядом показывает, скольким участникам вы назначили свои имена.</p>
                                <p>Имена участников автоматически попадают в словарь. Кнопка «Словарь имён» открывает поиск и личный список.</p>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Записи и подсказки</span>
                                    <span class='help-summary-text'>Где хранится рабочий текст и что делать, если нужно повторить распознавание.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <ol class='help-steps'>
                                    <li>В карточке записи нажмите «Продолжить расшифровку», чтобы открыть текст и запись на сохранённом месте. «Открыть в VLC» открывает запись отдельно.</li>
                                    <li>В меню карточки «Открыть папку» показывает рабочую копию записи и автосубтитры. Команда «Открыть рабочий TXT» открывает расшифровку в VS Code.</li>
                                    <li>При сбое используйте «Распознать заново» в меню карточки. «Остановить» прерывает текущую обработку.</li>
                                </ol>
                            </details>

                            <details class='help-card' id='helpPlayback'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>VLC и таймкоды</span>
                                    <span class='help-summary-text'>Пауза, короткие переходы, интервалы и поиск места в записи.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>Управление из VS Code</strong><span><kbd>Caps Lock</kbd> ставит запись на паузу, а <kbd>Alt</kbd> со стрелками влево и вправо перематывает VLC короткими шагами.</span></div>
                                    <div class='help-row'><strong>Таймкод и интервал</strong><span><kbd>Ctrl</kbd> + <kbd>Пробел</kbd> внутри реплики вставляет метку НРЗБ. В начале строки первое нажатие ставит таймкод, второе превращает его в интервал с выделенным словом «ДЕЙСТВИЕ». Введите описание. Следующее нажатие в описании обновит время окончания.</span></div>
                                    <div class='help-row'><strong>Переход по записи</strong><span><kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>J</kbd> открывает расчёт позиции. Введите число минут до конца и проверьте таймкод перед переходом.</span></div>
                                    <div class='help-row'><strong>Переход по фразе</strong><span>Выделите фразу в TXT. Если она найдена в субтитрах текущей записи, появится действие «Воспроизвести в VLC с …». При повторном открытии TypeMate восстанавливает место прослушивания.</span></div>
                                </div>
                                <p><a class='help-text-link' href='#settingsVlcSection' data-help-panel='settingsPanel' data-help-target='settingsVlcSection'>Настройки окна VLC и отмотки при паузе</a></p>
                            </details>

                            <details class='help-card' id='helpMedia'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Очистка звука</span>
                                    <span class='help-summary-text'>Быстрая подготовка файлов: очистка звука, MP4 для VLC и облегчение видео.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>Очистить аудиозапись</strong><span>Убирает фоновый шум и сохраняет очищенный M4A на рабочий стол.</span></div>
                                    <div class='help-row'><strong>Очистить и сохранить как видео</strong><span>Тот же очищенный звук, но сразу в MP4 с чёрным экраном для VLC.</span></div>
                                    <div class='help-row'><strong>Очистить звук в видео</strong><span>Меняет только аудиодорожку, картинку не перекодирует.</span></div>
                                    <div class='help-row'><strong>Аудио в MP4 для VLC</strong><span>Создает видео с черным экраном и исходным звуком без очистки. Если рядом лежит файл субтитров с тем же именем, копия появится рядом с MP4.</span></div>
                                    <div class='help-row'><strong>Облегчить видео для VLC</strong><span>Перекодирует видео в H.264/AAC с быстрым стартом, чтобы тяжелые файлы проще открывались и перематывались.</span></div>
                                    <div class='help-row'><strong>Отправить большую запись</strong><span>В меню файла в Проводнике выберите TypeMate → «Сжать для Telegram (до 2 ГБ)». Копия с пометкой «(сжатый)» появится рядом с исходником. Если исходные дорожки не помещаются в лимит, TypeMate подберёт битрейт.</span></div>
                                </div>
                                <p>В меню TypeMate по правой кнопке на аудиофайле выберите «Сделать MP4 с чёрным экраном». Видео и копия найденных субтитров появятся рядом с аудио. Если VLC не подхватил субтитры, выберите в нём «Субтитры → Добавить файл субтитров…» и укажите файл рядом с MP4.</p>
                                <p>Выделите запись на рабочем столе или в Проводнике и нажмите Ctrl+Alt+T. Команда «Расшифровать через ИИ» запускается в фоне. Сочетание можно изменить в разделе горячих клавиш.</p>
                                <p>В меню «⋯» готовой записи выберите «Убрать шум для VLC». TypeMate создаст копию в папке записи и сохранит текущие субтитры. Для тяжёлых видео в Проводнике есть пункт «Облегчить видео для VLC».</p>
                                <p>Чтобы включить автоматическую очистку перед распознаванием, откройте <a class='help-text-link' href='#settingsMediaSection' data-help-panel='settingsPanel' data-help-target='settingsMediaSection'>настройки расшифровки</a>.</p>
                                <p>Обработка звука и подготовка для VLC сохраняют готовые файлы на рабочий стол. Блок статуса показывает ход работы и результат.</p>
                            </details>

                            <details class='help-card' id='helpWord'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Экспорт в Word</span>
                                    <span class='help-summary-text'>Как подготовить шаблон и получить DOCX на рабочем столе.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <ol class='help-steps help-workflow'>
                                    <li><strong>Откройте рабочий TXT</strong> в VS Code. Для определения длительности нужна запись с тем же именем рядом с TXT или в разделе «Записи».</li>
                                    <li><strong>Подготовьте шаблон DOCX</strong> с одним разделом. Его нужно открыть для редактирования в настольном Microsoft Word.</li>
                                    <li>В верхнем колонтитуле начните два отдельных абзаца с «Название файла:» и «Расшифровка выполнена:». TypeMate заполнит эти поля в копии.</li>
                                    <li>Внизу окна VS Code нажмите <strong>«В Word»</strong>. При первом экспорте выберите шаблон. DOCX появится на рабочем столе. Для замены существующего файла потребуется подтверждение.</li>
                                </ol>
                            </details>

                            <details class='help-card' id='helpTyping'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Набор текста в VS Code</span>
                                    <span class='help-summary-text'>Имена, подсказки по записи и переход к исправлениям.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <p>Параметры расширения доступны в «Настройках VS Code». Кнопка «Применить в VS Code» записывает их в профиль Transcriber.</p>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>Участники и роли</strong><span>В начале строки 1–9, 0, -, = вставляют имена участников. При включённых метках ролей М, Р и И вставляют «Модератор:», «Респондент:» и «Интервьюер:».</span></div>
                                    <div class='help-row'><strong>Кавычки и тире</strong><span>Прямые кавычки заменяются на «ёлочки», а внутри цитаты на „лапки“. При сохранении исправляются смешанные пары кавычек. Дефис после пробела превращается в тире. Слова с дефисом, например «кто-то», сохраняются.</span></div>
                                    <div class='help-row'><strong>Подсказки по субтитрам</strong><span>Tab принимает подсказку. Ctrl+/ в английской раскладке (Ctrl+. в русской) принимает слово с запятой. Ctrl+Shift+Пробел пропускает подсказанное слово и вставляет следующее. Ctrl+Alt+правый Shift ищет видимую подсказку в Google.</span></div>
                                    <div class='help-row'><strong>Замечания в тексте</strong><span>Правый Shift исправляет опечатку или открывает варианты. Стрелки выбирают вариант, правый Shift подтверждает. Для частой опечатки выберите «Всегда исправлять». Правила можно изменить в разделе «Личные автозамены».</span></div>
                                    <div class='help-row'><strong>Вычитка по счётчику</strong><span>Нажмите счётчик, чтобы открыть замечание с указанным номером. Стрелка слева возвращает к предыдущему замечанию. В меню «Действия вычитки» можно продолжить с сохранённого места. «В словарь» запоминает слово и открывает следующее замечание. Повторное нажатие счётчика скрывает совпадающие замечания в этом файле. Ctrl+Z вернёт последний пропуск. Команда «Вернуть все пропущенные замечания» восстановит остальные.</span></div>
                                    <div class='help-row'><strong>Абзац реплики</strong><span>Ctrl+Shift+Backspace — очистить только текст после «Имя:», метка остаётся. Ctrl+Shift+Alt+Backspace — удалить весь абзац целиком, включая строку с именем.</span></div>
                                    <div class='help-row'><strong>Сокращения</strong><span>Введите сокращение и нажмите пробел или знак препинания. Ctrl+Alt+S открывает форму нового сокращения.</span></div>
                                </div>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Горячие клавиши и поиск</span>
                                    <span class='help-summary-text'>Действующие сочетания, переназначение и переход между вкладками.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <p>В списке ищите по названию команды, например «перемотка», или по сочетанию, например Ctrl+Пробел. Чтобы переназначить команду TypeMate, нажмите на её текущее сочетание и введите новое.</p>
                                <p>Верхнее поле ищет по всем вкладкам. Нажмите Enter, чтобы перейти к первому результату, или выберите другой из списка. Цифры 1–9 и 0 открывают вкладки, когда курсор вне поля ввода.</p>
                                <p><button class='secondary-button' type='button' data-help-panel='hotkeysPanel'>Открыть все горячие клавиши</button></p>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Компоненты</span>
                                    <span class='help-summary-text'>Установка и проверка модулей, без которых не работают ключевые функции.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>VLC Player</strong><span>Плеер для просмотра видео, таймкодов, паузы и перемотки.</span></div>
                                    <div class='help-row'><strong>Распознавание речи</strong><span>Локальное распознавание аудио и видео на вашем компьютере.</span></div>
                                    <div class='help-row'><strong>Модель распознавания</strong><span>Многоязычная модель Whisper для перевода речи в текст.</span></div>
                                    <div class='help-row'><strong>Модуль очистки звука</strong><span>Убирает фоновый шум перед автоматической расшифровкой. Скачивается при первой нужной записи или вручную из раздела «Компоненты».</span></div>
                                    <div class='help-row'><strong>Проверка текста с ИИ</strong><span>Для проверки своего текста нажмите «ИИ-проверка» в строке состояния VS Code. Предложения появятся там же среди замечаний. Python и модель Sage нужны, чтобы проверять текст на компьютере.</span></div>
                                </div>
                                <p>Кнопка «Проверить всё» обновляет статусы. Если модуль отсутствует или устарел, рядом появляется действие установки или переустановки.</p>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Настройки</span>
                                    <span class='help-summary-text'>Поведение TypeMate, медиа, VLC и служебные действия.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <div class='help-rows'>
                                    <div class='help-row'><strong>Основное</strong><span>Запуск при входе в Windows, параметры рабочей панели и положение уведомлений.</span></div>
                                    <div class='help-row'><strong>Медиа</strong><span>Улучшение звука перед расшифровкой, автосканирование папки и правила текста расшифровки.</span></div>
                                    <div class='help-row'><strong>VLC</strong><span>Ручное размещение окна по двойному Esc, размер, отступ и отмотка при паузе.</span></div>
                                    <div class='help-row'><strong>Обслуживание</strong><span>Папка данных, журнал ошибок и сброс настроек. Настройки расширения находятся во вкладке «VS Code».</span></div>
                                </div>
                                <p>Сброс возвращает настройки к исходным значениям. Пользовательские категории и рабочие файлы сохраняются.</p>
                            </details>

                            <details class='help-card'>
                                <summary class='help-summary'>
                                    <span class='help-summary-title'>Архив</span>
                                    <span class='help-summary-text'>Скрытые категории сокращений: вернуть в работу или удалить навсегда.</span>
                                    <span class='disclosure-chevron' aria-hidden='true'></span>
                                </summary>
                                <p>Если категорию сокращений больше не нужно видеть в разделе «Сокращения», отправьте её в архив кнопкой архива на карточке категории. Здесь можно восстановить категорию обратно или удалить пользовательскую навсегда. Встроенные категории удалить нельзя — только восстановить.</p>
                                <p>Откройте «Архив» в боковом меню или нажмите <kbd>0</kbd> в рабочей панели.</p>
                            </details>
            )"

            return StrReplace(html, "__HELP_CATEGORIES__", DashboardPanels.HelpCategoriesHtml())
        }

        static HelpCategoriesHtml() {
            html := "<details class='help-details'><summary>Категории сокращений</summary><div class='help-rows'>"
            for category in HotstringSettings.categories {
                description := category.description != "" ? category.description : "Пользовательская категория."
                html .= "<div class='help-row'><strong>" Dashboard.HtmlEscape(category.name) "</strong><span>" Dashboard.HtmlEscape(
                    description) "</span></div>"
            }
            html .= "</div></details>"
            return html
        }

        static FixedHotkeysHtml() {
            rows := [
                ["Tab", "Принять видимое слово", "Принимает подсказку из субтитров в VS Code."],
                ["1–9, 0, -, =", "Вставить имя участника с двоеточием", "В начале строки VS Code, по клавише карточки."],
                ["М / Р / И", "Вставить роль говорящего", "В начале строки VS Code при включённых метках ролей."],
                ["Ctrl+← / Ctrl+→", "Перейти на слово влево или вправо", "Перемещает курсор в VS Code и при видимой подсказке."],
                ["Ctrl+Backspace", "Очистить новую реплику", "В строке без реплики удаляет имя и двоеточие. Если в только что начатой реплике повторили имя, удаляет её и возвращает курсор к предыдущей."],
                ["Ctrl+Shift+Backspace", "Очистить текст реплики", "Сохраняет имя говорящего и двоеточие."],
                ["Ctrl+Shift+Alt+Backspace", "Удалить реплику целиком", "На строке с именем удаляет весь блок, в остальных местах — текущую строку."],
                ["Alt+] / Alt+[", "Следующее или предыдущее замечание", "Сочетания VS Code по умолчанию."],
                ["Ctrl+Alt+.", "Исправить текущее замечание", "Сочетание VS Code по умолчанию."],
                ["Ctrl+Alt+,", "Пропустить текущее замечание", "Сочетание VS Code по умолчанию."],
                ["Enter", "Открыть первый результат общего поиска", "Когда фокус в верхнем поле поиска."],
                ["1–9, 0", "Переключить вкладку рабочей панели", "Цифра на кнопке вкладки. 9 открывает инструкцию, 6 — горячие клавиши."],
                ["Q, W, E и другие", "Быстрое действие на вкладке", "Нажмите букву, показанную рядом с доступной кнопкой."],
                ["Esc", "Закрыть диалог рабочей панели", "При вводе поискового запроса сначала очищает поле."]
            ]
            group := "VS Code и рабочая панель"
            html := "<section class='hotkey-group is-collapsed' data-group='" group "'>"
                . "<button class='hotkey-group-toggle' type='button' aria-expanded='false'>"
                . "<span class='hotkey-group-title'>" group "</span>"
                . "<span class='hotkey-group-meta'><span class='hotkey-group-count'>" rows.Length
                . "</span><span class='hotkey-group-icon' aria-hidden='true'></span></span></button>"
                . "<div class='hotkey-group-body' hidden>"
            for row in rows {
                html .= "<article class='hotkey-row hotkey-reference-row'><div class='hotkey-info'><h3>"
                    . Dashboard.HtmlEscape(row[2]) "</h3><div class='hotkey-description'>" Dashboard.HtmlEscape(row[3])
                    . "</div></div><div class='hotkey-controls hotkey-default'><kbd>" Dashboard.HtmlEscape(row[1]) "</kbd></div></article>"
            }
            return html "</div></section>"
        }

        static SettingSwitchControl(input) {
            return "<span class='feature-switch'>" input
                . "<span class='feature-switch-track' aria-hidden='true'><span class='feature-switch-thumb'></span></span></span>"
        }

        static SettingToggleRow(id, title, description, enabled, offState := "Выключено", onState := "Включено") {
            checked := enabled ? " checked" : ""
            showMode := offState != "Выключено" || onState != "Включено"
            control := DashboardPanels.SettingSwitchControl(
                "<input class='setting-checkbox feature-toggle' id='setting-__ID__' type='checkbox' role='switch'"
                . " aria-labelledby='setting-__ID__-title' aria-describedby='setting-__ID__-description'"
                . " data-id='__ID__' data-off-state='__OFF_STATE__' data-on-state='__ON_STATE__'__CHECKED__>"
            )
            row := "
            (
                            <label class='settings-row settings-row--toggle__MODE_CLASS____ACTIVE_CLASS__' for='setting-__ID__'>
                                <span class='setting-body'>
                                    <span class='setting-title' id='setting-__ID__-title'>__TITLE__</span>
                                    <span class='setting-description' id='setting-__ID__-description'>__DESCRIPTION__</span>
                                </span>
                                __MODE__
                                __SWITCH__
                            </label>
            )"

            row := StrReplace(row, "__MODE_CLASS__", showMode ? " settings-row--with-mode" : "")
            row := StrReplace(row, "__MODE__", showMode
                ? "<span class='setting-state'>" Dashboard.HtmlEscape(enabled ? onState : offState) "</span>"
                : "")
            row := StrReplace(row, "__SWITCH__", control)
            row := StrReplace(row, "__ACTIVE_CLASS__", enabled ? " is-active" : "")
            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(id))
            row := StrReplace(row, "__CHECKED__", checked)
            row := StrReplace(row, "__OFF_STATE__", Dashboard.HtmlEscape(offState))
            row := StrReplace(row, "__ON_STATE__", Dashboard.HtmlEscape(onState))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            return StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
        }

        static SettingNumberRow(id, title, description, value, minValue, maxValue, step, suffix) {
            row := "
            (
                            <div class='settings-row settings-row--control'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-description'>__DESCRIPTION__</span>
                                </span>
                                <span class='setting-number-wrap'>
                                    <input class='setting-number' id='setting-__ID__' type='number' min='__MIN__' max='__MAX__' step='__STEP__' value='__VALUE__' data-id='__ID__' aria-label='__TITLE__'>
                                    <span class='setting-number-suffix'>__SUFFIX__</span>
                                </span>
                            </div>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(id))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
            row := StrReplace(row, "__VALUE__", Dashboard.HtmlEscape(value))
            row := StrReplace(row, "__MIN__", Dashboard.HtmlEscape(minValue))
            row := StrReplace(row, "__MAX__", Dashboard.HtmlEscape(maxValue))
            row := StrReplace(row, "__STEP__", Dashboard.HtmlEscape(step))
            return StrReplace(row, "__SUFFIX__", Dashboard.HtmlEscape(suffix))
        }

        static SettingSelectRow(id, title, description, value, options) {
            optionsHtml := ""
            for option in options {
                selected := option.value = value ? " selected" : ""
                optionsHtml .= "<option value='" Dashboard.HtmlEscape(option.value) "'" selected ">" Dashboard.HtmlEscape(option.label
                ) "</option>"
            }

            row := "
            (
                            <div class='settings-row settings-row--control'>
                                <span class='setting-body'>
                                    <span class='setting-title'>__TITLE__</span>
                                    <span class='setting-folder-value'>__DESCRIPTION__</span>
                                </span>
                                <select class='setting-select' id='setting-__ID__' data-id='__ID__' data-default='bottomRight' aria-label='__TITLE__'>
                                    __OPTIONS__
                                </select>
                            </div>
            )"

            row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(id))
            row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(title))
            row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(description))
            return StrReplace(row, "__OPTIONS__", optionsHtml)
        }

        static NotificationCornerLabel(value) {
            switch value {
                case "bottomLeft":
                    return "Снизу слева"
                case "topRight":
                    return "Сверху справа"
                case "topLeft":
                    return "Сверху слева"
                default:
                    return "Снизу справа"
            }
        }

        static HotkeysHtml() {
            if !HotkeySettings.initialized
                HotkeySettings.Init()

            html := ""
            currentGroup := ""
            groupCounts := Map()
            records := DashboardPanels.SortedHotkeyRecords()

            for record in records
                groupCounts[record.group] := groupCounts.Get(record.group, 0) + 1

            for record in records {
                if (record.group != currentGroup) {
                    if (currentGroup != "")
                        html .= "</div></section>"

                    currentGroup := record.group
                    html .= "<section class='hotkey-group is-collapsed' data-group='" Dashboard.HtmlEscape(currentGroup) "'>"
                    html .= "<button class='hotkey-group-toggle' type='button' aria-expanded='false'>"
                    html .= "<span class='hotkey-group-title'>" Dashboard.HtmlEscape(currentGroup) "</span>"
                    html .= "<span class='hotkey-group-meta'><span class='hotkey-group-count'>" groupCounts[currentGroup] "</span><span class='hotkey-group-icon' aria-hidden='true'></span></span>"
                    html .= "</button>"
                    html .= "<div class='hotkey-group-body' hidden>"
                }

                row := "
                (
                                <article class='hotkey-row__CUSTOM_CLASS__' data-id='__ID__' data-context='__CONTEXT__' data-current='__BINDING__' data-default='__DEFAULT_BINDING__'>
                                    <div class='hotkey-info'>
                                        <div class='hotkey-title-line'>
                                            <h3>__TITLE__</h3>
                                            <span class='hotkey-context'>__CONTEXT_NAME__</span>
                                        </div>
                                        <div class='hotkey-description'>__DESCRIPTION__</div>
                                        <div class='hotkey-default'>По умолчанию: <kbd>__DEFAULT_DISPLAY__</kbd></div>
                                    </div>
                                    <div class='hotkey-controls'>
                                        <button class='hotkey-capture' type='button' aria-label='Назначить сочетание для «__TITLE__»'>
                                            <kbd>__DISPLAY__</kbd>
                                        </button>
                                        <button class='hotkey-reset' type='button' aria-label='Сбросить сочетание «__TITLE__»'>Сбросить</button>
                                    </div>
                                </article>
                )"

                row := StrReplace(row, "__CUSTOM_CLASS__", record.isCustom ? " is-custom" : "")
                row := StrReplace(row, "__ID__", Dashboard.HtmlEscape(record.id))
                row := StrReplace(row, "__CONTEXT__", Dashboard.HtmlEscape(record.context))
                row := StrReplace(row, "__BINDING__", Dashboard.HtmlEscape(record.binding))
                row := StrReplace(row, "__DEFAULT_BINDING__", Dashboard.HtmlEscape(record.defaultBinding))
                row := StrReplace(row, "__TITLE__", Dashboard.HtmlEscape(record.title))
                row := StrReplace(row, "__DESCRIPTION__", Dashboard.HtmlEscape(record.description))
                row := StrReplace(row, "__CONTEXT_NAME__", Dashboard.HtmlEscape(record.contextName))
                row := StrReplace(row, "__DEFAULT_DISPLAY__", Dashboard.HtmlEscape(record.defaultDisplay))
                row := StrReplace(row, "__DISPLAY__", Dashboard.HtmlEscape(record.display))
                html .= row
            }

            if (currentGroup != "")
                html .= "</div></section>"

            return html
        }

        static SortedHotkeyRecords() {
            records := HotkeySettings.Records()
            sorted := []

            for record in records {
                insertAt := sorted.Length + 1
                loop sorted.Length {
                    current := sorted[A_Index]
                    groupCompare := StrCompare(record.group, current.group, true)
                    if (groupCompare < 0
                        || (groupCompare = 0 && StrCompare(record.title, current.title, true) < 0)) {
                        insertAt := A_Index
                        break
                    }
                }
                sorted.InsertAt(insertAt, record)
            }

            return sorted
        }

        static HotkeysStatusText() {
            return HotkeySettings.StatusText()
        }

        static RussianPlural(count, one, few, many) {
            count := Abs(count)
            mod100 := Mod(count, 100)
            mod10 := Mod(count, 10)
            if (mod100 >= 11 && mod100 <= 14)
                return many
            if (mod10 = 1)
                return one
            if (mod10 >= 2 && mod10 <= 4)
                return few
            return many
        }
}
