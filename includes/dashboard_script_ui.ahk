; Dashboard WebView script: shared UI helpers (tooltips, whitespace, escapeHtml).
class DashboardScriptUi {
    static Part() {
        return "
        (
                function setHotkeyMessage(text, isError) {
                    setDashboardMessage(hotkeyMessage, text, isError);
                }

                function normalizeBinding(binding) {
                    return String(binding || '').trim().replace(/\s+/g, ' ').replace(/ \+ /g, '+');
                }

                function displayKey(key) {
                    return keyLabels[key] || key;
                }

                function displayBinding(binding) {
                    binding = normalizeBinding(binding);
                    if (!binding) {
                        return 'Не назначено';
                    }

                    if (binding.indexOf(' & ') !== -1) {
                        return binding.split(' & ').map(displayKey).join(' + ');
                    }

                    var labels = [];
                    var index = 0;
                    var side = '';
                    while (index < binding.length) {
                        if (binding.slice(index, index + 4) === '<^>!') {
                            labels.push('Правый Alt');
                            index += 4;
                            continue;
                        }
                        var char = binding.charAt(index);
                        if (char === '<' || char === '>') {
                            side = char;
                            index += 1;
                        } else if (char === '^') {
                            labels.push(side === '>' ? 'Правый Ctrl' : side === '<' ? 'Левый Ctrl' : 'Ctrl');
                            side = '';
                            index += 1;
                        } else if (char === '!') {
                            labels.push(side === '>' ? 'Правый Alt' : side === '<' ? 'Левый Alt' : 'Alt');
                            side = '';
                            index += 1;
                        } else if (char === '+') {
                            labels.push(side === '>' ? 'Правый Shift' : side === '<' ? 'Левый Shift' : 'Shift');
                            side = '';
                            index += 1;
                        } else if (char === '#') {
                            labels.push(side === '>' ? 'Правый Win' : side === '<' ? 'Левый Win' : 'Win');
                            side = '';
                            index += 1;
                        } else {
                            break;
                        }
                    }

                    labels.push(displayKey(binding.slice(index)));
                    return labels.join(' + ');
                }

                function escapeHtml(value) {
                    return String(value == null ? '' : value).replace(/[&<>"']/g, function (char) {
                        if (char === '&') {
                            return '&amp;';
                        }
                        if (char === '<') {
                            return '&lt;';
                        }
                        if (char === '>') {
                            return '&gt;';
                        }
                        if (char === String.fromCharCode(34)) {
                            return '&quot;';
                        }
                        if (char === String.fromCharCode(39)) {
                            return '&#39;';
                        }
                        return char;
                    });
                }

                function russianCountWord(count, one, few, many) {
                    var n = Math.abs(Number(count) || 0);
                    var mod10 = n % 10;
                    var mod100 = n % 100;
                    if (mod10 === 1 && mod100 !== 11) {
                        return one;
                    }
                    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
                        return few;
                    }
                    return many;
                }

                function shouldVisualizeSpacesInInput(input) {
                    if (!input || input.tagName !== 'INPUT') {
                        return false;
                    }

                    var type = String(input.getAttribute('type') || 'text').toLowerCase();
                    return ['text', 'search', 'url', 'tel'].indexOf(type) !== -1;
                }

                function repeatedHtmlSpaces(count) {
                    var html = '';
                    for (var index = 0; index < count; index++) {
                        html += '&nbsp;';
                    }
                    return html;
                }

                function whitespaceNeedsVisualization(value) {
                    value = String(value || '');
                    return /\t/.test(value) || / {2,}/.test(value);
                }

                function renderWhitespaceRun(count) {
                    if (count < 2) {
                        return repeatedHtmlSpaces(count);
                    }

                    return '<span class=\"space-visual-space-run is-counted\" data-space-label=\"' + String(count) + '\">' + repeatedHtmlSpaces(count) + '</span>';
                }

                function renderWhitespaceVisualValue(value) {
                    value = String(value || '');
                    var html = '';
                    var index = 0;
                    while (index < value.length) {
                        var char = value.charAt(index);
                        if (char === ' ') {
                            var start = index;
                            while (index < value.length && value.charAt(index) === ' ') {
                                index++;
                            }
                            html += renderWhitespaceRun(index - start);
                            continue;
                        }
                        if (char === String.fromCharCode(9)) {
                            html += '<span class=\"space-visual-space-run space-visual-tab\" data-space-label=\"tab\">&nbsp;</span>';
                            index++;
                            continue;
                        }
                        html += escapeHtml(char);
                        index++;
                    }
                    return html;
                }

                function pixelValue(value) {
                    var number = parseFloat(value);
                    return isFinite(number) ? number : 0;
                }

                function syncWhitespaceVisualizer(input) {
                    if (!input || !input.dataset.spaceVisualized) {
                        return;
                    }

                    var wrapper = input.closest('.space-visual-field');
                    var overlay = wrapper ? wrapper.querySelector('.space-visual-overlay') : null;
                    var content = overlay ? overlay.querySelector('.space-visual-content') : null;
                    if (!overlay || !content) {
                        return;
                    }

                    var value = String(input.value || '');
                    var needsVisualization = whitespaceNeedsVisualization(value);
                    overlay.hidden = !needsVisualization;
                    if (!needsVisualization) {
                        content.innerHTML = '';
                        return;
                    }

                    var style = window.getComputedStyle(input);
                    overlay.style.font = style.font;
                    overlay.style.letterSpacing = style.letterSpacing;
                    overlay.style.lineHeight = style.lineHeight;
                    overlay.style.textAlign = style.textAlign;
                    overlay.style.paddingLeft = (pixelValue(style.borderLeftWidth) + pixelValue(style.paddingLeft)) + 'px';
                    overlay.style.paddingRight = (pixelValue(style.borderRightWidth) + pixelValue(style.paddingRight)) + 'px';
                    overlay.style.paddingTop = (pixelValue(style.borderTopWidth) + pixelValue(style.paddingTop)) + 'px';
                    overlay.style.paddingBottom = (pixelValue(style.borderBottomWidth) + pixelValue(style.paddingBottom)) + 'px';
                    content.innerHTML = renderWhitespaceVisualValue(value);
                    content.style.transform = 'translateX(' + (-input.scrollLeft) + 'px)';
                }

                function installWhitespaceVisualizer(input) {
                    if (!shouldVisualizeSpacesInInput(input) || input.dataset.spaceVisualized) {
                        return;
                    }

                    var parent = input.parentNode;
                    if (!parent) {
                        return;
                    }

                    var computed = window.getComputedStyle(input);
                    var wrapper = document.createElement('span');
                    wrapper.className = 'space-visual-field';
                    if (computed.gridColumnStart !== 'auto' || computed.gridColumnEnd !== 'auto') {
                        wrapper.style.gridColumnStart = computed.gridColumnStart;
                        wrapper.style.gridColumnEnd = computed.gridColumnEnd;
                    }
                    if (computed.gridRowStart !== 'auto' || computed.gridRowEnd !== 'auto') {
                        wrapper.style.gridRowStart = computed.gridRowStart;
                        wrapper.style.gridRowEnd = computed.gridRowEnd;
                    }

                    var overlay = document.createElement('span');
                    overlay.className = 'space-visual-overlay';
                    overlay.setAttribute('aria-hidden', 'true');
                    var content = document.createElement('span');
                    content.className = 'space-visual-content';
                    overlay.appendChild(content);

                    parent.insertBefore(wrapper, input);
                    wrapper.appendChild(input);
                    wrapper.appendChild(overlay);
                    input.dataset.spaceVisualized = 'true';

                    ['input', 'change', 'scroll', 'focus', 'blur'].forEach(function (eventName) {
                        input.addEventListener(eventName, function () {
                            syncWhitespaceVisualizer(input);
                        });
                    });
                    syncWhitespaceVisualizer(input);
                }

                function initializeWhitespaceVisualizers(root) {
                    root = root || document;
                    Array.prototype.slice.call(root.querySelectorAll('input')).forEach(installWhitespaceVisualizer);
                }

                function refreshWhitespaceVisualizers(root) {
                    root = root || document;
                    Array.prototype.slice.call(root.querySelectorAll('input[data-space-visualized=\"true\"]')).forEach(syncWhitespaceVisualizer);
                    Array.prototype.slice.call(root.querySelectorAll('input')).forEach(installWhitespaceVisualizer);
                }

                function startWhitespaceVisualizerObserver() {
                    if (!window.MutationObserver) {
                        return;
                    }

                    var observer = new MutationObserver(function (mutations) {
                        mutations.forEach(function (mutation) {
                            Array.prototype.slice.call(mutation.addedNodes || []).forEach(function (node) {
                                if (!node || node.nodeType !== 1) {
                                    return;
                                }
                                if (node.tagName === 'INPUT') {
                                    installWhitespaceVisualizer(node);
                                } else if (node.querySelectorAll) {
                                    initializeWhitespaceVisualizers(node);
                                }
                            });
                        });
                    });
                    observer.observe(document.body, { childList: true, subtree: true });
                }

                function dashboardTooltipNormalizeText(text) {
                    return String(text || '').replace(/\s+/g, ' ').trim();
                }

                function dashboardTooltipVisibleText(target) {
                    if (!target) {
                        return '';
                    }

                    var text = typeof target.innerText === 'string' ? target.innerText : (target.textContent || '');
                    return dashboardTooltipNormalizeText(text);
                }

                function dashboardTooltipIsOverflowing(target) {
                    if (!target || target.nodeType !== 1) {
                        return false;
                    }

                    return target.scrollWidth > target.clientWidth + 1
                        || target.scrollHeight > target.clientHeight + 1;
                }

                function dashboardTooltipIsRedundant(target, tooltipText) {
                    var tooltip = dashboardTooltipNormalizeText(tooltipText);
                    if (!tooltip) {
                        return true;
                    }

                    if (dashboardTooltipVisibleText(target) !== tooltip) {
                        return false;
                    }

                    return !dashboardTooltipIsOverflowing(target);
                }

                function normalizeDashboardTooltipTarget(target) {
                    if (!target || !target.getAttribute) {
                        return '';
                    }

                    var title = target.getAttribute('title');
                    if (title) {
                        if (!target.dataset.tooltip) {
                            target.dataset.tooltip = title;
                        }
                        target.removeAttribute('title');
                    }

                    var tooltip = (target.dataset.tooltip || '').trim();
                    if (!tooltip || dashboardTooltipIsRedundant(target, tooltip)) {
                        delete target.dataset.tooltip;
                        return '';
                    }

                    return tooltip;
                }

                function findDashboardTooltipTarget(node) {
                    if (!node || !node.closest) {
                        return null;
                    }

                    var target = node.closest('[data-tooltip], [title]');
                    if (target && target.closest('.job-card-more[open]')) return null;
                    return target && normalizeDashboardTooltipTarget(target) ? target : null;
                }

                function dashboardTooltipHoverGroup(target) {
                    if (!target) {
                        return null;
                    }

                    var followRow = target.closest('.topic-row[data-tooltip-follow="true"]');
                    if (followRow && (target === followRow || followRow.contains(target))) {
                        return followRow;
                    }

                    var tabControls = target.closest('.tab-controls');
                    if (tabControls && tabControls.closest('.tab')) {
                        return tabControls;
                    }

                    return target;
                }

                function cancelDashboardTooltipHide() {
                    clearTimeout(dashboardTooltipHideTimer);
                    dashboardTooltipHideTimer = 0;
                }

                function scheduleDashboardTooltipHide() {
                    hideDashboardTooltip(true);
                }

                function updateDashboardTooltipPointer(event) {
                    if (!event) {
                        return;
                    }

                    dashboardTooltipClientX = event.clientX || 0;
                    dashboardTooltipClientY = event.clientY || 0;
                }

                function dashboardTooltipFollowsPointer(target) {
                    return !!(target && target.dataset && target.dataset.tooltipFollow === 'true');
                }

                function dashboardTooltipContainerRect(target) {
                    var container = target && target.closest ? target.closest('.topic-row[data-tooltip-follow="true"]') : null;
                    return container ? container.getBoundingClientRect() : null;
                }

                function dashboardTooltipBoundsRect(target) {
                    if (!target || !target.closest) {
                        return null;
                    }
                    var spoiler = target.closest('.vscode-settings-group');
                    return spoiler ? spoiler.getBoundingClientRect() : null;
                }

                function clampDashboardTooltipWithinBounds(left, top, tooltipRect, bounds, margin) {
                    if (!bounds) {
                        return { left: left, top: top };
                    }
                    var minLeft = bounds.left + margin;
                    var maxLeft = bounds.right - tooltipRect.width - margin;
                    var minTop = bounds.top + margin;
                    var maxTop = bounds.bottom - tooltipRect.height - margin;
                    if (maxLeft < minLeft) {
                        left = minLeft;
                    } else {
                        left = Math.max(minLeft, Math.min(left, maxLeft));
                    }
                    if (maxTop < minTop) {
                        top = minTop;
                    } else {
                        top = Math.max(minTop, Math.min(top, maxTop));
                    }
                    return { left: left, top: top };
                }

                function dashboardTooltipPointerPoint(target) {
                    var point = {
                        x: dashboardTooltipClientX,
                        y: dashboardTooltipClientY
                    };
                    var containerRect = dashboardTooltipContainerRect(target);
                    if (containerRect && (point.x < containerRect.left || point.x > containerRect.right || point.y < containerRect.top || point.y > containerRect.bottom)) {
                        point.x = containerRect.left + containerRect.width / 2;
                        point.y = containerRect.top + 8;
                    }
                    return point;
                }

                function clampDashboardTooltipTop(target, top, tooltipRect, margin, viewportHeight) {
                    var minTop = margin;
                    var containerRect = dashboardTooltipContainerRect(target);
                    if (containerRect) {
                        minTop = Math.max(minTop, containerRect.top + 8);
                    }

                    var maxTop = viewportHeight - tooltipRect.height - margin;
                    if (maxTop < minTop) {
                        return minTop;
                    }
                    return Math.max(minTop, Math.min(top, maxTop));
                }

                function positionDashboardTooltipAtPointer(target) {
                    if (!dashboardTooltip) {
                        return;
                    }

                    var viewportWidth = window.innerWidth || document.documentElement.clientWidth || 0;
                    var viewportHeight = window.innerHeight || document.documentElement.clientHeight || 0;
                    var margin = 10;
                    var gap = 16;
                    var tooltipRect = dashboardTooltip.getBoundingClientRect();
                    var point = dashboardTooltipPointerPoint(target);
                    var left = point.x + 14;
                    var top = point.y + gap;

                    if (left + tooltipRect.width > viewportWidth - margin) {
                        left = point.x - tooltipRect.width - 14;
                    }
                    if (top + tooltipRect.height > viewportHeight - margin) {
                        top = point.y - tooltipRect.height - gap;
                    }

                    left = Math.max(margin, Math.min(left, viewportWidth - tooltipRect.width - margin));
                    top = clampDashboardTooltipTop(target, top, tooltipRect, margin, viewportHeight);
                    var clampedPointer = clampDashboardTooltipWithinBounds(left, top, tooltipRect, dashboardTooltipBoundsRect(target), margin);
                    left = clampedPointer.left;
                    top = clampedPointer.top;

                    dashboardTooltip.style.left = Math.round(left) + 'px';
                    dashboardTooltip.style.top = Math.round(top) + 'px';
                    dashboardTooltip.style.removeProperty('--tooltip-arrow-left');
                    dashboardTooltip.classList.remove('is-below');
                }

                function positionDashboardTooltip(target) {
                    if (!dashboardTooltip || !target) {
                        return;
                    }

                    if (dashboardTooltip.classList.contains('is-following') && dashboardTooltipFollowsPointer(target)) {
                        positionDashboardTooltipAtPointer(target);
                        return;
                    }

                    var viewportWidth = window.innerWidth || document.documentElement.clientWidth || 0;
                    var viewportHeight = window.innerHeight || document.documentElement.clientHeight || 0;
                    var margin = 10;
                    var gap = 10;
                    var targetRect = target.getBoundingClientRect();
                    var tooltipRect = dashboardTooltip.getBoundingClientRect();
                    var below = false;
                    var left = targetRect.left + targetRect.width / 2 - tooltipRect.width / 2;
                    var top = targetRect.top - tooltipRect.height - gap;

                    if (top < margin) {
                        top = targetRect.bottom + gap;
                        below = true;
                    }

                    left = Math.max(margin, Math.min(left, viewportWidth - tooltipRect.width - margin));
                    top = clampDashboardTooltipTop(target, top, tooltipRect, margin, viewportHeight);
                    var clamped = clampDashboardTooltipWithinBounds(left, top, tooltipRect, dashboardTooltipBoundsRect(target), 8);
                    left = clamped.left;
                    top = clamped.top;

                    dashboardTooltip.style.left = Math.round(left) + 'px';
                    dashboardTooltip.style.top = Math.round(top) + 'px';
                    dashboardTooltip.style.setProperty('--tooltip-arrow-left', Math.round(Math.max(14, Math.min(targetRect.left + targetRect.width / 2 - left, tooltipRect.width - 14))) + 'px');
                    dashboardTooltip.classList.toggle('is-below', below);
                }

                var dashboardTooltipTransitionMs = 150;

                function showDashboardTooltip(target, event, followPointer) {
                    if (!dashboardTooltip || !target) {
                        return;
                    }

                    updateDashboardTooltipPointer(event);
                    cancelDashboardTooltipHide();
                    clearTimeout(dashboardTooltipTimer);
                    dashboardTooltipTimer = 0;

                    var text = normalizeDashboardTooltipTarget(target);
                    if (!text) {
                        hideDashboardTooltip(true);
                        return;
                    }

                    dashboardTooltipTarget = target;
                    dashboardTooltip.textContent = text;
                    dashboardTooltip.classList.remove('is-hidden', 'is-visible', 'is-below', 'is-following');
                    dashboardTooltip.classList.toggle('is-following', !!followPointer && dashboardTooltipFollowsPointer(target));
                    positionDashboardTooltip(target);
                    requestAnimationFrame(function () {
                        if (dashboardTooltipTarget !== target) {
                            return;
                        }
                        positionDashboardTooltip(target);
                        requestAnimationFrame(function () {
                            if (dashboardTooltipTarget !== target) {
                                return;
                            }
                            dashboardTooltip.classList.add('is-visible');
                        });
                    });
                }

                function queueDashboardTooltip(target, event) {
                    showDashboardTooltip(target, event, dashboardTooltipFollowsPointer(target));
                }

                function hideDashboardTooltip(immediate) {
                    if (!immediate) {
                        scheduleDashboardTooltipHide();
                        return;
                    }

                    cancelDashboardTooltipHide();
                    clearTimeout(dashboardTooltipTimer);
                    dashboardTooltipTimer = 0;
                    dashboardTooltipTarget = null;
                    if (!dashboardTooltip || dashboardTooltip.classList.contains('is-hidden')) {
                        return;
                    }

                    dashboardTooltip.classList.remove('is-visible', 'is-following', 'is-below');
                    dashboardTooltipHideTimer = setTimeout(function () {
                        dashboardTooltipHideTimer = 0;
                        if (!dashboardTooltip || dashboardTooltip.classList.contains('is-visible')) {
                            return;
                        }
                        dashboardTooltip.classList.add('is-hidden');
                        dashboardTooltip.textContent = '';
                    }, dashboardTooltipTransitionMs);
                }

                function convertDashboardTitleTooltips(root) {
                    if (!root || !root.querySelectorAll) {
                        return;
                    }

                    if (root.matches && root.matches('[title]')) {
                        normalizeDashboardTooltipTarget(root);
                    }
                    Array.prototype.slice.call(root.querySelectorAll('[title]')).forEach(normalizeDashboardTooltipTarget);
                }

                function bindDashboardTooltips() {
                    if (!dashboardTooltip || !document.body) {
                        return;
                    }

                    convertDashboardTitleTooltips(document.body);

                    document.addEventListener('mouseover', function (event) {
                        var target = findDashboardTooltipTarget(event.target);
                        cancelDashboardTooltipHide();
                        if (!target) {
                            if (dashboardTooltipTarget) {
                                var previousGroup = dashboardTooltipHoverGroup(dashboardTooltipTarget);
                                if (!previousGroup || !previousGroup.contains(event.target)) {
                                    hideDashboardTooltip(true);
                                }
                            }
                            return;
                        }

                        var activeGroup = dashboardTooltipHoverGroup(dashboardTooltipTarget);
                        var nextGroup = dashboardTooltipHoverGroup(target);
                        if (dashboardTooltipTarget === target
                            || (activeGroup && nextGroup && activeGroup === nextGroup && dashboardTooltip.classList.contains('is-visible'))) {
                            updateDashboardTooltipPointer(event);
                            if (dashboardTooltipFollowsPointer(target) && !dashboardTooltip.classList.contains('is-hidden')) {
                                positionDashboardTooltip(target);
                            }
                            return;
                        }

                        queueDashboardTooltip(target, event);
                    });

                    document.addEventListener('mousemove', function (event) {
                        var target = findDashboardTooltipTarget(event.target);
                        if (!target || !dashboardTooltipTarget) {
                            return;
                        }

                        var activeGroup = dashboardTooltipHoverGroup(dashboardTooltipTarget);
                        var moveGroup = dashboardTooltipHoverGroup(target);
                        if (activeGroup && moveGroup && activeGroup === moveGroup) {
                            updateDashboardTooltipPointer(event);
                            if (!dashboardTooltip.classList.contains('is-hidden')) {
                                positionDashboardTooltip(dashboardTooltipTarget);
                            }
                            return;
                        }

                        if (target !== dashboardTooltipTarget || !dashboardTooltipFollowsPointer(target)) {
                            return;
                        }

                        updateDashboardTooltipPointer(event);
                        if (!dashboardTooltip.classList.contains('is-hidden')) {
                            positionDashboardTooltip(target);
                        }
                    });

                    document.addEventListener('mouseout', function (event) {
                        if (!dashboardTooltipTarget) {
                            return;
                        }

                        var activeGroup = dashboardTooltipHoverGroup(dashboardTooltipTarget);
                        var leaveTarget = findDashboardTooltipTarget(event.target) || event.target;
                        var leaveGroup = dashboardTooltipHoverGroup(leaveTarget);
                        if (!leaveGroup || leaveGroup !== activeGroup) {
                            return;
                        }

                        var related = event.relatedTarget;
                        if (related) {
                            var relatedGroup = dashboardTooltipHoverGroup(findDashboardTooltipTarget(related) || related);
                            if (relatedGroup && activeGroup && relatedGroup === activeGroup) {
                                return;
                            }
                            if (activeGroup.contains(related)) {
                                return;
                            }
                        }

                        scheduleDashboardTooltipHide();
                    });

                    document.addEventListener('focusin', function (event) {
                        var target = findDashboardTooltipTarget(event.target);
                        if (target) {
                            cancelDashboardTooltipHide();
                            showDashboardTooltip(target, null, dashboardTooltipFollowsPointer(target));
                        }
                    });

                    document.addEventListener('focusout', function (event) {
                        if (findDashboardTooltipTarget(event.target)) {
                            scheduleDashboardTooltipHide();
                        }
                    });

                    window.addEventListener('resize', function () {
                        hideDashboardTooltip(true);
                    });

                    window.addEventListener('scroll', function (event) {
                        if (!dashboardTooltipTarget || !dashboardTooltip || dashboardTooltip.classList.contains('is-hidden')) {
                            return;
                        }

                        var scrollTarget = event.target;
                        if (scrollTarget && scrollTarget.contains && scrollTarget.contains(dashboardTooltipTarget)) {
                            positionDashboardTooltip(dashboardTooltipTarget);
                            return;
                        }

                        hideDashboardTooltip(true);
                    }, true);

                    if (window.MutationObserver) {
                        new MutationObserver(function (mutations) {
                            mutations.forEach(function (mutation) {
                                if (mutation.type === 'attributes') {
                                    normalizeDashboardTooltipTarget(mutation.target);
                                    return;
                                }
                                Array.prototype.slice.call(mutation.addedNodes).forEach(function (node) {
                                    if (node.nodeType === 1) {
                                        convertDashboardTitleTooltips(node);
                                    }
                                });
                            });
                        }).observe(document.body, {
                            childList: true,
                            subtree: true,
                            attributes: true,
                            attributeFilter: ['title']
                        });
                    }
                }

        )"
    }
}
