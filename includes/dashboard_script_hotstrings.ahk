; Dashboard WebView script: hotstrings and archive panels.
class DashboardScriptHotstrings {
    static Part() {
        return "
        (
                function isHotstringGlobalModalOpen() {
                    return !!(hotstringGlobalModal
                        && !hotstringGlobalModal.classList.contains('is-hidden')
                        && hotstringGlobalForm
                        && !hotstringGlobalForm.classList.contains('is-hidden'));
                }

                function isHotstringCategoryModalOpen() {
                    return !!(hotstringModal && !hotstringModal.classList.contains('is-hidden'));
                }

                function isCategoryModalOpen() {
                    return !!(categoryModal && !categoryModal.classList.contains('is-hidden'));
                }

                function clearDashboardMessage(element) {
                    setDashboardMessage(element, '', false, { skipAutoClear: true });
                }

                function setHotstringGlobalMessage(text, isError, temporary) {
                    var options = {
                        temporary: temporary,
                        force: !!text
                    };
                    var useModalMessage = isHotstringGlobalModalOpen() && hotstringGlobalModalMessage;

                    if (useModalMessage) {
                        setDashboardMessage(hotstringGlobalModalMessage, text, isError, options);
                        if (text) {
                            clearDashboardMessage(hotstringGlobalMessage);
                        }
                        return;
                    }

                    if (hotstringGlobalModalMessage && hotstringGlobalModalMessage.textContent) {
                        clearDashboardMessage(hotstringGlobalModalMessage);
                    }
                    setDashboardMessage(hotstringGlobalMessage, text, isError, options);
                }

                function setArchiveMessage(text, isError, temporary) {
                    setDashboardMessage(archiveMessage, text, isError);
                }

                function isHotstringsFeatureEnabled() {
                    return !!hotstringsFeatureEnabled;
                }

                function hotstringsDisabledMessage() {
                    return 'Раздел «Сокращения» выключен.';
                }

                function hotstringsFeatureAnnounceMessage(enabled) {
                    return enabled ? 'Сокращения включены.' : hotstringsDisabledMessage();
                }

                function parseHotstringOptions(options) {
                    options = String(options || '').replace(/\s/g, '').toUpperCase();
                    var state = { flags: {}, caseMode: '', sendMode: '' };
                    var index = 0;

                    while (index < options.length) {
                        var token2 = options.substr(index, 2);
                        if (token2 === 'C1') {
                            state.caseMode = 'C1';
                            index += 2;
                            continue;
                        }
                        if (token2 === 'B0') {
                            state.flags.B0 = true;
                            index += 2;
                            continue;
                        }

                        var token = options.charAt(index);
                        if (token === '*') {
                            state.flags['*'] = true;
                        } else if (token === '?') {
                            state.flags['?'] = true;
                        } else if (token === 'O') {
                            state.flags.O = true;
                        } else if (token === 'Z') {
                            state.flags.Z = true;
                        } else if (token === 'C') {
                            state.caseMode = 'C';
                        } else if (token === 'R') {
                            state.sendMode = 'R';
                        } else if (token === 'T') {
                            state.sendMode = 'T';
                        } else {
                            break;
                        }
                        index += 1;
                    }

                    return state;
                }

                function buildHotstringOptions(state) {
                    state = state || { flags: {}, caseMode: '', sendMode: '' };
                    var value = state.caseMode || '';
                    if (state.flags['*']) {
                        value += '*';
                    }
                    if (state.flags['?']) {
                        value += '?';
                    }
                    if (state.flags.B0) {
                        value += 'B0';
                    }
                    if (state.flags.O) {
                        value += 'O';
                    }
                    value += state.sendMode || '';
                    if (state.flags.Z) {
                        value += 'Z';
                    }
                    return value;
                }

                function hotstringOptionsValueIsStandard(value) {
                    return !String(value || '').replace(/\s/g, '');
                }

                function hotstringOptionsStateFromPanel(panel) {
                    var state = { flags: {}, caseMode: '', sendMode: '' };
                    if (!panel || !panel.querySelectorAll) {
                        return state;
                    }

                    Array.prototype.slice.call(panel.querySelectorAll('.hotstring-option')).forEach(function (button) {
                        var kind = button.dataset.hotstringOptionKind || '';
                        var key = button.dataset.hotstringOptionKey || '';
                        var active = button.classList.contains('is-active');

                        if (kind === 'standard') {
                            return;
                        }
                        if (!active) {
                            return;
                        }
                        if (kind === 'case') {
                            state.caseMode = key;
                        } else if (kind === 'send') {
                            state.sendMode = key;
                        } else if (kind === 'flag' && key) {
                            state.flags[key] = true;
                        }
                    });

                    return state;
                }

                function setHotstringOptionButton(button, active) {
                    if (!button) {
                        return;
                    }
                    button.classList.toggle('is-active', !!active);
                    button.setAttribute('aria-pressed', active ? 'true' : 'false');
                }

                function syncStandardOptionButton(panel) {
                    if (!panel) {
                        return;
                    }
                    var standardButton = panel.querySelector('.hotstring-option[data-hotstring-option-kind=standard]');
                    if (!standardButton) {
                        return;
                    }
                    var value = panel.dataset.hotstringOptionsValue;
                    if (value === undefined) {
                        return;
                    }
                    setHotstringOptionButton(standardButton, hotstringOptionsValueIsStandard(value));
                }

                function hotstringOptionsValueElement(panel) {
                    if (!panel) {
                        return null;
                    }
                    var inputId = panel.dataset.hotstringOptionsInput || '';
                    if (inputId) {
                        return document.getElementById(inputId);
                    }
                    return panel.querySelector('input[name=options]');
                }

                function hotstringOptionsPanelForInput(input) {
                    if (!input || !input.id) {
                        return null;
                    }
                    return document.querySelector('.hotstring-options-panel[data-hotstring-options-input="' + input.id + '"]')
                        || (input.closest ? input.closest('.hotstring-options-panel') : null);
                }

                function setHotstringOptionsPanel(panel, options, disabled) {
                    if (!panel) {
                        return '';
                    }

                    var state = parseHotstringOptions(options);
                    Array.prototype.slice.call(panel.querySelectorAll('.hotstring-option')).forEach(function (button) {
                        var kind = button.dataset.hotstringOptionKind || '';
                        var key = button.dataset.hotstringOptionKey || '';
                        var active = false;
                        if (kind === 'standard') {
                            active = hotstringOptionsValueIsStandard(options);
                        } else if (kind === 'case') {
                            active = state.caseMode === key;
                        } else if (kind === 'send') {
                            active = state.sendMode === key;
                        } else if (kind === 'flag') {
                            active = !!state.flags[key];
                        }
                        setHotstringOptionButton(button, active);
                        button.disabled = !!disabled;
                    });
                    return syncHotstringOptionsFromPanel(panel);
                }

                function syncHotstringOptionsFromPanel(panel) {
                    var value = buildHotstringOptions(hotstringOptionsStateFromPanel(panel));
                    panel.dataset.hotstringOptionsValue = value;
                    var input = hotstringOptionsValueElement(panel);
                    if (input) {
                        input.value = value;
                    }
                    syncStandardOptionButton(panel);
                    updateHotstringOptionsPanelSummary(panel);
                    var details = panel.querySelector('.hotstring-settings-group--advanced');
                    if (details) {
                        details.open = !hotstringOptionsValueIsStandard(value);
                    }
                    return value;
                }

                function hotstringOptionButtonHtml(def, disabled) {
                    var disabledAttr = disabled ? ' disabled' : '';
                    var hint = def.hint ? def.hint + '. ' : '';
                    var classes = 'hotstring-option' + (def.kind === 'standard' ? ' hotstring-option--standard' : '');
                    var labelHtml = def.code
                        ? '<span class="hotstring-option-label"><code class="hotstring-option-code">' + escapeHtml(def.code) + '</code> ' + escapeHtml(def.label) + '</span>'
                        : '<span class="hotstring-option-label">' + escapeHtml(def.label) + '</span>';
                    var switchHtml = def.kind === 'standard'
                        ? '<span class="hotstring-option-marker" aria-hidden="true"></span>'
                        : '<span class="feature-switch hotstring-option-switch" aria-hidden="true"><span class="feature-switch-track"><span class="feature-switch-thumb"></span></span></span>';
                    return '<button class="' + classes + '" type="button" data-hotstring-option-kind="' + escapeHtml(def.kind) + '" data-hotstring-option-key="' + escapeHtml(def.key) + '" aria-pressed="false" title="' + escapeHtml(hint + (def.title || '')) + '"' + disabledAttr + '><span class="hotstring-option-copy">' + labelHtml + (def.hint ? '<span class="hotstring-option-hint">' + escapeHtml(def.hint) + '</span>' : '') + '</span>' + switchHtml + '</button>';
                }

                function hotstringOptionsPanelInnerHtml(disabled) {
                    return (hotstringOptionToggleGroups || []).map(function (section) {
                        var buttons = (section.items || []).map(function (def) {
                            return hotstringOptionButtonHtml(def, disabled);
                        }).join('');
                        if (section.collapsible) {
                            return '<details class="hotstring-settings-group hotstring-settings-group--advanced">'
                                + '<summary class="hotstring-settings-group-label">'
                                + '<span class="hotstring-settings-group-title">' + escapeHtml(section.label) + '</span>'
                                + '<span class="hotstring-settings-group-value is-default" data-hotstring-options-summary>Стандартный</span>'
                                + '</summary>'
                                + '<div class="hotstring-settings-group-list">' + buttons + '</div>'
                                + '</details>';
                        }
                        var labelHtml = section.label
                            ? '<div class="hotstring-settings-group-label">' + escapeHtml(section.label) + '</div>'
                            : '';
                        return '<div class="hotstring-settings-group' + (section.label ? '' : ' hotstring-settings-group--flat') + '">'
                            + labelHtml
                            + '<div class="hotstring-settings-group-list">' + buttons + '</div>'
                            + '</div>';
                    }).join('');
                }

                function hotstringOptionsHelpLines(options) {
                    var state = parseHotstringOptions(options);
                    var lines = [];
                    if (state.flags['*']) {
                        lines.push('Мгновенный: сработает сразу после последней буквы — завершающий символ не нужен.');
                    } else {
                        lines.push('Стандартный: сработает после пробела, Enter или знака препинания.');
                    }
                    if (state.flags['?']) {
                        lines.push('Сработает внутри слова, если перед сокращением стоит буква или цифра.');
                    }
                    if (state.flags.B0) {
                        lines.push('Сокращение не стирается — замена добавляется после него.');
                    }
                    if (state.caseMode === 'C') {
                        lines.push('Сокращение сработает только при точном совпадении регистра с записью.');
                    } else {
                        lines.push('Регистр замены подстраивается под то, как набрано сокращение.');
                    }
                    if (state.flags.O && !state.flags['*']) {
                        lines.push('Пробел или Enter запустит замену, но сам не попадёт в документ.');
                    }
                    return lines;
                }

                function hotstringOptionsSummaryText(options) {
                    return hotstringOptionsHelpLines(options).join(' ');
                }

                function hotstringOptionsModeLabel(options) {
                    var state = parseHotstringOptions(options);
                    var modifiers = [];
                    if (state.flags['?']) {
                        modifiers.push('внутри слова');
                    }
                    if (state.flags.B0) {
                        modifiers.push('без стирания');
                    }
                    if (state.caseMode === 'C') {
                        modifiers.push('точный регистр');
                    } else if (state.caseMode === 'C1') {
                        modifiers.push('регистр результата');
                    }
                    if (state.flags.O) {
                        modifiers.push('без символа после');
                    }
                    if (state.sendMode === 'R') {
                        modifiers.push('как есть');
                    } else if (state.sendMode === 'T') {
                        modifiers.push('обычный текст');
                    }
                    if (state.flags.Z) {
                        modifiers.push('сброс');
                    }

                    if (state.flags['*']) {
                        if (!modifiers.length) {
                            return 'Мгновенный';
                        }
                        return 'Мгновенный · ' + modifiers.join(' · ');
                    }
                    if (!modifiers.length) {
                        return 'Стандартный';
                    }
                    if (modifiers.length === 1) {
                        return modifiers[0].charAt(0).toUpperCase() + modifiers[0].slice(1);
                    }
                    return 'Стандартный · ' + modifiers.join(' · ');
                }

                function updateHotstringOptionsPanelSummary(panel) {
                    if (!panel) {
                        return;
                    }
                    var summaryEl = panel.querySelector('[data-hotstring-options-summary]');
                    if (!summaryEl) {
                        return;
                    }
                    var value = panel.dataset.hotstringOptionsValue || '';
                    var label = hotstringOptionsModeLabel(value);
                    summaryEl.textContent = label;
                    summaryEl.title = hotstringOptionsSummaryText(value);
                    summaryEl.classList.toggle('is-default', hotstringOptionsValueIsStandard(value));
                }

                function hotstringDemoSummaryText(options, abbr, replacement) {
                    var abbrs = hotstringDemoAbbrList(abbr);
                    replacement = String(replacement || '').trim();
                    var state = parseHotstringOptions(options);
                    var parts = [];

                    if (abbrs.length && replacement) {
                        parts.push(abbrs.map(function (item) {
                            return '«' + item + '»';
                        }).join(', ') + ' → «' + replacement + '»');
                    }

                    if (state.flags['*']) {
                        parts.push('мгновенный');
                    } else {
                        parts.push('стандартный');
                    }
                    if (state.flags['?']) {
                        parts.push('внутри слова');
                    }
                    if (state.flags.B0) {
                        parts.push('без стирания');
                    }
                    if (state.caseMode === 'C') {
                        parts.push('точный регистр');
                    } else if (!state.flags['*'] && !state.flags['?'] && !state.flags.B0 && !state.flags.O) {
                        parts.push('подстройка регистра');
                    }
                    if (state.flags.O && !state.flags['*']) {
                        parts.push('без символа после');
                    }

                    return parts.join(' · ');
                }

                function updateHotstringDemoSummary(summaryEl, options, abbr, replacement) {
                    if (!summaryEl) {
                        return;
                    }
                    var text = hotstringDemoSummaryText(options, abbr, replacement);
                    summaryEl.textContent = text;
                    summaryEl.classList.toggle('is-empty', !text);
                }

                function hotstringConformReplacement(typedAbbr, replacement) {
                    replacement = String(replacement || '');
                    typedAbbr = String(typedAbbr || '');
                    if (!typedAbbr || !replacement) {
                        return replacement;
                    }
                    if (typedAbbr === typedAbbr.toUpperCase() && typedAbbr !== typedAbbr.toLowerCase()) {
                        return replacement.toUpperCase();
                    }
                    if (typedAbbr.charAt(0) === typedAbbr.charAt(0).toUpperCase()
                        && typedAbbr.slice(1) === typedAbbr.slice(1).toLowerCase()) {
                        var lower = replacement.toLowerCase();
                        return lower.charAt(0).toUpperCase() + lower.slice(1);
                    }
                    return replacement.toLowerCase();
                }

                function hotstringDemoFillerPrefix(abbr, replacement) {
                    abbr = String(abbr || '').trim();
                    replacement = String(replacement || '').trim();
                    var minLen = Math.max(3, Math.min(5, abbr.length + 2));
                    if (replacement.length > abbr.length + 2) {
                        var sliceLen = Math.min(minLen, replacement.length - abbr.length);
                        if (sliceLen >= 3) {
                            return replacement.slice(0, sliceLen);
                        }
                    }
                    return 'слов'.slice(0, minLen);
                }

                function hotstringDemoWrongAbbr(abbr) {
                    abbr = String(abbr || '').trim();
                    if (!abbr) {
                        return abbr;
                    }
                    if (abbr === abbr.toLowerCase()) {
                        return abbr.charAt(0).toUpperCase() + abbr.slice(1);
                    }
                    return abbr.toLowerCase();
                }

                function hotstringDemoPhaseOutcome(phase, replacement) {
                    replacement = String(replacement || '');
                    if (phase.fail) {
                        return String(phase.prefixBefore || '') + String(phase.abbrTyped || '') + String(phase.triggerChar || '');
                    }
                    var rep = replacement;
                    if (phase.conform) {
                        rep = hotstringConformReplacement(phase.abbrTyped, replacement);
                    }
                    if (phase.insideWord) {
                        return String(phase.prefixBefore || '') + rep + String(phase.suffixAfter || '');
                    }
                    if (phase.keepAbbr) {
                        return String(phase.abbrTyped || '') + rep + String(phase.suffixAfter || '');
                    }
                    return rep + String(phase.suffixAfter || '');
                }

                function hotstringDemoBuildPlan(options, abbr, replacement, focusKey) {
                    abbr = String(abbr || '').trim();
                    replacement = String(replacement || '').trim();
                    var state = parseHotstringOptions(options);
                    var highlight = String(focusKey || '');
                    if (!highlight) {
                        if (state.flags['*']) {
                            highlight = '*';
                        } else if (state.flags['?']) {
                            highlight = '?';
                        } else if (state.flags.B0) {
                            highlight = 'B0';
                        } else if (state.caseMode === 'C') {
                            highlight = 'C';
                        } else if (state.flags.O) {
                            highlight = 'O';
                        } else {
                            highlight = 'standard';
                        }
                    }

                    var immediate = !!state.flags['*'];
                    var omitBoundary = !!state.flags.O && !immediate;
                    var insideWord = !!state.flags['?'];
                    var keepAbbr = !!state.flags.B0;
                    var caseExact = state.caseMode === 'C';
                    var triggerChar = immediate ? '' : ' ';
                    var suffixAfter = (!immediate && !omitBoundary) ? ' ' : '';
                    var phases = [];

                    function pushPhase(abbrTyped, fail) {
                        phases.push({
                            prefixBefore: insideWord ? hotstringDemoFillerPrefix(abbr, replacement) : '',
                            abbrTyped: abbrTyped,
                            triggerChar: fail ? triggerChar : triggerChar,
                            suffixAfter: fail ? '' : suffixAfter,
                            immediate: immediate,
                            omitBoundary: omitBoundary,
                            insideWord: insideWord,
                            keepAbbr: keepAbbr,
                            conform: !caseExact,
                            fail: !!fail,
                            highlight: highlight
                        });
                    }

                    if (caseExact && (highlight === 'C' || !focusKey)) {
                        pushPhase(hotstringDemoWrongAbbr(abbr), true);
                        pushPhase(abbr, false);
                    } else {
                        pushPhase(abbr, false);
                    }

                    return {
                        abbr: abbr,
                        replacement: replacement,
                        phases: phases,
                        hint: hotstringPreviewHintForUser(options, abbr, highlight)
                    };
                }

                function hotstringDemoIdleMessage(abbr, replacement) {
                    var abbrs = hotstringDemoAbbrList(abbr);
                    replacement = String(replacement || '').trim();
                    if (!abbrs.length && !replacement) {
                        return 'Заполните сокращение и текст замены';
                    }
                    if (!abbrs.length) {
                        return 'Укажите сокращение';
                    }
                    if (!replacement) {
                        return 'Укажите текст замены';
                    }
                    return '';
                }

                function hotstringPreviewHintForUser(options, abbr, focusKey) {
                    var state = parseHotstringOptions(options);
                    var notes = [];
                    focusKey = String(focusKey || '');

                    function pushNote(key, text) {
                        notes.push({ key: key, text: text });
                    }

                    if (focusKey === 'standard' || (!focusKey && hotstringOptionsValueIsStandard(options))) {
                        pushNote('standard', 'Стандартный: завершите набор пробелом или Enter · регистр подстраивается под набор');
                    }
                    if (state.flags['*']) {
                        pushNote('*', 'Мгновенный: сработает сразу после последней буквы');
                    }
                    if (state.flags['?']) {
                        pushNote('?', 'Можно набрать внутри другого слова');
                    }
                    if (state.flags.B0) {
                        pushNote('B0', 'Сокращение останется в тексте');
                    }
                    if (state.caseMode === 'C') {
                        abbr = String(abbr || '').trim();
                        pushNote('C', '«' + hotstringDemoWrongAbbr(abbr) + '» не сработает — нужен «' + abbr + '»');
                    } else if (!state.flags['*'] && !state.flags.O && !state.flags['?'] && !state.flags.B0
                        && focusKey !== 'standard' && !( !focusKey && hotstringOptionsValueIsStandard(options))) {
                        pushNote('conform', 'Регистр замены подстраивается под набор');
                    }
                    if (state.flags.O && !state.flags['*']) {
                        pushNote('O', 'Пробел не попадёт в текст');
                    }

                    if (focusKey && focusKey !== 'standard') {
                        notes.sort(function (a, b) {
                            if (a.key === focusKey) {
                                return -1;
                            }
                            if (b.key === focusKey) {
                                return 1;
                            }
                            return 0;
                        });
                    }

                    return notes.slice(0, 3).map(function (note) {
                        return note.text;
                    }).join(' · ');
                }

                function ensureHotstringDemoState(demoEl) {
                    var state = hotstringDemoState.get(demoEl);
                    if (!state) {
                        state = { generation: 0, timers: [] };
                        hotstringDemoState.set(demoEl, state);
                    }
                    return state;
                }

                function scheduleHotstringDemoTimer(demoEl, generation, fn, delay) {
                    var state = ensureHotstringDemoState(demoEl);
                    var timerId = setTimeout(function () {
                        if (state.generation !== generation) {
                            return;
                        }
                        fn();
                    }, delay);
                    state.timers.push(timerId);
                }

                function hotstringPreviewFrameHtml(lineInnerHtml) {
                    return '<div class="hotstring-demo-frame"><div class="hotstring-demo-line">' + (lineInnerHtml || '') + '</div><div class="hotstring-demo-status is-placeholder"></div></div>';
                }

                function hotstringDemoTypingHtml(prefixBefore, abbrTyped) {
                    var html = '<span class="hotstring-demo-line-inner hotstring-demo-pair">';
                    if (prefixBefore) {
                        html += '<span class="hotstring-demo-prefix">' + escapeHtml(prefixBefore) + '</span>';
                    }
                    html += '<span class="hotstring-demo-abbr">' + escapeHtml(abbrTyped) + '</span>';
                    html += '<span class="hotstring-demo-cursor" aria-hidden="true"></span>';
                    html += '</span>';
                    return html;
                }

                function hotstringDemoRevealHtml(phase, replacement, stage) {
                    var html = '<span class="hotstring-demo-line-inner hotstring-demo-pair">';
                    var prefix = String(phase.prefixBefore || '');
                    var abbr = String(phase.abbrTyped || '');
                    if (prefix) {
                        html += '<span class="hotstring-demo-prefix">' + escapeHtml(prefix) + '</span>';
                    }
                    html += '<span class="hotstring-demo-abbr">' + escapeHtml(abbr) + '</span>';
                    if (!phase.fail && stage >= 1) {
                        html += '<span class="hotstring-demo-arrow" aria-hidden="true">→</span>';
                    }
                    if (!phase.fail && stage >= 2) {
                        html += '<span class="hotstring-demo-outcome">' + escapeHtml(hotstringDemoPhaseOutcome(phase, replacement)) + '</span>';
                    }
                    html += '</span>';
                    return html;
                }

                function hotstringDemoLineHtml(prefixBefore, abbrTyped, triggerChar, cursorVisible, outcomeText, phase) {
                    var html = '<span class="hotstring-demo-line-inner">';
                    if (prefixBefore) {
                        html += '<span class="hotstring-demo-prefix">' + escapeHtml(prefixBefore) + '</span>';
                    }
                    if (outcomeText != null) {
                        html += '<span class="hotstring-demo-outcome">' + escapeHtml(outcomeText) + '</span>';
                    } else {
                        html += '<span class="hotstring-demo-abbr">' + escapeHtml(abbrTyped) + '</span>';
                        if (triggerChar) {
                            html += '<span class="hotstring-demo-trigger">' + escapeHtml(triggerChar) + '</span>';
                        }
                        if (cursorVisible) {
                            html += '<span class="hotstring-demo-cursor" aria-hidden="true"></span>';
                        }
                    }
                    html += '</span>';
                    return html;
                }

                function runHotstringPreviewAnimation(demoEl, noteEl, options, abbr, replacement, generation) {
                    var state = ensureHotstringDemoState(demoEl);
                    var abbrs = hotstringDemoAbbrList(abbr);
                    if (!abbrs.length) {
                        return;
                    }

                    var plans = abbrs.map(function (item) {
                        return hotstringDemoBuildPlan(options, item, replacement, lastHotstringDemoFocusKey);
                    });
                    var linesEl = demoEl.querySelector('.hotstring-demo-lines');
                    var lineEls = linesEl
                        ? Array.prototype.slice.call(linesEl.querySelectorAll('.hotstring-demo-line'))
                        : Array.prototype.slice.call(demoEl.querySelectorAll('.hotstring-demo-line'));
                    var statusEl = demoEl.querySelector('.hotstring-demo-status');
                    if (!lineEls.length || !statusEl) {
                        return;
                    }

                    var multiLine = abbrs.length > 1;
                    var abbrIndex = 0;
                    var phaseIndex = 0;

                    function finishCycle() {
                        scheduleHotstringDemoTimer(demoEl, generation, function () {
                            abbrIndex = 0;
                            phaseIndex = 0;
                            runAbbr();
                        }, 1400);
                    }

                    function runAbbr() {
                        if (state.generation !== generation) {
                            return;
                        }
                        if (abbrIndex >= plans.length) {
                            finishCycle();
                            return;
                        }
                        phaseIndex = 0;
                        if (multiLine) {
                            hotstringDemoRefreshSiblingLines(lineEls, plans, replacement, abbrIndex, true);
                        }
                        runPhase();
                    }

                    function runPhase() {
                        if (state.generation !== generation) {
                            return;
                        }

                        var plan = plans[abbrIndex];
                        var lineEl = lineEls[abbrIndex];
                        if (!plan || !lineEl) {
                            abbrIndex += 1;
                            runAbbr();
                            return;
                        }
                        if (phaseIndex >= plan.phases.length) {
                            abbrIndex += 1;
                            runAbbr();
                            return;
                        }

                        var phase = plan.phases[phaseIndex];
                        statusEl.textContent = phase.fail ? 'Не сработало — нужен точный регистр' : '';
                        statusEl.className = 'hotstring-demo-status' + (phase.fail ? ' is-fail' : ' is-placeholder');

                        var typed = '';
                        var full = String(phase.abbrTyped || '');
                        var prefix = String(phase.prefixBefore || '');
                        var step = 0;

                        function typeStep() {
                            if (state.generation !== generation) {
                                return;
                            }
                            if (step < full.length) {
                                typed = full.slice(0, step + 1);
                                lineEl.innerHTML = hotstringDemoTypingHtml(prefix, typed);
                                step += 1;
                                scheduleHotstringDemoTimer(demoEl, generation, typeStep, 75);
                                return;
                            }

                            if (phase.fail) {
                                lineEl.innerHTML = hotstringDemoRevealHtml(phase, replacement, 0);
                                scheduleHotstringDemoTimer(demoEl, generation, function () {
                                    phaseIndex += 1;
                                    runPhase();
                                }, 1200);
                                return;
                            }

                            lineEl.innerHTML = hotstringDemoRevealHtml(phase, replacement, 0);
                            scheduleHotstringDemoTimer(demoEl, generation, showArrow, 280);
                        }

                        function showArrow() {
                            if (state.generation !== generation) {
                                return;
                            }
                            lineEl.innerHTML = hotstringDemoRevealHtml(phase, replacement, 1);
                            scheduleHotstringDemoTimer(demoEl, generation, showOutcome, 320);
                        }

                        function showOutcome() {
                            if (state.generation !== generation) {
                                return;
                            }
                            lineEl.innerHTML = hotstringDemoRevealHtml(phase, replacement, 2);
                            lineEl.classList.remove('is-dimmed');
                            scheduleHotstringDemoTimer(demoEl, generation, function () {
                                phaseIndex += 1;
                                runPhase();
                            }, 1500);
                        }

                        lineEl.classList.add('is-active');
                        lineEl.classList.remove('is-dimmed');
                        lineEl.innerHTML = hotstringDemoTypingHtml(prefix, '');
                        typeStep();
                    }

                    runAbbr();
                }

                function cancelHotstringDemo(demoEl) {
                    if (!demoEl) {
                        return;
                    }
                    var state = hotstringDemoState.get(demoEl);
                    if (!state) {
                        return;
                    }
                    state.generation += 1;
                    if (state.timers) {
                        state.timers.forEach(function (timerId) {
                            clearTimeout(timerId);
                        });
                    }
                    state.timers = [];
                }

                function renderHotstringPreview(demoEl, noteEl, summaryEl, options, abbr, replacement) {
                    if (!demoEl) {
                        return;
                    }

                    cancelHotstringDemo(demoEl);
                    replacement = String(replacement || '').trim();
                    var abbrs = hotstringDemoAbbrList(abbr);
                    var idleMessage = hotstringDemoIdleMessage(abbr, replacement);
                    var extrasPanel = demoEl.closest ? (demoEl.closest('.hotstring-result-card') || demoEl.closest('.hotstring-add-extras')) : null;

                    updateHotstringDemoSummary(summaryEl, options, abbr, replacement);

                    if (noteEl) {
                        noteEl.classList.remove('is-placeholder');
                    }

                    if (!abbrs.length || !replacement) {
                        hotstringDemoSetLineCount(demoEl, 1);
                        demoEl.className = 'hotstring-live-preview is-empty';
                        demoEl.innerHTML = hotstringPreviewFrameHtml('<span class="hotstring-live-empty">' + escapeHtml(idleMessage) + '</span>');
                        if (noteEl) {
                            noteEl.textContent = '\u00a0';
                            noteEl.hidden = false;
                            noteEl.classList.add('is-placeholder');
                        }
                        if (extrasPanel) {
                            extrasPanel.classList.add('is-preview-empty');
                        }
                        return;
                    }

                    if (extrasPanel) {
                        extrasPanel.classList.remove('is-preview-empty');
                    }

                    var primaryAbbr = abbrs[0];
                    var plan = hotstringDemoBuildPlan(options, primaryAbbr, replacement, lastHotstringDemoFocusKey);
                    var demoState = ensureHotstringDemoState(demoEl);
                    demoState.generation += 1;
                    var generation = demoState.generation;

                    hotstringDemoSetLineCount(demoEl, abbrs.length);
                    demoEl.className = 'hotstring-live-preview';
                    demoEl.innerHTML = ''
                        + '<div class="hotstring-demo-frame">'
                        + '<div class="hotstring-demo-lines">' + hotstringDemoLinesHtml(abbrs.length) + '</div>'
                        + '<div class="hotstring-demo-status is-placeholder"></div>'
                        + '</div>';

                    if (noteEl) {
                        noteEl.textContent = plan.hint || hotstringPreviewHintForUser(options, primaryAbbr, lastHotstringDemoFocusKey);
                        noteEl.hidden = false;
                    }

                    runHotstringPreviewAnimation(demoEl, noteEl, options, abbrs, replacement, generation);
                }

                function initHotstringOptionsPanel(panel, input, options, disabled) {
                    if (!panel) {
                        return '';
                    }
                    if (panel.dataset.hotstringOptionsReady !== '1') {
                        panel.dataset.hotstringOptionsReady = '1';
                        if (input && input.id) {
                            panel.dataset.hotstringOptionsInput = input.id;
                        }
                        panel.innerHTML = hotstringOptionsPanelInnerHtml(disabled);
                        panel.addEventListener('click', onHotstringOptionToggleClick);
                    }
                    return setHotstringOptionsPanel(panel, options != null ? options : (input ? input.value : ''), disabled);
                }

                function initHotstringOptionsPanelsInScope(scope) {
                    var root = scope || document;
                    Array.prototype.slice.call(root.querySelectorAll('.hotstring-options-panel')).forEach(function (panel) {
                        if (panel.dataset.hotstringOptionsReady === '1') {
                            return;
                        }
                        var input = hotstringOptionsValueElement(panel);
                        var initialValue = panel.dataset.hotstringOptionsValue != null
                            ? panel.dataset.hotstringOptionsValue
                            : (input ? input.value : '');
                        var disabled = panel.dataset.hotstringOptionsDisabled === '1';
                        initHotstringOptionsPanel(panel, input, initialValue, disabled);
                    });
                }

                function initHotstringOptionsGroups() {
                    initHotstringOptionsPanel(hotstringGlobalOptionsPanel, hotstringGlobalOptions);
                    initHotstringOptionsPanel(hotstringOptionsPanel, hotstringOptions);
                    initHotstringOptionsPanelsInScope(document);
                    updateHotstringModeHelp();
                }

                function onHotstringOptionToggleClick(event) {
                    var button = event.target.closest ? event.target.closest('.hotstring-option') : null;
                    if (!button || button.disabled) {
                        return;
                    }

                    var panel = button.closest('.hotstring-options-panel');
                    if (!panel) {
                        return;
                    }

                    event.preventDefault();
                    var kind = button.dataset.hotstringOptionKind || '';
                    var key = button.dataset.hotstringOptionKey || '';
                    var isActive = button.classList.contains('is-active');

                    if (kind === 'standard') {
                        Array.prototype.slice.call(panel.querySelectorAll('.hotstring-option')).forEach(function (peer) {
                            if (peer !== button) {
                                setHotstringOptionButton(peer, false);
                            }
                        });
                        setHotstringOptionButton(button, true);
                        lastHotstringDemoFocusKey = 'standard';
                        syncHotstringOptionsFromPanel(panel);
                        updateHotstringModeHelp();
                        cancelHotstringDuplicateWarningUpdate();
                        updateHotstringDuplicateWarning();
                        return;
                    }

                    if (kind === 'case' || kind === 'send') {
                        Array.prototype.slice.call(panel.querySelectorAll('.hotstring-option[data-hotstring-option-kind=' + kind + ']')).forEach(function (peer) {
                            setHotstringOptionButton(peer, false);
                        });
                        setHotstringOptionButton(button, !isActive);
                    } else {
                        setHotstringOptionButton(button, !isActive);
                    }

                    var nowActive = kind === 'case' || kind === 'send'
                        ? !isActive
                        : button.classList.contains('is-active');
                    if (nowActive) {
                        lastHotstringDemoFocusKey = key;
                        var standardButton = panel.querySelector('.hotstring-option[data-hotstring-option-kind=standard]');
                        if (standardButton) {
                            setHotstringOptionButton(standardButton, false);
                        }
                    } else {
                        lastHotstringDemoFocusKey = '';
                    }

                    syncHotstringOptionsFromPanel(panel);
                    updateHotstringModeHelp();
                    cancelHotstringDuplicateWarningUpdate();
                    updateHotstringDuplicateWarning();
                }

                function setFeatureSwitchLabel(input, enabled) {
                    var control = input && input.closest ? input.closest('.feature-control') : null;
                    if (!control) {
                        return;
                    }

                    delete control.dataset.tooltip;
                }

                function syncHotstringsPanelInteractivity(enabled) {
                    if (!hotstringsPanel) {
                        return;
                    }

                    var disabled = !enabled;
                    Array.prototype.slice.call(hotstringsPanel.querySelectorAll('button, input, select, textarea, fieldset')).forEach(function (element) {
                        if (element.closest('.feature-control') || element.classList.contains('feature-toggle')
                            || element.hasAttribute('data-user-config')) {
                            return;
                        }
                        element.disabled = disabled;
                        if (disabled) {
                            element.setAttribute('aria-disabled', 'true');
                        } else {
                            element.removeAttribute('aria-disabled');
                        }
                    });

                    topicRows = Array.isArray(topicRows) ? topicRows : [];
                    topicRows.forEach(function (row) {
                        row.tabIndex = disabled ? -1 : 0;
                        if (disabled) {
                            row.setAttribute('aria-disabled', 'true');
                        } else {
                            row.removeAttribute('aria-disabled');
                        }
                    });
                }

                function syncHotstringsFeatureState(enabled, announce, refresh) {
                    enabled = !!enabled;
                    var wasEnabled = hotstringsFeatureEnabled;
                    hotstringsFeatureEnabled = enabled;

                    featureToggles.forEach(function (input) {
                        if (input.dataset.feature !== 'hotstrings') {
                            return;
                        }
                        input.checked = enabled;
                        setFeatureSwitchLabel(input, enabled);
                    });

                    featureStateLabels.forEach(function (label) {
                        if (label.dataset.featureState !== 'hotstrings') {
                            return;
                        }
                        label.textContent = enabled ? 'Включено' : 'Выключено';
                        label.classList.toggle('is-on', enabled);
                    });

                    featureStatusDots.forEach(function (indicator) {
                        if (indicator.dataset.featureIndicator !== 'hotstrings') {
                            return;
                        }
                        indicator.classList.toggle('is-off', !enabled);
                        delete indicator.dataset.tooltip;
                    });

                    tabs.forEach(function (tab) {
                        if (tab.dataset.panel === 'hotstringsPanel') {
                            tab.classList.toggle('is-feature-disabled', !enabled);
                        }
                    });

                    if (hotstringsPanel) {
                        hotstringsPanel.classList.toggle('is-feature-disabled', !enabled);
                        hotstringsPanel.dataset.featureEnabled = enabled ? 'true' : 'false';
                    }

                    syncHotstringsPanelInteractivity(enabled);

                    if (!enabled && wasEnabled) {
                        if (hotstringGlobalSearch) {
                            hotstringGlobalSearch.value = '';
                            var searchShell = hotstringGlobalSearch.closest('.search-input-shell');
                            if (searchShell) {
                                syncDashboardSearchInputState(searchShell);
                            }
                            hotstringGlobalSearch.dispatchEvent(new Event('input', { bubbles: true }));
                        }
                        closeDashboardSelect();
                        closeHotstringModal();
                        closeCategoryModal();
                        closeHotstringGlobalModal();
                        renderHotstringDuplicateWarning([]);
                        renderHotstringSearchResults([], '');
                        if (hotstringConflictPanel) {
                            hotstringConflictPanel.innerHTML = '';
                        }
                    } else if (enabled && refresh) {
                        requestHotstringDashboard(true);
                    }

                    if (announce) {
                        setHotstringGlobalMessage(hotstringsFeatureAnnounceMessage(enabled), !enabled, true);
                    }

                    scheduleQuickActionsRefresh();
                }

                function onFeatureToggleChange(event) {
                    var input = event.currentTarget;
                    var feature = input.dataset.feature || '';
                    if (feature === 'hotstrings') {
                        var enabled = !!input.checked;
                        syncHotstringsFeatureState(enabled, true, false);
                        chrome.webview.postMessage('feature|hotstrings|' + (enabled ? '1' : '0'));
                        return;
                    }
                    if (feature === 'names') {
                        var namesEnabled = !!input.checked;
                        syncNamesFeatureState(namesEnabled, true);
                        chrome.webview.postMessage('feature|names|' + (namesEnabled ? '1' : '0'));
                    }
                }

                function bindFeatureToggles() {
                    featureToggles.forEach(function (input) {
                        setFeatureSwitchLabel(input, input.checked);
                        var control = input.closest ? input.closest('.feature-control') : null;
                        if (control) {
                            control.addEventListener('click', function (event) {
                                event.stopPropagation();
                            });
                        }
                        input.addEventListener('click', function (event) {
                            event.stopPropagation();
                        });
                        input.addEventListener('change', onFeatureToggleChange);
                    });

                    syncHotstringsFeatureState(hotstringsFeatureEnabled, false, false);
                    if (typeof syncNamesFeatureState === 'function') {
                        syncNamesFeatureState(namesFeatureEnabled, false);
                    }
                }

                function pluralRu(count, one, few, many) {
                    var mod100 = Math.abs(count) % 100;
                    var mod10 = Math.abs(count) % 10;
                    if (mod100 >= 11 && mod100 <= 14) {
                        return many;
                    }
                    if (mod10 === 1) {
                        return one;
                    }
                    if (mod10 >= 2 && mod10 <= 4) {
                        return few;
                    }
                    return many;
                }

                function entryCountText(count) {
                    count = Number(count || 0);
                    return count + ' ' + pluralRu(count, 'сокращение', 'сокращения', 'сокращений');
                }

                function hotstringCategoriesTotalCount(categories) {
                    return (Array.isArray(categories) ? categories : []).reduce(function (total, category) {
                        return total + Number(category && category.entryCount || 0);
                    }, 0);
                }

                function hotstringSearchPlaceholder() {
                    return 'Поиск по сокращениям, заменам или категориям';
                }

                function updateHotstringGlobalSearchPlaceholder(categories) {
                    currentHotstringTotalCount = hotstringCategoriesTotalCount(categories);
                    if (hotstringGlobalSearch) {
                        hotstringGlobalSearch.placeholder = hotstringSearchPlaceholder();
                    }
                }

                function entryCountSearchScopeText(count) {
                    count = Number(count || 0);
                    var mod100 = Math.abs(count) % 100;
                    var mod10 = Math.abs(count) % 10;
                    return count + ' ' + (mod10 === 1 && mod100 !== 11 ? 'сокращения' : 'сокращениям');
                }

                function updateHotstringModalSearchPlaceholder(count) {
                    if (!hotstringSearch) {
                        return;
                    }
                    hotstringSearch.placeholder = count === null || count === undefined || count === ''
                        ? 'Поиск по сокращениям'
                        : 'Поиск по ' + entryCountSearchScopeText(count) + '...';
                }

                function updateHotstringModalMeta(count) {
                    count = Number(count || 0);
                    if (hotstringModalCount) {
                        hotstringModalCount.textContent = count ? entryCountText(count) : '';
                    }
                    updateHotstringModalSearchPlaceholder(count);
                }

                function hotstringCategoryModalTitle(name) {
                    name = String(name || '').trim();
                    return name || 'Категория';
                }

                function updateArchiveStatus(categories) {
                    var count = Array.isArray(categories) ? categories.length : 0;
                    if (archiveStatus) {
                        archiveStatus.textContent = count ? count + ' в архиве' : 'Архив пуст';
                    }
                    if (archiveTabDot) {
                        archiveTabDot.classList.toggle('is-hidden', count === 0);
                    }
                }

                function archiveRowHtml(category) {
                    var id = String(category && category.id ? category.id : '');
                    var name = String(category && category.name ? category.name : id);
                    var description = String(category && category.description ? category.description : 'Пользовательская категория сокращений.');
                    var count = Number(category && category.entryCount || 0);
                    var meta = entryCountText(count);
                    return ''
                        + '<article class="archive-row ui-card ui-card--raised">'
                        + '<div class="archive-body">'
                        + '<div class="archive-title-line"><span class="archive-title">' + escapeHtml(name) + '</span><span class="topic-count">' + escapeHtml(meta) + '</span></div>'
                        + '<div class="archive-description">' + escapeHtml(description) + '</div>'
                        + '</div>'
                        + '<div class="archive-actions">'
                        + '<button class="secondary-button archive-restore" type="button" data-id="' + escapeHtml(id) + '" data-name="' + escapeHtml(name) + '">Восстановить</button>'
                        + (category && category.user ? '<button class="secondary-button danger-button archive-delete" type="button" data-id="' + escapeHtml(id) + '" data-name="' + escapeHtml(name) + '">Удалить навсегда</button>' : '')
                        + '</div>'
                        + '</article>';
                }

                function renderArchiveCategories(categories) {
                    categories = Array.isArray(categories) ? categories.filter(function (category) {
                        return category && category.archived;
                    }) : [];
                    updateArchiveStatus(categories);
                    if (!archiveList) {
                        return false;
                    }
                    if (!categories.length) {
                        archiveList.innerHTML = '<div class="archive-empty">В архиве пока нет категорий.</div>';
                        refreshDashboardSearchPanel('archivePanel');
                        scheduleQuickActionsRefresh();
                        return true;
                    }
                    archiveList.innerHTML = categories.map(archiveRowHtml).join('');
                    refreshDashboardSearchPanel('archivePanel');
                    Array.prototype.slice.call(archiveList.querySelectorAll('.archive-restore')).forEach(function (button) {
                        button.addEventListener('click', function () {
                            if (!isHotstringsFeatureEnabled()) {
                                setArchiveMessage(hotstringsDisabledMessage(), true, true);
                                return;
                            }
                            var name = button.dataset.name || 'эту категорию';
                            openConfirmModal({
                                title: 'Восстановление категории',
                                subtitle: 'Возврат скрытой категории в активный список сокращений.',
                                message: 'Категория «' + name + '» будет возвращена в активные категории.',
                                acceptText: 'Восстановить',
                                danger: false
                            }, function () {
                                pendingCategoryManagementAction = 'restore';
                                setArchiveMessage('Восстанавливаю...', false);
                                chrome.webview.postMessage('hotstring|restoreCategory|' + button.dataset.id + '|' + encodeURIComponent(hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : ''));
                            });
                        });
                    });
                    Array.prototype.slice.call(archiveList.querySelectorAll('.archive-delete')).forEach(function (button) {
                        button.addEventListener('click', function () {
                            if (!isHotstringsFeatureEnabled()) {
                                setArchiveMessage(hotstringsDisabledMessage(), true, true);
                                return;
                            }
                            var name = button.dataset.name || 'эту категорию';
                            openConfirmModal({
                                title: 'Удаление категории',
                                subtitle: 'Окончательное удаление пользовательской категории и ее сокращений.',
                                message: 'Категория «' + name + '» и все сокращения будут удалены навсегда. Это действие нельзя отменить.',
                                acceptText: 'Удалить',
                                danger: true
                            }, function () {
                                pendingCategoryManagementAction = 'deleteArchived';
                                setArchiveMessage('Удаляю...', false);
                                chrome.webview.postMessage('hotstring|deleteArchivedCategory|' + button.dataset.id + '|' + encodeURIComponent(hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : ''));
                            });
                        });
                    });
                    scheduleQuickActionsRefresh();
                    return true;
                }

                function requestHotstringDashboard(immediate) {
                    if (!hotstringGlobalSearch) {
                        return;
                    }
                    if (!isHotstringsFeatureEnabled()) {
                        return;
                    }

                    clearTimeout(hotstringDashboardSearchTimer);
                    chrome.webview.postMessage('hotstring|dashboard|' + encodeURIComponent(hotstringGlobalSearch.value.trim()));
                }

                function measureSelectWidthFromOptions(select, labels) {
                    if (!select || !select.options) {
                        return 0;
                    }

                    var context = measureSelectWidthFromOptions.context;
                    if (!context) {
                        context = document.createElement('canvas').getContext('2d');
                        measureSelectWidthFromOptions.context = context;
                    }
                    var customButton = dashboardSelectButton(select);
                    var styles = window.getComputedStyle(customButton || select);
                    context.font = [
                        styles.fontStyle,
                        styles.fontVariant,
                        styles.fontWeight,
                        styles.fontSize,
                        styles.fontFamily
                    ].join(' ');
                    var texts = labels
                        ? Object.keys(labels).map(function (key) {
                            return labels[key];
                        })
                        : Array.prototype.slice.call(select.options).map(function (option) {
                            return option.textContent;
                        });
                    var longest = texts.reduce(function (max, text) {
                        text = String(text || '').trim();
                        return Math.max(max, context.measureText(text).width);
                    }, 0);
                    var horizontalPadding = parseFloat(styles.paddingLeft) + parseFloat(styles.paddingRight);
                    var border = parseFloat(styles.borderLeftWidth) + parseFloat(styles.borderRightWidth);
                    var arrowSpace = customButton ? 30 : 0;
                    return Math.ceil(longest + horizontalPadding + border + arrowSpace + 4);
                }

                function setSelectWidthFromOptions(select) {
                    var width = measureSelectWidthFromOptions(select);
                    if (!width) {
                        return 0;
                    }
                    select.style.width = width + 'px';
                    return width;
                }

                function syncHotstringGlobalSelectWidths() {
                    if (!hotstringGlobalForm || !hotstringGlobalCategory) {
                        return;
                    }

                    hotstringGlobalCategory.style.width = '100%';
                    hotstringGlobalForm.style.removeProperty('--hotstring-add-form-width');
                    hotstringGlobalForm.style.setProperty('--hotstring-add-input-width', 'minmax(0, 1fr)');
                    hotstringGlobalForm.style.setProperty('--hotstring-add-category-width', 'minmax(0, 1fr)');
                    syncDashboardSelect(hotstringGlobalCategory);
                }

                function renderHotstringCategorySelect(categories) {
                    if (!hotstringGlobalCategory || !Array.isArray(categories)) {
                        return;
                    }

                    currentHotstringCategories = categories.slice();
                    updateHotstringGlobalSearchPlaceholder(currentHotstringCategories);
                    var selected = hotstringGlobalCategory.value;
                    var html = categories.map(function (category) {
                        return '<option value="' + escapeHtml(category.id) + '">' + escapeHtml(category.name || category.id) + '</option>';
                    }).join('');
                    html += '<option value="__new__">Новая категория...</option>';
                    hotstringGlobalCategory.innerHTML = html;
                    if (selected && Array.prototype.slice.call(hotstringGlobalCategory.options).some(function (option) {
                        return option.value === selected;
                    })) {
                        hotstringGlobalCategory.value = selected;
                    } else {
                        hotstringGlobalCategory.value = hotstringGlobalCategory.dataset.defaultCategory;
                    }
                    syncHotstringGlobalCategoryMode();
                    syncHotstringGlobalSelectWidths();
                }

                function syncHotstringGlobalCategoryMode() {
                    if (!hotstringGlobalCategory) {
                        return;
                    }

                    var isNew = hotstringGlobalCategory.value === '__new__';
                    Array.prototype.slice.call(document.querySelectorAll('.hotstring-global-new-category, .hotstring-global-new-category-row')).forEach(function (item) {
                        item.classList.toggle('is-hidden', !isNew);
                    });
                    if (hotstringGlobalNewCategory) {
                        hotstringGlobalNewCategory.required = isNew;
                    }
                    syncHotstringGlobalSaveState();
                }

                function hotstringGlobalFormIsComplete() {
                    if (!hotstringGlobalCategory || !hotstringGlobalAbbr || !hotstringGlobalReplacement) {
                        return false;
                    }

                    var abbrs = parseHotstringAbbrList(hotstringGlobalAbbr.value);
                    var replacement = hotstringGlobalReplacement.value.trim();
                    if (!abbrs.length || !replacement) {
                        return false;
                    }

                    if (hotstringGlobalCategory.value === '__new__') {
                        var name = hotstringGlobalNewCategory ? hotstringGlobalNewCategory.value.trim() : '';
                        if (!name) {
                            return false;
                        }
                    }

                    return true;
                }

                function syncHotstringGlobalSaveState(forceDisabled) {
                    if (!hotstringGlobalSave) {
                        return;
                    }

                    renderHotstringGlobalAbbrHint();

                    if (forceDisabled) {
                        hotstringGlobalSave.disabled = true;
                        return;
                    }

                    if (!isHotstringsFeatureEnabled()
                        || !hotstringGlobalForm
                        || hotstringGlobalForm.classList.contains('is-hidden')) {
                        hotstringGlobalSave.disabled = true;
                        return;
                    }

                    var hasBlockingDuplicate = hotstringGlobalBlockingDuplicateMatches(hotstringGlobalDuplicateMatches()).length > 0;
                    hotstringGlobalSave.disabled = !hotstringGlobalFormIsComplete() || hasBlockingDuplicate;
                }

                function toggleHotstringGlobalForm(show) {
                    if (!hotstringGlobalForm) {
                        return;
                    }
                    if (show && !isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    cancelHotstringDuplicateWarningUpdate();

                    if (show) {
                        hotstringGlobalForm.classList.remove('is-hidden');
                        if (hotstringGlobalModal) {
                            showDashboardModal(hotstringGlobalModal, hotstringGlobalAbbr);
                        }
                        hideDashboardTooltip();
                        setHotstringGlobalMessage('', false);
                        initHotstringOptionsGroups();
                        syncHotstringGlobalCategoryMode();
                        syncHotstringGlobalSelectWidths();
                        updateHotstringDuplicateWarning();
                        syncHotstringGlobalSaveState();
                    } else {
                        cancelHotstringDemo(hotstringGlobalModeExample);
                        closeDashboardSelect();
                        hotstringGlobalForm.classList.add('is-hidden');
                        if (hotstringGlobalModal) {
                            hideDashboardModal(hotstringGlobalModal);
                        }
                        renderHotstringDuplicateWarning([]);
                        clearDashboardMessage(hotstringGlobalModalMessage);
                        syncHotstringGlobalSaveState(true);
                    }
                    scheduleQuickActionsRefresh();
                }

                function openHotstringGlobalNewCategoryForm() {
                    toggleHotstringGlobalForm(true);
                    if (hotstringGlobalCategory) {
                        hotstringGlobalCategory.value = '__new__';
                        syncHotstringGlobalCategoryMode();
                        syncDashboardSelect(hotstringGlobalCategory);
                    }
                    setTimeout(function () {
                        if (hotstringGlobalNewCategory) {
                            hotstringGlobalNewCategory.focus();
                        }
                    }, 0);
                }

                function closeHotstringGlobalModal() {
                    clearHotstringGlobalForm();
                    clearDashboardMessage(hotstringGlobalModalMessage);
                    toggleHotstringGlobalForm(false);
                }

                function resetHotstringGlobalEditMode() {
                    currentHotstringGlobalEditEntry = null;
                    if (hotstringGlobalCategory) {
                        hotstringGlobalCategory.disabled = false;
                        syncDashboardSelect(hotstringGlobalCategory);
                    }
                    if (hotstringGlobalSave) {
                        hotstringGlobalSave.textContent = 'Добавить сокращение';
                    }
                    if (hotstringGlobalModalTitle) {
                        hotstringGlobalModalTitle.textContent = 'Создание сокращения';
                    }
                }

                function startHotstringGlobalEdit(entry) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    entry = findHotstringExpansionGroup(currentHotstringSearchEntries, normalizeHotstringCategoryEntry(entry));
                    if (!entry.categoryId || !entry.id || !entry.editable) {
                        setHotstringGlobalMessage('Эту запись нельзя изменить здесь.', true);
                        return;
                    }

                    currentHotstringGlobalEditEntry = entry;
                    if (hotstringGlobalAbbr) {
                        hotstringGlobalAbbr.value = formatHotstringAbbrList(entry.abbrs || [entry.abbr]);
                        syncDashboardSearchInputByInput(hotstringGlobalAbbr);
                    }
                    if (hotstringGlobalReplacement) {
                        hotstringGlobalReplacement.value = entry.replacement || '';
                        syncDashboardSearchInputByInput(hotstringGlobalReplacement);
                    }
                    if (hotstringGlobalCategory) {
                        hotstringGlobalCategory.value = entry.categoryId;
                        hotstringGlobalCategory.disabled = false;
                    }
                    setHotstringOptionsPanel(hotstringGlobalOptionsPanel, entry.options || '', false);
                    syncDashboardSelect(hotstringGlobalCategory);
                    if (hotstringGlobalSave) {
                        hotstringGlobalSave.textContent = 'Сохранить';
                    }
                    syncHotstringGlobalCategoryMode();
                    if (hotstringGlobalModalTitle) {
                        hotstringGlobalModalTitle.textContent = 'Редактирование сокращения';
                    }
                    toggleHotstringGlobalForm(true);
                    updateHotstringModeHelp();
                    cancelHotstringDuplicateWarningUpdate();
                    updateHotstringDuplicateWarning();
                    syncHotstringGlobalSaveState();
                    setHotstringGlobalMessage('', false);
                    setTimeout(function () {
                        if (hotstringGlobalAbbr) {
                            hotstringGlobalAbbr.focus();
                            hotstringGlobalAbbr.select();
                        }
                    }, 0);
                }

                function setCategoryMessage(text, isError) {
                    if (isCategoryModalOpen() && categoryModalMessage) {
                        setDashboardMessage(categoryModalMessage, text, isError);
                        return;
                    }
                    if (categoryModalMessage && categoryModalMessage.textContent) {
                        clearDashboardMessage(categoryModalMessage);
                    }
                }

                function openCategoryModal() {
                    if (!categoryModal) {
                        return;
                    }
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    if (categoryName) {
                        categoryName.value = '';
                    }
                    if (categoryDescription) {
                        categoryDescription.value = '';
                    }
                    if (categorySaveButton) {
                        categorySaveButton.disabled = false;
                    }
                    setCategoryMessage('', false);
                    showDashboardModal(categoryModal, categoryName);
                    scheduleQuickActionsRefresh();
                }

                function closeCategoryModal() {
                    if (!categoryModal) {
                        return;
                    }
                    closeDashboardSelect();
                    hideDashboardModal(categoryModal);
                    scheduleQuickActionsRefresh();
                }

                function submitCategoryForm(event) {
                    event.preventDefault();
                    if (!isHotstringsFeatureEnabled()) {
                        setCategoryMessage(hotstringsDisabledMessage(), true);
                        return;
                    }
                    if (!categoryName) {
                        return;
                    }
                    var name = categoryName.value.trim();
                    var description = categoryDescription ? categoryDescription.value.trim() : '';
                    if (!name) {
                        setCategoryMessage('Введите название категории.', true);
                        categoryName.focus();
                        return;
                    }
                    if (categorySaveButton) {
                        categorySaveButton.disabled = true;
                    }
                    setCategoryMessage('Создаю...', false);
                    chrome.webview.postMessage('hotstring|create|' + encodeURIComponent(name) + '|' + encodeURIComponent(description));
                }

                function clearHotstringGlobalForm() {
                    resetHotstringGlobalEditMode();
                    if (hotstringGlobalAbbr) {
                        hotstringGlobalAbbr.value = '';
                        syncDashboardSearchInputByInput(hotstringGlobalAbbr);
                    }
                    if (hotstringGlobalReplacement) {
                        hotstringGlobalReplacement.value = '';
                        syncDashboardSearchInputByInput(hotstringGlobalReplacement);
                    }
                    setHotstringOptionsPanel(hotstringGlobalOptionsPanel, '', false);
                    updateHotstringModeHelp();
                    if (hotstringGlobalCategory) {
                        hotstringGlobalCategory.value = hotstringGlobalCategory.dataset.defaultCategory;
                        syncHotstringGlobalCategoryMode();
                        syncDashboardSelect(hotstringGlobalCategory);
                    }
                    if (hotstringGlobalNewCategory) {
                        hotstringGlobalNewCategory.value = '';
                    }
                    if (hotstringGlobalNewCategoryDescription) {
                        hotstringGlobalNewCategoryDescription.value = '';
                    }
                    cancelHotstringDuplicateWarningUpdate();
                    updateHotstringDuplicateWarning();
                    syncHotstringGlobalSaveState();
                }

                function submitHotstringGlobalForm(event) {
                    event.preventDefault();
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    if (!hotstringGlobalCategory || !hotstringGlobalAbbr || !hotstringGlobalReplacement || !hotstringGlobalOptions) {
                        return;
                    }

                    var categoryId = hotstringGlobalTargetCategoryId();
                    var abbrs = parseHotstringAbbrList(hotstringGlobalAbbr ? hotstringGlobalAbbr.value : '');
                    var replacement = hotstringGlobalReplacement.value.trim();
                    var options = hotstringFormOptionsValue(hotstringGlobalOptionsPanel, hotstringGlobalOptions);
                    var query = hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : '';
                    var encodedAbbrs = encodeHotstringAbbrList(abbrs);

                    if (!abbrs.length || !replacement) {
                        setHotstringGlobalMessage('Введите хотя бы одно сокращение и текст замены.', true);
                        return;
                    }

                    cancelHotstringDuplicateWarningUpdate();
                    var duplicateMatches = updateHotstringDuplicateWarning();
                    if (hotstringGlobalBlockingDuplicateMatches(duplicateMatches).length) {
                        setHotstringGlobalMessage('Такое сокращение уже есть. Измените существующую запись.', true);
                        return;
                    }

                    syncHotstringGlobalSaveState(true);
                    if (currentHotstringGlobalEditEntry) {
                        if (categoryId === '__new__') {
                            syncHotstringGlobalSaveState();
                            setHotstringGlobalMessage('При редактировании выберите существующую категорию.', true);
                            hotstringGlobalCategory.focus();
                            return;
                        }
                        setHotstringGlobalMessage('Сохраняю...', false);
                        var entryIds = encodeHotstringEntryIdList(currentHotstringGlobalEditEntry.entryIds || [currentHotstringGlobalEditEntry.id]);
                        if (categoryId === currentHotstringGlobalEditEntry.categoryId) {
                            chrome.webview.postMessage('hotstring|syncDashboard|' + currentHotstringGlobalEditEntry.categoryId + '|' + entryIds + '|' + encodedAbbrs + '|' + encodeURIComponent(replacement) + '|' + encodeURIComponent(options) + '|' + encodeURIComponent(query));
                        } else {
                            chrome.webview.postMessage('hotstring|moveDashboardGroup|' + currentHotstringGlobalEditEntry.categoryId + '|' + entryIds + '|' + categoryId + '|' + encodedAbbrs + '|' + encodeURIComponent(replacement) + '|' + encodeURIComponent(options) + '|' + encodeURIComponent(query));
                        }
                        return;
                    }

                    setHotstringGlobalMessage('Добавляю...', false);

                    if (categoryId === '__new__') {
                        var name = hotstringGlobalNewCategory ? hotstringGlobalNewCategory.value.trim() : '';
                        var description = hotstringGlobalNewCategoryDescription ? hotstringGlobalNewCategoryDescription.value.trim() : '';
                        if (!name) {
                            syncHotstringGlobalSaveState();
                            setHotstringGlobalMessage('Введите название новой категории.', true);
                            if (hotstringGlobalNewCategory) {
                                hotstringGlobalNewCategory.focus();
                            }
                            return;
                        }
                        chrome.webview.postMessage('hotstring|addDashboardWithCategory|' + encodeURIComponent(name) + '|' + encodeURIComponent(description) + '|' + encodedAbbrs + '|' + encodeURIComponent(replacement) + '|' + encodeURIComponent(options) + '|' + encodeURIComponent(query));
                        return;
                    }

                    chrome.webview.postMessage('hotstring|addDashboard|' + categoryId + '|' + encodedAbbrs + '|' + encodeURIComponent(replacement) + '|' + encodeURIComponent(options) + '|' + encodeURIComponent(query));
                }

                function hotstringOptionsCanonical(options) {
                    return buildHotstringOptions(parseHotstringOptions(options));
                }

                function hotstringAbbrConflict(abbrA, optionsA, abbrB, optionsB) {
                    abbrA = String(abbrA || '');
                    abbrB = String(abbrB || '');
                    if (!abbrA || !abbrB) {
                        return false;
                    }
                    return normalizeHotstringAbbrKey(abbrA) === normalizeHotstringAbbrKey(abbrB);
                }

                function normalizeHotstringSearchValue(value) {
                    return String(value == null ? '' : value).toLowerCase();
                }

                function normalizeHotstringAbbrKey(value) {
                    return String(value == null ? '' : value)
                        .trim()
                        .toLocaleLowerCase('ru-RU')
                        .replace(/ё/g, 'е');
                }

                function parseHotstringAbbrList(text) {
                    var parts = String(text || '').split(/[,;\n]+/);
                    var seen = {};
                    var result = [];
                    parts.forEach(function (part) {
                        var abbr = String(part || '').trim();
                        var key = normalizeHotstringAbbrKey(abbr);
                        if (!key || seen[key]) {
                            return;
                        }
                        seen[key] = true;
                        result.push(abbr);
                    });
                    return result;
                }

                function formatHotstringAbbrList(abbrs) {
                    return (abbrs || []).join(', ');
                }

                function formatHotstringAbbrDisplay(abbrs) {
                    return (abbrs || []).join(' · ');
                }

                function encodeHotstringAbbrList(abbrs) {
                    return encodeURIComponent((abbrs || []).join('\x1e'));
                }

                function encodeHotstringEntryIdList(entryIds) {
                    return encodeURIComponent((entryIds || []).join('\x1e'));
                }

                function joinHotstringDataIdList(entryIds) {
                    return (entryIds || []).join('|');
                }

                function splitHotstringDataIdList(text) {
                    return String(text || '').split('|').filter(Boolean);
                }

                function hotstringExpansionGroupKey(entry) {
                    entry = entry || {};
                    return String(entry.categoryId || '') + '\x00' + String(entry.options || '') + '\x00' + String(entry.replacement || '');
                }

                function normalizeHotstringGroupedEntry(entry) {
                    entry = entry || {};
                    var abbrs = Array.isArray(entry.abbrs) && entry.abbrs.length
                        ? entry.abbrs.slice()
                        : (entry.abbr ? [String(entry.abbr)] : []);
                    var entryIds = Array.isArray(entry.entryIds) && entry.entryIds.length
                        ? entry.entryIds.slice()
                        : (entry.id ? [String(entry.id)] : []);
                    return Object.assign({}, entry, {
                        abbrs: abbrs,
                        entryIds: entryIds,
                        id: String(entry.id || entryIds[0] || ''),
                        abbr: entry.abbr || formatHotstringAbbrDisplay(abbrs)
                    });
                }

                function groupHotstringEntries(entries) {
                    var grouped = {};
                    var order = [];
                    (entries || []).forEach(function (entry) {
                        entry = normalizeHotstringCategoryEntry(entry);
                        if (!entry.abbr || !entry.id) {
                            return;
                        }
                        if (!entry.editable || entry.block) {
                            var singleKey = 'single:' + entry.id;
                            grouped[singleKey] = normalizeHotstringGroupedEntry(entry);
                            order.push(singleKey);
                            return;
                        }
                        var key = hotstringExpansionGroupKey(entry);
                        if (!grouped[key]) {
                            grouped[key] = normalizeHotstringGroupedEntry(Object.assign({}, entry, {
                                abbrs: [entry.abbr],
                                entryIds: [entry.id]
                            }));
                            order.push(key);
                            return;
                        }
                        grouped[key].abbrs.push(entry.abbr);
                        grouped[key].entryIds.push(entry.id);
                    });

                    return order.map(function (key) {
                        var item = grouped[key];
                        if (item.abbrs.length > 1) {
                            var pairs = item.abbrs.map(function (abbr, index) {
                                return { abbr: abbr, id: item.entryIds[index] };
                            });
                            pairs.sort(function (left, right) {
                                return left.abbr.localeCompare(right.abbr, 'ru');
                            });
                            item.abbrs = pairs.map(function (pair) { return pair.abbr; });
                            item.entryIds = pairs.map(function (pair) { return pair.id; });
                        }
                        item.abbr = formatHotstringAbbrDisplay(item.abbrs);
                        item.id = item.entryIds[0] || item.id;
                        return normalizeHotstringGroupedEntry(item);
                    });
                }

                function findHotstringExpansionGroup(entries, entry) {
                    entry = normalizeHotstringCategoryEntry(entry);
                    var categoryId = String(entry.categoryId || '');
                    var scopedEntries = categoryId
                        ? (entries || []).filter(function (item) {
                            return String(item.categoryId || '') === categoryId;
                        })
                        : (entries || []);
                    var targetIds = entry.entryIds.length
                        ? entry.entryIds.map(function (id) { return String(id); })
                        : [String(entry.id || '')].filter(Boolean);
                    var groups = groupHotstringEntries(scopedEntries);
                    var match = groups.find(function (group) {
                        return targetIds.some(function (id) {
                            return group.entryIds.indexOf(id) !== -1;
                        });
                    });
                    return match || normalizeHotstringGroupedEntry(entry);
                }

                function hotstringExcludedEntryIds(excludedEntry) {
                    if (!excludedEntry) {
                        return [];
                    }
                    if (Array.isArray(excludedEntry.entryIds) && excludedEntry.entryIds.length) {
                        return excludedEntry.entryIds.map(function (id) { return String(id); });
                    }
                    if (excludedEntry.id) {
                        return [String(excludedEntry.id)];
                    }
                    return [];
                }

                function hotstringEntryIsExcluded(entry, excludedEntry) {
                    if (!entry || !excludedEntry) {
                        return false;
                    }
                    var excludedCategoryId = String(excludedEntry.categoryId || '');
                    if (excludedCategoryId && String(entry.categoryId || '') !== excludedCategoryId) {
                        return false;
                    }
                    return hotstringExcludedEntryIds(excludedEntry).indexOf(String(entry.id || '')) !== -1;
                }

                function hotstringDemoAbbrList(abbr) {
                    if (Array.isArray(abbr)) {
                        var arrayResult = [];
                        abbr.forEach(function (item) {
                            var value = String(item || '').trim();
                            if (value) {
                                arrayResult.push(value);
                            }
                        });
                        return arrayResult;
                    }
                    var abbrs = parseHotstringAbbrList(abbr);
                    if (abbrs.length) {
                        return abbrs;
                    }
                    var trimmed = String(abbr || '').trim();
                    return trimmed ? [trimmed] : [];
                }

                function hotstringDemoSuccessPhase(plan) {
                    var phases = plan && plan.phases ? plan.phases : [];
                    for (var i = phases.length - 1; i >= 0; i--) {
                        if (!phases[i].fail) {
                            return phases[i];
                        }
                    }
                    return phases.length ? phases[0] : null;
                }

                function hotstringDemoSetLineCount(demoEl, count) {
                    if (!demoEl) {
                        return;
                    }
                    demoEl.style.setProperty('--hotstring-demo-line-count', String(Math.max(1, count || 1)));
                }

                function hotstringDemoLinesHtml(count) {
                    var html = '';
                    for (var i = 0; i < count; i++) {
                        html += '<div class="hotstring-demo-line" data-demo-line="' + i + '" aria-live="polite"></div>';
                    }
                    return html;
                }

                function hotstringDemoRefreshSiblingLines(lineEls, plans, replacement, activeIndex, multiLine) {
                    lineEls.forEach(function (lineEl, index) {
                        if (index === activeIndex) {
                            lineEl.classList.add('is-active');
                            lineEl.classList.remove('is-dimmed');
                            return;
                        }
                        var phase = hotstringDemoSuccessPhase(plans[index]);
                        if (phase) {
                            lineEl.innerHTML = hotstringDemoRevealHtml(phase, replacement, 2);
                        }
                        lineEl.classList.remove('is-active');
                        lineEl.classList.toggle('is-dimmed', multiLine);
                    });
                }

                function hotstringPrimaryAbbrForPreview(text) {
                    var abbrs = parseHotstringAbbrList(text);
                    return abbrs.length ? abbrs[0] : String(text || '').trim();
                }

                function hotstringAbbrListHasInternalDuplicates(abbrs) {
                    var seen = {};
                    for (var i = 0; i < abbrs.length; i++) {
                        var key = normalizeHotstringAbbrKey(abbrs[i]);
                        if (seen[key]) {
                            return true;
                        }
                        seen[key] = true;
                    }
                    return false;
                }

                function readHotstringBootstrapData() {
                    var node = document.getElementById('hotstringBootstrap');
                    var text = node ? node.textContent : '';
                    if (!text) {
                        return null;
                    }

                    try {
                        return JSON.parse(text);
                    } catch (error) {
                        return null;
                    }
                }

                function applyHotstringBootstrap() {
                    if (!hotstringBootstrapData) {
                        return false;
                    }

                    handleHotstringDashboard(hotstringBootstrapData);
                    hotstringBootstrapData = null;
                    return true;
                }

                function hotstringCategorySummary(categoryId) {
                    categoryId = String(categoryId || '');
                    return currentHotstringCategories.find(function (category) {
                        return category && String(category.id || '') === categoryId;
                    }) || null;
                }

                function normalizeHotstringCategoryEntry(entry) {
                    entry = entry || {};
                    var abbrs = Array.isArray(entry.abbrs) && entry.abbrs.length
                        ? entry.abbrs.map(function (abbr) { return String(abbr || ''); })
                        : (entry.abbr ? [String(entry.abbr)] : []);
                    var entryIds = Array.isArray(entry.entryIds) && entry.entryIds.length
                        ? entry.entryIds.map(function (id) { return String(id); })
                        : (entry.id ? [String(entry.id)] : []);
                    return {
                        id: String(entry.id || entryIds[0] || ''),
                        line: Number(entry.line || 0),
                        categoryId: String(entry.categoryId || ''),
                        categoryName: String(entry.categoryName || ''),
                        abbr: String(entry.abbr || formatHotstringAbbrDisplay(abbrs)),
                        abbrs: abbrs,
                        entryIds: entryIds,
                        replacement: String(entry.replacement || ''),
                        options: String(entry.options || ''),
                        optionsLabel: String(entry.optionsLabel || 'Стандартный'),
                        categoryDescription: String(entry.categoryDescription || ''),
                        editable: entry.editable !== false,
                        disabled: !!entry.disabled,
                        block: !!entry.block
                    };
                }

                function normalizeHotstringCategorySummary(category) {
                    category = category || {};
                    return {
                        id: String(category.id || ''),
                        name: String(category.name || category.id || ''),
                        description: String(category.description || ''),
                        enabled: category.enabled !== false,
                        user: !!category.user,
                        archived: !!category.archived,
                        entryCount: Number(category.entryCount || 0)
                    };
                }

                function compareHotstringCategorySummaries(left, right) {
                    var leftName = normalizeHotstringSearchValue((left && left.name) || (left && left.id));
                    var rightName = normalizeHotstringSearchValue((right && right.name) || (right && right.id));
                    if (leftName !== rightName) {
                        return leftName < rightName ? -1 : 1;
                    }
                    var leftId = normalizeHotstringSearchValue(left && left.id);
                    var rightId = normalizeHotstringSearchValue(right && right.id);
                    if (leftId !== rightId) {
                        return leftId < rightId ? -1 : 1;
                    }
                    return 0;
                }

                function upsertHotstringCategorySummary(category) {
                    var normalized = normalizeHotstringCategorySummary(category);
                    if (!normalized.id) {
                        return null;
                    }

                    var replaced = false;
                    currentHotstringCategories = currentHotstringCategories.map(function (item) {
                        if (item && String(item.id || '') === normalized.id) {
                            replaced = true;
                            return Object.assign({}, item, normalized);
                        }
                        return item;
                    });
                    if (!replaced) {
                        currentHotstringCategories.push(normalized);
                    }
                    currentHotstringCategories.sort(compareHotstringCategorySummaries);
                    return normalized;
                }

                function upsertHotstringSearchEntry(entry) {
                    var normalized = normalizeHotstringCategoryEntry(entry);
                    if (!normalized.categoryId || !normalized.id || !normalized.abbr) {
                        return null;
                    }

                    var replaced = false;
                    currentHotstringSearchEntries = currentHotstringSearchEntries.map(function (item) {
                        if (String(item.categoryId || '') === normalized.categoryId
                            && String(item.id || '') === normalized.id) {
                            replaced = true;
                            return normalized;
                        }
                        return item;
                    });
                    if (!replaced) {
                        currentHotstringSearchEntries.push(normalized);
                    }
                    indexHotstringSearchEntries(currentHotstringSearchEntries);
                    return normalized;
                }

                function upsertHotstringCategoryCacheEntry(entry, category) {
                    var normalized = normalizeHotstringCategoryEntry(entry);
                    if (!normalized.categoryId || !normalized.id) {
                        return;
                    }

                    category = category || hotstringCategorySummary(normalized.categoryId);
                    if (category) {
                        normalized.categoryName = normalized.categoryName || String(category.name || normalized.categoryId);
                        normalized.categoryDescription = normalized.categoryDescription || String(category.description || '');
                    }

                    var categoryId = normalized.categoryId;
                    var totalCount = category && typeof category.entryCount === 'number' ? category.entryCount : null;
                    var cache = hotstringCategoryCache[categoryId];
                    var canCreateFullCache = totalCount === 1;
                    if (!cache && !canCreateFullCache) {
                        return;
                    }

                    if (!cache) {
                        cache = {
                            categoryId: categoryId,
                            name: category ? String(category.name || categoryId) : categoryId,
                            description: category ? String(category.description || '') : '',
                            editable: true,
                            totalCount: totalCount,
                            entries: [],
                            fetchedAt: Date.now()
                        };
                    }

                    var replaced = false;
                    cache.entries = (Array.isArray(cache.entries) ? cache.entries : []).map(function (item) {
                        if (String(item.categoryId || '') === categoryId && String(item.id || '') === normalized.id) {
                            replaced = true;
                            return normalized;
                        }
                        return item;
                    });
                    if (!replaced) {
                        cache.entries.push(normalized);
                    }
                    cache.entries.sort(function (left, right) {
                        var leftLine = Number(left.line || 0);
                        var rightLine = Number(right.line || 0);
                        if (leftLine !== rightLine) {
                            return leftLine - rightLine;
                        }
                        return String(left.abbr || '').localeCompare(String(right.abbr || ''));
                    });
                    cache.totalCount = totalCount == null ? Math.max(Number(cache.totalCount || 0), cache.entries.length) : totalCount;
                    cache.fetchedAt = Date.now();
                    hotstringCategoryCache[categoryId] = cache;

                    if (currentHotstringCategory && String(currentHotstringCategory) === categoryId) {
                        currentHotstringEntries = cache.entries.slice();
                        updateHotstringModalMeta(cache.totalCount);
                        renderHotstringEntries();
                    }
                }

                function cacheHotstringCategoryEntries(entries) {
                    var grouped = {};
                    var now = Date.now();

                    if (!Array.isArray(entries)) {
                        entries = [];
                    }

                    entries.forEach(function (entry) {
                        var normalized = normalizeHotstringCategoryEntry(entry);
                        if (!normalized.categoryId) {
                            return;
                        }
                        if (!grouped[normalized.categoryId]) {
                            grouped[normalized.categoryId] = [];
                        }
                        grouped[normalized.categoryId].push(normalized);
                    });

                    Object.keys(grouped).forEach(function (categoryId) {
                        var summary = hotstringCategorySummary(categoryId);
                        var categoryEntries = grouped[categoryId];
                        categoryEntries.forEach(function (entry) {
                            if (!entry.categoryDescription && summary) {
                                entry.categoryDescription = String(summary.description || '');
                            }
                        });
                        hotstringCategoryCache[categoryId] = {
                            categoryId: categoryId,
                            name: summary ? String(summary.name || categoryId) : categoryId,
                            description: summary ? String(summary.description || '') : '',
                            editable: true,
                            totalCount: summary && typeof summary.entryCount === 'number' ? summary.entryCount : categoryEntries.length,
                            entries: categoryEntries,
                            fetchedAt: now
                        };
                    });

                    currentHotstringCategories.forEach(function (category) {
                        var categoryId = String(category && category.id || '');
                        if (!categoryId || hotstringCategoryCache[categoryId]) {
                            return;
                        }
                        hotstringCategoryCache[categoryId] = {
                            categoryId: categoryId,
                            name: String(category.name || categoryId),
                            description: String(category.description || ''),
                            editable: true,
                            totalCount: Number(category.entryCount || 0),
                            entries: [],
                            fetchedAt: now
                        };
                    });
                }

                function cacheHotstringCategoryResponse(data) {
                    if (!data || !data.ok || !data.categoryId) {
                        return;
                    }

                    var entries = Array.isArray(data.entries) ? data.entries.map(function (entry) {
                        var normalized = normalizeHotstringCategoryEntry(entry);
                        if (!normalized.categoryId) {
                            normalized.categoryId = data.categoryId;
                        }
                        if (!normalized.categoryName) {
                            normalized.categoryName = data.name || data.categoryId;
                        }
                        if (!normalized.categoryDescription) {
                            normalized.categoryDescription = data.description || '';
                        }
                        return normalized;
                    }) : [];
                    hotstringCategoryCache[data.categoryId] = {
                        categoryId: data.categoryId,
                        name: String(data.name || data.categoryId),
                        description: String(data.description || ''),
                        editable: !!data.editable,
                        totalCount: typeof data.totalCount === 'number' ? data.totalCount : entries.length,
                        entries: entries,
                        fetchedAt: Date.now()
                    };
                }

                function renderHotstringCategoryFromCache(categoryId, name, entryCount) {
                    var cached = hotstringCategoryCache[String(categoryId || '')];
                    if (!cached) {
                        return false;
                    }

                    currentHotstringCategoryName = String(cached.name || name || currentHotstringCategoryName || '').trim();
                    currentHotstringEntries = cached.entries.slice();
                    currentHotstringEditable = !!cached.editable;
                    hotstringModalTitle.textContent = hotstringCategoryModalTitle(currentHotstringCategoryName);
                    var cachedCount = typeof cached.totalCount === 'number'
                        ? cached.totalCount
                        : (entryCount !== undefined && entryCount !== null && entryCount !== '' ? entryCount : currentHotstringEntries.length);
                    updateHotstringModalMeta(cachedCount);
                    hotstringAddButton.disabled = !currentHotstringEditable;
                    renderHotstringEntries();
                    return true;
                }

                function compareHotstringSearchRecords(left, right) {
                    if (left.abbr !== right.abbr) {
                        return left.abbr < right.abbr ? -1 : 1;
                    }
                    if (left.categoryName !== right.categoryName) {
                        return left.categoryName < right.categoryName ? -1 : 1;
                    }
                    return 0;
                }

                function indexHotstringSearchEntries(entries) {
                    currentHotstringSearchEntries = Array.isArray(entries) ? entries.slice() : [];
                    currentHotstringSearchIndex = currentHotstringSearchEntries.map(function (entry) {
                        return {
                            entry: entry,
                            abbr: normalizeHotstringSearchValue(entry.abbr),
                            replacement: normalizeHotstringSearchValue(entry.replacement),
                            categoryName: normalizeHotstringSearchValue(entry.categoryName || entry.categoryId),
                            categoryDescription: normalizeHotstringSearchValue(entry.categoryDescription),
                            optionsLabel: normalizeHotstringSearchValue(entry.optionsLabel)
                        };
                    }).filter(function (record) {
                        return record.abbr;
                    }).sort(compareHotstringSearchRecords);
                    scheduleSearchInputSuggestionsRefresh();
                    refreshDashboardSearchPanel('hotstringsPanel');
                }

                function hotstringSearchScore(record, query) {
                    if (record.abbr === query) {
                        return 0;
                    }
                    if (record.abbr.indexOf(query) === 0) {
                        return 1;
                    }
                    if (record.abbr.indexOf(query) !== -1) {
                        return 2;
                    }
                    if (record.replacement.indexOf(query) !== -1) {
                        return 3;
                    }
                    if (record.categoryName.indexOf(query) !== -1) {
                        return 4;
                    }
                    if (record.categoryDescription.indexOf(query) !== -1) {
                        return 5;
                    }
                    if (record.optionsLabel.indexOf(query) !== -1) {
                        return 6;
                    }
                    return -1;
                }

                function searchHotstringEntries(query, limit) {
                    var normalizedQuery = normalizeHotstringSearchValue(String(query || '').trim());
                    var maxResults = limit || 160;
                    var buckets = [[], [], [], [], [], [], []];

                    if (!normalizedQuery) {
                        return [];
                    }

                    currentHotstringSearchIndex.forEach(function (record) {
                        var score = hotstringSearchScore(record, normalizedQuery);
                        if (score >= 0 && buckets[score].length < maxResults) {
                            buckets[score].push(record.entry);
                        }
                    });

                    return groupHotstringEntries(buckets.reduce(function (results, bucket) {
                        if (results.length >= maxResults) {
                            return results;
                        }
                        return results.concat(bucket.slice(0, maxResults - results.length));
                    }, []));
                }

                function updateHotstringSearchResults() {
                    var query = hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : '';
                    renderHotstringSearchResults(searchHotstringEntries(query), query);
                }

                function hotstringGlobalTargetCategoryId() {
                    if (!hotstringGlobalCategory) {
                        return '';
                    }

                    return hotstringGlobalCategory.value || hotstringGlobalCategory.dataset.defaultCategory || '';
                }

                function hotstringFormOptionsValue(panel, input) {
                    if (panel) {
                        if (panel.dataset.hotstringOptionsValue !== undefined) {
                            return panel.dataset.hotstringOptionsValue;
                        }
                        return syncHotstringOptionsFromPanel(panel);
                    }
                    return input ? input.value : '';
                }

                function hotstringGlobalAbbrSuggestion() {
                    if (!hotstringGlobalAbbr
                        || !hotstringGlobalForm
                        || hotstringGlobalForm.classList.contains('is-hidden')) {
                        return null;
                    }

                    var raw = String(hotstringGlobalAbbr.value || '');
                    var typed = raw.trim();
                    if (!typed || typed !== raw || /[,;\n]/.test(raw)) {
                        return null;
                    }

                    var typedKey = normalizeHotstringAbbrKey(typed);
                    var options = hotstringFormOptionsValue(hotstringGlobalOptionsPanel, hotstringGlobalOptions);
                    var matches = [];
                    currentHotstringSearchEntries.forEach(function (entry) {
                        if (!entry || entry.disabled || hotstringEntryIsExcluded(entry, currentHotstringGlobalEditEntry)) {
                            return;
                        }
                        var candidate = String(entry.abbr || '').trim();
                        var candidateKey = normalizeHotstringAbbrKey(candidate);
                        if (candidateKey.indexOf(typedKey) !== 0 || candidateKey.length < typedKey.length) {
                            return;
                        }
                        matches.push({
                            entry: entry,
                            exact: hotstringAbbrConflict(typed, options, candidate, entry.options || '')
                        });
                    });

                    matches.sort(function (left, right) {
                        if (left.exact !== right.exact) {
                            return left.exact ? -1 : 1;
                        }
                        var lengthDiff = String(left.entry.abbr || '').length - String(right.entry.abbr || '').length;
                        if (lengthDiff) {
                            return lengthDiff;
                        }
                        return String(left.entry.abbr || '').localeCompare(String(right.entry.abbr || ''), 'ru');
                    });
                    return matches.length ? matches[0] : null;
                }

                function renderHotstringGlobalAbbrHint() {
                    if (!hotstringGlobalAbbr) {
                        return null;
                    }
                    var shell = hotstringGlobalAbbr.closest('.search-input-shell');
                    var inlineHint = shell ? shell.querySelector('.inline-hint') : null;
                    var status = document.getElementById('hotstringGlobalAbbrHintStatus');
                    if (!shell || !inlineHint) {
                        return null;
                    }

                    var match = hotstringGlobalAbbrSuggestion();
                    clearInlineHintContent(inlineHint);
                    shell.classList.toggle('has-hotstring-abbr-conflict', !!(match && match.exact));
                    hotstringGlobalAbbr.setAttribute('aria-invalid', match && match.exact ? 'true' : 'false');
                    hotstringGlobalAbbr.removeAttribute('title');
                    if (!match) {
                        if (status && status.textContent) {
                            status.textContent = '';
                        }
                        syncInlineHintLayout(hotstringGlobalAbbr, inlineHint, false);
                        return null;
                    }

                    var entry = match.entry;
                    var line = inlineHintLineElement(inlineHint);
                    line.textContent = '';
                    var prefix = document.createElement('span');
                    prefix.className = 'inline-hint-prefix';
                    prefix.textContent = hotstringGlobalAbbr.value;
                    var completion = document.createElement('span');
                    completion.className = 'completion';
                    var suffix = String(entry.abbr || '').slice(hotstringGlobalAbbr.value.length);
                    var replacement = String(entry.replacement || '').replace(/\s+/g, ' ').trim();
                    completion.textContent = suffix + ' → ' + replacement;
                    line.appendChild(prefix);
                    line.appendChild(completion);
                    if (match.exact) {
                        var message = 'Сокращение «' + entry.abbr + '» уже существует: ' + replacement;
                        hotstringGlobalAbbr.setAttribute('title', message);
                        if (status && status.textContent !== message) {
                            status.textContent = message;
                        }
                    } else if (status && status.textContent) {
                        status.textContent = '';
                    }
                    syncInlineHintLayout(hotstringGlobalAbbr, inlineHint, true);
                    return match;
                }

                function hotstringGlobalDuplicateMatches() {
                    var abbrs = parseHotstringAbbrList(hotstringGlobalAbbr ? hotstringGlobalAbbr.value : '');
                    var options = hotstringFormOptionsValue(hotstringGlobalOptionsPanel, hotstringGlobalOptions);
                    var matches = [];
                    var seen = {};

                    if (!abbrs.length) {
                        return matches;
                    }

                    if (hotstringAbbrListHasInternalDuplicates(abbrs)) {
                        return [{ entry: { abbr: formatHotstringAbbrList(abbrs), replacement: '', categoryName: '' }, kinds: ['Сокращение'], blocking: true, internal: true }];
                    }

                    abbrs.forEach(function (abbr) {
                        currentHotstringSearchEntries.forEach(function (entry) {
                            if (!entry || entry.disabled) {
                                return;
                            }

                            if (hotstringEntryIsExcluded(entry, currentHotstringGlobalEditEntry)) {
                                return;
                            }

                            var entryAbbr = String(entry.abbr || '').trim();
                            var entryCategoryId = String(entry.categoryId || '');

                            if (!hotstringAbbrConflict(abbr, options, entryAbbr, entry.options || '')) {
                                return;
                            }

                            var kinds = ['Сокращение'];
                            var blocking = true;
                            var key = entryCategoryId + '|' + String(entry.id || '') + '|' + kinds.join(',');
                            if (seen[key]) {
                                return;
                            }
                            seen[key] = true;
                            matches.push({ entry: entry, kinds: kinds, blocking: blocking });
                        });
                    });

                    return matches;
                }

                function hotstringGlobalBlockingDuplicateMatches(matches) {
                    return (matches || hotstringGlobalDuplicateMatches()).filter(function (match) {
                        return !!match.blocking;
                    });
                }

                function hotstringDuplicateWarningCopy() {
                    return {
                        title: 'Сокращение уже используется',
                        note: 'При наборе это будет конфликтовать с существующей записью — даже если режим срабатывания другой. Регистр не создаёт отдельный ярлык; «е» и «ё» также считаются одной буквой. Можно изменить или удалить существующую запись прямо здесь.'
                    };
                }

                function renderHotstringDuplicateWarning(matches) {
                    if (!hotstringDuplicateWarning) {
                        return;
                    }

                    if (!matches.length) {
                        hotstringDuplicateWarning.innerHTML = '';
                        hotstringDuplicateWarning.hidden = true;
                        return;
                    }

                    hotstringDuplicateWarning.hidden = false;

                    var visible = matches.slice(0, 6);
                    var more = matches.length - visible.length;
                    var copy = hotstringDuplicateWarningCopy();
                    hotstringDuplicateWarning.innerHTML = '<div class="hotstring-duplicate-title">' + escapeHtml(copy.title) + '</div>'
                        + '<div class="hotstring-duplicate-note">' + escapeHtml(copy.note) + '</div>'
                        + '<div class="hotstring-duplicate-list">'
                        + visible.map(function (match) {
                            var entry = match.entry || {};
                            var category = entry.categoryName || entry.categoryId || '';
                            var modeLabel = entry.optionsLabel || entry.options || 'Стандартный';
                            var editable = entry.editable !== false;
                            var body = '<span class="hotstring-duplicate-pair">'
                                + '<span class="hotstring-duplicate-abbr">' + escapeHtml(entry.abbr || '') + '</span>'
                                + '<span class="hotstring-duplicate-arrow" aria-hidden="true">→</span>'
                                + '<span class="hotstring-duplicate-replacement">' + escapeHtml(entry.replacement || '') + '</span>'
                                + '<span class="hotstring-duplicate-meta"> · ' + escapeHtml(category) + ' · ' + escapeHtml(modeLabel) + '</span>'
                                + '</span>';
                            var dataAttrs = ' data-category-id="' + escapeHtml(entry.categoryId || '') + '"'
                                + ' data-entry-id="' + escapeHtml(entry.id || '') + '"'
                                + ' data-category-name="' + escapeHtml(category) + '"'
                                + ' data-abbr="' + escapeHtml(entry.abbr || '') + '"'
                                + ' data-replacement="' + escapeHtml(entry.replacement || '') + '"'
                                + ' data-options="' + escapeHtml(entry.options || '') + '"'
                                + ' data-editable="' + (editable ? 'true' : 'false') + '"';
                            return '<div class="hotstring-duplicate-row"' + dataAttrs + '>'
                                + '<div class="hotstring-duplicate-body">' + body + '</div>'
                                + '<div class="hotstring-duplicate-actions">'
                                + '<button class="hotstring-action hotstring-duplicate-edit" type="button"' + (editable ? '' : ' disabled') + '>Изменить</button>'
                                + '<button class="secondary-button danger-button hotstring-duplicate-delete" type="button" aria-label="Удалить сокращение"' + (editable ? '' : ' disabled') + '><svg class="hotstring-delete-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M3 6h18"></path><path d="M8 6V4h8v2"></path><path d="M6 6l1 15h10l1-15"></path><path d="M10 11v6"></path><path d="M14 11v6"></path></svg></button>'
                                + '</div>'
                                + '</div>';
                        }).join('')
                        + (more > 0 ? '<div class="hotstring-duplicate-more">И ещё ' + more + ' совпадений.</div>' : '')
                        + '</div>';
                }

                function updateHotstringDuplicateWarning() {
                    var matches = hotstringGlobalForm && !hotstringGlobalForm.classList.contains('is-hidden')
                        ? hotstringGlobalDuplicateMatches()
                        : [];
                    renderHotstringDuplicateWarning(matches);
                    syncHotstringGlobalSaveState();
                    return matches;
                }

                function scheduleHotstringDuplicateWarningUpdate() {
                    clearTimeout(hotstringDuplicateWarningTimer);
                    var matches = hotstringGlobalForm && !hotstringGlobalForm.classList.contains('is-hidden')
                        ? hotstringGlobalDuplicateMatches()
                        : [];
                    if (!matches.length) {
                        hotstringDuplicateWarningTimer = 0;
                        renderHotstringDuplicateWarning([]);
                        syncHotstringGlobalSaveState();
                        return;
                    }
                    hotstringDuplicateWarningTimer = setTimeout(function () {
                        hotstringDuplicateWarningTimer = 0;
                        updateHotstringDuplicateWarning();
                    }, hotstringDuplicateWarningDelayMs);
                }

                function cancelHotstringDuplicateWarningUpdate() {
                    clearTimeout(hotstringDuplicateWarningTimer);
                    hotstringDuplicateWarningTimer = 0;
                }

                function handleHotstringDashboard(data) {
                    if (!data || data.type !== 'hotstringDashboard') {
                        return;
                    }

                    if (typeof data.featureEnabled === 'boolean') {
                        syncHotstringsFeatureState(data.featureEnabled, false, false);
                    }

                    renderHotstringCategorySelect(data.categories || []);
                    renderArchiveCategories(data.archivedCategories || []);
                    cacheHotstringCategoryEntries(data.categoryEntries || data.searchEntries || []);
                    if (Array.isArray(data.searchEntries)) {
                        indexHotstringSearchEntries(data.searchEntries);
                    }
                    renderHotstringConflicts(data.conflictGroups || [], Number(data.conflictTotal || 0));
                    if (Array.isArray(data.searchEntries)) {
                        updateHotstringSearchResults();
                        cancelHotstringDuplicateWarningUpdate();
                        updateHotstringDuplicateWarning();
                    } else {
                        renderHotstringSearchResults(data.results || [], data.query || '');
                    }

                    syncHotstringGlobalSaveState();

                    if (data.source === 'userConfig') {
                        renderCategories(data.categories || []);
                        return;
                    }

                    if (pendingHotstringGlobalAction) {
                        pendingHotstringGlobalAction = null;
                        if (data.ok) {
                            renderCategories(data.categories || []);
                            setHotstringGlobalMessage(data.message || 'Готово.', false, true);
                        } else {
                            setHotstringGlobalMessage(data.message || 'Не удалось обновить сокращения.', true);
                        }
                        return;
                    }

                    if (data.ok) {
                        if (data.message) {
                            if (!pendingCategoryManagementAction) {
                                clearHotstringGlobalForm();
                                toggleHotstringGlobalForm(false);
                            }
                            renderCategories(data.categories || []);
                            if (pendingCategoryManagementAction) {
                                if (pendingCategoryManagementAction === 'archive') {
                                    setArchiveMessage('', false);
                                    setHotstringGlobalMessage(data.message, false, true);
                                } else {
                                    setHotstringGlobalMessage('', false);
                                    setArchiveMessage(data.message, false, true);
                                }
                                pendingCategoryManagementAction = null;
                            } else {
                                setHotstringGlobalMessage(data.message, false, true);
                            }
                        }
                    } else {
                        if (pendingCategoryManagementAction) {
                            if (pendingCategoryManagementAction === 'archive') {
                                setArchiveMessage('', false);
                                setHotstringGlobalMessage(data.message || 'Не удалось обновить категории.', true);
                            } else {
                                setHotstringGlobalMessage('', false);
                                setArchiveMessage(data.message || 'Не удалось обновить категории.', true);
                            }
                            pendingCategoryManagementAction = null;
                        } else {
                            setHotstringGlobalMessage(data.message || 'Не удалось обновить сокращения.', true);
                        }
                    }
                }

                function handleHotstringDashboardEntryAdded(data) {
                    if (!data || data.type !== 'hotstringDashboardEntryAdded') {
                        return;
                    }

                    if (!data.ok) {
                        syncHotstringGlobalSaveState();
                        setHotstringGlobalMessage(data.message || 'Не удалось добавить сокращение.', true);
                        return;
                    }

                    var category = upsertHotstringCategorySummary(data.category || {});
                    if (category) {
                        renderHotstringCategorySelect(currentHotstringCategories);
                        renderCategories(currentHotstringCategories);
                    }

                    var addedEntries = Array.isArray(data.entries) && data.entries.length
                        ? data.entries
                        : (data.entry ? [data.entry] : []);
                    addedEntries.forEach(function (addedEntry) {
                        var entry = upsertHotstringSearchEntry(addedEntry || {});
                        if (entry) {
                            upsertHotstringCategoryCacheEntry(entry, category);
                        }
                    });
                    if (addedEntries.length) {
                        updateHotstringSearchResults();
                        cancelHotstringDuplicateWarningUpdate();
                        updateHotstringDuplicateWarning();
                    }

                    clearHotstringGlobalForm();
                    toggleHotstringGlobalForm(false);
                    setHotstringGlobalMessage(data.message || 'Сокращение добавлено.', false, true);
                }

                function handleHotstringCategoryCreated(data) {
                    if (!data || data.type !== 'hotstringCategoryCreated') {
                        return;
                    }
                    if (categorySaveButton) {
                        categorySaveButton.disabled = false;
                    }

                    renderHotstringCategorySelect(data.categories || []);
                    renderCategories(data.categories || []);
                    renderArchiveCategories(data.archivedCategories || []);

                    if (!data.ok) {
                        setCategoryMessage(data.message || 'Не удалось создать категорию.', true);
                        return;
                    }

                    closeCategoryModal();
                    setCategoryMessage('', false);
                    setHotstringGlobalMessage(data.message || 'Категория создана.', false, true);
                    if (data.category && data.category.id) {
                        openHotstringModal(data.category.id, data.category.name || data.category.id);
                    }
                }

                function hotstringOptionsSelectHtml(value, disabled) {
                    var selectedValue = String(value == null ? '' : value);
                    var uid = 'hotstringConflictOptions' + String(++hotstringOptionsSelectUid);
                    return '<div class="hotstring-options-panel hotstring-options-panel--compact" data-hotstring-options-input="' + escapeHtml(uid) + '" data-hotstring-options-value="' + escapeHtml(selectedValue) + '"' + (disabled ? ' data-hotstring-options-disabled="1"' : '') + '></div>'
                        + '<input type="hidden" id="' + escapeHtml(uid) + '" name="options" value="' + escapeHtml(selectedValue) + '">';
                }

                function hotstringConflictEntryHtml(entry) {
                    var editable = !!(entry && entry.editable);
                    var disabled = editable ? '' : ' disabled';
                    var categoryName = entry.categoryName || entry.categoryId || '';
                    return '<article class="hotstring-conflict-entry' + (editable ? '' : ' is-readonly') + '" data-category-id="' + escapeHtml(entry.categoryId || '') + '" data-entry-id="' + escapeHtml(entry.id || '') + '" data-category-name="' + escapeHtml(categoryName) + '">'
                        + '<label class="hotstring-conflict-field">'
                        + '<span class="hotstring-conflict-field-label">Сокращение</span>'
                        + '<input name="abbr" type="text" autocomplete="off" spellcheck="false" value="' + escapeHtml(entry.abbr || '') + '"' + disabled + '>'
                        + '</label>'
                        + '<label class="hotstring-conflict-field">'
                        + '<span class="hotstring-conflict-field-label">Текст замены</span>'
                        + '<span class="inline-completion-field"><input name="replacement" data-inline-source="shortcutReplacement" type="text" autocomplete="off" spellcheck="false" value="' + escapeHtml(entry.replacement || '') + '"' + disabled + '></span>'
                        + '</label>'
                        + '<div class="hotstring-conflict-field">'
                        + '<span class="hotstring-conflict-field-label">Категория</span>'
                        + '<div class="hotstring-conflict-entry-category">' + escapeHtml(categoryName) + '</div>'
                        + '</div>'
                        + '<label class="hotstring-conflict-field">'
                        + '<span class="hotstring-conflict-field-label">Режим срабатывания</span>'
                        + hotstringOptionsSelectHtml(entry.options || '', !editable)
                        + '</label>'
                        + '<div class="hotstring-conflict-entry-actions">'
                        + '<button class="secondary-button hotstring-conflict-save" type="button"' + (editable ? '' : ' disabled') + '>Сохранить</button>'
                        + '<button class="secondary-button danger-button hotstring-conflict-delete" type="button"' + (editable ? '' : ' disabled') + '>Удалить</button>'
                        + '</div>'
                        + '</article>';
                }

                function hotstringConflictOpenGroups() {
                    var openGroups = {};
                    if (!hotstringConflictPanel) {
                        return openGroups;
                    }

                    Array.prototype.slice.call(hotstringConflictPanel.querySelectorAll('.hotstring-conflict-group[data-abbr]')).forEach(function (group) {
                        if (group.classList.contains('is-open')) {
                            openGroups[String(group.dataset.abbr || '').toLowerCase()] = true;
                        }
                    });
                    return openGroups;
                }

                function renderHotstringConflicts(groups, total) {
                    currentHotstringConflictGroups = Array.isArray(groups) ? groups.slice() : [];
                    if (!hotstringConflictPanel) {
                        return;
                    }

                    if (!total) {
                        if (dashboardSelectState.openSelect && hotstringConflictPanel.contains(dashboardSelectState.openSelect)) {
                            closeDashboardSelect();
                        }
                        hotstringConflictPanel.innerHTML = '';
                        return;
                    }

                    var openGroups = hotstringConflictOpenGroups();
                    var html = '<details class="hotstring-conflict-alert" open>'
                        + '<summary class="hotstring-conflict-summary">'
                        + '<div class="hotstring-conflict-title">Конфликты сокращений: ' + total + '</div>'
                        + '</summary>'
                        + '<div class="hotstring-conflict-body">'
                        + '<div class="hotstring-conflict-note">Во включенных категориях есть одинаковые сокращения с разным текстом замены. Откройте строку, оставьте нужный вариант или исправьте запись.</div>'
                        + '<div class="hotstring-conflict-preview-list">';

                    currentHotstringConflictGroups.forEach(function (group) {
                        var entries = Array.isArray(group.entries) ? group.entries : [];
                        var abbr = String(group.abbr || '');
                        var countText = entries.length + ' ' + pluralRu(entries.length, 'вариант', 'варианта', 'вариантов');
                        var isOpen = !!openGroups[abbr.toLowerCase()];
                        html += '<section class="hotstring-conflict-group ui-card' + (isOpen ? ' is-open' : '') + '" data-abbr="' + escapeHtml(abbr) + '">'
                            + '<button class="hotstring-conflict-group-summary hotstring-conflict-toggle" type="button" aria-expanded="' + (isOpen ? 'true' : 'false') + '">'
                            + '<div class="hotstring-conflict-abbr-box">'
                            + '<div class="hotstring-conflict-abbr">' + escapeHtml(abbr) + '</div>'
                            + '</div>'
                            + '<div class="hotstring-conflict-variants">'
                            + '<div class="hotstring-conflict-items">'
                            + entries.map(function (entry) {
                                return '<div class="hotstring-conflict-item">'
                                    + '<span class="hotstring-conflict-item-category">' + escapeHtml(entry.categoryName || entry.categoryId || '') + '</span>'
                                    + '<span class="hotstring-conflict-item-separator" aria-hidden="true">&rarr;</span>'
                                    + '<span class="hotstring-conflict-item-replacement">' + escapeHtml(entry.replacement || '') + '</span>'
                                    + '</div>';
                            }).join('')
                            + '</div>'
                            + '</div>'
                            + '<div class="hotstring-conflict-count">' + escapeHtml(countText) + '</div>'
                            + '</button>'
                            + '<div class="hotstring-conflict-entry-list">'
                            + '<div class="hotstring-conflict-entry-header" aria-hidden="true">'
                            + '<div>Сокращение</div>'
                            + '<div>Текст замены</div>'
                            + '<div>Категория</div>'
                            + '<div>Режим срабатывания</div>'
                            + '<div>Действия</div>'
                            + '</div>'
                            + entries.map(hotstringConflictEntryHtml).join('')
                            + '</div>'
                            + '</section>';
                    });

                    hotstringConflictPanel.innerHTML = html + '</div></div></details>';
                    initHotstringOptionsPanelsInScope(hotstringConflictPanel);
                }

                function setHotstringConflictEntryBusy(row, busy) {
                    if (!row) {
                        return;
                    }
                    row.classList.toggle('is-busy', !!busy);
                    Array.prototype.slice.call(row.querySelectorAll('button')).forEach(function (button) {
                        button.disabled = !!busy;
                    });
                }

                function saveHotstringConflictEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var row = button && button.closest ? button.closest('.hotstring-conflict-entry') : null;
                    if (!row || row.classList.contains('is-readonly')) {
                        return;
                    }

                    var abbrInput = row.querySelector('[name="abbr"]');
                    var replacementInput = row.querySelector('[name="replacement"]');
                    var optionsInput = row.querySelector('[name="options"]');
                    var abbr = abbrInput ? abbrInput.value.trim() : '';
                    var replacement = replacementInput ? replacementInput.value.trim() : '';
                    var options = optionsInput ? optionsInput.value : '';
                    var categoryId = row.dataset.categoryId || '';
                    var entryId = row.dataset.entryId || '';
                    var query = hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : '';

                    if (!abbr || !replacement) {
                        setHotstringGlobalMessage('Введите сокращение и текст замены.', true);
                        if (!abbr && abbrInput) {
                            abbrInput.focus();
                        } else if (replacementInput) {
                            replacementInput.focus();
                        }
                        return;
                    }

                    if (!categoryId || !entryId) {
                        setHotstringGlobalMessage('Не удалось определить строку для изменения.', true);
                        return;
                    }

                    setHotstringConflictEntryBusy(row, true);
                    setHotstringGlobalMessage('Сохраняю...', false);
                    chrome.webview.postMessage('hotstring|updateDashboard|' + categoryId + '|' + entryId + '|' + encodeURIComponent(abbr) + '|' + encodeURIComponent(replacement) + '|' + encodeURIComponent(options) + '|' + encodeURIComponent(query));
                }

                function deleteHotstringConflictEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var row = button && button.closest ? button.closest('.hotstring-conflict-entry') : null;
                    if (!row || row.classList.contains('is-readonly')) {
                        return;
                    }

                    var abbrInput = row.querySelector('[name="abbr"]');
                    var replacementInput = row.querySelector('[name="replacement"]');
                    var abbr = abbrInput ? abbrInput.value.trim() : '';
                    var replacement = replacementInput ? replacementInput.value.trim() : '';
                    var categoryId = row.dataset.categoryId || '';
                    var entryId = row.dataset.entryId || '';
                    var categoryName = row.dataset.categoryName || 'категории';
                    var query = hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : '';

                    if (!categoryId || !entryId) {
                        setHotstringGlobalMessage('Не удалось определить строку для удаления.', true);
                        return;
                    }

                    openConfirmModal({
                        title: 'Удаление сокращения',
                        subtitle: 'Удаление найденной записи из выбранной категории сокращений.',
                        message: 'Сокращение «' + abbr + '» -> «' + replacement + '» из «' + categoryName + '» будет удалено.',
                        acceptText: 'Удалить',
                        danger: true
                    }, function () {
                        setHotstringConflictEntryBusy(row, true);
                        setHotstringGlobalMessage('Удаляю...', false);
                        chrome.webview.postMessage('hotstring|deleteDashboard|' + categoryId + '|' + entryId + '|' + encodeURIComponent(query));
                    });
                }

