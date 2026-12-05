; Dashboard WebView CSS: participant names panel.
class DashboardAppCssNames {
    static Part() {
        return "
        (
                #namesPanel,
                .name-collection-modal,
                .name-collection-results {
                    --names-dictionary-result-grid: minmax(0, 1fr) var(--hotstring-actions-content-width);
                }

                #namesPanel {
                    --names-columns: 3;
                    --names-grid-gap: var(--space-3);
                    --names-card-padding: var(--space-3);
                    --names-row-block-size: calc(var(--control-height) + var(--names-card-padding) * 2);
                }

                .names-history {
                    padding: var(--space-3);
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-card);
                    background: var(--panel-2);
                }

                .names-history summary {
                    cursor: pointer;
                    font-weight: 600;
                }

                .names-history-list {
                    margin-top: var(--space-3);
                    display: grid;
                    gap: var(--space-3);
                }

                .names-history-row {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    padding-top: var(--space-3);
                    border-top: 1px solid var(--line-control);
                }

                .names-history-row strong {
                    display: block;
                    overflow-wrap: anywhere;
                }

                .names-history-row time {
                    color: var(--muted);
                    font-variant-numeric: tabular-nums;
                }

                .names-history-caption {
                    display: block;
                    color: var(--muted);
                    overflow-wrap: anywhere;
                }

                .names-history-actions {
                    display: flex;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                #namesPanel.is-feature-disabled .feature-state {
                    color: var(--danger-text);
                }

