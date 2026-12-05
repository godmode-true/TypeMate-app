; Dashboard WebView CSS: cross-panel control sizing (loads after panel styles).
; Scope: button tiers, chip alignment, input normalization. No display/visibility overrides.
class DashboardAppCssControls {
    static Part() {
        return "
        (
                /* --- Button sizing tiers --- */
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
                .hotstring-conflict-entry-actions .secondary-button,
                .text-file-search-button,
                .modal-backdrop button.primary-button,
                .modal-backdrop button.secondary-button {
                    box-sizing: border-box;
                    min-height: var(--control-height);
                    height: var(--control-height);
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    font: var(--control-font-weight) var(--control-font-size)/1 var(--font);
                    line-height: 1;
                }

                .primary-button,
                button[data-quick-key] {
                    padding-inline: var(--control-pad-inline-wide);
                }

                .dashboard-select-option {
                    box-sizing: border-box;
                    width: 100%;
                    min-height: 34px;
                    height: auto;
                    display: flex;
                    align-items: center;
                    justify-content: flex-start;
                    padding-block: 8px;
                    padding-inline: 10px;
                    font: var(--control-font-weight) 14px/1.25 var(--font);
                    line-height: 1.25;
                    text-align: left;
                }

                button[data-quick-key] {
                    gap: 0;
                }

                button[data-quick-key] .quick-key-row {
                    align-items: center;
                }

                button[data-quick-key] .control-label {
                    line-height: 1;
                    transform: translateY(var(--quick-key-label-shift));
                }

                .dependency-row .secondary-button,
                .media-tool-row .secondary-button,
                .media-status-actions .secondary-button,
                .job-card-actions .secondary-button,
                .respondent-reset,
                .name-collection-remove,
                .topic-action,
                .topic-manage,
                .hotstring-add-modal .hotstring-global-actions .primary-button,
                .hotstring-add-modal .hotstring-global-actions .secondary-button,
                .confirm-actions .primary-button,
                .confirm-actions .secondary-button,
                .category-actions .primary-button,
                .category-actions .secondary-button {
                    min-height: var(--control-height-sm);
                    height: var(--control-height-sm);
                    font-size: 13px;
                }

                .transcript-autocorrect-option {
                    width: var(--chip-size);
                    min-width: var(--chip-size);
                    max-width: var(--chip-size);
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    aspect-ratio: 1 / 1;
                    padding: 0;
                    font-size: 11px;
                    line-height: 1;
                }

                .hotstring-option {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    min-height: 36px;
                    height: auto;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) 36px;
                    align-items: center;
                    column-gap: 12px;
                    justify-content: stretch;
                    justify-items: start;
                    padding: 6px 14px;
                    border: 0;
                    border-radius: 0;
                    background: transparent;
                    color: var(--text);
                    font: 500 13px/1.3 var(--font);
                    text-align: left;
                    cursor: pointer;
                    appearance: none;
                    -webkit-appearance: none;
                }

                .hotstring-option-label {
                    display: block;
                    justify-self: start;
                    text-align: left;
                }

                .hotstring-option-copy {
                    display: grid;
                    gap: 2px;
                    min-width: 0;
                    text-align: left;
                }

                .hotstring-option-hint {
                    display: none;
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                    font-weight: 400;
                }

                .hotstring-options-panel--simple .hotstring-option-hint,
                .hotstring-options-panel--list .hotstring-option-hint {
                    display: block;
                }

                .hotstring-options-panel--simple .hotstring-option {
                    min-height: 44px;
                }

                .hotstring-options-panel--list .hotstring-option {
                    min-height: 40px;
                    padding: var(--space-2) var(--modal-inset-padding);
                }

                .hotstring-option-code {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    min-width: 28px;
                    padding: 1px 6px;
                    border: 1px solid rgba(255, 255, 255, .12);
                    border-radius: 4px;
                    background: rgba(0, 0, 0, .22);
                    color: #9bdcff;
                    font: 600 11px/1.2 var(--font-mono);
                    letter-spacing: 0;
                    text-transform: none;
                }

                .hotstring-option--standard .hotstring-option-marker {
                    width: 32px;
                    height: 20px;
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    flex: 0 0 auto;
                    justify-self: end;
                }

                .hotstring-option--standard.is-active .hotstring-option-marker::before {
                    content: '';
                    width: 8px;
                    height: 8px;
                    border-radius: 50%;
                    background: var(--accent);
                    box-shadow: 0 0 0 3px rgba(114, 224, 106, .18);
                }

                .hotstring-demo-frame {
                    height: var(--hotstring-preview-frame-height);
                    min-height: var(--hotstring-preview-frame-height);
                    max-height: var(--hotstring-preview-frame-height);
                    display: grid;
                    grid-template-rows: minmax(0, 1fr) auto;
                    align-content: center;
                    gap: 0;
                    overflow: hidden;
                }

                .hotstring-demo-frame:has(.hotstring-demo-status.is-fail) {
                    height: auto;
                    min-height: var(--hotstring-preview-frame-height);
                    max-height: none;
                    align-content: start;
                }

                .hotstring-demo-lines {
                    display: grid;
                    gap: var(--hotstring-preview-line-gap);
                    align-content: center;
                    min-height: 0;
                    overflow: hidden;
                }

                .hotstring-demo-line {
                    height: var(--hotstring-preview-line-height);
                    min-height: var(--hotstring-preview-line-height);
                    max-height: var(--hotstring-preview-line-height);
                    display: flex;
                    align-items: center;
                    overflow: hidden;
                }

                .hotstring-demo-line.is-dimmed {
                    opacity: .62;
                }

                .hotstring-demo-line-inner {
                    display: inline-flex;
                    align-items: baseline;
                    flex-wrap: wrap;
                    gap: 0;
                    min-width: 0;
                    font: 600 14px/1.3 var(--font-mono);
                }

                .hotstring-demo-pair {
                    gap: 0 6px;
                }

                .hotstring-demo-arrow {
                    color: var(--muted);
                    font-size: 14px;
                    font-weight: 600;
                    line-height: 1;
                }

                .hotstring-demo-prefix {
                    color: var(--muted);
                }

                .hotstring-demo-abbr {
                    color: var(--text);
                }

                .hotstring-demo-trigger {
                    color: rgba(155, 220, 255, .88);
                }

                .hotstring-demo-outcome {
                    color: #9bdcff;
                    overflow-wrap: anywhere;
                }

                .hotstring-demo-cursor {
                    width: 2px;
                    height: 1.05em;
                    margin-left: 1px;
                    background: var(--accent);
                    animation: hotstring-demo-cursor-blink 1s step-end infinite;
                }

                @keyframes hotstring-demo-cursor-blink {
                    50% {
                        opacity: 0;
                    }
                }

                .hotstring-demo-status {
                    display: none;
                    height: 0;
                    min-height: 0;
                    max-height: 0;
                    margin: 0;
                    overflow: hidden;
                }

                .hotstring-demo-status.is-fail {
                    display: block;
                    height: auto;
                    min-height: 0;
                    max-height: none;
                    margin: 2px 0 0;
                    color: #ffb4b4;
                    font-size: 10px;
                    line-height: 1.25;
                    white-space: normal;
                }

                .hotstring-demo-status:empty,
                .hotstring-demo-status.is-placeholder {
                    display: none;
                }

                .hotstring-demo-status.is-success {
                    display: none;
                }

                .hotstring-live-preview.is-empty .hotstring-demo-line {
                    font: 400 11px/1.35 var(--font);
                }

                .hotstring-live-preview.is-empty .hotstring-live-empty {
                    color: var(--muted);
                }

                .hotstring-live-hint {
                    box-sizing: border-box;
                    height: auto;
                    min-height: calc(var(--hotstring-preview-hint-font-size) * var(--hotstring-preview-hint-line-height));
                    max-height: var(--hotstring-preview-hint-height);
                    margin: 0;
                    padding: 0;
                    color: var(--muted);
                    font-size: var(--hotstring-preview-hint-font-size);
                    line-height: var(--hotstring-preview-hint-line-height);
                    overflow: hidden;
                    display: -webkit-box;
                    -webkit-box-orient: vertical;
                    -webkit-line-clamp: var(--hotstring-preview-hint-lines);
                    text-overflow: ellipsis;
                    word-break: break-word;
                }

                .hotstring-live-hint.is-placeholder {
                    opacity: .72;
                }

                .hotstring-option .feature-switch {
                    justify-self: end;
                }

                .hotstring-option.is-active .feature-switch-track {
                    border-color: var(--accent-border);
                    background: rgba(114, 224, 106, .18);
                }

                .hotstring-option.is-active .feature-switch-track .feature-switch-thumb {
                    background: var(--accent);
                    transform: translateX(12px);
                }

                .hotstring-option.is-active {
                    background: transparent;
                }

                /* --- Page chrome alignment --- */
                .page-header {
                    align-items: flex-start;
                }

                .page-header .status {
                    min-height: var(--brand-mark-size);
                }

                .page-actions {
                    align-items: center;
                    align-self: flex-start;
                }

                .page-settings-button {
                    box-sizing: border-box;
                    flex: 0 0 auto;
                    align-self: flex-start;
                    margin: 0;
                    width: var(--icon-button-size);
                    height: var(--icon-button-size);
                    min-width: var(--icon-button-size);
                    max-width: var(--icon-button-size);
                    min-height: var(--icon-button-size);
                    max-height: var(--icon-button-size);
                    display: inline-grid;
                    place-items: center;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: 0;
                    background: var(--surface-input);
                    color: var(--muted);
                    cursor: pointer;
                    transition: border-color .12s ease, background .12s ease, color .12s ease;
                }

                .page-settings-button[data-quick-key] {
                    width: auto;
                    min-width: var(--icon-button-size);
                    max-width: none;
                    padding: 0 var(--space-2);
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                }

                .page-settings-button[data-quick-key] .quick-key-row {
                    display: inline-flex;
                    align-items: center;
                    gap: var(--quick-key-gap);
                }

                .page-settings-button[data-quick-key] .quick-key-badge {
                    position: static;
                    flex: 0 0 auto;
                }

                .page-settings-button:hover,
                .page-settings-button:focus-visible {
                    border-color: var(--accent-border-soft);
                    background: var(--surface-hover);
                    color: var(--text);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .page-settings-icon {
                    display: block;
                    width: var(--icon-glyph-size);
                    height: var(--icon-glyph-size);
                    flex: 0 0 auto;
                }


                /* --- Feature toggle sizing --- */
                .feature-control {
                    box-sizing: border-box;
                    height: var(--control-height);
                    min-height: var(--control-height);
                    display: inline-flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--space-3);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    font: var(--control-font-weight) var(--control-font-size)/1 var(--font);
                }

                .feature-control.sidebar-tips {
                    display: flex;
                    width: 100%;
                    justify-content: space-between;
                    margin-block-start: var(--space-3);
                    padding-inline: var(--sidebar-tab-pad-x);
                    color: var(--text);
                    white-space: nowrap;
                }

                .sidebar-tips:focus-within:not(:has(:focus-visible)),
                .sidebar-tips .feature-switch:focus-within .feature-switch-track {
                    box-shadow: none;
                }

                .feature-state {
                    display: flex;
                    align-items: center;
                    line-height: 1;
                }

                .feature-switch {
                    flex: 0 0 auto;
                    align-self: center;
                }

                .tab-controls {
                    align-items: center;
                }

                .tab kbd,
                .quick-key-badge,
                .hotkey-default kbd,
                .hotkey-capture kbd {
                    display: inline-grid;
                    place-items: center;
                    line-height: 1;
                    padding: 0;
                }

                /* --- Status chips (extends .status-chip from primitives) --- */
                .status,
                .setting-state,
                .dependency-state,
                .job-state,
                .job-card-state,
                .job-card-active,
                .job-card-polish,
                .name-collection-count,
                .hotkey-context,
                .hotstring-conflict-count,
                .text-file-search-count {
                    box-sizing: border-box;
                    display: inline-grid;
                    place-items: center;
                    line-height: 1;
                    text-align: center;
                }

                .setting-state,
                .dependency-state,
                .job-state,
                .job-card-state,
                .job-card-active,
                .job-card-polish {
                    min-height: var(--chip-height);
                    padding-block: 0;
                    padding-inline: var(--space-3);
                    font-size: 12px;
                }

                .status {
                    min-height: var(--control-height);
                    padding-block: 0;
                    padding-inline: var(--space-3);
                    font-size: 13px;
                }

                #namesPanel .status,
                .name-collection-count {
                    min-width: 0;
                    min-height: var(--chip-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-pill);
                    background: var(--surface-overlay);
                    font-size: 12px;
                }

                .hotkey-context {
                    min-height: 22px;
                    padding-block: 0;
                    padding-inline: var(--space-2);
                    font-size: 12px;
                }

                /* --- Toolbars --- */
                .global-progress {
                    padding: var(--space-3);
                }

                .hotkeys-toolbar {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--section-gap);
                }

