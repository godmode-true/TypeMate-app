; Dashboard WebView script: event bindings and WebView message bridge.
class DashboardScriptRuntime {
    static Part() {
        return "
        (
                var dashboardBootToken = new URLSearchParams(window.location.search).get('boot');
                var dashboardBootTimer = null;
                var transcriptRuleListsRequested = false;
                var transcriptAutocorrectListReady = false;
                var transcriptStyleListReady = false;

                function requestTranscriptRuleLists() {
                    if (transcriptRuleListsRequested) {
                        return;
                    }
                    transcriptRuleListsRequested = true;
                    chrome.webview.postMessage('transcriptAutocorrect|list');
                    chrome.webview.postMessage('transcriptStyle|list');
                }

                function finishDashboardBoot() {
                    if (!dashboardBootToken) {
                        return;
                    }
                    clearTimeout(dashboardBootTimer);
                    clearTimeout(quickActionRefreshTimer);
                    refreshQuickActions();
                    chrome.webview.postMessage('dashboard|ready|' + dashboardBootToken);
                    dashboardBootToken = null;
                }

                installUiDragScroll(document);
                installUiPaintToggle(document);
                installDashboardSelectValueSync();
                observeDashboardSelects();
                initDashboardSectionSearch();
                initDashboardSearchInputs();
                initDashboardInlineSuggestionInputs();
                installDashboardFieldCompletions();
                initDashboardClearInputs();

                tabs.forEach(function (tab) {
                    tab.addEventListener('click', function () {
                        showPanel(tab.dataset.panel, true);
                    });
                });

                document.querySelectorAll('#dashboardGuide, [data-close-guide]').forEach(function (button) {
                    button.addEventListener('click', toggleDashboardGuide);
                });

                if (globalProgress) {
                    globalProgress.addEventListener('click', function () {
                        showPanel(globalProgress.dataset.panelTarget || 'jobPanel', true);
                    });
                }

                bindTopicControls();
                bindDashboardTooltips();
                bindRespondentControls();
                bindSpellingRules();
                bindNameCollectionControls();
                initializeWhitespaceVisualizers(document);
                startWhitespaceVisualizerObserver();
                applyHotstringBootstrap();
                requestHotstringDashboard();

                initHotstringOptionsGroups();
                syncHotstringGlobalSelectWidths();
                refreshDashboardSelects();
                var userConfigButtons = Array.from(document.querySelectorAll('[data-user-config]'));
                var toolbarFeedback = document.getElementById('dashboardToolbarFeedback');
                var toolbarMessage = document.getElementById('dashboardToolbarMessage');
                var toolbarDismiss = document.getElementById('dashboardToolbarDismiss');
                var configActionButton = null;

                function setUserConfigBusy(busy) {
                    userConfigButtons.forEach(function (button) {
                        button.setAttribute('aria-disabled', String(busy));
                    });
                }

                function showToolbarFeedback(message, isError) {
                    toolbarFeedback.classList.toggle('has-message', !!message);
                    toolbarDismiss.hidden = !message;
                    setDashboardMessage(toolbarMessage, message, isError, { temporary: false });
                }

                userConfigButtons.forEach(function (button) {
                    button.addEventListener('click', function () {
                        if (button.getAttribute('aria-disabled') === 'true') {
                            return;
                        }
                        configActionButton = button;
                        setUserConfigBusy(true);
                        showToolbarFeedback('');
                        var query = hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : '';
                        chrome.webview.postMessage('userConfig|' + button.dataset.userConfig + '|' + encodeURIComponent(query));
                    });
                });
                toolbarDismiss.addEventListener('click', function () {
                    var focusTarget = configActionButton && visibleElement(configActionButton)
                        ? configActionButton
                        : dashboardSearchInput;
                    focusTarget.focus({ preventScroll: true });
                    showToolbarFeedback('');
                });
                if (hotstringGlobalSearch) {
                    hotstringGlobalSearch.addEventListener('input', function () {
                        updateHotstringSearchResults(true);
                    });
                }
                if (hotstringSort) {
                    hotstringSort.addEventListener('change', function () {
                        updateHotstringSearchResults(true);
                    });
                }
                if (hotstringGlobalAddToggle) {
                    hotstringGlobalAddToggle.addEventListener('click', function () {
                        clearHotstringGlobalForm();
                        toggleHotstringGlobalForm(true);
                    });
                }
                if (hotstringGlobalModalClose) {
                    hotstringGlobalModalClose.addEventListener('click', closeHotstringGlobalModal);
                }
                if (hotstringGlobalModal) {
                    hotstringGlobalModal.addEventListener('click', function (event) {
                        if (event.target === hotstringGlobalModal) {
                            closeHotstringGlobalModal();
                        }
                    });
                }
                if (hotstringGlobalCategory) {
                    hotstringGlobalCategory.addEventListener('change', function () {
                        syncHotstringGlobalCategoryMode();
                        cancelHotstringDuplicateWarningUpdate();
                        updateHotstringDuplicateWarning();
                    });
                }
                [hotstringGlobalAbbr, hotstringGlobalReplacement].forEach(function (input) {
                    if (input) {
                        input.addEventListener('input', function () {
                            lastHotstringDemoFocusKey = '';
                            scheduleHotstringDuplicateWarningUpdate();
                            updateHotstringModeHelp();
                            syncHotstringGlobalSaveState();
                        });
                    }
                });
                if (hotstringGlobalAbbr) {
                    hotstringGlobalAbbr.addEventListener('scroll', function () {
                        renderHotstringGlobalAbbrHint();
                    });
                }
                if (hotstringGlobalNewCategory) {
                    hotstringGlobalNewCategory.addEventListener('input', function () {
                        syncHotstringGlobalSaveState();
                    });
                }
                [hotstringAbbr, hotstringReplacement].forEach(function (input) {
                    if (input) {
                        input.addEventListener('input', function () {
                            lastHotstringDemoFocusKey = '';
                            updateHotstringModeHelp();
                        });
                    }
                });
                if (hotstringGlobalCancel) {
                    hotstringGlobalCancel.addEventListener('click', closeHotstringGlobalModal);
                }
                if (hotstringGlobalForm) {
                    hotstringGlobalForm.addEventListener('submit', submitHotstringGlobalForm);
                }
                if (hotstringDuplicateWarning) {
                    hotstringDuplicateWarning.addEventListener('click', onHotstringDashboardClick);
                }
                if (hotstringConflictPanel) {
                    hotstringConflictPanel.addEventListener('click', onHotstringDashboardClick);
                }
                if (hotstringGlobalResults) {
                    hotstringGlobalResults.addEventListener('click', onHotstringDashboardClick);
                }

                if (createCategoryButton) {
                    createCategoryButton.addEventListener('click', openCategoryModal);
                }
                if (categoryModalClose) {
                    categoryModalClose.addEventListener('click', closeCategoryModal);
                }
                if (categoryCancelButton) {
                    categoryCancelButton.addEventListener('click', closeCategoryModal);
                }
                if (categoryForm) {
                    categoryForm.addEventListener('submit', submitCategoryForm);
                }
                if (categoryModal) {
                    categoryModal.addEventListener('click', function (event) {
                        if (event.target === categoryModal) {
                            closeCategoryModal();
                        }
                    });
                }
                hotstringModalClose.addEventListener('click', closeHotstringModal);
                hotstringModal.addEventListener('click', function (event) {
                    if (event.target === hotstringModal) {
                        closeHotstringModal();
                    }
                });
                textFileModalClose.addEventListener('click', closeTextFileModal);
                textFileModal.addEventListener('click', function (event) {
                    if (event.target === textFileModal) {
                        closeTextFileModal();
                    }
                });
                if (textFileJobActions) {
                    textFileJobActions.addEventListener('click', function (event) {
                        var button = event.target.closest ? event.target.closest('.text-file-job-action') : null;
                        if (!button || button.disabled) {
                            return;
                        }
                        var action = button.dataset.action || '';
                        var jobId = button.dataset.jobId || currentTextFileJobId || '';
                        if (!action || !jobId) {
                            return;
                        }
                        if (action === 'polishJobSubtitle') {
                            closeTextFileModal();
                        }
                        postDashboardActionWithConfirmation(action, jobId);
                    });
                }
                if (textFileTableWrap) {
                    textFileTableWrap.addEventListener('click', function (event) {
                        var button = event.target.closest('.text-file-table-group');
                        if (!button) {
                            return;
                        }
                        toggleTextFileTableGroup(button.dataset.group);
                    });
                }
                if (textFileContent) {
                    textFileContent.addEventListener('click', onTextFileContentClick);
                }
                textFileSearch.addEventListener('input', function () {
                    textFileActiveMatch = -1;
                    updateTextFileSearch();
                });
                textFileSearch.addEventListener('keydown', function (event) {
                    if (event.key === 'Enter') {
                        event.preventDefault();
                        moveTextFileMatch(event.shiftKey ? -1 : 1);
                    }
                });
                textFileSearchPrev.addEventListener('click', function () {
                    moveTextFileMatch(-1);
                });
                textFileSearchNext.addEventListener('click', function () {
                    moveTextFileMatch(1);
                });
                confirmModalClose.addEventListener('click', closeConfirmModal);
                confirmModalCancel.addEventListener('click', closeConfirmModal);
                confirmModalAccept.addEventListener('click', acceptConfirmModal);
                confirmModal.addEventListener('click', function (event) {
                    if (event.target === confirmModal) {
                        closeConfirmModal();
                    }
                });
                if (transcriptAutocorrectRegexHelp) {
                    transcriptAutocorrectRegexHelp.addEventListener('click', function (event) {
                        event.preventDefault();
                        openTranscriptRegexHelpModal();
                    });
                }
                if (transcriptRegexHelpModalClose) {
                    transcriptRegexHelpModalClose.addEventListener('click', closeTranscriptRegexHelpModal);
                }
                if (transcriptRegexHelpModalDone) {
                    transcriptRegexHelpModalDone.addEventListener('click', closeTranscriptRegexHelpModal);
                }
                if (transcriptRegexHelpModal) {
                    transcriptRegexHelpModal.addEventListener('click', function (event) {
                        if (event.target === transcriptRegexHelpModal) {
                            closeTranscriptRegexHelpModal();
                        }
                    });
                }
                hotstringSearch.addEventListener('input', filterHotstrings);
                hotstringAddButton.addEventListener('click', function () {
                    showHotstringForm(null);
                });
                hotstringCancelButton.addEventListener('click', hideHotstringForm);
                hotstringForm.addEventListener('submit', submitHotstringForm);

                if (transcriptStyleForm) {
                    transcriptStyleForm.addEventListener('submit', submitTranscriptStyleForm);
                }
                if (transcriptStyleList) {
                    transcriptStyleList.addEventListener('click', onTranscriptStyleListClick);
                    transcriptStyleList.addEventListener('keydown', onTranscriptStyleListKeydown);
                    transcriptStyleList.addEventListener('input', function (event) {
                        var item = event.target && event.target.closest
                            ? event.target.closest('.transcript-style-manual-item')
                            : null;
                        if (item) {
                            syncTranscriptStyleManualItemDirty(item);
                        }
                        if (transcriptRulesSearch && String(transcriptRulesSearch.value || '').trim()) {
                            filterTranscriptRules();
                        }
                    });
                }
                if (transcriptFillerForm) {
                    transcriptFillerForm.addEventListener('submit', submitTranscriptFillerForm);
                    transcriptFillerForm.addEventListener('click', onTranscriptFillerOptionClick);
                }
                if (transcriptFillerList) {
                    transcriptFillerList.addEventListener('click', onTranscriptFillerListClick);
                    transcriptFillerList.addEventListener('click', onTranscriptFillerOptionClick);
                    transcriptFillerList.addEventListener('keydown', onTranscriptFillerListKeydown);
                    transcriptFillerList.addEventListener('input', function (event) {
                        var item = event.target && event.target.closest ? event.target.closest('.transcript-filler-item') : null;
                        if (item) {
                            syncTranscriptFillerItemDirty(item);
                            refreshTranscriptFillerItemSearchKey(item);
                        }
                        if (transcriptRulesSearch && String(transcriptRulesSearch.value || '').trim()) {
                            filterTranscriptRules();
                        }
                    });
                }
                if (transcriptAutocorrectForm) {
                    transcriptAutocorrectForm.addEventListener('submit', submitTranscriptAutocorrectForm);
                    transcriptAutocorrectForm.addEventListener('click', onTranscriptAutocorrectOptionClick);
                    transcriptAutocorrectForm.addEventListener('click', onTranscriptAutocorrectListClick);
                    transcriptAutocorrectForm.addEventListener('change', onTranscriptAutocorrectTopicsChange);
                    transcriptAutocorrectForm.addEventListener('ui-paint-toggle-end', onTranscriptAutocorrectTopicsPaintEnd);
                    transcriptAutocorrectForm.addEventListener('toggle', onTranscriptAutocorrectTopicsToggle, true);
                    transcriptAutocorrectForm.addEventListener('keydown', onTranscriptTopicsKeydown, true);
                }
                if (transcriptAutocorrectList) {
                    var autocorrectSection = transcriptAutocorrectList.closest('details');
                    if (autocorrectSection) {
                        autocorrectSection.addEventListener('toggle', function () {
                            if (autocorrectSection.open) {
                                requestTranscriptRuleLists();
                            }
                        });
                    }
                    transcriptAutocorrectList.addEventListener('click', onTranscriptAutocorrectListClick);
                    transcriptAutocorrectList.addEventListener('click', onTranscriptAutocorrectOptionClick);
                    transcriptAutocorrectList.addEventListener('keydown', onTranscriptAutocorrectListKeydown);
                    transcriptAutocorrectList.addEventListener('change', onTranscriptAutocorrectTopicsChange);
                    transcriptAutocorrectList.addEventListener('ui-paint-toggle-end', onTranscriptAutocorrectTopicsPaintEnd);
                    transcriptAutocorrectList.addEventListener('toggle', onTranscriptAutocorrectTopicsToggle, true);
                    transcriptAutocorrectList.addEventListener('keydown', onTranscriptTopicsKeydown, true);
                    Array.prototype.slice.call(transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-matrix')).forEach(syncTranscriptAutocorrectMatrixColumnWidths);
                    transcriptAutocorrectList.addEventListener('input', function (event) {
                        var matrixReplacement = event.target && event.target.closest
                            ? event.target.closest('.transcript-autocorrect-matrix-replacement-input')
                            : null;
                        if (matrixReplacement) {
                            syncTranscriptAutocorrectMatrixReplacement(matrixReplacement);
                            syncTranscriptAutocorrectMatrixColumnWidths(matrixReplacement.closest('.transcript-autocorrect-matrix'));
                        }
                        var item = event.target && event.target.closest ? event.target.closest('.transcript-autocorrect-item') : null;
                        if (item) {
                            syncTranscriptAutocorrectItemDirty(item);
                            refreshTranscriptAutocorrectItemSearchKey(item);
                            if (event.target && event.target.matches && event.target.matches('.transcript-autocorrect-matrix-item .transcript-autocorrect-source-input')) {
                                syncTranscriptAutocorrectMatrixColumnWidths(item.closest('.transcript-autocorrect-matrix'));
                            }
                        }
                        if (transcriptRulesSearch && String(transcriptRulesSearch.value || '').trim()) {
                            filterTranscriptRules();
                        }
                    });
                }
                if (transcriptRulesSearch) {
                    transcriptRulesSearch.addEventListener('input', filterTranscriptRules);
                }

                settingCheckboxes.forEach(function (checkbox) {
                    syncSettingRow(checkbox);
                    checkbox.addEventListener('change', onSettingCheckboxChange);
                });

                settingNumberInputs.forEach(function (input) {
                    input.addEventListener('change', onSettingNumberChange);
                });

                settingSelects.forEach(function (select) {
                    select.addEventListener('change', onSettingSelectChange);
                });

                vscodeSettingCheckboxes.forEach(function (checkbox) {
                    syncSettingRow(checkbox);
                    checkbox.addEventListener('change', onVSCodeSettingCheckboxChange);
                });

                vscodeSettingNumberInputs.forEach(function (input) {
                    input.addEventListener('change', onVSCodeSettingNumberChange);
                });

                vscodeSettingTextareas.forEach(function (textarea) {
                    textarea.addEventListener('input', function () {
                        scheduleVSCodeTextareaSync(textarea);
                    });
                    textarea.addEventListener('blur', function () {
                        scheduleVSCodeTextareaSync(textarea);
                    });
                });

                vscodeSettingColorInputs.forEach(function (input) {
                    syncVSCodeColorInput(input);
                    input.addEventListener('input', onVSCodeSettingColorChange);
                    input.addEventListener('change', onVSCodeSettingColorChange);
                });

                vscodeActionButtons.forEach(function (button) {
                    button.addEventListener('click', onVSCodeActionClick);
                });

                settingActionButtons.forEach(function (button) {
                    button.addEventListener('click', onSettingActionClick);
                });

                if (jobList) {
                    jobList.addEventListener('click', onJobActionClick);
                    jobList.addEventListener('toggle', onJobMenuToggle, true);
                    jobList.addEventListener('keydown', onJobMenuKeydown);
                    jobList.addEventListener('focusout', function (event) {
                        var details = event.target.closest('.job-card-more[open]');
                        if (details && event.relatedTarget && !details.contains(event.relatedTarget)) details.open = false;
                    });
                    jobList.addEventListener('dragstart', onJobQueueDragStart);
                    jobList.addEventListener('dragover', onJobQueueDragOver);
                    jobList.addEventListener('drop', onJobQueueDrop);
                    jobList.addEventListener('dragend', onJobQueueDragEnd);
                }

                document.addEventListener('click', function (event) {
                    closeJobMenus(event.target.closest('.job-card-more'));
                });
                document.addEventListener('focusin', dismissTranscriptTopicsOutside);
                document.addEventListener('click', dismissTranscriptTopicsOutside);
                window.addEventListener('resize', positionTranscriptTopicsMenu);
                dashboardContent.addEventListener('scroll', positionTranscriptTopicsMenu);
                window.addEventListener('resize', refreshOpenJobMenu);
                dashboardContent.addEventListener('scroll', refreshOpenJobMenu);

                document.querySelectorAll('[data-client-action="openSettingsSection"]').forEach(function (button) {
                    button.addEventListener('click', function (event) {
                        event.preventDefault();
                        openSettingsSection(button.getAttribute('data-settings-section') || 'settingsMediaSection');
                    });
                });

                bindHotkeyRows();

                hotkeySearch.addEventListener('input', filterHotkeys);
                if (vscodeSettingsSearch) {
                    vscodeSettingsSearch.addEventListener('input', filterVSCodeSettings);
                }

                resetAllHotkeys.addEventListener('click', function () {
                    openConfirmModal({
                        title: 'Сброс горячих клавиш',
                        subtitle: 'Возврат всех команд к стандартным сочетаниям клавиш.',
                        message: 'Все горячие клавиши будут сброшены к значениям по умолчанию.',
                        acceptText: 'Сбросить',
                        danger: true
                    }, function () {
                        chrome.webview.postMessage('hotkey|resetAll');
                    });
                });

                var typeMateUpdateButton = document.getElementById('typeMateUpdateButton');
                var typeMateUpdateLabel = document.getElementById('typeMateUpdateLabel');
                var updateProgressLabels = {
                    Check: 'Проверяем…',
                    Prepare: 'Скачиваем…',
                    Wait: 'Обновление в очереди',
                    Apply: 'Устанавливаем…'
                };
                typeMateUpdateButton.addEventListener('click', function () {
                    if (typeMateUpdateButton.getAttribute('aria-disabled') !== 'true') {
                        chrome.webview.postMessage('dashboard|typeMateUpdate');
                    }
                });

                window.chrome.webview.addEventListener('message', function (event) {
                    var data = event.data;
                    if (!data || !data.type) {
                        return;
                    }

                    if (data.type === 'typeMateUpdate') {
                        var canUpdate = !!(data.managed && data.version && !data.busy);
                        var updateLabel = 'Выпуски TypeMate';
                        if (data.managed) {
                            if (data.busy) {
                                updateLabel = updateProgressLabels[data.operation] || updateProgressLabels.Check;
                            } else {
                                updateLabel = canUpdate ? 'Обновить до ' + data.version : 'Проверить обновления';
                            }
                        }
                        if (typeMateUpdateLabel.textContent !== updateLabel) {
                            typeMateUpdateLabel.textContent = updateLabel;
                        }
                        typeMateUpdateButton.setAttribute('aria-disabled', String(!!data.busy));
                        typeMateUpdateButton.classList.toggle('primary-button', canUpdate);
                        typeMateUpdateButton.classList.toggle('secondary-button', !canUpdate);
                        typeMateUpdateButton.title = data.installedVersion ? 'Текущая версия ' + data.installedVersion : updateLabel;
                        return;
                    }

                    if (data.type === 'userConfigState') {
                        setUserConfigBusy(!!data.busy);
                        if (!data.busy) {
                            showToolbarFeedback(data.message, !data.ok);
                        }
                        return;
                    }

                    if (data.type === 'workflowPanel') {
                        var section = dashboardSearchSections.find(function (item) { return item.id === data.panel; });
                        if (!section) {
                            return;
                        }
                        var target = String(data.target || '');
                        if (section.id === 'namesPanel' && (target === 'nameCollectionOpenButton' || target === 'nameCollectionModalAddButton')) {
                            showPanel(section.id, false, false, function () {
                                nameCollectionOpenButton.focus({ preventScroll: true });
                                openNameCollectionModal();
                                if (activeModalBackdrop() !== nameCollectionModal) {
                                    return;
                                }
                                if (target === 'nameCollectionModalAddButton') {
                                    nameCollectionModalAddButton.focus({ preventScroll: true });
                                    openNameCollectionAddModal();
                                } else if (data.query) {
                                    nameCollectionModalSearch.value = data.query;
                                    nameCollectionModalSearch.dispatchEvent(new Event('input', { bubbles: true }));
                                }
                            });
                        } else if (section.id === 'namesPanel' && target.indexOf('participant:') === 0) {
                            showPanel(section.id, false, false, function () {
                                var index = target.slice('participant:'.length);
                                var input = respondentInputs.find(function (item) { return item.dataset.index === index; });
                                if (!input || !visibleElement(input) || respondentResolvedName(input) !== data.query) {
                                    focusPanel(section.id);
                                    return;
                                }
                                input.focus();
                                input.scrollIntoView({ block: 'center' });
                            });
                        } else if (section.id === 'hotstringsPanel' && target.indexOf('category:') === 0) {
                            showPanel(section.id, false, false, function () {
                                var id = target.slice('category:'.length);
                                var button = topicManageButtons.find(function (item) { return item.dataset.id === id; });
                                if (!button) {
                                    focusPanel(section.id);
                                    return;
                                }
                                button.focus({ preventScroll: true });
                                openHotstringModal(id, button.dataset.name, data.query || '', button.dataset.entryCount);
                            });
                        } else {
                            var element = document.getElementById(target);
                            if (element && !document.getElementById(section.id).contains(element)) {
                                element = null;
                            }
                            openDashboardSearchResult(section, element, data.query || undefined);
                        }
                        return;
                    }

                    if (data.type === 'subtitleCorrectionSuggestions') {
                        renderSubtitleCorrections(data);
                        return;
                    }

                    if (data.type === 'hotstringCategory') {
                        handleHotstringCategory(data);
                        return;
                    }

                    if (data.type === 'hotstringCategoryCreated') {
                        handleHotstringCategoryCreated(data);
                        return;
                    }

                    if (data.type === 'hotstringDashboard') {
                        handleHotstringDashboard(data);
                        return;
                    }

                    if (data.type === 'namesConfirmResult') {
                        handleNamesConfirmResult();
                        return;
                    }

                    if (data.type === 'settingChanged') {
                        var checkbox = settingCheckboxes.find(function (item) {
                            return item.dataset.id === data.id;
                        });
                        if (checkbox) {
                            checkbox.checked = data.value === '1';
                            syncSettingRow(checkbox);
                        }
                        var input = settingNumberInputs.find(function (item) {
                            return item.dataset.id === data.id;
                        });
                        if (input) {
                            input.value = data.value;
                        }
                        var select = settingSelects.find(function (item) {
                            return item.dataset.id === data.id;
                        });
                        if (select) {
                            select.value = data.value;
                            syncDashboardSelect(select);
                        }
                        return;
                    }

                    if (data.type === 'vscodeSettingsResult') {
                        if (data.id && typeof data.value === 'string') {
                            var vscodeCheckbox = vscodeSettingCheckboxes.find(function (item) {
                                return item.dataset.id === data.id;
                            });
                            var vscodeNumber = vscodeSettingNumberInputs.find(function (item) {
                                return item.dataset.id === data.id;
                            });
                            var vscodeTextarea = vscodeSettingTextareas.find(function (item) {
                                return item.dataset.id === data.id;
                            });
                            var vscodeColor = vscodeSettingColorInputs.find(function (item) {
                                return item.dataset.id === data.id;
                            });

                            if (vscodeCheckbox) {
                                vscodeCheckbox.checked = data.value === '1' || data.value === 'true';
                                syncSettingRow(vscodeCheckbox);
                            }
                            if (vscodeNumber) {
                                if (document.activeElement !== vscodeNumber) {
                                    vscodeNumber.value = data.value;
                                }
                                vscodeNumber.defaultValue = data.value;
                                vscodeNumber.setAttribute('value', data.value);
                            }
                            if (vscodeTextarea && document.activeElement !== vscodeTextarea) {
                                vscodeTextarea.value = data.value;
                            }
                            if (vscodeColor && document.activeElement !== vscodeColor) {
                                vscodeColor.value = data.value;
                                syncVSCodeColorInput(vscodeColor);
                            }
                        }
                        setVscodeMessage(data.message || '', !data.ok);
                        return;
                    }

                    if (data.type === 'spellingReplacements') {
                        renderSpellingRules(data);
                        return;
                    }

                    if (data.type === 'settingsActionResult') {
                        if (data.settingsReset) {
                            applyFactorySettingsState();
                        }
                        if (watchFolderValue && typeof data.watchFolder === 'string') {
                            watchFolderValue.textContent = data.watchFolder;
                        }
                        if (Array.isArray(data.transcriptStyleEntries)) {
                            transcriptStyleListReady = true;
                            renderTranscriptStyleList(data.transcriptStyleEntries);
                            filterTranscriptRules();
                        }
                        if (typeof data.transcriptStyleCount === 'number') {
                            if (transcriptStyleValue) {
                                var styleCount = data.transcriptStyleCount;
                                transcriptStyleValue.textContent = styleCount < 0
                                    ? '…'
                                    : (styleCount === 0
                                        ? 'Список пуст.'
                                        : (styleCount + ' ' + russianCountWord(styleCount, 'название', 'названия', 'названий')));
                            }
                            if (transcriptStyleAddButton) {
                                transcriptStyleAddButton.disabled = false;
                            }
                            if (transcriptStyleList) {
                                Array.prototype.slice.call(transcriptStyleList.querySelectorAll(
                                    '.transcript-style-manual-save, .transcript-style-manual-delete, .transcript-style-automatic-toggle')).forEach(function (button) {
                                    var manualItem = button.closest('.transcript-style-manual-item');
                                    if (manualItem && manualItem.dataset.pendingSave === '1') {
                                        delete manualItem.dataset.pendingSave;
                                    }
                                    if (button.classList.contains('transcript-style-automatic-toggle')
                                        || !button.classList.contains('transcript-style-manual-save')
                                        || (manualItem && manualItem.classList.contains('is-dirty'))) {
                                        button.disabled = false;
                                    }
                                });
                                Array.prototype.slice.call(transcriptStyleList.querySelectorAll(
                                    '.transcript-style-rule-delete-all[aria-disabled="true"]')).forEach(function (button) {
                                    button.removeAttribute('aria-disabled');
                                });
                            }
                            if (data.transcriptStyleClearForm && transcriptStyleVariant && transcriptStyleCanonical) {
                                transcriptStyleVariant.value = '';
                                transcriptStyleCanonical.value = '';
                            }
                        }
                        if (typeof data.transcriptFillerCount === 'number') {
                            if (Array.isArray(data.transcriptFillerEntries)) {
                                renderTranscriptFillerList(data.transcriptFillerEntries, data.transcriptFillerPreview || '');
                            } else if (transcriptFillerSkipNextFullRender && data.ok) {
                                transcriptFillerSkipNextFullRender = false;
                                if (transcriptFillerValue) {
                                    transcriptFillerValue.textContent = data.transcriptFillerPreview || 'Список пуст.';
                                }
                            } else if (!data.ok) {
                                transcriptFillerSkipNextFullRender = false;
                                chrome.webview.postMessage('transcriptFiller|list');
                            } else if (transcriptFillerValue) {
                                transcriptFillerValue.textContent = data.transcriptFillerPreview || 'Список пуст.';
                            }
                            if (transcriptFillerAddButton) {
                                transcriptFillerAddButton.disabled = false;
                            }
                            if (data.transcriptFillerClearForm && transcriptFillerPhrase) {
                                transcriptFillerPhrase.value = '';
                                setTranscriptFillerOptions(transcriptFillerForm, transcriptFillerDefaultOptions);
                            }
                        }
                        if (typeof data.transcriptAutocorrectCount === 'number') {
                            if (Array.isArray(data.transcriptAutocorrectEntries)) {
                                transcriptAutocorrectListReady = true;
                                renderTranscriptAutocorrectList(data.transcriptAutocorrectEntries, data.transcriptAutocorrectPreview || '');
                                filterTranscriptRules();
                            } else if (transcriptAutocorrectSkipNextFullRender && data.ok) {
                                transcriptAutocorrectSkipNextFullRender = false;
                                if (transcriptAutocorrectValue) {
                                    transcriptAutocorrectValue.textContent = data.transcriptAutocorrectPreview || 'Список пуст.';
                                }
                            } else if (!data.ok) {
                                transcriptAutocorrectSkipNextFullRender = false;
                                chrome.webview.postMessage('transcriptAutocorrect|list');
                            } else if (transcriptAutocorrectValue) {
                                transcriptAutocorrectValue.textContent = data.transcriptAutocorrectPreview || 'Список пуст.';
                            }
                            if (transcriptAutocorrectAddButton) {
                                transcriptAutocorrectAddButton.disabled = false;
                            }
                            if (data.transcriptAutocorrectClearForm && transcriptAutocorrectSource && transcriptAutocorrectReplacement) {
                                transcriptAutocorrectSource.value = '';
                                transcriptAutocorrectReplacement.value = '';
                                setTranscriptAutocorrectOptions(transcriptAutocorrectForm, transcriptAutocorrectDefaultOptions);
                                var formTopics = document.getElementById('transcriptAutocorrectFormTopics');
                                if (formTopics) {
                                    Array.prototype.slice.call(formTopics.querySelectorAll('input[type=\"checkbox\"]')).forEach(function (box) {
                                        box.checked = false;
                                    });
                                    syncTranscriptAutocorrectTopicsSummary(formTopics);
                                }
                                refreshWhitespaceVisualizers(transcriptAutocorrectForm);
                            }
                        }
                        if (Array.isArray(data.transcriptTopicCategories)) {
                            setTranscriptTopicCategories(data.transcriptTopicCategories);
                        }
                        if (typeof data.punctuationCommaEnabledCount === 'number' || Array.isArray(data.punctuationCommaEntries)) {
                            applyPunctuationCommaEntries(data.punctuationCommaEntries, data.punctuationCommaPreview || '');
                        }
                        if (data.textView) {
                            openTextFileModal(data.textView);
                        }
                        if (data.dependencies) {
                            updateDependencies(data.dependencies);
                        }
                        if (data.mediaAction) {
                            updateMediaAction(data.mediaAction);
                        }
                        if (Array.isArray(data.jobs)) {
                            pendingDeleteJobIds = {};
                            pendingDashboardDelete = false;
                            renderJobList(data.jobs);
                        } else if (pendingDashboardDelete && data.ok === false) {
                            pendingDeleteJobIds = {};
                            pendingDashboardDelete = false;
                            chrome.webview.postMessage('action|refreshJobs');
                        }
                        setSettingsMessage(data.message || '', !data.ok);
                        return;
                    }

                    if (data.type === 'mediaActionSummary') {
                        updateMediaAction(data.mediaAction);
                        return;
                    }

                    if (data.type === 'dependenciesSummary') {
                        updateDependencies(data.dependencies);
                        return;
                    }

                    if (data.type === 'namesResult') {
                        applyNamesResult(data);
                        if (data.textView) {
                            openTextFileModal(data.textView);
                        }
                        return;
                    }

                    if (data.type === 'jobSummary') {
                        updateJobSummary(data);
                        finishDashboardBoot();
                        return;
                    }

                    if (data.type === 'hotkeyChanged') {
                        if (!renderHotkeys(data.records || null)) {
                            var row = hotkeyRows.find(function (item) {
                                return item.dataset.id === data.id;
                            });
                            if (row) {
                                updateHotkeyRow(row, data.binding, data.isCustom);
                            }
                            filterHotkeys();
                            scheduleSearchInputSuggestionsRefresh();
                        }
                        hotkeyStatus.textContent = data.status || hotkeyStatus.textContent;
                        setHotkeyMessage(data.message || '', !data.ok);
                        return;
                    }

                    if (data.type === 'hotkeysSnapshot') {
                        if (!renderHotkeys(data.records || null)) {
                            Object.keys(data.bindings || {}).forEach(function (id) {
                                var row = hotkeyRows.find(function (item) {
                                    return item.dataset.id === id;
                                });
                                var item = data.bindings[id];
                                if (row && item) {
                                    updateHotkeyRow(row, item.binding, item.isCustom);
                                }
                            });
                            filterHotkeys();
                            scheduleSearchInputSuggestionsRefresh();
                        }
                        hotkeyStatus.textContent = data.status || hotkeyStatus.textContent;
                        setHotkeyMessage(data.message || '', false);
                    }
                });

                chrome.webview.postMessage('hotkey|snapshot');

                document.addEventListener('keyup', function (event) {
                    if (capturingRow || !isHotkeysPanelActive()) {
                        return;
                    }
                    if (!event.ctrlKey && !event.altKey && !event.shiftKey && !event.metaKey) {
                        clearHotkeyPreviewMatches();
                    } else if (!(event.target && (event.target.closest('input, textarea, select, [contenteditable="true"]')))) {
                        updateHotkeyPreviewFromEvent(event);
                    }
                }, true);

                document.addEventListener('mousedown', function (event) {
                    if (!capturingRow || Date.now() - captureStartedAt < 180) {
                        return;
                    }
                    event.preventDefault();
                    event.stopPropagation();
                    submitCapturedBinding(bindingFromMouseButton(event));
                }, true);

                document.addEventListener('wheel', function (event) {
                    if (!capturingRow) {
                        return;
                    }
                    event.preventDefault();
                    event.stopPropagation();
                    submitCapturedBinding(bindingFromWheelEvent(event));
                }, { capture: true, passive: false });

                document.addEventListener('keydown', function (event) {
                    if (capturingRow) {
                        event.preventDefault();
                        event.stopPropagation();
                        var binding = bindingFromKeyboardEvent(event);
                        if (binding === 'cancel') {
                            stopCapture(true);
                            setHotkeyMessage('Изменение отменено.', false);
                            return;
                        }
                        if (binding) {
                            submitCapturedBinding(binding);
                        }
                        return;
                    }

                    if (event.key === 'F1' && !event.ctrlKey && !event.altKey && !event.metaKey && !event.shiftKey
                        && !event.isComposing && !isDashboardModalOpen() && !dashboardSelectState.openSelect) {
                        event.preventDefault();
                        toggleDashboardGuide();
                        return;
                    }

                    if (event.ctrlKey && !event.altKey && !event.shiftKey && !event.metaKey && event.code === 'KeyK'
                        && !event.isComposing && !isDashboardModalOpen() && !dashboardSelectState.openSelect) {
                        event.preventDefault();
                        closeJobMenus();
                        dashboardSearchInput.focus();
                        dashboardSearchInput.select();
                        return;
                    }

                    if (isHotkeysPanelActive()
                        && !(event.target && (event.target.closest('input, textarea, select, [contenteditable="true"]')))) {
                        updateHotkeyPreviewFromEvent(event);
                    }

                    if (dashboardSelectState.openSelect && event.key === 'Tab') {
                        event.preventDefault();
                        event.stopPropagation();
                        moveDashboardSelectActive(event.shiftKey ? -1 : 1, true);
                        return;
                    }

                    if (dashboardSelectState.openSelect && event.key === 'Escape') {
                        event.preventDefault();
                        closeDashboardSelect();
                        return;
                    }

                    if (event.key === 'Tab') {
                        keepDashboardModalTabInside(event);
                        return;
                    }

                    if (event.key === 'Escape' && closeActiveDashboardModal()) {
                        event.preventDefault();
                        return;
                    }

                    if (event.key === 'Escape' && guideReturn && !event.defaultPrevented && !event.isComposing
                        && !(event.target.type === 'search' && event.target.value)) {
                        event.preventDefault();
                        toggleDashboardGuide();
                        return;
                    }

                    if (event.key === 'Escape' && typeof cancelActiveNameResultRowEdit === 'function' && cancelActiveNameResultRowEdit()) {
                        event.preventDefault();
                        return;
                    }

                    if (isTextEntryTarget(event.target)) {
                        return;
                    }

                    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) {
                        return;
                    }
                    if (!isDashboardModalOpen() && /^[0-9]$/.test(event.key) && activateShortcut(event.key)) {
                        event.preventDefault();
                        return;
                    }
                    var quickKey = physicalQuickKey(event);
                    if (quickKey && triggerQuickAction(quickKey)) {
                        event.preventDefault();
                    }
                });
                updateHotkeyStatus();
                clearTimeout(quickActionRefreshTimer);
                refreshQuickActions();
                if (dashboardBootToken) {
                    dashboardBootTimer = setTimeout(finishDashboardBoot, 1200);
                    chrome.webview.postMessage('dashboard|initialJobs|' + dashboardBootToken);
                }
        )"
    }
}
