; Dashboard WebView CSS: responsive breakpoints.
class DashboardAppCssResponsive {
    static Part() {
        return "
        (
                @media (max-width: 1320px) {
                    #namesPanel {
                        --names-columns: 3;
                    }
                }

                @media (max-width: 1040px) {
                    #namesPanel {
                        --names-columns: 2;
                    }
                }

                @media (max-width: 1180px) {
                    :root {
                        --brand-mark-size: 36px;
                    }

                    .app {
                        grid-template-columns: clamp(240px, 22vw, 300px) minmax(0, 1fr);
                    }

                    .sidebar {
                        padding: var(--sidebar-pad-y) var(--sidebar-pad-x);
                    }

                    .brand {
                        gap: var(--space-2);
                        margin-bottom: var(--section-gap);
                    }

                    .brand-mark {
                        width: var(--brand-mark-size);
                        height: var(--brand-mark-size);
                        font-size: var(--text-page-title);
                    }

                    .tabs {
                        gap: var(--space-2);
                    }

                    .tab,
                    .nav-extras-toggle {
                        min-height: 36px;
                        padding-block: var(--sidebar-tab-pad-y);
                        padding-inline: var(--sidebar-tab-pad-x);
                        gap: var(--space-2);
                    }

                    .content {
                        padding-bottom: var(--space-6);
                    }

                    .hotstring-conflict-entry-header {
                        display: none;
                    }

                    .hotstring-conflict-entry {
                        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
                        align-items: start;
                    }

                    .hotstring-conflict-field-label {
                        display: block;
                    }

                    .hotstring-conflict-entry-actions {
                        grid-column: 1 / -1;
                        justify-content: start;
                    }

                    .hotstring-conflict-group-summary {
                        grid-template-columns: minmax(84px, .24fr) minmax(0, 1fr) minmax(96px, auto) 32px;
                        gap: var(--space-2);
                        padding: var(--space-3);
                    }

                    .hotstring-global-results-header:not(.name-dictionary-results-header),
                    .hotstring-result-row:not(.name-dictionary-result-row),
                    .hotstring-category-results-header,
                    .hotstring-category-result-row {
                        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) minmax(0, 1fr) minmax(0, 1fr) minmax(160px, max-content);
                        gap: var(--space-2);
                    }