                #namesPanel.is-feature-disabled .feature-toggle:not(:checked) + .feature-switch-track {
                    border-color: rgba(255, 102, 102, .55);
                    background: rgba(255, 102, 102, .14);
                }

                #namesPanel.is-feature-disabled .feature-toggle:not(:checked) + .feature-switch-track .feature-switch-thumb {
                    background: var(--danger-text);
                }

                #namesPanel.is-feature-disabled .feature-control {
                    border-color: rgba(255, 102, 102, .55);
                }

                #namesPanel.is-feature-disabled .feature-control:hover {
                    border-color: rgba(255, 102, 102, .72);
                }

                #namesPanel.is-feature-disabled .feature-control:focus-within {
                    border-color: rgba(255, 102, 102, .55);
                    box-shadow: 0 0 0 3px rgba(255, 102, 102, .14);
                }

                #namesPanel.is-feature-disabled .feature-control,
                #namesPanel.is-feature-disabled .feature-control * {
                    cursor: pointer;
                }

                #namesPanel.is-feature-disabled .respondent-workflow,
                #namesPanel.is-feature-disabled .names-dashboard,
                #namesPanel.is-feature-disabled .page-actions > :not(.feature-control),
                #namesPanel.is-feature-disabled .page-heading > p {
                    cursor: not-allowed;
                    opacity: var(--feature-disabled-opacity);
                    filter: saturate(var(--feature-disabled-saturate));
                }

                #namesPanel.is-feature-disabled .respondent-workflow *,
                #namesPanel.is-feature-disabled .names-dashboard *,
                #namesPanel.is-feature-disabled .page-actions > :not(.feature-control) * {
                    cursor: not-allowed;
                }

                #namesPanel.is-feature-disabled .page-title-row,
                #namesPanel.is-feature-disabled .page-title-row * {
                    cursor: default;
                }

                #namesPanel.is-feature-disabled .page-title-row .section-message.settings-message:not(:empty) {
                    opacity: 1;
                    filter: none;
                    cursor: default;
                }

                #namesPanel.is-feature-disabled .page-actions > .primary-button:disabled {
                    opacity: .45;
                    filter: none;
                    cursor: not-allowed;
                    border-color: var(--line-control);
                    background: var(--panel-2);
                    color: var(--muted);
                    box-shadow: none;
                }

                #namesPanel.is-feature-disabled .search-input-shell {
                    opacity: 1;
                    filter: none;
                }

                #namesPanel .page-actions > button {
                    white-space: nowrap;
                    flex-shrink: 0;
                }

                #namesPanel .respondent-workflow > .names-reset-all {
                    justify-self: end;
                    max-width: 100%;
                    min-width: 0;
                    background: var(--surface-input);
                }

                .respondent-workflow {
                    display: grid;
                    gap: var(--section-gap);
                }

                .names-dashboard {
                    margin-bottom: 0;
                }

                .names-collection-search {
                    min-width: 0;
                    width: 100%;
                }

                .name-dictionary-results-header,
                .name-dictionary-result-row {
                    grid-template-columns: var(--names-dictionary-result-grid);
                }

                .name-dictionary-results-header > :last-child {
                    text-align: right;
                }

                .name-dictionary-results-header > :last-child,
                .name-dictionary-result-row .hotstring-result-actions {
                    justify-self: end;
                }

                .name-dictionary-result-row.is-hidden {
                    display: none;
                }

                .name-collection-add-form,
                .name-collection-form {
                    display: grid;
                    gap: var(--space-3);
                }

                .name-collection-add-modal .name-duplicate-row {
                    grid-template-columns: minmax(0, 1fr);
                }

                .name-collection-add-field,
                .name-collection-form-field {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                }

                .name-collection-form-field input {
                    width: 100%;
                    min-width: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--space-2) var(--space-3);
                    background: var(--surface-input);
                    color: var(--text);
                    font: var(--control-font-size)/1.45 var(--font);
                    outline: none;
                }

                .name-collection-form-actions {
                    display: flex;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .name-dictionary-result-row.is-editing {
                    border-color: var(--accent-border-soft);
                    box-shadow: var(--focus-ring);
                }

                .name-dictionary-result-row .hotstring-result-abbr {
                    min-width: 0;
                }

                .name-dictionary-result-row:not(.is-editing) > .hotstring-result-abbr {
                    display: block;
                    line-height: var(--control-text-line-sm);
                }

                .name-dictionary-result-row .name-result-edit-input {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    min-height: var(--control-height-sm);
                    height: var(--control-height-sm);
                    border: 1px solid var(--accent);
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-3);
                    background: var(--surface-input);
                    color: var(--text);
                    font: var(--control-font-size)/1.25 var(--font);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .name-dictionary-result-row .hotstring-result-actions .name-result-save.primary-button {
                    border-color: var(--accent-border-soft);
                    background: linear-gradient(180deg, rgba(114, 224, 106, .18), rgba(114, 224, 106, .08));
                    color: var(--text);
                }

                .name-dictionary-result-row .hotstring-result-actions .name-result-save.primary-button:hover,
                .name-dictionary-result-row .hotstring-result-actions .name-result-save.primary-button:focus-visible {
                    border-color: var(--accent);
                    background: linear-gradient(180deg, rgba(114, 224, 106, .22), rgba(114, 224, 106, .11));
                    color: var(--text);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .name-dictionary-result-row .hotstring-result-actions .name-result-cancel.danger-button {
                    border-color: var(--danger-border);
                    color: var(--danger-text);
                }

                .name-dictionary-result-row .hotstring-result-actions .name-result-cancel.danger-button:hover,
                .name-dictionary-result-row .hotstring-result-actions .name-result-cancel.danger-button:focus-visible {
                    border-color: var(--danger);
                    background: var(--danger-soft);
                    color: var(--danger-text);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .name-collection-results:has(.name-dictionary-result-row) {
                    width: 100%;
                    max-width: none;
                    max-height: min(54vh, 520px);
                    overflow-y: auto;
                    overflow-x: hidden;
                    scrollbar-gutter: auto;
                    padding-right: 0;
                }

                .name-collection-results > :is(.name-dictionary-results-header, .name-dictionary-result-row, .hotstring-global-results-header, .hotstring-result-row, .hotstring-empty, .hotstring-results-title) {
                    width: 100%;
                    max-width: none;
                    box-sizing: border-box;
                }

                .names-action {
                    min-width: 0;
                }

                .respondent-list {
                    display: grid;
                    grid-template-columns: repeat(var(--names-columns), minmax(0, 1fr));
                    gap: var(--names-grid-gap);
                    align-items: stretch;
                    margin: 0;
                }

                .respondent-row {
                    min-width: 0;
                    min-height: var(--names-row-block-size);
                    display: grid;
                    align-content: center;
                    padding: var(--names-card-padding);
                }

                .respondent-row:focus-within {
                    outline: none;
                    border-color: var(--accent-border-soft);
                    box-shadow: var(--focus-ring);
                }

                .respondent-row.is-custom {
                    border-color: var(--accent-border);
                    background: var(--accent-card-bg-soft);
                }

                .respondent-row.is-dirty {
                    border-color: var(--warning-border);
                    background:
                        linear-gradient(180deg, var(--warning-soft), rgba(255, 205, 86, .012)),
                        var(--panel);
                }

                .respondent-field {
                    min-width: 0;
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-2);
                }

                .respondent-hotkey {
                    box-sizing: border-box;
                    min-height: var(--control-height);
                    height: var(--control-height);
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    flex: 0 0 auto;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    background: var(--panel-2);
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1;
                    white-space: nowrap;
                    cursor: default;
                    pointer-events: none;
                }

                .respondent-hotkey kbd {
                    border: none;
                    background: transparent;
                    padding: 0;
                    min-width: 0;
                    width: auto;
                    height: auto;
                    color: inherit;
                    font-size: inherit;
                    font-weight: inherit;
                }

                .respondent-input {
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-3);
                    background: var(--surface-input);
                    color: var(--text);
                    font-size: var(--control-font-size);
                    outline: none;
                    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .025);
                }

                .respondent-input:hover {
                    border-color: var(--line-hover);
                }

                .respondent-input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .respondent-reset {
                    min-width: 74px;
                    height: var(--control-height);
                    align-self: center;
                    padding-inline: var(--space-2);
                    font-size: var(--text-caption);
                }

                .respondent-reset:disabled {
                    display: none;
                }

        )"
    }
}
