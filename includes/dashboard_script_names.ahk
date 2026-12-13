; Dashboard WebView script: participant names panel.
class DashboardScriptNames {
    static Part() {
        return "
        (
                function normalizeNameText(value) {
                    var text = String(value || '').trim().replace(/\s+/g, ' ');
                    return text ? text.charAt(0).toLocaleUpperCase('ru-RU') + text.slice(1) : '';
                }

                function nameKey(value) {
                    return inlineCompletionKey(String(value || '').trim());
                }

                function parseNamesFromText(value) {
                    var seen = Object.create(null);
                    var result = [];
                    String(value || '').split(/[\n,;]+/).forEach(function (raw) {
                        var name = normalizeNameText(participantNameInputValue(raw));
                        var key = nameKey(name);
                        if (!name || seen[key]) {
                            return;
                        }
                        seen[key] = true;
                        result.push(name);
                    });
                    return result;
                }

                const nameDictionaryPageSize = 60;
                let nameCollectionPage = 0;
                let nameDictionaryCache;

                function nameCountLabel(count) {
                    count = Number(count) || 0;
                    const formatted = count.toLocaleString('ru-RU');
                    var mod10 = count % 10;
                    var mod100 = count % 100;
                    if (mod10 === 1 && mod100 !== 11) {
                        return formatted + ' имя';
                    }
                    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
                        return formatted + ' имени';
                    }
                    return formatted + ' имён';
                }

                function nameCollectionSearchQuery(sourceInput) {
                    var input = sourceInput || nameCollectionSearch;
                    return input ? input.value.trim() : '';
                }

                function allDictionarySearchNames(editedInput) {
                    var seen = Object.create(null);
                    var result = [];

                    function pushName(name) {
                        name = normalizeNameText(name);
                        var key = nameKey(name);
                        if (!name || seen[key]) {
                            return;
                        }
                        seen[key] = true;
                        result.push(name);
                    }

                    respondentInputs.forEach(function (input) {
                        var row = input.closest('.respondent-row');
                        var value = input === editedInput ? respondentSavedName(input) : respondentResolvedName(input);
                        var defaultName = row ? String(row.dataset.default || '') : '';
                        if (value && value !== defaultName) {
                            pushName(value);
                        }
                    });

                    nameCollectionNames.forEach(function (name) {
                        pushName(name);
                    });

                    result.sort(function (left, right) {
                        return left.localeCompare(right, 'ru-RU');
                    });
                    return result;
                }

                function nameDictionary() {
                    const personalNames = allDictionarySearchNames();
                    const personalKey = JSON.stringify(personalNames);
                    if (nameDictionaryCache?.personalKey === personalKey) return nameDictionaryCache;

                    const personal = personalNames.map(name => ({ name, key: nameKey(name), personal: true }));
                    const reference = Array.from(referenceNameIndex.values()).flat();
                    const entries = new Map(reference.map(entry => [entry.key, entry]));
                    for (const entry of personal) entries.set(entry.key, entry);

                    const collator = new Intl.Collator('ru');
                    nameDictionaryCache = {
                        personalKey: personalKey,
                        names: Array.from(entries.values()).sort((left, right) => collator.compare(left.name, right.name)),
                        personal: personal,
                        referenceCount: reference.length
                    };
                    return nameDictionaryCache;
                }

                function findDictionaryNames(names, rawQuery) {
                    const query = nameKey(rawQuery);
                    if (!query) return names;
                    const exact = [];
                    const prefix = [];
                    const other = [];
                    for (const entry of names) {
                        if (entry.key === query) exact.push(entry);
                        else if (entry.key.startsWith(query)) prefix.push(entry);
                        else if (entry.key.includes(query)) other.push(entry);
                    }
                    return exact.concat(prefix, other);
                }

                function nameResultsHeaderHtml() {
                    return ''
                        + '<div class="hotstring-global-results-header name-dictionary-results-header" aria-hidden="true">'
                        + '<div>Имя</div>'
                        + '<div>Действия</div>'
                        + '</div>';
                }

                function nameResultViewActionsHtml() {
                    return ''
                        + '<button class="hotstring-action name-result-edit" type="button">Изменить</button>'
                        + '<button class="hotstring-action danger-button name-result-delete" type="button">Удалить</button>';
                }

                function nameResultEditActionsHtml() {
                    return ''
                        + '<button class="hotstring-action primary-button name-result-save" type="button">Сохранить</button>'
                        + '<button class="hotstring-action danger-button name-result-cancel" type="button">Отмена</button>';
                }

                function nameResultRowHtml(entry) {
                    const name = escapeHtml(entry.name);
                    const actions = entry.personal ? nameResultViewActionsHtml()
                        : '<button class="hotstring-action name-result-add" type="button" aria-label="В личные — добавить имя «' + name + '»">В личные</button>';
                    return '<article class="hotstring-result-row name-dictionary-result-row ui-card" data-name="' + name + '">'
                        + '<div class="hotstring-result-abbr" data-tooltip="' + name + '">' + name + '</div>'
                        + '<div class="hotstring-result-actions">' + actions + '</div>'
                        + '</article>';
                }

                function activeNameResultEditRow() {
                    return document.querySelector('.name-dictionary-result-row.is-editing');
                }

                function restoreNameResultRowView(row, name) {
                    if (!row) {
                        return;
                    }
                    name = normalizeNameText(name || row.dataset.name || '');
                    row.dataset.name = name;
                    var abbr = row.querySelector('.hotstring-result-abbr');
                    var actions = row.querySelector('.hotstring-result-actions');
                    if (abbr) {
                        abbr.textContent = name;
                        abbr.dataset.tooltip = name;
                    }
                    if (actions) {
                        actions.innerHTML = nameResultViewActionsHtml();
                    }
                    delete row.dataset.refreshPending;
                    row.classList.remove('is-editing');
                }

                function startNameResultRowEdit(row) {
                    if (!row || row.classList.contains('is-editing')) {
                        return;
                    }

                    var activeRow = activeNameResultEditRow();
                    if (activeRow && activeRow !== row) {
                        if (activeRow.dataset.refreshPending) row.dataset.refreshPending = true;
                        restoreNameResultRowView(activeRow, activeRow.dataset.name);
                    }

                    var name = row.dataset.name || '';
                    var abbr = row.querySelector('.hotstring-result-abbr');
                    var actions = row.querySelector('.hotstring-result-actions');
                    if (!abbr || !actions) {
                        return;
                    }

                    delete abbr.dataset.tooltip;
                    abbr.innerHTML = '<input class="name-result-edit-input" type="text" maxlength="80" aria-label="Изменить имя «' + escapeHtml(name) + '»" autocomplete="off" spellcheck="false" value="' + escapeHtml(name) + '">';
                    actions.innerHTML = nameResultEditActionsHtml();
                    row.classList.add('is-editing');
                    var input = abbr.querySelector('.name-result-edit-input');
                    if (input) {
                        filterParticipantNameInput(input);
                        setTimeout(function () {
                            input.focus();
                            input.select();
                        }, 0);
                    }
                }

                function cancelNameResultRowEdit(row, returnFocus = false) {
                    if (!row) return;
                    const name = row.dataset.name;
                    const list = row.parentElement;
                    if (row.dataset.refreshPending) {
                        refreshNameResults();
                        row = Array.from(list.querySelectorAll('.name-dictionary-result-row')).find(item => item.dataset.name === name);
                    } else {
                        restoreNameResultRowView(row, name);
                    }
                    if (returnFocus) {
                        setNamesMessage('', false);
                        const fallback = list === nameCollectionModalList ? nameCollectionModalSearch : nameCollectionSearch;
                        (row?.querySelector('.name-result-edit') || fallback)?.focus({ preventScroll: true });
                    }
                }

                function cancelActiveNameResultRowEdit(returnFocus = true) {
                    var row = activeNameResultEditRow();
                    if (!row) {
                        return false;
                    }
                    cancelNameResultRowEdit(row, returnFocus);
                    return true;
                }

                function saveNameResultRowEdit(row) {
                    if (!row) {
                        return;
                    }
                    var input = row.querySelector('.name-result-edit-input');
                    renameNameInCollection(row.dataset.name || '', input ? input.value : '');
                }

                function renderNameSearchResults() {
                    refreshDashboardSearchPanel('namesPanel');
                    if (!nameGlobalResults) return;

                    const query = nameCollectionSearchQuery();
                    if (!query) {
                        nameGlobalResults.innerHTML = '';
                        return;
                    }

                    const results = findDictionaryNames(nameDictionary().names, query);
                    if (!results.length) {
                        nameGlobalResults.innerHTML = '<div class="hotstring-empty">Ничего не найдено.</div>';
                        return;
                    }
                    const remainder = results.length > nameDictionaryPageSize
                        ? '<button class="secondary-button name-results-open" type="button">Все результаты</button>' : '';
                    nameGlobalResults.innerHTML = '<div class="hotstring-results-title">Найдено ' + nameCountLabel(results.length) + '</div>'
                        + nameResultsHeaderHtml() + results.slice(0, nameDictionaryPageSize).map(nameResultRowHtml).join('') + remainder;
                    scheduleQuickActionsRefresh();
                }

                function renderNameCollectionModal(resetScroll = false) {
                    if (!nameCollectionModalList) return;

                    const dictionary = nameDictionary();
                    const description = document.getElementById('nameCollectionModalDescription');
                    const referenceOnly = dictionary.names.length - dictionary.personal.length;
                    description.textContent = 'Личные — ' + dictionary.personal.length.toLocaleString('ru-RU')
                        + (dictionary.referenceCount ? ' · Только в справочнике — ' + referenceOnly.toLocaleString('ru-RU') : '');
                    nameCollectionModalCount.textContent = nameCountLabel(dictionary.names.length);
                    nameCollectionModalSearch.placeholder = 'Поиск по именам и вариантам написания';

                    const query = nameCollectionSearchQuery(nameCollectionModalSearch);
                    const personalOnly = document.getElementById('nameCollectionOnlyPersonal').checked;
                    const matches = findDictionaryNames(personalOnly ? dictionary.personal : dictionary.names, query);
                    const lastPage = Math.max(0, Math.ceil(matches.length / nameDictionaryPageSize) - 1);
                    nameCollectionPage = Math.max(0, Math.min(nameCollectionPage, lastPage));
                    const start = nameCollectionPage * nameDictionaryPageSize;
                    const end = Math.min(start + nameDictionaryPageSize, matches.length);
                    nameCollectionModalList.innerHTML = matches.length
                        ? nameResultsHeaderHtml() + matches.slice(start, end).map(nameResultRowHtml).join('')
                        : '<div class="hotstring-empty" role="status">' + (query ? 'Ничего не найдено.'
                            : personalOnly ? 'Личный список пока пуст.' : 'Словарь пока пуст.') + '</div>';
                    if (resetScroll) nameCollectionModalList.scrollTop = 0;

                    const pages = document.getElementById('nameCollectionPages');
                    const previous = document.getElementById('nameCollectionPrevious');
                    const next = document.getElementById('nameCollectionNext');
                    pages.hidden = lastPage === 0;
                    previous.disabled = nameCollectionPage === 0;
                    next.disabled = nameCollectionPage === lastPage;
                    if (!pages.hidden) {
                        document.getElementById('nameCollectionRange').textContent =
                            (start + 1).toLocaleString('ru-RU') + '–' + end.toLocaleString('ru-RU') + ' из ' + matches.length.toLocaleString('ru-RU');
                        if (document.activeElement === next && next.disabled) previous.focus();
                        if (document.activeElement === previous && previous.disabled) next.focus();
                    }
                    scheduleQuickActionsRefresh();
                }

                function syncNameCollectionState(collection, preserveDraft) {
                    if (!Array.isArray(collection)) {
                        return;
                    }
                    nameCollectionNames = collection.map(function (entry) {
                        return normalizeNameText(entry && entry.name || entry || '');
                    }).filter(Boolean);
                    invalidateSearchInputSuggestionCache('nameCollectionSearch');
                    invalidateSearchInputSuggestionCache('nameCollectionModalSearch');
                    scheduleSearchInputSuggestionsRefresh();
                    // Keep the live input, selection and IME composition until the edit finishes.
                    const edit = preserveDraft && activeNameResultEditRow();
                    if (edit) {
                        edit.dataset.refreshPending = 'true';
                        return;
                    }
                    refreshNameResults();
                }

                function refreshNameResults() {
                    renderNameSearchResults();
                    if (nameCollectionModal && !nameCollectionModal.classList.contains('is-hidden')) {
                        renderNameCollectionModal();
                    }
                }

                function splitIncomingNameDuplicates(incoming) {
                    var existingKeys = Object.create(null);
                    allDictionarySearchNames().forEach(function (name) {
                        existingKeys[nameKey(name)] = true;
                    });

                    var duplicates = [];
                    var fresh = [];
                    var batchSeen = Object.create(null);
                    (Array.isArray(incoming) ? incoming : []).forEach(function (name) {
                        name = normalizeNameText(name);
                        var key = nameKey(name);
                        if (!name) {
                            return;
                        }
                        if (batchSeen[key]) {
                            if (duplicates.indexOf(name) === -1) {
                                duplicates.push(name);
                            }
                            return;
                        }
                        batchSeen[key] = true;
                        if (existingKeys[key]) {
                            duplicates.push(name);
                            return;
                        }
                        fresh.push(name);
                    });

                    return {
                        fresh: fresh,
                        duplicates: duplicates
                    };
                }

                function renderNameDuplicateWarning(duplicates) {
                    if (!nameCollectionDuplicateWarning) {
                        return;
                    }

                    if (!duplicates || !duplicates.length) {
                        nameCollectionDuplicateWarning.innerHTML = '';
                        nameCollectionDuplicateWarning.hidden = true;
                        return;
                    }

                    var visible = duplicates.slice(0, 6);
                    var more = duplicates.length - visible.length;
                    nameCollectionDuplicateWarning.hidden = false;
                    nameCollectionDuplicateWarning.innerHTML = ''
                        + '<div class="hotstring-duplicate-title">Имена уже в словаре</div>'
                        + '<div class="hotstring-duplicate-note">Эти имена не будут добавлены повторно.</div>'
                        + '<div class="hotstring-duplicate-list">'
                        + visible.map(function (name) {
                            return ''
                                + '<div class="hotstring-duplicate-row name-duplicate-row">'
                                + '<div class="hotstring-duplicate-body">'
                                + '<span class="hotstring-duplicate-pair">'
                                + '<span class="hotstring-duplicate-abbr">' + escapeHtml(name) + '</span>'
                                + '</span>'
                                + '</div>'
                                + '</div>';
                        }).join('')
                        + (more > 0 ? '<div class="hotstring-duplicate-more">И ещё ' + more + '.</div>' : '')
                        + '</div>';
                }

                function clearNameDuplicateWarning() {
                    renderNameDuplicateWarning([]);
                }

                function updateNameCollectionDuplicateWarningFromInput() {
                    if (!nameCollectionAddInput) {
                        return;
                    }
                    var incoming = parseNamesFromText(nameCollectionAddInput.value);
                    renderNameDuplicateWarning(splitIncomingNameDuplicates(incoming).duplicates);
                }

                function addNamesToCollection(rawText, options) {
                    options = options || {};
                    var incoming = parseNamesFromText(rawText);
                    if (!incoming.length) {
                        if (!options.silent) {
                            setNamesMessage('Введите одно или несколько имён.', true);
                        }
                        return false;
                    }

                    var split = splitIncomingNameDuplicates(incoming);
                    renderNameDuplicateWarning(split.duplicates);
                    if (!split.fresh.length) {
                        if (!options.silent) {
                            setNamesMessage('Все указанные имена уже есть в словаре.', true);
                        }
                        return false;
                    }

                    if (!options.silent) {
                        const suffix = split.duplicates.length ? ' Пропущено дубликатов — ' + split.duplicates.length + '.' : '';
                        setNamesMessage('Добавляю...' + suffix, false);
                    }
                    chrome.webview.postMessage('names|addCollection|' + encodeURIComponent(split.fresh.join('\n')));
                    return true;
                }

                function removeNameFromCollection(name) {
                    if (!String(name || '').trim()) {
                        return;
                    }

                    var key = nameKey(name);
                    var inCollection = nameCollectionNames.some(function (item) {
                        return nameKey(item) === key;
                    });
                    if (!inCollection) {
                        setNamesMessage('Это имя задано только на карточке участника. Сбросьте или измените его там.', true);
                        return;
                    }

                    openConfirmModal({
                        title: 'Удаление имени',
                        subtitle: 'Удаление записи из словаря имён.',
                        message: 'Имя «' + name + '» будет удалено из словаря.',
                        acceptText: 'Удалить',
                        danger: true
                    }, function () {
                        setNamesMessage('Удаляю...', false);
                        chrome.webview.postMessage('names|removeCollection|' + encodeURIComponent(name));
                    });
                }

                function renameNameInCollection(oldName, newName) {
                    oldName = normalizeNameText(oldName);
                    newName = normalizeNameText(participantNameInputValue(newName));
                    if (!newName) {
                        setNamesMessage('Имя не может быть пустым.', true);
                        return;
                    }
                    if (oldName === newName) {
                        var activeRow = activeNameResultEditRow();
                        if (activeRow && nameKey(activeRow.dataset.name || '') === nameKey(oldName)) {
                            cancelNameResultRowEdit(activeRow, true);
                        }
                        return;
                    }

                    setNamesMessage('Сохраняю...', false);
                    chrome.webview.postMessage('names|renameCollection|' + encodeURIComponent(oldName) + '|' + encodeURIComponent(newName));
                }

                function saveParticipantInput(input, options) {
                    options = options || {};
                    if (!input) {
                        return;
                    }
                    if (!isRespondentDirty(input)) {
                        return;
                    }

                    var index = input.dataset.index;
                    var name = respondentResolvedName(input);
                    if (!options.silent) {
                        setNamesMessage('Сохраняю...', false);
                    }
                    chrome.webview.postMessage('names|updateParticipant|' + index + '|' + encodeURIComponent(name));
                }

                function openNameCollectionAddModal() {
                    if (!nameCollectionAddModal) {
                        return;
                    }

                    if (nameCollectionAddInput) {
                        nameCollectionAddInput.value = '';
                        renderNameCollectionSuggestions();
                    }
                    clearDashboardMessage(nameCollectionAddModalMessage);
                    clearNameDuplicateWarning();
                    showDashboardModal(nameCollectionAddModal, nameCollectionAddInput);
                    scheduleQuickActionsRefresh();
                }

                function closeNameCollectionAddModal() {
                    if (!nameCollectionAddModal) {
                        return;
                    }
                    clearNameDuplicateWarning();
                    hideDashboardModal(nameCollectionAddModal);
                    scheduleQuickActionsRefresh();
                }

                function openNameCollectionModal() {
                    if (!nameCollectionModal) {
                        return;
                    }

                    cancelActiveNameResultRowEdit(false);
                    if (nameCollectionModalSearch) {
                        nameCollectionModalSearch.value = '';
                    }
                    clearDashboardMessage(nameCollectionModalMessage);
                    nameCollectionPage = 0;
                    document.getElementById('nameCollectionOnlyPersonal').checked = false;
                    renderNameCollectionModal();
                    nameCollectionModalList.scrollTop = 0;
                    showDashboardModal(nameCollectionModal, nameCollectionModalSearch);
                    var dialog = nameCollectionModal.querySelector('.name-collection-modal');
                    if (dialog) {
                        initDashboardSearchInputs(dialog);
                    }
                    scheduleQuickActionsRefresh();
                }

                function closeNameCollectionModal() {
                    if (!nameCollectionModal) {
                        return;
                    }
                    cancelActiveNameResultRowEdit(false);
                    hideDashboardModal(nameCollectionModal);
                    scheduleQuickActionsRefresh();
                }

                function onNamesResultKeydown(event) {
                    if (event.isComposing || !event.target?.classList.contains('name-result-edit-input')) {
                        return;
                    }

                    var row = event.target.closest('.name-dictionary-result-row');
                    if (!row) {
                        return;
                    }

                    if (event.key === 'Enter') {
                        event.preventDefault();
                        saveNameResultRowEdit(row);
                        return;
                    }

                    if (event.key === 'Escape') {
                        event.preventDefault();
                        event.stopPropagation();
                        cancelNameResultRowEdit(row, true);
                    }
                }

                function onNamesDashboardClick(event) {
                    if (event.target.closest('.name-results-open')) {
                        const query = nameCollectionSearchQuery();
                        openNameCollectionModal();
                        if (activeModalBackdrop() === nameCollectionModal) {
                            nameCollectionModalSearch.value = query;
                            nameCollectionModalSearch.dispatchEvent(new Event('input', { bubbles: true }));
                        }
                        return;
                    }

                    const addButton = event.target.closest('.name-result-add');
                    if (addButton) {
                        addNamesToCollection(addButton.closest('.name-dictionary-result-row').dataset.name);
                        return;
                    }

                    var saveButton = event.target.closest ? event.target.closest('.name-result-save') : null;
                    if (saveButton) {
                        var saveRow = saveButton.closest('.name-dictionary-result-row');
                        if (saveRow) {
                            saveNameResultRowEdit(saveRow);
                        }
                        return;
                    }

                    var cancelButton = event.target.closest ? event.target.closest('.name-result-cancel') : null;
                    if (cancelButton) {
                        var cancelRow = cancelButton.closest('.name-dictionary-result-row');
                        if (cancelRow) {
                            cancelNameResultRowEdit(cancelRow, true);
                        }
                        return;
                    }

                    var editButton = event.target.closest ? event.target.closest('.name-result-edit') : null;
                    if (editButton) {
                        var row = editButton.closest('.name-dictionary-result-row');
                        if (row) {
                            startNameResultRowEdit(row);
                        }
                        return;
                    }

                    var deleteButton = event.target.closest ? event.target.closest('.name-result-delete') : null;
                    if (deleteButton) {
                        var deleteRow = deleteButton.closest('.name-dictionary-result-row');
                        if (deleteRow) {
                            removeNameFromCollection(deleteRow.dataset.name || '');
                        }
                    }
                }

                function respondentDefaultName(input) {
                    var row = input ? input.closest('.respondent-row') : null;
                    return row ? String(row.dataset.default || '') : '';
                }

                function respondentEnteredName(input) {
                    return input ? participantNameInputValue(input.value) : '';
                }

                function respondentResolvedName(input) {
                    return respondentEnteredName(input) || respondentDefaultName(input);
                }

                function respondentSavedName(input) {
                    if (!input) {
                        return '';
                    }
                    return Object.prototype.hasOwnProperty.call(input.dataset, 'saved')
                        ? String(input.dataset.saved || '')
                        : respondentResolvedName(input);
                }

                function isRespondentDirty(input) {
                    return !!input && respondentResolvedName(input) !== respondentSavedName(input);
                }

                function syncRespondentRow(input) {
                    var row = input.closest('.respondent-row');
                    var resetButton = row ? row.querySelector('.respondent-reset') : null;
                    if (!row) {
                        return;
                    }

                    var value = respondentResolvedName(input);
                    var isCustom = value !== '' && value !== row.dataset.default;
                    row.classList.toggle('is-custom', isCustom);
                    row.classList.toggle('is-dirty', isRespondentDirty(input));
                    if (resetButton) {
                        resetButton.disabled = !isCustom;
                    }
                }

                function dirtyRespondentInputs() {
                    return respondentInputs.filter(function (input) {
                        return isRespondentDirty(input);
                    });
                }

                function hasDirtyRespondentChanges() {
                    return dirtyRespondentInputs().length > 0;
                }

                function namesPayload() {
                    return respondentInputs.map(function (input) {
                        return respondentResolvedName(input);
                    }).join('\n');
                }

                function namesChangesSummary() {
                    var changes = [];

                    dirtyRespondentInputs().forEach(function (input) {
                        var row = input.closest('.respondent-row');
                        changes.push({
                            kind: 'rename',
                            index: row ? String(row.dataset.index || input.dataset.index || '') : String(input.dataset.index || ''),
                            from: respondentSavedName(input) || respondentDefaultName(input),
                            to: respondentResolvedName(input)
                        });
                    });

                    changes.sort(function (left, right) {
                        if (left.kind === 'rename' && right.kind === 'rename') {
                            return (Number(left.index) || 0) - (Number(right.index) || 0);
                        }
                        if (left.kind === 'rename') {
                            return -1;
                        }
                        if (right.kind === 'rename') {
                            return 1;
                        }
                        return 0;
                    });

                    return changes;
                }

                function markRespondentsSaved() {
                    respondentInputs.forEach(function (input) {
                        var value = respondentResolvedName(input);
                        input.value = value;
                        input.dataset.saved = value;
                        syncRespondentRow(input);
                    });
                    renderNameSearchResults();
                }

                function revertRespondentDrafts() {
                    dirtyRespondentInputs().forEach(function (input) {
                        input.value = respondentSavedName(input);
                        syncRespondentRow(input);
                    });
                    setNamesMessage('Изменение отменено.', false);
                }

                var namesConfirmCallback = null;

                function confirmPendingRespondentChanges(onResolved) {
                    if (!hasDirtyRespondentChanges()) {
                        if (typeof onResolved === 'function') {
                            onResolved();
                        }
                        return false;
                    }

                    namesConfirmCallback = typeof onResolved === 'function' ? onResolved : null;
                    chrome.webview.postMessage('names|confirm|' + encodeURIComponent(JSON.stringify(namesChangesSummary())));
                    return true;
                }

                function handleNamesConfirmResult() {
                    var callback = namesConfirmCallback;
                    namesConfirmCallback = null;
                    if (typeof callback === 'function') {
                        callback();
                    }
                }

                window.TypeMateHasDirtyNames = hasDirtyRespondentChanges;
                window.TypeMateNamesPayload = namesPayload;
                window.TypeMateNamesChangesSummary = namesChangesSummary;
                window.TypeMateRevertNames = revertRespondentDrafts;
                window.TypeMateMarkNamesSaved = markRespondentsSaved;

                function isDashboardProgressMessage(text) {
                    var trimmed = String(text || '').trim();
                    return /(?:\.\.\.|…)$/.test(trimmed)
                        || /^(Сохраняю|Добавляю|Удаляю|Создаю|Отправляю|Восстанавливаю)/.test(trimmed);
                }

                function setDashboardMessage(element, text, isError, options) {
                    if (!element) {
                        return;
                    }

                    options = options || {};
                    var cancel = dashboardMessageTimers.get(element);
                    if (cancel) {
                        cancel();
                    }

                    var nextText = text || '';
                    var nextIsError = !!isError;
                    var progress = !nextIsError && isDashboardProgressMessage(nextText);
                    // Repeated confirmations renew their lifetime without re-announcing the same text.
                    if (element.textContent !== nextText || options.force) {
                        element.textContent = nextText;
                    }
                    element.classList.toggle('is-error', nextIsError);
                    element.classList.toggle('is-progress', progress);
                    if (!nextText || nextIsError || options.skipAutoClear || progress || options.temporary === false) {
                        return;
                    }

                    var remaining = typeof options.timeoutMs === 'number'
                        ? options.timeoutMs
                        : Math.min(10000, dashboardMessageTimeoutMs + Math.max(0, nextText.length - 50) * 35);
                    var timer = null;
                    var started;

                    function pause() {
                        if (timer !== null) {
                            clearTimeout(timer);
                            timer = null;
                            remaining = Math.max(0, remaining - (performance.now() - started));
                        }
                    }
                    function dispose() {
                        clearTimeout(timer);
                        element.removeEventListener('pointerenter', pause);
                        element.removeEventListener('pointerleave', resume);
                        dashboardMessageTimers.delete(element);
                    }
                    function resume() {
                        if (timer !== null) {
                            return;
                        }
                        started = performance.now();
                        timer = setTimeout(function () {
                            dispose();
                            element.textContent = '';
                        }, remaining);
                    }
                    dashboardMessageTimers.set(element, dispose);
                    element.addEventListener('pointerenter', pause);
                    element.addEventListener('pointerleave', resume);
                    if (!element.matches(':hover')) {
                        resume();
                    }
                }

                function setNamesMessage(text, isError) {
                    const modal = activeModalBackdrop();
                    const target = modal === nameCollectionAddModal ? nameCollectionAddModalMessage
                        : modal === nameCollectionModal ? nameCollectionModalMessage : namesMessage;
                    setDashboardMessage(target, text, isError);
                }

                function bindRespondentControls() {
                    respondentInputs = Array.prototype.slice.call(document.querySelectorAll('.respondent-input'));
                    respondentResetButtons = Array.prototype.slice.call(document.querySelectorAll('.respondent-reset'));
                    namesActionButtons = Array.prototype.slice.call(document.querySelectorAll('.names-action'));

                    respondentInputs.forEach(function (input) {
                        input.dataset.saved = respondentResolvedName(input);
                        filterParticipantNameInput(input);
                        syncRespondentRow(input);
                        input.addEventListener('input', function () {
                            syncRespondentRow(input);
                        });
                        input.addEventListener('blur', function () {
                            saveParticipantInput(input, { silent: true });
                        });
                        input.addEventListener('keydown', function (event) {
                            if (event.key === 'Enter') {
                                event.preventDefault();
                                input.blur();
                            }
                        });
                    });

                    respondentResetButtons.forEach(function (button) {
                        button.addEventListener('click', function () {
                            if (confirmPendingRespondentChanges(function () {
                                button.click();
                            })) {
                                return;
                            }

                            var row = button.closest('.respondent-row');
                            var input = row ? row.querySelector('.respondent-input') : null;
                            var index = button.dataset.index;
                            var currentName = input ? input.value.trim() : '';
                            var defaultName = row ? row.dataset.default : '';
                            openConfirmModal({
                                title: 'Сброс имени участника',
                                subtitle: 'Возврат имени участника к значению по умолчанию.',
                                message: 'Участник ' + index + (currentName ? ' («' + currentName + '»)' : '') + ' будет сброшен к значению «' + defaultName + '».',
                                acceptText: 'Сбросить',
                                danger: true
                            }, function () {
                                setNamesMessage('', false);
                                chrome.webview.postMessage('names|reset|' + index);
                            });
                        });
                    });

                    namesActionButtons.forEach(function (button) {
                        button.addEventListener('click', onNamesActionClick);
                    });

                    var history = document.getElementById('namesHistory');
                    if (history) {
                        history.addEventListener('toggle', requestNamesHistory);
                        history.addEventListener('click', onNamesHistoryClick);
                    }

                    if (nameCollectionSearch) {
                        nameCollectionSearch.addEventListener('input', function () {
                            renderNameSearchResults();
                        });
                    }

                    renderNameSearchResults();
                    // Let DashboardScriptRuntime install the WebView message listener
                    // before AHK answers with the authoritative names snapshot.
                    setTimeout(function () {
                        chrome.webview.postMessage('names|sync');
                    }, 0);
                }

                function renderNameCollectionSuggestions() {
                    const list = document.getElementById('nameCollectionSuggestions');
                    const input = nameCollectionAddInput;
                    const value = input.value;
                    const start = Math.max(value.lastIndexOf('\n'), value.lastIndexOf(','), value.lastIndexOf(';')) + 1;
                    const fragment = value.slice(start);
                    const typed = fragment.trimStart();
                    const matches = typed && value.length === input.selectionStart && input.selectionStart === input.selectionEnd
                        ? participantNameCompletions(typed, allDictionarySearchNames(), referenceNameIndex, 5) : [];
                    list.replaceChildren();
                    list.hidden = !matches.length;
                    for (const name of matches) {
                        const button = document.createElement('button');
                        button.type = 'button';
                        button.className = 'secondary-button';
                        button.textContent = name;
                        button.addEventListener('click', function () {
                            input.value = value.slice(0, value.length - typed.length) + name + '\n';
                            input.focus();
                            input.setSelectionRange(input.value.length, input.value.length);
                            input.dispatchEvent(new Event('input', { bubbles: true }));
                        });
                        list.appendChild(button);
                    }
                }

                function bindNameCollectionControls() {
                    if (nameCollectionAddToggle) {
                        nameCollectionAddToggle.addEventListener('click', openNameCollectionAddModal);
                    }
                    if (nameCollectionOpenButton) {
                        nameCollectionOpenButton.addEventListener('click', openNameCollectionModal);
                    }
                    if (nameCollectionAddModalClose) {
                        nameCollectionAddModalClose.addEventListener('click', closeNameCollectionAddModal);
                    }
                    if (nameCollectionAddCancel) {
                        nameCollectionAddCancel.addEventListener('click', closeNameCollectionAddModal);
                    }
                    if (nameCollectionAddModal) {
                        nameCollectionAddModal.addEventListener('click', function (event) {
                            if (event.target === nameCollectionAddModal) {
                                closeNameCollectionAddModal();
                            }
                        });
                    }
                    if (nameCollectionAddForm) {
                        nameCollectionAddForm.addEventListener('submit', function (event) {
                            event.preventDefault();
                            if (addNamesToCollection(nameCollectionAddInput ? nameCollectionAddInput.value : '')) {
                                closeNameCollectionAddModal();
                            }
                        });
                    }
                    if (nameCollectionAddInput) {
                        filterParticipantNameInput(nameCollectionAddInput, true);
                        nameCollectionAddInput.addEventListener('input', updateNameCollectionDuplicateWarningFromInput);
                        nameCollectionAddInput.addEventListener('input', renderNameCollectionSuggestions);
                        nameCollectionAddInput.addEventListener('click', renderNameCollectionSuggestions);
                    }
                    if (nameCollectionModalClose) {
                        nameCollectionModalClose.addEventListener('click', closeNameCollectionModal);
                    }
                    if (nameCollectionModalAddButton) {
                        nameCollectionModalAddButton.addEventListener('click', openNameCollectionAddModal);
                    }
                    if (nameCollectionModal) {
                        nameCollectionModal.addEventListener('click', function (event) {
                            if (event.target === nameCollectionModal) {
                                closeNameCollectionModal();
                            }
                        });
                    }
                    if (nameCollectionModalSearch) {
                        nameCollectionModalSearch.addEventListener('input', function () {
                            nameCollectionPage = 0;
                            renderNameCollectionModal(true);
                        });
                    }
                    document.getElementById('nameCollectionOnlyPersonal').addEventListener('change', function () {
                        nameCollectionPage = 0;
                        renderNameCollectionModal(true);
                    });
                    document.getElementById('nameCollectionPrevious').addEventListener('click', function () {
                        nameCollectionPage -= 1;
                        renderNameCollectionModal(true);
                    });
                    document.getElementById('nameCollectionNext').addEventListener('click', function () {
                        nameCollectionPage += 1;
                        renderNameCollectionModal(true);
                    });
                    if (nameGlobalResults) {
                        nameGlobalResults.addEventListener('click', onNamesDashboardClick);
                        nameGlobalResults.addEventListener('keydown', onNamesResultKeydown);
                    }
                    if (nameCollectionModalList) {
                        nameCollectionModalList.addEventListener('click', onNamesDashboardClick);
                        nameCollectionModalList.addEventListener('keydown', onNamesResultKeydown);
                    }
                }

                function applyNames(entries, collection, preserveDirtyDrafts) {
                    if (!Array.isArray(entries)) {
                        return;
                    }

                    entries.forEach(function (entry) {
                        var input = respondentInputs.find(function (item) {
                            return item.dataset.index === String(entry.index);
                        });
                        if (!input) {
                            return;
                        }

                        var draftValue = input.value;
                        var keepDraft = !!preserveDirtyDrafts && isRespondentDirty(input);
                        var row = input.closest('.respondent-row');
                        if (row) {
                            row.dataset.default = String(entry.defaultName || '');
                            var resetButton = row.querySelector('.respondent-reset');
                            if (resetButton) {
                                resetButton.title = 'Сбросить к «' + String(entry.defaultName || '') + '»';
                            }
                        }
                        var savedValue = String(entry.name || entry.defaultName || '');
                        input.value = keepDraft ? draftValue : savedValue;
                        input.dataset.saved = savedValue.trim();
                        input.placeholder = String(entry.defaultName || '');
                        syncRespondentRow(input);
                    });
                    syncNameCollectionState(collection, preserveDirtyDrafts);
                }

                function applyNamesResult(data) {
                    if (!data) {
                        return;
                    }
                    if (Array.isArray(data.history)) {
                        renderNamesHistory(data.history);
                        return;
                    }
                    var syncOnly = !!data.syncOnly;
                    applyNames(data.names || [], data.collection, !data.ok || data.preserveDrafts !== false);
                    requestNamesHistory();
                    if (syncOnly) {
                        return;
                    }
                    if (Array.isArray(data.duplicates) && data.duplicates.length) {
                        renderNameDuplicateWarning(data.duplicates);
                    } else if (!nameCollectionAddModal || nameCollectionAddModal.classList.contains('is-hidden')) {
                        clearNameDuplicateWarning();
                    }
                    if (data.ok && nameCollectionAddModal && !nameCollectionAddModal.classList.contains('is-hidden')) {
                        closeNameCollectionAddModal();
                    }
                    setNamesMessage(data.message || '', !data.ok);
                }

                function requestNamesHistory() {
                    var history = document.getElementById('namesHistory');
                    if (history && history.open) {
                        chrome.webview.postMessage('names|history');
                    }
                }

                function renderNamesHistory(versions) {
                    var list = document.getElementById('namesHistoryList');
                    if (!list) {
                        return;
                    }
                    var focused = list.contains(document.activeElement) ? document.activeElement : null;
                    var nextFocus = null;
                    list.replaceChildren();
                    if (!versions.length) {
                        var empty = document.createElement('p');
                        empty.className = 'names-history-caption';
                        empty.textContent = 'Здесь появятся прежние назначения после первого изменения.';
                        list.appendChild(empty);
                        return;
                    }

                    var formatter = new Intl.DateTimeFormat('ru-RU', {dateStyle: 'short', timeStyle: 'medium'});
                    versions.forEach(function (version) {
                        var row = document.createElement('div');
                        row.className = 'names-history-row';
                        var description = document.createElement('div');
                        var file = document.createElement('strong');
                        file.textContent = version.fileName || 'Без привязки к файлу';
                        if (version.source && version.source !== version.fileName) {
                            file.title = version.source;
                        }
                        var time = document.createElement('time');
                        var date = new Date(version.time);
                        time.dateTime = date.toISOString();
                        time.textContent = formatter.format(date);
                        var names = document.createElement('span');
                        names.className = 'names-history-caption';
                        names.textContent = version.labels.join(' · ') || 'Имена по умолчанию';
                        description.append(file, time, names);
                        var actions = document.createElement('div');
                        actions.className = 'names-history-actions';
                        [['restoreVersion', 'Восстановить'], ['exportVersion', 'Экспорт']].forEach(function (action) {
                            var button = document.createElement('button');
                            button.type = 'button';
                            button.className = 'secondary-button';
                            button.dataset.historyAction = action[0];
                            button.dataset.version = version.id;
                            button.textContent = action[1];
                            button.setAttribute('aria-label', action[1] + ' · ' + file.textContent + ' · ' + time.textContent);
                            if (focused && focused.dataset.version === version.id && focused.dataset.historyAction === action[0]) {
                                nextFocus = button;
                            }
                            actions.appendChild(button);
                        });
                        row.append(description, actions);
                        list.appendChild(row);
                    });
                    if (nextFocus) {
                        nextFocus.focus({preventScroll: true});
                    }
                }

                function onNamesHistoryClick(event) {
                    var button = event.target.closest('button[data-history-action]');
                    if (!button) {
                        return;
                    }
                    function postAction() {
                        chrome.webview.postMessage('names|' + button.dataset.historyAction + '|' + button.dataset.version);
                    }
                    if (button.dataset.historyAction === 'restoreVersion') {
                        confirmPendingRespondentChanges(postAction);
                    } else {
                        postAction();
                    }
                }

                function onNamesActionClick(event) {
                    var button = event.currentTarget;
                    var action = button.dataset.action;

                    if (hasDirtyRespondentChanges()) {
                        confirmPendingRespondentChanges(function () {
                            button.click();
                        });
                        return;
                    }

                    function postAction() {
                        setNamesMessage('', false);
                        chrome.webview.postMessage('names|' + action);
                    }

                    if (action === 'resetAll') {
                        openConfirmModal({
                            title: 'Вернуть стандартные имена участников?',
                            subtitle: 'На карточках снова будут имена «Респондент 1» … «Респондент 12».',
                            message: 'Текущие назначения сохранятся в истории, а имена останутся в словаре.',
                            acceptText: 'Сбросить',
                            danger: true
                        }, postAction);
                        return;
                    }

                    if (action === 'import') {
                        openConfirmModal({
                            title: 'Импортировать участников из TXT?',
                            subtitle: 'Первые 12 строк задают имена по порядку клавиш. Пустые строки вернут стандартные имена.',
                            message: 'Назначенные имена попадут в личный словарь. Прежние назначения сохранятся в истории. Строки после двенадцатой пропускаются.',
                            acceptText: 'Выбрать файл',
                            danger: false
                        }, postAction);
                        return;
                    }

                    postAction();
                }

        )"
    }
}
