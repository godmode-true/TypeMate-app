; Dashboard WebView script: media jobs.
class DashboardScriptJobs {
    static Part() {
        return "
        (
                function jobProgressBarWidth(jobOrSummary) {
                    var progressPercent = Number(jobOrSummary && jobOrSummary.progressPercent);
                    var width = isFinite(progressPercent) && progressPercent > 0
                        ? Math.max(0, Math.min(100, progressPercent))
                        : 0;
                    var text = String((jobOrSummary && (jobOrSummary.progressText || jobOrSummary.message)) || '');
                    var match = text.match(/(\d+)\s*\/\s*(\d+)/);
                    if (match) {
                        var done = Number(match[1]);
                        var total = Number(match[2]);
                        if (isFinite(done) && isFinite(total) && total > 0) {
                            var ratioWidth = Math.max(done > 0 ? 1 : 0, Math.min(99, (done / total) * 100));
                            if (done >= total) {
                                ratioWidth = Math.max(ratioWidth, progressPercent > 0 ? progressPercent : 99);
                            }
                            width = Math.max(width, ratioWidth);
                        }
                    }
                    return width;
                }

                function updateJobSummary(data) {
                    updateGlobalProgress(data);
                    pendingDeleteJobIds = {};
                    pendingDashboardDelete = false;
                    renderJobList(data.jobs || []);
                }

                function orderJobsWithActiveFirst(jobs) {
                    var list = Array.isArray(jobs) ? jobs : [];
                    var activeJobs = list.filter(function (job) {
                        return !!(job && job.isActive);
                    });
                    var otherJobs = list.filter(function (job) {
                        return !(job && job.isActive);
                    });
                    return activeJobs.concat(otherJobs);
                }

                function renderJobList(jobs) {
                    currentJobs = orderJobsWithActiveFirst(jobs);
                    if (!jobList) {
                        return;
                    }

                    jobList.setAttribute('aria-busy', 'false');
                    var overview = document.getElementById('jobOverview');
                    var total = currentJobs.length;
                    var ready = currentJobs.filter(function (job) { return job.hasSubtitle; }).length;
                    var label = total > 1 ? 'Готово ' + ready + ' из ' + total : '';
                    if (overview.textContent !== label) overview.textContent = label;
                    overview.parentElement.hidden = !label;
                    document.querySelectorAll('[data-job-list-action]').forEach(function (button) {
                        button.hidden = !currentJobs.length;
                    });

                    if (!currentJobs.length) {
                        jobList.innerHTML = ''
                            + '<section class="job-empty job-empty--start" aria-labelledby="job-start-title">'
                            + '<h2 id="job-start-title">Расшифруйте первую запись</h2>'
                            + '<p>Добавьте аудио или видео для подсказок в VS Code.</p>'
                            + '<div class="action-bar job-empty-actions">'
                            + '<button class="primary-button job-empty-action" type="button" data-action="newJobFromFile">Выбрать запись</button>'
                            + '</div>'
                            + '</section>';
                        refreshDashboardSearchPanel('jobPanel');
                        return;
                    }

                    var existingCards = Array.prototype.slice.call(jobList.querySelectorAll('.job-card[data-job-id]'));
                    var existingIds = existingCards.map(function (card) {
                        return String(card.dataset.jobId || '');
                    });
                    var nextIds = currentJobs.map(function (job) {
                        return String(job.id || '');
                    });
                    var sameStructure = existingIds.length === nextIds.length
                        && existingIds.every(function (id, index) {
                            return id === nextIds[index];
                        });

                    if (sameStructure) {
                        currentJobs.forEach(function (job, index) {
                            patchJobCard(existingCards[index], job);
                        });
                        syncJobCardProgressBars();
                        refreshDashboardSearchPanel('jobPanel');
                        refreshOpenJobMenu();
                        return;
                    }

                    var openMenu = jobList.querySelector('.job-card-more[open]');
                    var openId = openMenu && openMenu.closest('.job-card').dataset.jobId;
                    var restoreFocus = openMenu && openMenu.contains(document.activeElement);
                    var action = restoreFocus && document.activeElement.dataset.action;
                    jobList.innerHTML = currentJobs.map(jobCardHtml).join('');
                    if (openId) {
                        var menu = jobList.querySelector('.job-card[data-job-id="' + cssEscapeValue(openId) + '"] .job-card-more');
                        if (menu) {
                            menu.open = true;
                            if (restoreFocus) {
                                var target = action && menu.querySelector('[data-action="' + cssEscapeValue(action) + '"]:enabled');
                                (target || menu.querySelector('summary')).focus({ preventScroll: true });
                            }
                        }
                    }
                    clearJobQueueDropHints();
                    syncJobCardProgressBars();
                    refreshDashboardSearchPanel('jobPanel');
                }

                function patchJobCard(card, job) {
                    if (!card || !job) {
                        return;
                    }

                    var id = String(job.id || '');
                    var kind = jobCardKind(job);
                    var actionKey = jobCardActionKey(job, kind);
                    var actionsChanged = card.dataset.actionKey !== actionKey;
                    var progressVisible = !!job.progressVisible;
                    var progressPercent = Number(job.progressPercent);
                    var width = jobProgressBarWidth(job);
                    var hasPercent = width > 0 || (isFinite(progressPercent) && progressPercent > 0);
                    var progressMode = String(job.progressMode || 'idle');
                    var isWaiting = progressMode === 'waiting' || kind === 'queued' || kind === 'polishPaused';
                    var isRunning = kind === 'running' || kind === 'polishing';
                    var isComplete = kind === 'ready';

                    card.className = 'job-card'
                        + (job.isActive ? ' is-active' : '')
                        + (isRunning ? ' is-running' : '')
                        + (isWaiting ? ' is-waiting' : '')
                        + (isComplete && !job.isActive ? ' is-complete' : '');
                    card.dataset.cardKind = kind;
                    card.dataset.actionKey = actionKey;
                    card.dataset.jobId = id;
                    card.dataset.mediaKind = String(job.mediaKind || 'audio');
                    if (job.canReorderQueue) {
                        card.setAttribute('data-queue-reorderable', '1');
                        card.setAttribute('draggable', 'true');
                    } else {
                        card.removeAttribute('data-queue-reorderable');
                        card.removeAttribute('draggable');
                    }

                    syncJobCardPreview(card, job);

                    var title = card.querySelector('h3');
                    if (title) {
                        title.textContent = job.name || id;
                        title.setAttribute('title', job.name || id);
                    }

                    var badges = card.querySelector('.job-card-badges');
                    if (badges) {
                        badges.innerHTML = jobCardBadgesHtml(job);
                    }

                    var meta = jobCardMeta(job);
                    var metaEl = card.querySelector('.job-card-meta');
                    if (meta) {
                        if (!metaEl) {
                            metaEl = document.createElement('div');
                            metaEl.className = 'job-card-meta';
                            var titleLine = card.querySelector('.job-card-title-line');
                            if (titleLine && titleLine.parentNode) {
                                titleLine.parentNode.insertBefore(metaEl, titleLine.nextSibling);
                            }
                        }
                        metaEl.textContent = meta;
                        metaEl.setAttribute('title', meta);
                    } else if (metaEl) {
                        metaEl.remove();
                    }

                    var progressWrap = card.querySelector('.job-progress-wrap');
                    if (progressWrap) {
                        progressWrap.classList.toggle('is-hidden', !progressVisible);
                        var progressText = progressWrap.querySelector('.job-progress-text');
                        if (progressText) {
                            progressText.textContent = job.progressText || '';
                        }
                        var progressBar = progressWrap.querySelector('.job-progress');
                        var progressFill = progressWrap.querySelector('.job-progress-fill');
                        if (progressBar && progressFill) {
                            updateProgressBar(progressBar, progressFill, progressMode, hasPercent ? width : -1);
                        }
                    }

                    if (actionsChanged) {
                        var actions = card.querySelector('.job-card-actions');
                        if (actions) {
                            var hadFocus = actions.contains(document.activeElement);
                            actions.innerHTML = jobCardActions(job, id, kind);
                            if (hadFocus) actions.querySelector('summary').focus({ preventScroll: true });
                        }
                    } else {
                        syncJobActionDisabled(card, 'stopJob', !job.canStop);
                        syncJobActionDisabled(card, 'restartJob', !job.canRestart);
                        syncJobActionDisabled(card, 'openJobSubtitle', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'previewSubtitlePreparation', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'openJobInVSCode', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'continueTranscriptWork', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'exportJobToDesktop', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'forceJobSubtitleToVlc', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'polishJobSubtitle', !job.hasSubtitle);
                        syncJobActionDisabled(card, 'deleteJob', !job.canDelete);
                    }
                }

                function syncJobActionDisabled(card, action, disabled) {
                    var buttons = card.querySelectorAll('.job-action[data-action="' + action + '"]');
                    Array.prototype.forEach.call(buttons, function (button) {
                        button.disabled = !!disabled;
                    });
                }

                function jobCardBadgesHtml(job) {
                    var kind = jobCardKind(job);
                    // Show one operational status or mark the current recording.
                    if (kind === 'polishing') {
                        return '<span class="job-card-state job-card-state--running">ИИ-проверка' + (job.hasSubtitle ? ' · Можно печатать' : '') + '</span>';
                    }
                    if (kind === 'polishPaused') {
                        return '<span class="job-card-state job-card-state--waiting">ИИ-проверка на паузе' + (job.hasSubtitle ? ' · Можно печатать' : '') + '</span>';
                    }
                    if (kind === 'running') {
                        return '<span class="job-card-state job-card-state--running">Распознавание речи</span>';
                    }
                    if (kind === 'queued') {
                        return '<span class="job-card-state job-card-state--waiting">В очереди</span>';
                    }
                    if (kind === 'failed') {
                        return '<span class="job-card-state job-card-state--failed">Ошибка</span>';
                    }
                    if (kind === 'cancelled') {
                        return '<span class="job-card-state job-card-state--cancelled">Остановлено</span>';
                    }
                    return job.isActive ? '<span class="job-card-active">Текущая</span>' : '';
                }

                var jobQueueDragId = '';

                function clearJobQueueDropHints() {
                    if (!jobList) {
                        return;
                    }
                    jobList.querySelectorAll('.job-card.is-dragging, .job-card.is-drop-before, .job-card.is-drop-after').forEach(function (card) {
                        card.classList.remove('is-dragging', 'is-drop-before', 'is-drop-after');
                    });
                }

                function collectPipelineQueueOrder() {
                    if (!jobList) {
                        return [];
                    }
                    return Array.prototype.slice.call(jobList.querySelectorAll('.job-card[data-queue-reorderable="1"]'))
                        .map(function (card) {
                            return String(card.dataset.jobId || '');
                        })
                        .filter(function (id) {
                            return !!id;
                        });
                }

                function postPipelineQueueOrder() {
                    var ids = collectPipelineQueueOrder();
                    if (ids.length < 2) {
                        return;
                    }
                    setSettingsMessage('Сохраняю порядок очереди...', false);
                    chrome.webview.postMessage('action|reorderPipelineQueue|' + ids.join(','));
                }

                function onJobQueueDragStart(event) {
                    var card = event.target.closest ? event.target.closest('.job-card[data-queue-reorderable="1"]') : null;
                    if (!card) {
                        event.preventDefault();
                        return;
                    }
                    if (event.target.closest && event.target.closest('.job-card-actions, button, a, input, select, textarea, label, summary, details')) {
                        event.preventDefault();
                        return;
                    }
                    jobQueueDragId = String(card.dataset.jobId || '');
                    if (!jobQueueDragId) {
                        event.preventDefault();
                        return;
                    }
                    if (event.dataTransfer) {
                        event.dataTransfer.effectAllowed = 'move';
                        event.dataTransfer.setData('text/plain', jobQueueDragId);
                    }
                    card.classList.add('is-dragging');
                }

                function onJobQueueDragOver(event) {
                    if (!jobQueueDragId || !jobList) {
                        return;
                    }
                    var card = event.target.closest ? event.target.closest('.job-card[data-queue-reorderable="1"]') : null;
                    if (!card || String(card.dataset.jobId || '') === jobQueueDragId) {
                        return;
                    }
                    event.preventDefault();
                    if (event.dataTransfer) {
                        event.dataTransfer.dropEffect = 'move';
                    }
                    clearJobQueueDropHints();
                    var rect = card.getBoundingClientRect();
                    var after = event.clientY > rect.top + (rect.height / 2);
                    card.classList.add(after ? 'is-drop-after' : 'is-drop-before');
                }

                function onJobQueueDrop(event) {
                    if (!jobQueueDragId || !jobList) {
                        return;
                    }
                    var targetCard = event.target.closest ? event.target.closest('.job-card[data-queue-reorderable="1"]') : null;
                    if (!targetCard) {
                        clearJobQueueDropHints();
                        return;
                    }
                    event.preventDefault();
                    var dragCard = jobList.querySelector('.job-card[data-job-id="' + cssEscapeValue(jobQueueDragId) + '"]');
                    if (!dragCard || dragCard === targetCard) {
                        clearJobQueueDropHints();
                        return;
                    }
                    var rect = targetCard.getBoundingClientRect();
                    var after = event.clientY > rect.top + (rect.height / 2);
                    if (after) {
                        if (targetCard.nextElementSibling) {
                            jobList.insertBefore(dragCard, targetCard.nextElementSibling);
                        } else {
                            jobList.appendChild(dragCard);
                        }
                    } else {
                        jobList.insertBefore(dragCard, targetCard);
                    }
                    clearJobQueueDropHints();
                    postPipelineQueueOrder();
                }

                function onJobQueueDragEnd() {
                    jobQueueDragId = '';
                    clearJobQueueDropHints();
                }

                function cssEscapeValue(value) {
                    return String(value || '').replace(/\\/g, '\\\\').replace(/"/g, '\\"');
                }

                function jobCardKind(job) {
                    var status = String(job.status || '');
                    var progressMode = String(job.progressMode || 'idle');
                    var progressPhase = String(job.progressPhase || '');
                    // Paused checkpoint wins over a stale polishRunning / polish_text snapshot.
                    if (job.polishPaused || progressPhase === 'polish_paused') {
                        return 'polishPaused';
                    }
                    if (job.polishRunning || progressPhase === 'polish_text') {
                        return 'polishing';
                    }
                    if (job.canStop || job.isRunning || progressMode === 'running') {
                        return 'running';
                    }
                    if (progressMode === 'waiting' || status === 'queued') {
                        return 'queued';
                    }
                    if (status === 'failed') {
                        return 'failed';
                    }
                    if (status === 'cancelled') {
                        return 'cancelled';
                    }
                    return job.hasSubtitle ? 'ready' : 'idle';
                }

                function formatJobDuration(seconds) {
                    var total = Math.max(0, Math.floor(Number(seconds) || 0));
                    var hours = Math.floor(total / 3600);
                    var minutes = Math.floor((total % 3600) / 60);
                    var secs = total % 60;
                    return String(hours).padStart(2, '0')
                        + ':' + String(minutes).padStart(2, '0')
                        + ':' + String(secs).padStart(2, '0');
                }

                function formatJobCreatedAt(value) {
                    var raw = String(value || '').trim();
                    var match = raw.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/);
                    if (!match) {
                        return raw ? ('Добавлена ' + raw) : '';
                    }
                    var stamp = match[3] + '.' + match[2] + '.' + match[1];
                    if (match[4]) {
                        stamp += ' ' + match[4] + ':' + match[5] + (match[6] ? (':' + match[6]) : '');
                    }
                    return 'Добавлена ' + stamp;
                }

                function jobCardMeta(job) {
                    var parts = [];
                    if (job.topic) {
                        parts.push(String(job.topic));
                    }
                    if (job.createdAt) {
                        parts.push(formatJobCreatedAt(job.createdAt));
                    }
                    if (!parts.length && job.mediaFileName) {
                        parts.push(String(job.mediaFileName));
                    }
                    return parts.join(' · ');
                }

                function jobCardDurationLabel(job) {
                    return formatJobDuration(job && job.mediaDurationSeconds);
                }

                function jobCardMoreMenu(job, id, extras) {
                    var items = extras.slice();
                    if (job.hasSubtitle) {
                        items.push(jobActionButton('forceJobSubtitleToVlc', id, 'Привязать субтитры к VLC'));
                        items.push(jobActionButton('exportJobToDesktop', id, 'Скопировать запись и SRT на рабочий стол'));
                    }
                    if (items.length) items.push('<hr>');
                    items.push(jobActionButton('openJobDir', id, 'Открыть папку записи'));
                    items.push(jobActionButton('openJobLog', id, 'Открыть журнал'));
                    items.push(jobActionButton('openJobTranscriptionPrompt', id, 'Промпт распознавания'));
                    items.push('<hr>', jobActionButton('deleteJob', id, 'Удалить запись…', true, !job.canDelete));
                    return '<details class="job-card-more">'
                        + '<summary class="secondary-button job-card-more-toggle" aria-label="Ещё действия" title="Ещё действия">⋯</summary>'
                        + '<div class="job-card-more-menu">' + items.join('') + '</div>'
                        + '</details>';
                }

                function jobMenuPlacement(anchor, width, height, viewportWidth, viewportHeight) {
                    var edge = 12;
                    var gap = 6;
                    var below = viewportHeight - edge - anchor.bottom - gap;
                    var above = anchor.top - gap - edge;
                    var left = Math.max(edge, Math.min(anchor.right - width, viewportWidth - edge - width));
                    var available = viewportHeight - 2 * edge;
                    if (height > Math.max(above, below)) {
                        var onRight = anchor.right + gap + width <= viewportWidth - edge;
                        if (onRight || anchor.left - gap - width >= edge) {
                            return {
                                left: onRight ? anchor.right + gap : anchor.left - gap - width,
                                top: Math.max(edge, Math.min(anchor.top, viewportHeight - edge - height)),
                                maxHeight: available
                            };
                        }
                    }
                    if (height <= below || below >= above) {
                        return { left: left, top: anchor.bottom + gap, maxHeight: below };
                    }
                    return { left: left, top: anchor.top - gap - Math.min(above, height), maxHeight: above };
                }

                function positionJobMenu(details) {
                    var anchor = details.querySelector('summary').getBoundingClientRect();
                    var menu = details.querySelector('.job-card-more-menu');
                    var rect = jobMenuPlacement(anchor, menu.offsetWidth, menu.scrollHeight + menu.offsetHeight - menu.clientHeight,
                        window.innerWidth, window.innerHeight);
                    menu.style.left = rect.left + 'px';
                    menu.style.top = rect.top + 'px';
                    menu.style.maxHeight = rect.maxHeight + 'px';
                }

                function refreshOpenJobMenu() {
                    var details = jobList.querySelector('.job-card-more[open]');
                    if (!details) return;
                    var anchor = details.getBoundingClientRect();
                    var bounds = dashboardContent.getBoundingClientRect();
                    if (anchor.bottom <= bounds.top || anchor.top >= bounds.bottom) {
                        details.open = false;
                        return;
                    }
                    positionJobMenu(details);
                }

                function closeJobMenus(except) {
                    jobList.querySelectorAll('.job-card-more[open]').forEach(function (details) {
                        if (details !== except) details.open = false;
                    });
                }

                function onJobMenuToggle(event) {
                    var details = event.target;
                    if (!details.open || !details.matches('.job-card-more')) return;
                    closeJobMenus(details);
                    hideDashboardTooltip(true);
                    positionJobMenu(details);
                    var focused = details.querySelector('button:focus');
                    if (focused) focused.scrollIntoView({ block: 'nearest' });
                    else details.querySelector('.job-card-more-menu').scrollTop = 0;
                }

                function onJobMenuKeydown(event) {
                    var details = event.target.closest('.job-card-more');
                    if (!details || event.altKey || event.ctrlKey || event.metaKey) return;
                    if (event.key === 'Escape' && details.open) {
                        event.preventDefault();
                        event.stopPropagation();
                        details.open = false;
                        details.querySelector('summary').focus({ preventScroll: true });
                        return;
                    }
                    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
                    event.preventDefault();
                    if (!details.open) {
                        details.open = true;
                        positionJobMenu(details);
                    }
                    var buttons = Array.from(details.querySelectorAll('button:enabled'));
                    var index = buttons.indexOf(event.target);
                    var next = event.key === 'ArrowDown' ? index + 1 : (index < 0 ? buttons.length - 1 : index - 1);
                    (buttons[next] || details.querySelector('summary')).focus({ preventScroll: true });
                    if (buttons[next]) buttons[next].scrollIntoView({ block: 'nearest' });
                }

                function jobCanOpenPolishReview(job) {
                    return !!(job && (job.hasSageCorrections || job.sageCheckDone));
                }

                function jobCardActionKey(job, kind) {
                    return kind === 'ready' ? [kind, !!job.hasSubtitle, jobCanOpenPolishReview(job), !!job.sageCheckDone,
                        !!job.enhancingPlayback, !!job.enhancedPlaybackPath].join(':') : [kind, !!job.hasSubtitle, !!job.canResume].join(':');
                }

                function jobCardActions(job, id, kind) {
                    var rare = [];
                    if (kind === 'polishing') {
                        rare.push(jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart));
                        rare.push(jobActionButton('openJobSubtitle', id, 'Посмотреть автосубтитры', false, !job.hasSubtitle));
                        rare.push(jobActionButton('previewSubtitlePreparation', id, 'Посмотреть изменения в SRT', false, !job.hasSubtitle));
                        return ''
                            + jobActionButton('pausePolishJob', id, 'Приостановить проверку', false, false, true)
                            + jobActionButton('openJobInVSCode', id, 'Открыть рабочий TXT', false, !job.hasSubtitle)
                            + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false)
                            + jobCardMoreMenu(job, id, rare);
                    }
                    if (kind === 'polishPaused') {
                        rare.push(jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart));
                        rare.push(jobActionButton('openJobSubtitle', id, 'Посмотреть автосубтитры', false, !job.hasSubtitle));
                        rare.push(jobActionButton('previewSubtitlePreparation', id, 'Посмотреть изменения в SRT', false, !job.hasSubtitle));
                        return ''
                            + jobActionButton('polishJobSubtitle', id, 'Продолжить проверку', false, !job.hasSubtitle, true, 'warning')
                            + jobActionButton('openJobInVSCode', id, 'Открыть рабочий TXT', false, !job.hasSubtitle)
                            + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false)
                            + jobCardMoreMenu(job, id, rare);
                    }
                    if (kind === 'running' || kind === 'queued') {
                        rare.push(jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart));
                        return ''
                            + jobActionButton('stopJob', id, 'Остановить', false, !job.canStop, true)
                            + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false)
                            + jobCardMoreMenu(job, id, rare);
                    }
                    if (kind === 'failed' || kind === 'cancelled') {
                        var canResume = !!job.canResume;
                        return ''
                            + (canResume
                                ? jobActionButton('resumeJob', id, 'Продолжить', false, false, true)
                                : jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart, true))
                            + (canResume
                                ? jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart)
                                : '')
                            + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false)
                            + jobCardMoreMenu(job, id, []);
                    }
                    if (kind === 'ready') {
                        if (!job.enhancedPlaybackPath) {
                            rare.push(jobActionButton('enhanceJobAudio', id, job.enhancingPlayback ? 'Убираю шум…' : 'Убрать шум для VLC', false, !!job.enhancingPlayback));
                        }
                        rare.push(jobActionButton('openJobInVSCode', id, 'Открыть рабочий TXT', false, !job.hasSubtitle));
                        rare.push(jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart));
                        rare.push(jobActionButton('openJobSubtitle', id, 'Посмотреть автосубтитры', false, !job.hasSubtitle));
                        rare.push(jobActionButton('previewSubtitlePreparation', id, 'Посмотреть изменения в SRT', false, !job.hasSubtitle));
                        if (jobCanOpenPolishReview(job)) {
                            rare.push(jobActionButton('showPolishReview', id, 'Правки ИИ в автосубтитрах', false, false));
                        }
                        rare.push(jobActionButton('polishJobSubtitle', id, job.sageCheckDone ? 'Повторить проверку автосубтитров' : 'Проверить автосубтитры с ИИ', false, !job.hasSubtitle));
                        return ''
                            + jobActionButton('continueTranscriptWork', id, 'Продолжить расшифровку', false, !job.hasSubtitle, true)
                            + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false)
                            + jobCardMoreMenu(job, id, rare);
                    }
                    rare.push(jobActionButton('restartJob', id, 'Распознать заново', false, !job.canRestart));
                    return ''
                        + jobActionButton('openJobMedia', id, 'Открыть в VLC', false, false, true)
                        + jobCardMoreMenu(job, id, rare);
                }

                function jobCardPreviewHtml(job) {
                    var previewUrl = String(job.previewUrl || '');
                    var mediaKind = String(job.mediaKind || 'audio');
                    var duration = jobCardDurationLabel(job);
                    var classes = 'job-card-preview'
                        + (mediaKind === 'video' ? ' job-card-preview--video' : ' job-card-preview--audio')
                        + (previewUrl ? '' : ' job-card-preview--empty');
                    return '<div class="' + classes + '">'
                        + (previewUrl
                            ? '<img src="' + escapeHtml(previewUrl) + '" alt="" loading="lazy" draggable="false">'
                            : '')
                        + '<span class="job-card-duration" title="Длительность">' + escapeHtml(duration) + '</span>'
                        + '</div>';
                }

                function syncJobCardPreview(card, job) {
                    if (!card || !job) {
                        return;
                    }
                    var previewUrl = String(job.previewUrl || '');
                    var mediaKind = String(job.mediaKind || 'audio');
                    var duration = jobCardDurationLabel(job);
                    var preview = card.querySelector('.job-card-preview');
                    if (!preview) {
                        preview = document.createElement('div');
                        card.insertBefore(preview, card.firstChild);
                    }
                    preview.className = 'job-card-preview'
                        + (mediaKind === 'video' ? ' job-card-preview--video' : ' job-card-preview--audio')
                        + (previewUrl ? '' : ' job-card-preview--empty');
                    var img = preview.querySelector('img');
                    if (previewUrl) {
                        if (!img) {
                            img = document.createElement('img');
                            img.alt = '';
                            img.loading = 'lazy';
                            img.draggable = false;
                            preview.insertBefore(img, preview.firstChild);
                        }
                        if (img.getAttribute('src') !== previewUrl) {
                            img.setAttribute('src', previewUrl);
                        }
                    } else if (img) {
                        img.remove();
                    }
                    var durationEl = preview.querySelector('.job-card-duration');
                    if (!durationEl) {
                        durationEl = document.createElement('span');
                        durationEl.className = 'job-card-duration';
                        durationEl.title = 'Длительность';
                        preview.appendChild(durationEl);
                    }
                    if (durationEl.textContent !== duration) {
                        durationEl.textContent = duration;
                    }
                }

                function jobCardHtml(job) {
                    var id = String(job.id || '');
                    var kind = jobCardKind(job);
                    var progressVisible = !!job.progressVisible;
                    var progressPercent = Number(job.progressPercent);
                    var width = jobProgressBarWidth(job);
                    var hasPercent = width > 0 || (isFinite(progressPercent) && progressPercent > 0);
                    var progressMode = String(job.progressMode || 'idle');
                    var progressClass = 'job-progress job-progress--' + progressMode + (hasPercent ? ' job-progress--determinate' : '');
                    var isWaiting = progressMode === 'waiting' || kind === 'queued' || kind === 'polishPaused';
                    var isRunning = kind === 'running' || kind === 'polishing';
                    var isComplete = kind === 'ready';
                    var cardClass = 'job-card'
                        + (job.isActive ? ' is-active' : '')
                        + (isRunning ? ' is-running' : '')
                        + (isWaiting ? ' is-waiting' : '')
                        + (isComplete && !job.isActive ? ' is-complete' : '');
                    var meta = jobCardMeta(job);
                    var queueReorderable = !!job.canReorderQueue;

                    return ''
                        + '<article class="' + cardClass + '" data-job-id="' + escapeHtml(id) + '" data-card-kind="' + escapeHtml(kind) + '" data-action-key="' + escapeHtml(jobCardActionKey(job, kind)) + '" data-media-kind="' + escapeHtml(String(job.mediaKind || 'audio')) + '"'
                        + (queueReorderable ? ' data-queue-reorderable="1" draggable="true"' : '') + '>'
                        + jobCardPreviewHtml(job)
                        + '<div class="job-card-body">'
                        + '<div class="job-card-main">'
                        + '<div class="job-card-title-line">'
                        + '<h3 title="' + escapeHtml(job.name || id) + '">' + escapeHtml(job.name || id) + '</h3>'
                        + '<span class="job-card-badges">'
                        + jobCardBadgesHtml(job)
                        + '</span>'
                        + '</div>'
                        + (meta
                            ? '<div class="job-card-meta" title="' + escapeHtml(meta) + '">' + escapeHtml(meta) + '</div>'
                            : '')
                        + '<span class="job-progress-wrap' + (progressVisible ? '' : ' is-hidden') + '">'
                        + '<span class="job-progress-text">' + escapeHtml(job.progressText || '') + '</span>'
                        + '<span class="' + progressClass + '" role="progressbar" aria-valuemin="0" aria-valuemax="100"'
                        + (hasPercent ? ' aria-valuenow="' + escapeHtml(String(Math.round(width))) + '"' : '') + '>'
                        + '<span class="job-progress-fill"' + (hasPercent ? ' style="width: ' + width + '%;"' : '') + '></span>'
                        + '</span>'
                        + '</span>'
                        + '</div>'
                        + '<div class="job-card-actions">'
                        + jobCardActions(job, id, kind)
                        + '</div>'
                        + '</div>'
                        + '</article>';
                }

                function jobActionButton(action, jobId, text, danger, disabled, primary, tone) {
                    var toneClass = tone === 'warning' ? ' warning-button' : '';
                    return '<button class="' + (primary ? 'primary-button' : 'secondary-button')
                        + (danger ? ' danger-button' : '') + toneClass + ' job-action" type="button" data-action="'
                        + escapeHtml(action) + '" data-job-id="' + escapeHtml(jobId) + '"' + (disabled ? ' disabled' : '') + '>'
                        + escapeHtml(text) + '</button>';
                }

                function findJob(jobId) {
                    return currentJobs.find(function (job) {
                        return String(job.id || '') === String(jobId || '');
                    }) || null;
                }

                function openSettingsSection(sectionId) {
                    var targetId = String(sectionId || '').trim() || 'settingsMediaSection';
                    showPanel('settingsPanel', true, false, function () {
                        var section = document.getElementById(targetId);
                        if (!section) {
                            return;
                        }
                        if (section.classList.contains('is-dashboard-search-hidden')) {
                            var input = document.getElementById('sectionSearch-settingsPanel');
                            input.value = '';
                            input.dispatchEvent(new Event('input', { bubbles: true }));
                        }
                        if (String(section.tagName || '').toUpperCase() === 'DETAILS') {
                            section.open = true;
                        }
                        if (section.scrollIntoView) {
                            section.scrollIntoView({ behavior: 'smooth', block: 'start' });
                        }
                    });
                }

                function normalizeSettingNumber(input) {
                    if (!input || String(input.value || '').trim() === '') {
                        return '';
                    }
                    var value = Number(input.value);
                    var min = Number(input.min);
                    var max = Number(input.max);

                    if (!isFinite(value)) {
                        value = Number(input.defaultValue || input.getAttribute('value') || min || 0);
                    }
                    if (isFinite(min) && value < min) {
                        value = min;
                    }
                    if (isFinite(max) && value > max) {
                        value = max;
                    }

                    value = Math.round(value * 100) / 100;
                    input.value = String(value);
                    input.defaultValue = input.value;
                    input.setAttribute('value', input.value);
                    return input.value;
                }

                function onSettingNumberChange(event) {
                    var input = event.currentTarget;
                    var value = normalizeSettingNumber(input);
                    if (value === '') {
                        input.value = input.defaultValue || input.getAttribute('value') || input.min || '';
                        return;
                    }
                    chrome.webview.postMessage('settingNumber|' + input.dataset.id + '|' + value);
                }

                function onSettingSelectChange(event) {
                    var select = event.currentTarget;
                    chrome.webview.postMessage('settingText|' + select.dataset.id + '|' + encodeURIComponent(select.value));
                }

                function onVSCodeSettingCheckboxChange(event) {
                    var checkbox = event.currentTarget;
                    syncSettingRow(checkbox);
                    setVscodeMessage('Синхронизирую...', false);
                    chrome.webview.postMessage('vscodeSetting|' + checkbox.dataset.id + '|' + (checkbox.checked ? '1' : '0'));
                }

                function onVSCodeSettingNumberChange(event) {
                    var input = event.currentTarget;
                    var value = normalizeSettingNumber(input);
                    if (value === '') {
                        input.value = input.defaultValue || input.getAttribute('value') || input.min || '';
                        return;
                    }
                    setVscodeMessage('Синхронизирую...', false);
                    chrome.webview.postMessage('vscodeSettingNumber|' + input.dataset.id + '|' + value);
                }

                function syncVSCodeTextarea(textarea) {
                    if (!textarea || !textarea.dataset.id) {
                        return;
                    }

                    setVscodeMessage('Синхронизирую...', false);
                    chrome.webview.postMessage('vscodeSettingText|' + textarea.dataset.id + '|' + encodeURIComponent(textarea.value));
                }

                function syncVSCodeColorInput(input) {
                    if (!input) {
                        return;
                    }

                    var value = String(input.value || '').trim().toUpperCase();
                    var label = input.parentElement ? input.parentElement.querySelector('.vscode-setting-color-value') : null;
                    if (label) {
                        label.textContent = value;
                    }
                }

                function onVSCodeSettingColorChange(event) {
                    var input = event.currentTarget;
                    syncVSCodeColorInput(input);
                    setVscodeMessage('Синхронизирую...', false);
                    chrome.webview.postMessage('vscodeSettingText|' + input.dataset.id + '|' + encodeURIComponent(input.value));
                }

                function scheduleVSCodeTextareaSync(textarea) {
                    if (!textarea || !textarea.dataset.id) {
                        return;
                    }

                    var id = textarea.dataset.id;
                    if (vscodeTextSyncTimers[id]) {
                        clearTimeout(vscodeTextSyncTimers[id]);
                    }
                    vscodeTextSyncTimers[id] = setTimeout(function () {
                        delete vscodeTextSyncTimers[id];
                        syncVSCodeTextarea(textarea);
                    }, 350);
                }

                function onVSCodeActionClick(event) {
                    event.preventDefault();
                    event.stopPropagation();
                    var button = event.currentTarget;
                    var action = button.dataset.action || '';
                    if (action !== 'sync') {
                        return;
                    }
                    setVscodeMessage('Синхронизирую...', false);
                    chrome.webview.postMessage('vscodeAction|' + action);
                }

                function markJobActiveLocally(jobId) {
                    if (!Array.isArray(currentJobs) || !jobId) {
                        return;
                    }
                    var changed = false;
                    currentJobs.forEach(function (job) {
                        var nextActive = String(job.id || '') === String(jobId);
                        if (!!job.isActive !== nextActive) {
                            job.isActive = nextActive;
                            changed = true;
                        }
                    });
                    if (changed) {
                        renderJobList(currentJobs);
                    }
                }

                function removeJobLocally(jobId) {
                    if (!Array.isArray(currentJobs) || !jobId) {
                        return false;
                    }
                    var next = currentJobs.filter(function (job) {
                        return String(job.id || '') !== String(jobId);
                    });
                    if (next.length === currentJobs.length) {
                        return false;
                    }
                    currentJobs = next;
                    renderJobList(currentJobs);
                    return true;
                }

                function onSettingActionClick(event) {
                    var button = event.currentTarget;
                    if (button.closest && button.closest('summary')) {
                        event.preventDefault();
                        event.stopPropagation();
                    }
                    var action = button.dataset.action;
                    postDashboardActionWithConfirmation(action, '');
                }

                function onJobActionClick(event) {
                    var settingsLink = event.target.closest
                        ? event.target.closest('[data-client-action="openSettingsSection"]')
                        : null;
                    if (settingsLink) {
                        event.preventDefault();
                        openSettingsSection(settingsLink.getAttribute('data-settings-section') || 'settingsMediaSection');
                        return;
                    }

                    var moreToggle = event.target.closest ? event.target.closest('.job-card-more-toggle') : null;
                    if (moreToggle) {
                        return;
                    }

                    var emptyAction = event.target.closest ? event.target.closest('.job-empty-action') : null;
                    if (emptyAction && emptyAction.dataset.action) {
                        setSettingsMessage('', false);
                        chrome.webview.postMessage('action|' + emptyAction.dataset.action);
                        return;
                    }

                    var button = event.target.closest ? event.target.closest('.job-action') : null;
                    if (button) {
                        if (button.disabled) {
                            return;
                        }
                        var menu = button.closest ? button.closest('.job-card-more') : null;
                        if (menu) {
                            menu.open = false;
                            menu.querySelector('summary').focus({ preventScroll: true });
                        }
                        postDashboardActionWithConfirmation(button.dataset.action, button.dataset.jobId || '');
                        return;
                    }

                    if (event.target.closest && event.target.closest('button, a, input, select, textarea, label, summary, details')) {
                        return;
                    }

                    var card = event.target.closest ? event.target.closest('.job-card[data-job-id]') : null;
                    if (!card) {
                        return;
                    }
                    var jobId = String(card.dataset.jobId || '');
                    var job = findJob(jobId);
                    if (!jobId || (job && job.isActive)) {
                        return;
                    }
                    markJobActiveLocally(jobId);
                    postDashboardActionWithConfirmation('selectJob', jobId);
                }

                function postDashboardActionWithConfirmation(action, jobId) {
                    var normalizedJobId = jobId ? String(jobId) : '';
                    if ((action === 'deleteJob' || action === 'deleteActiveJob') && normalizedJobId && pendingDeleteJobIds[normalizedJobId]) {
                        setSettingsMessage('Удаление уже выполняется…', false);
                        return;
                    }
                    if ((action === 'deleteJob' || action === 'deleteAllJobs' || action === 'deleteActiveJob') && pendingDashboardDelete && action === 'deleteAllJobs') {
                        setSettingsMessage('Дождитесь завершения удаления…', false);
                        return;
                    }

                    var job = normalizedJobId ? findJob(normalizedJobId) : null;
                    var confirmation = settingConfirmation(action, job);

                    function postAction() {
                        if (action === 'deleteJob' && normalizedJobId) {
                            pendingDeleteJobIds[normalizedJobId] = true;
                            pendingDashboardDelete = true;
                            removeJobLocally(normalizedJobId);
                            setSettingsMessage('Удаляю запись…', false);
                        } else if (action === 'deleteAllJobs') {
                            pendingDashboardDelete = true;
                            currentJobs = [];
                            renderJobList(currentJobs);
                            setSettingsMessage('Удаляю все записи…', false);
                        } else if (action === 'deleteActiveJob') {
                            pendingDashboardDelete = true;
                            if (normalizedJobId) {
                                pendingDeleteJobIds[normalizedJobId] = true;
                                removeJobLocally(normalizedJobId);
                            }
                            setSettingsMessage('Удаляю запись…', false);
                        } else {
                            setSettingsMessage('', false);
                        }
                        chrome.webview.postMessage('action|' + action + (normalizedJobId ? '|' + normalizedJobId : ''));
                    }

                    if (confirmation) {
                        openConfirmModal(confirmation, postAction);
                        return;
                    }

                    postAction();
                }

        )"
    }
}
