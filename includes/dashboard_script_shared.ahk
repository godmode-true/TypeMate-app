; Dashboard WebView script: shared panel helpers.
class DashboardScriptShared {
    static Part() {
        return "
        (
                function syncTopicRow(row, enabled) {
                    if (!row) {
                        return;
                    }

                    var isEnabled = enabled == null ? row.dataset.enabled === 'true' : !!enabled;
                    row.dataset.enabled = isEnabled ? 'true' : 'false';
                    delete row.dataset.tooltip;
                    row.classList.toggle('is-active', isEnabled);
                    row.querySelector('.topic-toggle').setAttribute('aria-pressed', row.dataset.enabled);
                }

                function syncSettingRow(checkbox) {
                    var row = checkbox ? checkbox.closest('.settings-row, .punctuation-comma-row') : null;
                    if (!row) {
                        return;
                    }

                    row.classList.toggle('is-active', checkbox.checked);
                    var state = row.querySelector('.setting-state');
                    if (state) {
                        state.textContent = checkbox.checked
                            ? (checkbox.dataset.onState || 'Включено')
                            : (checkbox.dataset.offState || 'Выключено');
                    }
                }

                function setVscodeMessage(text, isError) {
                    setDashboardMessage(vscodeMessage, text, isError);
                }

                function applyFactorySettingsState() {
                    var defaultSettings = {
                        workflowTipsEnabled: false,
                        autoStartWithWindows: true,
                        dashboardOpenOnActiveMonitor: false,
                        pipelineEnhanceAudio: false,
                        mediaWatcherEnabled: false,
                        vlcLayoutWithVscode: true,
                        vlcAutoSwitchEnhancedPlayback: true
                    };

                    settingCheckboxes.forEach(function (checkbox) {
                        if (!Object.prototype.hasOwnProperty.call(defaultSettings, checkbox.dataset.id)) {
                            return;
                        }
                        checkbox.checked = defaultSettings[checkbox.dataset.id];
                        syncSettingRow(checkbox);
                    });

                    settingNumberInputs.forEach(function (input) {
                        if (input.dataset.id === 'notificationDurationSeconds') {
                            input.value = '5';
                        }
                        if (input.dataset.id === 'vlcPauseBackstepSeconds') {
                            input.value = '0.75';
                        }
                        if (input.dataset.id === 'vlcLayoutTopOffset') {
                            input.value = '15';
                        }
                        if (input.dataset.id === 'vlcLayoutWidthPercent') {
                            input.value = '99.9';
                        }
                        if (input.dataset.id === 'vlcLayoutHeightPercent') {
                            input.value = '77.7';
                        }
                    });

                    settingSelects.forEach(function (select) {
                        if (select.dataset.id === 'notificationCorner') {
                            select.value = 'bottomRight';
                            syncDashboardSelect(select);
                        }
                    });

                    vscodeSettingCheckboxes.forEach(function (checkbox) {
                        checkbox.checked = checkbox.dataset.default === '1';
                        syncSettingRow(checkbox);
                    });

                    vscodeSettingNumberInputs.forEach(function (input) {
                        input.value = input.dataset.default || input.defaultValue || input.value;
                    });

                    vscodeSettingTextareas.forEach(function (textarea) {
                        textarea.value = textarea.dataset.default || '';
                    });

                    vscodeSettingColorInputs.forEach(function (input) {
                        if (!input.dataset.default) {
                            return;
                        }
                        input.value = input.dataset.default;
                        syncVSCodeColorInput(input);
                    });

                    requestHotstringDashboard();

                    topicRows.forEach(function (row) {
                        syncTopicRow(row, true);
                    });
                }

        )"
    }
}
