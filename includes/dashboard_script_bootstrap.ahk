; Dashboard WebView script: DOM references and panel state.
class DashboardScriptBootstrap {
    static Part() {
        return "
        (
                var categoryGrid = document.getElementById('categoryGrid');
                var topicRows = Array.prototype.slice.call(document.querySelectorAll('.topic-row'));
                var topicManageButtons = Array.prototype.slice.call(document.querySelectorAll('.topic-manage'));
                var topicArchiveButtons = Array.prototype.slice.call(document.querySelectorAll('.topic-archive'));
                var archiveList = document.getElementById('archiveList');
                var archiveStatus = document.getElementById('archiveStatus');
                var archiveMessage = document.getElementById('archiveMessage');
                var archiveTabDot = document.getElementById('archiveTabDot');
                var hotstringGlobalSearch = document.getElementById('hotstringGlobalSearch');
                var hotstringGlobalAddToggle = document.getElementById('hotstringGlobalAddToggle');
                var hotstringGlobalModal = document.getElementById('hotstringGlobalModal');
                var hotstringGlobalModalTitle = document.getElementById('hotstringGlobalModalTitle');
                var hotstringGlobalModalMessage = document.getElementById('hotstringGlobalModalMessage');
                var hotstringGlobalModalClose = document.getElementById('hotstringGlobalModalClose');
                var hotstringGlobalForm = document.getElementById('hotstringGlobalForm');
                var hotstringGlobalCategory = document.getElementById('hotstringGlobalCategory');
                var hotstringGlobalNewCategory = document.getElementById('hotstringGlobalNewCategory');
                var hotstringGlobalNewCategoryDescription = document.getElementById('hotstringGlobalNewCategoryDescription');
                var hotstringGlobalAbbr = document.getElementById('hotstringGlobalAbbr');
                var hotstringGlobalReplacement = document.getElementById('hotstringGlobalReplacement');
                var hotstringGlobalOptions = document.getElementById('hotstringGlobalOptions');
                var hotstringGlobalOptionsPanel = document.getElementById('hotstringGlobalOptionsPanel');
                var hotstringGlobalModeHelp = document.getElementById('hotstringGlobalModeHelp');
                var hotstringGlobalModeExample = document.getElementById('hotstringGlobalModeExample');
                var hotstringOptionsPanel = document.getElementById('hotstringOptionsPanel');
                var hotstringModeExample = document.getElementById('hotstringModeExample');
                var hotstringGlobalSave = document.getElementById('hotstringGlobalSave');
                var hotstringGlobalCancel = document.getElementById('hotstringGlobalCancel');
                var hotstringDuplicateWarning = document.getElementById('hotstringDuplicateWarning');
                var hotstringGlobalMessage = document.getElementById('hotstringGlobalMessage');
                var hotstringConflictPanel = document.getElementById('hotstringConflictPanel');
                var hotstringGlobalResults = document.getElementById('hotstringGlobalResults');
                var settingCheckboxes = Array.prototype.slice.call(document.querySelectorAll('.setting-checkbox'));
                var settingNumberInputs = Array.prototype.slice.call(document.querySelectorAll('.setting-number'));
                var settingSelects = Array.prototype.slice.call(document.querySelectorAll('.setting-select'));
                var settingActionButtons = Array.prototype.slice.call(document.querySelectorAll('.setting-action'));
                var vscodeSettingCheckboxes = Array.prototype.slice.call(document.querySelectorAll('.vscode-setting-checkbox'));
                var vscodeSettingNumberInputs = Array.prototype.slice.call(document.querySelectorAll('.vscode-setting-number'));
                var vscodeSettingTextareas = Array.prototype.slice.call(document.querySelectorAll('.vscode-setting-textarea'));
                var vscodeSettingColorInputs = Array.prototype.slice.call(document.querySelectorAll('.vscode-setting-color'));
                var vscodeActionButtons = Array.prototype.slice.call(document.querySelectorAll('.vscode-action'));
                var respondentInputs = Array.prototype.slice.call(document.querySelectorAll('.respondent-input'));
                var respondentResetButtons = Array.prototype.slice.call(document.querySelectorAll('.respondent-reset'));
                var namesActionButtons = Array.prototype.slice.call(document.querySelectorAll('.names-action'));
                var nameCollectionSearch = document.getElementById('nameCollectionSearch');
                var nameGlobalResults = document.getElementById('nameGlobalResults');
                var nameCollectionAddToggle = document.getElementById('nameCollectionAddToggle');
                var nameCollectionOpenButton = document.getElementById('nameCollectionOpenButton');
                var nameCollectionAddModal = document.getElementById('nameCollectionAddModal');
                var nameCollectionAddModalTitle = document.getElementById('nameCollectionAddModalTitle');
                var nameCollectionAddModalMessage = document.getElementById('nameCollectionAddModalMessage');
                var nameCollectionAddModalClose = document.getElementById('nameCollectionAddModalClose');
                var nameCollectionAddForm = document.getElementById('nameCollectionAddForm');
                var nameCollectionAddInput = document.getElementById('nameCollectionAddInput');
                var nameCollectionDuplicateWarning = document.getElementById('nameCollectionDuplicateWarning');
                var nameCollectionAddSave = document.getElementById('nameCollectionAddSave');
                var nameCollectionAddCancel = document.getElementById('nameCollectionAddCancel');
                var nameCollectionModal = document.getElementById('nameCollectionModal');
                var nameCollectionModalTitle = document.getElementById('nameCollectionModalTitle');
                var nameCollectionModalCount = document.getElementById('nameCollectionModalCount');
                var nameCollectionModalDescription = document.getElementById('nameCollectionModalDescription');
                var nameCollectionModalMessage = document.getElementById('nameCollectionModalMessage');
                var nameCollectionModalClose = document.getElementById('nameCollectionModalClose');
                var nameCollectionModalAddButton = document.getElementById('nameCollectionModalAddButton');
                var nameCollectionModalSearch = document.getElementById('nameCollectionModalSearch');
                var nameCollectionModalList = document.getElementById('nameCollectionModalList');
                var namesBootstrapData = { collection: [] };
                try {
                    var namesBootstrapNode = document.getElementById('namesBootstrap');
                    if (namesBootstrapNode && namesBootstrapNode.textContent) {
                        namesBootstrapData = JSON.parse(namesBootstrapNode.textContent);
                    }
                } catch (bootstrapError) {
                    namesBootstrapData = { collection: [] };
                }
                var nameCollectionNames = Array.isArray(namesBootstrapData.collection)
                    ? namesBootstrapData.collection.map(function (entry) {
                        return String(entry && entry.name || entry || '').trim();
                    }).filter(Boolean)
                    : [];
                var savedNameCollectionNames = nameCollectionNames.slice();
                var hotkeyRows = Array.prototype.slice.call(document.querySelectorAll('#hotkeyList .hotkey-row'));
                var hotkeyGroups = Array.prototype.slice.call(document.querySelectorAll('.hotkey-group'));
                var hotkeyList = document.getElementById('hotkeyList');
                var hotkeySearch = document.getElementById('hotkeySearch');
                var hotkeySearchEmpty = document.getElementById('hotkeySearchEmpty');
                var hotkeyStatus = document.getElementById('hotkeyStatus');
                var hotkeyPreviewChip = document.getElementById('hotkeyPreviewChip');
                var hotkeyMessage = document.getElementById('hotkeyMessage');
                var resetAllHotkeys = document.getElementById('resetAllHotkeys');
                var vscodeSettingsSearch = document.getElementById('vscodeSettingsSearch');
                var vscodeSettingsEmpty = document.getElementById('vscodeSettingsEmpty');
                var tabs = Array.prototype.slice.call(document.querySelectorAll('.tab'));
                var featureToggles = Array.prototype.slice.call(document.querySelectorAll('.feature-toggle[data-feature]'));
                var featureStateLabels = Array.prototype.slice.call(document.querySelectorAll('[data-feature-state]'));
                var featureStatusDots = Array.prototype.slice.call(document.querySelectorAll('[data-feature-indicator]'));
                var panels = Array.prototype.slice.call(document.querySelectorAll('.panel'));
                var dashboardContent = document.getElementById('dashboardContent');
                var hotstringsPanel = document.getElementById('hotstringsPanel');
                var globalProgress = document.getElementById('globalProgress');
                var globalProgressTitle = document.getElementById('globalProgressTitle');
                var globalProgressText = document.getElementById('globalProgressText');
                var globalProgressBar = document.getElementById('globalProgressBar');
                var globalProgressFill = document.getElementById('globalProgressFill');
                var namesMessage = document.getElementById('namesMessage');
                var settingsMessage = document.getElementById('settingsMessage');
                var jobMessage = document.getElementById('jobMessage');
                var mediaMessage = document.getElementById('mediaMessage');
                var vscodeMessage = document.getElementById('vscodeMessage');
                var dependenciesMessage = document.getElementById('dependenciesMessage');
                var hotstringOptionsSelectUid = 0;
                var hotstringDemoState = new WeakMap();
                var lastHotstringDemoFocusKey = '';
                var hotstringOptionToggleGroups = [
                    {
                        id: 'insertMode',
                        label: 'Режим срабатывания',
                        collapsible: true,
                        items: [
                            {
                                kind: 'standard',
                                key: 'standard',
                                label: 'Стандартный',
                                hint: 'Пробел, Enter или знак препинания запускает замену; регистр подстраивается под набор',
                                title: 'Обычное сокращение: завершите набор пробелом или Enter, регистр замены следует за набором'
                            },
                            {
                                kind: 'flag',
                                key: '*',
                                code: '*',
                                label: 'Мгновенный',
                                hint: 'Замена сработает сразу после последней буквы сокращения',
                                title: 'Завершающий символ (пробел, точка, Enter) не нужен для срабатывания'
                            },
                            {
                                kind: 'flag',
                                key: '?',
                                code: '?',
                                label: 'Внутри слова',
                                hint: 'Сработает, даже если перед сокращением стоит буква или цифра',
                                title: 'Сокращение срабатывает внутри другого слова'
                            },
                            {
                                kind: 'flag',
                                key: 'B0',
                                code: 'B0',
                                label: 'Без стирания',
                                hint: 'Сокращение остаётся в тексте, замена добавляется после него',
                                title: 'AutoHotkey не стирает набранное сокращение перед вставкой'
                            },
                            {
                                kind: 'case',
                                key: 'C',
                                code: 'C',
                                label: 'Точный регистр',
                                hint: 'Сработает только если регистр совпадает с записью',
                                title: 'Сокращение должно точно совпадать с записью по регистру'
                            },
                            {
                                kind: 'flag',
                                key: 'O',
                                code: 'O',
                                label: 'Без символа после',
                                hint: 'Пробел или Enter запускает замену, но сам не попадает в текст',
                                title: 'Завершающий символ нужен для срабатывания, но не появится в документе'
                            }
                        ]
                    }
                ];
                var mediaStartButtons = Array.prototype.slice.call(document.querySelectorAll('.media-start-action'));
                var mediaActionTitle = document.getElementById('mediaActionTitle');
                var mediaActionOutput = document.getElementById('mediaActionOutput');
                var mediaActionProgressWrap = document.getElementById('mediaActionProgressWrap');
                var mediaActionProgressText = document.getElementById('mediaActionProgressText');
                var mediaActionProgress = document.getElementById('mediaActionProgress');
                var mediaActionProgressFill = document.getElementById('mediaActionProgressFill');
                var openMediaOutputButton = document.getElementById('openMediaOutputButton');
                var openMediaLogButton = document.getElementById('openMediaLogButton');
                var stopMediaActionButton = document.getElementById('stopMediaActionButton');
                var activeJobTitle = document.getElementById('activeJobTitle');
                var activeJobState = document.getElementById('activeJobState');
                var activeJobProgressWrap = document.getElementById('activeJobProgressWrap');
                var activeJobProgress = document.getElementById('activeJobProgress');
                var activeJobProgressFill = document.getElementById('activeJobProgressFill');
                var activeJobProgressText = document.getElementById('activeJobProgressText');
                var openActiveJobButton = document.getElementById('openActiveJobButton');
                var stopActiveJobButton = document.getElementById('stopActiveJobButton');
                var restartActiveJobButton = document.getElementById('restartActiveJobButton');
                var polishActiveJobButton = document.getElementById('polishActiveJobButton');
                var deleteActiveJobButton = document.getElementById('deleteActiveJobButton');
                var jobList = document.getElementById('jobList');
                var watchFolderValue = document.getElementById('watchFolderValue');
                var transcriptStyleValue = document.getElementById('transcriptStyleValue');
                var transcriptStyleGroup = document.getElementById('transcriptStyleGroup');
                var transcriptStyleForm = document.getElementById('transcriptStyleForm');
                var transcriptStyleVariant = document.getElementById('transcriptStyleVariant');
                var transcriptStyleCanonical = document.getElementById('transcriptStyleCanonical');
                var transcriptStyleAddButton = document.getElementById('transcriptStyleAddButton');
                var transcriptStyleList = document.getElementById('transcriptStyleList');
                var transcriptFillerValue = document.getElementById('transcriptFillerValue');
                var transcriptFillerForm = document.getElementById('transcriptFillerForm');
                var transcriptFillerPhrase = document.getElementById('transcriptFillerPhrase');
                var transcriptFillerAddButton = document.getElementById('transcriptFillerAddButton');
                var transcriptFillerList = document.getElementById('transcriptFillerList');
                var transcriptAutocorrectValue = document.getElementById('transcriptAutocorrectValue');
                var transcriptAutocorrectForm = document.getElementById('transcriptAutocorrectForm');
                var transcriptAutocorrectSource = document.getElementById('transcriptAutocorrectSource');
                var transcriptAutocorrectReplacement = document.getElementById('transcriptAutocorrectReplacement');
                var transcriptAutocorrectAddButton = document.getElementById('transcriptAutocorrectAddButton');
                var transcriptAutocorrectList = document.getElementById('transcriptAutocorrectList');
                var punctuationCommaValue = document.getElementById('punctuationCommaValue');
                var punctuationCommaList = document.getElementById('punctuationCommaList');
                var jobTranscriptRulesSection = document.getElementById('jobTranscriptRulesSection');
                var transcriptRulesSearch = document.getElementById('transcriptRulesSearch');
                var transcriptRulesSearchEmpty = document.getElementById('transcriptRulesSearchEmpty');
                var createCategoryButton = document.getElementById('createCategoryButton');
                var categoryModal = document.getElementById('categoryModal');
                var categoryModalClose = document.getElementById('categoryModalClose');
                var categoryForm = document.getElementById('categoryForm');
                var categoryName = document.getElementById('categoryName');
                var categoryDescription = document.getElementById('categoryDescription');
                var categoryModalMessage = document.getElementById('categoryModalMessage');
                var categorySaveButton = document.getElementById('categorySaveButton');
                var categoryCancelButton = document.getElementById('categoryCancelButton');
                var hotstringModal = document.getElementById('hotstringModal');
                var hotstringModalTitle = document.getElementById('hotstringModalTitle');
                var hotstringModalCount = document.getElementById('hotstringModalCount');
                var hotstringModalDescription = document.getElementById('hotstringModalDescription');
                var hotstringModalMessage = document.getElementById('hotstringModalMessage');
                var hotstringModalClose = document.getElementById('hotstringModalClose');
                var hotstringSearch = document.getElementById('hotstringSearch');
                var hotstringAddButton = document.getElementById('hotstringAddButton');
                var hotstringForm = document.getElementById('hotstringForm');
                var hotstringEntryId = document.getElementById('hotstringEntryId');
                var hotstringAbbr = document.getElementById('hotstringAbbr');
                var hotstringReplacement = document.getElementById('hotstringReplacement');
                var hotstringOptions = document.getElementById('hotstringOptions');
                var hotstringModeHelp = document.getElementById('hotstringModeHelp');
                var hotstringSaveButton = document.getElementById('hotstringSaveButton');
                var hotstringCancelButton = document.getElementById('hotstringCancelButton');
                var hotstringList = document.getElementById('hotstringList');
                var textFileModal = document.getElementById('textFileModal');
                var textFileModalPanel = textFileModal ? textFileModal.querySelector('.text-file-modal') : null;
                var textFileModalTitle = document.getElementById('textFileModalTitle');
                var textFileModalDescription = document.getElementById('textFileModalDescription');
                var textFileModalClose = document.getElementById('textFileModalClose');
                var textFilePath = document.getElementById('textFilePath');
                var textFileJobActions = document.getElementById('textFileJobActions');
                var textFileSearch = document.getElementById('textFileSearch');
                var textFileSearchCount = document.getElementById('textFileSearchCount');
                var textFileSearchPrev = document.getElementById('textFileSearchPrev');
                var textFileSearchNext = document.getElementById('textFileSearchNext');
                var textFileTableWrap = document.getElementById('textFileTableWrap');
                var textFileContent = document.getElementById('textFileContent');
                var currentTextFileJobId = '';
                var confirmModal = document.getElementById('confirmModal');
                var confirmModalTitle = document.getElementById('confirmModalTitle');
                var confirmModalSubtitle = document.getElementById('confirmModalSubtitle');
                var confirmModalMessage = document.getElementById('confirmModalMessage');
                var confirmModalClose = document.getElementById('confirmModalClose');
                var confirmModalAccept = document.getElementById('confirmModalAccept');
                var confirmModalCancel = document.getElementById('confirmModalCancel');
                var transcriptRegexHelpModal = document.getElementById('transcriptRegexHelpModal');
                var transcriptRegexHelpModalClose = document.getElementById('transcriptRegexHelpModalClose');
                var transcriptRegexHelpModalDone = document.getElementById('transcriptRegexHelpModalDone');
                var transcriptAutocorrectRegexHelp = document.getElementById('transcriptAutocorrectRegexHelp');
                var dashboardTooltip = document.getElementById('dashboardTooltip');
                var currentHotstringCategory = '';
                var currentHotstringCategoryName = '';
                var currentHotstringEntries = [];
                var currentHotstringEditable = false;
                var currentHotstringCategories = [];
                var currentHotstringTotalCount = 0;
                var currentHotstringConflictGroups = [];
                var currentHotstringSearchEntries = [];
                var currentHotstringSearchIndex = [];
                var hotstringCategoryCache = {};
                var hotstringBootstrapData = readHotstringBootstrapData();
                var hotstringsFeatureToggle = featureToggles.find(function (input) {
                    return input.dataset.feature === 'hotstrings';
                });
                var hotstringsFeatureEnabled = !hotstringsFeatureToggle || hotstringsFeatureToggle.checked;
                var namesPanel = document.getElementById('namesPanel');
                var namesFeatureToggle = featureToggles.find(function (input) {
                    return input.dataset.feature === 'names';
                });
                var namesFeatureEnabled = !namesFeatureToggle || namesFeatureToggle.checked;
                var hotstringDashboardSearchTimer = 0;
                var hotstringDuplicateWarningTimer = 0;
                var hotstringDuplicateWarningDelayMs = 500;
                var currentHotstringGlobalEditEntry = null;
                var currentHotstringEditGroup = null;
                var currentHotstringDisplayEntries = [];
                var pendingHotstringGlobalAction = null;
                var dashboardMessageTimers = new WeakMap();
                var dashboardMessageTimeoutMs = 3000;
                var vscodeTextSyncTimers = {};
                var dashboardTooltipTimer = 0;
                var dashboardTooltipHideTimer = 0;
                var dashboardTooltipTarget = null;
                var dashboardTooltipClientX = 0;
                var dashboardTooltipClientY = 0;
                var pendingHotstringAction = null;
                var pendingCategoryManagementAction = null;
                var pendingConfirmAction = null;
                var pendingConfirmCancel = null;
                var quickShortcutKeys = ['q', 'w', 'e', 'r', 't', 'y', 'a', 's', 'd', 'f', 'g', 'h', 'z', 'x', 'c', 'v', 'b', 'n'];
                var quickActionMap = {};
                var quickActionRefreshTimer = 0;
                var currentJobs = [];
                var pendingDeleteJobIds = {};
                var pendingDashboardDelete = false;
                var currentTextFileContent = '';
                var currentTextFileTable = null;
                var currentTextFileExpandedGroups = {};
                var currentTextFileSearchContent = '';
                var currentTextFileEmptyText = 'Файл пуст.';
                var currentTextFileIsSubtitle = false;
                var textFileMatches = [];
                var textFileActiveMatch = -1;
                var textFileLastSearchQuery = '';
                var textFileLastSearchMatches = [];
                var textFileSearchContextBefore = 480;
                var textFileSearchContextAfter = 7000;
                var textFileSeekTimer = 0;
                var textFileSeekBackSeconds = 0.5;
                var speakerPreviewStopAt = 0;
                var capturingRow = null;
                var captureStartedAt = 0;
                var dashboardSelectRefreshTimer = 0;
                var dashboardSelectState = {
                    layer: null,
                    openSelect: null,
                    activeOptionIndex: -1,
                    buttons: new WeakMap(),
                    rootObserver: null,
                    patched: false
                };

        )"
    }
}
