; Dashboard WebView CSS: modal dialogs.
class DashboardAppCssModals {
    static Part() {
        return "
        (
                .confirm-modal,
                .category-modal,
                .hotstring-add-modal,
                .hotstring-modal,
                .text-file-modal {
                    position: relative;
                    box-sizing: border-box;
                    max-width: calc(100vw - 32px);
                    display: grid;
                    align-content: start;
                    gap: var(--modal-gap);
                    border: 1px solid rgba(48, 56, 68, .9);
                    border-radius: var(--radius-card);
                    padding-block: var(--modal-padding);
                    padding-inline: var(--modal-padding);
                    background: var(--surface-modal);
                    box-shadow: var(--modal-shadow);
                }

                .hotstring-add-modal > .modal-header,
                .category-modal > .modal-header,
                .text-file-modal > .modal-header {
                    position: sticky;
                    top: 0;
                    z-index: 2;
                    margin: 0;
                    padding: 0 0 var(--space-2);
                    width: 100%;
                    min-width: 0;
                    background: transparent;
                }

                .confirm-modal {
                    width: min(max-content, calc(100vw - 32px));
                    justify-items: stretch;
                }

                .confirm-modal .modal-header {
                    position: static;
                    z-index: auto;
                    gap: var(--space-3);
                    margin: 0;
                    padding: 0;
                    background: transparent;
                }

                .confirm-modal .modal-header h2 {
                    margin: 0;
                    font-size: var(--text-title);
                    line-height: var(--leading-title);
                    white-space: normal;
                    overflow: visible;
                    text-overflow: unset;
                }

                .confirm-modal .modal-header p {
                    margin: var(--space-1) 0 0;
                    font-size: var(--text-caption);
                    line-height: var(--leading-ui);
                    white-space: normal;
                    overflow: visible;
                    text-overflow: unset;
                }

                .confirm-modal .confirm-message {
                    box-sizing: border-box;
                    width: 100%;
                    max-width: 100%;
                    margin: 0;
                    padding: var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .42);
                    color: var(--text);
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--leading-ui);
                    display: flex;
                    align-items: center;
                    min-height: calc(2 * var(--space-3) + 1em);
                    white-space: normal;
                    overflow-wrap: anywhere;
                }

                .confirm-modal .confirm-actions {
                    gap: var(--space-2);
                    margin: 0;
                    padding: 0;
                }

