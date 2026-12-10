; Static dashboard HTML shell with placeholders for runtime panel content.
class DashboardShell {
    static Template() {
        return "
        (
                <!doctype html>
                <html lang='ru'>
                <head>
                    <meta charset='utf-8'>
                    <meta name='viewport' content='width=device-width, initial-scale=1'>
                    <title>TypeMate</title>
                    <style>__CSS__</style>
                </head>
                <body>
                    <main class='app'>
                        <aside class='sidebar'>
                            <div class='brand'>
                                __BRAND_MARK__
                                <div class='brand-title'>TypeMate</div>
                            </div>
                            __GLOBAL_PROGRESS_HTML__
                            <nav class='tabs' aria-label='Разделы'>
                                <div class='nav-group nav-primary'>
                                    <div class='nav-group-label'>Работа</div>
                                    <button class='tab active' type='button' data-panel='jobPanel' data-shortcut='1' aria-keyshortcuts='1' aria-current='page'>
                                        <span class='tab-label'>Записи</span>
                                        <span class='tab-controls'><kbd>1</kbd></span>
                                    </button>
                                    <button class='tab__HOTSTRINGS_FEATURE_TAB_CLASS__' type='button' data-panel='hotstringsPanel' data-shortcut='2' aria-keyshortcuts='2'>
                                        <span class='tab-label'>Сокращения</span>
                                        <span class='tab-controls'>
                                            <span class='feature-status-dot__HOTSTRINGS_FEATURE_DOT_CLASS__' data-feature-indicator='hotstrings' aria-hidden='true'></span>
                                            <kbd>2</kbd>
                                        </span>
                                    </button>
                                    <button class='tab__NAMES_FEATURE_TAB_CLASS__' type='button' data-panel='namesPanel' data-shortcut='3' aria-keyshortcuts='3'>
                                        <span class='tab-label'>Имена участников</span>
                                        <span class='tab-controls'>
                                            <span class='feature-status-dot__NAMES_FEATURE_DOT_CLASS__' data-feature-indicator='names' aria-hidden='true'></span>
                                            <kbd>3</kbd>
                                        </span>
                                    </button>
                                </div>
                                <details class='nav-extras'>
                                    <summary class='nav-extras-toggle'>
                                        <span class='tab-label'>Инструменты</span>
                                        <span class='disclosure-chevron' aria-hidden='true'></span>
                                    </summary>
                                    <div class='nav-group nav-extras-links'>
                                        <button class='tab' type='button' data-panel='mediaPanel' data-shortcut='4' aria-keyshortcuts='4'>
                                            <span class='tab-label'>Очистка звука</span>
                                            <span class='tab-controls'><kbd>4</kbd></span>
                                        </button>
                                        <button class='tab' type='button' data-panel='vscodePanel' data-shortcut='5' aria-keyshortcuts='5'>
                                            <span class='tab-label'>Настройки VS Code</span>
                                            <span class='tab-controls'><kbd>5</kbd></span>
                                        </button>
                                        <button class='tab' type='button' data-panel='hotkeysPanel' data-shortcut='6' aria-keyshortcuts='6'>
                                            <span class='tab-label'>Горячие клавиши</span>
                                            <span class='tab-controls'><kbd>6</kbd></span>
                                        </button>
                                        <button class='tab' type='button' data-panel='dependenciesPanel' data-shortcut='7' aria-keyshortcuts='7'>
                                            <span class='tab-label'>Компоненты</span>
                                            <span class='tab-controls'><kbd>7</kbd></span>
                                        </button>
                                    </div>
                                </details>
                                <div class='nav-group nav-utility'>
                                    <button class='tab' type='button' data-panel='settingsPanel' data-shortcut='8' aria-keyshortcuts='8'>
                                        <span class='tab-label'>Настройки</span>
                                        <span class='tab-controls'><kbd>8</kbd></span>
                                    </button>
                                    <button class='tab' type='button' data-panel='quickStartPanel'>
                                        <span class='tab-label'>Быстрый старт</span>
                                    </button>
                                    <button class='tab' type='button' data-panel='helpPanel' data-shortcut='9' aria-keyshortcuts='9'>
                                        <span class='tab-label'>Как работать</span>
                                        <span class='tab-controls'><kbd>9</kbd></span>
                                    </button>
                                    <button class='tab nav-archive' type='button' data-panel='archivePanel' data-shortcut='0' aria-keyshortcuts='0' aria-label='Архив скрытых категорий сокращений'>
                                        <span class='tab-label archive-tab-label'>Архив<span class='archive-tab-dot__ARCHIVE_DOT_CLASS__' id='archiveTabDot' aria-hidden='true'></span></span>
                                        <span class='tab-controls'><kbd>0</kbd></span>
                                    </button>
                                </div>
                            </nav>
                        </aside>

                        <section class='workspace' aria-label='Рабочая область'>
                            <header class='dashboard-toolbar'>
                                <div class='dashboard-toolbar-row'>
                                    <section class='dashboard-wide-search' id='dashboardWideSearch' role='search' aria-label='Поиск по всем вкладкам'>
                                        <label class='dashboard-search-field'>
                                            <span class='visually-hidden'>Поиск по всем вкладкам</span>
                                            <template id='dashboardSearchIcon'><svg class='dashboard-search-icon' viewBox='0 0 24 24' aria-hidden='true' focusable='false'>
                                                <circle cx='10.8' cy='10.8' r='6.3'/><path d='m15.5 15.5 4.1 4.1'/>
                                            </svg></template>
                                            <input id='dashboardSearch' type='search' autocomplete='off' spellcheck='false' aria-controls='dashboardSearchResults' placeholder='Поиск по всем вкладкам'>
                                        </label>
                                    </section>
                                    <div class='dashboard-search-results' id='dashboardSearchResults' hidden>
                                        <p class='settings-search-empty' id='dashboardSearchStatus' role='status'></p>
                                        <ul id='dashboardSearchList' aria-label='Результаты поиска по всем вкладкам'></ul>
                                    </div>
                                    <div class='dashboard-toolbar-actions action-bar' role='group' aria-label='Конфиг и обновления'>
                                        <button class='secondary-button' type='button' data-user-config='import'>Загрузить конфиг</button>
                                        <button class='secondary-button' id='typeMateUpdateButton' type='button'>
                                            <span id='typeMateUpdateLabel' aria-live='polite'>Выпуски TypeMate</span>
                                        </button>
                                    </div>
                                </div>
                                <div class='dashboard-toolbar-feedback' id='dashboardToolbarFeedback'>
                                    <p id='dashboardToolbarMessage' role='status' aria-atomic='true'></p>
                                    <button class='icon-button' id='dashboardToolbarDismiss' type='button' aria-label='Скрыть сообщение' title='Скрыть сообщение' hidden>×</button>
                                </div>
                            </header>
                            <div class='content' id='dashboardContent'>
                            <div class='panel is-hidden__HOTSTRINGS_FEATURE_PANEL_CLASS__' id='hotstringsPanel' tabindex='-1' data-feature='hotstrings'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Сокращения</h1>
                                            <span class='section-message settings-message' id='hotstringGlobalMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Категории и сокращения, поиск по всей базе.</p>
                                    </div>
                                    <div class='page-actions'>
                                        <label class='feature-control' for='feature-hotstrings'>
                                            <span class='feature-state__HOTSTRINGS_FEATURE_STATE_CLASS__' data-feature-state='hotstrings'>__HOTSTRINGS_FEATURE_STATE__</span>
                                            <span class='feature-switch'>
                                                <input class='feature-toggle' id='feature-hotstrings' type='checkbox' data-feature='hotstrings'__HOTSTRINGS_FEATURE_CHECKED__>
                                                <span class='feature-switch-track'><span class='feature-switch-thumb'></span></span>
                                            </span>
                                        </label>
                                        <button class='primary-button' id='hotstringGlobalAddToggle' type='button' data-quick-action='true' data-quick-action-key='q'>Добавить сокращение</button>
                                        <button class='secondary-button' id='createCategoryButton' type='button' data-quick-action='true' data-quick-action-key='w'>Создать категорию</button>
                                        <button class='secondary-button' type='button' data-user-config='export'>Сохранить конфиг</button>
                                    </div>
                                </header>
                                <section class='hotstring-dashboard' aria-label='Поиск и добавление сокращений'>
                                    <div class='hotstring-dashboard-toolbar'>
                                        <label class='hotstring-global-search' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#hotstringGlobalSearch'>
                                            <span class='hotstring-global-search-label'>Поиск по всем сокращениям</span>
                                            <input id='hotstringGlobalSearch' type='search' autocomplete='off' spellcheck='false' placeholder='__HOTSTRING_SEARCH_PLACEHOLDER__'>
                                        </label>
                                    </div>

                                    <div class='hotstring-conflicts' id='hotstringConflictPanel'></div>
                                    <div class='hotstring-global-results' id='hotstringGlobalResults'></div>
                                </section>

                                <fieldset class='topic-list' id='categoryGrid' aria-label='Категории сокращений'>
                                    __CATEGORIES_HTML__
                                </fieldset>
                            </div>

                            <div class='panel is-hidden__NAMES_FEATURE_PANEL_CLASS__' id='namesPanel' tabindex='-1' data-feature='names'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Участники</h1>
                                            <span class='section-message settings-message' id='namesMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Имена для вставок и карты голосов, словарь и поиск.</p>
                                    </div>
                                    <div class='page-actions'>
                                        <label class='feature-control' for='feature-names'>
                                            <span class='feature-state__NAMES_FEATURE_STATE_CLASS__' data-feature-state='names'>__NAMES_FEATURE_STATE__</span>
                                            <span class='feature-switch'>
                                                <input class='feature-toggle' id='feature-names' type='checkbox' data-feature='names'__NAMES_FEATURE_CHECKED__>
                                                <span class='feature-switch-track'><span class='feature-switch-thumb'></span></span>
                                            </span>
                                        </label>
                                        <button class='primary-button' id='nameCollectionAddToggle' type='button' data-quick-action='true' data-quick-action-key='e' title='Добавить имена в словарь'>Добавить имя</button>
                                        <button class='secondary-button' id='nameCollectionOpenButton' type='button' data-quick-action='true' data-quick-action-key='r' title='Открыть словарь имён'>Словарь имён</button>
                                        <button class='secondary-button names-action' type='button' data-action='import' data-quick-action='true' data-quick-action-key='q' title='Загрузить назначения из TXT'>Загрузить из TXT</button>
                                        <button class='secondary-button names-action' type='button' data-action='export' data-quick-action='true' data-quick-action-key='w' title='Сохранить назначения и словарь имён в TXT'>Сохранить в TXT</button>
                                    </div>
                                </header>

                                <section class='respondent-workflow' aria-label='Участники'>
                                    <section class='hotstring-dashboard names-dashboard' aria-label='Поиск по словарю имён'>
                                        <div class='hotstring-dashboard-toolbar'>
                                            <label class='hotstring-global-search names-collection-search' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#nameCollectionSearch'>
                                                <span class='hotstring-global-search-label'>Поиск по словарю имён</span>
                                                <input id='nameCollectionSearch' type='search' autocomplete='off' spellcheck='false' placeholder='Поиск по именам в словаре'>
                                            </label>
                                        </div>

                                        <div class='hotstring-global-results name-global-results' id='nameGlobalResults'></div>
                                    </section>

                                    <div class='respondent-list' id='namesList'>
                                        __NAMES_HTML__
                                    </div>

                                    <button class='secondary-button danger-button names-action names-reset-all' type='button' data-action='resetAll' data-quick-action='true' data-quick-action-key='t' title='Вернуть стандартные имена на всех карточках'>Сбросить назначения</button>
                                    <details class='names-history' id='namesHistory'>
                                        <summary>История назначений</summary>
                                        <div class='names-history-list' id='namesHistoryList'></div>
                                    </details>
                                </section>
                            </div>

                            <div class='panel' id='jobPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Записи</h1>
                                            <span class='section-message settings-message' id='jobMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Подготовьте подсказки по записи и откройте свой текст в VS Code.</p>
                                    </div>
                                    <div class='page-actions'>
                                        <button class='primary-button setting-action' type='button' data-action='newJobFromFile' data-job-list-action data-quick-action='true' data-quick-action-key='q' title='Добавить медиафайл для расшифровки'>Добавить медиа</button>
                                        <button class='secondary-button setting-action' type='button' data-action='openJobsDir' data-job-list-action data-quick-action='true' data-quick-action-key='e' title='Открыть папку записей'>Открыть папку</button>
                                        __SETTINGS_GEAR_MEDIA__
                                    </div>
                                </header>

                                <section class='job-workflow' aria-label='Записи'>
                                    __JOB_HTML__
                                </section>
                            </div>

                            <div class='panel is-hidden' id='mediaPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Очистка звука</h1>
                                            <span class='section-message settings-message' id='mediaMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Очистка записи и подготовка файлов для просмотра в VLC.</p>
                                    </div>
                                    <div class='page-actions'>
                                        __SETTINGS_GEAR_MEDIA__
                                    </div>
                                </header>

                                <fieldset class='settings-list' aria-label='Инструменты обработки медиа'>
                                    __MEDIA_HTML__
                                </fieldset>
                            </div>

                            <div class='panel is-hidden' id='vscodePanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Настройки VS Code</h1>
                                            <span class='section-message settings-message' id='vscodeMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Настройки расширения TypeMate в редакторе. Изменения сохраняются сразу.</p>
                                    </div>
                                    <div class='page-actions'>
                                    <button class='primary-button vscode-action' type='button' data-action='sync' data-quick-action='true' data-quick-action-key='q' title='Записать настройки дашборда в VS Code'>Применить в VS Code</button>
                                    </div>
                                </header>

                                <div class='dashboard-section-toolbar'>
                                    <label class='dashboard-search-field' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#vscodeSettingsSearch'>
                                        <span class='visually-hidden'>Поиск настроек</span>
                                        <input id='vscodeSettingsSearch' type='search' autocomplete='off' spellcheck='false' placeholder='Название или описание настройки'>
                                    </label>
                                </div>
                                <p class='settings-search-empty is-hidden' id='vscodeSettingsEmpty' role='status'>Ничего не найдено.</p>

                                <fieldset class='settings-list' id='vscodeSettingsList' aria-label='VS Code расширение'>
                                    __VSCODE_SETTINGS_HTML__
                                </fieldset>
                            </div>

                            <div class='panel is-hidden' id='hotkeysPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Горячие клавиши</h1>
                                            <span class='section-message settings-message' id='hotkeyMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Ищите по названию или сочетанию. Чтобы изменить клавишу, нажмите на неё в списке.</p>
                                    </div>
                                    <div class='page-actions'>
                                        <div class='status is-hidden' id='hotkeyPreviewChip' role='status' aria-live='polite'></div>
                                        <div class='status' id='hotkeyStatus'>__HOTKEYS_STATUS__</div>
                                    </div>
                                </header>

                                <div class='panel-toolbar hotkeys-toolbar'>
                                    <label class='hotkey-search field-as-placeholder' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#hotkeySearch'>
                                        <span class='visually-hidden'>Поиск по горячим клавишам</span>
                                        <input id='hotkeySearch' type='search' autocomplete='off' spellcheck='false' placeholder='Например, пауза или Ctrl + Пробел'>
                                    </label>
                                    <button class='secondary-button danger-button' id='resetAllHotkeys' type='button' data-quick-action='true' data-quick-action-key='q' title='Сбросить все сочетания клавиш'>Сбросить все</button>
                                </div>
                                <p class='settings-search-empty is-hidden' id='hotkeySearchEmpty' role='status'>Ничего не найдено.</p>

                                <div class='hotkey-list' id='hotkeyList'>
                                    __HOTKEYS_HTML__
                                </div>
                                <div class='hotkey-list'>
                                    __FIXED_HOTKEYS_HTML__
                                </div>
                            </div>

                            <div class='panel is-hidden' id='dependenciesPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Компоненты</h1>
                                            <span class='section-message settings-message' id='dependenciesMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p id='transcriptionReadiness' role='status'>Проверяем готовность к расшифровке…</p>
                                    </div>
                                    <div class='page-actions'>
                                        <button class='secondary-button' type='button' data-help-panel='helpPanel'>Как работать</button>
                                        <button class='primary-button setting-action' id='prepareTranscriptionComponent' type='button' data-action='' hidden></button>
                                        <button class='primary-button setting-action' type='button' data-action='checkDependencies' data-quick-action='true' data-quick-action-key='q' title='Проверить все компоненты'>Проверить всё</button>
                                    </div>
                                </header>

                                <fieldset class='settings-list' aria-label='Компоненты TypeMate'>
                                    __DEPENDENCIES_HTML__
                                </fieldset>
                            </div>

                            <div class='panel is-hidden' id='settingsPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Настройки</h1>
                                            <span class='section-message settings-message' id='settingsMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Поведение TypeMate, медиа и VLC.</p>
                                    </div>
                                </header>

                                <fieldset class='settings-list' aria-label='Настройки TypeMate'>
                                    __SETTINGS_HTML__
                                </fieldset>
                            </div>

                            <div class='panel is-hidden' id='quickStartPanel' tabindex='-1'>
                                <header class='page-header quick-start-header'>
                                    <div class='page-heading'>
                                        <h1 id='quickStartTop'>Быстрый старт</h1>
                                        <p>Познакомьтесь с TypeMate на примере одной расшифровки.</p>
                                    </div>
                                    <span class='quick-start-duration'>15–20 минут с практикой</span>
                                </header>
                                __QUICK_START_HTML__
                            </div>

                            <div class='panel is-hidden' id='helpPanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Как работать</h1>
                                            <span class='section-message settings-message' id='helpMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>От первой записи до готового текста в VS Code.</p>
                                    </div>
                                    <a class='secondary-button help-start-button' href='#quickStartPanel' data-help-panel='quickStartPanel'>Быстрый старт</a>
                                </header>

                                <section class='help-layout' aria-label='Справка TypeMate'>
                                    __HELP_HTML__
                                </section>
                            </div>

                            <div class='panel is-hidden' id='archivePanel' tabindex='-1'>
                                <header class='page-header'>
                                    <div class='page-heading'>
                                        <div class='page-title-row'>
                                            <div class='page-title-line'>
                                            <h1>Архив</h1>
                                            <span class='section-message settings-message' id='archiveMessage' role='status' aria-live='polite'></span>
                                            </div>
                                        </div>
                                        <p>Категории сокращений, которые вы скрыли из раздела «Сокращения». Можно вернуть в работу или удалить навсегда.</p>
                                    </div>
                                    <div class='page-actions'>
                                        <div class='status' id='archiveStatus'>__ARCHIVE_STATUS__</div>
                                    </div>
                                </header>

                                <section class='archive-list' id='archiveList' aria-label='Архив категорий'>
                                    __ARCHIVE_HTML__
                                </section>
                            </div>
                            </div>
                        </section>
                    </main>

                    <div class='modal-backdrop is-hidden' id='nameCollectionAddModal' aria-hidden='true'>
                        <section class='hotstring-add-modal name-collection-add-modal' role='dialog' aria-modal='true' aria-labelledby='nameCollectionAddModalTitle'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <div class='modal-title-line'>
                                        <h2 id='nameCollectionAddModalTitle'>Добавление имён</h2>
                                        <span class='section-message settings-message' id='nameCollectionAddModalMessage' role='status' aria-live='polite'></span>
                                        </div>
                                    </div>
                                    <p class='modal-header-hint'>Одно имя на строку или через запятую.</p>
                                </div>
                                <button class='icon-button' id='nameCollectionAddModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>
                            <form class='name-collection-add-form' id='nameCollectionAddForm'>
                                <div class='hotstring-duplicate-warning name-collection-duplicate-warning' id='nameCollectionDuplicateWarning' role='status' aria-live='polite' hidden></div>
                                <label class='name-collection-add-field field-as-placeholder'>
                                    <span class='visually-hidden'>Имена</span>
                                    <textarea id='nameCollectionAddInput' rows='6' spellcheck='false' placeholder='Малика&#10;Екатерина&#10;Алексей, Жулдыз'></textarea>
                                </label>
                                <div class='name-collection-suggestions' id='nameCollectionSuggestions' role='group' aria-label='Варианты имён' hidden></div>
                                <div class='name-collection-add-actions hotstring-global-actions'>
                                    <button class='primary-button' id='nameCollectionAddSave' type='submit'>Добавить</button>
                                    <button class='secondary-button' id='nameCollectionAddCancel' type='button'>Отменить</button>
                                </div>
                            </form>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='nameCollectionModal' aria-hidden='true'>
                        <section class='hotstring-modal name-collection-modal' role='dialog' aria-modal='true' aria-labelledby='nameCollectionModalTitle' aria-describedby='nameCollectionModalDescription'>
                            <header class='modal-header hotstring-modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <div class='modal-title-stack'>
                                            <div class='modal-title-line'>
                                            <span class='modal-title-heading'>
                                                <h2 class='topic-title' id='nameCollectionModalTitle'>Словарь имён</h2>
                                                <span class='topic-count modal-title-count' id='nameCollectionModalCount'></span>
                                                <span class='section-message settings-message' id='nameCollectionModalMessage' role='status' aria-live='polite'></span>
                                            </span>
                                            </div>
                                            <p class='topic-description' id='nameCollectionModalDescription'></p>
                                        </div>
                                    </div>
                                </div>
                                <div class='modal-header-actions page-actions'>
                                    <button class='primary-button' id='nameCollectionModalAddButton' type='button' data-quick-action='true' data-quick-action-key='q' title='Добавить имя в словарь'>Добавить имя</button>
                                    <button class='icon-button' id='nameCollectionModalClose' type='button' aria-label='Закрыть'>×</button>
                                </div>
                            </header>

                            <div class='hotstring-modal-search-row'>
                                <label class='hotstring-global-search hotstring-modal-category-search' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#nameCollectionModalSearch'>
                                    <span class='hotstring-global-search-label'>Поиск по словарю имён</span>
                                    <input id='nameCollectionModalSearch' type='search' autocomplete='off' spellcheck='false' placeholder='Поиск по именам'>
                                </label>
                            </div>

                            <label class='name-collection-personal'><input id='nameCollectionOnlyPersonal' type='checkbox'>Только личные</label>
                            <div class='hotstring-list hotstring-category-results name-collection-results' id='nameCollectionModalList'></div>
                            <nav class='name-collection-pages' id='nameCollectionPages' aria-label='Страницы словаря имён' hidden>
                                <button class='secondary-button' id='nameCollectionPrevious' type='button'>Назад</button>
                                <span id='nameCollectionRange' role='status'></span>
                                <button class='secondary-button' id='nameCollectionNext' type='button'>Дальше</button>
                            </nav>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='hotstringGlobalModal' aria-hidden='true'>
                        <section class='hotstring-add-modal' role='dialog' aria-modal='true' aria-labelledby='hotstringGlobalModalTitle'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <div class='modal-title-line'>
                                        <h2 id='hotstringGlobalModalTitle'>Создание сокращения</h2>
                                        <span class='section-message settings-message' id='hotstringGlobalModalMessage' role='status' aria-live='polite'></span>
                                        </div>
                                    </div>
                                    <p class='modal-header-hint' id='hotstringGlobalModalHint'>Короткий текст заменится на нужную фразу.</p>
                                </div>
                                <button class='icon-button' id='hotstringGlobalModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>

                            <form class='hotstring-global-form is-hidden' id='hotstringGlobalForm'>
                                <div class='hotstring-add-fields hotstring-add-fields-primary'>
                                    <label class='hotstring-global-abbr-field'>
                                        <span>Сокращение</span>
                                        <input id='hotstringGlobalAbbr' type='text' autocomplete='off' spellcheck='false' placeholder='Сокращение' aria-describedby='hotstringGlobalAbbrHintStatus'>
                                        <span class='visually-hidden' id='hotstringGlobalAbbrHintStatus'></span>
                                    </label>
                                    <label class='hotstring-global-replacement-field'>
                                        <span>Текст замены</span>
                                        <input id='hotstringGlobalReplacement' type='text' autocomplete='off' spellcheck='false' placeholder='Текст замены'>
                                    </label>
                                    <div class='hotstring-global-category-field'>
                                        <label id='hotstringGlobalCategoryLabel' for='hotstringGlobalCategory'>Категория</label>
                                        <select id='hotstringGlobalCategory' aria-labelledby='hotstringGlobalCategoryLabel' data-default-category='__DEFAULT_HOTSTRING_CATEGORY__'>
                                            __HOTSTRING_CATEGORY_OPTIONS__
                                        </select>
                                    </div>
                                </div>
                                <div class='hotstring-duplicate-warning' id='hotstringDuplicateWarning' role='status' aria-live='polite' hidden></div>
                                <div class='hotstring-add-fields hotstring-add-fields-secondary'>
                                    <div class='hotstring-options-panel hotstring-options-panel--simple hotstring-options-panel--list hotstring-options-field' id='hotstringGlobalOptionsPanel'></div>
                                    <input id='hotstringGlobalOptions' type='hidden' value=''>
                                    <div class='hotstring-result-card' aria-live='polite'>
                                        <div class='hotstring-result-kicker'>Как сработает</div>
                                        <div class='hotstring-result-body'>
                                            <div class='hotstring-live-preview' id='hotstringGlobalModeExample'></div>
                                            <p class='hotstring-live-hint' id='hotstringGlobalModeHelp'></p>
                                        </div>
                                    </div>
                                </div>
                                <div class='hotstring-add-fields hotstring-add-new-category-row hotstring-global-new-category-row is-hidden'>
                                    <label class='hotstring-global-new-category hotstring-global-new-category-name field-as-placeholder is-hidden'>
                                        <span class='visually-hidden'>Новая категория</span>
                                        <input id='hotstringGlobalNewCategory' type='text' maxlength='48' autocomplete='off' spellcheck='false' placeholder='Новая категория'>
                                    </label>
                                    <label class='hotstring-global-new-category hotstring-global-new-category-description field-as-placeholder is-hidden'>
                                        <span class='visually-hidden'>Описание категории</span>
                                        <input id='hotstringGlobalNewCategoryDescription' type='text' maxlength='120' autocomplete='off' spellcheck='false' placeholder='Описание (необязательно)'>
                                    </label>
                                </div>
                                <div class='hotstring-global-actions'>
                                    <button class='primary-button' id='hotstringGlobalSave' type='submit'>Добавить сокращение</button>
                                    <button class='secondary-button' id='hotstringGlobalCancel' type='button'>Отменить</button>
                                </div>
                            </form>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='hotstringModal' aria-hidden='true'>
                        <section class='hotstring-modal' role='dialog' aria-modal='true' aria-labelledby='hotstringModalTitle'>
                            <header class='modal-header hotstring-modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <div class='modal-title-stack'>
                                            <div class='modal-title-line'>
                                            <span class='modal-title-heading'>
                                                <h2 class='topic-title' id='hotstringModalTitle'>Категория</h2>
                                                <span class='topic-count modal-title-count' id='hotstringModalCount'></span>
                                                <span class='section-message settings-message' id='hotstringModalMessage' role='status' aria-live='polite'></span>
                                            </span>
                                            </div>
                                            <p class='topic-description' id='hotstringModalDescription'>Поиск, добавление и редактирование сокращений в категории.</p>
                                        </div>
                                    </div>
                                </div>
                                <div class='modal-header-actions page-actions'>
                                    <button class='primary-button' id='hotstringAddButton' type='button' data-quick-action='true' data-quick-action-key='q' title='Добавить сокращение в категорию'>Добавить сокращение</button>
                                    <button class='icon-button' id='hotstringModalClose' type='button' aria-label='Закрыть'>×</button>
                                </div>
                            </header>

                            <div class='hotstring-modal-search-row'>
                                <label class='hotstring-global-search hotstring-modal-category-search' data-quick-action='true' data-quick-action-key='s' data-quick-focus='#hotstringSearch'>
                                    <span class='hotstring-global-search-label'>Поиск по сокращениям в категории</span>
                                    <input id='hotstringSearch' type='search' autocomplete='off' spellcheck='false' placeholder='Поиск по сокращениям'>
                                </label>
                            </div>

                            <form class='hotstring-form is-hidden' id='hotstringForm'>
                                <input id='hotstringEntryId' type='hidden'>
                                <label>
                                    <span>Сокращение</span>
                                    <input id='hotstringAbbr' type='text' autocomplete='off' spellcheck='false'>
                                </label>
                                <label>
                                    <span>Текст замены</span>
                                    <input id='hotstringReplacement' type='text' autocomplete='off' spellcheck='false'>
                                </label>
                                <div class='hotstring-form-options-field hotstring-options-field'>
                                    <div class='hotstring-options-panel hotstring-options-panel--simple hotstring-options-panel--list' id='hotstringOptionsPanel'></div>
                                    <input id='hotstringOptions' type='hidden' value=''>
                                    <div class='hotstring-result-card' aria-live='polite'>
                                        <div class='hotstring-result-kicker'>Как сработает</div>
                                        <div class='hotstring-result-body'>
                                            <div class='hotstring-live-preview' id='hotstringModeExample'></div>
                                            <p class='hotstring-live-hint' id='hotstringModeHelp'></p>
                                        </div>
                                    </div>
                                </div>
                                <div class='hotstring-form-actions'>
                                    <button class='primary-button' id='hotstringSaveButton' type='submit'>Сохранить</button>
                                    <button class='secondary-button' id='hotstringCancelButton' type='button'>Отменить</button>
                                </div>
                            </form>

                            <div class='hotstring-list hotstring-category-results' id='hotstringList'></div>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='categoryModal' aria-hidden='true'>
                        <section class='category-modal' role='dialog' aria-modal='true' aria-labelledby='categoryModalTitle'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <div class='modal-title-line'>
                                        <h2 id='categoryModalTitle'>Создание категории</h2>
                                        <span class='section-message settings-message' id='categoryModalMessage' role='status' aria-live='polite'></span>
                                        </div>
                                    </div>
                                    <p class='modal-header-hint' id='categoryModalHint'>Новая группа для пользовательских сокращений в общем списке.</p>
                                </div>
                                <button class='icon-button' id='categoryModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>
                            <form class='category-form' id='categoryForm'>
                                <label>
                                    <span>Название</span>
                                    <input id='categoryName' type='text' maxlength='48' autocomplete='off' spellcheck='false' required>
                                </label>
                                <label>
                                    <span>Описание (необязательно)</span>
                                    <input id='categoryDescription' type='text' maxlength='120' autocomplete='off' spellcheck='false'>
                                </label>
                                <div class='category-actions'>
                                    <button class='primary-button' id='categorySaveButton' type='submit'>Создать</button>
                                    <button class='secondary-button' id='categoryCancelButton' type='button'>Отменить</button>
                                </div>
                            </form>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='textFileModal' aria-hidden='true'>
                        <section class='text-file-modal' role='dialog' aria-modal='true' aria-labelledby='textFileModalTitle'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <h2 id='textFileModalTitle'>Просмотр файла</h2>
                                    </div>
                                    <p class='modal-header-hint' id='textFileModalDescription'></p>
                                </div>
                                <button class='icon-button' id='textFileModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>
                            <div class='text-file-path' id='textFilePath'></div>
                            <div class='text-file-toolbar'>
                                <div class='text-file-job-actions is-hidden' id='textFileJobActions'></div>
                                <label class='text-file-search-field' for='textFileSearch'>
                                    <input id='textFileSearch' class='text-file-search-input' type='text' autocomplete='off' spellcheck='false' placeholder='Поиск по тексту или таймкоду' aria-label='Поиск по тексту или таймкоду'>
                                </label>
                                <div class='text-file-search-actions'>
                                    <span class='text-file-search-count' id='textFileSearchCount'>0</span>
                                    <button class='secondary-button text-file-search-button' id='textFileSearchPrev' type='button'>Назад</button>
                                    <button class='secondary-button text-file-search-button' id='textFileSearchNext' type='button'>Далее</button>
                                </div>
                            </div>
                            <div class='text-file-table-wrap is-hidden' id='textFileTableWrap'></div>
                            <pre class='text-file-content' id='textFileContent'></pre>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='confirmModal' aria-hidden='true'>
                        <section class='confirm-modal' role='dialog' aria-modal='true' aria-labelledby='confirmModalTitle' aria-describedby='confirmModalMessage'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <h2 id='confirmModalTitle'>Выполнение операции</h2>
                                    </div>
                                    <p class='modal-header-hint' id='confirmModalSubtitle'>Последствия выбранной операции для данных приложения.</p>
                                </div>
                                <button class='icon-button' id='confirmModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>
                            <div class='confirm-message' id='confirmModalMessage'></div>
                            <div class='confirm-actions'>
                                <button class='primary-button' id='confirmModalAccept' type='button'>Подтвердить</button>
                                <button class='secondary-button' id='confirmModalCancel' type='button'>Отменить</button>
                            </div>
                        </section>
                    </div>

                    <div class='modal-backdrop is-hidden' id='transcriptRegexHelpModal' aria-hidden='true'>
                        <section class='confirm-modal transcript-regex-help-modal' role='dialog' aria-modal='true' aria-labelledby='transcriptRegexHelpModalTitle'>
                            <header class='modal-header'>
                                <div class='modal-title-block'>
                                    <div class='modal-title-row'>
                                        <h2 id='transcriptRegexHelpModalTitle'>Памятка по регулярным выражениям</h2>
                                    </div>
                                    <p class='modal-header-hint'>Шаблоны и примеры для режима «.*»</p>
                                </div>
                                <button class='icon-button' id='transcriptRegexHelpModalClose' type='button' aria-label='Закрыть'>×</button>
                            </header>
                            <div class='transcript-regex-help-body'>
                                <section class='transcript-regex-help-patterns' aria-label='Шаблоны'>
                                    <article class='transcript-regex-help-pattern'>
                                        <code class='transcript-regex-help-token'>\s+</code>
                                        <span class='transcript-regex-help-desc'>Один или несколько пробелов</span>
                                        <code class='transcript-regex-help-sample'>как\s+раз</code>
                                    </article>
                                    <article class='transcript-regex-help-pattern'>
                                        <code class='transcript-regex-help-token'>[её]</code>
                                        <span class='transcript-regex-help-desc'>Любой символ из набора</span>
                                        <code class='transcript-regex-help-sample'>вс[её]</code>
                                    </article>
                                    <article class='transcript-regex-help-pattern is-plain'>
                                        <code class='transcript-regex-help-token'>[-‐‑‒–—]</code>
                                        <span class='transcript-regex-help-desc'>Любой короткий или длинный дефис</span>
                                    </article>
                                    <article class='transcript-regex-help-pattern'>
                                        <code class='transcript-regex-help-token'>(...)</code>
                                        <span class='transcript-regex-help-desc'>Группа для замены</span>
                                        <code class='transcript-regex-help-sample'>$1</code>
                                    </article>
                                    <article class='transcript-regex-help-pattern'>
                                        <code class='transcript-regex-help-token'>?</code>
                                        <span class='transcript-regex-help-desc'>Предыдущий символ необязателен</span>
                                        <code class='transcript-regex-help-sample'>тс?я</code>
                                    </article>
                                    <article class='transcript-regex-help-pattern'>
                                        <code class='transcript-regex-help-token'>.*</code>
                                        <span class='transcript-regex-help-desc'>Любой текст — лучше ограничивать</span>
                                        <code class='transcript-regex-help-sample'>[^.!?]*</code>
                                    </article>
                                </section>
                                <section class='transcript-regex-help-examples' aria-label='Примеры'>
                                    <article class='transcript-regex-help-example'>
                                        <span class='transcript-regex-help-example-title'>Дефис между словами</span>
                                        <code class='transcript-regex-help-field'>(\s)[-‐‑‒–](\s)</code>
                                        <span class='transcript-regex-help-arrow' aria-hidden='true'>→</span>
                                        <code class='transcript-regex-help-field'>$1—$2</code>
                                    </article>
                                    <article class='transcript-regex-help-example'>
                                        <span class='transcript-regex-help-example-title'>Разные дефисы</span>
                                        <code class='transcript-regex-help-field'>как\s+раз[-‐‑‒–—]таки</code>
                                        <span class='transcript-regex-help-arrow' aria-hidden='true'>→</span>
                                        <code class='transcript-regex-help-field'>как раз таки</code>
                                    </article>
                                    <article class='transcript-regex-help-example'>
                                        <span class='transcript-regex-help-example-title'>Порядок слов</span>
                                        <code class='transcript-regex-help-field'>(\S+)\s+(\S+)</code>
                                        <span class='transcript-regex-help-arrow' aria-hidden='true'>→</span>
                                        <code class='transcript-regex-help-field'>$2 $1</code>
                                    </article>
                                </section>
                            </div>
                            <div class='confirm-actions'>
                                <button class='primary-button' id='transcriptRegexHelpModalDone' type='button'>Понятно</button>
                            </div>
                        </section>
                    </div>

                    <div class='dashboard-tooltip is-hidden' id='dashboardTooltip' role='tooltip'></div>

                    <script type='application/json' id='hotstringBootstrap'>__HOTSTRING_BOOTSTRAP_JSON__</script>
                    <script type='application/json' id='namesBootstrap'>__NAMES_BOOTSTRAP_JSON__</script>
                    <script>
                        __JS__
                    </script>
                </body>
                </html>
        )"
    }

