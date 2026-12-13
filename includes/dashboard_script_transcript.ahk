; Dashboard WebView script: transcript dictionaries and text rules.
class DashboardScriptTranscript {
    static Part() {
        return "
        (
                var TRANSCRIPT_STYLE_VARIANT_PREVIEW_LIMIT = 8;

                var subtitleCorrectionSection = document.getElementById('subtitleCorrectionSection');
                var subtitleCorrectionList = document.getElementById('subtitleCorrectionList');
                var subtitleCorrectionStatus = document.getElementById('subtitleCorrectionStatus');
                var subtitleCorrectionRefresh = document.getElementById('subtitleCorrectionRefresh');
                var subtitleCorrectionPending = '';

                function requestSubtitleCorrections(action, message) {
                    if (!subtitleCorrectionRefresh || subtitleCorrectionPending) return;
                    subtitleCorrectionPending = action;
                    subtitleCorrectionRefresh.disabled = true;
                    subtitleCorrectionStatus.textContent = action === 'approve' ? 'Сохраняю автозамену…' : 'Загружаю предложения…';
                    chrome.webview.postMessage(message);
                }

                function renderSubtitleCorrections(data) {
                    if (!subtitleCorrectionList) return;
                    var wasApproving = subtitleCorrectionPending === 'approve';
                    subtitleCorrectionPending = '';
                    subtitleCorrectionRefresh.disabled = false;
                    if (data.error) {
                        subtitleCorrectionStatus.textContent = 'Не удалось загрузить предложения. Попробуйте обновить список.';
                        subtitleCorrectionList.querySelectorAll('button').forEach(function (item) { item.disabled = false; });
                        return;
                    }
                    var sorted = data.entries.slice().sort(function (left, right) {
                        return right.count - left.count || left.source.localeCompare(right.source, 'ru');
                    });
                    subtitleCorrectionStatus.textContent = sorted.length
                        ? 'Добавление правила обновляет связанные субтитры и применяется в новых расшифровках.'
                        : 'Предложений пока нет. Пара появится после двух повторений в одном документе.';
                    subtitleCorrectionList.replaceChildren();
                    sorted.forEach(function (entry) {
                        var row = document.createElement('article');
                        row.className = 'subtitle-correction-row';
                        var label = document.createElement('span');
                        label.className = 'setting-body';
                        var pair = document.createElement('span');
                        pair.className = 'setting-title';
                        pair.textContent = entry.source + ' → ' + entry.replacement;
                        var detail = document.createElement('span');
                        detail.className = 'setting-folder-value';
                        var n = entry.count;
                        var countWord = n % 100 >= 11 && n % 100 <= 14 ? 'повторов'
                            : n % 10 === 1 ? 'повтор' : n % 10 >= 2 && n % 10 <= 4 ? 'повтора' : 'повторов';
                        detail.textContent = entry.documentName + ' · ' + n + ' ' + countWord;
                        label.append(pair, detail);
                        var button = document.createElement('button');
                        button.type = 'button';
                        button.className = 'secondary-button subtitle-correction-approve';
                        button.textContent = 'Добавить в автозамены';
                        button.setAttribute('aria-label', 'Добавить автозамену ' + pair.textContent);
                        button.addEventListener('click', function () {
                            if (subtitleCorrectionPending) return;
                            subtitleCorrectionList.querySelectorAll('button').forEach(function (item) {
                                item.disabled = true;
                            });
                            requestSubtitleCorrections('approve', 'subtitleCorrection|approve|' + entry.documentKey + '|'
                                + encodeURIComponent(entry.source) + '|' + encodeURIComponent(entry.replacement));
                        });
                        row.append(label, button);
                        subtitleCorrectionList.append(row);
                    });
                    if (wasApproving && subtitleCorrectionSection.open) subtitleCorrectionRefresh.focus();
                }

                if (subtitleCorrectionSection && subtitleCorrectionRefresh) {
                    var loadSubtitleCorrections = function () {
                        requestSubtitleCorrections('list', 'subtitleCorrection|list');
                    };
                    subtitleCorrectionSection.addEventListener('toggle', function () {
                        if (subtitleCorrectionSection.open) loadSubtitleCorrections();
                    });
                    subtitleCorrectionRefresh.addEventListener('click', loadSubtitleCorrections);
                }

                function submitTranscriptStyleForm(event) {
                    event.preventDefault();
                    if (!transcriptStyleVariant || !transcriptStyleCanonical) {
                        return;
                    }

                    var variant = transcriptStyleVariant.value.trim();
                    var canonical = transcriptStyleCanonical.value.trim();
                    if (!variant || !canonical) {
                        setSettingsMessage('Введите распознанное и правильное написание.', true);
                        return;
                    }

                    if (transcriptStyleAddButton) {
                        transcriptStyleAddButton.disabled = true;
                    }
                    setSettingsMessage('Добавляю вариант...', false);
                    chrome.webview.postMessage('transcriptStyle|add|' + encodeURIComponent(variant) + '|' + encodeURIComponent(canonical));
                }

                function normalizeTranscriptStyleManualEntry(value) {
                    value = value || {};
                    return {
                        variant: String(value.variant || '').trim(),
                        canonical: String(value.canonical || '').trim()
                    };
                }

                function normalizeTranscriptStyleEntry(value) {
                    value = value || {};
                    var manualEntries = Array.isArray(value.manualEntries)
                        ? value.manualEntries.map(normalizeTranscriptStyleManualEntry).filter(function (entry) {
                            return !!entry.variant && !!entry.canonical;
                        })
                        : [];
                    return {
                        canonical: String(value.canonical || '').trim(),
                        variants: String(value.variants || '').trim(),
                        variantCount: Number(value.variantCount || 0),
                        automaticVariants: String(value.automaticVariants || '').trim(),
                        automaticVariantCount: Number(value.automaticVariantCount || 0),
                        activeAutomaticVariantCount: value.activeAutomaticVariantCount == null
                            ? Number(value.automaticVariantCount || 0)
                            : Number(value.activeAutomaticVariantCount || 0),
                        disabledAutomaticVariants: String(value.disabledAutomaticVariants || '').trim(),
                        disabledAutomaticVariantCount: Number(value.disabledAutomaticVariantCount || 0),
                        categories: String(value.categories || '').trim(),
                        sources: String(value.sources || '').trim(),
                        primaryCategory: String(value.primaryCategory || 'Без категории').trim() || 'Без категории',
                        categoryDescription: String(value.categoryDescription || '').trim(),
                        manualEntries: manualEntries
                    };
                }

                function transcriptStyleEntrySearchText(entry, includeManual) {
                    var parts = [entry.automaticVariants, entry.disabledAutomaticVariants,
                        entry.canonical, entry.categories, entry.sources];
                    if (includeManual !== false) {
                        entry.manualEntries.forEach(function (manualEntry) {
                            parts.push(manualEntry.variant, manualEntry.canonical, 'ручной вариант');
                        });
                    }
                    return parts.join(' ');
                }

                function transcriptStyleManualItemHtml(value, isNew) {
                    var entry = normalizeTranscriptStyleManualEntry(value);
                    var searchText = [entry.variant, entry.canonical, 'ручной вариант'].join(' ');
                    var newClass = isNew ? ' is-new' : '';
                    var saveText = isNew ? 'Добавить' : 'Сохранить';
                    var deleteTitle = isNew ? 'Отменить добавление' : 'Удалить';
                    return '<article class="transcript-autocorrect-item transcript-style-manual-item' + newClass + '"'
                        + ' data-is-new="' + (isNew ? '1' : '0') + '"'
                        + ' data-original-variant="' + escapeHtml(entry.variant) + '"'
                        + ' data-original-canonical="' + escapeHtml(entry.canonical) + '"'
                        + ' data-search="' + escapeHtml(searchText) + '"'
                        + ' data-search-key="' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '">'
                        + '<input class="transcript-autocorrect-source-input transcript-style-variant-input"'
                        + ' type="text" autocomplete="off" spellcheck="false" value="' + escapeHtml(entry.variant) + '" aria-label="Как распознано">'
                        + '<span class="inline-completion-field"><input class="transcript-autocorrect-replacement-input transcript-style-canonical-input"'
                        + ' data-inline-source="style" type="text" autocomplete="off" spellcheck="false"'
                        + ' value="' + escapeHtml(entry.canonical) + '" aria-label="Исправить на"></span>'
                        + '<button class="primary-button transcript-style-manual-save" type="button" disabled>' + saveText + '</button>'
                        + '<button class="transcript-autocorrect-delete transcript-style-manual-delete" type="button" title="' + deleteTitle + '" aria-label="' + deleteTitle + '">×</button>'
                        + '</article>';
                }

                function transcriptStyleVariantValues(value) {
                    return String(value || '').split(/,\s*/).map(function (variant) {
                        return variant.trim();
                    }).filter(function (variant) {
                        return !!variant;
                    });
                }

                function normalizeTranscriptStyleVariantKey(value) {
                    return String(value || '')
                        .trim()
                        .toLocaleLowerCase('ru')
                        .replace(/ё/g, 'е')
                        .replace(/[,;:!?…]+$/g, '')
                        .replace(/^[,;:!?…]+/g, '')
                        .replace(/[\s\-‐‑‒–—]+/g, ' ')
                        .trim();
                }

                function transcriptStyleAutomaticRowsHtml(value, disabledValue, canonical, limit) {
                    var variants = transcriptStyleVariantValues(value);
                    var disabled = {};
                    transcriptStyleVariantValues(disabledValue).forEach(function (variant) {
                        disabled[normalizeTranscriptStyleVariantKey(variant)] = true;
                    });
                    if (Number(limit) > 0) {
                        variants = variants.slice(0, Number(limit));
                    }
                    return variants.map(function (variant) {
                        var isDisabled = !!disabled[normalizeTranscriptStyleVariantKey(variant)];
                        var stateText = isDisabled ? 'Отключено' : 'Авто';
                        var toggleTitle = isDisabled
                            ? 'Включить автоматический вариант'
                            : 'Отключить автоматический вариант';
                        var searchText = [variant, canonical, 'автоматический вариант', stateText].join(' ');
                        return '<article class="transcript-autocorrect-item transcript-style-automatic-item'
                            + (isDisabled ? ' is-disabled' : '') + '"'
                            + ' data-variant="' + escapeHtml(variant) + '"'
                            + ' data-canonical="' + escapeHtml(canonical) + '"'
                            + ' data-search="' + escapeHtml(searchText) + '"'
                            + ' data-search-key="' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '">'
                            + '<input class="transcript-autocorrect-source-input" type="text" readonly value="'
                            + escapeHtml(variant) + '" aria-label="Как распознаётся">'
                            + '<input class="transcript-autocorrect-replacement-input" type="text" readonly value="'
                            + escapeHtml(canonical) + '" aria-label="Исправляется на">'
                            + '<span class="transcript-style-automatic-state">' + stateText + '</span>'
                            + '<button class="secondary-button transcript-style-automatic-copy" type="button"'
                            + ' title="Создать редактируемое ручное правило" aria-label="Создать редактируемое ручное правило">Редактировать</button>'
                            + '<button class="transcript-autocorrect-delete transcript-style-automatic-toggle'
                            + (isDisabled ? ' is-enable' : '') + '" type="button" title="' + toggleTitle
                            + '" aria-label="' + toggleTitle + '">' + (isDisabled ? '↺' : '×') + '</button>'
                            + '</article>';
                    }).join('');
                }

                function renderTranscriptStyleAutomaticSection(section, limit) {
                    if (!section) {
                        return;
                    }
                    var rule = section.closest('.transcript-style-rule-group');
                    var list = section.querySelector('.transcript-style-automatic-variants');
                    if (!list) {
                        return;
                    }
                    list.innerHTML = transcriptStyleAutomaticRowsHtml(
                        section.dataset.variants || '', section.dataset.disabledVariants || '',
                        rule ? rule.dataset.canonical || '' : '', limit);
                    section.dataset.renderedLimit = Number(limit) > 0 ? String(Number(limit)) : 'all';
                }

                function ensureTranscriptStyleAutomaticRows(rule) {
                    if (!rule) {
                        return;
                    }
                    var section = rule.querySelector('.transcript-style-automatic-section');
                    if (section && !section.dataset.renderedLimit) {
                        renderTranscriptStyleAutomaticSection(section, TRANSCRIPT_STYLE_VARIANT_PREVIEW_LIMIT);
                    }
                }

                function releaseTranscriptStyleAutomaticRows(rule) {
                    if (!rule) {
                        return;
                    }
                    var section = rule.querySelector('.transcript-style-automatic-section');
                    var list = section ? section.querySelector('.transcript-style-automatic-variants') : null;
                    var toggle = section ? section.querySelector('.transcript-style-variants-toggle') : null;
                    if (list) {
                        list.innerHTML = '';
                    }
                    if (section) {
                        section.classList.remove('is-expanded');
                        delete section.dataset.renderedLimit;
                    }
                    if (toggle) {
                        toggle.textContent = 'Показать все';
                        toggle.setAttribute('aria-expanded', 'false');
                    }
                }

                function transcriptStyleMatchingOptionsHtml() {
                    return '<span class="transcript-style-match-options" aria-label="Настройки сопоставления">'
                        + '<span class="transcript-style-match-option" title="Без учёта регистра">Aa</span>'
                        + '<span class="transcript-style-match-option" title="Только целое слово">слово</span>'
                        + '<span class="transcript-style-match-option" title="Учитываются безопасные формы слова">формы</span>'
                        + '</span>';
                }

                function transcriptStyleRuleHtml(value) {
                    var entry = normalizeTranscriptStyleEntry(value);
                    var baseSearch = transcriptStyleEntrySearchText(entry, false);
                    var searchText = transcriptStyleEntrySearchText(entry, true);
                    var variantCount = entry.variantCount || entry.manualEntries.length;
                    var variantMeta = variantCount + ' ' + russianCountWord(variantCount, 'вариант', 'варианта', 'вариантов');
                    var manualBadge = entry.manualEntries.length
                        ? '<span class="transcript-style-manual-badge">ручных: ' + entry.manualEntries.length + '</span>'
                        : '';
                    var deleteAll = entry.manualEntries.length
                        ? '<span class="transcript-autocorrect-group-delete transcript-style-rule-delete-all" role="button" tabindex="0"'
                            + ' data-canonical="' + escapeHtml(entry.canonical) + '" title="Удалить все ручные варианты"'
                            + ' aria-label="Удалить все ручные варианты"></span>'
                        : '';
                    var automaticHtml = '';
                    if (entry.automaticVariants) {
                        automaticHtml = '<section class="transcript-style-rule-section transcript-style-automatic-section"'
                            + ' data-variants="' + escapeHtml(entry.automaticVariants) + '"'
                            + ' data-disabled-variants="' + escapeHtml(entry.disabledAutomaticVariants) + '">'
                            + '<div class="transcript-style-rule-section-title">'
                            + '<span class="transcript-style-section-heading">Автоматические правила</span><span>'
                            + entry.activeAutomaticVariantCount + '</span>'
                            + (entry.disabledAutomaticVariantCount
                                ? '<span class="transcript-style-disabled-count">отключено: '
                                    + entry.disabledAutomaticVariantCount + '</span>'
                                : '') + '</div>'
                            + '<div class="transcript-style-automatic-variants"></div>'
                            + (entry.automaticVariantCount > TRANSCRIPT_STYLE_VARIANT_PREVIEW_LIMIT
                                ? '<button class="secondary-button transcript-style-variants-toggle" type="button" aria-expanded="false">Показать все</button>'
                                : '')
                            + '</section>';
                    }
                    var manualHtml = entry.manualEntries.length
                        ? entry.manualEntries.map(function (manualEntry) {
                            return transcriptStyleManualItemHtml(manualEntry, false);
                        }).join('')
                        : '<div class="transcript-style-manual-empty">Ручных вариантов пока нет.</div>';
                    var sourceButton = entry.sources.toLowerCase().indexOf('сокращения') !== -1
                        ? '<button class="secondary-button transcript-style-open-source" type="button" data-canonical="'
                            + escapeHtml(entry.canonical) + '">Открыть в сокращениях</button>'
                        : '';
                    var sourceLabel = entry.sources.indexOf(',') !== -1 ? 'Источники: ' : 'Источник: ';
                    return '<details class="transcript-autocorrect-group transcript-style-rule-group"'
                        + ' data-canonical="' + escapeHtml(entry.canonical) + '"'
                        + ' data-base-search="' + escapeHtml(baseSearch) + '"'
                        + ' data-search-key="' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '">'
                        + '<summary class="transcript-autocorrect-group-toggle transcript-style-rule-toggle">'
                        + '<span class="transcript-autocorrect-group-toggle-row">'
                        + '<span class="transcript-autocorrect-group-title">' + escapeHtml(entry.canonical) + '</span>'
                        + '<span class="transcript-autocorrect-group-meta">' + escapeHtml(variantMeta) + '</span>'
                        + manualBadge + deleteAll
                        + '<span class="transcript-autocorrect-group-expand" aria-hidden="true"></span>'
                        + '</span></summary>'
                        + '<div class="transcript-autocorrect-group-items transcript-style-rule-items">'
                        + '<div class="transcript-style-rule-context"><span>' + escapeHtml(entry.categories)
                        + '</span><span>' + sourceLabel + escapeHtml(entry.sources) + '</span>'
                        + transcriptStyleMatchingOptionsHtml() + '</div>'
                        + automaticHtml
                        + '<section class="transcript-style-rule-section transcript-style-manual-section">'
                        + '<div class="transcript-style-rule-section-title"><span class="transcript-style-section-heading">Ручные правила</span><span>'
                        + entry.manualEntries.length + '</span></div>'
                        + '<div class="transcript-style-manual-list">' + manualHtml + '</div>'
                        + '</section>'
                        + '<div class="transcript-style-rule-actions">'
                        + '<button class="primary-button transcript-style-add-to-rule" type="button" data-canonical="'
                        + escapeHtml(entry.canonical) + '">Добавить ручной вариант</button>'
                        + sourceButton + '</div></div></details>';
                }

                function transcriptStyleCategoryHtml(category, description, entries) {
                    var meta = entries.length + ' ' + russianCountWord(entries.length, 'название', 'названия', 'названий');
                    return '<details class="transcript-autocorrect-group transcript-style-category-group"'
                        + ' data-category="' + escapeHtml(category) + '"'
                        + ' data-base-search="' + escapeHtml([category, description].join(' ')) + '"'
                        + ' data-base-search-key="' + escapeHtml(normalizeTranscriptSectionSearch([category, description].join(' '))) + '"'
                        + '>'
                        + '<summary class="transcript-autocorrect-group-toggle" title="' + escapeHtml(description) + '">'
                        + '<span class="transcript-autocorrect-group-toggle-row">'
                        + '<span class="transcript-autocorrect-group-title">' + escapeHtml(category) + '</span>'
                        + '<span class="transcript-autocorrect-group-meta">' + escapeHtml(meta) + '</span>'
                        + '<span class="transcript-autocorrect-group-expand" aria-hidden="true"></span>'
                        + '</span></summary>'
                        + '<div class="transcript-autocorrect-group-items transcript-style-category-items">'
                        + entries.map(transcriptStyleRuleHtml).join('') + '</div></details>';
                }

                function transcriptStyleListHtml(entries) {
                    var groups = {};
                    var descriptions = {};
                    entries.forEach(function (entry) {
                        var category = entry.primaryCategory || 'Без категории';
                        if (!groups[category]) {
                            groups[category] = [];
                            descriptions[category] = entry.categoryDescription || '';
                        }
                        groups[category].push(entry);
                    });
                    var categories = Object.keys(groups).sort(function (left, right) {
                        if (left === 'Ручные варианты') {
                            return -1;
                        }
                        if (right === 'Ручные варианты') {
                            return 1;
                        }
                        return left.localeCompare(right, 'ru');
                    });
                    return categories.map(function (category) {
                        return transcriptStyleCategoryHtml(category, descriptions[category], groups[category]);
                    }).join('');
                }

                function renderTranscriptStyleList(entries) {
                    entries = Array.isArray(entries)
                        ? entries.map(normalizeTranscriptStyleEntry).filter(function (entry) {
                            return !!entry.canonical;
                        })
                        : [];
                    if (!transcriptStyleList) {
                        return;
                    }
                    var openCategories = {};
                    var openRules = {};
                    var expandedAutomaticRules = {};
                    var manualDrafts = {};
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-category-group[open]')).forEach(function (group) {
                        openCategories[group.dataset.category || ''] = true;
                    });
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-rule-group[open]')).forEach(function (group) {
                        openRules[group.dataset.canonical || ''] = true;
                    });
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-automatic-section.is-expanded')).forEach(function (section) {
                        var rule = section.closest('.transcript-style-rule-group');
                        if (rule) {
                            expandedAutomaticRules[rule.dataset.canonical || ''] = true;
                        }
                    });
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-manual-item.is-new:not([data-pending-save="1"])')).forEach(function (item) {
                        var rule = item.closest('.transcript-style-rule-group');
                        var variantInput = item.querySelector('.transcript-style-variant-input');
                        var canonicalInput = item.querySelector('.transcript-style-canonical-input');
                        if (rule) {
                            manualDrafts[rule.dataset.canonical || ''] = {
                                variant: variantInput ? variantInput.value : '',
                                canonical: canonicalInput ? canonicalInput.value : rule.dataset.canonical || ''
                            };
                        }
                    });
                    resetTranscriptStyleSearchState();
                    invalidateTranscriptStyleFilterIndex();
                    transcriptStyleList.innerHTML = entries.length
                        ? transcriptStyleListHtml(entries)
                        : '<div class="transcript-style-empty">Список пуст.</div>';
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-category-group')).forEach(function (group) {
                        group.open = !!openCategories[group.dataset.category || ''];
                    });
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-rule-group')).forEach(function (group) {
                        var canonical = group.dataset.canonical || '';
                        group.open = !!openRules[canonical];
                        if (group.open) {
                            ensureTranscriptStyleAutomaticRows(group);
                        }
                        if (expandedAutomaticRules[canonical]) {
                            var section = group.querySelector('.transcript-style-automatic-section');
                            var toggle = section ? section.querySelector('.transcript-style-variants-toggle') : null;
                            if (section) {
                                section.classList.add('is-expanded');
                                renderTranscriptStyleAutomaticSection(section, 0);
                            }
                            if (toggle) {
                                toggle.textContent = 'Свернуть';
                                toggle.setAttribute('aria-expanded', 'true');
                            }
                        }
                        if (manualDrafts[canonical]) {
                            startTranscriptStyleManualDraft(group, manualDrafts[canonical].canonical,
                                manualDrafts[canonical].variant, false);
                        }
                    });
                    Array.prototype.slice.call(transcriptStyleList.querySelectorAll('.transcript-style-manual-item')).forEach(syncTranscriptStyleManualItemDirty);
                    if (typeof invalidateSearchInputSuggestionCache === 'function') {
                        invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                    }
                    filterTranscriptRules();
                    scheduleSearchInputSuggestionsRefresh();
                }

                function refreshTranscriptStyleRuleSearchKey(rule) {
                    if (!rule) {
                        return;
                    }
                    var parts = [rule.dataset.baseSearch || ''];
                    Array.prototype.slice.call(rule.querySelectorAll('.transcript-style-manual-item')).forEach(function (item) {
                        parts.push(item.dataset.search || '');
                    });
                    ensureTranscriptSearchKey(rule, parts.join(' '));
                    invalidateTranscriptStyleFilterIndex();
                }

                function syncTranscriptStyleManualItemDirty(item) {
                    if (!item) {
                        return false;
                    }
                    var variantInput = item.querySelector('.transcript-style-variant-input');
                    var canonicalInput = item.querySelector('.transcript-style-canonical-input');
                    var variant = variantInput ? variantInput.value.trim() : '';
                    var canonical = canonicalInput ? canonicalInput.value.trim() : '';
                    var isNew = item.dataset.isNew === '1';
                    var dirty = variant !== String(item.dataset.originalVariant || '')
                        || canonical !== String(item.dataset.originalCanonical || '');
                    item.classList.toggle('is-dirty', dirty);
                    var save = item.querySelector('.transcript-style-manual-save');
                    if (save) {
                        save.disabled = !variant || !canonical || !dirty;
                    }
                    ensureTranscriptSearchKey(item, [variant, canonical, isNew ? 'новый ручной вариант' : 'ручной вариант'].join(' '));
                    refreshTranscriptStyleRuleSearchKey(item.closest('.transcript-style-rule-group'));
                    return dirty;
                }

                function revertTranscriptStyleManualItem(item) {
                    if (!item) {
                        return;
                    }
                    if (item.dataset.isNew === '1') {
                        removeTranscriptStyleManualDraft(item);
                        return;
                    }
                    var variantInput = item.querySelector('.transcript-style-variant-input');
                    var canonicalInput = item.querySelector('.transcript-style-canonical-input');
                    if (variantInput) {
                        variantInput.value = item.dataset.originalVariant || '';
                    }
                    if (canonicalInput) {
                        canonicalInput.value = item.dataset.originalCanonical || '';
                    }
                    syncTranscriptStyleManualItemDirty(item);
                }

                function removeTranscriptStyleManualDraft(item) {
                    if (!item) {
                        return;
                    }
                    var list = item.closest('.transcript-style-manual-list');
                    var rule = item.closest('.transcript-style-rule-group');
                    item.remove();
                    if (list && !list.querySelector('.transcript-style-manual-item')) {
                        list.innerHTML = '<div class="transcript-style-manual-empty">Ручных вариантов пока нет.</div>';
                    }
                    refreshTranscriptStyleRuleSearchKey(rule);
                }

                function startTranscriptStyleManualDraft(rule, canonical, variant, shouldFocus) {
                    if (!rule) {
                        return false;
                    }
                    rule.open = true;
                    var list = rule.querySelector('.transcript-style-manual-list');
                    if (!list) {
                        return false;
                    }
                    var existing = list.querySelector('.transcript-style-manual-item.is-new');
                    if (!existing) {
                        var empty = list.querySelector('.transcript-style-manual-empty');
                        if (empty) {
                            empty.remove();
                        }
                        list.insertAdjacentHTML('afterbegin', transcriptStyleManualItemHtml({
                            variant: String(variant || ''),
                            canonical: String(canonical || '')
                        }, true));
                        existing = list.querySelector('.transcript-style-manual-item.is-new');
                    } else {
                        var existingVariant = existing.querySelector('.transcript-style-variant-input');
                        var existingCanonical = existing.querySelector('.transcript-style-canonical-input');
                        if (variant && existingVariant && existingVariant.value.trim()
                            && existingVariant.value.trim() !== String(variant)) {
                            if (shouldFocus !== false) {
                                existingVariant.focus();
                                existingVariant.select();
                            }
                            setSettingsMessage('Сначала сохраните или отмените уже начатое ручное правило.', true);
                            return false;
                        }
                        if (existingVariant && variant) {
                            existingVariant.value = String(variant);
                        }
                        if (existingCanonical && canonical) {
                            existingCanonical.value = String(canonical);
                            existing.dataset.originalCanonical = String(canonical);
                        }
                    }
                    syncTranscriptStyleManualItemDirty(existing);
                    var variantInput = existing ? existing.querySelector('.transcript-style-variant-input') : null;
                    if (variantInput && shouldFocus !== false) {
                        variantInput.focus();
                        variantInput.select();
                    }
                    return true;
                }

                function openTranscriptStyleSource(canonical) {
                    if (typeof showPanel !== 'function' || !hotstringGlobalSearch) {
                        return;
                    }
                    showPanel('hotstringsPanel', true);
                    hotstringGlobalSearch.value = String(canonical || '');
                    var shell = hotstringGlobalSearch.closest('.search-input-shell');
                    if (shell && typeof syncDashboardSearchInputState === 'function') {
                        syncDashboardSearchInputState(shell);
                    }
                    hotstringGlobalSearch.dispatchEvent(new Event('input', { bubbles: true }));
                    window.setTimeout(function () {
                        hotstringGlobalSearch.focus();
                        hotstringGlobalSearch.select();
                    }, 0);
                }

                function onTranscriptStyleListClick(event) {
                    var ruleToggle = event.target.closest ? event.target.closest('.transcript-style-rule-toggle') : null;
                    if (ruleToggle) {
                        var toggledRule = ruleToggle.closest('.transcript-style-rule-group');
                        window.setTimeout(function () {
                            if (toggledRule && toggledRule.open) {
                                ensureTranscriptStyleAutomaticRows(toggledRule);
                            } else {
                                releaseTranscriptStyleAutomaticRows(toggledRule);
                            }
                        }, 0);
                    }

                    var variantsToggle = event.target.closest ? event.target.closest('.transcript-style-variants-toggle') : null;
                    if (variantsToggle) {
                        var section = variantsToggle.closest('.transcript-style-automatic-section');
                        var expanded = section && section.classList.toggle('is-expanded');
                        renderTranscriptStyleAutomaticSection(
                            section, expanded ? 0 : TRANSCRIPT_STYLE_VARIANT_PREVIEW_LIMIT);
                        variantsToggle.textContent = expanded ? 'Свернуть' : 'Показать все';
                        variantsToggle.setAttribute('aria-expanded', expanded ? 'true' : 'false');
                        return;
                    }

                    var addToRule = event.target.closest ? event.target.closest('.transcript-style-add-to-rule') : null;
                    if (addToRule) {
                        startTranscriptStyleManualDraft(
                            addToRule.closest('.transcript-style-rule-group'),
                            addToRule.dataset.canonical || '', '');
                        return;
                    }

                    var copyAutomatic = event.target.closest ? event.target.closest('.transcript-style-automatic-copy') : null;
                    if (copyAutomatic) {
                        var automaticItem = copyAutomatic.closest('.transcript-style-automatic-item');
                        var copied = startTranscriptStyleManualDraft(
                            automaticItem ? automaticItem.closest('.transcript-style-rule-group') : null,
                            automaticItem ? automaticItem.dataset.canonical || '' : '',
                            automaticItem ? automaticItem.dataset.variant || '' : '');
                        if (copied) {
                            setSettingsMessage('Автоматический вариант скопирован в редактируемое ручное правило.', false);
                        }
                        return;
                    }

                    var automaticToggle = event.target.closest ? event.target.closest('.transcript-style-automatic-toggle') : null;
                    if (automaticToggle) {
                        var toggleItem = automaticToggle.closest('.transcript-style-automatic-item');
                        var toggleVariant = toggleItem ? toggleItem.dataset.variant || '' : '';
                        var toggleCanonical = toggleItem ? toggleItem.dataset.canonical || '' : '';
                        var enableAutomatic = !!(toggleItem && toggleItem.classList.contains('is-disabled'));
                        var applyAutomaticState = function () {
                            automaticToggle.disabled = true;
                            setSettingsMessage(enableAutomatic ? 'Включаю автоматический вариант...' : 'Отключаю автоматический вариант...', false);
                            chrome.webview.postMessage('transcriptStyle|setAutomaticEnabled|'
                                + encodeURIComponent(toggleVariant) + '|'
                                + encodeURIComponent(toggleCanonical) + '|'
                                + (enableAutomatic ? '1' : '0'));
                        };
                        if (enableAutomatic) {
                            applyAutomaticState();
                        } else {
                            openConfirmModal({
                                title: 'Отключить автоматический вариант',
                                subtitle: 'Сокращение и остальные формы не изменятся.',
                                message: 'Больше не исправлять «' + toggleVariant + '» на «' + toggleCanonical + '» в расшифровках?',
                                acceptText: 'Отключить',
                                danger: true
                            }, applyAutomaticState);
                        }
                        return;
                    }

                    var openSource = event.target.closest ? event.target.closest('.transcript-style-open-source') : null;
                    if (openSource) {
                        openTranscriptStyleSource(openSource.dataset.canonical || '');
                        return;
                    }

                    var deleteAll = event.target.closest ? event.target.closest('.transcript-style-rule-delete-all') : null;
                    if (deleteAll) {
                        event.preventDefault();
                        event.stopPropagation();
                        var deleteCanonical = deleteAll.dataset.canonical || '';
                        openConfirmModal({
                            title: 'Удалить ручные варианты',
                            subtitle: 'Автоматические варианты останутся.',
                            message: 'Будут удалены все ручные варианты для «' + deleteCanonical + '».',
                            acceptText: 'Удалить',
                            danger: true
                        }, function () {
                            deleteAll.setAttribute('aria-disabled', 'true');
                            setSettingsMessage('Удаляю ручные варианты...', false);
                            chrome.webview.postMessage('transcriptStyle|deleteCanonical|' + encodeURIComponent(deleteCanonical));
                        });
                        return;
                    }

                    var item = event.target.closest ? event.target.closest('.transcript-style-manual-item') : null;
                    if (!item) {
                        return;
                    }
                    var save = event.target.closest('.transcript-style-manual-save');
                    if (save) {
                        var variantInput = item.querySelector('.transcript-style-variant-input');
                        var canonicalInput = item.querySelector('.transcript-style-canonical-input');
                        var variant = variantInput ? variantInput.value.trim() : '';
                        var canonical = canonicalInput ? canonicalInput.value.trim() : '';
                        if (!variant || !canonical) {
                            setSettingsMessage('Введите распознанное и правильное написание.', true);
                            return;
                        }
                        save.disabled = true;
                        if (item.dataset.isNew === '1') {
                            item.dataset.pendingSave = '1';
                            setSettingsMessage('Добавляю ручной вариант...', false);
                            chrome.webview.postMessage('transcriptStyle|add|'
                                + encodeURIComponent(variant) + '|'
                                + encodeURIComponent(canonical));
                        } else {
                            setSettingsMessage('Сохраняю ручной вариант...', false);
                            chrome.webview.postMessage('transcriptStyle|update|'
                                + encodeURIComponent(item.dataset.originalVariant || '') + '|'
                                + encodeURIComponent(item.dataset.originalCanonical || '') + '|'
                                + encodeURIComponent(variant) + '|'
                                + encodeURIComponent(canonical));
                        }
                        return;
                    }

                    var deleteButton = event.target.closest('.transcript-style-manual-delete');
                    if (deleteButton) {
                        if (item.dataset.isNew === '1') {
                            removeTranscriptStyleManualDraft(item);
                            return;
                        }
                        var originalVariant = item.dataset.originalVariant || '';
                        var originalCanonical = item.dataset.originalCanonical || '';
                        openConfirmModal({
                            title: 'Удалить ручной вариант',
                            subtitle: 'Автоматические правила не изменятся.',
                            message: 'Удалить «' + originalVariant + '» → «' + originalCanonical + '»?',
                            acceptText: 'Удалить',
                            danger: true
                        }, function () {
                            deleteButton.disabled = true;
                            setSettingsMessage('Удаляю ручной вариант...', false);
                            chrome.webview.postMessage('transcriptStyle|delete|'
                                + encodeURIComponent(originalVariant) + '|'
                                + encodeURIComponent(originalCanonical));
                        });
                    }
                }

                function onTranscriptStyleListKeydown(event) {
                    var deleteAll = event.target.closest ? event.target.closest('.transcript-style-rule-delete-all') : null;
                    if (deleteAll && (event.key === 'Enter' || event.key === ' ')) {
                        event.preventDefault();
                        deleteAll.click();
                        return;
                    }
                    var item = event.target.closest ? event.target.closest('.transcript-style-manual-item') : null;
                    if (event.key === 'Enter' && item && event.target && event.target.matches
                        && event.target.matches('input')) {
                        event.preventDefault();
                        var saveButton = item.querySelector('.transcript-style-manual-save');
                        if (saveButton && item.classList.contains('is-dirty')) {
                            saveButton.click();
                        }
                        return;
                    }
                    if (event.key === 'Escape' && item && item.classList.contains('is-dirty')) {
                        event.preventDefault();
                        revertTranscriptStyleManualItem(item);
                    }
                }

                function submitTranscriptFillerForm(event) {
                    event.preventDefault();
                    if (!transcriptFillerPhrase) {
                        return;
                    }

                    var phrase = transcriptFillerPhrase.value.trim();
                    if (!phrase) {
                        setSettingsMessage('Введите фразу для очистки.', true);
                        return;
                    }

                    if (transcriptFillerAddButton) {
                        transcriptFillerAddButton.disabled = true;
                    }
                    setSettingsMessage('Добавляю фразу...', false);
                    chrome.webview.postMessage('transcriptFiller|add|'
                        + encodeURIComponent(phrase) + '|'
                        + encodeURIComponent(transcriptFillerFlags(transcriptFillerOptionsFromGroup(transcriptFillerForm))));
                }

                function submitTranscriptAutocorrectForm(event) {
                    event.preventDefault();
                    if (!transcriptAutocorrectSource || !transcriptAutocorrectReplacement) {
                        return;
                    }

                    var source = transcriptAutocorrectSource.value.trim();
                    var replacement = transcriptAutocorrectReplacement.value.trim();
                    if (!source) {
                        setSettingsMessage('Введите слово или фразу для автоправки.', true);
                        return;
                    }

                    if (transcriptAutocorrectAddButton) {
                        transcriptAutocorrectAddButton.disabled = true;
                    }
                    setSettingsMessage('Добавляю автоправку...', false);
                    chrome.webview.postMessage('transcriptAutocorrect|add|'
                        + encodeURIComponent(source) + '|'
                        + encodeURIComponent(replacement) + '|'
                        + encodeURIComponent(transcriptAutocorrectFlags(transcriptAutocorrectOptionsFromGroup(transcriptAutocorrectForm))) + '|'
                        + encodeURIComponent(transcriptAutocorrectTopicsText(transcriptAutocorrectTopicsFromContainer(document.getElementById('transcriptAutocorrectFormTopics')))));
                }

                function syncTranscriptFillerItemDirty(item) {
                    if (!item) {
                        return false;
                    }
                    var input = item.querySelector('.transcript-filler-input');
                    var phrase = input ? input.value.trim() : '';
                    var flags = transcriptFillerFlags(transcriptFillerOptionsFromGroup(item));
                    var dirty = phrase !== String(item.dataset.original || '')
                        || flags !== String(item.dataset.originalFlags || '');
                    item.classList.toggle('is-dirty', dirty);
                    refreshTranscriptFillerItemSearchKey(item);
                    return dirty;
                }

                function revertTranscriptFillerItem(item) {
                    if (!item) {
                        return;
                    }
                    var input = item.querySelector('.transcript-filler-input');
                    if (input) {
                        input.value = item.dataset.original || '';
                    }
                    setTranscriptFillerOptions(item, transcriptFillerOptionsFromFlags(item.dataset.originalFlags || ''));
                    syncTranscriptFillerItemDirty(item);
                }

                function syncTranscriptAutocorrectItemDirty(item) {
                    if (!item) {
                        return false;
                    }
                    var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                    var replacementInput = item.querySelector('.transcript-autocorrect-replacement-input');
                    var source = sourceInput ? sourceInput.value.trim() : '';
                    var replacement = replacementInput ? replacementInput.value.trim() : '';
                    var flags = transcriptAutocorrectFlags(transcriptAutocorrectOptionsForItem(item));
                    var dirty = source !== String(item.dataset.originalSource || '')
                        || replacement !== String(item.dataset.originalReplacement || '')
                        || flags !== String(item.dataset.originalFlags || '');
                    item.classList.toggle('is-dirty', dirty);
                    refreshTranscriptAutocorrectItemSearchKey(item);
                    syncTranscriptAutocorrectMatrixRowState(item.closest ? item.closest('.transcript-autocorrect-matrix-row') : null);
                    return dirty;
                }

                var transcriptAutocorrectMeasureCanvas = null;

                function transcriptAutocorrectRenderedTextWidth(element, value) {
                    if (!element || !window.getComputedStyle) {
                        return 0;
                    }
                    if (!transcriptAutocorrectMeasureCanvas) {
                        transcriptAutocorrectMeasureCanvas = document.createElement('canvas');
                    }
                    var context = transcriptAutocorrectMeasureCanvas.getContext('2d');
                    if (!context) {
                        return 0;
                    }
                    var style = window.getComputedStyle(element);
                    context.font = [style.fontStyle, style.fontWeight, style.fontSize, style.fontFamily].join(' ');
                    return Math.ceil(context.measureText(String(value || '')).width);
                }

                function syncTranscriptAutocorrectMatrixColumnWidths(matrix) {
                    if (!matrix) {
                        return;
                    }
                    var sourceWidthPx = 0;
                    Array.prototype.slice.call(matrix.querySelectorAll('.transcript-autocorrect-matrix-item .transcript-autocorrect-source-input')).forEach(function (input) {
                        sourceWidthPx = Math.max(sourceWidthPx, transcriptAutocorrectRenderedTextWidth(input, input.value));
                    });
                    var replacementWidthPx = 0;
                    Array.prototype.slice.call(matrix.querySelectorAll('.transcript-autocorrect-matrix-replacement-input')).forEach(function (input) {
                        replacementWidthPx = Math.max(replacementWidthPx,
                            transcriptAutocorrectRenderedTextWidth(input, input.value || input.placeholder));
                    });
                    var replacementHeading = matrix.querySelector('.transcript-autocorrect-matrix-correct-heading');
                    replacementWidthPx = Math.max(replacementWidthPx + 46,
                        transcriptAutocorrectRenderedTextWidth(replacementHeading, replacementHeading ? replacementHeading.textContent : '') + 20);
                    matrix.style.setProperty('--variant-min-width', Math.max(112, sourceWidthPx + 44) + 'px');
                    matrix.style.setProperty('--matrix-replacement-width', Math.max(120, replacementWidthPx) + 'px');
                }

                function syncTranscriptAutocorrectMatrixRowState(row) {
                    if (!row) {
                        return false;
                    }
                    var replacementInput = row.querySelector('.transcript-autocorrect-matrix-replacement-input');
                    var replacementDirty = replacementInput
                        ? replacementInput.value.trim() !== String(row.dataset.originalReplacement || '')
                        : false;
                    var itemDirty = !!row.querySelector('.transcript-autocorrect-item.is-dirty');
                    var dirty = replacementDirty || itemDirty;
                    row.classList.toggle('is-dirty', dirty);
                    var saveButton = row.querySelector('.transcript-autocorrect-matrix-save');
                    if (saveButton) {
                        saveButton.disabled = !dirty;
                    }
                    return dirty;
                }

                function syncTranscriptAutocorrectMatrixReplacement(input) {
                    var row = input && input.closest ? input.closest('.transcript-autocorrect-matrix-row') : null;
                    if (!row) {
                        return;
                    }
                    var replacement = input.value.trim();
                    Array.prototype.slice.call(row.querySelectorAll('.transcript-autocorrect-item')).forEach(function (item) {
                        var hiddenReplacement = item.querySelector('.transcript-autocorrect-replacement-input');
                        if (hiddenReplacement) {
                            hiddenReplacement.value = replacement;
                        }
                        syncTranscriptAutocorrectItemDirty(item);
                    });
                    syncTranscriptAutocorrectMatrixRowState(row);
                }

                function revertTranscriptAutocorrectMatrixRow(row) {
                    if (!row) {
                        return;
                    }
                    var replacementInput = row.querySelector('.transcript-autocorrect-matrix-replacement-input');
                    if (replacementInput) {
                        replacementInput.value = row.dataset.originalReplacement || '';
                    }
                    Array.prototype.slice.call(row.querySelectorAll('.transcript-autocorrect-item')).forEach(function (item) {
                        var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                        var hiddenReplacement = item.querySelector('.transcript-autocorrect-replacement-input');
                        if (sourceInput) {
                            sourceInput.value = item.dataset.originalSource || '';
                        }
                        if (hiddenReplacement) {
                            hiddenReplacement.value = item.dataset.originalReplacement || '';
                        }
                    });
                    syncTranscriptAutocorrectMatrixSettings(row);
                    Array.prototype.slice.call(row.querySelectorAll('.transcript-autocorrect-item')).forEach(function (item) {
                        syncTranscriptAutocorrectItemDirty(item);
                    });
                    syncTranscriptAutocorrectMatrixColumnWidths(row.closest('.transcript-autocorrect-matrix'));
                    syncTranscriptAutocorrectMatrixRowState(row);
                }

                function revertTranscriptAutocorrectItem(item) {
                    if (!item) {
                        return;
                    }
                    var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                    var replacementInput = item.querySelector('.transcript-autocorrect-replacement-input');
                    if (sourceInput) {
                        sourceInput.value = item.dataset.originalSource || '';
                    }
                    if (replacementInput) {
                        replacementInput.value = item.dataset.originalReplacement || '';
                    }
                    setTranscriptAutocorrectOptions(item, transcriptAutocorrectOptionsFromFlags(item.dataset.originalFlags || ''));
                    syncTranscriptAutocorrectItemDirty(item);
                    syncTranscriptAutocorrectMatrixColumnWidths(item.closest ? item.closest('.transcript-autocorrect-matrix') : null);
                }

                function onTranscriptFillerListKeydown(event) {
                    var item = event.target && event.target.closest ? event.target.closest('.transcript-filler-item') : null;
                    if (!item) {
                        return;
                    }
                    if (event.key === 'Enter') {
                        event.preventDefault();
                        var saveButton = item.querySelector('.transcript-filler-save');
                        if (saveButton && item.classList.contains('is-dirty')) {
                            saveButton.click();
                        }
                    } else if (event.key === 'Escape') {
                        event.preventDefault();
                        revertTranscriptFillerItem(item);
                    }
                }

                function onTranscriptAutocorrectListKeydown(event) {
                    var item = event.target && event.target.closest ? event.target.closest('.transcript-autocorrect-item') : null;
                    var matrixRow = event.target && event.target.closest ? event.target.closest('.transcript-autocorrect-matrix-row') : null;
                    if (!item && !matrixRow) {
                        return;
                    }
                    if (event.key === 'Enter' && event.target && event.target.matches && event.target.matches('input')) {
                        event.preventDefault();
                        var saveButton = matrixRow
                            ? matrixRow.querySelector('.transcript-autocorrect-matrix-save')
                            : item.querySelector('.transcript-autocorrect-save');
                        var dirty = matrixRow ? matrixRow.classList.contains('is-dirty') : item.classList.contains('is-dirty');
                        if (saveButton && dirty) {
                            saveButton.click();
                        }
                    } else if (event.key === 'Escape') {
                        event.preventDefault();
                        if (matrixRow) {
                            revertTranscriptAutocorrectMatrixRow(matrixRow);
                        } else {
                            revertTranscriptAutocorrectItem(item);
                        }
                    }
                }

                function onTranscriptFillerListClick(event) {
                    var saveButton = event.target.closest ? event.target.closest('.transcript-filler-save') : null;
                    var deleteButton = event.target.closest ? event.target.closest('.transcript-filler-delete') : null;
                    var button = saveButton || deleteButton;
                    if (!button || button.disabled) {
                        return;
                    }

                    var item = button.closest('.transcript-filler-item');
                    if (!item) {
                        return;
                    }

                    var original = item.dataset.original || '';
                    var input = item.querySelector('.transcript-filler-input');
                    if (saveButton) {
                        var phrase = input ? input.value.trim() : '';
                        if (!phrase) {
                            setSettingsMessage('Введите новое значение фразы.', true);
                            return;
                        }
                        if (!item.classList.contains('is-dirty')) {
                            setSettingsMessage('Фраза не изменилась.', false);
                            return;
                        }
                        var flags = transcriptFillerFlags(transcriptFillerOptionsFromGroup(item));
                        saveButton.disabled = true;
                        setSettingsMessage('Сохраняю фразу...', false);
                        chrome.webview.postMessage('transcriptFiller|update|'
                            + encodeURIComponent(original) + '|'
                            + encodeURIComponent(phrase) + '|'
                            + encodeURIComponent(flags));
                        return;
                    }

                    removeTranscriptFillerItemOptimistic(item);
                    chrome.webview.postMessage('transcriptFiller|delete|' + encodeURIComponent(original));
                }

                function removeTranscriptFillerItemOptimistic(item) {
                    if (!item || !transcriptFillerList) {
                        return;
                    }
                    removeTranscriptFilterIndexItem(transcriptFillerFilterIndex, item);
                    item.remove();
                    transcriptFillerSkipNextFullRender = true;
                    if (typeof invalidateSearchInputSuggestionCache === 'function') {
                        invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                    }
                    syncTranscriptFillerCountBadge();
                    if (!transcriptFillerList.querySelector('.transcript-filler-item')) {
                        transcriptFillerList.innerHTML = '<div class=\"transcript-filler-empty\">Список пуст.</div>';
                        invalidateTranscriptFillerFilterIndex();
                    }
                    filterTranscriptRules();
                    scheduleSearchInputSuggestionsRefresh();
                }

                function syncTranscriptFillerCountBadge() {
                    if (!transcriptFillerValue || !transcriptFillerList) {
                        return;
                    }
                    var remaining = transcriptFillerList.querySelectorAll('.transcript-filler-item').length;
                    transcriptFillerValue.textContent = remaining
                        ? remaining + ' ' + russianCountWord(remaining, 'автозамена', 'автозамены', 'автозамен')
                        : 'Список пуст.';
                }

                var transcriptFillerSkipNextFullRender = false;

                function renderTranscriptFillerList(entries, preview) {
                    entries = Array.isArray(entries)
                        ? entries.map(normalizeTranscriptFillerEntry).filter(function (entry) {
                            return !!entry.phrase;
                        })
                        : [];

                    if (transcriptFillerList) {
                        transcriptFillerSkipNextFullRender = false;
                        invalidateTranscriptFillerFilterIndex();
                        transcriptFillerList.innerHTML = entries.length
                            ? entries.map(transcriptFillerItemHtml).join('')
                            : '<div class=\"transcript-filler-empty\">Список пуст.</div>';
                        Array.prototype.slice.call(transcriptFillerList.querySelectorAll('.transcript-filler-item')).forEach(syncTranscriptFillerItemDirty);
                        if (typeof seedTranscriptFillerSearchSuggestions === 'function') {
                            seedTranscriptFillerSearchSuggestions(entries);
                        }
                    }
                    if (transcriptFillerValue) {
                        transcriptFillerValue.textContent = preview || transcriptFillerPreview(entries);
                    }
                    filterTranscriptFillerList();
                    scheduleSearchInputSuggestionsRefresh();
                }

                function normalizeTranscriptFillerEntry(value) {
                    if (typeof value === 'string') {
                        return {
                            phrase: String(value || '').trim(),
                            commaMid: true,
                            commaStart: true,
                            commaEnd: true,
                            word: true,
                            flags: 'm,s,t,w'
                        };
                    }
                    value = value || {};
                    var options = normalizeTranscriptFillerOptions(value);
                    return {
                        phrase: String(value.phrase || '').trim(),
                        commaMid: options.commaMid,
                        commaStart: options.commaStart,
                        commaEnd: options.commaEnd,
                        word: options.word,
                        flags: typeof value.flags === 'string' && value.flags
                            ? value.flags
                            : transcriptFillerFlags(options)
                    };
                }

                function transcriptFillerItemHtml(entry) {
                    entry = normalizeTranscriptFillerEntry(entry);
                    var safePhrase = escapeHtml(entry.phrase);
                    var safeFlags = escapeHtml(entry.flags || transcriptFillerFlags(entry));
                    return '<article class=\"transcript-filler-item\" data-original=\"' + safePhrase + '\" data-original-flags=\"' + safeFlags + '\" data-search=\"' + safePhrase + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(entry.phrase)) + '\">'
                        + '<input class=\"transcript-filler-input\" type=\"text\" autocomplete=\"off\" spellcheck=\"false\" value=\"' + safePhrase + '\" aria-label=\"Мусорная фраза\">'
                        + transcriptFillerOptionsHtml(entry)
                        + '<button class=\"primary-button transcript-filler-save\" type=\"button\">Сохранить</button>'
                        + '<button class=\"transcript-filler-delete\" type=\"button\" title=\"Удалить\" aria-label=\"Удалить\">×</button>'
                        + '</article>';
                }

                function transcriptFillerPreview(entries) {
                    if (!entries.length) {
                        return 'Список пуст.';
                    }
                    return entries.length + ' ' + russianCountWord(entries.length, 'автозамена', 'автозамены', 'автозамен');
                }

                var transcriptFillerDefaultOptions = {
                    commaMid: true,
                    commaStart: true,
                    commaEnd: true,
                    word: true
                };

                function normalizeTranscriptFillerOptions(value) {
                    value = value || {};
                    var hasMid = typeof value.commaMid === 'boolean';
                    var hasStart = typeof value.commaStart === 'boolean';
                    var hasEnd = typeof value.commaEnd === 'boolean';
                    var hasEdge = typeof value.commaEdge === 'boolean';
                    var hasLegacyComma = typeof value.comma === 'boolean';
                    var commaMid;
                    var commaStart;
                    var commaEnd;

                    if (hasMid) {
                        commaMid = value.commaMid;
                    } else if (hasStart || hasEnd || hasEdge) {
                        commaMid = false;
                    } else if (hasLegacyComma) {
                        commaMid = value.comma;
                    } else {
                        commaMid = transcriptFillerDefaultOptions.commaMid;
                    }

                    if (hasStart || hasEnd) {
                        commaStart = hasStart ? value.commaStart : false;
                        commaEnd = hasEnd ? value.commaEnd : false;
                    } else if (hasEdge) {
                        commaStart = value.commaEdge;
                        commaEnd = value.commaEdge;
                    } else if (hasLegacyComma) {
                        commaStart = value.comma;
                        commaEnd = value.comma;
                    } else if (hasMid) {
                        commaStart = false;
                        commaEnd = false;
                    } else {
                        commaStart = transcriptFillerDefaultOptions.commaStart;
                        commaEnd = transcriptFillerDefaultOptions.commaEnd;
                    }

                    return {
                        commaMid: commaMid,
                        commaStart: commaStart,
                        commaEnd: commaEnd,
                        word: typeof value.word === 'boolean' ? value.word : transcriptFillerDefaultOptions.word
                    };
                }

                function transcriptFillerOptionsFromFlags(flags) {
                    flags = String(flags || '').toLowerCase().split(',').map(function (part) {
                        return part.trim();
                    });
                    if (!flags.length || (flags.length === 1 && !flags[0])) {
                        return normalizeTranscriptFillerOptions(transcriptFillerDefaultOptions);
                    }
                    var legacyComma = flags.indexOf('c') !== -1;
                    var legacyEdge = flags.indexOf('e') !== -1;
                    return {
                        commaMid: flags.indexOf('m') !== -1 || legacyComma,
                        commaStart: flags.indexOf('s') !== -1 || legacyEdge || legacyComma,
                        commaEnd: flags.indexOf('t') !== -1 || legacyEdge || legacyComma,
                        word: flags.indexOf('w') !== -1
                    };
                }

                function transcriptFillerFlags(options) {
                    options = normalizeTranscriptFillerOptions(options);
                    var flags = [];
                    if (options.commaMid) {
                        flags.push('m');
                    }
                    if (options.commaStart) {
                        flags.push('s');
                    }
                    if (options.commaEnd) {
                        flags.push('t');
                    }
                    if (options.word) {
                        flags.push('w');
                    }
                    return flags.join(',');
                }

                function transcriptFillerOptionsHtml(options) {
                    options = normalizeTranscriptFillerOptions(options);
                    return '<span class=\"transcript-filler-options\" role=\"group\" aria-label=\"Режим удаления\">'
                        + transcriptFillerOptionHtml('commaStart', 'фраза,', 'Удалять вводные в начале (Ну, … / После точки: Как бы, …)', options.commaStart)
                        + transcriptFillerOptionHtml('commaMid', ', фраза ,', 'Удалять вводные в запятых (…, как бы, …)', options.commaMid)
                        + transcriptFillerOptionHtml('commaEnd', ', фраза.', 'Удалять вводные в конце (…, как бы. / …, получается?)', options.commaEnd)
                        + transcriptFillerOptionHtml('word', 'фраза', 'Удалять целое слово или фразу между любыми разделителями', options.word)
                        + '</span>';
                }

                function transcriptFillerOptionHtml(option, label, title, active) {
                    return '<button class=\"transcript-filler-option' + (active ? ' is-active' : '') + '\" type=\"button\" data-filler-option=\"' + option + '\" aria-pressed=\"' + (active ? 'true' : 'false') + '\" title=\"' + escapeHtml(title) + '\">' + escapeHtml(label) + '</button>';
                }

                function transcriptFillerOptionsFromGroup(container) {
                    var options = normalizeTranscriptFillerOptions(transcriptFillerDefaultOptions);
                    if (!container || !container.querySelectorAll) {
                        return options;
                    }

                    Array.prototype.slice.call(container.querySelectorAll('.transcript-filler-option')).forEach(function (button) {
                        var option = button.dataset.fillerOption;
                        if (Object.prototype.hasOwnProperty.call(options, option)) {
                            options[option] = button.classList.contains('is-active');
                        }
                    });
                    return options;
                }

                function setTranscriptFillerOptionButton(button, active) {
                    button.classList.toggle('is-active', !!active);
                    button.setAttribute('aria-pressed', active ? 'true' : 'false');
                }

                function setTranscriptFillerOptions(container, options) {
                    options = normalizeTranscriptFillerOptions(options);
                    if (!container || !container.querySelectorAll) {
                        return;
                    }

                    Array.prototype.slice.call(container.querySelectorAll('.transcript-filler-option')).forEach(function (button) {
                        var option = button.dataset.fillerOption;
                        if (Object.prototype.hasOwnProperty.call(options, option)) {
                            setTranscriptFillerOptionButton(button, options[option]);
                        }
                    });
                }

                function onTranscriptFillerOptionClick(event) {
                    var button = event.target.closest ? event.target.closest('.transcript-filler-option') : null;
                    if (!button || !button.dataset.fillerOption) {
                        return;
                    }

                    setTranscriptFillerOptionButton(button, !button.classList.contains('is-active'));
                    var item = button.closest('.transcript-filler-item');
                    if (item) {
                        syncTranscriptFillerItemDirty(item);
                    }
                }

                function normalizeTranscriptSectionSearch(value) {
                    return String(value || '').toLowerCase().replace(/ё/g, 'е').replace(/\s+/g, '').trim();
                }

                var transcriptFillerFilterIndex = null;
                var transcriptAutocorrectFilterIndex = null;
                var transcriptStyleFilterIndex = null;
                var transcriptRulesFilterRaf = 0;
                var transcriptAutocorrectOpenState = { pending: null, timer: 0, raf: 0 };
                var punctuationCommaOpenState = { pending: null, timer: 0, raf: 0 };
                var transcriptStyleSearchState = { active: false, rootOpen: false, openStates: [] };
                var transcriptRulesSearchState = { active: false, openStates: [] };
                var transcriptSectionFilterStyleEl = null;
                var transcriptSectionFilterCss = { filler: '', autocorrect: '', punctuation: '', style: '' };
                var TRANSCRIPT_FILTER_AUTO_OPEN_MAX = 8;
                var TRANSCRIPT_FILTER_AUTO_OPEN_MIN_QUERY = 2;
                var TRANSCRIPT_FILTER_AUTO_OPEN_CHUNK = 2;

                function invalidateTranscriptFillerFilterIndex() {
                    transcriptFillerFilterIndex = null;
                    if (transcriptFillerList) {
                        delete transcriptFillerList.dataset.cssFilterReady;
                    }
                }

                function invalidateTranscriptAutocorrectFilterIndex() {
                    transcriptAutocorrectFilterIndex = null;
                    if (transcriptAutocorrectList) {
                        delete transcriptAutocorrectList.dataset.cssFilterReady;
                    }
                }

                function invalidateTranscriptStyleFilterIndex() {
                    transcriptStyleFilterIndex = null;
                    if (transcriptStyleList) {
                        delete transcriptStyleList.dataset.cssFilterReady;
                    }
                }

                function resetTranscriptStyleSearchState() {
                    transcriptStyleSearchState.active = false;
                    transcriptStyleSearchState.rootOpen = false;
                    transcriptStyleSearchState.openStates = [];
                }

                function captureTranscriptStyleSearchState(index) {
                    if (transcriptStyleSearchState.active || !index) {
                        return;
                    }
                    transcriptStyleSearchState.active = true;
                    transcriptStyleSearchState.rootOpen = !!(transcriptStyleGroup && transcriptStyleGroup.open);
                    transcriptStyleSearchState.openStates = index.groups.concat(index.items).map(function (record) {
                        return { element: record.el, open: record.el.open };
                    });
                }

                function restoreTranscriptStyleSearchState() {
                    if (!transcriptStyleSearchState.active) {
                        return;
                    }
                    if (transcriptStyleGroup && transcriptStyleGroup.isConnected) {
                        transcriptStyleGroup.open = transcriptStyleSearchState.rootOpen;
                    }
                    transcriptStyleSearchState.openStates.forEach(function (state) {
                        if (state.element && state.element.isConnected) {
                            state.element.open = state.open;
                            if (state.element.classList.contains('transcript-style-rule-group')) {
                                if (state.open) {
                                    ensureTranscriptStyleAutomaticRows(state.element);
                                } else {
                                    releaseTranscriptStyleAutomaticRows(state.element);
                                }
                            }
                        }
                    });
                    resetTranscriptStyleSearchState();
                }

                function syncTranscriptStyleGroupSearchVisibility(query, visibleCount) {
                    if (!transcriptStyleGroup) {
                        return;
                    }
                    var isSearching = !!String(query || '');
                    var hasMatches = Number(visibleCount) > 0;
                    transcriptStyleGroup.classList.toggle('is-hidden', isSearching && !hasMatches);
                    if (isSearching) {
                        transcriptStyleGroup.open = hasMatches;
                    }
                }

                function ensureTranscriptSectionFilterStyleEl() {
                    if (transcriptSectionFilterStyleEl && transcriptSectionFilterStyleEl.isConnected) {
                        return transcriptSectionFilterStyleEl;
                    }
                    transcriptSectionFilterStyleEl = document.getElementById('transcriptSectionFilterStyle');
                    if (!transcriptSectionFilterStyleEl) {
                        transcriptSectionFilterStyleEl = document.createElement('style');
                        transcriptSectionFilterStyleEl.id = 'transcriptSectionFilterStyle';
                        (document.head || document.documentElement).appendChild(transcriptSectionFilterStyleEl);
                    }
                    return transcriptSectionFilterStyleEl;
                }

                function setTranscriptSectionFilterCss(part, css) {
                    if (!Object.prototype.hasOwnProperty.call(transcriptSectionFilterCss, part)) {
                        return;
                    }
                    var nextPart = css || '';
                    if (transcriptSectionFilterCss[part] === nextPart) {
                        return;
                    }
                    transcriptSectionFilterCss[part] = nextPart;
                    var el = ensureTranscriptSectionFilterStyleEl();
                    el.textContent = transcriptSectionFilterCss.filler
                        + transcriptSectionFilterCss.autocorrect
                        + transcriptSectionFilterCss.punctuation
                        + transcriptSectionFilterCss.style;
                }

                function prepareTranscriptListForCssFilter(list, selector) {
                    if (!list || list.dataset.cssFilterReady === '1') {
                        return;
                    }
                    var nodes = list.querySelectorAll(selector);
                    for (var index = 0; index < nodes.length; index += 1) {
                        if (nodes[index].hidden) {
                            nodes[index].hidden = false;
                        }
                    }
                    list.dataset.cssFilterReady = '1';
                }

                function transcriptFilterAttrSelector(query) {
                    return '[data-search-key*=' + JSON.stringify(String(query || '')) + ']';
                }

                function buildTranscriptFillerFilterCss(query) {
                    if (!query) {
                        return '';
                    }
                    var match = transcriptFilterAttrSelector(query);
                    return '#transcriptFillerList.is-filtering .transcript-filler-item:not(' + match + '){display:none!important;}';
                }

                function buildTranscriptAutocorrectFilterCss(query) {
                    if (!query) {
                        return '';
                    }
                    var match = transcriptFilterAttrSelector(query);
                    return ''
                        + '#transcriptAutocorrectList.is-filtering .transcript-autocorrect-item:not(' + match + '){display:none!important;}'
                        + '#transcriptAutocorrectList.is-filtering .transcript-autocorrect-group:not(' + match + '):not(:has(.transcript-autocorrect-item' + match + ')){display:none!important;}'
                        + '#transcriptAutocorrectList.is-filtering .transcript-autocorrect-group:not(.transcript-autocorrect-singles):not(.transcript-autocorrect-system):is(' + match + ',:has(.transcript-autocorrect-item' + match + ')) .transcript-autocorrect-item{display:grid!important;}';
                }

                function buildPunctuationCommaFilterCss(query) {
                    if (!query) {
                        return '';
                    }
                    var match = transcriptFilterAttrSelector(query);
                    return ''
                        + '#punctuationCommaList.is-filtering .punctuation-comma-row:not(' + match + '){display:none!important;}'
                        + '#punctuationCommaList.is-filtering .punctuation-comma-group:not(' + match + '):not(:has(.punctuation-comma-row' + match + ')){display:none!important;}'
                        + '#punctuationCommaList.is-filtering .punctuation-comma-group:is(' + match + ',:has(.punctuation-comma-row' + match + ')) .punctuation-comma-row{display:grid!important;}';
                }

                function buildTranscriptStyleFilterCss(query) {
                    if (!query) {
                        return '';
                    }
                    var match = transcriptFilterAttrSelector(query);
                    var directCategoryMatch = '[data-base-search-key*=' + JSON.stringify(String(query || '')) + ']';
                    return ''
                        + '#transcriptStyleList.is-filtering .transcript-style-rule-group:not(' + match + '){display:none!important;}'
                        + '#transcriptStyleList.is-filtering .transcript-style-category-group:not(' + directCategoryMatch + '):not(:has(.transcript-style-rule-group' + match + ')){display:none!important;}'
                        + '#transcriptStyleList.is-filtering .transcript-style-category-group' + directCategoryMatch + ' .transcript-style-rule-group{display:block!important;}';
                }

                function ensureTranscriptSearchKey(element, rawText) {
                    if (!element) {
                        return '';
                    }
                    if (rawText != null) {
                        element.dataset.search = String(rawText || '');
                        element.dataset.searchKey = normalizeTranscriptSectionSearch(rawText);
                    } else if (!element.dataset.searchKey) {
                        element.dataset.searchKey = normalizeTranscriptSectionSearch(element.dataset.search || element.textContent || '');
                    }
                    return element.dataset.searchKey || '';
                }

                function refreshTranscriptFillerItemSearchKey(item) {
                    if (!item) {
                        return '';
                    }
                    var input = item.querySelector('.transcript-filler-input');
                    var text = input ? input.value : (item.dataset.original || '');
                    var key = ensureTranscriptSearchKey(item, text);
                    if (transcriptFillerFilterIndex && transcriptFillerFilterIndex.byEl) {
                        var rec = transcriptFillerFilterIndex.byEl.get(item);
                        if (rec) {
                            rec.key = key;
                        }
                    }
                    return key;
                }

                function refreshTranscriptAutocorrectItemSearchKey(item) {
                    if (!item) {
                        return '';
                    }
                    var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                    var replacementInput = item.querySelector('.transcript-autocorrect-replacement-input');
                    var source = sourceInput ? sourceInput.value : (item.dataset.originalSource || '');
                    var replacement = replacementInput ? replacementInput.value : (item.dataset.originalReplacement || '');
                    var key = ensureTranscriptSearchKey(item, source + ' ' + replacement + ' ' + (replacement ? '' : 'удалить'));
                    if (transcriptAutocorrectFilterIndex && transcriptAutocorrectFilterIndex.byEl) {
                        var rec = transcriptAutocorrectFilterIndex.byEl.get(item);
                        if (rec) {
                            rec.key = key;
                        }
                    }
                    return key;
                }

                function ensureTranscriptFillerFilterIndex() {
                    if (transcriptFillerFilterIndex || !transcriptFillerList) {
                        return transcriptFillerFilterIndex;
                    }
                    var items = [];
                    var byEl = typeof WeakMap === 'function' ? new WeakMap() : null;
                    var nodes = transcriptFillerList.querySelectorAll('.transcript-filler-item');
                    for (var index = 0; index < nodes.length; index += 1) {
                        var el = nodes[index];
                        var rec = {
                            el: el,
                            key: el.dataset.searchKey || ensureTranscriptSearchKey(el, el.dataset.search || '')
                        };
                        items.push(rec);
                        if (byEl) {
                            byEl.set(el, rec);
                        }
                    }
                    transcriptFillerFilterIndex = { items: items, byEl: byEl };
                    return transcriptFillerFilterIndex;
                }

                function ensureTranscriptAutocorrectFilterIndex() {
                    if (transcriptAutocorrectFilterIndex || !transcriptAutocorrectList) {
                        return transcriptAutocorrectFilterIndex;
                    }
                    var items = [];
                    var groups = [];
                    var byEl = typeof WeakMap === 'function' ? new WeakMap() : null;
                    var itemNodes = transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-item');
                    var groupItemsMap = typeof Map === 'function' ? new Map() : null;
                    for (var itemIndex = 0; itemIndex < itemNodes.length; itemIndex += 1) {
                        var itemEl = itemNodes[itemIndex];
                        var groupEl = itemEl.closest('.transcript-autocorrect-group');
                        var itemRec = {
                            el: itemEl,
                            key: itemEl.dataset.searchKey || ensureTranscriptSearchKey(itemEl, itemEl.dataset.search || ''),
                            groupEl: groupEl
                        };
                        items.push(itemRec);
                        if (byEl) {
                            byEl.set(itemEl, itemRec);
                        }
                        if (groupItemsMap && groupEl) {
                            var bucket = groupItemsMap.get(groupEl);
                            if (!bucket) {
                                bucket = [];
                                groupItemsMap.set(groupEl, bucket);
                            }
                            bucket.push(itemRec);
                        }
                    }
                    var groupNodes = transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-group');
                    for (var groupIndex = 0; groupIndex < groupNodes.length; groupIndex += 1) {
                        var groupNode = groupNodes[groupIndex];
                        groups.push({
                            el: groupNode,
                            key: groupNode.dataset.searchKey || ensureTranscriptSearchKey(groupNode, groupNode.dataset.search || ''),
                            isParadigm: !groupNode.classList.contains('transcript-autocorrect-singles')
                                && !groupNode.classList.contains('transcript-autocorrect-system'),
                            items: groupItemsMap ? (groupItemsMap.get(groupNode) || []) : items.filter(function (rec) {
                                return rec.groupEl === groupNode;
                            })
                        });
                    }
                    transcriptAutocorrectFilterIndex = { items: items, groups: groups, byEl: byEl };
                    return transcriptAutocorrectFilterIndex;
                }

                function ensureTranscriptStyleFilterIndex() {
                    if (transcriptStyleFilterIndex || !transcriptStyleList) {
                        return transcriptStyleFilterIndex;
                    }
                    var items = [];
                    var groups = [];
                    var nodes = transcriptStyleList.querySelectorAll('.transcript-style-rule-group');
                    for (var indexPosition = 0; indexPosition < nodes.length; indexPosition += 1) {
                        var el = nodes[indexPosition];
                        items.push({
                            el: el,
                            key: el.dataset.searchKey || ensureTranscriptSearchKey(el, el.dataset.search || ''),
                            groupEl: el.closest('.transcript-style-category-group')
                        });
                    }
                    var groupNodes = transcriptStyleList.querySelectorAll('.transcript-style-category-group');
                    for (var groupIndex = 0; groupIndex < groupNodes.length; groupIndex += 1) {
                        var groupEl = groupNodes[groupIndex];
                        groups.push({
                            el: groupEl,
                            baseKey: groupEl.dataset.baseSearchKey
                                || normalizeTranscriptSectionSearch(groupEl.dataset.baseSearch || ''),
                            items: items.filter(function (record) {
                                return record.groupEl === groupEl;
                            })
                        });
                    }
                    transcriptStyleFilterIndex = { items: items, groups: groups };
                    return transcriptStyleFilterIndex;
                }

                function cancelScheduledGroupOpen(state) {
                    state.pending = null;
                    clearTimeout(state.timer);
                    state.timer = 0;
                    if (state.raf) {
                        cancelAnimationFrame(state.raf);
                        state.raf = 0;
                    }
                }

                function flushScheduledGroupOpenChunk(state) {
                    state.raf = 0;
                    var pending = state.pending;
                    if (!pending || !pending.length) {
                        state.pending = null;
                        return;
                    }
                    var budget = TRANSCRIPT_FILTER_AUTO_OPEN_CHUNK;
                    while (budget > 0 && pending.length) {
                        var group = pending.shift();
                        budget -= 1;
                        if (group && group.isConnected && !group.hidden && !group.open) {
                            group.open = true;
                        }
                    }
                    if (pending.length) {
                        state.raf = requestAnimationFrame(function () {
                            flushScheduledGroupOpenChunk(state);
                        });
                    } else {
                        state.pending = null;
                    }
                }

                function scheduleGroupOpen(state, groups) {
                    cancelScheduledGroupOpen(state);
                    if (!groups || !groups.length) {
                        return;
                    }
                    state.pending = groups.slice();
                    state.timer = setTimeout(function () {
                        state.timer = 0;
                        flushScheduledGroupOpenChunk(state);
                    }, 160);
                }

                function cancelTranscriptAutocorrectGroupOpen() {
                    cancelScheduledGroupOpen(transcriptAutocorrectOpenState);
                }

                function scheduleTranscriptAutocorrectGroupOpen(groups) {
                    scheduleGroupOpen(transcriptAutocorrectOpenState, groups);
                }

                function cancelPunctuationCommaGroupOpen() {
                    cancelScheduledGroupOpen(punctuationCommaOpenState);
                }

                function schedulePunctuationCommaGroupOpen(groups) {
                    scheduleGroupOpen(punctuationCommaOpenState, groups);
                }

                function filterTranscriptFillerListNow(query) {
                    if (!transcriptFillerList) {
                        return 0;
                    }
                    query = String(query || '');
                    var index = ensureTranscriptFillerFilterIndex();
                    prepareTranscriptListForCssFilter(transcriptFillerList, '.transcript-filler-item');
                    if (!index || !index.items.length) {
                        transcriptFillerList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('filler', '');
                        setTranscriptFilterEmpty(transcriptFillerList, 'transcript-filler-empty', false);
                        return 0;
                    }
                    if (!query) {
                        transcriptFillerList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('filler', '');
                        setTranscriptFilterEmpty(transcriptFillerList, 'transcript-filler-empty', false);
                        return index.items.length;
                    }
                    transcriptFillerList.classList.add('is-filtering');
                    setTranscriptSectionFilterCss('filler', buildTranscriptFillerFilterCss(query));
                    var visibleCount = 0;
                    for (var i = 0; i < index.items.length; i += 1) {
                        if (index.items[i].key.indexOf(query) !== -1) {
                            visibleCount += 1;
                        }
                    }
                    setTranscriptFilterEmpty(transcriptFillerList, 'transcript-filler-empty', visibleCount === 0);
                    return visibleCount;
                }

                function filterTranscriptAutocorrectListNow(query) {
                    if (!transcriptAutocorrectList) {
                        return 0;
                    }
                    query = String(query || '');
                    var index = ensureTranscriptAutocorrectFilterIndex();
                    prepareTranscriptListForCssFilter(transcriptAutocorrectList,
                        '.transcript-autocorrect-item, .transcript-autocorrect-group');
                    if (!index || (!index.items.length && !index.groups.length)) {
                        transcriptAutocorrectList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('autocorrect', '');
                        cancelTranscriptAutocorrectGroupOpen();
                        setTranscriptFilterEmpty(transcriptAutocorrectList, 'transcript-autocorrect-empty', false);
                        return 0;
                    }

                    if (!query) {
                        transcriptAutocorrectList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('autocorrect', '');
                        cancelTranscriptAutocorrectGroupOpen();
                        setTranscriptFilterEmpty(transcriptAutocorrectList, 'transcript-autocorrect-empty', false);
                        return index.items.length;
                    }

                    transcriptAutocorrectList.classList.add('is-filtering');
                    setTranscriptSectionFilterCss('autocorrect', buildTranscriptAutocorrectFilterCss(query));

                    var visibleCount = 0;
                    var groupsToOpen = [];
                    for (var groupIndex = 0; groupIndex < index.groups.length; groupIndex += 1) {
                        var groupRec = index.groups[groupIndex];
                        var groupItems = groupRec.items;
                        var matchedItemCount = 0;
                        for (var gi = 0; gi < groupItems.length; gi += 1) {
                            if (groupItems[gi].key.indexOf(query) !== -1) {
                                matchedItemCount += 1;
                            }
                        }
                        var groupKeyMatched = groupRec.key.indexOf(query) !== -1;
                        var groupVisible = matchedItemCount > 0 || groupKeyMatched;
                        if (!groupVisible) {
                            continue;
                        }
                        if (groupRec.isParadigm) {
                            visibleCount += groupItems.length;
                            groupsToOpen.push(groupRec.el);
                        } else {
                            visibleCount += matchedItemCount;
                        }
                    }
                    if (query.length < TRANSCRIPT_FILTER_AUTO_OPEN_MIN_QUERY
                        || groupsToOpen.length > TRANSCRIPT_FILTER_AUTO_OPEN_MAX) {
                        cancelTranscriptAutocorrectGroupOpen();
                    } else {
                        scheduleTranscriptAutocorrectGroupOpen(groupsToOpen);
                    }
                    setTranscriptFilterEmpty(transcriptAutocorrectList, 'transcript-autocorrect-empty', visibleCount === 0);
                    return visibleCount;
                }

                function filterPunctuationCommaListNow(query) {
                    if (!punctuationCommaList) {
                        return 0;
                    }
                    query = String(query || '');
                    prepareTranscriptListForCssFilter(punctuationCommaList,
                        '.punctuation-comma-row, .punctuation-comma-group');
                    var rows = punctuationCommaList.querySelectorAll('.punctuation-comma-row');
                    var groups = punctuationCommaList.querySelectorAll('.punctuation-comma-group');
                    if (!rows.length) {
                        punctuationCommaList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('punctuation', '');
                        setTranscriptFilterEmpty(punctuationCommaList, 'transcript-autocorrect-empty', false);
                        return 0;
                    }
                    for (var rowIndex = 0; rowIndex < rows.length; rowIndex += 1) {
                        var row = rows[rowIndex];
                        if (!row.dataset.searchKey) {
                            if (!row.dataset.search) {
                                var title = row.querySelector('.setting-title');
                                var description = row.querySelector('.setting-description');
                                ensureTranscriptSearchKey(row, (title ? title.textContent : '') + ' ' + (description ? description.textContent : ''));
                            } else {
                                ensureTranscriptSearchKey(row, row.dataset.search);
                            }
                        }
                    }
                    for (var groupIndex = 0; groupIndex < groups.length; groupIndex += 1) {
                        var group = groups[groupIndex];
                        if (!group.dataset.searchKey) {
                            ensureTranscriptSearchKey(group, group.dataset.search || '');
                        }
                    }
                    if (!query) {
                        punctuationCommaList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('punctuation', '');
                        cancelPunctuationCommaGroupOpen();
                        setTranscriptFilterEmpty(punctuationCommaList, 'transcript-autocorrect-empty', false);
                        return rows.length;
                    }
                    punctuationCommaList.classList.add('is-filtering');
                    setTranscriptSectionFilterCss('punctuation', buildPunctuationCommaFilterCss(query));

                    var visibleCount = 0;
                    var groupsToOpen = [];
                    for (var gi = 0; gi < groups.length; gi += 1) {
                        var groupEl = groups[gi];
                        var groupKey = groupEl.dataset.searchKey || '';
                        var groupRows = groupEl.querySelectorAll('.punctuation-comma-row');
                        var matched = groupKey.indexOf(query) !== -1;
                        if (!matched) {
                            for (var ri = 0; ri < groupRows.length; ri += 1) {
                                if ((groupRows[ri].dataset.searchKey || '').indexOf(query) !== -1) {
                                    matched = true;
                                    break;
                                }
                            }
                        }
                        if (!matched) {
                            continue;
                        }
                        visibleCount += groupRows.length;
                        if (!groupEl.open) {
                            groupsToOpen.push(groupEl);
                        }
                    }
                    if (query.length < TRANSCRIPT_FILTER_AUTO_OPEN_MIN_QUERY
                        || groupsToOpen.length > TRANSCRIPT_FILTER_AUTO_OPEN_MAX) {
                        cancelPunctuationCommaGroupOpen();
                    } else {
                        schedulePunctuationCommaGroupOpen(groupsToOpen);
                    }
                    setTranscriptFilterEmpty(punctuationCommaList, 'transcript-autocorrect-empty', visibleCount === 0);
                    return visibleCount;
                }

                function filterTranscriptStyleListNow(query) {
                    if (!transcriptStyleList) {
                        return 0;
                    }
                    query = String(query || '');
                    var index = ensureTranscriptStyleFilterIndex();
                    prepareTranscriptListForCssFilter(transcriptStyleList,
                        '.transcript-style-category-group, .transcript-style-rule-group');
                    if (!index || !index.items.length) {
                        transcriptStyleList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('style', '');
                        restoreTranscriptStyleSearchState();
                        syncTranscriptStyleGroupSearchVisibility(query, 0);
                        setTranscriptFilterEmpty(transcriptStyleList, 'transcript-style-empty', false);
                        return 0;
                    }
                    if (!query) {
                        transcriptStyleList.classList.remove('is-filtering');
                        setTranscriptSectionFilterCss('style', '');
                        restoreTranscriptStyleSearchState();
                        syncTranscriptStyleGroupSearchVisibility('', index.items.length);
                        setTranscriptFilterEmpty(transcriptStyleList, 'transcript-style-empty', false);
                        return index.items.length;
                    }
                    captureTranscriptStyleSearchState(index);
                    transcriptStyleList.classList.add('is-filtering');
                    setTranscriptSectionFilterCss('style', buildTranscriptStyleFilterCss(query));
                    var visibleCount = 0;
                    var directMatches = [];
                    index.groups.forEach(function (group) {
                        var categoryMatched = group.baseKey.indexOf(query) !== -1;
                        var matchedItems = categoryMatched ? group.items : group.items.filter(function (record) {
                            return record.key.indexOf(query) !== -1;
                        });
                        var matched = matchedItems.length > 0;
                        group.el.open = matched;
                        visibleCount += matchedItems.length;
                        group.items.forEach(function (record) {
                            var directMatch = !categoryMatched && record.key.indexOf(query) !== -1;
                            if (directMatch) {
                                directMatches.push(record.el);
                            }
                            record.el.open = false;
                            releaseTranscriptStyleAutomaticRows(record.el);
                        });
                    });
                    if (query.length >= TRANSCRIPT_FILTER_AUTO_OPEN_MIN_QUERY
                        && directMatches.length <= TRANSCRIPT_FILTER_AUTO_OPEN_MAX) {
                        for (var directIndex = 0; directIndex < directMatches.length; directIndex += 1) {
                            directMatches[directIndex].open = true;
                            ensureTranscriptStyleAutomaticRows(directMatches[directIndex]);
                            revealTranscriptStyleAutomaticMatch(directMatches[directIndex], query);
                        }
                    }
                    syncTranscriptStyleGroupSearchVisibility(query, visibleCount);
                    setTranscriptFilterEmpty(transcriptStyleList, 'transcript-style-empty', visibleCount === 0);
                    return visibleCount;
                }

                function revealTranscriptStyleAutomaticMatch(rule, query) {
                    if (!rule || !query) {
                        return;
                    }
                    var section = rule.querySelector('.transcript-style-automatic-section');
                    if (!section) {
                        return;
                    }
                    var hasVariantMatch = transcriptStyleVariantValues(section.dataset.variants || '').some(function (variant) {
                        return normalizeTranscriptSectionSearch(variant).indexOf(query) !== -1;
                    });
                    if (!hasVariantMatch) {
                        return;
                    }
                    var renderedMatch = Array.prototype.slice.call(section.querySelectorAll('.transcript-style-automatic-item')).some(function (item) {
                        return String(item.dataset.searchKey || '').indexOf(query) !== -1;
                    });
                    if (renderedMatch) {
                        return;
                    }
                    var list = section.querySelector('.transcript-style-automatic-variants');
                    var toggle = section.querySelector('.transcript-style-variants-toggle');
                    if (list) {
                        section.classList.add('is-expanded');
                        renderTranscriptStyleAutomaticSection(section, 0);
                    }
                    if (toggle) {
                        toggle.textContent = 'Свернуть';
                        toggle.setAttribute('aria-expanded', 'true');
                    }
                }

                function transcriptRuleGroups() {
                    if (!jobTranscriptRulesSection) {
                        return [];
                    }
                    return Array.prototype.slice.call(jobTranscriptRulesSection.children).filter(function (element) {
                        return element.tagName === 'DETAILS' && element.classList.contains('vscode-settings-group')
                            && element.id !== 'subtitleCorrectionSection';
                    });
                }

                function restoreTranscriptRuleGroups(groups) {
                    groups.forEach(function (group) {
                        group.classList.remove('is-hidden');
                    });
                    if (transcriptRulesSearchState.active) {
                        transcriptRulesSearchState.openStates.forEach(function (state) {
                            if (state.group && state.group.isConnected) {
                                state.group.open = state.open;
                            }
                        });
                    }
                    transcriptRulesSearchState.active = false;
                    transcriptRulesSearchState.openStates = [];
                    if (transcriptRulesSearchEmpty) {
                        transcriptRulesSearchEmpty.classList.add('is-hidden');
                    }
                }

                function applyTranscriptRuleGroupFilter(groups, matchedGroups) {
                    if (!transcriptRulesSearchState.active) {
                        transcriptRulesSearchState.active = true;
                        transcriptRulesSearchState.openStates = groups.map(function (group) {
                            return { group: group, open: group.open };
                        });
                    }

                    groups.forEach(function (group) {
                        var matched = matchedGroups.indexOf(group) !== -1;
                        group.classList.toggle('is-hidden', !matched);
                        if (matched) {
                            group.open = group === matchedGroups[0];
                        }
                    });
                    if (transcriptRulesSearchEmpty) {
                        transcriptRulesSearchEmpty.classList.toggle('is-hidden', matchedGroups.length > 0);
                    }
                }

                function filterTranscriptRulesNow() {
                    var query = normalizeTranscriptSectionSearch(transcriptRulesSearch ? transcriptRulesSearch.value : '');
                    if (query && (!transcriptAutocorrectListReady || !transcriptStyleListReady)) {
                        requestTranscriptRuleLists();
                        if (transcriptRulesSearchEmpty) {
                            transcriptRulesSearchEmpty.textContent = 'Загрузка правил…';
                            transcriptRulesSearchEmpty.classList.remove('is-hidden');
                        }
                        return;
                    }
                    if (transcriptRulesSearchEmpty) {
                        transcriptRulesSearchEmpty.textContent = 'Ничего не найдено.';
                        transcriptRulesSearchEmpty.classList.add('is-hidden');
                    }
                    if (jobTranscriptRulesSection) {
                        jobTranscriptRulesSection.classList.toggle('is-transcript-rules-searching', !!query);
                    }
                    var results = [
                        { list: transcriptAutocorrectList, count: filterTranscriptAutocorrectListNow(query) },
                        { list: transcriptFillerList, count: filterTranscriptFillerListNow(query) },
                        { list: punctuationCommaList, count: filterPunctuationCommaListNow(query) },
                        { list: transcriptStyleList, count: filterTranscriptStyleListNow(query) }
                    ];
                    var groups = transcriptRuleGroups();
                    if (!query) {
                        restoreTranscriptRuleGroups(groups);
                    } else {
                        var matchedGroups = groups.filter(function (group) {
                            return results.some(function (result) {
                                return result.count > 0 && result.list && group.contains(result.list);
                            });
                        });
                        applyTranscriptRuleGroupFilter(groups, matchedGroups);
                    }
                    if (typeof scheduleQuickActionsRefresh === 'function') {
                        scheduleQuickActionsRefresh();
                    }
                }

                function filterTranscriptRules() {
                    if (transcriptRulesFilterRaf) {
                        return;
                    }
                    transcriptRulesFilterRaf = requestAnimationFrame(function () {
                        transcriptRulesFilterRaf = 0;
                        filterTranscriptRulesNow();
                    });
                }

                function filterTranscriptFillerList() {
                    filterTranscriptRules();
                }

                function filterTranscriptAutocorrectList() {
                    filterTranscriptRules();
                }

                function filterPunctuationCommaList() {
                    filterTranscriptRules();
                }

                function removeTranscriptFilterIndexItem(index, el) {
                    if (!index || !el) {
                        return;
                    }
                    for (var i = index.items.length - 1; i >= 0; i -= 1) {
                        if (index.items[i].el === el) {
                            index.items.splice(i, 1);
                        }
                    }
                    if (index.groups) {
                        for (var g = index.groups.length - 1; g >= 0; g -= 1) {
                            var groupRec = index.groups[g];
                            if (groupRec.el === el) {
                                index.groups.splice(g, 1);
                                continue;
                            }
                            for (var gi = groupRec.items.length - 1; gi >= 0; gi -= 1) {
                                if (groupRec.items[gi].el === el) {
                                    groupRec.items.splice(gi, 1);
                                }
                            }
                        }
                    }
                    if (index.byEl && typeof index.byEl.delete === 'function') {
                        index.byEl.delete(el);
                    }
                }

                var transcriptAutocorrectDefaultOptions = {
                    matchCase: false,
                    wholeWord: true,
                    regex: false,
                    preserveCase: true,
                    typedCase: false
                };

                function normalizeTranscriptAutocorrectOptions(value) {
                    value = value || {};
                    var properCase = !!value.properCase;
                    var typedCase = typeof value.typedCase === 'boolean' ? value.typedCase : transcriptAutocorrectDefaultOptions.typedCase;
                    if (properCase) {
                        typedCase = false;
                    }
                    if (typedCase) {
                        properCase = false;
                    }
                    return {
                        matchCase: !!value.matchCase,
                        wholeWord: typeof value.wholeWord === 'boolean' ? value.wholeWord : transcriptAutocorrectDefaultOptions.wholeWord,
                        regex: !!value.regex,
                        preserveCase: typeof value.preserveCase === 'boolean' ? value.preserveCase : transcriptAutocorrectDefaultOptions.preserveCase,
                        properCase: properCase,
                        typedCase: typedCase
                    };
                }

                function transcriptAutocorrectOptionsFromFlags(flags) {
                    flags = String(flags || '').toLowerCase().split(',').map(function (part) {
                        return part.trim();
                    });
                    if (!flags.length || (flags.length === 1 && !flags[0])) {
                        return normalizeTranscriptAutocorrectOptions(transcriptAutocorrectDefaultOptions);
                    }
                    return normalizeTranscriptAutocorrectOptions({
                        matchCase: flags.indexOf('c') !== -1,
                        wholeWord: flags.indexOf('w') !== -1,
                        regex: flags.indexOf('r') !== -1,
                        preserveCase: flags.indexOf('p') !== -1,
                        properCase: flags.indexOf('n') !== -1,
                        typedCase: flags.indexOf('t') !== -1
                    });
                }

                function transcriptAutocorrectFlags(options) {
                    options = normalizeTranscriptAutocorrectOptions(options);
                    var flags = [options.matchCase ? 'c' : 'i'];
                    if (options.wholeWord) {
                        flags.push('w');
                    }
                    if (options.regex) {
                        flags.push('r');
                    }
                    if (options.preserveCase) {
                        flags.push('p');
                    }
                    if (options.properCase) {
                        flags.push('n');
                    }
                    if (options.typedCase) {
                        flags.push('t');
                    }
                    return flags.join(',');
                }

                function transcriptAutocorrectModeLabel(options) {
                    options = normalizeTranscriptAutocorrectOptions(options);
                    var labels = [options.matchCase ? 'учитывать регистр' : 'любой регистр'];
                    labels.push(options.wholeWord ? 'слово целиком' : 'любой фрагмент');
                    if (options.regex) {
                        labels.push('regex');
                    }
                    if (options.preserveCase && !options.matchCase) {
                        labels.push('сохранить регистр');
                    }
                    return labels.join(', ');
                }

                function transcriptAutocorrectOptionsHtml(options, mixedOptions) {
                    options = normalizeTranscriptAutocorrectOptions(options);
                    mixedOptions = mixedOptions || {};
                    return '<span class=\"transcript-autocorrect-options\" role=\"group\" aria-label=\"Режим автоправки\">'
                        + transcriptAutocorrectOptionHtml('matchCase', 'Aa', 'Учитывать регистр', options.matchCase, mixedOptions.matchCase)
                        + transcriptAutocorrectOptionHtml('wholeWord', 'ab', 'Искать слово или фразу целиком', options.wholeWord, mixedOptions.wholeWord)
                        + transcriptAutocorrectOptionHtml('regex', '.*', 'Регулярное выражение', options.regex, mixedOptions.regex)
                        + transcriptAutocorrectOptionHtml('preserveCase', 'A=a', 'Сохранять регистр найденного текста', options.preserveCase, mixedOptions.preserveCase)
                        + transcriptAutocorrectOptionHtml('typedCase', 'аА', 'Как в поле «заменять на» (без нормализации регистра)', options.typedCase, mixedOptions.typedCase)
                        + '</span>';
                }

                function transcriptAutocorrectOptionHtml(option, label, title, active, mixed) {
                    var stateClass = mixed ? ' is-mixed' : (active ? ' is-active' : '');
                    var mixedAttribute = mixed ? ' data-mixed=\"true\"' : '';
                    var pressed = mixed ? 'mixed' : (active ? 'true' : 'false');
                    var baseTitle = title;
                    if (mixed) {
                        title += '. У вариантов разные значения; нажатие применит один режим ко всей строке';
                    }
                    return '<button class=\"transcript-autocorrect-option' + stateClass + '\" type=\"button\" data-autocorrect-option=\"' + option + '\" data-base-title=\"' + escapeHtml(baseTitle) + '\"' + mixedAttribute + ' aria-pressed=\"' + pressed + '\" title=\"' + escapeHtml(title) + '\">' + escapeHtml(label) + '</button>';
                }

                function transcriptAutocorrectOptionsFromGroup(container, baseFlags) {
                    var options = typeof baseFlags === 'string'
                        ? transcriptAutocorrectOptionsFromFlags(baseFlags)
                        : normalizeTranscriptAutocorrectOptions(transcriptAutocorrectDefaultOptions);
                    if (!container || !container.querySelectorAll) {
                        return options;
                    }

                    Array.prototype.slice.call(container.querySelectorAll('.transcript-autocorrect-option')).forEach(function (button) {
                        var option = button.dataset.autocorrectOption;
                        if (Object.prototype.hasOwnProperty.call(options, option) && button.dataset.mixed !== 'true') {
                            options[option] = button.classList.contains('is-active');
                        }
                    });
                    var preserveCaseButton = container.querySelector('[data-autocorrect-option="preserveCase"]');
                    if (preserveCaseButton && preserveCaseButton.dataset.explicit === 'true') {
                        options.properCase = false;
                    }
                    var typedCaseButton = container.querySelector('[data-autocorrect-option="typedCase"]');
                    if (typedCaseButton && typedCaseButton.classList.contains('is-active')) {
                        options.properCase = false;
                    }
                    return normalizeTranscriptAutocorrectOptions(options);
                }

                function transcriptAutocorrectOptionsForItem(item) {
                    if (!item) {
                        return normalizeTranscriptAutocorrectOptions(transcriptAutocorrectDefaultOptions);
                    }
                    var row = item.closest ? item.closest('.transcript-autocorrect-matrix-row') : null;
                    var container = row
                        ? row.querySelector('.transcript-autocorrect-matrix-settings')
                        : item;
                    var baseFlags = String(item.dataset.originalFlags || '');
                    return transcriptAutocorrectOptionsFromGroup(container || item, baseFlags);
                }

                function setTranscriptAutocorrectOptionButton(button, active) {
                    button.classList.remove('is-mixed');
                    delete button.dataset.mixed;
                    delete button.dataset.explicit;
                    button.classList.toggle('is-active', !!active);
                    button.setAttribute('aria-pressed', active ? 'true' : 'false');
                    if (button.dataset.baseTitle) {
                        button.title = button.dataset.baseTitle;
                    }
                }

                function setTranscriptAutocorrectOptionButtonMixed(button) {
                    button.classList.remove('is-active');
                    button.classList.add('is-mixed');
                    button.dataset.mixed = 'true';
                    delete button.dataset.explicit;
                    button.setAttribute('aria-pressed', 'mixed');
                    if (button.dataset.baseTitle) {
                        button.title = button.dataset.baseTitle + '. У вариантов разные значения; нажатие применит один режим ко всей строке';
                    }
                }

                function setTranscriptAutocorrectOptions(container, options) {
                    options = normalizeTranscriptAutocorrectOptions(options);
                    if (!container || !container.querySelectorAll) {
                        return;
                    }

                    Array.prototype.slice.call(container.querySelectorAll('.transcript-autocorrect-option')).forEach(function (button) {
                        var option = button.dataset.autocorrectOption;
                        if (Object.prototype.hasOwnProperty.call(options, option)) {
                            setTranscriptAutocorrectOptionButton(button, options[option]);
                        }
                    });
                }

                function syncTranscriptAutocorrectMatrixSettings(row) {
                    if (!row) {
                        return;
                    }
                    var settings = row.querySelector('.transcript-autocorrect-matrix-settings');
                    var items = Array.prototype.slice.call(row.querySelectorAll('.transcript-autocorrect-item'));
                    if (!settings || !items.length) {
                        return;
                    }
                    Array.prototype.slice.call(settings.querySelectorAll('.transcript-autocorrect-option')).forEach(function (button) {
                        var option = button.dataset.autocorrectOption;
                        if (!option) {
                            return;
                        }
                        var firstOptions = transcriptAutocorrectOptionsFromFlags(items[0].dataset.originalFlags || '');
                        var firstValue = !!firstOptions[option];
                        var mixed = items.slice(1).some(function (item) {
                            var options = transcriptAutocorrectOptionsFromFlags(item.dataset.originalFlags || '');
                            return !!options[option] !== firstValue;
                        });
                        if (mixed) {
                            setTranscriptAutocorrectOptionButtonMixed(button);
                        } else {
                            setTranscriptAutocorrectOptionButton(button, firstValue);
                        }
                    });
                }

                function onTranscriptAutocorrectOptionClick(event) {
                    var button = event.target.closest ? event.target.closest('.transcript-autocorrect-option') : null;
                    if (!button || button.classList.contains('transcript-autocorrect-regex-help') || button.classList.contains('transcript-autocorrect-rule-help') || !button.dataset.autocorrectOption) {
                        return;
                    }

                    event.preventDefault();
                    var option = button.dataset.autocorrectOption;
                    var nextActive = !button.classList.contains('is-active');
                    setTranscriptAutocorrectOptionButton(button, nextActive);
                    button.dataset.explicit = 'true';
                    var matrixSettings = button.closest('.transcript-autocorrect-matrix-settings');
                    var optionItem = matrixSettings
                        || button.closest('.transcript-autocorrect-item')
                        || button.closest('.transcript-autocorrect-form-options')
                        || button.closest('.transcript-autocorrect-form');
                    var container = optionItem
                        ? (optionItem.querySelector('.transcript-autocorrect-options')
                            || optionItem.querySelector('.transcript-autocorrect-form-options-row')
                            || optionItem)
                        : null;
                    if (container && nextActive && option === 'typedCase') {
                        Array.prototype.slice.call(container.querySelectorAll('.transcript-autocorrect-option')).forEach(function (peer) {
                            if (peer.dataset.autocorrectOption === 'properCase') {
                                setTranscriptAutocorrectOptionButton(peer, false);
                            }
                        });
                    }
                    if (optionItem && optionItem.classList.contains('transcript-autocorrect-item')) {
                        syncTranscriptAutocorrectItemDirty(optionItem);
                    } else if (matrixSettings) {
                        var matrixRow = matrixSettings.closest('.transcript-autocorrect-matrix-row');
                        Array.prototype.slice.call(matrixRow ? matrixRow.querySelectorAll('.transcript-autocorrect-item') : []).forEach(function (item) {
                            syncTranscriptAutocorrectItemDirty(item);
                        });
                        syncTranscriptAutocorrectMatrixRowState(matrixRow);
                    }
                    filterTranscriptAutocorrectList();
                }

                function setTranscriptFilterEmpty(list, emptyClass, show) {
                    if (!list) {
                        return;
                    }

                    var marker = list.querySelector('.transcript-filter-empty');
                    if (!marker) {
                        marker = document.createElement('div');
                        marker.className = emptyClass + ' transcript-filter-empty';
                        marker.textContent = 'Ничего не найдено.';
                        list.appendChild(marker);
                    }
                    marker.hidden = !show;
                }

                var openTranscriptTopics = null;

                function positionTranscriptTopicsMenu() {
                    var root = openTranscriptTopics;
                    if (!root) return;
                    if (!root.isConnected || !root.open) {
                        openTranscriptTopics = null;
                        return;
                    }
                    var menu = root.querySelector('.transcript-autocorrect-topics-menu');
                    var group = root.closest('.vscode-settings-group, .transcript-autocorrect-list, .transcript-autocorrect-settings');
                    if (!menu || !group) return;
                    var anchor = root.getBoundingClientRect();
                    var viewport = dashboardContent.getBoundingClientRect();
                    var top = Math.max(0, viewport.top);
                    var bottom = Math.min(window.innerHeight, viewport.bottom);
                    if (anchor.bottom <= top || anchor.top >= bottom) {
                        root.open = false;
                        return;
                    }

                    var bounds = group.getBoundingClientRect();
                    var left = Math.max(bounds.left, viewport.left, 0) + 8;
                    var right = Math.min(bounds.right, viewport.right, window.innerWidth) - 8;
                    var width = Math.max(0, Math.min(320, right - left));
                    menu.style.minWidth = Math.min(220, width) + 'px';
                    menu.style.maxWidth = width + 'px';
                    menu.style.right = 'auto';
                    menu.style.left = Math.max(left, Math.min(anchor.right, right) - menu.offsetWidth) - anchor.left + 'px';

                    // Leave a gap at both the trigger and the scrollable panel edge.
                    var below = bottom - anchor.bottom - 12;
                    var above = anchor.top - top - 12;
                    var upwards = below < Math.min(260, menu.scrollHeight + 2) && above > below;
                    menu.style.top = upwards ? 'auto' : '';
                    menu.style.bottom = upwards ? 'calc(100% + 4px)' : '';
                    menu.style.maxHeight = Math.max(0, Math.min(260, upwards ? above : below)) + 'px';
                }

                function onTranscriptAutocorrectTopicsToggle(event) {
                    var root = event.target;
                    if (!root.matches('.transcript-autocorrect-topics')) return;
                    if (!root.open) {
                        if (openTranscriptTopics === root) openTranscriptTopics = null;
                        return;
                    }
                    if (openTranscriptTopics && openTranscriptTopics !== root) openTranscriptTopics.open = false;
                    openTranscriptTopics = root;
                    positionTranscriptTopicsMenu();
                    var menu = root.querySelector('.transcript-autocorrect-topics-menu');
                    if (menu) menu.scrollTop = 0;
                }

                function dismissTranscriptTopicsOutside(event) {
                    if (openTranscriptTopics && !openTranscriptTopics.contains(event.target)) {
                        openTranscriptTopics.open = false;
                    }
                }

                function onTranscriptTopicsKeydown(event) {
                    var root = event.target.closest('.transcript-autocorrect-topics[open]');
                    if (!root || event.isComposing) return;
                    if (event.key === 'Escape') {
                        event.preventDefault();
                        event.stopPropagation();
                        root.open = false;
                        root.querySelector('summary').focus({ preventScroll: true });
                    } else if (event.key === 'Enter' && event.target.matches('input[type=checkbox]')) {
                        // A focused topic must never submit the rule or save another draft.
                        event.preventDefault();
                        event.stopPropagation();
                        event.target.click();
                    }
                }

                function transcriptAutocorrectBatchPayload(items) {
                    return items.map(function (item) {
                        var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                        var replacementInput = item.querySelector('.transcript-autocorrect-replacement-input');
                        var fields = [
                            item.dataset.originalSource || '',
                            item.dataset.originalReplacement || '',
                            item.dataset.originalFlags || transcriptAutocorrectFlags(transcriptAutocorrectDefaultOptions),
                            sourceInput ? sourceInput.value.trim() : '',
                            replacementInput ? replacementInput.value.trim() : '',
                            transcriptAutocorrectFlags(transcriptAutocorrectOptionsForItem(item))
                        ];
                        return fields.map(function (field) {
                            return encodeURIComponent(String(field || ''));
                        }).join('\t');
                    }).join('\n');
                }

                function onTranscriptAutocorrectListClick(event) {
                    var topicsControl = event.target.closest ? event.target.closest('.transcript-autocorrect-topics') : null;
                    if (topicsControl) {
                        event.stopPropagation();
                        if (topicsControl.closest('.transcript-autocorrect-group-toggle')) {
                            var topicsSummary = event.target.closest('.transcript-autocorrect-topics-summary');
                            if (topicsSummary) {
                                event.preventDefault();
                                topicsControl.open = !topicsControl.open;
                                return;
                            }
                            // Menu checkboxes/clear must keep default click behavior.
                            if (event.target.closest('.transcript-autocorrect-topics-menu')) {
                                return;
                            }
                            event.preventDefault();
                        }
                    }

                    var matrixSave = event.target.closest ? event.target.closest('.transcript-autocorrect-matrix-save') : null;
                    if (matrixSave) {
                        event.preventDefault();
                        var matrixRow = matrixSave.closest('.transcript-autocorrect-matrix-row');
                        if (!matrixRow || matrixSave.disabled) {
                            return;
                        }
                        var dirtyItems = Array.prototype.slice.call(matrixRow.querySelectorAll('.transcript-autocorrect-item.is-dirty'));
                        if (!dirtyItems.length) {
                            setSettingsMessage('Строка не изменилась.', false);
                            return;
                        }
                        var hasEmptySource = dirtyItems.some(function (item) {
                            var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                            return !sourceInput || !sourceInput.value.trim();
                        });
                        if (hasEmptySource) {
                            setSettingsMessage('Укажите ошибочный вариант для каждой ячейки.', true);
                            return;
                        }
                        matrixSave.disabled = true;
                        setSettingsMessage('Сохраняю строку словоформ...', false);
                        chrome.webview.postMessage('transcriptAutocorrect|updateBatch|'
                            + encodeURIComponent(transcriptAutocorrectBatchPayload(dirtyItems)));
                        return;
                    }

                    var groupReset = event.target.closest ? event.target.closest('.transcript-autocorrect-group-reset') : null;
                    if (groupReset) {
                        event.preventDefault();
                        event.stopPropagation();
                        if (groupReset.getAttribute('aria-disabled') === 'true' || groupReset.classList.contains('is-disabled')) {
                            return;
                        }
                        openConfirmModal({
                            title: 'Восстановить системные',
                            subtitle: 'Сброс общих системных автоправок.',
                            message: 'Правила в «Полезные» вернутся к заводским значениям. Остальные автоправки не изменятся.',
                            acceptText: 'Восстановить',
                            danger: true
                        }, function () {
                            groupReset.setAttribute('aria-disabled', 'true');
                            groupReset.classList.add('is-disabled');
                            setSettingsMessage('Восстанавливаю системные автоправки...', false);
                            chrome.webview.postMessage('transcriptAutocorrect|resetSystem');
                        });
                        return;
                    }

                    var groupDelete = event.target.closest ? event.target.closest('.transcript-autocorrect-group-delete') : null;
                    if (groupDelete) {
                        event.preventDefault();
                        event.stopPropagation();
                        if (groupDelete.getAttribute('aria-disabled') === 'true' || groupDelete.classList.contains('is-disabled')) {
                            return;
                        }
                        var groupId = groupDelete.getAttribute('data-group-id') || '';
                        if (!groupId || groupId === '__system__') {
                            return;
                        }
                        var group = groupDelete.closest('.transcript-autocorrect-group');
                        var lemmaNode = group ? group.querySelector('.transcript-autocorrect-group-title') : null;
                        var lemma = lemmaNode ? lemmaNode.textContent.trim() : 'словоформы';
                        openConfirmModal({
                            title: 'Удалить словоформы',
                            subtitle: 'Удаление всей группы автоправок.',
                            message: 'Будут удалены все формы для «' + lemma + '».',
                            acceptText: 'Удалить',
                            danger: true
                        }, function () {
                            removeTranscriptAutocorrectGroupOptimistic(group);
                            chrome.webview.postMessage('transcriptAutocorrect|deleteGroup|' + encodeURIComponent(groupId));
                        });
                        return;
                    }

                    var topicsClear = event.target.closest ? event.target.closest('.transcript-autocorrect-topics-clear') : null;
                    if (topicsClear) {
                        event.preventDefault();
                        event.stopPropagation();
                        var topicsRoot = topicsClear.closest('.transcript-autocorrect-topics');
                        if (!topicsRoot) {
                            return;
                        }
                        Array.prototype.slice.call(topicsRoot.querySelectorAll('input[type=\"checkbox\"]')).forEach(function (box) {
                            box.checked = false;
                        });
                        syncTranscriptAutocorrectTopicsSummary(topicsRoot);
                        commitTranscriptAutocorrectTopics(topicsRoot);
                        return;
                    }

                    var saveButton = event.target.closest ? event.target.closest('.transcript-autocorrect-save') : null;
                    var deleteButton = event.target.closest ? event.target.closest('.transcript-autocorrect-delete') : null;
                    var button = saveButton || deleteButton;
                    if (!button || button.disabled) {
                        return;
                    }

                    var item = button.closest('.transcript-autocorrect-item');
                    if (!item) {
                        return;
                    }

                    var originalSource = item.dataset.originalSource || '';
                    var originalReplacement = item.dataset.originalReplacement || '';
                    var sourceInput = item.querySelector('.transcript-autocorrect-source-input');
                    var replacementInput = item.querySelector('.transcript-autocorrect-replacement-input');
                    var source = sourceInput ? sourceInput.value.trim() : '';
                    var replacement = replacementInput ? replacementInput.value.trim() : '';

                    if (saveButton) {
                        if (!source) {
                            setSettingsMessage('Введите слово или фразу для автоправки.', true);
                            return;
                        }
                        var originalFlags = item.dataset.originalFlags || transcriptAutocorrectFlags(transcriptAutocorrectDefaultOptions);
                        var flags = transcriptAutocorrectFlags(transcriptAutocorrectOptionsForItem(item));
                        if (source === originalSource && replacement === originalReplacement && flags === originalFlags) {
                            setSettingsMessage('Автоправка не изменилась.', false);
                            return;
                        }
                        saveButton.disabled = true;
                        setSettingsMessage('Сохраняю автоправку...', false);
                        chrome.webview.postMessage('transcriptAutocorrect|update|'
                            + encodeURIComponent(originalSource) + '|'
                            + encodeURIComponent(originalReplacement) + '|'
                            + encodeURIComponent(originalFlags) + '|'
                            + encodeURIComponent(source) + '|'
                            + encodeURIComponent(replacement) + '|'
                            + encodeURIComponent(flags));
                        return;
                    }

                    removeTranscriptAutocorrectItemOptimistic(item);
                    chrome.webview.postMessage('transcriptAutocorrect|delete|'
                        + encodeURIComponent(originalSource) + '|'
                        + encodeURIComponent(originalReplacement) + '|'
                        + encodeURIComponent(item.dataset.originalFlags || transcriptAutocorrectFlags(transcriptAutocorrectDefaultOptions)));
                }

                var transcriptAutocorrectSkipNextFullRender = false;

                function transcriptAutocorrectCountMeta(count, formSingular, formFew, formMany) {
                    return count + ' ' + russianCountWord(count, formSingular, formFew, formMany);
                }

                function syncTranscriptAutocorrectCountBadge() {
                    if (!transcriptAutocorrectValue || !transcriptAutocorrectList) {
                        return;
                    }
                    var remaining = transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-item').length;
                    transcriptAutocorrectValue.textContent = remaining
                        ? transcriptAutocorrectCountMeta(remaining, 'автозамена', 'автозамены', 'автозамен')
                        : 'Список пуст.';
                }

                function syncTranscriptAutocorrectGroupMeta(group) {
                    if (!group) {
                        return;
                    }
                    var meta = group.querySelector('.transcript-autocorrect-group-meta');
                    if (!meta) {
                        return;
                    }
                    var remaining = group.querySelectorAll('.transcript-autocorrect-item').length;
                    if (group.classList.contains('transcript-autocorrect-system')
                        || group.classList.contains('transcript-autocorrect-singles')) {
                        meta.textContent = transcriptAutocorrectCountMeta(remaining, 'автозамена', 'автозамены', 'автозамен');
                        return;
                    }
                    meta.textContent = transcriptAutocorrectCountMeta(remaining, 'форма', 'формы', 'форм');
                }

                function removeTranscriptAutocorrectItemOptimistic(item) {
                    if (!item || !transcriptAutocorrectList) {
                        return;
                    }
                    var group = item.closest('.transcript-autocorrect-group');
                    var matrixRow = item.closest('.transcript-autocorrect-matrix-row');
                    var matrix = item.closest('.transcript-autocorrect-matrix');
                    removeTranscriptFilterIndexItem(transcriptAutocorrectFilterIndex, item);
                    item.remove();
                    if (matrixRow && !matrixRow.querySelector('.transcript-autocorrect-item')) {
                        matrixRow.remove();
                    } else if (matrixRow) {
                        syncTranscriptAutocorrectMatrixRowState(matrixRow);
                    }
                    syncTranscriptAutocorrectMatrixColumnWidths(matrix);
                    transcriptAutocorrectSkipNextFullRender = true;
                    if (typeof invalidateSearchInputSuggestionCache === 'function') {
                        invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                    }
                    if (group) {
                        var remainingInGroup = group.querySelectorAll('.transcript-autocorrect-item').length;
                        if (remainingInGroup === 0
                            && !group.classList.contains('transcript-autocorrect-system')
                            && !group.classList.contains('transcript-autocorrect-singles')) {
                            removeTranscriptFilterIndexItem(transcriptAutocorrectFilterIndex, group);
                            group.remove();
                        } else {
                            syncTranscriptAutocorrectGroupMeta(group);
                        }
                    }
                    if (!transcriptAutocorrectList.querySelector('.transcript-autocorrect-item')) {
                        transcriptAutocorrectList.innerHTML = '<div class=\"transcript-autocorrect-empty\">Список пуст.</div>';
                        invalidateTranscriptAutocorrectFilterIndex();
                    }
                    syncTranscriptAutocorrectCountBadge();
                    filterTranscriptRules();
                    scheduleSearchInputSuggestionsRefresh();
                }

                function removeTranscriptAutocorrectGroupOptimistic(group) {
                    if (!group || !transcriptAutocorrectList) {
                        return;
                    }
                    var groupItems = group.querySelectorAll('.transcript-autocorrect-item');
                    for (var i = 0; i < groupItems.length; i += 1) {
                        removeTranscriptFilterIndexItem(transcriptAutocorrectFilterIndex, groupItems[i]);
                    }
                    removeTranscriptFilterIndexItem(transcriptAutocorrectFilterIndex, group);
                    group.remove();
                    transcriptAutocorrectSkipNextFullRender = true;
                    if (typeof invalidateSearchInputSuggestionCache === 'function') {
                        invalidateSearchInputSuggestionCache('transcriptRulesSearch');
                    }
                    if (!transcriptAutocorrectList.querySelector('.transcript-autocorrect-item')
                        && !transcriptAutocorrectList.querySelector('.transcript-autocorrect-group')) {
                        transcriptAutocorrectList.innerHTML = '<div class=\"transcript-autocorrect-empty\">Список пуст.</div>';
                        invalidateTranscriptAutocorrectFilterIndex();
                    }
                    syncTranscriptAutocorrectCountBadge();
                    filterTranscriptRules();
                    scheduleSearchInputSuggestionsRefresh();
                }

                function renderTranscriptAutocorrectList(entries, preview) {
                    entries = Array.isArray(entries) ? entries.map(function (entry) {
                        var options = normalizeTranscriptAutocorrectOptions(entry || {});
                        return {
                            source: String(entry && entry.source || '').trim(),
                            replacement: String(entry && entry.replacement || '').trim(),
                            flags: String(entry && entry.flags || transcriptAutocorrectFlags(options)),
                            modeLabel: String(entry && entry.modeLabel || transcriptAutocorrectModeLabel(options)),
                            matchCase: options.matchCase,
                            wholeWord: options.wholeWord,
                            regex: options.regex,
                            preserveCase: options.preserveCase,
                            properCase: options.properCase,
                            typedCase: options.typedCase,
                            groupId: String(entry && entry.groupId || '').trim(),
                            groupLemma: String(entry && entry.groupLemma || '').trim(),
                            topics: normalizeTranscriptAutocorrectTopics(entry && entry.topics)
                        };
                    }).filter(function (entry) {
                        return entry.source;
                    }) : [];

                    if (transcriptAutocorrectList) {
                        transcriptAutocorrectSkipNextFullRender = false;
                        invalidateTranscriptAutocorrectFilterIndex();
                        transcriptAutocorrectList.innerHTML = entries.length
                            ? transcriptAutocorrectListHtml(entries)
                            : '<div class=\"transcript-autocorrect-empty\">Список пуст.</div>';
                        refreshWhitespaceVisualizers(transcriptAutocorrectList);
                        Array.prototype.slice.call(transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-item')).forEach(syncTranscriptAutocorrectItemDirty);
                        Array.prototype.slice.call(transcriptAutocorrectList.querySelectorAll('.transcript-autocorrect-matrix')).forEach(syncTranscriptAutocorrectMatrixColumnWidths);
                        if (typeof seedTranscriptAutocorrectSearchSuggestions === 'function') {
                            seedTranscriptAutocorrectSearchSuggestions(entries);
                        }
                    }
                    if (transcriptAutocorrectValue) {
                        transcriptAutocorrectValue.textContent = preview || transcriptAutocorrectPreview(entries);
                    }
                    filterTranscriptAutocorrectList();
                    scheduleSearchInputSuggestionsRefresh();
                }

                var transcriptTopicCategoriesCache = null;

                function transcriptTopicCategories() {
                    if (Array.isArray(transcriptTopicCategoriesCache)) {
                        return transcriptTopicCategoriesCache;
                    }
                    var node = document.getElementById('transcriptTopicCategoriesJson');
                    if (!node) {
                        transcriptTopicCategoriesCache = [];
                        return transcriptTopicCategoriesCache;
                    }
                    try {
                        var parsed = JSON.parse(node.textContent || '[]');
                        transcriptTopicCategoriesCache = Array.isArray(parsed) ? parsed : [];
                    } catch (err) {
                        transcriptTopicCategoriesCache = [];
                    }
                    return transcriptTopicCategoriesCache;
                }

                function setTranscriptTopicCategories(categories) {
                    if (!Array.isArray(categories)) {
                        return;
                    }
                    transcriptTopicCategoriesCache = categories;
                    var node = document.getElementById('transcriptTopicCategoriesJson');
                    if (node) {
                        node.textContent = JSON.stringify(categories);
                    }
                }

                function normalizeTranscriptAutocorrectTopics(value) {
                    var raw = [];
                    if (Array.isArray(value)) {
                        raw = value;
                    } else if (typeof value === 'string' && value.trim()) {
                        raw = value.split(/[|;,]/);
                    }
                    var seen = Object.create(null);
                    var topics = [];
                    raw.forEach(function (item) {
                        var name = String(item || '').trim().replace(/\s+/g, ' ');
                        if (!name) {
                            return;
                        }
                        var key = name.toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
                        if (seen[key]) {
                            return;
                        }
                        seen[key] = true;
                        topics.push(name);
                    });
                    return topics;
                }

                function transcriptAutocorrectTopicsText(topics) {
                    return normalizeTranscriptAutocorrectTopics(topics).join('|');
                }

                function transcriptAutocorrectTopicsLabel(topics) {
                    topics = normalizeTranscriptAutocorrectTopics(topics);
                    if (!topics.length) {
                        return 'Все темы';
                    }
                    if (topics.length === 1) {
                        return topics[0];
                    }
                    if (topics.length === 2) {
                        return topics[0] + ', ' + topics[1];
                    }
                    return topics.length + ' ' + russianCountWord(topics.length, 'тема', 'темы', 'тем');
                }

                function transcriptAutocorrectTopicsFromContainer(container) {
                    if (!container) {
                        return [];
                    }
                    return Array.prototype.slice.call(container.querySelectorAll('input[type=\"checkbox\"]:checked')).map(function (box) {
                        return box.value;
                    });
                }

                function syncTranscriptAutocorrectTopicsSummary(container) {
                    if (!container) {
                        return;
                    }
                    var topics = transcriptAutocorrectTopicsFromContainer(container);
                    var summary = container.querySelector('.transcript-autocorrect-topics-summary');
                    if (summary) {
                        summary.textContent = transcriptAutocorrectTopicsLabel(topics);
                    }
                    container.classList.toggle('is-restricted', topics.length > 0);
                    container.dataset.originalTopics = transcriptAutocorrectTopicsText(topics);
                }

                function commitTranscriptAutocorrectTopics(container) {
                    if (!container) {
                        return;
                    }
                    var scope = container.getAttribute('data-topics-scope') || '';
                    var topicsText = transcriptAutocorrectTopicsText(transcriptAutocorrectTopicsFromContainer(container));
                    if (scope === 'form') {
                        return;
                    }
                    if (scope === 'group') {
                        var groupId = container.getAttribute('data-group-id') || '';
                        if (!groupId) {
                            return;
                        }
                        setSettingsMessage('Обновляю темы автоправок...', false);
                        chrome.webview.postMessage('transcriptAutocorrect|setGroupTopics|'
                            + encodeURIComponent(groupId) + '|'
                            + encodeURIComponent(topicsText));
                        return;
                    }
                    if (scope === 'entry') {
                        var item = container.closest('.transcript-autocorrect-item');
                        if (!item) {
                            return;
                        }
                        setSettingsMessage('Обновляю темы автоправки...', false);
                        chrome.webview.postMessage('transcriptAutocorrect|setEntryTopics|'
                            + encodeURIComponent(item.dataset.originalSource || '') + '|'
                            + encodeURIComponent(item.dataset.originalReplacement || '') + '|'
                            + encodeURIComponent(item.dataset.originalFlags || transcriptAutocorrectFlags(transcriptAutocorrectDefaultOptions)) + '|'
                            + encodeURIComponent(topicsText));
                    }
                }

                function onTranscriptAutocorrectTopicsChange(event) {
                    var input = event.target;
                    if (!input || input.type !== 'checkbox') {
                        return;
                    }
                    var topicsRoot = input.closest('.transcript-autocorrect-topics');
                    if (!topicsRoot) {
                        return;
                    }
                    syncTranscriptAutocorrectTopicsSummary(topicsRoot);
                    var paintMenu = input.closest('[data-ui-paint-toggle].is-ui-paint-toggling');
                    if (paintMenu) {
                        paintMenu.dataset.uiPaintToggleDirty = 'true';
                        return;
                    }
                    commitTranscriptAutocorrectTopics(topicsRoot);
                }

                function onTranscriptAutocorrectTopicsPaintEnd(event) {
                    var paintMenu = event.target && event.target.closest
                        ? event.target.closest('.transcript-autocorrect-topics-menu')
                        : null;
                    if (!paintMenu || paintMenu.dataset.uiPaintToggleDirty !== 'true') {
                        return;
                    }
                    delete paintMenu.dataset.uiPaintToggleDirty;
                    var topicsRoot = paintMenu.closest('.transcript-autocorrect-topics');
                    if (!topicsRoot) {
                        return;
                    }
                    syncTranscriptAutocorrectTopicsSummary(topicsRoot);
                    commitTranscriptAutocorrectTopics(topicsRoot);
                }

                function transcriptAutocorrectTopicsHtml(selectedTopics, scope, groupId) {
                    selectedTopics = normalizeTranscriptAutocorrectTopics(selectedTopics);
                    var selectedMap = Object.create(null);
                    selectedTopics.forEach(function (topic) {
                        selectedMap[topic.toLocaleLowerCase('ru-RU').replace(/ё/g, 'е')] = true;
                    });
                    var label = transcriptAutocorrectTopicsLabel(selectedTopics);
                    var html = '<details class=\"transcript-autocorrect-topics'
                        + (selectedTopics.length ? ' is-restricted' : '')
                        + '\" data-topics-scope=\"' + escapeHtml(scope || 'entry') + '\"'
                        + (groupId ? (' data-group-id=\"' + escapeHtml(groupId) + '\"') : '')
                        + ' data-original-topics=\"' + escapeHtml(transcriptAutocorrectTopicsText(selectedTopics)) + '\">'
                        + '<summary class=\"transcript-autocorrect-topics-summary\" data-tooltip=\"Темы записей, для которых действует автозамена\">'
                        + escapeHtml(label) + '</summary>'
                        + '<div class=\"transcript-autocorrect-topics-menu\" data-ui-paint-toggle>'
                        + '<button type=\"button\" class=\"transcript-autocorrect-topics-clear\" data-ui-paint-toggle-ignore>Все темы</button>';
                    transcriptTopicCategories().forEach(function (category) {
                        var name = String(category && category.name || '').trim();
                        if (!name) {
                            return;
                        }
                        var key = name.toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
                        html += '<label class=\"transcript-autocorrect-topics-option\" data-ui-paint-toggle-item>'
                            + '<input type=\"checkbox\" value=\"' + escapeHtml(name) + '\"'
                            + (selectedMap[key] ? ' checked' : '') + '>'
                            + '<span>' + escapeHtml(name) + '</span>'
                            + '</label>';
                    });
                    html += '</div></details>';
                    return html;
                }

                function transcriptAutocorrectDisplaySortKey(value) {
                    return String(value || '').trim().toLocaleLowerCase('ru-RU').replace(/ё/g, 'е');
                }

                function transcriptAutocorrectListHtml(entries) {
                    var groups = Object.create(null);
                    var seenGroups = Object.create(null);
                    var blocks = [];
                    var singles = [];
                    var systemGroup = null;
                    entries.forEach(function (entry) {
                        if (!entry.groupId) {
                            singles.push(entry);
                            return;
                        }
                        if (entry.groupId === '__system__') {
                            if (!systemGroup) {
                                systemGroup = {
                                    id: entry.groupId,
                                    lemma: entry.groupLemma || 'Полезные',
                                    entries: []
                                };
                            }
                            systemGroup.entries.push(entry);
                            if (entry.groupLemma) {
                                systemGroup.lemma = entry.groupLemma;
                            }
                            return;
                        }
                        if (!groups[entry.groupId]) {
                            groups[entry.groupId] = {
                                id: entry.groupId,
                                lemma: entry.groupLemma || entry.replacement || entry.source,
                                entries: []
                            };
                        }
                        groups[entry.groupId].entries.push(entry);
                        if (entry.groupLemma) {
                            groups[entry.groupId].lemma = entry.groupLemma;
                        }
                        if (!seenGroups[entry.groupId]) {
                            seenGroups[entry.groupId] = true;
                            blocks.push({
                                kind: 'group',
                                sortKey: transcriptAutocorrectDisplaySortKey(groups[entry.groupId].lemma),
                                id: entry.groupId
                            });
                        }
                    });
                    Object.keys(groups).forEach(function (groupId) {
                        groups[groupId].entries.sort(function (left, right) {
                            return transcriptAutocorrectDisplaySortKey(left.source)
                                .localeCompare(transcriptAutocorrectDisplaySortKey(right.source), 'ru');
                        });
                    });
                    if (systemGroup) {
                        systemGroup.entries.sort(function (left, right) {
                            return transcriptAutocorrectDisplaySortKey(left.source)
                                .localeCompare(transcriptAutocorrectDisplaySortKey(right.source), 'ru');
                        });
                    }
                    blocks.forEach(function (block) {
                        if (block.kind === 'group' && groups[block.id]) {
                            block.sortKey = transcriptAutocorrectDisplaySortKey(groups[block.id].lemma);
                        }
                    });
                    blocks.sort(function (left, right) {
                        return left.sortKey.localeCompare(right.sortKey, 'ru');
                    });
                    singles.sort(function (left, right) {
                        return transcriptAutocorrectDisplaySortKey(left.source)
                            .localeCompare(transcriptAutocorrectDisplaySortKey(right.source), 'ru');
                    });
                    var singleFormGroups = [];
                    var multiFormBlocks = [];
                    blocks.forEach(function (block) {
                        var group = groups[block.id];
                        if (!group) {
                            return;
                        }
                        if (group.entries.length === 1) {
                            singleFormGroups.push(group);
                        } else if (group.entries.length >= 2) {
                            multiFormBlocks.push(block);
                        }
                    });
                    var html = '';
                    if (systemGroup && systemGroup.entries.length) {
                        html += transcriptAutocorrectSystemHtml(systemGroup);
                    }
                    if (singles.length || singleFormGroups.length) {
                        html += transcriptAutocorrectSinglesHtml(singles, singleFormGroups);
                    }
                    html += multiFormBlocks.map(function (block) {
                        return transcriptAutocorrectGroupHtml(groups[block.id]);
                    }).join('');
                    return html;
                }

                function transcriptAutocorrectSystemHtml(group) {
                    var count = group.entries.length;
                    var meta = count === 1 ? '1 автозамена' : ((count >= 2 && count <= 4) ? count + ' автозамены' : count + ' автозамен');
                    var searchParts = (group.entries || []).map(function (entry) {
                        return entry.source + ' ' + entry.replacement;
                    });
                    return '<details class=\"transcript-autocorrect-group transcript-autocorrect-system\" data-group-id=\"__system__\" data-search=\"' + escapeHtml(searchParts.join(' ')) + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(searchParts.join(' '))) + '\">'
                        + '<summary class=\"transcript-autocorrect-group-toggle\">'
                        + '<span class=\"transcript-autocorrect-group-toggle-row\">'
                        + '<span class=\"transcript-autocorrect-group-title\">Полезные</span>'
                        + '<span class=\"transcript-autocorrect-group-meta\">' + escapeHtml(meta) + '</span>'
                        + '<span class=\"transcript-autocorrect-group-actions\">'
                        + '<span class=\"transcript-autocorrect-group-reset\" role=\"button\" tabindex=\"0\" title=\"Восстановить заводские\" aria-label=\"Восстановить заводские\"></span>'
                        + '</span>'
                        + '<span class=\"transcript-autocorrect-group-expand\" aria-hidden=\"true\"></span>'
                        + '</span>'
                        + '</summary>'
                        + '<div class=\"transcript-autocorrect-group-items\">'
                        + (group.entries || []).map(function (entry) { return transcriptAutocorrectItemHtml(entry, false); }).join('')
                        + '</div>'
                        + '</details>';
                }

                function transcriptAutocorrectSinglesHtml(entries, singleFormGroups) {
                    singleFormGroups = Array.isArray(singleFormGroups) ? singleFormGroups : [];
                    var count = entries.length + singleFormGroups.length;
                    var meta = count === 1 ? '1 автозамена' : ((count >= 2 && count <= 4) ? count + ' автозамены' : count + ' автозамен');
                    var searchParts = entries.map(function (entry) {
                        return entry.source + ' ' + entry.replacement;
                    });
                    var singleFormItems = [];
                    singleFormGroups.forEach(function (group) {
                        (group.entries || []).forEach(function (entry) {
                            searchParts.push(entry.source + ' ' + entry.replacement);
                            singleFormItems.push(transcriptAutocorrectItemHtml(entry, true));
                        });
                    });
                    return '<details class=\"transcript-autocorrect-group transcript-autocorrect-singles\" data-search=\"' + escapeHtml(searchParts.join(' ')) + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(searchParts.join(' '))) + '\">'
                        + '<summary class=\"transcript-autocorrect-group-toggle\">'
                        + '<span class=\"transcript-autocorrect-group-toggle-row\">'
                        + '<span class=\"transcript-autocorrect-group-title\">Одиночные</span>'
                        + '<span class=\"transcript-autocorrect-group-meta\">' + escapeHtml(meta) + '</span>'
                        + '<span class=\"transcript-autocorrect-group-expand\" aria-hidden=\"true\"></span>'
                        + '</span>'
                        + '</summary>'
                        + '<div class=\"transcript-autocorrect-group-items\">'
                        + entries.map(function (entry) { return transcriptAutocorrectItemHtml(entry, true); }).join('')
                        + singleFormItems.join('')
                        + '</div>'
                        + '</details>';
                }

                function transcriptAutocorrectGroupHtml(group) {
                    var count = group.entries.length;
                    var meta = count === 1 ? '1 форма' : ((count >= 2 && count <= 4) ? count + ' формы' : count + ' форм');
                    var searchText = [group.lemma].concat(group.entries.map(function (entry) {
                        return entry.source + ' ' + entry.replacement;
                    })).join(' ');
                    var topics = normalizeTranscriptAutocorrectTopics(group.entries && group.entries[0] ? group.entries[0].topics : []);
                    var matrixHtml = transcriptAutocorrectMatrixHtml(group.entries || []);
                    return '<details class=\"transcript-autocorrect-group\" data-group-id=\"' + escapeHtml(group.id || '') + '\" data-search=\"' + escapeHtml(searchText) + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '\">'
                        + '<summary class=\"transcript-autocorrect-group-toggle\">'
                        + '<span class=\"transcript-autocorrect-group-toggle-row\">'
                        + '<span class=\"transcript-autocorrect-group-title\">' + escapeHtml(group.lemma || 'Словоформы') + '</span>'
                        + '<span class=\"transcript-autocorrect-group-meta\">' + escapeHtml(meta) + '</span>'
                        + transcriptAutocorrectTopicsHtml(topics, 'group', group.id || '')
                        + '<span class=\"transcript-autocorrect-group-delete\" role=\"button\" tabindex=\"0\" title=\"Удалить все формы\" aria-label=\"Удалить все формы\" data-group-id=\"' + escapeHtml(group.id || '') + '\"></span>'
                        + '<span class=\"transcript-autocorrect-group-expand\" aria-hidden=\"true\"></span>'
                        + '</span>'
                        + '</summary>'
                        + '<div class=\"transcript-autocorrect-group-items\">'
                        + (matrixHtml || group.entries.map(function (entry) { return transcriptAutocorrectItemHtml(entry, false); }).join(''))
                        + '</div>'
                        + '</details>';
                }

                function transcriptAutocorrectMatrixRows(entries) {
                    if (!Array.isArray(entries) || entries.length < 2) {
                        return null;
                    }
                    var rows = [];
                    var sourceWidthCh = 0;
                    var replacementWidthCh = 0;
                    var rowByReplacement = Object.create(null);
                    entries.forEach(function (entry) {
                        sourceWidthCh = Math.max(sourceWidthCh, Array.from(String(entry && entry.source || '')).length);
                        var replacement = String(entry && entry.replacement || '');
                        replacementWidthCh = Math.max(replacementWidthCh, Array.from(replacement || 'удалить').length);
                        var flags = transcriptAutocorrectFlags(normalizeTranscriptAutocorrectOptions(entry));
                        var options = normalizeTranscriptAutocorrectOptions(entry);
                        var key = 'replacement:' + replacement;
                        var row = rowByReplacement[key];
                        if (!row) {
                            row = {
                                replacement: replacement,
                                flags: flags,
                                options: options,
                                mixedOptions: {
                                    matchCase: false,
                                    wholeWord: false,
                                    regex: false,
                                    preserveCase: false,
                                    typedCase: false
                                },
                                entries: []
                            };
                            rowByReplacement[key] = row;
                            rows.push(row);
                        }
                        ['matchCase', 'wholeWord', 'regex', 'preserveCase', 'typedCase'].forEach(function (option) {
                            if (row.options[option] !== options[option]) {
                                row.mixedOptions[option] = true;
                            }
                        });
                        row.entries.push(entry);
                    });
                    return { rows: rows, sourceWidthCh: sourceWidthCh, replacementWidthCh: replacementWidthCh };
                }

                function transcriptAutocorrectMatrixHtml(entries) {
                    var matrix = transcriptAutocorrectMatrixRows(entries);
                    if (!matrix) {
                        return '';
                    }
                    var sourceWidthCh = Math.max(1, matrix.sourceWidthCh || 0);
                    var replacementWidthCh = Math.max(1, matrix.replacementWidthCh || 0);
                    var html = '<div class=\"transcript-autocorrect-matrix\" role=\"table\" aria-label=\"Словоформы автозамены\" style=\"--variant-min-width: max(112px, calc(' + sourceWidthCh + 'ch + 44px)); --matrix-replacement-width: max(120px, calc(' + replacementWidthCh + 'ch + 46px))\">';
                    html += '<div class=\"transcript-autocorrect-matrix-head\" role=\"row\">';
                    html += '<span class=\"transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-variants-heading\" role=\"columnheader\">Искать</span>';
                    html += '<span class=\"transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-correct-heading\" role=\"columnheader\">Заменять на</span>';
                    html += '<span class=\"transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-settings-heading\" role=\"columnheader\">Условия</span>';
                    html += '</div><div class=\"transcript-autocorrect-matrix-body\" role=\"rowgroup\">';
                    matrix.rows.forEach(function (row) {
                        var safeReplacement = escapeHtml(row.replacement);
                        var safeFlags = escapeHtml(row.flags);
                        html += '<div class=\"transcript-autocorrect-matrix-row\" role=\"row\" data-original-replacement=\"' + safeReplacement + '\" data-original-flags=\"' + safeFlags + '\">';
                        html += '<div class=\"transcript-autocorrect-matrix-variants-cell\" role=\"cell\">';
                        html += '<span class=\"transcript-autocorrect-matrix-cell-label\">Искать</span>';
                        html += '<div class=\"transcript-autocorrect-matrix-variants\">';
                        row.entries.forEach(function (entry) {
                            html += transcriptAutocorrectMatrixItemHtml(entry);
                        });
                        html += '</div></div>';
                        html += '<div class=\"transcript-autocorrect-matrix-correct-cell\" role=\"cell\">';
                        html += '<span class=\"transcript-autocorrect-matrix-cell-label\">Заменять на</span>';
                        html += '<input class=\"transcript-autocorrect-matrix-replacement-input\" type=\"text\" autocomplete=\"off\" spellcheck=\"false\" value=\"' + safeReplacement + '\" placeholder=\"удалить\" aria-label=\"Заменять на\">';
                        html += '<button class=\"primary-button transcript-autocorrect-matrix-save\" type=\"button\" title=\"Сохранить строку (Enter); отменить изменения — Esc\" aria-label=\"Сохранить строку словоформ\" disabled>Сохранить</button>';
                        html += '</div>';
                        html += '<div class=\"transcript-autocorrect-matrix-settings-cell\" role=\"cell\">';
                        html += '<span class=\"transcript-autocorrect-matrix-cell-label\">Условия</span>';
                        html += '<div class=\"transcript-autocorrect-matrix-settings\">';
                        html += transcriptAutocorrectOptionsHtml(row.options, row.mixedOptions);
                        html += '</div></div>';
                        html += '</div>';
                    });
                    return html + '</div></div>';
                }

                function transcriptAutocorrectMatrixItemHtml(entry) {
                    var safeSource = escapeHtml(entry.source);
                    var safeReplacement = escapeHtml(entry.replacement);
                    var options = normalizeTranscriptAutocorrectOptions(entry);
                    var flags = transcriptAutocorrectFlags(options);
                    var topics = normalizeTranscriptAutocorrectTopics(entry.topics);
                    var searchText = entry.source + ' ' + entry.replacement + ' ' + (entry.replacement ? '' : 'удалить');
                    return '<article class=\"transcript-autocorrect-item transcript-autocorrect-matrix-item\" data-original-source=\"' + safeSource + '\" data-original-replacement=\"' + safeReplacement + '\" data-original-flags=\"' + escapeHtml(flags) + '\" data-original-topics=\"' + escapeHtml(transcriptAutocorrectTopicsText(topics)) + '\" data-group-id=\"' + escapeHtml(entry.groupId || '') + '\" data-search=\"' + escapeHtml(searchText) + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '\">'
                        + '<input class=\"transcript-autocorrect-source-input\" type=\"text\" autocomplete=\"off\" spellcheck=\"false\" value=\"' + safeSource + '\" aria-label=\"Искать\">'
                        + '<input class=\"transcript-autocorrect-replacement-input\" type=\"hidden\" value=\"' + safeReplacement + '\">'
                        + '<button class=\"transcript-autocorrect-delete\" type=\"button\" title=\"Удалить вариант\" aria-label=\"Удалить вариант\">×</button>'
                        + '</article>';
                }

                function transcriptAutocorrectSystemRuleHelp(source) {
                    source = String(source || '').trim();
                    if (source === '(\\s)[-‐‑‒–](\\s)') {
                        return 'Короткое тире между пробелами заменяется на длинное тире (—).';
                    }
                    if (source === '(бы)\\s+(\\p{L}+)\\s+бы') {
                        return 'Убирает повтор частицы «бы»: «бы сказал бы» → «бы сказал».';
                    }
                    return '';
                }

                function transcriptAutocorrectItemHtml(entry, showTopics) {
                    var safeSource = escapeHtml(entry.source);
                    var safeReplacement = escapeHtml(entry.replacement);
                    var options = normalizeTranscriptAutocorrectOptions(entry);
                    var flags = transcriptAutocorrectFlags(options);
                    var topics = normalizeTranscriptAutocorrectTopics(entry.topics);
                    var searchText = entry.source + ' ' + entry.replacement + ' ' + (entry.replacement ? '' : 'удалить') + ' ' + topics.join(' ');
                    var helpText = entry.groupId === '__system__' ? transcriptAutocorrectSystemRuleHelp(entry.source) : '';
                    var isSystem = entry.groupId === '__system__';
                    return '<article class=\"transcript-autocorrect-item\" data-original-source=\"' + safeSource + '\" data-original-replacement=\"' + safeReplacement + '\" data-original-flags=\"' + escapeHtml(flags) + '\" data-original-topics=\"' + escapeHtml(transcriptAutocorrectTopicsText(topics)) + '\" data-group-id=\"' + escapeHtml(entry.groupId || '') + '\" data-search=\"' + escapeHtml(searchText) + '\" data-search-key=\"' + escapeHtml(normalizeTranscriptSectionSearch(searchText)) + '\">'
                        + '<input class=\"transcript-autocorrect-source-input\" type=\"text\" autocomplete=\"off\" spellcheck=\"false\" value=\"' + safeSource + '\" aria-label=\"Что искать\">'
                        + '<input class=\"transcript-autocorrect-replacement-input\" type=\"text\" autocomplete=\"off\" spellcheck=\"false\" value=\"' + safeReplacement + '\" placeholder=\"удалить\" aria-label=\"На что заменять\">'
                        + transcriptAutocorrectOptionsHtml(options)
                        + (helpText
                            ? '<button class=\"transcript-autocorrect-option transcript-autocorrect-rule-help\" type=\"button\" tabindex=\"-1\" title=\"' + escapeHtml(helpText) + '\" aria-label=\"' + escapeHtml(helpText) + '\">?</button>'
                            : '')
                        + (showTopics && !isSystem ? transcriptAutocorrectTopicsHtml(topics, 'entry') : '')
                        + '<button class=\"primary-button transcript-autocorrect-save\" type=\"button\">Сохранить</button>'
                        + '<button class=\"transcript-autocorrect-delete\" type=\"button\" title=\"Удалить\" aria-label=\"Удалить\">×</button>'
                        + '</article>';
                }

                function transcriptAutocorrectPreview(entries) {
                    if (!entries.length) {
                        return 'Список пуст.';
                    }
                    return entries.length + ' ' + russianCountWord(entries.length, 'автозамена', 'автозамены', 'автозамен');
                }

        )"
    }
}