                #confirmModal.is-danger .confirm-modal {
                    border-color: rgba(255, 102, 102, .42);
                    box-shadow: 0 22px 64px rgba(0, 0, 0, .48), inset 0 1px 0 rgba(255, 155, 155, .08);
                }

                #confirmModal.is-danger .confirm-modal .confirm-message {
                    border-color: rgba(255, 102, 102, .24);
                    background: rgba(255, 102, 102, .07);
                    color: var(--text);
                }

                .category-modal {
                    width: min(680px, calc(100vw - 32px));
                    max-height: calc(100vh - 32px);
                    overflow-y: auto;
                    scrollbar-gutter: stable;
                }

                .hotstring-add-modal {
                    width: min(720px, calc(100vw - 32px));
                    max-height: calc(100vh - var(--modal-backdrop-padding) * 2);
                    overflow-y: auto;
                }

                .hotstring-add-modal.name-collection-add-modal {
                    width: min(560px, calc(100vw - 32px));
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-form {
                    display: grid;
                    gap: var(--modal-gap);
                    padding: 0;
                    margin: 0;
                    width: 100%;
                    min-width: 0;
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-duplicate-warning {
                    margin: 0;
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-field {
                    gap: 0;
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-field > span:first-child {
                    position: absolute;
                    width: 1px;
                    height: 1px;
                    margin: -1px;
                    border: 0;
                    padding: 0;
                    overflow: hidden;
                    clip: rect(0, 0, 0, 0);
                    clip-path: inset(50%);
                    white-space: nowrap;
                    opacity: 0;
                    pointer-events: none;
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-field textarea {
                    width: 100%;
                    min-width: 0;
                    min-height: 168px;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--space-3);
                    background: var(--surface-input);
                    color: var(--text);
                    font: var(--control-font-size)/1.45 var(--font);
                    outline: none;
                    resize: vertical;
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-field textarea:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .name-collection-suggestions:not([hidden]) {
                    display: flex;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .hotstring-add-modal.name-collection-add-modal .name-collection-add-actions {
                    display: flex;
                    width: 100%;
                    justify-content: flex-end;
                    gap: var(--space-2);
                    flex-wrap: nowrap;
                }

                .hotstring-add-modal .hotstring-global-form {
                    --hotstring-add-input-width: minmax(0, 1fr);
                    --hotstring-add-category-width: minmax(0, 1fr);
                    --hotstring-add-form-width: 100%;
                    --select-arrow-padding: 42px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr);
                    gap: var(--modal-gap);
                    border: 0;
                    padding: 0;
                    background: transparent;
                }

                .hotstring-add-modal .hotstring-add-fields {
                    min-width: 0;
                    display: grid;
                    gap: var(--modal-gap);
                }

                .hotstring-add-modal .hotstring-add-fields-primary {
                    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) minmax(112px, 1fr);
                    gap: var(--modal-gap);
                    align-items: end;
                }

                .hotstring-add-modal .hotstring-global-category-field {
                    display: grid;
                    gap: var(--space-1);
                    grid-column: 3;
                    min-width: 0;
                }

                .hotstring-add-modal .hotstring-global-category-field > label {
                    color: var(--text-secondary);
                    font: 500 var(--text-caption)/var(--leading-secondary) var(--font);
                }

                .hotstring-add-modal .hotstring-add-fields-secondary {
                    grid-template-columns: minmax(0, 1fr);
                    gap: var(--modal-gap);
                }

                .category-form {
                    display: grid;
                    gap: var(--row-gap);
                }

                .category-form label {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotstring-global-form label.field-as-placeholder {
                    gap: 0;
                }

                .category-form input {
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding);
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                }

                .category-form input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .category-message {
                    min-height: 20px;
                    color: var(--muted);
                    font-size: 13px;
                }

                .category-message:empty {
                    display: none;
                }

                .category-message.is-error {
                    color: var(--danger-text);
                }

                .hotstring-add-modal .hotstring-result-card {
                    display: grid;
                    gap: var(--hotstring-preview-gap);
                    padding: var(--modal-inset-padding);
                    border: 1px solid rgba(96, 165, 250, .22);
                    border-radius: 10px;
                    background: linear-gradient(180deg, rgba(37, 99, 235, .08), rgba(12, 15, 20, .24));
                }

                .hotstring-add-modal .hotstring-result-card.is-preview-empty {
                    border-color: var(--line);
                    background: rgba(12, 15, 20, .28);
                }

                .hotstring-add-modal .hotstring-result-kicker {
                    margin: 0;
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-add-modal .hotstring-result-body {
                    display: flex;
                    flex-direction: column;
                    gap: var(--hotstring-preview-body-gap);
                    min-width: 0;
                }

                .hotstring-add-modal .hotstring-live-preview {
                    --hotstring-demo-line-count: 1;
                    --hotstring-preview-frame-height: calc(var(--hotstring-preview-line-height) * var(--hotstring-demo-line-count) + var(--hotstring-preview-line-gap) * max(0, var(--hotstring-demo-line-count) - 1));
                    display: block;
                    height: var(--hotstring-preview-frame-height);
                    min-height: var(--hotstring-preview-frame-height);
                    max-height: var(--hotstring-preview-frame-height);
                    padding: 0;
                    border: 0;
                    background: transparent;
                    overflow: hidden;
                }

                .hotstring-add-modal .hotstring-demo-line-inner {
                    flex-wrap: nowrap;
                }

                .hotstring-add-modal .hotstring-live-main {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--space-2);
                    flex-wrap: wrap;
                }

                .hotstring-add-modal .hotstring-live-trigger {
                    flex: 0 0 auto;
                    padding: 2px 8px;
                    border: 1px solid rgba(255, 255, 255, .1);
                    border-radius: 999px;
                    background: rgba(0, 0, 0, .18);
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.3;
                    white-space: nowrap;
                }

                .hotstring-add-modal .hotstring-live-preview.is-empty .hotstring-live-trigger {
                    display: none;
                }

                .hotstring-add-modal .hotstring-live-hint.is-placeholder {
                    opacity: .72;
                }

                .hotstring-add-modal .hotstring-live-hint[hidden] {
                    display: none;
                }

                .hotstring-add-modal .hotstring-live-empty {
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                }

                .hotstring-add-modal .hotstring-live-pair {
                    display: inline-flex;
                    align-items: baseline;
                    flex-wrap: wrap;
                    gap: 7px;
                    min-width: 0;
                    font: 600 16px/1.25 var(--font-mono);
                }

                .hotstring-add-modal .hotstring-live-from {
                    color: var(--text);
                    overflow-wrap: anywhere;
                }

                .hotstring-add-modal .hotstring-live-to {
                    color: #9bdcff;
                    overflow-wrap: anywhere;
                }

                .hotstring-add-modal .hotstring-live-arrow {
                    color: var(--muted);
                    font-size: 14px;
                    font-weight: 600;
                    line-height: 1;
                }

                .hotstring-add-modal .hotstring-live-meta {
                    display: none;
                }

                .hotstring-add-modal .hotstring-live-hint.is-sr-only,
                .hotstring-add-modal .hotstring-live-summary.is-sr-only {
                    position: absolute;
                    width: 1px;
                    height: 1px;
                    margin: -1px;
                    border: 0;
                    padding: 0;
                    overflow: hidden;
                    clip: rect(0, 0, 0, 0);
                    white-space: nowrap;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group--advanced > summary.hotstring-settings-group-label {
                    padding: var(--space-2);
                    margin: 0;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group--advanced[open] .hotstring-settings-group-list > .hotstring-option:first-child {
                    border-top: 1px solid rgba(255, 255, 255, .06);
                }

                .hotstring-add-modal .hotstring-options-panel--simple {
                    border: 1px solid var(--line);
                    border-radius: 10px;
                    background: rgba(12, 15, 20, .34);
                    overflow: hidden;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group-label {
                    padding: var(--modal-inset-padding) var(--modal-inset-padding) 0;
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group-value {
                    font-size: 13px;
                    font-weight: 600;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group--flat .hotstring-settings-group-list > .hotstring-option:first-child {
                    border-top: 0;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-option-hint {
                    display: block;
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                    font-weight: 400;
                }

                .hotstring-add-modal .hotstring-add-new-category-row {
                    grid-row: auto;
                    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
                }

                .hotstring-add-modal .hotstring-add-new-category-row.is-hidden {
                    display: none;
                }

                .hotstring-add-modal .hotstring-global-abbr-field,
                .hotstring-add-modal .hotstring-global-replacement-field {
                    position: relative;
                    gap: 0;
                }

                .hotstring-add-modal .hotstring-global-abbr-field > span:first-child,
                .hotstring-add-modal .hotstring-global-replacement-field > span:first-child {
                    position: absolute;
                    width: 1px;
                    height: 1px;
                    margin: -1px;
                    border: 0;
                    padding: 0;
                    overflow: hidden;
                    clip: rect(0, 0, 0, 0);
                    clip-path: inset(50%);
                    white-space: nowrap;
                    opacity: 0;
                    pointer-events: none;
                }

                .hotstring-add-modal .hotstring-global-abbr-field,
                .hotstring-add-modal .hotstring-global-replacement-field,
                .hotstring-add-modal .hotstring-global-category-field,
                .hotstring-add-modal .hotstring-global-options-field,
                .hotstring-add-modal .hotstring-global-new-category-name,
                .hotstring-add-modal .hotstring-global-new-category-description,
                .hotstring-add-modal .hotstring-duplicate-warning,
                .hotstring-add-modal .hotstring-global-actions {
                    grid-row: auto;
                }

                .hotstring-add-modal .hotstring-global-abbr-field {
                    grid-column: 1;
                }

                .hotstring-add-modal .hotstring-global-replacement-field {
                    grid-column: 2;
                }


                .hotstring-add-modal .hotstring-global-new-category-name {
                    grid-column: 1;
                }

                .hotstring-add-modal .hotstring-global-new-category-description {
                    grid-column: 2 / -1;
                }

                .hotstring-add-modal .hotstring-global-options-field {
                    grid-column: 1 / -1;
                    position: relative;
                }

                .hotstring-add-modal .hotstring-duplicate-warning {
                    grid-column: 1 / -1;
                }

                .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group-list,
                .hotstring-options-panel--list .hotstring-settings-group-list {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr);
                    gap: 0;
                }

                .hotstring-add-modal .hotstring-live-preview {
                    min-height: 36px;
                }

                .hotstring-add-modal .hotstring-global-category-field select,
                .hotstring-add-modal .hotstring-global-category-field .dashboard-select-button {
                    width: 100%;
                    max-width: none;
                }

                .hotstring-add-modal .hotstring-global-actions {
                    display: flex;
                    width: 100%;
                    justify-content: flex-end;
                    gap: var(--space-2);
                    flex-wrap: nowrap;
                }

                .hotstring-add-modal .hotstring-global-category-field select {
                    width: 100%;
                    max-width: none;
                }

                .hotstring-add-modal .hotstring-result-card {
                    width: 100%;
                    min-width: 0;
                }

                .hotstring-add-modal .hotstring-global-actions .primary-button,
                .hotstring-add-modal .hotstring-global-actions .secondary-button {
                    min-width: 104px;
                }

                .hotstring-add-modal .hotstring-duplicate-warning {
                    width: 100%;
                    min-width: 0;
                    max-width: 100%;
                    box-sizing: border-box;
                    display: grid;
                    gap: var(--space-2);
                    padding: var(--modal-inset-padding);
                    border: 1px solid rgba(217, 170, 54, .36);
                    border-radius: 10px;
                    background: linear-gradient(180deg, rgba(217, 170, 54, .12), rgba(217, 170, 54, .04));
                }

                .hotstring-add-modal .hotstring-duplicate-warning:empty,
                .hotstring-add-modal .hotstring-duplicate-warning[hidden] {
                    display: none;
                    margin: 0;
                    padding: 0;
                    border: 0;
                    min-height: 0;
                }

                .hotstring-add-modal .hotstring-duplicate-title {
                    margin: 0;
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 600;
                    line-height: 1.3;
                }

                .hotstring-add-modal .hotstring-duplicate-note {
                    margin: calc(var(--space-1) * -1) 0 0;
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                    overflow-wrap: anywhere;
                }

                .hotstring-add-modal .hotstring-duplicate-list {
                    display: grid;
                    gap: var(--space-2);
                    min-width: 0;
                    margin: 0 calc(var(--modal-inset-padding) * -1) calc(var(--modal-inset-padding) * -1);
                    padding: var(--modal-inset-padding);
                    border-top: 1px solid rgba(255, 255, 255, .06);
                }

                .hotstring-add-modal .hotstring-duplicate-row {
                    min-width: 0;
                    width: 100%;
                    box-sizing: border-box;
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--space-3);
                    min-height: var(--control-height);
                }

                .hotstring-add-modal .hotstring-duplicate-body {
                    flex: 1 1 auto;
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    color: var(--muted);
                    font: 500 13px/1.3 var(--font);
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-add-modal .hotstring-duplicate-pair {
                    display: inline-flex;
                    align-items: center;
                    gap: 6px;
                    min-width: 0;
                    max-width: 100%;
                    font: 600 14px/1.2 var(--font-mono);
                }

                .hotstring-add-modal .hotstring-duplicate-abbr {
                    color: var(--text);
                }

                .hotstring-add-modal .hotstring-duplicate-arrow {
                    color: var(--muted);
                    font-size: 14px;
                    font-weight: 600;
                    line-height: 1;
                }

                .hotstring-add-modal .hotstring-duplicate-replacement {
                    color: #9bdcff;
                }

                .hotstring-add-modal .hotstring-duplicate-meta {
                    color: var(--muted);
                    font: 500 11px/1.35 var(--font);
                }

                .hotstring-add-modal .hotstring-duplicate-actions {
                    flex: 0 0 auto;
                    display: inline-flex;
                    align-items: center;
                    justify-content: flex-end;
                    gap: var(--space-2);
                }

                .hotstring-add-modal .hotstring-duplicate-more {
                    min-width: 0;
                    padding: var(--space-2) 0 0;
                    border-top: 1px solid rgba(255, 255, 255, .06);
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                }

                @media (max-width: 760px) {
                    .hotstring-add-modal .hotstring-add-fields-primary,
                    .hotstring-add-modal .hotstring-add-new-category-row {
                        grid-template-columns: 1fr;
                    }

                    .hotstring-add-modal .hotstring-global-abbr-field,
                    .hotstring-add-modal .hotstring-global-replacement-field,
                    .hotstring-add-modal .hotstring-global-category-field,
                    .hotstring-add-modal .hotstring-global-new-category-name,
                    .hotstring-add-modal .hotstring-global-new-category-description {
                        grid-column: 1 / -1;
                    }

                    .hotstring-add-modal .hotstring-global-category-field select,
                    .hotstring-add-modal .hotstring-global-category-field .dashboard-select-button {
                        width: 100%;
                        max-width: 100%;
                    }

                    .hotstring-add-modal .hotstring-options-panel--simple .hotstring-settings-group-list {
                        grid-template-columns: 1fr;
                    }

                    .hotstring-add-modal .hotstring-global-actions {
                        justify-content: stretch;
                        flex-wrap: wrap;
                    }

                    .hotstring-add-modal .hotstring-duplicate-row {
                        flex-direction: column;
                        align-items: stretch;
                        gap: var(--space-2);
                    }

                    .hotstring-add-modal .hotstring-duplicate-body {
                        white-space: normal;
                    }

                    .hotstring-add-modal .hotstring-duplicate-actions {
                        justify-content: flex-start;
                        flex-wrap: wrap;
                    }
                }

                .category-actions {
                    display: flex;
                    justify-content: flex-end;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    padding-top: 2px;
                }

                .confirm-actions {
                    display: flex;
                    justify-content: flex-end;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .confirm-message {
                    color: var(--text);
                    font-size: var(--text-body);
                    line-height: var(--leading-body);
                    overflow-wrap: anywhere;
                }

                .confirm-message:empty {
                    display: none;
                }

                .confirm-actions .primary-button,
                .confirm-actions .secondary-button,
                .category-actions .primary-button,
                .category-actions .secondary-button {
                    min-width: 96px;
                    min-height: var(--control-height-sm);
                    padding: var(--control-padding-sm);
                }

                .hotstring-modal {
                    position: relative;
                    width: min(920px, calc(100vw - 32px));
                    min-width: min(720px, calc(100vw - 32px));
                    height: min(700px, calc(100vh - var(--modal-backdrop-padding) * 2));
                    display: grid;
                    grid-template-rows: auto auto minmax(0, 1fr);
                    grid-template-columns: minmax(0, 1fr);
                    align-content: start;
                    gap: var(--row-gap);
                    overflow: hidden;
                }

                .hotstring-modal:has(> .hotstring-form:not(.is-hidden)) {
                    grid-template-rows: auto auto auto minmax(4rem, 1fr);
                    overflow-y: auto;
                }

                .hotstring-modal > .hotstring-modal-header {
                    position: static;
                    top: auto;
                    z-index: auto;
                    grid-template-columns: minmax(0, 1fr) auto;
                    gap: var(--space-3);
                    margin: 0;
                    padding: 0;
                    overflow: visible;
                    background: transparent;
                }

                .hotstring-modal-search-row {
                    width: 100%;
                    min-width: 0;
                }

                .hotstring-modal-category-search {
                    width: 100%;
                    min-width: 0;
                }

                .hotstring-modal-category-search .search-input-shell {
                    width: 100%;
                    min-height: var(--search-height);
                    height: var(--search-height);
                }

                .hotstring-modal-category-search input[type='search'] {
                    width: 100%;
                    min-height: var(--search-height);
                    height: var(--search-height);
                }

                .hotstring-modal .modal-title-stack {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                    align-content: start;
                }

                .hotstring-modal .modal-title-stack > .modal-title-line {
                    align-items: center;
                }

                .hotstring-modal .modal-title-heading {
                    --modal-title-meta-separator-gap: 6px;
                    min-width: 0;
                    display: inline-flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: 0;
                }

                .hotstring-modal .modal-title-heading > h2.topic-title {
                    margin: 0;
                    display: inline-block;
                    font-size: 16px;
                    font-weight: 700;
                    line-height: 1.25;
                    letter-spacing: 0;
                }

                .hotstring-modal .modal-title-heading .modal-title-count {
                    flex: 0 0 auto;
                    color: var(--accent-text);
                    font-size: 12px;
                    font-weight: 600;
                    line-height: 1;
                    white-space: nowrap;
                }

                .hotstring-modal .modal-title-heading .modal-title-count::before {
                    margin: 0 var(--modal-title-meta-separator-gap);
                }

                .hotstring-modal .modal-title-heading .modal-title-count:empty {
                    display: none;
                }

                .hotstring-modal .modal-title-stack > .topic-description {
                    margin: 0;
                    display: block;
                    overflow: hidden;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-modal > .hotstring-modal-header .modal-header-actions .primary-button.is-hidden {
                    display: none;
                }

                .hotstring-modal > .hotstring-form.is-hidden {
                    display: none;
                }

                .hotstring-modal.name-collection-modal {
                    grid-template-rows: auto auto auto minmax(0, 1fr) auto;
                }

                .name-collection-modal .modal-title-stack > .topic-description {
                    white-space: normal;
                }

                .name-collection-personal {
                    display: flex;
                    align-items: center;
                    gap: var(--space-2);
                    color: var(--muted);
                }

                .name-collection-pages:not([hidden]) {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    flex: 0 0 auto;
                    gap: var(--space-2);
                    color: var(--muted);
                }

                .hotstring-modal.name-collection-modal > .hotstring-modal-search-row,
                .hotstring-modal.name-collection-modal > .name-collection-results {
                    width: 100%;
                    min-width: 0;
                    max-width: none;
                }

                .hotstring-modal.name-collection-modal > .name-collection-form.is-hidden {
                    display: none;
                }

                .hotstring-modal.name-collection-modal > .name-collection-results.is-hidden {
                    display: none;
                }

                .hotstring-modal.name-collection-modal > .name-collection-form:not(.is-hidden) {
                    margin: 0 var(--card-padding);
                }

                .hotstring-modal > .hotstring-category-results {
                    align-content: start;
                    min-height: 0;
                    max-height: none;
                    overflow-y: auto;
                }

                .hotstring-modal > .hotstring-category-results:has(.hotstring-category-result-row) {
                    max-height: none;
                }

                .text-file-modal {
                    position: relative;
                    width: min(920px, calc(100vw - 48px));
                    max-width: calc(100vw - 48px);
                    max-height: min(760px, calc(100vh - 32px));
                    display: grid;
                    grid-template-rows: auto auto minmax(0, 1fr);
                    gap: var(--row-gap);
                    overflow: hidden;
                    justify-self: center;
                    align-self: center;
                }

                .text-file-modal--review {
                    width: min(880px, calc(100vw - 48px));
                    gap: var(--space-3);
                    grid-template-rows: auto auto minmax(0, 1fr);
                    border: 1px solid var(--line);
                    box-shadow: var(--card-shadow);
                }

                .text-file-modal--subtitle {
                    width: min(920px, calc(100vw - 48px));
                    gap: var(--space-3);
                    grid-template-rows: auto auto minmax(0, 1fr);
                    border: 1px solid var(--line);
                    box-shadow: var(--card-shadow);
                }

                .text-file-modal--subtitle > .modal-header .modal-header-hint.is-hidden,
                .text-file-modal--review > .modal-header .modal-header-hint.is-hidden,
                .text-file-modal--subtitle > .text-file-path:empty,
                .text-file-modal--review > .text-file-path:empty,
                .text-file-path:empty {
                    display: none;
                }

                .text-file-modal--subtitle > .modal-header,
                .text-file-modal--review > .modal-header {
                    padding-bottom: 0;
                }

                .text-file-modal--review > .text-file-toolbar .text-file-search-button {
                    display: none;
                }

                .text-file-modal--subtitle > .text-file-toolbar .text-file-search-count,
                .text-file-modal--review > .text-file-toolbar .text-file-search-count {
                    min-width: 0;
                    padding: 0 var(--space-2);
                    border-radius: var(--radius-pill);
                    background: var(--surface-overlay);
                    color: var(--accent);
                    font-weight: 600;
                    line-height: var(--control-height);
                }

                .text-file-modal--subtitle > .text-file-content,
                .text-file-modal--review > .text-file-content {
                    min-height: 360px;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--panel);
                    box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.03);
                }

                .text-file-modal--review > .text-file-table-wrap {
                    min-height: 280px;
                    background: var(--panel);
                    box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.03);
                }

                .text-file-modal--review .text-file-table th {
                    background: var(--panel);
                }

                .text-file-modal--review .text-file-table-group {
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                }

                .text-file-modal--review .text-file-table-group-count {
                    border-radius: var(--radius-pill);
                    background: var(--surface-overlay);
                    color: var(--accent);
                    font-weight: 600;
                    padding: 0 8px;
                    line-height: 1.6;
                }

                .text-file-path {
                    min-width: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding);
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 12px;
                    overflow-wrap: anywhere;
                }

                .text-file-toolbar {
                    display: flex;
                    flex-wrap: nowrap;
                    align-items: center;
                    gap: var(--space-2);
                    min-width: 0;
                    width: 100%;
                }

                .text-file-job-actions {
                    display: flex;
                    flex-wrap: wrap;
                    align-items: center;
                    gap: var(--space-2);
                    flex: 0 0 auto;
                    min-width: 0;
                }

                .text-file-job-actions.is-hidden {
                    display: none;
                }

                .text-file-search-field {
                    display: block;
                    flex: 1 1 16rem;
                    min-width: 16rem;
                    max-width: none;
                    margin: 0;
                    opacity: 1;
                    visibility: visible;
                }

                .text-file-search-input {
                    display: block;
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    max-width: none;
                    height: var(--control-height);
                    min-height: var(--control-height);
                    margin: 0;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: 0 var(--control-pad-inline);
                    background: var(--surface-input);
                    color: var(--text);
                    -webkit-text-fill-color: var(--text);
                    caret-color: var(--text);
                    font: var(--text-body)/var(--control-text-line) var(--font);
                    font-weight: var(--font-weight-semibold);
                    outline: none;
                    appearance: none;
                    -webkit-appearance: none;
                    opacity: 1;
                    visibility: visible;
                }

                .text-file-search-input::placeholder {
                    color: var(--muted);
                    -webkit-text-fill-color: var(--muted);
                    opacity: 1;
                }

                .text-file-search-input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .text-file-search-actions {
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    flex: 0 0 auto;
                    flex-wrap: nowrap;
                    gap: var(--space-2);
                    min-width: 0;
                }

                .text-file-modal--review.is-empty-review > .text-file-toolbar .text-file-search-field,
                .text-file-modal--review.is-empty-review > .text-file-toolbar .text-file-search-actions {
                    display: none;
                }

                .text-file-modal--review > .text-file-toolbar .text-file-search-button {
                    display: none;
                }

                .text-file-search-count {
                    min-width: 68px;
                    color: var(--muted);
                    font-size: 12px;
                    text-align: right;
                }

                .text-file-modal--subtitle > .text-file-toolbar .text-file-search-count,
                .text-file-modal--review > .text-file-toolbar .text-file-search-count {
                    min-width: 0;
                    padding: 0 var(--space-2);
                    border-radius: var(--radius-pill);
                    background: var(--surface-overlay);
                    color: var(--accent);
                    font-weight: 600;
                    line-height: var(--control-height);
                }

                .text-file-search-button {
                    min-width: 74px;
                }

                .text-file-content {
                    min-height: 220px;
                    min-width: 0;
                    margin: 0;
                    overflow: auto;
                    scrollbar-gutter: stable;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: var(--toolbar-padding);
                    background: var(--surface-input);
                    color: var(--text);
                    font: 13px/1.55 'Cascadia Mono', Consolas, monospace;
                    white-space: pre-wrap;
                    overflow-wrap: anywhere;
                }

                .text-file-content.is-hidden {
                    display: none;
                }

                .text-file-table-wrap {
                    min-height: 220px;
                    min-width: 0;
                    overflow: auto;
                    scrollbar-gutter: stable;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--surface-input);
                }

                .text-file-table-wrap.is-hidden {
                    display: none;
                }

                .text-file-table {
                    width: 100%;
                    border-collapse: collapse;
                    table-layout: fixed;
                    font-size: 13px;
                    line-height: 1.45;
                }

                .text-file-table th,
                .text-file-table td {
                    border-bottom: 1px solid var(--table-line);
                    padding: var(--table-cell-padding);
                    text-align: left;
                    vertical-align: top;
                    overflow-wrap: anywhere;
                }

                .text-file-table th {
                    position: sticky;
                    top: 0;
                    z-index: 1;
                    background: var(--surface-modal);
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 600;
                }

                .text-file-table th:nth-child(1),
                .text-file-table td:nth-child(1) {
                    width: 70%;
                }

                .text-file-table th:nth-child(2),
                .text-file-table td:nth-child(2) {
                    width: 30%;
                }

                .text-file-table td:nth-child(2) {
                    color: var(--accent);
                    font-weight: 600;
                }

                .text-file-table--diff th:nth-child(1),
                .text-file-table--diff td:nth-child(1) {
                    width: clamp(7.75rem, 24%, 13rem);
                    color: var(--muted);
                    font-variant-numeric: tabular-nums;
                }

                .text-file-table--diff th:nth-child(2),
                .text-file-table--diff td:nth-child(2) {
                    width: auto;
                    color: var(--text);
                    font-weight: 400;
                }

                .text-file-table--diff td:nth-child(3) {
                    color: var(--accent);
                    font-weight: 600;
                }

                .text-file-table-group-row td {
                    padding: 0;
                    background: var(--surface-modal);
                }

                .text-file-table-group {
                    width: 100%;
                    min-width: 0;
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-2);
                    border: 0;
                    padding: var(--table-cell-padding);
                    background: transparent;
                    color: var(--text);
                    font: inherit;
                    font-weight: 700;
                    text-align: left;
                    cursor: pointer;
                }

                .text-file-table-group:hover,
                .text-file-table-group:focus {
                    background: var(--surface-hover);
                    outline: none;
                }

                .text-file-table-group-arrow,
                .text-file-table-group-count {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    color: var(--muted);
                    line-height: 1;
                }

                .text-file-table-group-arrow {
                    position: relative;
                    width: 18px;
                    height: 18px;
                    color: transparent;
                    font-size: 0;
                    line-height: 0;
                }

                .text-file-table-group-arrow::before {
                    content: '';
                    position: absolute;
                    left: 50%;
                    top: 50%;
                    width: 7px;
                    height: 7px;
                    border-right: 2px solid var(--muted);
                    border-bottom: 2px solid var(--muted);
                    transform: translate(-62%, -50%) rotate(-45deg);
                }

                .text-file-table-group[aria-expanded='true'] .text-file-table-group-arrow::before {
                    transform: translate(-50%, -62%) rotate(45deg);
                }

                .text-file-table-group-count {
                    font-size: 12px;
                    font-weight: 600;
                }

                .text-file-table-empty {
                    padding: var(--empty-padding);
                    color: var(--muted);
                }

                .text-file-content.is-empty {
                    color: var(--muted);
                }

                .text-file-match {
                    display: inline;
                    border-radius: 3px;
                    padding: 0 2px;
                    background: rgba(114, 224, 106, .55);
                    color: var(--text);
                    box-decoration-break: clone;
                    -webkit-box-decoration-break: clone;
                }

                .text-file-match[data-seek-seconds] {
                    cursor: pointer;
                }

                .text-file-match[data-seek-seconds]:hover {
                    background: rgba(114, 224, 106, .75);
                }

                .text-file-timecode {
                    display: inline;
                    margin: 0;
                    padding: 0;
                    border: 0;
                    border-radius: 0;
                    background: transparent;
                    color: var(--accent);
                    font: inherit;
                    line-height: inherit;
                    cursor: pointer;
                    text-decoration: underline;
                    text-underline-offset: 2px;
                }

                .text-file-timecode:hover,
                .text-file-timecode:focus-visible {
                    color: var(--accent-text, var(--accent));
                    text-decoration-color: currentColor;
                }

                .text-file-ellipsis {
                    color: var(--muted);
                }

                .modal-header {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) var(--icon-button-size);
                    align-items: start;
                    gap: var(--space-3);
                }

                .modal-header > div {
                    min-width: 0;
                }

                .modal-title-block {
                    min-width: 0;
                }

                .modal-title-row {
                    min-width: 0;
                    max-width: 100%;
                }

                .modal-title-row h2 {
                    min-width: 0;
                    margin: 0;
                    font-size: clamp(18px, 1.35vw, 22px);
                    line-height: 1;
                    letter-spacing: 0;
                    overflow-wrap: anywhere;
                }

                .modal-header .modal-title-block h2 {
                    margin-bottom: 0;
                }

                .modal-header-hint {
                    margin: var(--space-1) 0 0;
                    color: var(--muted);
                    font-size: var(--text-body-secondary);
                    font-weight: var(--font-weight-normal);
                    line-height: var(--leading-secondary);
                    overflow-wrap: anywhere;
                }

                .icon-button {
                    position: relative;
                    justify-self: end;
                    align-self: start;
                    flex: 0 0 auto;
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
                    margin: 0;
                    background: var(--surface-hover);
                    color: transparent;
                    font-size: 0;
                    line-height: 0;
                    cursor: pointer;
                    transition: border-color .12s ease, background .12s ease, opacity .12s ease;
                }

                .icon-button::before,
                .icon-button::after {
                    content: '';
                    position: absolute;
                    left: 50%;
                    top: 50%;
                    width: var(--icon-glyph-size);
                    height: 2px;
                    border-radius: 999px;
                    background: var(--text);
                    transform-origin: center;
                    transition: background .12s ease;
                }

                .icon-button::before {
                    transform: translate(-50%, -50%) rotate(45deg);
                }

                .icon-button::after {
                    transform: translate(-50%, -50%) rotate(-45deg);
                }

                .icon-button:hover,
                .icon-button:focus {
                    border-color: var(--line-hover);
                    background: var(--surface-hover-strong);
                    outline: none;
                }

                .icon-button:hover::before,
                .icon-button:hover::after,
                .icon-button:focus::before,
                .icon-button:focus::after {
                    background: var(--text);
                }

                .hotstring-toolbar {
                    display: grid;
                    grid-template-columns: minmax(260px, 1fr) auto;
                    align-items: center;
                    gap: var(--section-gap);
                    min-width: 0;
                }

                .hotstring-search,
                .hotstring-form label {
                    display: grid;
                    gap: var(--field-gap);
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotstring-search {
                    flex: 1 1 auto;
                    min-width: 0;
                }

                .hotstring-search.field-as-placeholder,
                .text-file-search.field-as-placeholder {
                    gap: 0;
                }

                .hotstring-search input,
                .hotstring-form input,
                .hotstring-form select {
                    width: 100%;
                    min-width: 0;
                    max-width: 100%;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding);
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                }

                .hotstring-global-form select:not([data-dashboard-select-skip]),
                .hotstring-conflict-entry select:not([data-dashboard-select-skip]),
                .hotstring-form select:not([data-dashboard-select-skip]) {
                    appearance: none;
                    -webkit-appearance: none;
                    padding-right: var(--select-arrow-padding);
                    overflow: hidden;
                    text-overflow: ellipsis;
                    background: var(--surface-input);
                }

                .hotstring-mode-help {
                    min-height: 0;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                }

                .hotstring-mode-help:empty {
                    display: none;
                }

                .hotstring-add-modal .hotstring-global-abbr-field .search-input-shell,
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell,
                .hotstring-form label:nth-of-type(1) .search-input-shell,
                .hotstring-form label:nth-of-type(2) .search-input-shell {
                    height: var(--control-height);
                    width: 100%;
                    --shell-text-line-height: var(--control-height);
                    --shell-input-padding-right: calc(var(--space-4) + 30px);
                }

                .hotstring-add-modal .hotstring-global-abbr-field .search-input-shell .inline-hint,
                .hotstring-add-modal .hotstring-global-abbr-field .search-input-shell input[type='text'],
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell .inline-hint,
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell input[type='text'],
                .hotstring-form label:nth-of-type(1) .search-input-shell .inline-hint,
                .hotstring-form label:nth-of-type(1) .search-input-shell input[type='text'],
                .hotstring-form label:nth-of-type(2) .search-input-shell .inline-hint,
                .hotstring-form label:nth-of-type(2) .search-input-shell input[type='text'] {
                    font-size: 14px;
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--control-height);
                    padding-block: 0;
                }

                .hotstring-add-modal .hotstring-global-abbr-field .search-input-shell.has-clear,
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell.has-clear,
                .hotstring-form label:nth-of-type(1) .search-input-shell.has-clear,
                .hotstring-form label:nth-of-type(2) .search-input-shell.has-clear,
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell.has-inline-suggestion.has-clear,
                .hotstring-form label:nth-of-type(2) .search-input-shell.has-inline-suggestion.has-clear {
                    --shell-input-padding-right: calc(var(--space-4) + 30px);
                }

                .hotstring-add-modal .hotstring-global-abbr-field .search-input-shell input[type='text']:focus,
                .hotstring-add-modal .hotstring-global-replacement-field .search-input-shell input[type='text']:focus,
                .hotstring-form label:nth-of-type(1) .search-input-shell input[type='text']:focus,
                .hotstring-form label:nth-of-type(2) .search-input-shell input[type='text']:focus {
                    border-color: transparent;
                    box-shadow: none;
                }

                .hotstring-search .search-input-shell,
                .hotstring-modal-search .search-input-shell,
                .hotstring-modal-category-search .search-input-shell,
                .text-file-search .search-input-shell {
                    height: var(--search-height);
                }

                .hotstring-search .search-input-shell,
                .hotstring-modal-search .search-input-shell,
                .hotstring-modal-category-search .search-input-shell,
                .text-file-search .search-input-shell {
                    --shell-text-line-height: var(--search-height);
                }

                .hotstring-search .search-input-shell .inline-hint,
                .hotstring-search .search-input-shell input[type='search'],
                .hotstring-modal-search .search-input-shell .inline-hint,
                .hotstring-modal-search .search-input-shell input[type='search'],
                .hotstring-modal-category-search .search-input-shell .inline-hint,
                .hotstring-modal-category-search .search-input-shell input[type='search'],
                .text-file-search .search-input-shell .inline-hint,
                .text-file-search .search-input-shell input[type='search'] {
                    font-size: 14px;
                    font-weight: var(--font-weight-semibold);
                    line-height: var(--control-height);
                    padding-block: 0;
                }

                .hotstring-search input:focus,
                .hotstring-form input:focus,
                .hotstring-form select:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .hotstring-search .search-input-shell input[type='search']:focus,
                .text-file-search .search-input-shell input[type='search']:focus {
                    border-color: transparent;
                    box-shadow: none;
                }

                .hotstring-form {
                    display: grid;
                    grid-template-columns: repeat(12, minmax(0, 1fr));
                    align-items: end;
                    gap: var(--row-gap);
                    min-width: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: var(--toolbar-padding);
                    background: rgba(15, 18, 23, .72);
                }

                .hotstring-form label {
                    min-width: 0;
                }

                .hotstring-form label:nth-of-type(1) {
                    grid-column: 1 / span 6;
                }

                .hotstring-form label:nth-of-type(2) {
                    grid-column: 7 / span 6;
                }

                .hotstring-form-options-field {
                    grid-column: 1 / -1;
                }

                .hotstring-form.is-hidden {
                    display: none;
                }

                .hotstring-form-actions {
                    grid-column: 1 / -1;
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    min-width: 0;
                }

                .hotstring-message {
                    min-height: 20px;
                    color: var(--muted);
                    font-size: 13px;
                }

                .hotstring-message.is-error {
                    color: var(--danger-text);
                }

                .hotstring-message:empty {
                    display: none;
                }

                .hotstring-empty {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    border: 1px dashed var(--line-control);
                    border-radius: var(--radius-card);
                    padding: var(--empty-padding);
                    color: var(--muted);
                    text-align: center;
                }

                .hotstring-search-empty {
                    grid-column: 1 / -1;
                }

        )"
    }
}
