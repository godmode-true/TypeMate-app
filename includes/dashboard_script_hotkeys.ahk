; Dashboard WebView script: hotkeys panel.
class DashboardScriptHotkeys {
    static Part() {
        return "
        (
                function hotkeyRowHtml(record) {
                    var binding = normalizeBinding(record.binding);
                    var defaultBinding = normalizeBinding(record.defaultBinding);
                    var customClass = record.isCustom ? ' is-custom' : '';
                    return ''
                        + '<article class="hotkey-row' + customClass + '" data-id="' + escapeHtml(record.id) + '" data-context="' + escapeHtml(record.context) + '" data-current="' + escapeHtml(binding) + '" data-default="' + escapeHtml(defaultBinding) + '">'
                        + '<div class="hotkey-info">'
                        + '<div class="hotkey-title-line">'
                        + '<h3>' + escapeHtml(record.title) + '</h3>'
                        + '<span class="hotkey-context">' + escapeHtml(record.contextName) + '</span>'
                        + '</div>'
                        + '<div class="hotkey-description">' + escapeHtml(record.description || '') + '</div>'
                        + '<div class="hotkey-default">По умолчанию: <kbd>' + escapeHtml(record.defaultDisplay || displayBinding(defaultBinding)) + '</kbd></div>'
                        + '</div>'
                        + '<div class="hotkey-controls">'
                        + '<button class="hotkey-capture" type="button"><kbd>' + escapeHtml(record.display || displayBinding(binding)) + '</kbd></button>'
                        + '<button class="hotkey-reset" type="button">Сбросить</button>'
                        + '</div>'
                        + '</article>';
                }

                function hotkeyGroupStartHtml(group, count, expanded) {
                    return ''
                        + '<section class="hotkey-group' + (expanded ? '' : ' is-collapsed') + '" data-group="' + escapeHtml(group) + '">'
                        + '<button class="hotkey-group-toggle" type="button" aria-expanded="' + (expanded ? 'true' : 'false') + '">'
                        + '<span class="hotkey-group-title">' + escapeHtml(group) + '</span>'
                        + '<span class="hotkey-group-meta"><span class="hotkey-group-count">' + count + '</span><span class="hotkey-group-icon" aria-hidden="true"></span></span>'
                        + '</button>'
                        + '<div class="hotkey-group-body"' + (expanded ? '' : ' hidden') + '>';
                }

                function setHotkeyGroupExpanded(group, expanded) {
                    if (!group) {
                        return;
                    }

                    var toggle = group.querySelector('.hotkey-group-toggle');
                    var body = group.querySelector('.hotkey-group-body');
                    var icon = group.querySelector('.hotkey-group-icon');

                    group.classList.toggle('is-collapsed', !expanded);
                    if (toggle) {
                        toggle.setAttribute('aria-expanded', expanded ? 'true' : 'false');
                    }
                    if (body) {
                        body.hidden = !expanded;
                    }
                    if (icon) {
                        icon.textContent = '';
                    }
                }

                function bindHotkeyGroup(group) {
                    if (!group || group.dataset.bound === '1') {
                        return;
                    }
                    group.dataset.bound = '1';

                    var toggle = group.querySelector('.hotkey-group-toggle');
                    if (!toggle) {
                        return;
                    }

                    toggle.addEventListener('click', function () {
                        setHotkeyGroupExpanded(group, toggle.getAttribute('aria-expanded') !== 'true');
                    });
                }

                function bindHotkeyGroups() {
                    hotkeyGroups = Array.prototype.slice.call(document.querySelectorAll('.hotkey-group'));
                    hotkeyGroups.forEach(bindHotkeyGroup);
                }

                function expandedHotkeyGroups() {
                    var expanded = {};
                    hotkeyGroups.forEach(function (group) {
                        var toggle = group.querySelector('.hotkey-group-toggle');
                        if (toggle && toggle.getAttribute('aria-expanded') === 'true') {
                            expanded[group.dataset.group || ''] = true;
                        }
                    });
                    return expanded;
                }

                function bindHotkeyRow(row) {
                    if (!row || row.dataset.bound === '1') {
                        return;
                    }
                    row.dataset.bound = '1';

                    var captureButton = row.querySelector('.hotkey-capture');
                    var resetButton = row.querySelector('.hotkey-reset');

                    if (captureButton) {
                        captureButton.addEventListener('click', function () {
                            startCapture(row);
                        });
                    }

                    if (resetButton) {
                        resetButton.addEventListener('click', function () {
                            row.classList.add('is-saving');
                            chrome.webview.postMessage('hotkey|reset|' + row.dataset.id);
                        });
                    }
                }

                function bindHotkeyRows() {
                    hotkeyRows = Array.prototype.slice.call(hotkeyList.querySelectorAll('.hotkey-row'));
                    hotkeyRows.forEach(bindHotkeyRow);
                    bindHotkeyGroups();
                }

                function renderHotkeys(records) {
                    if (!Array.isArray(records) || !hotkeyList) {
                        return false;
                    }

                    records = sortedHotkeyRecords(records);
                    var expandedGroups = expandedHotkeyGroups();
                    stopCapture(false);

                    var html = '';
                    var currentGroup = '';
                    var groupCounts = {};
                    records.forEach(function (record) {
                        var group = record.group || '';
                        groupCounts[group] = (groupCounts[group] || 0) + 1;
                    });

                    records.forEach(function (record) {
                        var group = record.group || '';
                        if (group !== currentGroup) {
                            if (currentGroup !== '') {
                                html += '</div></section>';
                            }
                            currentGroup = group;
                            html += hotkeyGroupStartHtml(group, groupCounts[group] || 0, !!expandedGroups[group]);
                        }
                        html += hotkeyRowHtml(record);
                    });

                    if (currentGroup !== '') {
                        html += '</div></section>';
                    }

                    hotkeyList.innerHTML = html;
                    bindHotkeyRows();
                    filterHotkeys();
                    scheduleSearchInputSuggestionsRefresh();
                    return true;
                }

                function sortedHotkeyRecords(records) {
                    return records.map(function (record, index) {
                        return { record: record, index: index };
                    }).sort(function (left, right) {
                        var leftGroup = String(left.record.group || '');
                        var rightGroup = String(right.record.group || '');
                        var groupCompare = leftGroup.localeCompare(rightGroup, 'ru');
                        if (groupCompare) {
                            return groupCompare;
                        }
                        var titleCompare = String(left.record.title || '').localeCompare(String(right.record.title || ''), 'ru');
                        return titleCompare || (left.index - right.index);
                    }).map(function (item) {
                        return item.record;
                    });
                }

                function clearHotkeyPreviewMatches() {
                    Array.prototype.slice.call(document.querySelectorAll('.hotkey-row.is-hotkey-match')).forEach(function (row) {
                        row.classList.remove('is-hotkey-match');
                    });
                    if (hotkeyPreviewChip) {
                        hotkeyPreviewChip.textContent = '';
                        hotkeyPreviewChip.classList.add('is-hidden');
                    }
                }

                function isHotkeysPanelActive() {
                    var panel = document.getElementById('hotkeysPanel');
                    return !!(panel && !panel.classList.contains('is-hidden'));
                }

                function updateHotkeyPreviewFromEvent(event) {
                    if (!isHotkeysPanelActive() || capturingRow || !hotkeyList) {
                        clearHotkeyPreviewMatches();
                        return;
                    }

                    var binding = bindingFromKeyboardEvent(event);
                    if (binding === 'cancel') {
                        clearHotkeyPreviewMatches();
                        return;
                    }

                    var prefix = modifierPrefix(event);
                    var query = String(binding || prefix || '').toLowerCase();
                    if (!query) {
                        clearHotkeyPreviewMatches();
                        return;
                    }

                    var matches = [];
                    hotkeyRows.forEach(function (row) {
                        var current = normalizeBinding(row.dataset.current || '').toLowerCase();
                        var matched = binding
                            ? current === query
                            : current.indexOf(query) === 0;
                        row.classList.toggle('is-hotkey-match', matched);
                        if (matched) {
                            matches.push(row);
                        }
                    });

                    if (hotkeyPreviewChip) {
                        if (!matches.length) {
                            hotkeyPreviewChip.textContent = displayBinding(binding || prefix) + ' — нет команды';
                            hotkeyPreviewChip.classList.remove('is-hidden');
                        } else {
                            hotkeyPreviewChip.textContent = displayBinding(binding || prefix) + ' · ' + matches.length;
                            hotkeyPreviewChip.classList.remove('is-hidden');
                        }
                    }

                    matches.forEach(function (row) {
                        var group = row.closest('.hotkey-group');
                        if (group) {
                            setHotkeyGroupExpanded(group, true);
                        }
                    });
                    if (matches[0] && matches[0].scrollIntoView) {
                        matches[0].scrollIntoView({ block: 'nearest', behavior: 'smooth' });
                    }
                }

                function updateHotkeyRow(row, binding, isCustom) {
                    binding = normalizeBinding(binding);
                    row.dataset.current = binding;
                    row.classList.toggle('is-custom', !!isCustom);
                    row.classList.remove('is-saving', 'is-capturing');
                    var value = row.querySelector('.hotkey-capture kbd');
                    if (value) {
                        value.textContent = displayBinding(binding);
                    }
                }

                function updateHotkeyStatus() {
                    var customCount = hotkeyRows.filter(function (row) {
                        return row.dataset.current !== row.dataset.default;
                    }).length;
                    hotkeyStatus.textContent = customCount
                        ? customCount + ' изменено из ' + hotkeyRows.length
                        : hotkeyRows.length + ' по умолчанию';
                }

                function findHotkeyConflict(sourceRow, binding) {
                    var normalized = normalizeBinding(binding).toLowerCase();
                    return hotkeyRows.find(function (row) {
                        return row !== sourceRow
                            && row.dataset.context === sourceRow.dataset.context
                            && normalizeBinding(row.dataset.current).toLowerCase() === normalized;
                    });
                }

                function startCapture(row) {
                    stopCapture(false);
                    capturingRow = row;
                    captureStartedAt = Date.now();
                    row.classList.add('is-capturing');
                    var value = row.querySelector('.hotkey-capture kbd');
                    if (value) {
                        value.textContent = 'Нажмите сочетание';
                    }
                    setHotkeyMessage('Esc отменяет ввод.', false);
                }

                function stopCapture(restore) {
                    if (!capturingRow) {
                        return;
                    }

                    var row = capturingRow;
                    capturingRow = null;
                    row.classList.remove('is-capturing');
                    if (restore) {
                        updateHotkeyRow(row, row.dataset.current, row.dataset.current !== row.dataset.default);
                    }
                }

                function submitCapturedBinding(binding) {
                    if (!capturingRow) {
                        return;
                    }

                    var row = capturingRow;
                    binding = normalizeBinding(binding);
                    stopCapture(false);

                    var conflict = findHotkeyConflict(row, binding);
                    if (conflict) {
                        updateHotkeyRow(row, row.dataset.current, row.dataset.current !== row.dataset.default);
                        var conflictTitle = conflict.querySelector('h3');
                        setHotkeyMessage('Конфликт с «' + (conflictTitle ? conflictTitle.textContent : 'другим действием') + '».', true);
                        return;
                    }

                    row.classList.add('is-saving');
                    chrome.webview.postMessage('hotkey|set|' + row.dataset.id + '|' + binding);
                }

                function modifierPrefix(event, includeShift) {
                    var prefix = '';
                    if (event.getModifierState && event.getModifierState('AltGraph')) {
                        prefix += '<^>!';
                    } else {
                        if (event.ctrlKey) {
                            prefix += '^';
                        }
                        if (event.altKey) {
                            prefix += '!';
                        }
                    }
                    if (includeShift && event.shiftKey) {
                        prefix += '+';
                    }
                    if (event.metaKey) {
                        prefix += '#';
                    }
                    return prefix;
                }

                function isAltGraphEvent(event) {
                    return !!(event.getModifierState && event.getModifierState('AltGraph'));
                }

                function keyNameFromEvent(event) {
                    var key = event.key;
                    if (key === ' ') {
                        return 'Space';
                    }
                    if (key === 'Escape') {
                        return 'Esc';
                    }
                    if (key === 'Backspace') {
                        return 'BackSpace';
                    }
                    if (key === 'ArrowLeft') {
                        return 'Left';
                    }
                    if (key === 'ArrowRight') {
                        return 'Right';
                    }
                    if (key === 'ArrowUp') {
                        return 'Up';
                    }
                    if (key === 'ArrowDown') {
                        return 'Down';
                    }
                    if (key === 'Delete') {
                        return 'Del';
                    }
                    if (key === 'Home') {
                        return 'Home';
                    }
                    if (key === 'End') {
                        return 'End';
                    }
                    if (key === 'PageUp') {
                        return 'PgUp';
                    }
                    if (key === 'PageDown') {
                        return 'PgDn';
                    }
                    if (key === 'Control') {
                        return event.code === 'ControlRight' ? 'RControl' : 'LControl';
                    }
                    if (key === 'Shift') {
                        return event.code === 'ShiftRight' ? 'RShift' : 'LShift';
                    }
                    if (key === 'Alt') {
                        return event.code === 'AltRight' ? 'RAlt' : 'LAlt';
                    }
                    if (/^F([1-9]|1[0-9]|2[0-4])$/.test(key)) {
                        return key;
                    }
                    if (event.code === 'Period') {
                        return 'vkBE';
                    }
                    if (event.code === 'Slash') {
                        return 'vkBF';
                    }
                    if (key.length === 1) {
                        return key.toUpperCase();
                    }
                    return key;
                }

                function bindingFromKeyboardEvent(event) {
                    if (event.key === 'Escape') {
                        return 'cancel';
                    }

                    var keyName = keyNameFromEvent(event);
                    var isModifierKey = keyName === 'LControl'
                        || keyName === 'RControl'
                        || keyName === 'LAlt'
                        || keyName === 'RAlt'
                        || keyName === 'LShift'
                        || keyName === 'RShift';
                    var hasOtherModifier = (keyName !== 'LControl' && keyName !== 'RControl' && event.ctrlKey)
                        || (keyName !== 'LAlt' && keyName !== 'RAlt' && event.altKey)
                        || (keyName !== 'LShift' && keyName !== 'RShift' && event.shiftKey)
                        || event.metaKey;

                    if (isModifierKey && (!hasOtherModifier || (keyName === 'RAlt' && isAltGraphEvent(event)))) {
                        return '';
                    }

                    var includeShift = keyName !== 'LShift' && keyName !== 'RShift';
                    var prefix = modifierPrefix(event, includeShift);
                    if (isModifierKey && prefix === '') {
                        return '';
                    }

                    return prefix + keyName;
                }

                function bindingFromMouseButton(event) {
                    var keyName = '';
                    if (event.button === 0) {
                        keyName = 'LButton';
                    } else if (event.button === 1) {
                        keyName = 'MButton';
                    } else if (event.button === 2) {
                        keyName = 'RButton';
                    }

                    if (!keyName) {
                        return '';
                    }

                    if (event.altKey && !event.ctrlKey && !event.shiftKey && !event.metaKey) {
                        return 'Alt & ' + keyName;
                    }

                    return modifierPrefix(event, true) + keyName;
                }

                function bindingFromWheelEvent(event) {
                    var keyName = event.deltaY < 0 ? 'WheelUp' : 'WheelDown';
                    if (event.altKey && !event.ctrlKey && !event.shiftKey && !event.metaKey) {
                        return 'Alt & ' + keyName;
                    }
                    return modifierPrefix(event, true) + keyName;
                }

                function compactHotkeySearch(value) {
                    return normalizeDashboardSearch(value)
                        .replace(/пробел|spacebar/g, 'space')
                        .replace(/правый\s*shift|rshift/g, 'rightshift')
                        .replace(/стрелка\s+влево|arrowleft|←/g, 'left')
                        .replace(/стрелка\s+вправо|arrowright|→/g, 'right')
                        .replace(/[+\s]/g, '');
                }

                function hotkeySearchMatches(row, query) {
                    var binding = compactHotkeySearch(query);
                    var keyMatch = !!binding && Array.from(row.querySelectorAll('kbd')).some(function (key) {
                        return compactHotkeySearch(key.textContent).includes(binding);
                    });
                    var text = sectionSearchGroupTitle(row) + ' ' + row.textContent
                        + ' ' + (row.dataset.current || '') + ' ' + (row.dataset.default || '');
                    if (query.includes('+')) {
                        return keyMatch || normalizeDashboardSearch(text).includes(query);
                    }
                    return keyMatch || matchesDashboardSearch(text, query);
                }

                function filterHotkeys() {
                    if (!hotkeySearch) {
                        return;
                    }
                    var query = normalizeDashboardSearch(hotkeySearch.value);
                    var anyVisible = false;
                    document.querySelectorAll('#hotkeysPanel .hotkey-row').forEach(function (row) {
                        var hidden = !!query && !hotkeySearchMatches(row, query);
                        row.classList.toggle('is-hidden', hidden);
                        if (!hidden) {
                            anyVisible = true;
                        }
                    });
                    hotkeyGroups.forEach(function (group) {
                        var visibleRows = Array.prototype.slice.call(group.querySelectorAll('.hotkey-row')).some(function (row) {
                            return !row.classList.contains('is-hidden');
                        });
                        group.classList.toggle('is-hidden', !visibleRows);
                        if (query !== '' && visibleRows) {
                            setHotkeyGroupExpanded(group, true);
                        }
                    });
                    if (hotkeySearchEmpty) {
                        hotkeySearchEmpty.classList.toggle('is-hidden', query === '' || anyVisible);
                    }
                    scheduleQuickActionsRefresh();
                    refreshDashboardSearchPanel('hotkeysPanel');
                }

                function filterVSCodeSettings() {
                    if (!vscodeSettingsSearch) {
                        return;
                    }
                    var query = normalizeDashboardSearch(vscodeSettingsSearch.value);
                    var anyVisible = false;
                    var rows = Array.prototype.slice.call(document.querySelectorAll('#vscodeSettingsList .vscode-setting-row, #vscodeSettingsList .vscode-ignore-row'));
                    rows.forEach(function (row) {
                        var hidden = !!query && !matchesDashboardSearch(sectionSearchGroupTitle(row) + ' ' + row.textContent, query);
                        row.classList.toggle('is-hidden', hidden);
                        if (!hidden) {
                            anyVisible = true;
                        }
                    });
                    Array.prototype.slice.call(document.querySelectorAll('#vscodeSettingsList .vscode-settings-group')).forEach(function (group) {
                        var groupRows = Array.from(group.querySelectorAll('.vscode-setting-row, .vscode-ignore-row'));
                        var visible = groupRows.length ? groupRows.some(function (row) {
                            return !row.classList.contains('is-hidden');
                        }) : !query || matchesDashboardSearch(sectionSearchGroupTitle(group), query);
                        group.classList.toggle('is-hidden', !visible);
                        if (visible) {
                            anyVisible = true;
                        }
                        if (query && visible) {
                            group.open = true;
                        }
                    });
                    if (vscodeSettingsEmpty) {
                        vscodeSettingsEmpty.classList.toggle('is-hidden', query === '' || anyVisible);
                    }
                }

        )"
    }
}
