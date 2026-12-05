; Dashboard WebView CSS: final optical centering pass (loads after panel + control tiers).
class DashboardAppCssAlignment {
    static Part() {
        return "
        (
                .primary-button,
                .secondary-button,
                .topic-action,
                .topic-manage,
                .hotstring-action,
                .hotkey-reset,
                .hotkey-capture,
                .setting-action:not(.settings-group-reset),
                .names-action,
                .job-action,
                .vscode-action,
                .media-start-action,
                .dependency-action-button,
                .archive-delete,
                .archive-restore,
                .danger-button:not(.transcript-autocorrect-delete):not(.transcript-filler-delete),
                .feature-control,
                .text-file-search-button,
                .modal-backdrop button.primary-button,
                .modal-backdrop button.secondary-button {
                    padding-block: 0;
                    line-height: var(--control-text-line);
                }

                :root {
                    --control-text-shift: 0px;
                    --delete-control-text-shift: -0.06em;
                }

                .control-label {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    line-height: 1;
                    transform: translateY(var(--control-text-shift));
                }

                button.primary-button[data-quick-key],
                button.secondary-button[data-quick-key] {
                    line-height: 1;
                }

                button[data-quick-key] {
                    gap: 0;
                    line-height: 1;
                }

                button[data-quick-key] .quick-key-row {
                    display: inline-flex;
                    align-items: center;
                    gap: var(--quick-key-gap);
                    line-height: 1;
                }

                button[data-quick-key] .quick-key-badge {
                    display: inline-grid;
                    place-items: center;
                    align-self: center;
                    width: var(--keycap-size);
                    min-width: var(--keycap-size);
                    height: var(--keycap-size);
                    margin: 0;
                    padding: 0;
                    line-height: 1;
                    transform: none;
                }

                button[data-quick-key] .control-label {
                    display: block;
                    align-self: center;
                    margin: 0;
                    padding: 0;
                    line-height: 1;
                    transform: translateY(var(--quick-key-label-shift));
                }

                button.is-delete-action .control-label {
                    transform: translateY(var(--delete-control-text-shift));
                }

                .search-input-shell .input-clear {
                    min-width: 0;
                    min-height: 0;
                    padding: 0;
                    padding-block: 0;
                    line-height: 0;
                    transform: none;
                }

                .search-input-shell input[type='search'],
                .search-input-shell input[type='text'],
                .search-input-shell .inline-hint {
                    padding-block: 0;
                }

                .search-input-shell input[type='search'],
                .search-input-shell input[type='text'],
                .search-input-shell .inline-hint {
                    padding-block: 0;
                    line-height: var(--shell-text-line-height);
                }

                .search-input-shell .inline-hint-line,
                .search-input-shell .inline-hint-prefix,
                .search-input-shell .inline-hint .completion,
                .search-input-shell .inline-hint .inline-tab-badge {
                    padding-block: 0;
                    line-height: 1;
                }

                .feature-state {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    line-height: 1;
                    transform: none;
                }

                .tab {
                    line-height: var(--control-text-line);
                }

                .tab-label,
                .tab > span:first-child:not(.tab-controls) {
                    display: inline-flex;
                    align-items: center;
                    line-height: 1;
                    transform: none;
                }

                .status-chip,
                .status,
                .setting-state,
                .dependency-state,
                .job-state,
                .job-card-state,
                .job-card-polish,
                .name-collection-count,
                .hotkey-context {
                    padding-block: 0;
                    line-height: 22px;
                }

                .status,
                .status-chip,
                .setting-state,
                .dependency-state,
                .job-state,
                .job-card-state,
                .job-card-polish,
                .name-collection-count,
                .page-title-row h1,
                .section-message.settings-message {
                    line-height: 1;
                    padding-block: 0;
                }

                .control-input,
                .setting-number,
                .vscode-setting-number,
                .respondent-input,
                .hotkey-search input,
                .hotstring-global-search input,
                .hotstring-search input,
                .text-file-search input,
                .hotstring-global-form input,
                .hotstring-form input,
                .category-form input,
                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-style-form input,
                .transcript-list-search input,
                .search-field input[type='search'],
                input[type='search'].search-input {
                    padding-block: 0;
                    line-height: 1;
                }

                .hotstring-global-search input,
                .hotstring-modal-category-search input,
                .search-field input[type='search'],
                input[type='search'].search-input {
                    padding-block: calc((var(--search-height) - 14px) / 2);
                }

                .hotkey-search input,
                .hotstring-search input,
                .text-file-search input,
                .category-form input,
                .hotstring-form input,
                .hotstring-global-form input,
                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-style-form input,
                .transcript-list-search input,
                .setting-number,
                .vscode-setting-number,
                .respondent-input {
                    box-sizing: border-box;
                    height: var(--control-height);
                    min-height: var(--control-height);
                    max-height: var(--control-height);
                    padding-block: 0;
                    line-height: normal;
                }

                .transcript-filler-input,
                .transcript-autocorrect-source-input,
                .transcript-autocorrect-replacement-input {
                    box-sizing: border-box;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    padding-block: 0;
                    line-height: normal;
                    transform: none;
                }

                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-style-form input,
                .transcript-list-search input {
                    transform: translateY(var(--control-text-shift));
                }

                .transcript-autocorrect-group-title,
                .transcript-autocorrect-group-meta,
                .transcript-autocorrect-options,
                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset,
                .transcript-autocorrect-group-actions,
                .transcript-autocorrect-group-expand,
                .vscode-settings-group-title,
                .vscode-settings-group-actions,
                .settings-group-badge,
                .settings-group-reset,
                .vscode-settings-group-toggle::after {
                    align-self: center;
                }

                summary.transcript-autocorrect-group-toggle,
                summary.vscode-settings-group-toggle {
                    display: flex;
                    align-items: center;
                    box-sizing: border-box;
                    height: auto;
                    min-height: 0;
                    max-height: none;
                    margin: 0;
                    padding: var(--spoiler-header-pad);
                    line-height: 1;
                    transform: none;
                    translate: 0 0;
                }

                .transcript-autocorrect-group {
                    display: block;
                    gap: 0;
                    background: transparent;
                }

                .transcript-autocorrect-group[open] {
                    background: rgba(154, 164, 178, .08);
                }

                .transcript-autocorrect-group > .transcript-autocorrect-group-toggle {
                    background: rgba(154, 164, 178, .08);
                    border-radius: var(--radius-control);
                }

                .transcript-autocorrect-group[open] > .transcript-autocorrect-group-toggle {
                    background: transparent;
                    border-radius: 0;
                }

                .transcript-autocorrect-group-toggle-row,
                .vscode-settings-group-toggle-row {
                    display: flex;
                    align-items: center;
                    flex: 1 1 auto;
                    min-width: 0;
                    width: 100%;
                    gap: inherit;
                }

                .vscode-settings-group-toggle::after {
                    margin-left: auto;
                }

                .vscode-settings-group-toggle:has(.vscode-settings-group-actions)::after {
                    margin-left: 0;
                }

                .topic-archive,
                .icon-button,
                .transcript-autocorrect-option,
                .transcript-autocorrect-delete,
                .transcript-filler-delete,
                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset,
                .settings-group-reset,
                .help-details > summary::after,
                .transcript-autocorrect-help > summary::after,
                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label::after,
                .vscode-settings-group-toggle::after,
                .transcript-autocorrect-group-expand,
                .hotstring-conflict-summary::after,
                .hotstring-conflict-group-summary::after {
                    box-sizing: border-box;
                    padding: 0;
                    align-self: center;
                    line-height: 1;
                    display: inline-grid;
                    place-items: center;
                }

                .topic-archive,
                .icon-button,
                .transcript-autocorrect-option,
                .transcript-autocorrect-delete,
                .transcript-filler-delete,
                .settings-group-reset,
                .help-details > summary::after,
                .transcript-autocorrect-help > summary::after,
                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label::after,
                .hotstring-conflict-summary::after,
                .hotstring-conflict-group-summary::after {
                    margin: 0;
                }

                .vscode-settings-group-toggle::after {
                    margin-top: 0;
                    margin-right: 0;
                    margin-bottom: 0;
                    margin-left: auto;
                    flex: 0 0 var(--spoiler-toggle-size);
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                }

                .vscode-settings-group-toggle:has(.vscode-settings-group-actions)::after {
                    margin-left: 0;
                }

                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset {
                    margin-top: 0;
                    margin-right: 0;
                    margin-bottom: 0;
                    margin-left: auto;
                    flex: 0 0 var(--spoiler-toggle-size);
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    overflow: hidden;
                }

                .settings-group-reset {
                    flex: 0 0 var(--spoiler-toggle-size);
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    padding: 0;
                    overflow: hidden;
                    line-height: 0;
                }

                .transcript-autocorrect-group-expand {
                    flex: 0 0 var(--spoiler-toggle-size);
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    overflow: hidden;
                }

                .transcript-autocorrect-singles > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand {
                    margin-left: auto;
                }

                .transcript-autocorrect-group-actions {
                    display: inline-flex;
                    align-items: center;
                    gap: 4px;
                    flex: 0 0 auto;
                    margin-left: auto;
                    align-self: center;
                }

                .transcript-autocorrect-group-actions .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-actions .transcript-autocorrect-group-reset {
                    margin-left: 0;
                }

                .topic-archive,
                .icon-button,
                .transcript-autocorrect-option,
                .transcript-autocorrect-delete,
                .transcript-filler-delete,
                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset,
                .settings-group-reset {
                    display: inline-grid;
                    place-items: center;
                }

                .transcript-autocorrect-item > button.transcript-autocorrect-delete,
                .transcript-filler-item > button.transcript-filler-delete {
                    box-sizing: border-box;
                    width: var(--chip-size);
                    min-width: var(--chip-size);
                    max-width: var(--chip-size);
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    aspect-ratio: 1 / 1;
                    margin: 0;
                    padding: 0;
                    border: 1px solid var(--danger-border);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .78);
                    color: var(--danger-text);
                    font: 700 14px/1 var(--font);
                    letter-spacing: 0;
                    line-height: 1;
                    cursor: pointer;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 auto;
                    align-self: center;
                    appearance: none;
                    -webkit-appearance: none;
                }

                .transcript-autocorrect-item > button.transcript-autocorrect-delete:hover,
                .transcript-autocorrect-item > button.transcript-autocorrect-delete:focus-visible,
                .transcript-filler-item > button.transcript-filler-delete:hover,
                .transcript-filler-item > button.transcript-filler-delete:focus-visible {
                    border-color: var(--danger);
                    background: var(--danger-soft);
                    color: var(--danger-text);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label,
                .help-summary,
                .hotstring-conflict-summary,
                .hotstring-conflict-group-summary,
                .accordion-header {
                    align-items: center;
                }

                .hotstring-settings-group-title,
                .hotstring-settings-group-value,
                .accordion-header__title,
                .accordion-header__meta {
                    display: flex;
                    align-items: center;
                    min-height: 0;
                }

                .hotstring-option,
                .hotstring-option-copy,
                .hotstring-option-label,
                .hotstring-option-switch,
                .feature-switch {
                    align-self: center;
                }

                .hotstring-option-switch,
                .feature-switch {
                    justify-self: end;
                    align-self: center;
                }

                .panel-toolbar,
                .hotkeys-toolbar,
                .hotstring-toolbar,
                .hotstring-modal-toolbar,
                .text-file-toolbar,
                .hotstring-dashboard-toolbar,
                .respondent-toolbar {
                    align-items: center;
                }

                .hotkeys-toolbar .secondary-button,
                .hotkeys-toolbar .primary-button,
                .text-file-toolbar .secondary-button,
                .text-file-toolbar .primary-button,
                .hotstring-toolbar .secondary-button,
                .hotstring-toolbar .primary-button,
                .panel-toolbar > .secondary-button,
                .panel-toolbar > .primary-button {
                    align-self: center;
                    min-height: var(--control-height);
                    height: var(--control-height);
                    line-height: var(--control-text-line);
                }

                .topic-actions .topic-manage {
                    line-height: var(--control-text-line-sm);
                }

                .topic-actions .topic-archive {
                    line-height: 0;
                    font-size: 0;
                }

                .hotkey-search.field-as-placeholder,
                .hotstring-search.field-as-placeholder,
                .hotstring-modal-search.field-as-placeholder,
                .text-file-search.field-as-placeholder {
                    gap: 0;
                }

                .hotkey-search,
                .hotstring-search,
                .hotstring-modal-search,
                .text-file-search {
                    display: block;
                    min-width: 12rem;
                }

                .hotkeys-toolbar .hotkey-search {
                    display: block;
                    align-items: stretch;
                }

                .topic-row {
                    align-items: center;
                }

                .topic-toggle {
                    display: flex;
                    align-items: center;
                    align-self: center;
                    min-height: 0;
                }

                .topic-body {
                    gap: 2px;
                    align-content: center;
                }

                .topic-meta {
                    justify-content: flex-start;
                }

                .topic-actions {
                    align-self: center;
                    flex-shrink: 0;
                }

                .topic-actions .topic-manage,
                .topic-actions .topic-archive {
                    min-height: var(--control-height-sm);
                    height: var(--control-height-sm);
                    padding-block: 0;
                }

                .topic-archive {
                    width: var(--control-height-sm);
                    min-width: var(--control-height-sm);
                }

                .topic-count,
                .topic-state-badge,
                .topic-meta {
                    display: inline-flex;
                    align-items: center;
                    justify-content: flex-start;
                    text-align: left;
                }

                .settings-row,
                .hotkey-row,
                .respondent-row,
                .help-card,
                .archive-row,
                .dependency-row,
                .media-tool-row,
                .hotstring-conflict-entry,
                .hotstring-conflict-entry-header {
                    align-items: center;
                }

                .job-card {
                    align-items: stretch;
                }

                .page-actions,
                .panel-toolbar-group,
                .hotstring-actions,
                .hotstring-result-actions,
                .hotstring-global-actions,
                .category-actions,
                .confirm-actions,
                .settings-actions,
                .job-card-actions,
                .archive-actions,
                .dependency-actions,
                .media-status-actions {
                    align-items: center;
                }

                .page-title-line,
                .modal-title-line {
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-3);
                    min-width: 0;
                    max-width: 100%;
                }

                .page-title-line > h1,
                .modal-title-line > h2 {
                    display: block;
                    box-sizing: border-box;
                    margin: 0;
                    padding: 0;
                    line-height: 1;
                    flex: 0 1 auto;
                    min-width: 0;
                }

                .hotstring-modal .modal-title-heading > h2.topic-title {
                    display: inline-block;
                    line-height: 1.25;
                }

                .page-title-line > .section-message.settings-message:not(:empty),
                .modal-title-line > .section-message.settings-message:not(:empty),
                .hotstring-modal .modal-title-heading > .section-message.settings-message:not(:empty) {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    box-sizing: border-box;
                    margin: 0;
                    padding-block: 4px;
                    line-height: 1;
                    flex: 0 0 auto;
                    align-self: center;
                    transform: translateY(var(--title-status-optical-shift));
                }

                .hotstring-modal .modal-title-heading > .section-message.settings-message:not(:empty) {
                    margin-inline-start: calc(var(--modal-title-meta-separator-gap) + 1ch + var(--modal-title-meta-separator-gap));
                }

                .page-title-line > .section-message.settings-message:empty,
                .modal-title-line > .section-message.settings-message:empty,
                .hotstring-modal .modal-title-heading > .section-message.settings-message:empty,
                .page-header .page-title-row > .section-message.settings-message:empty,
                .modal-header .modal-title-row > .section-message.settings-message:empty {
                    display: none;
                    width: 0;
                    min-width: 0;
                    min-height: 0;
                    height: 0;
                    margin: 0;
                    padding: 0;
                    border: 0;
                    overflow: hidden;
                }

                .feature-control {
                    align-items: center;
                    gap: var(--space-3);
                }

                .feature-state {
                    margin: 0;
                    padding: 0;
                }

                .feature-switch {
                    margin-inline-start: var(--space-1);
                }

                .page-actions,
                .hotkey-controls,
                .topic-actions,
                .panel-toolbar-group,
                .hotstring-actions,
                .hotstring-result-actions,
                .hotstring-global-actions,
                .category-actions,
                .confirm-actions,
                .settings-actions,
                .job-card-actions,
                .archive-actions,
                .dependency-actions,
                .media-status-actions,
                .action-bar {
                    gap: var(--space-2);
                }

                .tab {
                    align-items: center;
                }

                .help-summary-title {
                    align-self: center;
                }

                .dashboard-select-button,
                .dashboard-select-button-label,
                .dashboard-select-button::after {
                    align-self: center;
                }

                .dashboard-select-button-label {
                    align-items: center;
                    transform: none;
                }

                .hotstring-add-modal .hotstring-duplicate-actions .hotstring-action,
                .hotstring-add-modal .hotstring-duplicate-actions .hotstring-duplicate-delete {
                    box-sizing: border-box;
                    height: var(--control-height);
                    min-height: var(--control-height);
                    max-height: var(--control-height);
                    margin: 0;
                    padding-block: 0;
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    flex: 0 0 auto;
                    align-self: center;
                }

                .hotstring-add-modal .hotstring-duplicate-actions .hotstring-action {
                    min-width: var(--hotstring-action-width);
                    width: var(--hotstring-action-width);
                    padding: 0;
                    font-size: 12px;
                    font-weight: var(--font-weight-semibold);
                    text-align: center;
                }

                .hotstring-add-modal .hotstring-duplicate-actions .hotstring-duplicate-edit {
                    display: inline-grid;
                    place-items: center;
                    line-height: 1;
                    transform: none;
                }

                .hotstring-add-modal .hotstring-duplicate-actions .hotstring-duplicate-delete {
                    width: var(--control-height);
                    min-width: var(--control-height);
                    padding: 0;
                    line-height: 1;
                }

                .hotstring-add-modal .hotstring-duplicate-delete .hotstring-delete-icon {
                    width: 22px;
                    height: 22px;
                    display: block;
                    flex: 0 0 auto;
                    fill: none;
                    stroke: currentColor;
                    stroke-width: 2;
                    stroke-linecap: round;
                    stroke-linejoin: round;
                }

        )"
    }
}
