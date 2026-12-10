; Dashboard WebView script: search inputs with clear button and inline Tab suggestions.
class DashboardScriptSearchInputs {
    static Part() {
        return "
        (
                var searchInputSuggestionCache = {};
                var searchInputSuggestionsRefreshTimer = null;
                var dashboardInlineCompletions = new WeakMap();
                var inlineSuggestionInputIds = ['hotstringGlobalReplacement', 'hotstringReplacement', 'textFileSearch'];
                var clearOnlyInputIds = ['hotstringGlobalAbbr', 'hotstringAbbr'];
                var dashboardBrandSuggestion = createHotstringBrandSource('dashboard|brandNames', function () {
                    dashboardInlineCompletions.get(document.activeElement)?.();
                });

                function normalizeSearchSuggestionKey(value) {
                    return String(value == null ? '' : value).trim().toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
                }

                function findInlineSearchSuggestion(raw, suggestions) {
                    var typed = normalizeSearchSuggestionKey(raw);
                    if (!typed || raw !== raw.trim()) {
                        return '';
                    }
                    for (var index = 0; index < suggestions.length; index += 1) {
                        var candidate = suggestions[index];
                        var key = candidate && typeof candidate === 'object' ? candidate.key : normalizeSearchSuggestionKey(candidate);
                        var value = candidate && typeof candidate === 'object' ? candidate.value : String(candidate || '');
                        if (key.indexOf(typed) === 0 && key.length > typed.length) {
                            return value;
                        }
                    }
                    return '';
                }

                function uniqueSortedSuggestions(values) {
                    var seen = {};
                    var result = [];
                    (Array.isArray(values) ? values : []).forEach(function (value) {
                        var raw = String(value || '').trim();
                        if (!raw) {
                            return;
                        }
                        var key = normalizeSearchSuggestionKey(raw);
                        if (seen[key]) {
                            return;
                        }
                        seen[key] = true;
                        // Precompute keys so Tab matching stays O(n) without locale work per keystroke.
                        result.push({ value: raw, key: key });
                    });
                    return result;
                }

                function seedTranscriptAutocorrectSearchSuggestions(entries) {
                    invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                }

                function seedTranscriptFillerSearchSuggestions(entries) {
                    invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                }

                function invalidateSearchInputSuggestionCache(inputId) {
                    if (!inputId) {
                        return;
                    }
                    delete searchInputSuggestionCache[inputId];
                }

                function collectHotstringReplacementSuggestions() {
                    var values = [];
                    if (Array.isArray(currentHotstringSearchIndex)) {
                        currentHotstringSearchIndex.forEach(function (record) {
                            var entry = record && record.entry ? record.entry : null;
                            if (entry && entry.replacement) {
                                values.push(entry.replacement);
                            }
                        });
                    }
                    return uniqueSortedSuggestions(values);
                }

                function collectHotstringModalReplacementSuggestions() {
                    return uniqueSortedSuggestions((Array.isArray(currentHotstringEntries) ? currentHotstringEntries : []).map(function (entry) {
                        return entry && entry.replacement;
                    }));
                }

                function collectHotstringGlobalSearchSuggestions() {
                    var values = [];
                    if (Array.isArray(currentHotstringSearchIndex)) {
                        currentHotstringSearchIndex.forEach(function (record) {
                            var entry = record && record.entry ? record.entry : null;
                            if (!entry) {
                                return;
                            }
                            values.push(entry.abbr, entry.replacement, entry.categoryName || entry.categoryId);
                        });
                    }
                    if (Array.isArray(currentHotstringCategories)) {
                        currentHotstringCategories.forEach(function (category) {
                            values.push(category && (category.name || category.id));
                        });
                    }
                    return uniqueSortedSuggestions(values);
                }

                function collectNameCollectionSearchSuggestions() {
                    if (typeof allDictionarySearchNames !== 'function') {
                        return [];
                    }
                    return uniqueSortedSuggestions(allDictionarySearchNames());
                }

                function collectHotstringModalSearchSuggestions() {
                    return uniqueSortedSuggestions((Array.isArray(currentHotstringEntries) ? currentHotstringEntries : []).map(function (entry) {
                        return [entry && entry.abbr, entry && entry.replacement];
                    }).reduce(function (flat, pair) {
                        return flat.concat(pair);
                    }, []));
                }

                function collectHotkeySearchSuggestions() {
                    return uniqueSortedSuggestions(Array.prototype.slice.call(document.querySelectorAll('.hotkey-row')).map(function (row) {
                        var title = row.querySelector('h3');
                        return [(title && title.textContent) || ''].concat(Array.from(row.querySelectorAll('kbd'), function (key) {
                            return key.textContent;
                        }));
                    }).reduce(function (flat, parts) {
                        return flat.concat(parts);
                    }, []));
                }

                function collectTranscriptRulesSearchSuggestions() {
                    var values = [];
                    var autocorrectRoot = document.getElementById('transcriptAutocorrectList');
                    if (autocorrectRoot) {
                        Array.prototype.slice.call(autocorrectRoot.querySelectorAll('.transcript-autocorrect-item')).forEach(function (item) {
                            values.push(item.dataset.originalSource || '', item.dataset.originalReplacement || '');
                        });
                    }
                    var fillerRoot = document.getElementById('transcriptFillerList');
                    if (fillerRoot) {
                        Array.prototype.slice.call(fillerRoot.querySelectorAll('.transcript-filler-item')).forEach(function (item) {
                            values.push(item.dataset.original || '');
                        });
                    }
                    var punctuationRoot = document.getElementById('punctuationCommaList');
                    if (punctuationRoot) {
                        Array.prototype.slice.call(punctuationRoot.querySelectorAll('.punctuation-comma-row')).forEach(function (row) {
                            var title = row.querySelector('.setting-title');
                            var description = row.querySelector('.setting-description');
                            values.push(title ? title.textContent : '', description ? description.textContent : '');
                        });
                        Array.prototype.slice.call(punctuationRoot.querySelectorAll('.punctuation-comma-group')).forEach(function (group) {
                            values.push(group.dataset.search || '');
                        });
                    }
                    var styleRoot = document.getElementById('transcriptStyleList');
                    if (styleRoot) {
                        Array.prototype.slice.call(styleRoot.querySelectorAll('.transcript-style-rule-group')).forEach(function (group) {
                            values.push(group.dataset.canonical || '');
                            var variantsSection = group.querySelector('.transcript-style-automatic-section');
                            var context = group.querySelector('.transcript-style-rule-context');
                            String(variantsSection ? variantsSection.dataset.variants : '').split(/,\s*/).forEach(function (variant) {
                                values.push(variant);
                            });
                            String(context ? context.textContent : '').split(/,\s*/).forEach(function (category) {
                                values.push(category);
                            });
                            Array.prototype.slice.call(group.querySelectorAll('.transcript-style-manual-item')).forEach(function (item) {
                                var variantInput = item.querySelector('.transcript-style-variant-input');
                                var canonicalInput = item.querySelector('.transcript-style-canonical-input');
                                values.push(variantInput ? variantInput.value : '', canonicalInput ? canonicalInput.value : '');
                            });
                        });
                    }
                    return uniqueSortedSuggestions(values);
                }


                function collectTextFileSearchSuggestions() {
                    var content = String(typeof currentTextFileContent === 'string' ? currentTextFileContent : '');
                    if (!content) {
                        return [];
                    }
                    var seen = {};
                    var words = [];
                    content.split(/[^0-9A-Za-zА-Яа-яЁё«»""]+/).forEach(function (word) {
                        var raw = String(word || '').trim();
                        if (raw.length < 2) {
                            return;
                        }
                        var key = normalizeSearchSuggestionKey(raw);
                        if (seen[key] || words.length >= 400) {
                            return;
                        }
                        seen[key] = raw;
                        words.push(raw);
                    });
                    return words.sort(function (left, right) {
                        return normalizeSearchSuggestionKey(left).localeCompare(normalizeSearchSuggestionKey(right), 'ru');
                    });
                }

                function searchSuggestionsForInput(input) {
                    if (!input || !input.id) {
                        return [];
                    }
                    switch (input.id) {
                        case 'hotstringGlobalReplacement':
                            return collectHotstringReplacementSuggestions();
                        case 'hotstringReplacement':
                            return collectHotstringModalReplacementSuggestions();
                        case 'hotstringGlobalSearch':
                            return collectHotstringGlobalSearchSuggestions();
                        case 'nameCollectionSearch':
                        case 'nameCollectionModalSearch':
                            return collectNameCollectionSearchSuggestions();
                        case 'hotstringSearch':
                            return collectHotstringModalSearchSuggestions();
                        case 'hotkeySearch':
                            return collectHotkeySearchSuggestions();
                        case 'transcriptRulesSearch':
                            return collectTranscriptRulesSearchSuggestions();
                        case 'textFileSearch':
                            return collectTextFileSearchSuggestions();
                        default:
                            return collectDashboardSectionSuggestions(input.id);
                    }
                }

                function collectDashboardSectionSuggestions(inputId) {
                    var sections = inputId === 'dashboardSearch' ? dashboardSearchSections
                        : dashboardSearchSections.filter(function (section) { return sectionSearchInput(section)?.id === inputId; });
                    var names = [];
                    sections.forEach(function (section) {
                        var panel = document.getElementById(section.id);
                        if (!panel) return;
                        panel.querySelectorAll(section.rows).forEach(function (row) {
                            names.push(sectionSearchRowTitle(section, row));
                        });
                    });
                    return uniqueSortedSuggestions(names);
                }

                function dashboardFieldCompletion(input) {
                    var source = input.dataset.inlineSource || input.id;
                    if (source === 'participantName') {
                        return participantNameCompletions(input.value, allDictionarySearchNames(input), referenceNameIndex)[0] || '';
                    }
                    var key = source === 'names' ? 'nameCollectionSearch'
                        : source === 'shortcutReplacement' ? 'hotstringGlobalReplacement' : source;
                    var choices = searchInputSuggestionCache[key];
                    if (!choices) {
                        if (source === 'names') choices = collectNameCollectionSearchSuggestions();
                        else if (source === 'style') {
                            var list = document.getElementById('transcriptStyleCanonicalOptions');
                            choices = uniqueSortedSuggestions(Array.from(list?.options || [], function (option) { return option.value; }));
                        } else if (source === 'shortcutReplacement') choices = collectHotstringReplacementSuggestions();
                        else choices = searchSuggestionsForInput(input);
                        searchInputSuggestionCache[key] = choices;
                    }
                    var typed = normalizeSearchSuggestionKey(input.value);
                    if ((source === 'names' || source === 'style') && choices.some(function (choice) { return choice.key === typed; }))
                        return '';

                    var local = findInlineSearchSuggestion(input.value, choices);
                    if (local) return local;
                    return source === 'hotstringGlobalReplacement' || source === 'hotstringReplacement'
                        || source === 'shortcutReplacement' || source === 'style'
                        ? dashboardBrandSuggestion(input.value) : '';
                }

                function refreshSearchInputSuggestions(input) {
                    if (!input || !input.id) {
                        return;
                    }
                    invalidateSearchInputSuggestionCache(input.id);
                    dashboardInlineCompletions.get(input)?.();
                }

                function scheduleSearchInputSuggestionsRefresh() {
                    clearTimeout(searchInputSuggestionsRefreshTimer);
                    searchInputSuggestionsRefreshTimer = setTimeout(function () {
                        Array.prototype.slice.call(document.querySelectorAll('.search-input-shell input')).forEach(function (input) {
                            if (!input || !input.id) {
                                return;
                            }
                            if (searchInputSuggestionCache[input.id]) {
                                return;
                            }
                            refreshSearchInputSuggestions(input);
                        });
                    }, 120);
                }

                function inlineHintLineElement(inlineHint) {
                    if (!inlineHint) {
                        return null;
                    }

                    var line = inlineHint.querySelector('.inline-hint-line');
                    if (!line) {
                        inlineHint.textContent = '';
                        line = document.createElement('span');
                        line.className = 'inline-hint-line';
                        line.setAttribute('aria-hidden', 'true');
                        inlineHint.appendChild(line);
                    }
                    return line;
                }

                function syncInlineHintLayout(input, inlineHint, hasSuggestion) {
                    if (!input || !inlineHint) {
                        return;
                    }

                    var line = inlineHint.querySelector('.inline-hint-line');
                    if (!hasSuggestion || !line) {
                        if (line) {
                            line.style.transform = '';
                        }
                        return;
                    }

                    line.style.transform = 'translate3d(' + (-input.scrollLeft) + 'px, 0, 0)';
                }

                function clearInlineHintContent(inlineHint) {
                    if (!inlineHint) {
                        return;
                    }

                    var line = inlineHint.querySelector('.inline-hint-line');
                    if (line) {
                        line.textContent = '';
                        line.style.transform = '';
                    } else {
                        inlineHint.textContent = '';
                    }
                }

                function clearDashboardSearchInput(shell, input) {
                    if (!input || input.disabled) {
                        return;
                    }
                    input.value = '';
                    syncDashboardSearchInputState(shell);
                    input.dispatchEvent(new Event('input', { bubbles: true }));
                    input.focus();
                }

                function shellHasInlineSuggestion(shell) {
                    return !!(shell && shell.dataset.inlineSuggestionEnabled !== '0');
                }

                function syncDashboardSearchInputState(shell) {
                    var input = shell.querySelector('input');
                    var clearButton = shell.querySelector('.input-clear');
                    if (!input) {
                        return;
                    }
                    var hasValue = !!String(input.value || '').length;
                    shell.classList.toggle('has-value', hasValue);
                    shell.classList.toggle('has-clear', hasValue);
                    if (clearButton) {
                        clearButton.hidden = !hasValue || !!input.disabled;
                    }
                }

                function syncDashboardSearchInputByInput(input) {
                    if (!input) {
                        return;
                    }

                    var shell = input.closest('.search-input-shell');
                    if (shell) {
                        syncDashboardSearchInputState(shell);
                        dashboardInlineCompletions.get(input)?.();
                    }
                }

                function wireInlineSuggestionShell(shell, input) {
                    var inlineHint = shell.querySelector('.inline-hint');
                    var clearButton = shell.querySelector('.input-clear');

                    input.setAttribute('autocomplete', 'off');
                    input.setAttribute('spellcheck', 'false');

                    if (clearButton) {
                        clearButton.addEventListener('click', function () {
                            clearDashboardSearchInput(shell, input);
                        });
                    }

                    input.addEventListener('input', function () { syncDashboardSearchInputState(shell); });

                    input.addEventListener('keydown', function (event) {
                        if (event.key !== 'Escape' || event.isComposing) {
                            return;
                        }
                        event.preventDefault();
                        if (String(input.value || '').length) {
                            clearDashboardSearchInput(shell, input);
                            return;
                        }
                        var modal = typeof activeModalBackdrop === 'function' ? activeModalBackdrop() : null;
                        if (modal && modal.contains(input) && typeof closeActiveDashboardModal === 'function' && closeActiveDashboardModal()) {
                            event.stopPropagation();
                            return;
                        }
                        event.stopPropagation();
                        input.blur();
                    });

                    if (shellHasInlineSuggestion(shell)) {
                        input.addEventListener('focus', function () { invalidateSearchInputSuggestionCache(input.id); });
                        dashboardInlineCompletions.set(input, attachInlineInputCompletion(input, function () {
                            return dashboardFieldCompletion(input);
                        }, {
                            hint: inlineHint,
                            arrowRight: true,
                            onVisibility: function (visible) { shell.classList.toggle('has-inline-suggestion', visible); }
                        }));
                    }
                    syncDashboardSearchInputState(shell);
                    return input;
                }

                function createInlineSuggestionShell(input, options) {
                    options = options || {};
                    var parent = input.parentElement;
                    var shell = document.createElement('span');
                    shell.className = 'input-shell search-input-shell';
                    if (input.type === 'search') {
                        shell.classList.add('search-input-shell--search');
                        shell.appendChild(document.getElementById('dashboardSearchIcon').content.cloneNode(true));
                    }

                    var inlineHint = document.createElement('span');
                    inlineHint.className = 'inline-hint';
                    inlineHint.setAttribute('aria-hidden', 'true');

                    var clearButton = null;
                    if (options.withClear !== false) {
                        clearButton = document.createElement('button');
                        clearButton.className = 'input-clear';
                        clearButton.type = 'button';
                        clearButton.setAttribute('aria-label', 'Очистить');
                        clearButton.hidden = true;
                        clearButton.textContent = '';
                    }

                    parent.insertBefore(shell, input);
                    shell.appendChild(inlineHint);
                    shell.appendChild(input);
                    if (clearButton) {
                        shell.appendChild(clearButton);
                    }

                    return shell;
                }

                function enhanceDashboardClearInput(input, options) {
                    if (!input || !input.id || input.closest('.search-input-shell')) {
                        return input;
                    }
                    if (clearOnlyInputIds.indexOf(input.id) === -1) {
                        return input;
                    }

                    var shell = createInlineSuggestionShell(input, options || {});
                    shell.dataset.inlineSuggestionEnabled = '0';
                    return wireInlineSuggestionShell(shell, input);
                }

                function enhanceDashboardInlineSuggestionInput(input, options) {
                    if (!input || !input.id || input.closest('.search-input-shell')) {
                        return input;
                    }
                    if (inlineSuggestionInputIds.indexOf(input.id) === -1 && input.type !== 'search') {
                        return input;
                    }

                    var shell = createInlineSuggestionShell(input, options || {});
                    return wireInlineSuggestionShell(shell, input);
                }

                function enhanceDashboardSearchInput(input) {
                    if (!input || input.type !== 'search' || input.closest('.search-input-shell')) {
                        return input;
                    }
                    var shell = createInlineSuggestionShell(input);
                    return wireInlineSuggestionShell(shell, input);
                }

                function initDashboardSearchInputs(scope) {
                    var root = scope || document;
                    Array.prototype.slice.call(root.querySelectorAll('input[type=\"search\"]')).forEach(enhanceDashboardSearchInput);
                }

                function initDashboardInlineSuggestionInputs(scope) {
                    var root = scope || document;
                    inlineSuggestionInputIds.forEach(function (inputId) {
                        var input = root.getElementById ? root.getElementById(inputId) : null;
                        if (!input && document.getElementById) {
                            input = document.getElementById(inputId);
                        }
                        if (input) {
                            enhanceDashboardInlineSuggestionInput(input);
                        }
                    });
                }

                function installDashboardFieldCompletions() {
                    document.addEventListener('focusin', function (event) {
                        var input = event.target;
                        if (!input.matches('input[data-inline-source]') || dashboardInlineCompletions.has(input)) return;
                        dashboardInlineCompletions.set(input, attachInlineInputCompletion(input, function () {
                            return dashboardFieldCompletion(input);
                        }));
                    });
                }

                function initDashboardClearInputs(scope) {
                    var root = scope || document;
                    clearOnlyInputIds.forEach(function (inputId) {
                        var input = root.getElementById ? root.getElementById(inputId) : null;
                        if (!input && document.getElementById) {
                            input = document.getElementById(inputId);
                        }
                        if (input) {
                            enhanceDashboardClearInput(input);
                        }
                    });
                }

        )"
    }
}