                .hotkeys-toolbar .hotkey-search {
                    display: block;
                }

                .settings-row {
                    align-items: center;
                }

                .setting-title,
                .setting-description,
                .setting-folder-value,
                .media-tool-description {
                    line-height: var(--line-height-tight);
                }

                .dependency-actions,
                .media-status-actions,
                .setting-number-wrap,
                .setting-folder-wrap,
                .hotkey-controls,
                .topic-actions,
                .archive-actions,
                .hotstring-actions,
                .hotstring-global-actions,
                .hotstring-form-actions,
                .category-actions,
                .confirm-actions,
                .settings-actions,
                .job-card-actions {
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .dependency-actions,
                .media-status-actions {
                    justify-content: flex-end;
                }

                /* --- Input normalization --- */
                .setting-number,
                .vscode-setting-number,
                .respondent-input,
                .hotkey-search input,
                .hotstring-global-search input,
                .hotstring-global-form input,
                .hotstring-global-form select,
                .category-form input,
                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-list-search input,
                .vscode-setting-textarea,
                .name-collection-add textarea {
                    box-sizing: border-box;
                    margin: 0;
                    font: 14px/1 var(--font);
                }

                .setting-number,
                .vscode-setting-number,
                .respondent-input,
                .hotstring-global-form input,
                .hotstring-global-form select,
                .category-form input,
                .transcript-filler-form input,
                .transcript-autocorrect-form input,
                .transcript-list-search input {
                    height: var(--control-height);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    line-height: 1;
                }

                .hotstring-global-search input {
                    height: var(--search-height);
                }

                .respondent-input {
                    font-size: 15px;
                }

                .badge,
                .job-progress-text {
                    display: inline-grid;
                    place-items: center;
                    line-height: 1.2;
                }

                .setting-select,
                label.feature-control,
                .settings-row label {
                    align-items: center;
                }

                /* --- Search input shell: clear + inline Tab suggestions --- */
                .search-input-shell {
                    position: relative;
                    display: grid;
                    grid-template-rows: minmax(0, 1fr);
                    align-items: center;
                    width: 100%;
                    min-width: 0;
                    height: var(--search-height);
                    --shell-text-line-height: var(--search-height);
                    --shell-input-padding-left: var(--space-4);
                    --shell-input-padding-right: var(--space-4);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    overflow: hidden;
                }

                .search-input-shell:focus-within {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .search-input-shell > .space-visual-field {
                    height: 100%;
                }

                .search-input-shell--search {
                    --search-leading-inset: var(--space-3);
                    --shell-input-padding-left: calc(var(--search-leading-inset) + var(--shell-quick-key-width));
                }

                .search-input-shell--search > .dashboard-search-icon {
                    position: absolute;
                    inset-inline-start: calc(var(--search-leading-inset) + (var(--keycap-size) - 17px) / 2);
                    top: 50%;
                    z-index: 3;
                    width: 17px;
                    height: 17px;
                    transform: translateY(-50%);
                    fill: none;
                    stroke: var(--muted);
                    stroke-width: 1.7;
                    stroke-linecap: round;
                    pointer-events: none;
                }

                .search-input-shell--search > .quick-key-badge {
                    display: grid;
                    place-items: center;
                    inset-inline-start: var(--search-leading-inset);
                    line-height: 1;
                }

                .search-input-shell--search:has(> .quick-key-badge) > .dashboard-search-icon {
                    display: none;
                }

                .search-input-shell .inline-hint,
                .search-input-shell input[type='search'],
                .search-input-shell input[type='text'] {
                    grid-area: 1 / 1;
                    position: relative;
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    min-height: 0;
                    height: 100%;
                    max-height: none;
                    margin: 0;
                    border: 0;
                    box-shadow: none;
                    background: transparent;
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--shell-text-line-height);
                    font-family: var(--font);
                    padding-block: 0;
                    padding-left: var(--shell-input-padding-left);
                    padding-right: var(--shell-input-padding-right);
                    outline: none;
                    white-space: nowrap;
                    text-align: left;
                }

                .search-input-shell input[type='search'],
                .search-input-shell input[type='text'] {
                    z-index: 2;
                    color: var(--text);
                    -webkit-text-fill-color: var(--text);
                    caret-color: var(--text);
                }

                .search-input-shell input[type='search']::selection,
                .search-input-shell input[type='text']::selection {
                    color: var(--text);
                    -webkit-text-fill-color: var(--text);
                    background: rgba(127, 180, 255, .28);
                }

                .search-input-shell:not(.has-value) input[type='search']::placeholder,
                .search-input-shell:not(.has-value) input[type='text']::placeholder {
                    color: var(--hint);
                    -webkit-text-fill-color: var(--hint);
                    opacity: 1;
                }

                .search-input-shell .inline-hint {
                    z-index: 1;
                    display: flex;
                    align-items: center;
                    white-space: nowrap;
                }

                .search-input-shell.has-clear {
                    --shell-input-padding-right: calc(var(--space-4) + 30px);
                }

                .search-input-shell .input-clear {
                    position: absolute;
                    top: 0;
                    bottom: 0;
                    right: var(--space-2);
                    z-index: 4;
                    width: 28px;
                    height: 28px;
                    min-width: 0;
                    min-height: 0;
                    margin-block: auto;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: 0;
                    background: var(--surface-hover);
                    box-shadow: none;
                    color: transparent;
                    display: none;
                    font-size: 0;
                    line-height: 0;
                    cursor: pointer;
                    transform: none;
                    transition: border-color .12s ease, background .12s ease;
                }

                .search-input-shell.has-clear .input-clear {
                    display: block;
                }

                .search-input-shell .input-clear[hidden] {
                    display: none !important;
                }

                .search-input-shell .input-clear::before,
                .search-input-shell .input-clear::after {
                    content: '';
                    position: absolute;
                    top: 50%;
                    left: 50%;
                    width: 12px;
                    height: 2px;
                    border-radius: 999px;
                    background: var(--text);
                    transform: translate(-50%, -50%) rotate(45deg);
                    transition: background .12s ease;
                }

                .search-input-shell .input-clear::after {
                    transform: translate(-50%, -50%) rotate(-45deg);
                }

                #hotstringsPanel.is-feature-disabled .search-input-shell input[type='search'],
                #hotstringsPanel.is-feature-disabled .search-input-shell input[type='text'] {
                    color: var(--text-secondary);
                    -webkit-text-fill-color: var(--text-secondary);
                    opacity: .72;
                }

                .search-input-shell .input-clear:hover,
                .search-input-shell .input-clear:focus {
                    border-color: var(--line-hover);
                    background: var(--surface-hover-strong);
                    outline: none;
                }

                .search-input-shell .input-clear:focus-visible {
                    box-shadow: var(--focus-ring);
                }

                .hotstring-global-search .search-input-shell,
                .hotstring-modal-category-search .search-input-shell,
                .hotkey-search .search-input-shell,
                .hotstring-search .search-input-shell,
                .hotstring-modal-search .search-input-shell,
                .text-file-search .search-input-shell,
                .transcript-list-search .search-input-shell {
                    grid-column: 1 / -1;
                }

        )"
    }
}
