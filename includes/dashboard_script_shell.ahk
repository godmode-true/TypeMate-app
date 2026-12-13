; Dashboard WebView script: navigation, quick actions, panel switching.
class DashboardScriptShell {
    static Part() {
        return "
        (
                function visibleElement(element) {
                    if (!element || element.hidden || element.disabled) {
                        return false;
                    }
                    if (element.closest && element.closest('.is-hidden, [aria-hidden="true"]')) {
                        return false;
                    }
                    return !!(element.offsetWidth || element.offsetHeight || element.getClientRects().length);
                }

                var dashboardModalTriggers = new WeakMap();
                var quickStartScrollTop = 0;
                var guideReturn = null;

                function toggleDashboardGuide() {
                    if (!guideReturn) {
                        showPanel('helpPanel', true);
                        return;
                    }
                    var previous = guideReturn;
                    showPanel(previous.panel.id, false, true, function () {
                        dashboardContent.scrollTop = previous.top;
                        var target = previous.focus;
                        if (target && target.isConnected && visibleElement(target)) {
                            target.focus({ preventScroll: true });
                        } else {
                            focusPanel(previous.panel.id);
                        }
                    });
                }

                function activeModalBackdrop() {
                    var openModals = document.querySelectorAll('.modal-backdrop:not(.is-hidden)');
                    return openModals[openModals.length - 1] || null;
                }

                function syncDashboardModalInert() {
                    var active = activeModalBackdrop();
                    document.querySelector('.app').inert = !!active;
                    document.querySelectorAll('.modal-backdrop').forEach(function (modal) {
                        modal.inert = modal !== active;
                    });
                }

                function dashboardModalTabStops(modal) {
                    var controls = modal.querySelectorAll('button, input, textarea, select, a[href], summary, [tabindex], [contenteditable]');
                    return Array.from(controls).filter(function (control) {
                        return control.tabIndex >= 0 && visibleElement(control) && getComputedStyle(control).visibility === 'visible';
                    });
                }

                function showDashboardModal(modal, initialFocus) {
                    closeJobMenus();
                    hideDashboardTooltip(true);
                    if (modal.classList.contains('is-hidden')) {
                        dashboardModalTriggers.set(modal, document.activeElement);
                        // The last backdrop paints above earlier dialogs at the same z-index.
                        modal.parentElement.appendChild(modal);
                        modal.classList.remove('is-hidden');
                        modal.setAttribute('aria-hidden', 'false');
                        if (modal.firstElementChild) modal.firstElementChild.scrollTop = 0;
                        syncDashboardModalInert();
                    }
                    if (modal === activeModalBackdrop()) {
                        var target = visibleElement(initialFocus) ? initialFocus : dashboardModalTabStops(modal)[0];
                        if (target) {
                            target.focus({ preventScroll: true });
                        }
                    }
                }

                function hideDashboardModal(modal) {
                    var wasActive = modal === activeModalBackdrop();
                    modal.classList.add('is-hidden');
                    modal.setAttribute('aria-hidden', 'true');
                    var trigger = dashboardModalTriggers.get(modal);
                    dashboardModalTriggers.delete(modal);
                    if (!wasActive) {
                        return;
                    }
                    syncDashboardModalInert();
                    if (!visibleElement(trigger) || trigger.closest('[inert]')) {
                        var active = activeModalBackdrop();
                        trigger = active ? dashboardModalTabStops(active)[0] : document.querySelector('.tab[aria-current="page"]');
                    }
                    if (trigger) {
                        trigger.focus({ preventScroll: true });
                    }
                }

                function keepDashboardModalTabInside(event) {
                    var active = activeModalBackdrop();
                    if (!active || event.defaultPrevented) {
                        return;
                    }
                    var controls = dashboardModalTabStops(active);
                    var index = controls.indexOf(document.activeElement);
                    if (index < 0 || (event.shiftKey ? index === 0 : index === controls.length - 1)) {
                        event.preventDefault();
                        var target = event.shiftKey ? controls[controls.length - 1] : controls[0];
                        if (target) {
                            target.focus();
                        }
                    }
                }

                function isDashboardModalOpen() {
                    return !!activeModalBackdrop();
                }

                function closeActiveDashboardModal() {
                    var modal = activeModalBackdrop();
                    if (!modal) {
                        return false;
                    }

                    switch (modal.id) {
                        case 'confirmModal':
                            closeConfirmModal();
                            return true;
                        case 'transcriptRegexHelpModal':
                            closeTranscriptRegexHelpModal();
                            return true;
                        case 'nameCollectionAddModal':
                            closeNameCollectionAddModal();
                            return true;
                        case 'nameCollectionModal':
                            if (typeof cancelActiveNameResultRowEdit === 'function' && cancelActiveNameResultRowEdit()) {
                                return true;
                            }
                            closeNameCollectionModal();
                            return true;
                        case 'hotstringGlobalModal':
                            closeHotstringGlobalModal();
                            return true;
                        case 'hotstringModal':
                            if (hotstringForm && !hotstringForm.classList.contains('is-hidden')) {
                                hideHotstringForm();
                                return true;
                            }
                            closeHotstringModal();
                            return true;
                        case 'categoryModal':
                            closeCategoryModal();
                            return true;
                        case 'textFileModal':
                            closeTextFileModal();
                            return true;
                        default:
                            return false;
                    }
                }

                function currentShortcutScope() {
                    var visibleModal = activeModalBackdrop();
                    if (visibleModal) {
                        return visibleModal;
                    }
                    return panels.find(function (panel) {
                        return !panel.classList.contains('is-hidden');
                    }) || document.body;
                }

                function syncModalScrollLock() {
                    var app = document.querySelector('.app');
                    if (!app) {
                        return;
                    }
                    app.classList.toggle('has-modal-open', isDashboardModalOpen());
                }

                function removeQuickActionBadgesInScope(scope) {
                    if (!scope) {
                        return;
                    }
                    Array.prototype.slice.call(scope.querySelectorAll('.quick-key-badge')).forEach(function (badge) {
                        badge.remove();
                    });
                    Array.prototype.slice.call(scope.querySelectorAll('[data-quick-key]')).forEach(function (element) {
                        element.removeAttribute('data-quick-key');
                        element.removeAttribute('aria-keyshortcuts');
                    });
                }

                function quickActionLayoutVisible(element) {
                    if (!element || element.hidden) {
                        return false;
                    }
                    if (element.closest && element.closest('.is-hidden, [hidden], [aria-hidden="true"]')) {
                        return false;
                    }
                    return !!(element.offsetWidth || element.offsetHeight || element.getClientRects().length);
                }

                function quickActionCandidates(scope) {
                    if (!scope) {
                        return [];
                    }
                    return Array.prototype.slice.call(scope.querySelectorAll('[data-quick-action="true"]'))
                        .filter(function (element) {
                            return quickActionLayoutVisible(element);
                        });
                }

                function repairStructuredControlLayout() {
                    Array.prototype.slice.call(document.querySelectorAll('.dashboard-select-button > .control-label, .tab > .control-label')).forEach(function (label) {
                        var parent = label.parentElement;
                        if (!parent) {
                            return;
                        }
                        while (label.firstChild) {
                            parent.insertBefore(label.firstChild, label);
                        }
                        label.remove();
                    });
                }

                function ensureControlLabel(element) {
                    if (!element || element.querySelector(':scope > .control-label')) {
                        return;
                    }
                    if (element.classList.contains('dashboard-select-button')
                        || element.classList.contains('tab')) {
                        return;
                    }

                    var textNodes = [];
                    var child = element.firstChild;
                    while (child) {
                        var next = child.nextSibling;
                        if (child.nodeType === 3) {
                            if (String(child.textContent || '').trim()) {
                                textNodes.push(child);
                            } else {
                                element.removeChild(child);
                            }
                        }
                        child = next;
                    }

                    if (!textNodes.length) {
                        return;
                    }

                    var label = document.createElement('span');
                    label.className = 'control-label';
                    element.insertBefore(label, textNodes[0]);
                    textNodes.forEach(function (node) {
                        label.appendChild(node);
                    });
                }

                function normalizeControlLabels(scope) {
                    repairStructuredControlLayout();
                    var root = scope || document;
                    var selector = '.primary-button, .secondary-button, .setting-action, .names-action, .job-action, .vscode-action, .hotstring-action, .hotkey-reset, .hotkey-capture, .topic-action, .topic-manage, .dependency-action-button, .media-start-action, .archive-delete, .archive-restore, .danger-button';
                    Array.prototype.slice.call(root.querySelectorAll(selector)).forEach(function (element) {
                        ensureControlLabel(element);
                        var labelText = String(element.textContent || '').trim();
                        element.classList.toggle('is-delete-action', /^Удалить(?:\s|$)/i.test(labelText));
                    });
                }

                function ensureQuickKeyRow(element) {
                    if (!element) {
                        return null;
                    }
                    var row = element.querySelector(':scope > .quick-key-row');
                    if (row) {
                        return row;
                    }
                    row = document.createElement('span');
                    row.className = 'quick-key-row';
                    while (element.firstChild) {
                        row.appendChild(element.firstChild);
                    }
                    element.appendChild(row);
                    return row;
                }

                function addQuickActionBadge(element, key) {
                    ensureControlLabel(element);
                    var badge = document.createElement('span');
                    badge.className = 'quick-key-badge';
                    if (element.disabled) {
                        badge.classList.add('is-inactive');
                    }
                    badge.setAttribute('aria-hidden', 'true');
                    badge.textContent = key.toUpperCase();
                    var searchShell = element.querySelector(':scope > .search-input-shell--search');
                    if (searchShell) {
                        searchShell.prepend(badge);
                        return;
                    }
                    if (element.classList.contains('vscode-settings-group-toggle')) {
                        var toggleRow = element.querySelector(':scope > .vscode-settings-group-toggle-row');
                        if (toggleRow) {
                            toggleRow.insertBefore(badge, toggleRow.firstChild);
                            return;
                        }
                    }
                    var row = ensureQuickKeyRow(element);
                    if (row) {
                        row.insertBefore(badge, row.firstChild);
                        return;
                    }
                    element.insertBefore(badge, element.firstChild);
                }

                function assignQuickAction(element, key, assigned) {
                    element.dataset.quickKey = key;
                    element.setAttribute('aria-keyshortcuts', key.toUpperCase());
                    quickActionMap[key] = element;
                    assigned[key] = true;
                    addQuickActionBadge(element, key);
                }

                function refreshQuickActions() {
                    syncModalScrollLock();
                    var scope = currentShortcutScope();
                    quickActionMap = {};
                    removeQuickActionBadgesInScope(scope);
                    var assigned = {};
                    var candidates = quickActionCandidates(scope).slice(0, quickShortcutKeys.length);
                    candidates.forEach(function (element) {
                        var preferredKey = String(element.dataset.quickActionKey || '').toLowerCase();
                        if (quickShortcutKeys.indexOf(preferredKey) === -1 || assigned[preferredKey]) {
                            return;
                        }
                        assignQuickAction(element, preferredKey, assigned);
                    });
                    var keyIndex = 0;
                    candidates.forEach(function (element) {
                        if (element.dataset.quickKey) {
                            return;
                        }
                        while (keyIndex < quickShortcutKeys.length && assigned[quickShortcutKeys[keyIndex]]) {
                            keyIndex += 1;
                        }
                        if (keyIndex >= quickShortcutKeys.length) {
                            return;
                        }
                        assignQuickAction(element, quickShortcutKeys[keyIndex], assigned);
                        keyIndex += 1;
                    });
                    normalizeControlLabels(scope);
                }

                function scheduleQuickActionsRefresh() {
                    clearTimeout(quickActionRefreshTimer);
                    quickActionRefreshTimer = setTimeout(refreshQuickActions, 0);
                }

                function physicalQuickKey(event) {
                    if (!event || !event.code || event.code.slice(0, 3) !== 'Key') {
                        return '';
                    }
                    var key = event.code.slice(3).toLowerCase();
                    return quickShortcutKeys.indexOf(key) !== -1 ? key : '';
                }

                function triggerQuickAction(key) {
                    var element = quickActionMap[String(key || '').toLowerCase()];
                    if (!element || !visibleElement(element)) {
                        return false;
                    }
                    var visibleModal = activeModalBackdrop();
                    if (visibleModal && !visibleModal.contains(element)) {
                        return false;
                    }
                    if (element.dataset.quickFocus) {
                        var detailsHost = element.tagName === 'SUMMARY'
                            ? element.parentElement
                            : (element.closest ? element.closest('details') : null);
                        if (detailsHost && detailsHost.tagName === 'DETAILS' && !detailsHost.open) {
                            detailsHost.open = true;
                        }
                        var focusTarget = document.querySelector(element.dataset.quickFocus);
                        if (focusTarget) {
                            window.setTimeout(function () {
                                if (!visibleElement(focusTarget)) {
                                    return;
                                }
                                focusTarget.focus();
                                if (typeof focusTarget.select === 'function') {
                                    focusTarget.select();
                                }
                            }, 0);
                            scheduleQuickActionsRefresh();
                            return true;
                        }
                    }
                    element.click();
                    scheduleQuickActionsRefresh();
                    return true;
                }

                function focusPanel(panelId) {
                    var panel = panels.find(function (item) {
                        return item.id === panelId;
                    });
                    if (!panel) {
                        return;
                    }

                    setTimeout(function () {
                        if (!panel.classList.contains('is-hidden')) {
                            panel.focus({ preventScroll: true });
                        }
                        scheduleQuickActionsRefresh();
                    }, 0);
                }

                function showPanel(panelId, moveFocus, skipRespondentCheck, onShown) {
                    closeJobMenus();
                    var guide = panelId === 'helpPanel' || panelId === 'quickStartPanel';
                    if (!guide && !skipRespondentCheck
                        && panelId !== 'namesPanel'
                        && hasDirtyRespondentChanges()
                        && confirmPendingRespondentChanges(function () {
                            showPanel(panelId, moveFocus, true, onShown);
                        })) {
                        return;
                    }

                    closeDashboardSearchResults();
                    hideDashboardTooltip();
                    closeDashboardSelect();
                    var nextPanel = document.getElementById(panelId);
                    var panelChanged = nextPanel && nextPanel.classList.contains('is-hidden');
                    if (guide && !guideReturn) {
                        var previous = panels.find(item => !item.classList.contains('is-hidden'));
                        guideReturn = { panel: previous || document.getElementById('jobPanel'), top: dashboardContent.scrollTop, focus: document.activeElement };
                    } else if (!guide) {
                        guideReturn = null;
                    }
                    var quickStart = document.getElementById('quickStartPanel');
                    if (panelChanged && quickStart && !quickStart.classList.contains('is-hidden')) {
                        quickStartScrollTop = dashboardContent.scrollTop;
                    }
                    panels.forEach(function (panel) {
                        panel.classList.toggle('is-hidden', panel.id !== panelId);
                    });
                    if (panelChanged) {
                        dashboardContent.scrollTop = panelId === 'quickStartPanel' ? quickStartScrollTop : 0;
                        if (panelId === 'dependenciesPanel') {
                            chrome.webview.postMessage('dashboard|dependencies');
                        }
                    }

                    tabs.forEach(function (tab) {
                        var active = tab.dataset.panel === panelId;
                        tab.classList.toggle('active', active);
                        if (active) {
                            tab.setAttribute('aria-current', 'page');
                            var tools = tab.closest('.nav-extras');
                            if (tools) {
                                tools.open = true;
                            }
                        } else {
                            tab.removeAttribute('aria-current');
                        }
                    });

                    if (moveFocus) {
                        focusPanel(panelId);
                    } else {
                        scheduleQuickActionsRefresh();
                    }
                    if (onShown) {
                        onShown();
                    }
                }

                function activateShortcut(key) {
                    if (key === '9') {
                        toggleDashboardGuide();
                        return true;
                    }
                    var tab = tabs.find(function (item) {
                        return item.dataset.shortcut === key && !item.disabled;
                    });
                    if (!tab) {
                        return false;
                    }

                    showPanel(tab.dataset.panel, true);
                    return true;
                }

                function isTextEntryTarget(target) {
                    if (!target) {
                        return false;
                    }

                    if (target.isContentEditable || target.tagName === 'TEXTAREA') {
                        return true;
                    }

                    if (target.tagName !== 'INPUT') {
                        return false;
                    }

                    var type = String(target.type || 'text').toLowerCase();
                    return ['email', 'number', 'password', 'search', 'tel', 'text', 'url'].indexOf(type) !== -1;
                }

        )"
    }
}
