; Dashboard WebView script: settings panel and dependency summaries.
class DashboardScriptSettings {
    static Part() {
        return "
        (
                var spellingRulesSection = document.getElementById('settingsSpellingReplacements');
                var spellingRulesList = document.getElementById('spellingRuleList');
                var spellingRulesAdd = document.getElementById('spellingRuleAdd');
                var pendingSpellingRuleForm = null;

                function refreshSpellingRules() {
                    if (spellingRulesSection && spellingRulesSection.open && visibleElement(spellingRulesSection)) {
                        chrome.webview.postMessage('spellingReplacement|list');
                    }
                }

                function submitSpellingRule(form, action) {
                    if (pendingSpellingRuleForm) return;
                    var original = form.dataset.original || form.elements.original.value.trim();
                    var replacement = action === 'delete' ? '' : form.elements.replacement.value.trim();
                    pendingSpellingRuleForm = form;
                    form.querySelectorAll('button').forEach(function (button) { button.disabled = true; });
                    chrome.webview.postMessage(['spellingReplacement', action, encodeURIComponent(original),
                        encodeURIComponent(replacement), encodeURIComponent(form.dataset.replacement || '')].join('|'));
                }

                function bindSpellingRules() {
                    if (!spellingRulesSection) return;
                    spellingRulesSection.addEventListener('toggle', refreshSpellingRules);
                    window.addEventListener('focus', refreshSpellingRules);
                    spellingRulesSection.addEventListener('submit', function (event) {
                        if (!event.target.matches('.spelling-rule-form')) return;
                        event.preventDefault();
                        submitSpellingRule(event.target, 'save');
                    });
                    spellingRulesList.addEventListener('click', function (event) {
                        var button = event.target.closest('[data-delete-spelling-rule]');
                        if (!button) return;
                        var form = button.closest('form');
                        openConfirmModal({ title: 'Удалить автозамену?', subtitle: 'Личные автозамены',
                            message: form.dataset.original + ' → ' + form.dataset.replacement,
                            acceptText: 'Удалить', danger: true }, function () { submitSpellingRule(form, 'delete'); });
                    });
                }

                function renderSpellingRules(data) {
                    if (!spellingRulesList || !Array.isArray(data.rules)) return;
                    if (data.message && pendingSpellingRuleForm) {
                        pendingSpellingRuleForm.querySelectorAll('button').forEach(function (button) { button.disabled = false; });
                        if (data.ok && pendingSpellingRuleForm === spellingRulesAdd) spellingRulesAdd.reset();
                        pendingSpellingRuleForm = null;
                        var status = document.getElementById('spellingRuleStatus');
                        status.hidden = false;
                        setDashboardMessage(status, data.message, !data.ok);
                    }
                    if (pendingSpellingRuleForm) return;
                    var drafts = new Map(Array.from(spellingRulesList.querySelectorAll('form'), function (form) {
                        return [form.dataset.original, { current: form.dataset.replacement, value: form.elements.replacement.value }];
                    }));
                    var focused = document.activeElement && document.activeElement.closest('form[data-original]');
                    var focusedKey = focused && focused.dataset.original;
                    spellingRulesList.replaceChildren();
                    if (!data.rules.length) {
                        var empty = document.createElement('p');
                        empty.className = 'setting-folder-value';
                        empty.textContent = 'Сохранённых автозамен пока нет.';
                        spellingRulesList.append(empty);
                    }
                    data.rules.sort(function (left, right) { return left.original.localeCompare(right.original, 'ru'); });
                    data.rules.forEach(function (rule) {
                        var form = document.createElement('form');
                        form.className = 'spelling-rule-form';
                        form.dataset.original = rule.original;
                        form.dataset.replacement = rule.replacement;
                        form.innerHTML = '<span class="setting-title"></span>'
                            + '<input class="vscode-setting-textarea" name="replacement" autocomplete="off" required maxlength="32">'
                            + '<button class="secondary-button" type="submit">Сохранить</button>'
                            + '<button class="secondary-button danger-button" type="button" data-delete-spelling-rule>Удалить</button>';
                        form.firstElementChild.textContent = rule.original;
                        var field = form.elements.replacement;
                        var draft = drafts.get(rule.original);
                        field.value = draft && draft.current === rule.replacement ? draft.value : rule.replacement;
                        field.setAttribute('aria-label', 'Замена для «' + rule.original + '»');
                        form.querySelector('[data-delete-spelling-rule]').setAttribute('aria-label', 'Удалить автозамену «' + rule.original + '»');
                        spellingRulesList.append(form);
                        if (focusedKey === rule.original) field.focus({ preventScroll: true });
                    });
                }

                function topicRowName(row) {
                    var title = row && row.querySelector ? row.querySelector('.topic-title') : null;
                    var text = title ? title.textContent.trim() : '';
                    return text || (row && row.dataset ? row.dataset.id : 'категория');
                }

                function toggleTopicRow(row) {
                    if (!row || !row.dataset.id) {
                        return;
                    }
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }

                    var enabled = row.dataset.enabled !== 'true';
                    syncTopicRow(row, enabled);
                    setHotstringWindowMessage('Категория «' + topicRowName(row) + '» ' + (enabled ? 'включена.' : 'отключена.'), false, false);
                    chrome.webview.postMessage('set|' + row.dataset.id + '|' + (enabled ? '1' : '0'));
                    requestHotstringDashboard(true);
                }

                function onSettingCheckboxChange(event) {
                    var checkbox = event.currentTarget;
                    syncSettingRow(checkbox);
                    chrome.webview.postMessage('setting|' + checkbox.dataset.id + '|' + (checkbox.checked ? '1' : '0'));
                    if (String(checkbox.dataset.id || '').indexOf('punctuationComma__') === 0) {
                        updatePunctuationCommaBadge();
                    }
                }

                function updatePunctuationCommaBadge(preview) {
                    if (!punctuationCommaValue) {
                        return;
                    }
                    if (typeof preview === 'string' && preview) {
                        punctuationCommaValue.textContent = preview;
                        return;
                    }
                    var boxes = Array.prototype.slice.call(document.querySelectorAll('.punctuation-comma-row .setting-checkbox'));
                    if (!boxes.length) {
                        return;
                    }
                    var enabled = boxes.filter(function (box) { return box.checked; }).length;
                    punctuationCommaValue.textContent = enabled === boxes.length
                        ? (enabled + ' ' + russianCountWord(enabled, 'правило', 'правила', 'правил'))
                        : (enabled + ' из ' + boxes.length + ' включено');
                }

                function applyPunctuationCommaEntries(entries, preview) {
                    if (Array.isArray(entries)) {
                        var byId = {};
                        entries.forEach(function (entry) {
                            if (entry && entry.settingId) {
                                byId[String(entry.settingId)] = !!entry.enabled;
                            }
                        });
                        Array.prototype.slice.call(document.querySelectorAll('.punctuation-comma-row .setting-checkbox')).forEach(function (checkbox) {
                            var id = String(checkbox.dataset.id || '');
                            if (!Object.prototype.hasOwnProperty.call(byId, id)) {
                                return;
                            }
                            checkbox.checked = byId[id];
                            syncSettingRow(checkbox);
                        });
                    }
                    updatePunctuationCommaBadge(preview);
                    filterPunctuationCommaList();
                }

                function setSettingsMessage(text, isError) {
                    var targets = [settingsMessage, jobMessage, mediaMessage, dependenciesMessage];
                    var active = targets.filter(function (message) {
                        var panel = message && message.closest ? message.closest('.panel') : null;
                        return panel && !panel.classList.contains('is-hidden');
                    });
                    (active.length ? active : [settingsMessage]).forEach(function (message) {
                        setDashboardMessage(message, text, isError);
                    });
                }

                function openConfirmModal(options, onAccept, onCancel) {
                    options = options || {};
                    hideDashboardTooltip();
                    closeDashboardSelect();
                    pendingConfirmAction = typeof onAccept === 'function' ? onAccept : null;
                    pendingConfirmCancel = typeof onCancel === 'function' ? onCancel : null;
                    confirmModalTitle.textContent = options.title || 'Выполнение операции';
                    confirmModalSubtitle.textContent = options.subtitle || 'Последствия выбранной операции для данных приложения.';
                    confirmModalMessage.textContent = options.message || '';
                    confirmModalAccept.textContent = options.acceptText || 'Подтвердить';
                    confirmModalCancel.textContent = options.cancelText || 'Отменить';
                    confirmModalAccept.className = options.danger ? 'secondary-button danger-button' : 'primary-button';
                    confirmModal.classList.toggle('is-danger', !!options.danger);
                    showDashboardModal(confirmModal, options.danger ? confirmModalCancel : confirmModalAccept);
                    scheduleQuickActionsRefresh();
                }

                function closeConfirmModal(runCancel) {
                    var cancelAction = pendingConfirmCancel;
                    closeDashboardSelect();
                    hideDashboardModal(confirmModal);
                    confirmModal.classList.remove('is-danger');
                    pendingConfirmAction = null;
                    pendingConfirmCancel = null;
                    if (runCancel !== false && typeof cancelAction === 'function') {
                        cancelAction();
                    }
                    scheduleQuickActionsRefresh();
                }

                function openTranscriptRegexHelpModal() {
                    if (!transcriptRegexHelpModal) {
                        return;
                    }
                    hideDashboardTooltip();
                    closeDashboardSelect();
                    showDashboardModal(transcriptRegexHelpModal, transcriptRegexHelpModalDone);
                    scheduleQuickActionsRefresh();
                }

                function closeTranscriptRegexHelpModal() {
                    if (!transcriptRegexHelpModal) {
                        return;
                    }
                    closeDashboardSelect();
                    hideDashboardModal(transcriptRegexHelpModal);
                    scheduleQuickActionsRefresh();
                }

                function acceptConfirmModal() {
                    var action = pendingConfirmAction;
                    closeConfirmModal(false);
                    if (typeof action === 'function') {
                        action();
                    }
                }

                function settingConfirmation(action, job) {
                    if (action === 'deleteJob') {
                        return {
                            title: 'Удаление записи',
                            subtitle: 'Удаление выбранной записи и связанных файлов из хранилища TypeMate.',
                            message: 'Файл «' + ((job && job.name) || 'этот файл') + '» и связанные файлы в папке TypeMate будут удалены.',
                            acceptText: 'Удалить',
                            danger: true
                        };
                    }
                    if (action === 'deleteActiveJob') {
                        return {
                            title: 'Удаление текущей записи',
                            subtitle: 'Удаление активной записи и связанных файлов из хранилища TypeMate.',
                            message: 'Активная работа и связанные файлы в папке TypeMate будут удалены.',
                            acceptText: 'Удалить',
                            danger: true
                        };
                    }
                    if (action === 'deleteAllJobs') {
                        return {
                            title: 'Удаление всех записей',
                            subtitle: 'Очистка списка работ, расшифровок и служебных файлов.',
                            message: 'Все записи, расшифровки и служебные файлы из папки TypeMate будут удалены. Сокращения и настройки останутся.',
                            acceptText: 'Удалить',
                            danger: true
                        };
                    }
                    if (action === 'resetPunctuationComma') {
                        return {
                            title: 'Сброс правил запятых',
                            subtitle: 'Возврат всех правил запятых авторасшифровки во включённое состояние.',
                            message: 'Отключённые правила запятых снова будут включены.',
                            acceptText: 'Сбросить',
                            danger: true
                        };
                    }
                    if (action === 'resetTranscriptFillers') {
                        return {
                            title: 'Сброс мусорных фраз',
                            subtitle: 'Возврат списка очистки авторасшифровки к стандартному набору.',
                            message: 'Пользовательские изменения списка мусорных фраз будут заменены стандартными значениями.',
                            acceptText: 'Сбросить',
                            danger: true
                        };
                    }
                    if (action === 'resetTranscriptAutocorrect') {
                        return {
                            title: 'Сброс автоправок текста',
                            subtitle: 'Возврат списка автозамен авторасшифровки к стандартному набору.',
                            message: 'Пользовательские изменения списка автоправок будут заменены стандартными значениями.',
                            acceptText: 'Сбросить',
                            danger: true
                        };
                    }
                    if (action === 'resetFactorySettings') {
                        return {
                            title: 'Сброс настроек TypeMate',
                            subtitle: 'Возврат параметров приложения к значениям по умолчанию.',
                            message: 'Настройки TypeMate будут сброшены к значениям по умолчанию. Пользовательские категории и файлы работ останутся на месте.',
                            acceptText: 'Сбросить',
                            danger: true
                        };
                    }
                    return null;
                }

                function updateProgressBar(progressBar, progressFill, mode, percent) {
                    if (!progressBar || !progressFill) {
                        return;
                    }

                    var value = Number(percent);
                    // 0% must stay indeterminate — otherwise the fill is width:0 and looks dead.
                    var hasPercent = isFinite(value) && value > 0;
                    if (hasPercent) {
                        value = Math.max(0, Math.min(100, value));
                    }

                    var extraClass = progressBar.id === 'globalProgressBar' ? ' global-progress-bar' : '';
                    progressBar.className = 'job-progress' + extraClass + ' job-progress--' + (mode || 'idle') + (hasPercent ? ' job-progress--determinate' : '');
                    var state = ensureProgressBarState(progressBar, progressFill);
                    var nextMode = mode || 'idle';
                    var wasIndeterminate = !!state.indeterminate;

                    if (state.mode !== nextMode) {
                        state.mode = nextMode;
                        state.displayed = hasPercent ? value : 0;
                        state.target = state.displayed;
                        state.indeterminate = !hasPercent;
                        applyProgressBarFill(progressBar, progressFill, state.displayed, hasPercent);
                        return;
                    }

                    if (!hasPercent) {
                        state.indeterminate = true;
                        state.target = 0;
                        state.displayed = 0;
                        applyProgressBarFill(progressBar, progressFill, 0, false);
                        return;
                    }

                    // Never keep a fake indeterminate width (e.g. 38%) above the real percent.
                    if (wasIndeterminate || value < state.displayed || value < state.target) {
                        state.displayed = value;
                    }
                    state.indeterminate = false;
                    state.target = value;
                    applyProgressBarFill(progressBar, progressFill, state.displayed, true);
                    if (state.displayed !== state.target) {
                        scheduleProgressBarAnimation();
                    }
                }

                var progressBarAnimationFrame = 0;
                var progressBarStates = typeof progressBarStates !== 'undefined' ? progressBarStates : new Map();

                function progressBarStateKey(progressBar) {
                    if (!progressBar) {
                        return '';
                    }
                    if (progressBar.id) {
                        return progressBar.id;
                    }
                    var card = progressBar.closest ? progressBar.closest('.job-card') : null;
                    var jobId = card && card.dataset ? String(card.dataset.jobId || '') : '';
                    return jobId ? ('job-card:' + jobId) : '';
                }

                function ensureProgressBarState(progressBar, progressFill) {
                    var key = progressBarStateKey(progressBar) || progressBar;
                    var state = progressBarStates.get(key);
                    if (!state) {
                        state = {
                            fill: progressFill,
                            bar: progressBar,
                            displayed: 0,
                            target: 0,
                            mode: 'idle',
                            indeterminate: false
                        };
                        progressBarStates.set(key, state);
                    } else {
                        state.fill = progressFill;
                        state.bar = progressBar;
                    }
                    return state;
                }

                function applyProgressBarFill(progressBar, progressFill, value, hasPercent) {
                    if (!hasPercent) {
                        progressBar.removeAttribute('aria-valuenow');
                        // Leave width to CSS indeterminate animation; do not invent a fake %.
                        progressFill.style.width = '';
                        return;
                    }
                    var rounded = Math.max(0, Math.min(100, value));
                    progressBar.setAttribute('aria-valuenow', String(Math.round(rounded)));
                    progressFill.style.width = rounded + '%';
                }

                function scheduleProgressBarAnimation() {
                    if (progressBarAnimationFrame) {
                        return;
                    }
                    progressBarAnimationFrame = requestAnimationFrame(tickProgressBarAnimation);
                }

                function tickProgressBarAnimation() {
                    progressBarAnimationFrame = 0;
                    var animating = false;
                    progressBarStates.forEach(function (state) {
                        if (!state || !state.fill || !state.bar || state.indeterminate) {
                            return;
                        }
                        var delta = state.target - state.displayed;
                        if (Math.abs(delta) < 0.08) {
                            if (state.displayed !== state.target) {
                                state.displayed = state.target;
                                applyProgressBarFill(state.bar, state.fill, state.displayed, true);
                            }
                            return;
                        }
                        var step = delta * 0.18;
                        if (step > 0 && step < 0.15) {
                            step = 0.15;
                        } else if (step < 0 && step > -0.15) {
                            step = -0.15;
                        }
                        state.displayed += step;
                        applyProgressBarFill(state.bar, state.fill, state.displayed, true);
                        animating = true;
                    });
                    if (animating) {
                        scheduleProgressBarAnimation();
                    }
                }

                function syncJobCardProgressBars() {
                    if (!jobList) {
                        return;
                    }
                    var jobsById = {};
                    (Array.isArray(currentJobs) ? currentJobs : []).forEach(function (job) {
                        if (job && job.id) {
                            jobsById[String(job.id)] = job;
                        }
                    });
                    jobList.querySelectorAll('.job-progress').forEach(function (progressBar) {
                        var fill = progressBar.querySelector('.job-progress-fill');
                        if (!fill) {
                            return;
                        }
                        var card = progressBar.closest('.job-card');
                        var job = card ? jobsById[String(card.dataset.jobId || '')] : null;
                        var mode = job ? String(job.progressMode || 'idle') : 'idle';
                        var percent = job && isFinite(Number(job.progressPercent)) ? Number(job.progressPercent) : -1;
                        updateProgressBar(progressBar, fill, mode, percent);
                    });
                }

                function updateGlobalProgress(data) {
                    if (!globalProgress) {
                        return;
                    }

                    globalProgress.classList.toggle('is-hidden', !data.globalProgressVisible);
                    globalProgress.dataset.panelTarget = data.globalProgressTarget || 'jobPanel';
                    if (globalProgressTitle) {
                        globalProgressTitle.textContent = data.globalProgressTitle || '';
                    }
                    if (globalProgressText) {
                        globalProgressText.textContent = data.globalProgressText || '';
                    }
                    updateProgressBar(globalProgressBar, globalProgressFill, data.globalProgressMode || 'idle', data.globalProgressPercent);
                }

                function updateMediaAction(summary) {
                    summary = summary || {};
                    if (mediaActionTitle) {
                        mediaActionTitle.textContent = summary.title || 'Готово к обработке';
                    }
                    if (mediaActionOutput) {
                        mediaActionOutput.textContent = summary.outputPath
                            ? summary.outputPath + (summary.outputSize ? ' · ' + summary.outputSize : '')
                            : 'Результатов пока нет.';
                    }
                    if (mediaActionProgressWrap) {
                        mediaActionProgressWrap.classList.toggle('is-hidden', !summary.progressVisible);
                    }
                    if (mediaActionProgressText) {
                        mediaActionProgressText.textContent = summary.state || '';
                    }
                    updateProgressBar(mediaActionProgress, mediaActionProgressFill, summary.progressMode || 'idle', summary.progressPercent);
                    mediaStartButtons.forEach(function (button) {
                        button.disabled = !!summary.active;
                    });
                    if (openMediaOutputButton) {
                        openMediaOutputButton.disabled = !summary.hasOutput;
                    }
                    if (openMediaLogButton) {
                        openMediaLogButton.disabled = !summary.hasLog;
                    }
                    if (stopMediaActionButton) {
                        stopMediaActionButton.disabled = !summary.canStop;
                    }
                }

                function updateDependencies(dependencies) {
                    if (!dependencies || typeof dependencies !== 'object') {
                        return;
                    }

                    Object.keys(dependencies).forEach(function (id) {
                        var item = dependencies[id] || {};
                        var mode = item.mode || 'missing';
                        var row = document.querySelector('[data-dependency="' + id + '"]');
                        var state = document.getElementById('dependency-' + id + '-state');
                        var detail = document.getElementById('dependency-' + id + '-detail');
                        if (state) {
                            state.textContent = item.state || '';
                            state.className = 'dependency-state dependency-state--' + mode;
                        }
                        if (detail) {
                            detail.textContent = item.detail || '';
                        }
                        var progressWrap = document.getElementById('dependency-' + id + '-progress-wrap');
                        var progressBar = document.getElementById('dependency-' + id + '-progress');
                        var progressFill = document.getElementById('dependency-' + id + '-progress-fill');
                        if (progressWrap) {
                            progressWrap.classList.toggle('is-hidden', !item.progressVisible);
                        }
                        if (progressBar && progressFill) {
                            var progressMode = mode === 'failed' ? 'failed'
                                : (mode === 'ok' || mode === 'complete') ? 'complete'
                                    : mode === 'running' ? 'running'
                                        : 'idle';
                            updateProgressBar(progressBar, progressFill, progressMode, item.progressPercent);
                        }
                        if (row) {
                            Array.prototype.slice.call(row.querySelectorAll('.dependency-action-button')).forEach(function (button) {
                                var visibleFor = String(button.dataset.visibleFor || '').split(',').map(function (value) {
                                    return value.trim();
                                });
                                button.hidden = visibleFor.indexOf(mode) === -1;
                            });
                        }
                    });
                    var readiness = document.getElementById('transcriptionReadiness');
                    var next = document.getElementById('prepareTranscriptionComponent');
                    if (!readiness || !next) {
                        return;
                    }
                    var names = { vibe: 'распознавание речи', vibeModel: 'модель Whisper', vlc: 'VLC' };
                    var blocking = Object.keys(names).find(function (id) {
                        var mode = (dependencies[id] || {}).mode;
                        return mode !== 'ok' && mode !== 'complete';
                    });
                    var action = blocking && document.querySelector('[data-dependency="' + blocking + '"] .dependency-action-button:not([hidden])');
                    next.hidden = !action;
                    if (action) {
                        next.dataset.action = action.dataset.action;
                        next.textContent = action.textContent.trim() + ' · ' + names[blocking];
                    }
                    readiness.textContent = blocking
                        ? (action ? 'Для начала работы нужен компонент «' + names[blocking] + '».' : 'Проверяем компонент «' + names[blocking] + '»…')
                        : 'Всё готово к расшифровке. Можно добавить запись.';
                }

        )"
    }
}