                    .hotstring-category-results-header,
                    .hotstring-category-result-row {
                        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) minmax(0, 1fr) minmax(160px, max-content);
                    }

                    .hotstring-result-trailing {
                        display: contents;
                    }

                    .dependency-row,
                    .media-tool-row,
                    .media-status-row,
                    .settings-row--control,
                    .settings-row--job,
                    .hotkey-row {
                        grid-template-columns: 1fr;
                    }

                    .dependency-actions,
                    .media-status-actions,
                    .setting-folder-wrap,
                    .setting-number-wrap,
                    .hotkey-controls {
                        justify-self: start;
                        justify-content: start;
                    }

                    .transcript-filler-form,
                    .transcript-filler-item,
                    .transcript-autocorrect-form,
                    .transcript-autocorrect-item {
                        grid-template-columns: 1fr;
                    }

                    .transcript-filler-item .secondary-button,
                    .transcript-autocorrect-item .secondary-button {
                        justify-self: start;
                    }

                    .transcript-autocorrect-matrix-head {
                        display: none;
                    }

                    .transcript-autocorrect-matrix-row {
                        grid-template-columns: minmax(0, 1fr) var(--matrix-replacement-width);
                        grid-template-areas:
                            "variants correct"
                            "settings settings";
                    }

                    .transcript-autocorrect-matrix-cell-label {
                        display: block;
                    }

                    .transcript-regex-help-patterns {
                        grid-template-columns: 1fr;
                    }

                    .transcript-regex-help-example {
                        grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr);
                        grid-template-areas:
                            "title title title"
                            "find arrow replace";
                    }

                    .transcript-regex-help-example-title {
                        grid-area: title;
                    }

                    .transcript-regex-help-example > .transcript-regex-help-field:first-of-type {
                        grid-area: find;
                    }

                    .transcript-regex-help-arrow {
                        grid-area: arrow;
                    }

                    .transcript-regex-help-example > .transcript-regex-help-field:last-of-type {
                        grid-area: replace;
                    }

                }

                @media (max-width: 860px) {
                    :root {
                        --modal-padding: var(--space-3);
                    }

                    .hotstring-toolbar,
                    .text-file-toolbar {
                        display: flex;
                        flex-wrap: wrap;
                        align-items: center;
                    }

                    .page-actions {
                        justify-content: start;
                    }

                    .hotstring-modal,
                    .confirm-modal,
                    .category-modal,
                    .hotstring-add-modal,
                    .text-file-modal {
                        width: 100%;
                        min-width: 0;
                        max-width: calc(100vw - 32px);
                    }

                    .confirm-modal .confirm-message {
                        width: auto;
                        white-space: normal;
                        overflow-wrap: anywhere;
                    }

                    .hotstring-category-result-row,
                    .hotstring-conflict-entry,
                    .hotstring-category-results-header,
                    .hotstring-conflict-entry-header,
                    .archive-row,
                    .hotkey-row {
                        grid-template-columns: 1fr;
                    }

                    .hotstring-category-results-header,
                    .hotstring-conflict-entry-header {
                        display: none;
                    }

                    .hotstring-category-results .hotstring-category-result-row {
                        grid-template-columns: minmax(0, 1fr) auto;
                        gap: var(--space-1) var(--space-3);
                    }

                    .hotstring-category-result-row :is(.hotstring-result-abbr, .hotstring-result-replacement, .hotstring-result-mode) {
                        grid-column: 1;
                        min-height: 0;
                        justify-content: start;
                        text-align: start;
                        line-height: var(--leading-ui);
                    }

                    .hotstring-category-result-row .hotstring-result-replacement {
                        white-space: normal;
                        overflow-wrap: anywhere;
                    }

                    .hotstring-category-result-row .hotstring-result-actions {
                        grid-column: 2;
                        grid-row: 1 / span 3;
                        width: auto;
                    }

                    .hotstring-form {
                        grid-template-columns: 1fr;
                    }

                    .hotstring-conflict-field-label {
                        display: block;
                    }

                    .hotstring-form label:nth-of-type(1),
                    .hotstring-form label:nth-of-type(2),
                    .hotstring-form label:nth-of-type(3),
                    .hotstring-form-actions {
                        grid-column: 1 / -1;
                    }

                    .hotstring-actions,
                    .hotstring-global-actions,
                    .hotstring-form-actions,
                    .category-actions,
                    .topic-actions,
                    .archive-actions,
                    .hotstring-conflict-entry-actions,
                    .text-file-search-actions {
                        justify-content: start;
                    }

                    .settings-row--control {
                        grid-template-columns: 1fr;
                    }

                    .settings-row--toggle.settings-row--with-mode {
                        grid-template-columns: minmax(0, 1fr) auto;
                    }

                    .settings-row--with-mode .setting-state {
                        grid-column: 1;
                        grid-row: 2;
                        justify-self: start;
                        padding-inline: 0;
                        min-height: 0;
                    }

                    .settings-row--with-mode .feature-switch {
                        grid-column: 2;
                        grid-row: 1 / span 2;
                    }

                    .settings-row--job {
                        grid-template-columns: 1fr;
                    }

                    .transcript-style-form,
                    .transcript-autocorrect-form {
                        grid-template-columns: 1fr;
                    }

                    .transcript-autocorrect-matrix-row {
                        grid-template-columns: minmax(0, 1fr);
                        grid-template-areas:
                            "variants"
                            "correct"
                            "settings";
                    }

                    .transcript-autocorrect-matrix-settings {
                        height: auto;
                        min-height: var(--chip-size);
                        flex-wrap: wrap;
                    }

                    .job-card {
                        grid-template-columns: auto minmax(0, 1fr);
                    }

                    .job-card-preview {
                        min-width: 128px;
                        max-width: 180px;
                    }

                    .job-card-title-line {
                        grid-template-columns: 1fr;
                        align-items: start;
                    }

                    .job-card-badges {
                        justify-content: flex-start;
                    }

                    .job-card-actions {
                        justify-content: start;
                    }

                    .help-row {
                        grid-template-columns: 1fr;
                    }

                    .respondent-toolbar {
                        justify-content: start;
                    }

                    .respondent-toolbar-group--danger {
                        margin-left: 0;
                    }

                    .setting-number-wrap {
                        justify-self: start;
                    }

                    .setting-folder-wrap {
                        justify-self: start;
                        flex-wrap: wrap;
                    }

                    .dependency-actions {
                        justify-content: start;
                    }

                    .hotkey-controls {
                        justify-content: start;
                    }
                }

                @media (max-width: 760px) {
                    .app {
                        grid-template-columns: 1fr;
                        grid-template-rows: auto minmax(0, 1fr);
                    }

                    .sidebar {
                        display: grid;
                        grid-template-columns: 1fr;
                        align-items: stretch;
                        gap: var(--space-2);
                        border-right: 0;
                        border-bottom: 1px solid var(--line);
                        padding: var(--space-3) var(--content-pad-x);
                        max-height: clamp(112px, 40vh, 280px);
                        overflow-y: auto;
                    }

                    .brand {
                        margin-bottom: 0;
                    }

                    .global-progress {
                        margin: 0;
                    }

                    .nav-primary {
                        grid-template-columns: repeat(auto-fit, minmax(min(100%, 104px), 1fr));
                    }

                    .nav-group-label {
                        display: none;
                    }

                    .nav-extras,
                    .nav-utility {
                        margin: 0;
                        padding: 0;
                        border: 0;
                    }

                    .nav-utility {
                        grid-template-columns: repeat(auto-fit, minmax(min(100%, 126px), 1fr));
                    }

                    .nav-extras-toggle {
                        width: fit-content;
                        max-width: 100%;
                        gap: var(--space-2);
                    }

                    .nav-extras-links {
                        display: flex;
                        flex-wrap: wrap;
                        gap: var(--space-1) var(--space-2);
                        margin-top: var(--space-1);
                    }

                    .nav-extras-links .tab {
                        width: fit-content;
                        max-width: 100%;
                    }

                    .tab,
                    .nav-extras-toggle {
                        column-gap: var(--space-1);
                        padding-block: var(--space-1);
                        padding-inline: var(--space-2);
                    }

                    .tab-label {
                        white-space: normal;
                        overflow-wrap: anywhere;
                    }
                }

                @media (max-width: 640px) {
                    :root {
                        --control-height: 36px;
                        --icon-button-size: var(--control-height);
                        --content-pad-x: 12px;
                        --brand-mark-size: 36px;
                        --modal-padding: 14px;
                        --control-pad-block-end: 0;
                    }

                    .brand-mark {
                        width: var(--brand-mark-size);
                        height: var(--brand-mark-size);
                        font-size: var(--text-page-title);
                    }

                    .content {
                        padding-bottom: var(--space-5);
                    }

                    .dashboard-toolbar-row {
                        display: grid;
                    }

                    .dashboard-toolbar-actions {
                        align-items: stretch;
                    }

                    .dashboard-toolbar-actions > button {
                        flex: 1 1 132px;
                        padding: var(--space-2);
                        line-height: var(--leading-ui);
                        white-space: normal;
                    }

                    .page-header,
                    .hotkeys-toolbar,
                    .hotstring-toolbar,
                    .hotstring-modal-toolbar,
                    .hotstring-dashboard-toolbar,
                    .category-form {
                        display: grid;
                        grid-template-columns: 1fr;
                        gap: var(--row-gap);
                    }

                    .text-file-toolbar {
                        display: flex;
                        flex-wrap: wrap;
                        align-items: center;
                        gap: var(--space-2);
                    }

                    .text-file-search-field {
                        flex: 1 1 100%;
                        min-width: 100%;
                    }

                    .modal-header {
                        grid-template-columns: minmax(0, 1fr) var(--icon-button-size);
                    }

                    .hotstring-modal {
                        min-width: 0;
                    }

                    .hotstring-modal > .hotstring-modal-header {
                        grid-template-columns: minmax(0, 1fr);
                    }

                    .hotstring-modal > .hotstring-modal-header .modal-header-actions {
                        justify-content: stretch;
                    }

                    .hotstring-modal > .hotstring-modal-header .modal-header-actions .primary-button {
                        flex: 1 1 auto;
                    }

                    .modal-header h2,
                    .modal-header p {
                        overflow: visible;
                        text-overflow: clip;
                        white-space: normal;
                    }

                    .page-actions,
                    .hotkeys-toolbar,
                    .text-file-search-actions,
                    .hotstring-actions,
                    .hotstring-global-actions,
                    .hotstring-form-actions,
                    .category-actions,
                    .confirm-actions {
                        justify-content: start;
                    }

                    .status {
                        justify-content: flex-start;
                        text-align: left;
                    }

                    .hotstring-conflict-entry,
                    .hotstring-duplicate-row,
                    .hotstring-global-results-header:not(.name-dictionary-results-header),
                    .hotstring-result-row:not(.name-dictionary-result-row),
                    .hotstring-category-results-header,
                    .hotstring-category-result-row,
                    .transcript-style-form,
                    .transcript-style-automatic-item,
                    .transcript-style-manual-item,
                    .transcript-autocorrect-form,
                    .topic-row {
                        grid-template-columns: 1fr;
                    }

                    .hotstring-global-results-header:not(.name-dictionary-results-header),
                    .hotstring-category-results-header {
                        display: none;
                    }

                    .transcript-style-rule-context {
                        align-items: flex-start;
                        flex-direction: column;
                    }

                    .transcript-style-match-options {
                        margin-left: 0;
                        flex-wrap: wrap;
                    }

                    .hotstring-result-row,
                    .hotstring-category-result-row {
                        gap: var(--space-2);
                    }

                    .hotstring-result-trailing {
                        grid-template-columns: 1fr;
                        gap: var(--space-2);
                    }

                    .hotstring-result-mode {
                        text-align: left;
                        padding-inline-end: 0;
                    }

                    .hotstring-result-category {
                        justify-self: start;
                        text-align: left;
                        padding-inline: 0;
                    }

                    .hotstring-result-actions {
                        width: 100%;
                        justify-content: flex-start;
                    }

                    .hotstring-conflict-group-summary {
                        grid-template-columns: minmax(0, 1fr) 32px;
                        align-items: start;
                    }

                    .hotstring-conflict-group-summary::after {
                        grid-column: 2;
                        grid-row: 1;
                        justify-self: end;
                    }

                    .hotstring-conflict-variants,
                    .hotstring-conflict-count {
                        grid-column: 1 / -1;
                    }

                    .hotstring-conflict-count {
                        justify-self: start;
                    }

                    .hotstring-conflict-item {
                        grid-template-columns: 1fr;
                        gap: 2px;
                    }

                    .hotstring-conflict-item-separator {
                        display: none;
                    }

                    .hotstring-conflict-item-category {
                        white-space: normal;
                    }

                    #namesPanel {
                        --names-columns: 2;
                        --names-card-padding: var(--space-3);
                    }

                    .respondent-reset {
                        min-width: 88px;
                        padding-right: 10px;
                        padding-left: 10px;
                    }

                    .topic-toggle {
                        min-height: var(--control-height);
                    }

                    .topic-actions {
                        justify-self: start;
                    }
                }

                @media (max-width: 520px) {
                    .hotstring-category-results .hotstring-category-result-row {
                        grid-template-columns: minmax(0, 1fr);
                    }

                    .hotstring-category-result-row .hotstring-result-actions {
                        grid-column: 1;
                        grid-row: auto;
                        justify-self: start;
                    }

                    #namesPanel {
                        --names-columns: 1;
                    }

                    .respondent-reset {
                        justify-self: start;
                    }
                }

                @media (max-width: 420px) {
                    .nav-group-label,
                    .tab kbd {
                        display: none;
                    }

                    .tab {
                        min-width: 92px;
                    }

                    .job-card {
                        grid-template-columns: minmax(0, 1fr);
                    }

                    .job-card-preview {
                        width: 100%;
                        height: auto;
                        min-width: 0;
                        min-height: 0;
                        max-width: none;
                        max-height: calc(var(--control-height) * 3);
                        border-radius: calc(var(--radius-card) - 1px) calc(var(--radius-card) - 1px) 0 0;
                    }

                    .job-card-preview::after {
                        border-radius: inherit;
                        box-shadow: inset 0 -1px 0 var(--divider);
                    }

                    .job-card-more {
                        margin-inline-start: auto;
                    }

                    .primary-button,
                    .secondary-button,
                    .topic-action,
                    .topic-manage,
                    .hotstring-action,
                    .hotkey-reset,
                    .hotkey-capture,
                    .setting-action,
                    .names-action,
                    .job-action {
                        min-width: 0;
                        width: 100%;
                        height: auto;
                        min-height: var(--control-height);
                        padding-block: var(--space-2);
                        padding-inline: var(--space-3);
                        white-space: normal;
                    }

                    .topic-archive {
                        min-width: var(--control-height-sm);
                        width: var(--control-height-sm);
                    }

                    .status {
                        min-width: 0;
                        white-space: normal;
                    }

                    .page-actions,
                    .panel-toolbar-group,
                    .hotstring-global-actions,
                    .hotstring-form-actions,
                    .hotstring-actions,
                    .category-actions,
                    .confirm-actions,
                    .topic-actions,
                    .archive-actions,
                    .respondent-toolbar-group,
                    .dependency-actions,
                    .media-status-actions,
                    .settings-actions,
                    .hotkey-controls {
                        width: 100%;
                    }

                    #namesPanel .respondent-reset {
                        width: auto;
                    }
                }

                @media (min-width: 861px) and (max-width: 1180px) {
                    .hotstring-form label:nth-of-type(1) {
                        grid-column: 1 / span 4;
                    }

                    .hotstring-form label:nth-of-type(2) {
                        grid-column: 5 / span 8;
                    }

                    .hotstring-form label:nth-of-type(3),
                    .hotstring-form-actions {
                        grid-column: 1 / -1;
                    }
                }
        )"
    }
}
