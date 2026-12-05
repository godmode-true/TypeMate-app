; Dashboard WebView script: custom select layer.
class DashboardScriptSelect {
    static Part() {
        return "
        (
                function installDashboardSelectValueSync() {
                    if (dashboardSelectState.patched || !window.HTMLSelectElement) {
                        return;
                    }
                    dashboardSelectState.patched = true;
                    ['value', 'selectedIndex'].forEach(function (propertyName) {
                        try {
                            var descriptor = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, propertyName);
                            if (!descriptor || typeof descriptor.get !== 'function' || typeof descriptor.set !== 'function' || descriptor.configurable === false) {
                                return;
                            }
                            Object.defineProperty(HTMLSelectElement.prototype, propertyName, {
                                configurable: descriptor.configurable,
                                enumerable: descriptor.enumerable,
                                get: function () {
                                    return descriptor.get.call(this);
                                },
                                set: function (value) {
                                    descriptor.set.call(this, value);
                                    scheduleDashboardSelectSync(this);
                                }
                            });
                        } catch (error) {
                        }
                    });
                }

                function ensureDashboardSelectLayer() {
                    if (dashboardSelectState.layer) {
                        return dashboardSelectState.layer;
                    }

                    var layer = document.createElement('div');
                    layer.id = 'dashboardSelectLayer';
                    layer.className = 'dashboard-select-layer';
                    layer.setAttribute('role', 'listbox');
                    layer.addEventListener('mousedown', function (event) {
                        event.preventDefault();
                    });
                    layer.addEventListener('click', onDashboardSelectLayerClick);
                    document.body.appendChild(layer);
                    dashboardSelectState.layer = layer;
                    return layer;
                }

                function dashboardSelectButton(select) {
                    return select ? (dashboardSelectState.buttons.get(select) || null) : null;
                }

                function shouldEnhanceDashboardSelect(select) {
                    return !!(select && select.tagName === 'SELECT' && select.dataset.dashboardSelectSkip !== '1');
                }

                function teardownDashboardSelect(select) {
                    if (!select || !select.dataset.dashboardSelectReady) {
                        return;
                    }

                    if (dashboardSelectState.openSelect === select) {
                        closeDashboardSelect();
                    }

                    var button = dashboardSelectButton(select);
                    if (button && button.parentElement) {
                        button.parentElement.removeChild(button);
                    }
                    dashboardSelectState.buttons.delete(select);
                    delete select.dataset.dashboardSelectReady;
                }

                function dashboardSelectSelectedText(select) {
                    if (!select || !select.options || !select.options.length) {
                        return '';
                    }

                    var option = select.options[select.selectedIndex];
                    if (!option && select.options.length) {
                        option = select.options[0];
                    }
                    return option ? String(option.textContent || option.label || option.value || '').trim() : '';
                }

                function syncDashboardSelect(select) {
                    if (!select || select.tagName !== 'SELECT' || !shouldEnhanceDashboardSelect(select)) {
                        return;
                    }
                    if (!select.dataset.dashboardSelectReady) {
                        initializeDashboardSelect(select);
                        return;
                    }
                    if (!document.documentElement.contains(select)) {
                        if (dashboardSelectState.openSelect === select) {
                            closeDashboardSelect();
                        }
                        return;
                    }

                    var button = dashboardSelectButton(select);
                    if (!button) {
                        return;
                    }

                    var label = button.querySelector('.dashboard-select-button-label');
                    if (label) {
                        label.textContent = dashboardSelectSelectedText(select) || 'Выберите';
                    }
                    button.disabled = !!select.disabled;
                    button.classList.toggle('is-disabled', !!select.disabled);
                    button.classList.toggle('is-open', dashboardSelectState.openSelect === select);
                    button.setAttribute('aria-expanded', dashboardSelectState.openSelect === select ? 'true' : 'false');
                    button.style.width = select.style.width || '100%';

                    if (dashboardSelectState.openSelect === select) {
                        renderDashboardSelectLayer(select);
                        positionDashboardSelectLayer();
                    }
                }

                function scheduleDashboardSelectSync(select) {
                    if (!select || select.tagName !== 'SELECT') {
                        return;
                    }
                    clearTimeout(select.__dashboardSelectSyncTimer || 0);
                    select.__dashboardSelectSyncTimer = setTimeout(function () {
                        select.__dashboardSelectSyncTimer = 0;
                        syncDashboardSelect(select);
                    }, 0);
                }

                function initializeDashboardSelect(select) {
                    if (!select || select.tagName !== 'SELECT') {
                        return;
                    }
                    if (!shouldEnhanceDashboardSelect(select)) {
                        teardownDashboardSelect(select);
                        return;
                    }
                    if (select.dataset.dashboardSelectReady) {
                        return;
                    }

                    ensureDashboardSelectLayer();
                    var button = document.createElement('button');
                    button.type = 'button';
                    button.className = 'dashboard-select-button';
                    button.setAttribute('aria-haspopup', 'listbox');
                    button.setAttribute('aria-expanded', 'false');
                    button.innerHTML = '<span class="dashboard-select-button-label"></span>';
                    if (select.id) {
                        button.id = select.id + 'DashboardSelectButton';
                        button.setAttribute('aria-controls', 'dashboardSelectLayer');
                        var labelledBy = select.getAttribute('aria-labelledby');
                        if (labelledBy) {
                            var selectedValue = button.firstElementChild;
                            selectedValue.id = button.id + 'Value';
                            button.setAttribute('aria-labelledby', labelledBy + ' ' + selectedValue.id);
                        }
                    }

                    select.dataset.dashboardSelectReady = '1';
                    select.classList.add('dashboard-native-select', 'visually-hidden');
                    select.setAttribute('aria-hidden', 'true');
                    select.tabIndex = -1;
                    select.insertAdjacentElement('afterend', button);
                    dashboardSelectState.buttons.set(select, button);

                    button.addEventListener('click', function (event) {
                        event.preventDefault();
                        event.stopPropagation();
                        toggleDashboardSelect(select);
                    });
                    button.addEventListener('keydown', function (event) {
                        onDashboardSelectButtonKeydown(event, select);
                    });
                    select.addEventListener('change', function () {
                        syncDashboardSelect(select);
                    });
                    select.addEventListener('focus', function () {
                        try {
                            button.focus({ preventScroll: true });
                        } catch (error) {
                            button.focus();
                        }
                    });

                    syncDashboardSelect(select);
                }

                function mutationTouchesDashboardSelect(mutation) {
                    var layer = dashboardSelectState.layer;
                    if (layer && (mutation.target === layer || layer.contains(mutation.target))) {
                        return false;
                    }
                    if (mutation.target && ['SELECT', 'OPTION', 'OPTGROUP'].indexOf(mutation.target.tagName) !== -1) {
                        return true;
                    }
                    var nodes = Array.prototype.slice.call(mutation.addedNodes || []).concat(Array.prototype.slice.call(mutation.removedNodes || []));
                    return nodes.some(function (node) {
                        return node && node.nodeType === 1 && (node.tagName === 'SELECT' || (node.querySelector && node.querySelector('select')));
                    });
                }

                function observeDashboardSelects() {
                    if (dashboardSelectState.rootObserver || !window.MutationObserver) {
                        return;
                    }
                    dashboardSelectState.rootObserver = new MutationObserver(function (mutations) {
                        if (mutations.some(mutationTouchesDashboardSelect)) {
                            scheduleDashboardSelectsRefresh();
                        }
                    });
                    dashboardSelectState.rootObserver.observe(document.body, {
                        childList: true,
                        subtree: true,
                        attributes: true,
                        attributeFilter: ['disabled', 'selected', 'label', 'value']
                    });
                }

                function refreshDashboardSelects(scope) {
                    scope = scope || document;
                    if (dashboardSelectState.openSelect && !document.documentElement.contains(dashboardSelectState.openSelect)) {
                        closeDashboardSelect();
                    }
                    Array.prototype.slice.call(scope.querySelectorAll('select')).forEach(function (select) {
                        initializeDashboardSelect(select);
                        syncDashboardSelect(select);
                    });
                }

                function scheduleDashboardSelectsRefresh() {
                    clearTimeout(dashboardSelectRefreshTimer);
                    dashboardSelectRefreshTimer = setTimeout(function () {
                        dashboardSelectRefreshTimer = 0;
                        refreshDashboardSelects();
                    }, 0);
                }

                function dashboardSelectItems(select) {
                    var items = [];
                    if (!select) {
                        return items;
                    }

                    function pushOption(option, groupDisabled) {
                        items.push({
                            type: 'option',
                            index: option.index,
                            text: String(option.textContent || option.label || option.value || '').trim(),
                            disabled: !!groupDisabled || !!option.disabled,
                            selected: !!option.selected
                        });
                    }

                    Array.prototype.slice.call(select.children).forEach(function (child) {
                        if (child.tagName === 'OPTGROUP') {
                            items.push({ type: 'group', label: child.label || '' });
                            Array.prototype.slice.call(child.children).forEach(function (option) {
                                if (option.tagName === 'OPTION') {
                                    pushOption(option, child.disabled);
                                }
                            });
                            return;
                        }
                        if (child.tagName === 'OPTION') {
                            pushOption(child, false);
                        }
                    });
                    return items;
                }

                function renderDashboardSelectLayer(select) {
                    var layer = ensureDashboardSelectLayer();
                    var items = dashboardSelectItems(select);
                    if (!items.length) {
                        layer.innerHTML = '<div class="dashboard-select-group-label">Нет вариантов</div>';
                        dashboardSelectState.activeOptionIndex = -1;
                        return;
                    }

                    layer.innerHTML = items.map(function (item) {
                        if (item.type === 'group') {
                            return '<div class="dashboard-select-group-label">' + escapeHtml(item.label) + '</div>';
                        }

                        var selectedClass = item.selected ? ' is-selected' : '';
                        var disabledAttr = item.disabled ? ' disabled' : '';
                        return '<button class="dashboard-select-option' + selectedClass + '" type="button" role="option" data-index="' + item.index + '" aria-selected="' + (item.selected ? 'true' : 'false') + '"' + disabledAttr + '>'
                            + escapeHtml(item.text || ' ')
                            + '</button>';
                    }).join('');

                    var selected = items.find(function (item) {
                        return item.type === 'option' && item.selected && !item.disabled;
                    }) || items.find(function (item) {
                        return item.type === 'option' && !item.disabled;
                    });
                    dashboardSelectState.activeOptionIndex = selected ? selected.index : -1;
                    setDashboardSelectActive(dashboardSelectState.activeOptionIndex, false);
                }

                function positionDashboardSelectLayer() {
                    var select = dashboardSelectState.openSelect;
                    var button = dashboardSelectButton(select);
                    var layer = dashboardSelectState.layer;
                    if (!select || !button || !layer || !visibleElement(button)) {
                        closeDashboardSelect();
                        return;
                    }

                    var rect = button.getBoundingClientRect();
                    var viewportWidth = Math.max(document.documentElement.clientWidth, window.innerWidth || 0);
                    var viewportHeight = Math.max(document.documentElement.clientHeight, window.innerHeight || 0);
                    var width = Math.min(Math.max(rect.width, 180), Math.max(180, viewportWidth - 16));
                    var fillViewport = select.dataset.dashboardSelectFillViewport === '1';
                    if (fillViewport) {
                        var viewportInset = 12;
                        var viewportLayerHeight = Math.max(96, viewportHeight - (viewportInset * 2));
                        var viewportLeft = Math.max(viewportInset, Math.min(rect.left, viewportWidth - width - viewportInset));
                        layer.style.width = Math.round(width) + 'px';
                        layer.style.height = Math.round(viewportLayerHeight) + 'px';
                        layer.style.maxHeight = Math.round(viewportLayerHeight) + 'px';
                        layer.style.transform = 'translate(' + Math.round(viewportLeft) + 'px, ' + viewportInset + 'px)';
                        return;
                    }

                    layer.style.height = '';
                    var below = viewportHeight - rect.bottom - 8;
                    var above = rect.top - 8;
                    var openAbove = below < 180 && above > below;
                    var available = openAbove ? above : below;
                    var maxHeight = Math.min(360, Math.max(96, available));
                    if (available < 96) {
                        maxHeight = Math.min(360, Math.max(96, viewportHeight - 16));
                    }
                    var left = Math.max(8, Math.min(rect.left, viewportWidth - width - 8));
                    var top = openAbove ? rect.top - maxHeight - 4 : rect.bottom + 4;
                    top = Math.max(8, Math.min(top, viewportHeight - maxHeight - 8));

                    layer.style.width = Math.round(width) + 'px';
                    layer.style.maxHeight = Math.round(maxHeight) + 'px';
                    layer.style.transform = 'translate(' + Math.round(left) + 'px, ' + Math.round(top) + 'px)';
                }

                function openDashboardSelect(select) {
                    if (!select || select.disabled) {
                        return;
                    }
                    if (dashboardSelectState.openSelect === select) {
                        positionDashboardSelectLayer();
                        return;
                    }

                    closeDashboardSelect();
                    dashboardSelectState.openSelect = select;
                    var button = dashboardSelectButton(select);
                    if (button) {
                        button.classList.add('is-open');
                        button.setAttribute('aria-expanded', 'true');
                    }
                    renderDashboardSelectLayer(select);
                    ensureDashboardSelectLayer().classList.add('is-open');
                    positionDashboardSelectLayer();
                    setDashboardSelectActive(dashboardSelectState.activeOptionIndex, true);
                    document.addEventListener('mousedown', onDashboardSelectDocumentMouseDown, true);
                    document.addEventListener('scroll', positionDashboardSelectLayer, true);
                    window.addEventListener('resize', positionDashboardSelectLayer);
                }

                function closeDashboardSelect() {
                    var select = dashboardSelectState.openSelect;
                    var button = dashboardSelectButton(select);
                    if (button) {
                        button.classList.remove('is-open');
                        button.setAttribute('aria-expanded', 'false');
                    }
                    if (dashboardSelectState.layer) {
                        dashboardSelectState.layer.classList.remove('is-open');
                        dashboardSelectState.layer.innerHTML = '';
                    }
                    dashboardSelectState.openSelect = null;
                    dashboardSelectState.activeOptionIndex = -1;
                    document.removeEventListener('mousedown', onDashboardSelectDocumentMouseDown, true);
                    document.removeEventListener('scroll', positionDashboardSelectLayer, true);
                    window.removeEventListener('resize', positionDashboardSelectLayer);
                }

                function toggleDashboardSelect(select) {
                    if (dashboardSelectState.openSelect === select) {
                        closeDashboardSelect();
                        return;
                    }
                    openDashboardSelect(select);
                }

                function onDashboardSelectDocumentMouseDown(event) {
                    var select = dashboardSelectState.openSelect;
                    var button = dashboardSelectButton(select);
                    var layer = dashboardSelectState.layer;
                    if (!select || (button && button.contains(event.target)) || (layer && layer.contains(event.target))) {
                        return;
                    }
                    closeDashboardSelect();
                }

                function onDashboardSelectLayerClick(event) {
                    var optionButton = event.target.closest('.dashboard-select-option');
                    var select = dashboardSelectState.openSelect;
                    if (!optionButton || optionButton.disabled || !select) {
                        return;
                    }

                    var index = Number(optionButton.dataset.index);
                    if (!Number.isFinite(index) || index < 0 || index >= select.options.length) {
                        return;
                    }
                    select.selectedIndex = index;
                    select.dispatchEvent(new Event('change', { bubbles: true }));
                    var button = dashboardSelectButton(select);
                    closeDashboardSelect();
                    if (button) {
                        try {
                            button.focus({ preventScroll: true });
                        } catch (error) {
                            button.focus();
                        }
                    }
                }

                function setDashboardSelectActive(optionIndex, scrollIntoView) {
                    var layer = dashboardSelectState.layer;
                    if (!layer) {
                        return;
                    }
                    var activeButton = null;
                    Array.prototype.slice.call(layer.querySelectorAll('.dashboard-select-option')).forEach(function (button) {
                        var active = Number(button.dataset.index) === optionIndex;
                        button.classList.toggle('is-active', active);
                        if (active) {
                            activeButton = button;
                        }
                    });
                    dashboardSelectState.activeOptionIndex = activeButton ? optionIndex : -1;
                    if (activeButton && scrollIntoView) {
                        activeButton.scrollIntoView({ block: 'nearest' });
                    }
                }

                function moveDashboardSelectActive(delta, wrap) {
                    var layer = dashboardSelectState.layer;
                    if (!layer) {
                        return;
                    }
                    var options = Array.prototype.slice.call(layer.querySelectorAll('.dashboard-select-option:not(:disabled)'));
                    if (!options.length) {
                        return;
                    }
                    var current = options.findIndex(function (button) {
                        return Number(button.dataset.index) === dashboardSelectState.activeOptionIndex;
                    });
                    var next = current < 0 ? (delta < 0 ? options.length - 1 : 0) : current + delta;
                    if (wrap) {
                        if (next < 0) {
                            next = options.length - 1;
                        } else if (next >= options.length) {
                            next = 0;
                        }
                    } else {
                        next = Math.max(0, Math.min(options.length - 1, next));
                    }
                    setDashboardSelectActive(Number(options[next].dataset.index), true);
                }

                function selectDashboardActiveOption() {
                    var select = dashboardSelectState.openSelect;
                    var layer = dashboardSelectState.layer;
                    if (!select || !layer || dashboardSelectState.activeOptionIndex < 0) {
                        return;
                    }
                    var optionButton = layer.querySelector('.dashboard-select-option[data-index="' + dashboardSelectState.activeOptionIndex + '"]');
                    if (optionButton && !optionButton.disabled) {
                        optionButton.click();
                    }
                }

                function onDashboardSelectButtonKeydown(event, select) {
                    if (!select || select.disabled) {
                        return;
                    }
                    if (event.key === 'Tab' && dashboardSelectState.openSelect === select) {
                        event.preventDefault();
                        event.stopPropagation();
                        moveDashboardSelectActive(event.shiftKey ? -1 : 1, true);
                        return;
                    }
                    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
                        event.preventDefault();
                        event.stopPropagation();
                        if (dashboardSelectState.openSelect !== select) {
                            openDashboardSelect(select);
                            return;
                        }
                        moveDashboardSelectActive(event.key === 'ArrowDown' ? 1 : -1);
                        return;
                    }
                    if (event.key === 'Home' || event.key === 'End') {
                        if (dashboardSelectState.openSelect !== select) {
                            return;
                        }
                        event.preventDefault();
                        event.stopPropagation();
                        var options = Array.prototype.slice.call(dashboardSelectState.layer.querySelectorAll('.dashboard-select-option:not(:disabled)'));
                        if (options.length) {
                            setDashboardSelectActive(Number(options[event.key === 'Home' ? 0 : options.length - 1].dataset.index), true);
                        }
                        return;
                    }
                    if (event.key === 'Enter' || event.key === ' ') {
                        event.preventDefault();
                        event.stopPropagation();
                        if (dashboardSelectState.openSelect === select) {
                            selectDashboardActiveOption();
                        } else {
                            openDashboardSelect(select);
                        }
                        return;
                    }
                    if (event.key === 'Escape' && dashboardSelectState.openSelect === select) {
                        event.preventDefault();
                        event.stopPropagation();
                        closeDashboardSelect();
                    }
                }

                var keyLabels = {
                    BackSpace: 'Backspace',
                    Space: 'Пробел',
                    Esc: 'Esc',
                    Enter: 'Enter',
                    CapsLock: 'CapsLock',
                    Tab: 'Tab',
                    Del: 'Delete',
                    Home: 'Home',
                    End: 'End',
                    PgUp: 'Page Up',
                    PgDn: 'Page Down',
                    LButton: 'Левая кнопка мыши',
                    RButton: 'Правая кнопка мыши',
                    MButton: 'Средняя кнопка',
                    WheelDown: 'Колесо вниз',
                    WheelUp: 'Колесо вверх',
                    Left: 'Стрелка влево',
                    Right: 'Стрелка вправо',
                    Up: 'Стрелка вверх',
                    Down: 'Стрелка вниз',
                    RShift: 'Правый Shift',
                    LShift: 'Левый Shift',
                    RControl: 'Правый Ctrl',
                    LControl: 'Левый Ctrl',
                    RAlt: 'Правый Alt',
                    LAlt: 'Левый Alt',
                    vkBE: '.',
                    vkBF: '/'
                };

        )"
    }
}