    static SettingsGearButton(sectionId, title) {
        sectionId := Trim(sectionId)
        title := Trim(title)
        if (sectionId = "" || title = "")
            return ""

        html := "
        (
                                        <button class='page-settings-button' type='button' data-client-action='openSettingsSection' data-settings-section='__SECTION__' data-quick-action='true' data-quick-action-key='r' title='__TITLE__' aria-label='__TITLE__'>
                                            <svg class='page-settings-icon' viewBox='0 0 16 16' aria-hidden='true' focusable='false'>
                                                <path fill='currentColor' d='M6.4 1.5h3.2l.3 1.5c.5.2 1 .4 1.4.8l1.5-.5 1.6 2.8-1.2 1c.1.5.1 1.1 0 1.6l1.2 1-1.6 2.8-1.5-.5c-.4.3-.9.6-1.4.8l-.3 1.5H6.4l-.3-1.5c-.5-.2-1-.4-1.4-.8l-1.5.5-1.6-2.8 1.2-1c-.1-.5-.1-1.1 0-1.6l-1.2-1 1.6-2.8 1.5.5c.4-.3.9-.6 1.4-.8l.3-1.5ZM8 6.2a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6Z'></path>
                                            </svg>
                                        </button>
        )"
        html := StrReplace(html, "__SECTION__", Dashboard.HtmlEscape(sectionId))
        return StrReplace(html, "__TITLE__", Dashboard.HtmlEscape(title))
    }
}
