; Per-tab filters and navigation from the common dashboard search.
class DashboardScriptSectionSearch {
    static Part() {
        return "
        (
                var dashboardSearchSections = [
                    { id: 'jobPanel', rows: '.job-card', title: '.job-card-main h3', placeholder: 'Название или статус записи' },
                    { id: 'hotstringsPanel', rows: '.topic-row', title: '.topic-title', input: 'hotstringGlobalSearch' },
                    { id: 'namesPanel', rows: '.respondent-row', title: '.respondent-input', input: 'nameCollectionSearch' },
                    { id: 'mediaPanel', rows: '.media-tool-row', title: '.setting-title', placeholder: 'Операция с аудио или видео' },
                    { id: 'vscodePanel', rows: '.vscode-setting-row, .vscode-ignore-row', title: '.setting-title', input: 'vscodeSettingsSearch' },
                    { id: 'hotkeysPanel', rows: '.hotkey-row', title: 'h3', input: 'hotkeySearch' },
                    { id: 'dependenciesPanel', rows: '.dependency-row', title: '.setting-title', placeholder: 'Плеер, модель или другой компонент' },
                    { id: 'settingsPanel', rows: '.settings-row', title: '.setting-title', placeholder: 'Название или описание настройки', groups: '.vscode-settings-group' },
                    { id: 'quickStartPanel', guide: true, rows: '.quick-start-chapter', title: 'h2' },
                    { id: 'helpPanel', guide: true, rows: '.help-card', title: '.help-summary-title', placeholder: 'Поиск по шагам и подсказкам' },
                    { id: 'archivePanel', rows: '.archive-row', title: '.archive-title', placeholder: 'Название или описание категории' }
                ];
                var dashboardWorkSections = dashboardSearchSections.filter(section => !section.guide);
                var dashboardSearchRoot = document.getElementById('dashboardWideSearch');
                var dashboardSearchInput = document.getElementById('dashboardSearch');
                var dashboardSearchResults = document.getElementById('dashboardSearchResults');
                var dashboardSearchList = document.getElementById('dashboardSearchList');
                var dashboardSearchStatus = document.getElementById('dashboardSearchStatus');

                function normalizeDashboardSearch(value) {
                    return String(value || '').normalize('NFKC').toLowerCase().replace(/ё/g, 'е').replace(/\s+/g, ' ').trim();
                }

                function matchesDashboardSearch(value, query) {
                    var text = normalizeDashboardSearch(value);
                    return query.split(' ').every(function (word) { return text.includes(word); });
                }

                function sectionSearchInput(section) {
                    return document.getElementById(section.input || ('sectionSearch-' + section.id));
                }

                function sectionSearchGroupTitle(row) {
                    var group = row.closest('.vscode-settings-group, .hotkey-group');
                    var title = group && group.querySelector(':scope > summary, :scope > .hotkey-group-toggle');
                    return title ? title.textContent : '';
                }

                function sectionSearchRowTitle(section, row) {
                    var title = row.querySelector(section.title);
                    return title ? String(title.value || title.textContent).trim() : '';
                }

                function sectionSearchRowMatches(section, row, query) {
                    if (section.id === 'hotkeysPanel') {
                        return hotkeySearchMatches(row, query);
                    }
                    if (section.id === 'jobPanel') {
                        var state = row.dataset.cardKind === 'ready' ? ' Готово' : '';
                        return matchesDashboardSearch(row.querySelector('.job-card-main').textContent + state, query);
                    }
                    return matchesDashboardSearch(
                        sectionSearchRowTitle(section, row) + ' ' + sectionSearchGroupTitle(row) + ' ' + row.textContent,
                        query);
                }

                function filterDashboardSection(section) {
                    var panel = document.getElementById(section.id);
                    var field = sectionSearchInput(section);
                    var query = normalizeDashboardSearch(field.value);
                    var rows = Array.from(panel.querySelectorAll(section.rows));
                    if (section.id === 'jobPanel' || section.id === 'archivePanel') {
                        field.closest('.dashboard-section-toolbar').hidden = !query && rows.length < 2 && document.activeElement !== field;
                    }
                    var matches = rows.filter(function (row) {
                        var match = !query || sectionSearchRowMatches(section, row, query);
                        row.classList.toggle('is-dashboard-search-hidden', !match);
                        if (match && query && section.id === 'helpPanel') {
                            row.open = true;
                        }
                        return match;
                    });

                    if (section.groups) {
                        panel.querySelectorAll(section.groups).forEach(function (group) {
                            var hasMatch = matches.some(function (row) { return group.contains(row); });
                            group.classList.toggle('is-dashboard-search-hidden', !!query && !hasMatch);
                            if (query && hasMatch) {
                                group.open = true;
                            }
                        });
                    }
                    panel.querySelector('.dashboard-section-empty').classList.toggle('is-hidden', !query || matches.length > 0);
                    scheduleQuickActionsRefresh();
                }

                function refreshDashboardSearchPanel(panelId) {
                    var section = dashboardSearchSections.find(function (item) { return item.id === panelId; });
                    var field = section && sectionSearchInput(section);
                    if (field && section.placeholder && (field.value.trim() || panelId === 'jobPanel' || panelId === 'archivePanel')) {
                        filterDashboardSection(section);
                    }
                    if (document.activeElement === dashboardSearchInput && dashboardSearchInput.value.trim()) {
                        renderDashboardSearchResults();
                    }
                }

                function openDashboardSearchResult(section, target, value, highlight = true) {
                    showPanel(section.id, false, false, function () {
                        var input = sectionSearchInput(section);
                        if (input && (value != null || (target && input.value))) {
                            input.value = value || '';
                            input.dispatchEvent(new Event('input', { bubbles: true }));
                        }
                        if (target && target.isConnected) {
                            if (section.id === 'hotkeysPanel') {
                                setHotkeyGroupExpanded(target.closest('.hotkey-group'), true);
                            }
                            for (var group = target.closest('details'); group; group = group.parentElement.closest('details')) {
                                group.open = true;
                            }
                            target.classList.toggle('dashboard-search-target', highlight);
                            target.setAttribute('tabindex', '-1');
                            target.focus({ preventScroll: true });
                            target.scrollIntoView({ block: highlight ? 'center' : 'start' });
                        } else if (input && value != null) {
                            input.focus();
                            input.scrollIntoView({ block: 'center' });
                        } else {
                            focusPanel(section.id);
                        }
                    });
                }

                function dashboardSearchSectionResults(section, rawQuery, query) {
                    var panel = document.getElementById(section.id);
                    var tab = tabs.find(function (item) { return item.dataset.panel === section.id; });
                    var label = tab.querySelector('.tab-label').textContent.trim();
                    var matches = [];
                    if (matchesDashboardSearch(label, query)) {
                        matches.push({ title: label });
                    }
                    panel.querySelectorAll(section.rows).forEach(function (row) {
                        var title = sectionSearchRowTitle(section, row);
                        if (title && sectionSearchRowMatches(section, row, query)) {
                            matches.push({ title: title, target: row });
                        }
                    });
                    if (section.id === 'hotstringsPanel') {
                        searchHotstringEntries(rawQuery, 7).forEach(function (entry) {
                            matches.push({ title: entry.abbr + ' → ' + entry.replacement, value: entry.abbr });
                        });
                    } else if (section.id === 'namesPanel') {
                        allDictionarySearchNames().filter(function (name) {
                            return matchesDashboardSearch(name, query);
                        }).slice(0, 7).forEach(function (name) {
                            if (!matches.some(function (match) { return match.title === name; })) {
                                matches.push({ title: name, value: name });
                            }
                        });
                    }
                    return { label: label, matches: matches };
                }

                function renderDashboardSearchResults() {
                    var rawQuery = dashboardSearchInput.value.trim();
                    var query = normalizeDashboardSearch(rawQuery);
                    if (!query) {
                        closeDashboardSearchResults();
                        return;
                    }

                    var items = document.createDocumentFragment();
                    dashboardWorkSections.forEach(function (section) {
                        var results = dashboardSearchSectionResults(section, rawQuery, query);
                        var rows = sectionSearchInput(section) ? results.matches.slice(0, 6) : results.matches;
                        if (results.matches.length > rows.length) {
                            rows.push({ title: 'Другие совпадения', value: rawQuery });
                        }
                        rows.forEach(function (result) {
                            var li = document.createElement('li');
                            var button = document.createElement('button');
                            button.type = 'button';
                            button.className = 'secondary-button dashboard-search-result';
                            var title = document.createElement('span');
                            title.textContent = result.title.length > 120 ? result.title.slice(0, 119) + '…' : result.title;
                            var sectionLabel = document.createElement('small');
                            sectionLabel.textContent = results.label;
                            button.append(title, sectionLabel);
                            button.addEventListener('click', function () {
                                openDashboardSearchResult(section, result.target, result.value);
                            });
                            li.appendChild(button);
                            items.appendChild(li);
                        });
                    });
                    var hasResults = items.childElementCount > 0;
                    dashboardSearchList.replaceChildren(items);
                    dashboardSearchStatus.textContent = hasResults ? 'Совпадения по вкладкам' : 'Ничего не найдено.';
                    dashboardSearchStatus.classList.toggle('visually-hidden', hasResults);
                    dashboardSearchResults.hidden = false;
                }

                function closeDashboardSearchResults() {
                    dashboardSearchResults.hidden = true;
                }

                function handleDashboardSearchKeydown(event) {
                    if (dashboardSearchResults.hidden || event.isComposing) return;
                    if (event.key === 'Escape') {
                        event.preventDefault();
                        event.stopPropagation();
                        dashboardSearchInput.focus({ preventScroll: true });
                        closeDashboardSearchResults();
                        return;
                    }
                    var buttons = Array.from(dashboardSearchList.querySelectorAll('button'));
                    if (!buttons.length) return;
                    if (event.key === 'Enter' && event.target === dashboardSearchInput) {
                        event.preventDefault();
                        buttons[0].click();
                    } else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
                        event.preventDefault();
                        var index = buttons.indexOf(event.target);
                        var next = event.key === 'ArrowDown'
                            ? buttons[Math.min(index + 1, buttons.length - 1)]
                            : (index === -1 ? buttons[buttons.length - 1] : buttons[index - 1]);
                        (next || dashboardSearchInput).focus();
                    }
                }

                function handleDashboardSearchFocusout(event) {
                    var next = event.relatedTarget;
                    if (!dashboardSearchRoot.contains(next) && !dashboardSearchResults.contains(next)) {
                        closeDashboardSearchResults();
                    }
                }

                function initDashboardSectionSearch() {
                    dashboardSearchSections.forEach(function (section) {
                        if (!section.placeholder) {
                            return;
                        }
                        var panel = document.getElementById(section.id);
                        var id = 'sectionSearch-' + section.id;
                        var toolbar = document.createElement('div');
                        toolbar.className = 'dashboard-section-toolbar';
                        toolbar.innerHTML = '<label class="dashboard-search-field" data-quick-action="true" data-quick-action-key="s" data-quick-focus="#'
                            + id + '"><span class="visually-hidden">Поиск в этой вкладке</span><input id="' + id
                            + '" type="search" autocomplete="off" spellcheck="false" placeholder="' + escapeHtml(section.placeholder) + '"></label>';
                        var empty = document.createElement('p');
                        empty.className = 'settings-search-empty dashboard-section-empty is-hidden';
                        empty.setAttribute('role', 'status');
                        empty.textContent = 'Ничего не найдено.';
                        panel.querySelector('.page-header').after(toolbar, empty);
                        var input = sectionSearchInput(section);
                        input.addEventListener('input', function () { filterDashboardSection(section); });
                        if (section.id === 'jobPanel' || section.id === 'archivePanel') {
                            toolbar.hidden = panel.querySelectorAll(section.rows).length < 2;
                        }
                    });

                    document.addEventListener('click', function (event) {
                        var link = event.target.closest && event.target.closest('[data-help-panel]');
                        if (!link) return;
                        var panel = document.getElementById(link.dataset.helpPanel);
                        if (!panel) return;
                        event.preventDefault();
                        var target = link.dataset.helpTarget && document.getElementById(link.dataset.helpTarget);
                        var section = dashboardSearchSections.find(function (item) { return item.id === panel.id; });
                        if (target && section && panel.contains(target)) {
                            openDashboardSearchResult(section, target, undefined, false);
                        } else {
                            showPanel(panel.id, true);
                        }
                    });
                    dashboardSearchInput.addEventListener('input', function (event) {
                        if (!event.isComposing) renderDashboardSearchResults();
                    });
                    dashboardSearchInput.addEventListener('compositionend', renderDashboardSearchResults);
                    dashboardSearchInput.addEventListener('focus', renderDashboardSearchResults);
                    [dashboardSearchRoot, dashboardSearchResults].forEach(function (node) {
                        node.addEventListener('keydown', handleDashboardSearchKeydown);
                        node.addEventListener('focusout', handleDashboardSearchFocusout);
                    });
                }
        )"
    }
}