                function hotstringDuplicateEntryFromButton(button) {
                    var row = button && button.closest ? button.closest('.hotstring-duplicate-row') : null;
                    if (!row) {
                        return null;
                    }

                    return normalizeHotstringCategoryEntry({
                        id: row.dataset.entryId || '',
                        entryIds: splitHotstringDataIdList(row.dataset.entryIds || row.dataset.entryId || ''),
                        categoryId: row.dataset.categoryId || '',
                        categoryName: row.dataset.categoryName || '',
                        abbr: row.dataset.abbr || '',
                        abbrs: parseHotstringAbbrList(row.dataset.abbrs || row.dataset.abbr || ''),
                        replacement: row.dataset.replacement || '',
                        options: row.dataset.options || '',
                        editable: row.dataset.editable !== 'false',
                        row: row
                    });
                }

                function editHotstringDuplicateEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var entry = hotstringDuplicateEntryFromButton(button);
                    if (!entry || !entry.editable) {
                        setHotstringGlobalMessage('Эту запись нельзя изменить здесь.', true);
                        return;
                    }
                    startHotstringGlobalEdit(entry);
                }

                function deleteHotstringDuplicateEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var entry = hotstringDuplicateEntryFromButton(button);
                    if (!entry || !entry.editable) {
                        setHotstringGlobalMessage('Эту запись нельзя удалить здесь.', true);
                        return;
                    }

                    if (!entry.categoryId || !entry.id) {
                        setHotstringGlobalMessage('Не удалось определить строку для удаления.', true);
                        return;
                    }

                    openConfirmModal({
                        title: 'Удаление сокращения',
                        subtitle: 'Удаление найденной записи без перехода в категорию.',
                        message: 'Сокращение «' + entry.abbr + '» -> «' + entry.replacement + '» из «' + (entry.categoryName || 'категории') + '» будет удалено.',
                        acceptText: 'Удалить',
                        danger: true
                    }, function () {
                        pendingHotstringGlobalAction = { type: 'duplicateDelete' };
                        if (entry.row) {
                            Array.prototype.slice.call(entry.row.querySelectorAll('button')).forEach(function (item) {
                                item.disabled = true;
                            });
                        }
                        setHotstringGlobalMessage('Удаляю...', false);
                        chrome.webview.postMessage('hotstring|deleteDashboardGroup|' + entry.categoryId + '|' + encodeHotstringEntryIdList(entry.entryIds || [entry.id]) + '|' + encodeURIComponent(hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : ''));
                    });
                }

                function hotstringGlobalResultsHeaderHtml() {
                    return ''
                        + '<div class="hotstring-global-results-header" aria-hidden="true">'
                        + '<div>Сокращения</div>'
                        + '<div>Текст замены</div>'
                        + '<div class="hotstring-result-trailing">'
                        + '<div>Режим срабатывания</div>'
                        + '<div>Категория</div>'
                        + '<div>Действия</div>'
                        + '</div>'
                        + '</div>';
                }

                function hotstringGlobalResultRowHtml(entry) {
                    entry = normalizeHotstringCategoryEntry(entry);
                    var readonly = !entry.editable;
                    return ''
                        + '<article class="hotstring-result-row ui-card' + (readonly ? ' is-readonly' : '') + '"'
                        + ' data-entry-id="' + escapeHtml(entry.id) + '"'
                        + ' data-entry-ids="' + escapeHtml(joinHotstringDataIdList(entry.entryIds || [entry.id])) + '"'
                        + ' data-category-id="' + escapeHtml(entry.categoryId) + '"'
                        + ' data-category-name="' + escapeHtml(entry.categoryName || entry.categoryId || '') + '"'
                        + ' data-abbr="' + escapeHtml(entry.abbr) + '"'
                        + ' data-abbrs="' + escapeHtml(formatHotstringAbbrList(entry.abbrs || [entry.abbr])) + '"'
                        + ' data-replacement="' + escapeHtml(entry.replacement) + '"'
                        + ' data-options="' + escapeHtml(entry.options) + '"'
                        + ' data-editable="' + (entry.editable ? 'true' : 'false') + '">'
                        + '<div class="hotstring-result-abbr">' + escapeHtml(entry.abbr) + '</div>'
                        + '<div class="hotstring-result-replacement">' + escapeHtml(entry.replacement) + '</div>'
                        + '<div class="hotstring-result-trailing">'
                        + '<div class="hotstring-result-mode">' + escapeHtml(entry.optionsLabel || 'Стандартный') + '</div>'
                        + '<div class="hotstring-result-category">' + escapeHtml(entry.categoryName || entry.categoryId || '') + '</div>'
                        + '<div class="hotstring-result-actions">'
                        + '<button class="hotstring-action hotstring-global-edit" type="button"' + (readonly ? ' disabled' : '') + '>Изменить</button>'
                        + '<button class="hotstring-action danger-button hotstring-global-delete" type="button"' + (readonly ? ' disabled' : '') + '>Удалить</button>'
                        + '</div>'
                        + '</div>'
                        + '</article>';
                }

                function hotstringGlobalResultEntryFromButton(button) {
                    var row = button && button.closest ? button.closest('.hotstring-result-row') : null;
                    if (!row) {
                        return null;
                    }

                    var entry = normalizeHotstringCategoryEntry({
                        id: row.dataset.entryId || '',
                        entryIds: splitHotstringDataIdList(row.dataset.entryIds || row.dataset.entryId || ''),
                        categoryId: row.dataset.categoryId || '',
                        categoryName: row.dataset.categoryName || '',
                        abbr: row.dataset.abbr || '',
                        abbrs: parseHotstringAbbrList(row.dataset.abbrs || row.dataset.abbr || ''),
                        replacement: row.dataset.replacement || '',
                        options: row.dataset.options || '',
                        editable: row.dataset.editable !== 'false'
                    });
                    entry.row = row;
                    return entry;
                }

                function editHotstringGlobalResultEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var entry = hotstringGlobalResultEntryFromButton(button);
                    if (!entry || !entry.editable) {
                        setHotstringGlobalMessage('Эту запись нельзя изменить здесь.', true);
                        return;
                    }
                    startHotstringGlobalEdit(entry);
                }

                function deleteHotstringGlobalResultEntry(button) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var entry = hotstringGlobalResultEntryFromButton(button);
                    if (!entry || !entry.editable) {
                        setHotstringGlobalMessage('Эту запись нельзя удалить здесь.', true);
                        return;
                    }
                    if (!entry.categoryId || !entry.id) {
                        setHotstringGlobalMessage('Не удалось определить строку для удаления.', true);
                        return;
                    }

                    openConfirmModal({
                        title: 'Удаление сокращения',
                        subtitle: 'Удаление найденной записи прямо из результатов поиска.',
                        message: 'Сокращение «' + entry.abbr + '» -> «' + entry.replacement + '» из «' + (entry.categoryName || 'категории') + '» будет удалено.',
                        acceptText: 'Удалить',
                        danger: true
                    }, function () {
                        pendingHotstringGlobalAction = { type: 'resultDelete' };
                        if (entry.row) {
                            Array.prototype.slice.call(entry.row.querySelectorAll('button')).forEach(function (item) {
                                item.disabled = true;
                            });
                        }
                        setHotstringGlobalMessage('Удаляю...', false);
                        chrome.webview.postMessage('hotstring|deleteDashboardGroup|' + entry.categoryId + '|' + encodeHotstringEntryIdList(entry.entryIds || [entry.id]) + '|' + encodeURIComponent(hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : ''));
                    });
                }

                function renderHotstringSearchResults(results, query) {
                    if (!hotstringGlobalResults) {
                        return;
                    }

                    if (!query) {
                        hotstringGlobalResults.innerHTML = '';
                        return;
                    }

                    if (!Array.isArray(results) || !results.length) {
                        hotstringGlobalResults.innerHTML = '<div class="hotstring-empty">Ничего не найдено.</div>';
                        return;
                    }

                    hotstringGlobalResults.innerHTML = '<div class="hotstring-results-title">Найдено: ' + results.length + '</div>'
                        + hotstringGlobalResultsHeaderHtml()
                        + results.map(hotstringGlobalResultRowHtml).join('');
                    scheduleQuickActionsRefresh();
                }

                function onHotstringDashboardClick(event) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    var toggleButton = event.target.closest ? event.target.closest('.hotstring-conflict-toggle') : null;
                    if (toggleButton) {
                        var group = toggleButton.closest('.hotstring-conflict-group');
                        var open = group ? !group.classList.contains('is-open') : false;
                        if (group) {
                            group.classList.toggle('is-open', open);
                            toggleButton.setAttribute('aria-expanded', open ? 'true' : 'false');
                        }
                        return;
                    }

                    var saveButton = event.target.closest ? event.target.closest('.hotstring-conflict-save') : null;
                    if (saveButton) {
                        saveHotstringConflictEntry(saveButton);
                        return;
                    }

                    var deleteButton = event.target.closest ? event.target.closest('.hotstring-conflict-delete') : null;
                    if (deleteButton) {
                        deleteHotstringConflictEntry(deleteButton);
                        return;
                    }

                    var duplicateEditButton = event.target.closest ? event.target.closest('.hotstring-duplicate-edit') : null;
                    if (duplicateEditButton) {
                        editHotstringDuplicateEntry(duplicateEditButton);
                        return;
                    }

                    var duplicateDeleteButton = event.target.closest ? event.target.closest('.hotstring-duplicate-delete') : null;
                    if (duplicateDeleteButton) {
                        deleteHotstringDuplicateEntry(duplicateDeleteButton);
                        return;
                    }

                    var globalEditButton = event.target.closest ? event.target.closest('.hotstring-global-edit') : null;
                    if (globalEditButton) {
                        editHotstringGlobalResultEntry(globalEditButton);
                        return;
                    }

                    var globalDeleteButton = event.target.closest ? event.target.closest('.hotstring-global-delete') : null;
                    if (globalDeleteButton) {
                        deleteHotstringGlobalResultEntry(globalDeleteButton);
                        return;
                    }
                }

                function categoryRowHtml(category, index) {
                    var id = String(category && category.id ? category.id : '');
                    var name = String(category && category.name ? category.name : id);
                    var description = String(category && category.description ? category.description : '');
                    var enabled = !!(category && category.enabled);
                    var user = !!(category && category.user);
                    var entryCount = Number(category && category.entryCount || 0);
                    var canArchive = !hotstringGlobalCategory || id !== hotstringGlobalCategory.dataset.defaultCategory;
                    return ''
                        + '<article class="topic-row ui-card ui-card--raised' + (enabled ? ' is-active' : '') + (user ? ' is-user-category' : '') + '" role="button" tabindex="0" aria-pressed="' + (enabled ? 'true' : 'false') + '" data-id="' + escapeHtml(id) + '" data-enabled="' + (enabled ? 'true' : 'false') + '">'
                        + '<div class="topic-toggle">'
                        + '<span class="topic-body">'
                        + '<span class="topic-title-line"><span class="topic-title">' + escapeHtml(name) + '</span></span>'
                        + '<span class="topic-meta-line"><span class="topic-count">' + escapeHtml(entryCountText(entryCount)) + '</span><span class="topic-state-badge">Категория неактивна</span></span>'
                        + '<span class="topic-description">' + escapeHtml(description) + '</span>'
                        + (user ? '<span class="topic-meta">Пользовательская</span>' : '')
                        + '</span>'
                        + '</div>'
                        + '<div class="topic-actions">'
                        + '<button class="topic-action topic-manage" type="button" data-id="' + escapeHtml(id) + '" data-name="' + escapeHtml(name) + '" data-entry-count="' + entryCount + '">Открыть список</button>'
                        + (canArchive ? '<button class="topic-action topic-archive secondary-button" type="button" data-id="' + escapeHtml(id) + '" data-name="' + escapeHtml(name) + '" aria-label="Отправить категорию в архив" title="В архив"></button>' : '')
                        + '</div>'
                        + '</article>';
                }

                function bindTopicControls() {
                    topicRows = Array.prototype.slice.call(document.querySelectorAll('.topic-row'));
                    topicManageButtons = Array.prototype.slice.call(document.querySelectorAll('.topic-manage'));
                    topicArchiveButtons = Array.prototype.slice.call(document.querySelectorAll('.topic-archive'));

                    topicRows.forEach(function (row) {
                        syncTopicRow(row);
                        row.addEventListener('click', function (event) {
                            var interactive = event.target.closest ? event.target.closest('button, a, input, select, textarea, [role="button"]:not(.topic-row)') : null;
                            if (interactive) {
                                return;
                            }
                            toggleTopicRow(row);
                        });
                        row.addEventListener('keydown', function (event) {
                            if (event.key !== 'Enter' && event.key !== ' ') {
                                return;
                            }
                            event.preventDefault();
                            toggleTopicRow(row);
                        });
                    });

                    topicManageButtons.forEach(function (button) {
                        button.addEventListener('click', function (event) {
                            event.preventDefault();
                            event.stopPropagation();
                            if (!isHotstringsFeatureEnabled()) {
                                setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                                return;
                            }
                            openHotstringModal(button.dataset.id, button.dataset.name, '', button.dataset.entryCount);
                        });
                    });

                    topicArchiveButtons.forEach(function (button) {
                        button.addEventListener('click', function (event) {
                            event.preventDefault();
                            event.stopPropagation();
                            if (!isHotstringsFeatureEnabled()) {
                                setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                                return;
                            }
                            var name = button.dataset.name || 'эту категорию';
                            openConfirmModal({
                                title: 'Архивирование категории',
                                subtitle: 'Перенос пользовательской категории из активного списка в архив.',
                                message: 'Категория «' + name + '» будет перемещена в архив.',
                                acceptText: 'Архивировать',
                                danger: true
                            }, function () {
                                pendingCategoryManagementAction = 'archive';
                                setHotstringGlobalMessage('Отправляю в архив...', false);
                                setArchiveMessage('', false);
                                chrome.webview.postMessage('hotstring|archiveCategory|' + button.dataset.id + '|' + encodeURIComponent(hotstringGlobalSearch ? hotstringGlobalSearch.value.trim() : ''));
                            });
                        });
                    });
                }

                function renderCategories(categories) {
                    if (!Array.isArray(categories) || !categoryGrid) {
                        return false;
                    }

                    var activeCategories = categories.filter(function (category) {
                        return category && !category.archived;
                    });
                    categoryGrid.innerHTML = activeCategories.map(categoryRowHtml).join('');
                    bindTopicControls();
                    syncHotstringsPanelInteractivity(isHotstringsFeatureEnabled());
                    scheduleQuickActionsRefresh();
                    return true;
                }

                function setHotstringMessage(text, isError) {
                    if (isHotstringCategoryModalOpen() && hotstringModalMessage) {
                        setDashboardMessage(hotstringModalMessage, text, isError);
                        return;
                    }
                    if (hotstringModalMessage && hotstringModalMessage.textContent) {
                        clearDashboardMessage(hotstringModalMessage);
                    }
                }

                function successTextForHotstringAction(action) {
                    if (!action) {
                        return '';
                    }

                    if (action.type === 'sync') {
                        return 'Сокращения сохранены';
                    }
                    if (action.type === 'add') {
                        return 'Сокращения добавлены';
                    }
                    if (action.type === 'update') {
                        return 'Изменения сохранены';
                    }
                    if (action.type === 'delete') {
                        return 'Сокращение удалено';
                    }
                    return 'Готово';
                }

                function openHotstringModal(categoryId, name, filterAbbr, entryCount) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringGlobalMessage(hotstringsDisabledMessage(), true, true);
                        return;
                    }
                    currentHotstringCategory = categoryId;
                    currentHotstringCategoryName = String(name || '').trim();
                    hotstringModalTitle.textContent = hotstringCategoryModalTitle(currentHotstringCategoryName);
                    updateHotstringModalMeta(entryCount);
                    hotstringSearch.value = filterAbbr || '';
                    syncDashboardSearchInputByInput(hotstringSearch);
                    hideHotstringForm();
                    setHotstringMessage('', false);
                    if (!renderHotstringCategoryFromCache(categoryId, name, entryCount)) {
                        currentHotstringEntries = [];
                        currentHotstringEditable = false;
                        hotstringList.innerHTML = '<div class="hotstring-empty">Загрузка...</div>';
                        hotstringAddButton.disabled = true;
                    }
                    showDashboardModal(hotstringModal, hotstringSearch);
                    var hotstringModalDialog = hotstringModal.querySelector('.hotstring-modal');
                    if (hotstringModalDialog) {
                        initDashboardSearchInputs(hotstringModalDialog);
                    }
                    chrome.webview.postMessage('hotstring|list|' + categoryId);
                    scheduleQuickActionsRefresh();
                }

                function closeHotstringModal() {
                    closeDashboardSelect();
                    hideDashboardModal(hotstringModal);
                    clearDashboardMessage(hotstringModalMessage);
                    hideHotstringForm();
                    scheduleQuickActionsRefresh();
                }

                function renderTextFileJobActions(view) {
                    if (!textFileJobActions) {
                        return;
                    }
                    currentTextFileJobId = view && view.jobId ? String(view.jobId) : '';
                    if (!currentTextFileJobId || (view && view.hideJobActions)) {
                        textFileJobActions.classList.add('is-hidden');
                        textFileJobActions.innerHTML = '';
                        return;
                    }
                    var polishing = !!(view && view.polishRunning);
                    var canOpenReview = !!(view && (view.hasSageCorrections || view.sageCheckDone));
                    var canRerun = !!(view && view.sageCheckDone && !view.needsAiCheck);
                    var html = '';
                    if (canRerun && view && view.variant === 'review') {
                        html += '<button class="primary-button text-file-job-action" type="button" data-action="polishJobSubtitle" data-job-id="'
                            + escapeHtml(currentTextFileJobId) + '"' + (polishing ? ' disabled' : '') + '>ИИ-проверка снова</button>';
                    }
                    if (canOpenReview && !(view && view.variant === 'review')) {
                        html += '<button class="secondary-button text-file-job-action" type="button" data-action="showPolishReview" data-job-id="'
                            + escapeHtml(currentTextFileJobId) + '">Правки ИИ</button>';
                    }
                    textFileJobActions.innerHTML = html;
                    textFileJobActions.classList.toggle('is-hidden', !html);
                }

                function openTextFileModal(view) {
                    if (!textFileModal || !view) {
                        return;
                    }

                    cancelTextFileVlcSeek();
                    currentTextFileContent = String(view.content || '');
                    currentTextFileTable = view.table || null;
                    currentTextFileExpandedGroups = {};
                    currentTextFileSearchContent = currentTextFileContent.toLocaleLowerCase('ru-RU');
                    currentTextFileEmptyText = view.emptyText || 'Файл пуст.';
                    textFileMatches = [];
                    textFileActiveMatch = -1;
                    textFileLastSearchQuery = '';
                    textFileLastSearchMatches = [];
                    textFileModalTitle.textContent = view.title || 'Просмотр файла';
                    var description = String(view.description || '').trim();
                    textFileModalDescription.textContent = description;
                    textFileModalDescription.classList.toggle('is-hidden', !description);
                    var hidePath = !!(view.hidePath) || !view.path;
                    textFilePath.textContent = hidePath ? '' : (view.path || '');
                    textFilePath.title = hidePath ? '' : (view.path || '');
                    var isReview = !!(view.table && view.table.variant === 'diff') || view.variant === 'review' || !!(view.hidePath && view.hideJobActions && view.variant !== 'subtitle');
                    var isSubtitle = view.variant === 'subtitle';
                    currentTextFileIsSubtitle = isSubtitle && !isReview;
                    var isEmptyReview = isReview && !currentTextFileTable;
                    var panel = textFileModalPanel || (textFileModal ? textFileModal.querySelector('.text-file-modal') : null);
                    if (panel) {
                        panel.classList.toggle('text-file-modal--review', isReview);
                        panel.classList.toggle('text-file-modal--subtitle', currentTextFileIsSubtitle);
                        panel.classList.toggle('is-empty-review', isEmptyReview);
                    }
                    renderTextFileJobActions(view);
                    if (textFileSearch) {
                        textFileSearch.value = '';
                    }
                    if (currentTextFileTable) {
                        if (currentTextFileTable.variant === 'diff') {
                            var diffGroups = Array.isArray(currentTextFileTable.groups) ? currentTextFileTable.groups : [];
                            diffGroups.forEach(function (_group, groupIndex) {
                                currentTextFileExpandedGroups[String(groupIndex)] = true;
                            });
                            if (!diffGroups.length) {
                                currentTextFileExpandedGroups['0'] = true;
                            }
                        }
                        renderTextFileTable('');
                    } else {
                        setTextFilePlainContent(currentTextFileContent || currentTextFileEmptyText, !currentTextFileContent);
                        updateTextFileSearchState(0, -1);
                    }
                    scheduleSearchInputSuggestionsRefresh();
                    var preferSearch = !isEmptyReview && (!currentTextFileJobId || view.hideJobActions);
                    showDashboardModal(textFileModal, preferSearch ? textFileSearch : null);
                    if (textFileContent) {
                        textFileContent.scrollTop = 0;
                    }
                    if (textFileTableWrap) {
                        textFileTableWrap.scrollTop = 0;
                    }
                    scheduleQuickActionsRefresh();
                }

                function closeTextFileModal() {
                    if (!textFileModal) {
                        return;
                    }

                    cancelTextFileVlcSeek();
                    closeDashboardSelect();
                    currentTextFileJobId = '';
                    currentTextFileIsSubtitle = false;
                    var panel = textFileModalPanel || (textFileModal ? textFileModal.querySelector('.text-file-modal') : null);
                    if (panel) {
                        panel.classList.remove('text-file-modal--review');
                        panel.classList.remove('text-file-modal--subtitle');
                        panel.classList.remove('is-empty-review');
                    }
                    if (textFileModalDescription) {
                        textFileModalDescription.classList.remove('is-hidden');
                    }
                    if (textFileJobActions) {
                        textFileJobActions.classList.add('is-hidden');
                        textFileJobActions.innerHTML = '';
                    }
                    hideDashboardModal(textFileModal);
                    scheduleQuickActionsRefresh();
                }

                function setTextFilePlainContent(text, isEmpty) {
                    if (!textFileContent) {
                        return;
                    }

                    if (textFileTableWrap) {
                        textFileTableWrap.classList.add('is-hidden');
                    }
                    textFileContent.classList.remove('is-hidden');
                    var value = text || '';
                    if (!isEmpty && currentTextFileIsSubtitle && value) {
                        textFileContent.innerHTML = formatTextFileSeekableHtml(value);
                    } else {
                        textFileContent.textContent = value;
                    }
                    textFileContent.classList.toggle('is-empty', !!isEmpty);
                }

                function cancelTextFileVlcSeek() {
                    if (textFileSeekTimer) {
                        clearTimeout(textFileSeekTimer);
                        textFileSeekTimer = 0;
                    }
                }

                function textFileSeekSecondsFromMs(ms) {
                    var source = Number(ms);
                    if (!isFinite(source) || source < 0) {
                        return null;
                    }
                    var backstep = Number(textFileSeekBackSeconds);
                    if (!isFinite(backstep) || backstep < 0) {
                        backstep = 0;
                    }
                    // VLC HTTP absolute seek only accepts whole seconds.
                    return Math.max(0, Math.floor((source / 1000) - backstep));
                }

                function findTextFileCueStartMsAtOffset(offset) {
                    var content = currentTextFileContent || '';
                    if (!content) {
                        return null;
                    }

                    var cuePattern = /(\d{1,2}:\d{2}:\d{2}(?:[,.]\d{1,3})?)\s*-->\s*(\d{1,2}:\d{2}:\d{2}(?:[,.]\d{1,3})?)/g;
                    var target = Math.max(0, Number(offset) || 0);
                    var bestMs = null;
                    var match;
                    while ((match = cuePattern.exec(content)) !== null) {
                        if (match.index > target) {
                            break;
                        }
                        var startMs = parseTextFileClockToMs(match[1]);
                        if (startMs !== null) {
                            bestMs = startMs;
                        }
                    }
                    return bestMs;
                }

                function resolveTextFileMatchSeekMs(match) {
                    if (!match) {
                        return null;
                    }
                    var query = textFileSearch ? textFileSearch.value.trim() : '';
                    var queryMs = parseTextFileSearchTimecodeMs(query);
                    if (queryMs !== null) {
                        return queryMs;
                    }
                    return findTextFileCueStartMsAtOffset(match.start);
                }

                function formatTextFileSeekableHtml(text) {
                    var source = String(text || '');
                    if (!currentTextFileIsSubtitle || !source) {
                        return escapeHtml(source);
                    }

                    var pattern = /(\d{1,2}:\d{2}:\d{2}(?:[,.]\d{1,3})?)/g;
                    var html = '';
                    var lastIndex = 0;
                    var match;
                    while ((match = pattern.exec(source)) !== null) {
                        html += escapeHtml(source.slice(lastIndex, match.index));
                        var clockMs = parseTextFileClockToMs(match[1]);
                        var seekSeconds = clockMs === null ? null : textFileSeekSecondsFromMs(clockMs);
                        if (seekSeconds === null) {
                            html += escapeHtml(match[1]);
                        } else {
                            html += '<button type="button" class="text-file-timecode" data-seek-seconds="'
                                + String(seekSeconds)
                                + '" title="Перейти в VLC">'
                                + escapeHtml(match[1])
                                + '</button>';
                        }
                        lastIndex = match.index + match[0].length;
                    }
                    html += escapeHtml(source.slice(lastIndex));
                    return html;
                }

                function postTextFileVlcSeek(seconds) {
                    var value = Math.floor(Number(seconds));
                    if (!isFinite(value) || value < 0) {
                        return false;
                    }
                    chrome.webview.postMessage('action|seekVlcSecond|' + String(value));
                    return true;
                }

                function scheduleTextFileVlcSeek(seconds, immediate) {
                    cancelTextFileVlcSeek();
                    var value = Math.floor(Number(seconds));
                    if (!isFinite(value) || value < 0) {
                        return;
                    }
                    if (immediate) {
                        postTextFileVlcSeek(value);
                        return;
                    }
                    textFileSeekTimer = setTimeout(function () {
                        textFileSeekTimer = 0;
                        postTextFileVlcSeek(value);
                    }, 350);
                }

                function seekTextFileVlcFromElement(element, immediate) {
                    if (!element || !currentTextFileIsSubtitle) {
                        return false;
                    }
                    if (!element.hasAttribute('data-seek-seconds')) {
                        return false;
                    }
                    var seconds = Number(element.getAttribute('data-seek-seconds'));
                    if (!isFinite(seconds) || seconds < 0) {
                        return false;
                    }
                    scheduleTextFileVlcSeek(seconds, !!immediate);
                    return true;
                }

                function onTextFileContentClick(event) {
                    if (!currentTextFileIsSubtitle || !textFileContent) {
                        return;
                    }
                    var target = event.target;
                    if (!target || !target.closest) {
                        return;
                    }
                    var seekable = target.closest('.text-file-timecode, mark.text-file-match[data-seek-seconds]');
                    if (!seekable || !textFileContent.contains(seekable)) {
                        return;
                    }
                    event.preventDefault();
                    seekTextFileVlcFromElement(seekable, true);
                }

                function renderTextFileTable(query) {
                    if (!textFileTableWrap || !currentTextFileTable) {
                        return;
                    }

                    if (textFileContent) {
                        textFileContent.classList.add('is-hidden');
                    }
                    textFileTableWrap.classList.remove('is-hidden');

                    var columns = Array.isArray(currentTextFileTable.columns) ? currentTextFileTable.columns : [];
                    var rows = Array.isArray(currentTextFileTable.rows) ? currentTextFileTable.rows : [];
                    var groups = Array.isArray(currentTextFileTable.groups) && currentTextFileTable.groups.length
                        ? currentTextFileTable.groups
                        : [{ title: '', rows: rows }];
                    var needles = buildTextFileSearchNeedles(query);
                    var needle = needles.length ? needles[0] : '';
                    var totalCount = 0;
                    var visibleCount = 0;
                    var tableClass = 'text-file-table';
                    if (currentTextFileTable.variant === 'diff') {
                        tableClass += ' text-file-table--diff';
                    }
                    var html = '<table class="' + tableClass + '"><thead><tr>';

                    columns.forEach(function (column) {
                        html += '<th>' + escapeHtml(column) + '</th>';
                    });
                    html += '</tr></thead><tbody>';

                    groups.forEach(function (group, groupIndex) {
                        var groupRows = Array.isArray(group.rows) ? group.rows : [];
                        var title = group.title || 'Без категории';
                        var titleLower = title.toLocaleLowerCase('ru-RU');
                        var titleMatches = needles.some(function (item) {
                            return titleLower.indexOf(item) !== -1;
                        });
                        var filteredRows = groupRows.filter(function (row) {
                            if (!needles.length) {
                                return true;
                            }
                            if (titleMatches) {
                                return true;
                            }
                            var hay = row.join(' ').toLocaleLowerCase('ru-RU');
                            return needles.some(function (item) {
                                return hay.indexOf(item) !== -1;
                            });
                        });
                        var expanded = !!needle || currentTextFileExpandedGroups[String(groupIndex)];

                        totalCount += groupRows.length;
                        visibleCount += filteredRows.length;
                        if (!filteredRows.length && needle) {
                            return;
                        }

                        html += '<tr class="text-file-table-group-row">';
                        html += '<td colspan="' + Math.max(columns.length, 1) + '">';
                        html += '<button class="text-file-table-group" type="button" data-group="' + groupIndex + '" aria-expanded="' + (expanded ? 'true' : 'false') + '">';
                        html += '<span class="text-file-table-group-arrow">' + (expanded ? '▾' : '▸') + '</span>';
                        html += '<span>' + escapeHtml(title) + '</span>';
                        html += '<span class="text-file-table-group-count">' + filteredRows.length + '</span>';
                        html += '</button>';
                        html += '</td></tr>';

                        if (!expanded) {
                            return;
                        }

                        filteredRows.forEach(function (row) {
                            html += '<tr>';
                            columns.forEach(function (_, index) {
                                html += '<td>' + escapeHtml(row[index] || '') + '</td>';
                            });
                            html += '</tr>';
                        });
                    });

                    html += '</tbody></table>';

                    if (!visibleCount && needle) {
                        textFileTableWrap.innerHTML = '<div class="text-file-table-empty">' + escapeHtml(needle ? 'Совпадений нет.' : currentTextFileEmptyText) + '</div>';
                        updateTextFileTableSearchState(0, totalCount, !!needle);
                        return;
                    }

                    textFileTableWrap.innerHTML = html;
                    updateTextFileTableSearchState(visibleCount, totalCount, !!needle);
                }

                function toggleTextFileTableGroup(groupIndex) {
                    if (!currentTextFileTable) {
                        return;
                    }

                    var key = String(groupIndex);
                    currentTextFileExpandedGroups[key] = !currentTextFileExpandedGroups[key];
                    renderTextFileTable(textFileSearch ? textFileSearch.value.trim() : '');
                }

                function updateTextFileTableSearchState(visibleCount, totalCount, filtered) {
                    if (textFileSearchCount) {
                        textFileSearchCount.textContent = filtered ? visibleCount + ' / ' + totalCount : String(totalCount);
                    }
                    if (textFileSearchPrev) {
                        textFileSearchPrev.disabled = true;
                    }
                    if (textFileSearchNext) {
                        textFileSearchNext.disabled = true;
                    }
                }

                function updateTextFileSearch() {
                    var query = textFileSearch ? textFileSearch.value.trim() : '';
                    var content = currentTextFileContent;

                    if (currentTextFileTable) {
                        renderTextFileTable(query);
                        keepTextFileSearchFocus();
                        return;
                    }

                    if (!content || !query) {
                        cancelTextFileVlcSeek();
                        textFileMatches = [];
                        textFileActiveMatch = -1;
                        textFileLastSearchQuery = '';
                        textFileLastSearchMatches = [];
                        setTextFilePlainContent(content || currentTextFileEmptyText, !content);
                        if (textFileContent) {
                            textFileContent.scrollTop = 0;
                        }
                        updateTextFileSearchState(0, -1);
                        keepTextFileSearchFocus();
                        return;
                    }

                    textFileMatches = findTextFileMatches(query);
                    if (!textFileMatches.length) {
                        cancelTextFileVlcSeek();
                        textFileActiveMatch = -1;
                        setTextFilePlainContent('Совпадений нет.', true);
                        updateTextFileSearchState(0, -1);
                        keepTextFileSearchFocus();
                        return;
                    }

                    if (textFileActiveMatch < 0 || textFileActiveMatch >= textFileMatches.length) {
                        textFileActiveMatch = 0;
                    }

                    updateTextFileSearchState(textFileMatches.length, textFileActiveMatch);
                    renderTextFileSearchMatch();
                    keepTextFileSearchFocus();
                }

                function parseTextFileClockToMs(value) {
                    var raw = String(value || '').trim();
                    var match = raw.match(/^(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?(?:[.,](\d{1,3}))?$/);
                    if (!match) {
                        return null;
                    }

                    var hours = 0;
                    var minutes = 0;
                    var seconds = 0;
                    if (match[3] !== undefined) {
                        hours = parseInt(match[1], 10) || 0;
                        minutes = parseInt(match[2], 10) || 0;
                        seconds = parseInt(match[3], 10) || 0;
                    } else {
                        minutes = parseInt(match[1], 10) || 0;
                        seconds = parseInt(match[2], 10) || 0;
                    }

                    if (minutes > 59 || seconds > 59) {
                        return null;
                    }

                    var millis = match[4] ? parseInt((match[4] + '000').slice(0, 3), 10) || 0 : 0;
                    return (((hours * 60) + minutes) * 60 + seconds) * 1000 + millis;
                }

                function parseTextFileSearchTimecodeMs(query) {
                    return parseTextFileClockToMs(query);
                }

                function buildTextFileSearchNeedles(query) {
                    var raw = String(query || '').trim();
                    if (!raw) {
                        return [];
                    }
                    var needles = [];
                    var seen = {};
                    function pushNeedle(value) {
                        var needle = String(value || '').toLocaleLowerCase('ru-RU');
                        if (!needle || seen[needle]) {
                            return;
                        }
                        seen[needle] = true;
                        needles.push(needle);
                    }
                    pushNeedle(raw);
                    var match = raw.match(/^(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?(?:[.,]\d{1,3})?$/);
                    if (match) {
                        var hours = 0;
                        var minutes = 0;
                        var seconds = 0;
                        if (match[3] !== undefined) {
                            hours = parseInt(match[1], 10) || 0;
                            minutes = parseInt(match[2], 10) || 0;
                            seconds = parseInt(match[3], 10) || 0;
                        } else {
                            minutes = parseInt(match[1], 10) || 0;
                            seconds = parseInt(match[2], 10) || 0;
                        }
                        var hh = String(hours).padStart(2, '0');
                        var mm = String(minutes).padStart(2, '0');
                        var ss = String(seconds).padStart(2, '0');
                        pushNeedle(hh + ':' + mm + ':' + ss);
                        pushNeedle(mm + ':' + ss);
                        pushNeedle(String(minutes) + ':' + ss);
                        pushNeedle(hh + ':' + mm + ':' + ss + ',');
                        pushNeedle(hh + ':' + mm + ':' + ss + '.');
                    }
                    return needles;
                }

                function findTextFileTimecodeIntervalMatches(queryMs) {
                    var matches = [];
                    var content = currentTextFileContent || '';
                    if (!content || queryMs === null || queryMs === undefined || isNaN(queryMs)) {
                        return matches;
                    }

                    var cuePattern = /(\d{1,2}:\d{2}:\d{2}(?:[,.]\d{1,3})?)\s*-->\s*(\d{1,2}:\d{2}:\d{2}(?:[,.]\d{1,3})?)/g;
                    var match;
                    while ((match = cuePattern.exec(content)) !== null) {
                        var startMs = parseTextFileClockToMs(match[1]);
                        var endMs = parseTextFileClockToMs(match[2]);
                        if (startMs === null || endMs === null) {
                            continue;
                        }
                        if (queryMs < startMs || queryMs > endMs) {
                            continue;
                        }
                        matches.push({ start: match.index, end: match.index + match[0].length });
                    }
                    return matches;
                }

                function findTextFileMatches(query) {
                    var matches = [];
                    var haystack = currentTextFileSearchContent;
                    var queryMs = parseTextFileSearchTimecodeMs(query);
                    if (queryMs !== null) {
                        matches = findTextFileTimecodeIntervalMatches(queryMs);
                        textFileLastSearchQuery = '';
                        textFileLastSearchMatches = [];
                        return matches;
                    }

                    var needles = buildTextFileSearchNeedles(query);
                    if (!needles.length) {
                        textFileLastSearchQuery = '';
                        textFileLastSearchMatches = [];
                        return matches;
                    }

                    var primary = needles[0];
                    var extendsPreviousQuery = textFileLastSearchQuery && primary.indexOf(textFileLastSearchQuery) === 0 && needles.length === 1;
                    if (extendsPreviousQuery && !textFileLastSearchMatches.length) {
                        textFileLastSearchQuery = primary;
                        return matches;
                    }

                    if (extendsPreviousQuery && textFileLastSearchMatches.length) {
                        textFileLastSearchMatches.forEach(function (match) {
                            if (haystack.slice(match.start, match.start + primary.length) === primary) {
                                matches.push({ start: match.start, end: match.start + primary.length });
                            }
                        });
                        textFileLastSearchQuery = primary;
                        textFileLastSearchMatches = matches;
                        return matches;
                    }

                    needles.forEach(function (needle) {
                        var index = 0;
                        while (needle && index < haystack.length) {
                            var matchIndex = haystack.indexOf(needle, index);
                            if (matchIndex === -1) {
                                break;
                            }
                            matches.push({ start: matchIndex, end: matchIndex + needle.length });
                            index = matchIndex + Math.max(needle.length, 1);
                        }
                    });

                    matches.sort(function (a, b) {
                        return a.start - b.start || b.end - a.end;
                    });
                    var unique = [];
                    var lastStart = -1;
                    matches.forEach(function (match) {
                        if (match.start === lastStart) {
                            return;
                        }
                        unique.push(match);
                        lastStart = match.start;
                    });

                    textFileLastSearchQuery = primary;
                    textFileLastSearchMatches = unique;
                    return unique;
                }

                function updateTextFileSearchState(count, activeIndex) {
                    if (textFileSearchCount) {
                        textFileSearchCount.textContent = count ? (activeIndex + 1) + ' / ' + count : '0';
                    }
                    if (textFileSearchPrev) {
                        textFileSearchPrev.disabled = count < 2;
                    }
                    if (textFileSearchNext) {
                        textFileSearchNext.disabled = count < 2;
                    }
                }

                function moveTextFileMatch(delta) {
                    if (!textFileMatches.length) {
                        return;
                    }

                    textFileActiveMatch = (textFileActiveMatch + delta + textFileMatches.length) % textFileMatches.length;
                    updateTextFileSearchState(textFileMatches.length, textFileActiveMatch);
                    renderTextFileSearchMatch();
                    keepTextFileSearchFocus();
                }

                function renderTextFileSearchMatch() {
                    if (!textFileContent || !textFileMatches.length || textFileActiveMatch < 0) {
                        return;
                    }

                    var match = textFileMatches[textFileActiveMatch];
                    var start = textFileSnippetStart(match.start);
                    var end = textFileSnippetEnd(match.end);
                    if (start > match.start) {
                        start = match.start;
                    }
                    var html = '';
                    var seekMs = currentTextFileIsSubtitle ? resolveTextFileMatchSeekMs(match) : null;
                    var seekSeconds = seekMs === null ? null : textFileSeekSecondsFromMs(seekMs);

                    if (start > 0) {
                        html += '<span class="text-file-ellipsis">... выше ...</span>\n';
                    }
                    html += formatTextFileSeekableHtml(currentTextFileContent.slice(start, match.start));
                    html += '<mark class="text-file-match"';
                    if (seekSeconds !== null) {
                        html += ' data-seek-seconds="' + String(seekSeconds) + '" title="Перейти в VLC"';
                    }
                    html += '>' + escapeHtml(currentTextFileContent.slice(match.start, match.end)) + '</mark>';
                    html += formatTextFileSeekableHtml(currentTextFileContent.slice(match.end, end));
                    if (end < currentTextFileContent.length) {
                        html += '\n<span class="text-file-ellipsis">... ниже ...</span>';
                    }

                    textFileContent.classList.remove('is-empty');
                    textFileContent.innerHTML = html;
                    scrollTextFileMatchIntoView();
                }

                function scrollTextFileMatchIntoView() {
                    if (!textFileContent) {
                        return;
                    }

                    var mark = textFileContent.querySelector('mark.text-file-match');
                    if (!mark) {
                        textFileContent.scrollTop = 0;
                        return;
                    }

                    requestAnimationFrame(function () {
                        try {
                            mark.scrollIntoView({ block: 'center', inline: 'nearest' });
                        } catch (error) {
                            var top = Math.max(0, mark.offsetTop - Math.floor(textFileContent.clientHeight / 3));
                            textFileContent.scrollTop = top;
                        }
                    });
                }

                function textFileSnippetStart(index) {
                    var target = Math.max(0, index - textFileSearchContextBefore);
                    if (target === 0) {
                        return 0;
                    }

                    var lineStart = currentTextFileContent.lastIndexOf('\n', target);
                    if (lineStart !== -1) {
                        return lineStart + 1;
                    }

                    return target;
                }

                function textFileSnippetEnd(index) {
                    var target = Math.min(currentTextFileContent.length, index + textFileSearchContextAfter);
                    if (target === currentTextFileContent.length) {
                        return target;
                    }

                    var lineEnd = currentTextFileContent.indexOf('\n', target);
                    if (lineEnd !== -1) {
                        return lineEnd;
                    }

                    return target;
                }

                function keepTextFileSearchFocus() {
                    if (!textFileSearch) {
                        return;
                    }

                    setTimeout(function () {
                        try {
                            textFileSearch.focus({ preventScroll: true });
                        } catch (error) {
                            textFileSearch.focus();
                        }
                    }, 0);
                }

                function syncHotstringAddButtonVisibility() {
                    if (!hotstringAddButton || !hotstringForm) {
                        return;
                    }
                    hotstringAddButton.classList.toggle('is-hidden', !hotstringForm.classList.contains('is-hidden'));
                }

                function showHotstringForm(entry) {
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringMessage(hotstringsDisabledMessage(), true);
                        return;
                    }
                    if (!currentHotstringEditable) {
                        return;
                    }

                    currentHotstringEditGroup = entry
                        ? findHotstringExpansionGroup(currentHotstringEntries, entry)
                        : null;
                    hotstringEntryId.value = currentHotstringEditGroup ? currentHotstringEditGroup.id : '';
                    hotstringAbbr.value = currentHotstringEditGroup
                        ? formatHotstringAbbrList(currentHotstringEditGroup.abbrs || [currentHotstringEditGroup.abbr])
                        : '';
                    hotstringReplacement.value = entry ? entry.replacement : '';
                    syncDashboardSearchInputByInput(hotstringReplacement);
                    setHotstringOptionsPanel(hotstringOptionsPanel, entry ? entry.options : '', false);
                    updateHotstringModeHelp();
                    hotstringSaveButton.textContent = entry ? 'Сохранить' : 'Добавить';
                    hotstringForm.classList.remove('is-hidden');
                    syncHotstringAddButtonVisibility();
                    setHotstringMessage('', false);
                    setTimeout(function () {
                        if (hotstringForm.scrollIntoView) {
                            hotstringForm.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
                        }
                        hotstringAbbr.focus();
                        hotstringAbbr.select();
                        scheduleQuickActionsRefresh();
                    }, 0);
                }

                function hideHotstringForm() {
                    currentHotstringEditGroup = null;
                    hotstringEntryId.value = '';
                    hotstringAbbr.value = '';
                    hotstringReplacement.value = '';
                    syncDashboardSearchInputByInput(hotstringReplacement);
                    setHotstringOptionsPanel(hotstringOptionsPanel, '', false);
                    cancelHotstringDemo(hotstringModeExample);
                    updateHotstringModeHelp();
                    hotstringForm.classList.add('is-hidden');
                    syncHotstringAddButtonVisibility();
                    scheduleQuickActionsRefresh();
                }

                function updateHotstringModeHelpForPanel(panel, helpEl, demoEl, abbrInput, replacementInput) {
                    if (!panel) {
                        return;
                    }

                    var value = panel.dataset.hotstringOptionsValue;
                    if (value === undefined) {
                        value = syncHotstringOptionsFromPanel(panel);
                    }
                    var abbr = abbrInput ? abbrInput.value : '';
                    var replacement = replacementInput ? replacementInput.value : '';
                    renderHotstringPreview(demoEl, helpEl, null, value, abbr, replacement);
                }

                function updateHotstringModeHelp() {
                    updateHotstringModeHelpForPanel(hotstringGlobalOptionsPanel, hotstringGlobalModeHelp, hotstringGlobalModeExample, hotstringGlobalAbbr, hotstringGlobalReplacement);
                    updateHotstringModeHelpForPanel(hotstringOptionsPanel, hotstringModeHelp, hotstringModeExample, hotstringAbbr, hotstringReplacement);
                }

                function hotstringRowHtml(entry) {
                    var readonly = !currentHotstringEditable || !entry.editable;
                    var searchText = (entry.abbrs || [entry.abbr]).join(' ') + ' ' + entry.replacement + ' ' + entry.optionsLabel;
                    return ''
                        + '<article class="hotstring-result-row hotstring-category-result-row ui-card' + (readonly ? ' is-readonly' : '') + '"'
                        + ' data-id="' + escapeHtml(entry.id) + '"'
                        + ' data-entry-ids="' + escapeHtml(joinHotstringDataIdList(entry.entryIds || [entry.id])) + '"'
                        + ' data-abbrs="' + escapeHtml(formatHotstringAbbrList(entry.abbrs || [entry.abbr])) + '"'
                        + ' data-search="' + escapeHtml(searchText.toLowerCase()) + '">'
                        + '<div class="hotstring-result-abbr">' + escapeHtml(entry.abbr) + '</div>'
                        + '<div class="hotstring-result-replacement">' + escapeHtml(entry.replacement) + '</div>'
                        + '<div class="hotstring-result-trailing">'
                        + '<div class="hotstring-result-mode">' + escapeHtml(entry.optionsLabel || 'Стандартный') + '</div>'
                        + '<div class="hotstring-result-actions">'
                        + '<button class="hotstring-action hotstring-edit" type="button"' + (readonly ? ' disabled' : '') + '>Изменить</button>'
                        + '<button class="hotstring-action danger-button hotstring-delete" type="button"' + (readonly ? ' disabled' : '') + '>Удалить</button>'
                        + '</div>'
                        + '</div>'
                        + '</article>';
                }

                function hotstringListHeaderHtml() {
                    return ''
                        + '<div class="hotstring-global-results-header hotstring-category-results-header" aria-hidden="true">'
                        + '<div>Сокращения</div>'
                        + '<div>Текст замены</div>'
                        + '<div class="hotstring-result-trailing">'
                        + '<div>Режим срабатывания</div>'
                        + '<div>Действия</div>'
                        + '</div>'
                        + '</div>';
                }

                function renderHotstringEntries() {
                    if (!currentHotstringEntries.length) {
                        hotstringList.innerHTML = '<div class="hotstring-empty">В этой категории нет доступных сокращений.</div>';
                        scheduleQuickActionsRefresh();
                        return;
                    }

                    currentHotstringDisplayEntries = groupHotstringEntries(currentHotstringEntries);
                    hotstringList.innerHTML = hotstringListHeaderHtml() + currentHotstringDisplayEntries.map(hotstringRowHtml).join('');
                    bindHotstringRows();
                    filterHotstrings();
                    scheduleQuickActionsRefresh();
                }

                function hotstringTypingConflictEntries(abbr, options, excludedEntry) {
                    var abbrs = Array.isArray(abbr) ? abbr : parseHotstringAbbrList(abbr);
                    options = options != null ? options : '';
                    if (!abbrs.length) {
                        return [];
                    }

                    var matches = [];
                    var seen = {};
                    abbrs.forEach(function (itemAbbr) {
                        currentHotstringSearchEntries.forEach(function (entry) {
                            if (!entry || entry.disabled) {
                                return;
                            }
                            if (hotstringEntryIsExcluded(entry, excludedEntry)) {
                                return;
                            }
                            if (!hotstringAbbrConflict(itemAbbr, options, entry.abbr, entry.options || '')) {
                                return;
                            }
                            var key = String(entry.categoryId || '') + '|' + String(entry.id || '');
                            if (seen[key]) {
                                return;
                            }
                            seen[key] = true;
                            matches.push(entry);
                        });
                    });
                    return matches;
                }

                function hotstringEntryDuplicateInCurrentCategory(abbr, options, excludedId) {
                    var abbrs = parseHotstringAbbrList(abbr);
                    options = options != null ? options : '';
                    if (!abbrs.length) {
                        return null;
                    }

                    if (hotstringAbbrListHasInternalDuplicates(abbrs)) {
                        return { abbr: formatHotstringAbbrList(abbrs), replacement: '', categoryName: '' };
                    }

                    var excludedEntry = currentHotstringEditGroup
                        || (excludedId ? currentHotstringEntries.find(function (entry) {
                            return entry && entry.id === excludedId;
                        }) || null : null);
                    if (excludedEntry && excludedId && !excludedEntry.entryIds) {
                        excludedEntry = findHotstringExpansionGroup(currentHotstringEntries, excludedEntry);
                    }

                    var matches = hotstringTypingConflictEntries(abbrs, options, excludedEntry);
                    return matches.length ? matches[0] : null;
                }

                function hotstringRowEntryFromDataset(row) {
                    if (!row) {
                        return null;
                    }

                    var rowEntryIds = splitHotstringDataIdList(row.dataset.entryIds || row.dataset.id || '');
                    var entry = currentHotstringDisplayEntries.find(function (item) {
                        var itemIds = item.entryIds || [item.id];
                        return rowEntryIds.some(function (rowId) {
                            return itemIds.indexOf(rowId) !== -1;
                        });
                    });
                    if (entry) {
                        return entry;
                    }

                    return normalizeHotstringGroupedEntry({
                        id: row.dataset.id || rowEntryIds[0] || '',
                        entryIds: rowEntryIds,
                        abbrs: parseHotstringAbbrList(row.dataset.abbrs || ''),
                        abbr: row.dataset.abbrs || '',
                        replacement: '',
                        options: '',
                        editable: true
                    });
                }

                function bindHotstringRows() {
                    Array.prototype.slice.call(hotstringList.querySelectorAll('.hotstring-category-result-row')).forEach(function (row) {
                        var editButton = row.querySelector('.hotstring-edit');
                        var deleteButton = row.querySelector('.hotstring-delete');
                        var entry = hotstringRowEntryFromDataset(row);

                        if (editButton && entry) {
                            editButton.addEventListener('click', function () {
                                showHotstringForm(entry);
                            });
                        }

                        if (deleteButton && entry) {
                            deleteButton.addEventListener('click', function () {
                                if (!isHotstringsFeatureEnabled()) {
                                    setHotstringMessage(hotstringsDisabledMessage(), true);
                                    return;
                                }
                                openConfirmModal({
                                    title: 'Удаление сокращения',
                                    subtitle: 'Удаление записи из списка сокращений выбранной категории.',
                                    message: 'Сокращения «' + entry.abbr + '» будут удалены.',
                                    acceptText: 'Удалить',
                                    danger: true
                                }, function () {
                                    pendingHotstringAction = { type: 'delete', abbr: entry.abbr };
                                    setHotstringMessage('Удаляю...', false);
                                    chrome.webview.postMessage('hotstring|deleteGroup|' + currentHotstringCategory + '|' + encodeHotstringEntryIdList(entry.entryIds || [entry.id]));
                                });
                            });
                        }
                    });
                }

                function filterHotstrings() {
                    var query = hotstringSearch.value.trim().toLowerCase();
                    var rows = Array.prototype.slice.call(hotstringList.querySelectorAll('.hotstring-category-result-row'));
                    var visibleCount = 0;
                    rows.forEach(function (row) {
                        var visible = query === '' || row.dataset.search.indexOf(query) !== -1;
                        row.classList.toggle('is-hidden', !visible);
                        if (visible) {
                            visibleCount++;
                        }
                    });

                    var emptyEl = hotstringList.querySelector('.hotstring-search-empty');
                    if (query && rows.length && visibleCount === 0) {
                        if (!emptyEl) {
                            emptyEl = document.createElement('div');
                            emptyEl.className = 'hotstring-empty hotstring-search-empty';
                            hotstringList.appendChild(emptyEl);
                        }
                        emptyEl.textContent = 'Ничего не найдено по запросу «' + hotstringSearch.value.trim() + '».';
                    } else if (emptyEl) {
                        emptyEl.remove();
                    }
                }

                function handleHotstringCategory(data) {
                    if (!data || data.type !== 'hotstringCategory') {
                        return;
                    }

                    var responseCategoryId = data.categoryId || currentHotstringCategory;
                    cacheHotstringCategoryResponse(data);
                    if (responseCategoryId && currentHotstringCategory && responseCategoryId !== currentHotstringCategory) {
                        return;
                    }

                    currentHotstringCategory = responseCategoryId || currentHotstringCategory;
                    currentHotstringCategoryName = String(data.name || currentHotstringCategoryName || '').trim();
                    currentHotstringEntries = Array.isArray(data.entries) ? data.entries : [];
                    currentHotstringEditable = !!data.editable;
                    hotstringModalTitle.textContent = hotstringCategoryModalTitle(currentHotstringCategoryName);
                    updateHotstringModalMeta(typeof data.totalCount === 'number' ? data.totalCount : currentHotstringEntries.length);
                    hotstringAddButton.disabled = !currentHotstringEditable;

                    if (data.ok && pendingHotstringAction) {
                        hotstringSearch.value = '';
                        hotstringList.scrollTop = 0;
                        hideHotstringForm();
                    }

                    renderHotstringEntries();
                    scheduleSearchInputSuggestionsRefresh();

                    if (data.rebuildStarted) {
                        hideHotstringForm();
                        hotstringAddButton.disabled = true;
                        setHotstringMessage(data.message || 'Сохранено. TypeMate пересобирается и перезапустится.', false);
                        return;
                    }

                    if (data.ok && pendingHotstringAction) {
                        setHotstringMessage(successTextForHotstringAction(pendingHotstringAction), false);
                        pendingHotstringAction = null;
                        requestHotstringDashboard(true);
                        return;
                    }

                    if (!data.ok) {
                        pendingHotstringAction = null;
                        setHotstringMessage(data.message || 'Не удалось сохранить.', true);
                        return;
                    }

                    setHotstringMessage(data.message || '', false);
                }

                function submitHotstringForm(event) {
                    event.preventDefault();
                    if (!isHotstringsFeatureEnabled()) {
                        setHotstringMessage(hotstringsDisabledMessage(), true);
                        return;
                    }
                    if (!currentHotstringEditable) {
                        return;
                    }

                    var abbrs = parseHotstringAbbrList(hotstringAbbr.value);
                    var replacement = hotstringReplacement.value.trim();
                    var options = hotstringFormOptionsValue(hotstringOptionsPanel, hotstringOptions);
                    var id = hotstringEntryId.value;
                    var encodedAbbrs = encodeHotstringAbbrList(abbrs);
                    var action = id ? 'sync' : 'add';
                    var message = 'hotstring|' + action + '|' + currentHotstringCategory + '|';
                    pendingHotstringAction = { type: action, abbr: formatHotstringAbbrList(abbrs) };

                    if (!abbrs.length || !replacement) {
                        pendingHotstringAction = null;
                        setHotstringMessage('Введите хотя бы одно сокращение и текст замены.', true);
                        return;
                    }

                    var duplicate = hotstringEntryDuplicateInCurrentCategory(abbrs.join(', '), options, id);
                    if (duplicate) {
                        pendingHotstringAction = null;
                        setHotstringMessage('Такое сокращение уже используется: «' + duplicate.abbr + '» (' + (duplicate.categoryName || duplicate.categoryId || 'категория') + ').', true);
                        return;
                    }

                    if (id) {
                        message += encodeHotstringEntryIdList((currentHotstringEditGroup && currentHotstringEditGroup.entryIds) || [id]) + '|';
                    }

                    message += encodedAbbrs
                        + '|' + encodeURIComponent(replacement)
                        + '|' + encodeURIComponent(options);

                    setHotstringMessage('Сохраняю...', false);
                    chrome.webview.postMessage(message);
                }

        )"
    }
}
