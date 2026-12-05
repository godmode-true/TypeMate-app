; Dashboard WebView CSS: unified type scale and semantic hierarchy (loads after control tiers).
class DashboardAppCssTypography {
    static Part() {
        return "
        (
                .app,
                .modal-backdrop {
                    font: var(--text-body)/var(--leading-body) var(--font);
                    font-weight: var(--font-weight-normal);
                    -webkit-font-smoothing: antialiased;
                    text-rendering: optimizeLegibility;
                }

                h1,
                .page-heading > h1,
                .page-title-row h1 {
                    font-size: var(--text-page-title);
                    font-weight: var(--font-weight-bold);
                    letter-spacing: var(--tracking-tight);
                }

                h2,
                .modal-header h2,
                .help-summary-title,
                .archive-title,
                .names-panel-title {
                    font-size: var(--text-title-md);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-heading);
                    letter-spacing: var(--tracking-normal);
                }

                h3,
                .hotkey-title-line h3,
                .setting-title,
                .job-card-title,
                .job-title,
                .topic-title,
                .archive-title,
                .respondent-name,
                .dependency-title,
                .media-tool-title,
                .hotstring-conflict-item-trigger {
                    font-size: var(--text-title-sm);
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--leading-heading);
                    letter-spacing: var(--tracking-normal);
                }

                .brand-mark {
                    font-size: var(--text-title-lg);
                    font-weight: var(--font-weight-heavy);
                    line-height: var(--leading-title);
                }

                .brand-title {
                    font-size: var(--text-title-sm);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-heading);
                }

                .brand-subtitle,
                .panel-intro,
                .panel-section-note,
                .page-heading > p,
                .setting-description,
                .hotkey-description,
                .job-card-description,
                .topic-description,
                .archive-description,
                .dependency-description,
                .media-tool-description,
                .help-summary-text,
                .help-card p,
                .help-steps,
                .help-details p,
                .modal-header-hint,
                .text-file-path,
                .hotstring-conflict-item-replacement,
                .transcript-autocorrect-help p {
                    font-size: var(--text-body-secondary);
                    font-weight: var(--font-weight-normal);
                    line-height: var(--leading-secondary);
                }

                .tab,
                .primary-button,
                .secondary-button,
                .feature-control,
                .feature-state,
                .dashboard-select-button,
                .dashboard-select-button-label,
                .hotstring-action,
                .hotkey-reset,
                .hotkey-capture,
                .setting-action,
                .names-action,
                .job-action {
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-semibold);
                }

                .control-input,
                .setting-number,
                .vscode-setting-number,
                .respondent-input,
                .hotkey-search input,
                .hotstring-global-search input,
                .hotstring-modal-category-search input,
                .hotstring-search input,
                .text-file-search input,
                .search-input-shell input[type='search'],
                .hotstring-global-form input,
                .hotstring-form input,
                .category-form input,
                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-style-form input,
                .transcript-list-search input,
                .search-field input[type='search'],
                input[type='search'].search-input {
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--leading-ui);
                }

                .status,
                .status-chip,
                .setting-state,
                .dependency-state,
                .job-state,
                .job-card-state,
                .job-card-polish,
                .name-collection-count,
                .hotkey-context,
                .topic-count,
                .topic-state-badge,
                .topic-meta,
                .hotstring-conflict-count,
                .text-file-search-count,
                .section-message.settings-message,
                .global-progress-title,
                .hotkey-group-toggle,
                .accordion-header,
                .accordion-header__title,
                .modal-title-row .section-message.settings-message,
                .modal-message,
                .confirm-message,
                .dashboard-tooltip,
                .global-progress-text,
                .hotkey-search,
                .hotstring-search,
                .text-file-search,
                .hotstring-global-search-label,
                .category-form label,
                .hotstring-global-form label,
                .hotstring-form label,
                .transcript-style-form label,
                .transcript-filler-form label,
                .transcript-autocorrect-form label,
                .names-form label,
                .topic-manage,
                .topic-action {
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-semibold);
                }

                .nav-group-label,
                .hotstring-conflict-entry-header,
                .hotstring-conflict-item-category,
                .list-table-header,
                .transcript-list-header,
                .vscode-setting-group-label {
                    font-size: var(--text-eyebrow);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-heading);
                    letter-spacing: var(--tracking-normal);
                    text-transform: none;
                }

                .tab kbd,
                .quick-key-badge,
                .hotkey-default kbd,
                .hotkey-capture kbd,
                .respondent-hotkey kbd {
                    font-family: var(--font-mono);
                    font-size: var(--text-micro);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-ui);
                    letter-spacing: var(--tracking-normal);
                }

                .modal-header h2 {
                    font-size: var(--text-modal-title);
                    line-height: var(--leading-title);
                }

                .hotkey-group-count {
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--leading-ui);
                }

                .hotstring-conflict-item-trigger {
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-caption);
                }

                .setting-folder-value,
                .vscode-setting-textarea,
                .name-collection-add textarea {
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-normal);
                    line-height: var(--leading-secondary);
                }

        )"
    }
}
