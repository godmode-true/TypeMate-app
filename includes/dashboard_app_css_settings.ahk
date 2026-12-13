; Dashboard WebView CSS: settings, VS Code, dependencies, transcript tools.
class DashboardAppCssSettings {
    static Part() {
        return "
        (
                .spelling-rule-form {
                    display: flex;
                    flex-wrap: wrap;
                    align-items: center;
                    gap: var(--space-2);
                    margin-block: var(--space-2);
                }

                .spelling-rule-form > input, .spelling-rule-form > .setting-title {
                    flex: 1 1 9rem;
                    width: auto;
                    min-width: 0;
                    overflow-wrap: anywhere;
                }

                .spelling-rule-form > input { min-height: var(--control-height-sm); }

                .settings-list {
                    display: grid;
                    gap: var(--row-gap);
                    margin: 0;
                    padding: 0;
                    border: 0;
                }

                .settings-section-title {
                    margin: var(--space-5) 0 var(--space-2);
                    padding-bottom: var(--space-2);
                    border-bottom: 1px solid var(--divider-soft);
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                }

                .settings-section-title:first-child {
                    margin-top: 0;
                }

                .settings-section-subtitle {
                    margin: var(--space-4) 0 var(--space-2);
                    color: var(--text-secondary);
                    font-size: 12px;
                    font-weight: 700;
                    line-height: 1.3;
                }

                .settings-section-title + .settings-section-subtitle,
                .settings-section-title + .panel-section-note + .settings-section-subtitle,
                .panel-section-note + .settings-section-subtitle:first-of-type {
                    margin-top: var(--space-2);
                }

                .settings-search-empty {
                    margin: 0 0 var(--space-3);
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.4;
                }

                .settings-search-empty.is-hidden {
                    display: none;
                }

                .vscode-settings-group {
                    display: grid;
                    gap: 0;
                    margin: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: 0;
                    background: rgba(15, 18, 23, .42);
                    overflow: hidden;
                }

                .vscode-settings-group + .vscode-settings-group {
                    margin-top: var(--space-2);
                }

                .vscode-settings-group.is-hidden {
                    display: none;
                }

                .vscode-settings-group-body .vscode-setting-row.is-hidden,
                .vscode-settings-group-body .vscode-ignore-row.is-hidden {
                    display: none;
                }

                .vscode-settings-group-toggle {
                    list-style: none;
                    cursor: pointer;
                    display: flex;
                    align-items: center;
                    gap: var(--spoiler-header-pad);
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    height: auto;
                    min-height: var(--spoiler-header-height);
                    max-height: none;
                    margin: 0;
                    padding: var(--spoiler-header-pad);
                    border: 0;
                    border-bottom: 1px solid transparent;
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    background: rgba(20, 24, 31, .72);
                    user-select: none;
                    line-height: 1;
                    -webkit-appearance: none;
                    appearance: none;
                }

                .vscode-settings-group[open] > .vscode-settings-group-toggle {
                    border-bottom-color: var(--divider-soft);
                }

                .vscode-settings-group-toggle::-webkit-details-marker {
                    display: none;
                }

                .vscode-settings-group-toggle::marker {
                    content: none;
                    display: none;
                }

                .vscode-settings-group-toggle-row {
                    display: flex;
                    align-items: center;
                    flex: 1 1 auto;
                    min-width: 0;
                    width: 100%;
                    gap: inherit;
                }

                .vscode-settings-group-toggle > .vscode-settings-group-toggle-row > .quick-key-badge {
                    flex: 0 0 auto;
                    align-self: center;
                }

                .vscode-settings-group-title {
                    display: inline-flex;
                    align-items: center;
                    gap: var(--space-2);
                    min-width: 0;
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    margin: 0;
                    padding: 0;
                    line-height: 1;
                    align-self: center;
                }

                .vscode-settings-group-actions {
                    display: inline-flex;
                    align-items: center;
                    gap: 4px;
                    flex: 0 0 auto;
                    margin-left: auto;
                }

                .settings-group-reset {
                    box-sizing: border-box;
                    position: relative;
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    margin: 0;
                    padding: 0;
                    border: 1px solid var(--danger-border);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .78);
                    color: var(--danger-text);
                    cursor: pointer;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 var(--spoiler-toggle-size);
                    align-self: center;
                    font-size: 0;
                    line-height: 0;
                    appearance: none;
                    -webkit-appearance: none;
                    user-select: none;
                    overflow: hidden;
                }

                .settings-group-reset::before {
                    content: '';
                    display: block;
                    box-sizing: border-box;
                    width: 10px;
                    height: 8px;
                    border: 1.5px solid currentColor;
                    border-top-width: 2.5px;
                    border-radius: 2px;
                    background:
                        linear-gradient(currentColor, currentColor) 50% calc(100% - 1.5px) / 5px 1.5px no-repeat;
                }

                .settings-group-reset:hover,
                .settings-group-reset:focus-visible {
                    border-color: var(--danger);
                    background: var(--danger-soft);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .settings-group-badge {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    flex: 0 0 auto;
                    align-self: center;
                    box-sizing: border-box;
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    margin: 0;
                    padding: 0 8px;
                    border: none;
                    border-radius: var(--radius-pill);
                    background: rgba(154, 164, 178, .14);
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 600;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1;
                    white-space: nowrap;
                }

                .vscode-settings-group-body {
                    display: grid;
                    gap: var(--space-3);
                    padding: var(--space-3);
                }

                .vscode-settings-group-body > .settings-row {
                    min-height: 0;
                    margin: 0;
                    border: 0;
                    border-radius: 0;
                    padding: 0;
                    gap: var(--space-3);
                    background: transparent;
                    box-shadow: none;
                }

                .vscode-settings-group-body > .settings-row:hover,
                .vscode-settings-group-body > .settings-row:focus-within {
                    border-color: transparent;
                    box-shadow: none;
                }

                .vscode-settings-group-body > .settings-row + .settings-row {
                    border-top: 1px solid var(--line);
                    padding-top: var(--space-3);
                }

                .setting-description,
                .setting-folder-value {
                    color: var(--text-secondary);
                    font-size: 12px;
                    line-height: 1.35;
                    overflow-wrap: anywhere;
                }

                .settings-row {
                    position: relative;
                    min-height: 64px;
                    display: grid;
                    grid-template-columns: 22px minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: var(--card-padding);
                    background: var(--panel);
                    color: var(--text);
                    cursor: pointer;
                    box-shadow: var(--card-shadow);
                    transition: border-color .12s ease, background .12s ease;
                }

                .settings-row--control {
                    grid-template-columns: minmax(0, 1fr) auto;
                    cursor: default;
                }

                .settings-row--toggle {
                    grid-template-columns: minmax(0, 1fr) auto;
                }

                .settings-row--toggle.settings-row--with-mode {
                    grid-template-columns: minmax(0, 1fr) auto auto;
                }

                .settings-row--stacked {
                    align-items: start;
                }

                .settings-row--job {
                    grid-template-columns: minmax(0, 1fr) auto;
                    cursor: default;
                }

                .settings-row:hover {
                    border-color: var(--line-hover);
                }

                .settings-row:focus-within {
                    outline: none;
                    border-color: var(--accent-border-soft);
                    box-shadow: var(--focus-ring);
                }

                .setting-checkbox:not(.feature-toggle) {
                    width: 18px;
                    height: 18px;
                    margin: 0;
                    accent-color: var(--accent-2);
                    cursor: pointer;
                }

                .setting-body {
                    min-width: 0;
                    display: grid;
                    gap: var(--space-1);
                }

                .setting-title {
                    font-weight: 700;
                    font-size: clamp(14px, 1.3vw, 15px);
                    line-height: 1.25;
                }

                .setting-state {
                    min-width: 76px;
                    border-radius: var(--radius-pill);
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 12px;
                    white-space: nowrap;
                }

                .settings-row--toggle .setting-state {
                    min-width: 0;
                    background: transparent;
                    white-space: normal;
                    text-align: right;
                }

                .setting-description:empty {
                    display: none;
                }

                .dependency-row {
                    grid-template-columns: minmax(0, 1fr) minmax(260px, auto);
                }

                .dependency-row .setting-body {
                    gap: var(--space-2);
                }

                .dependency-progress-wrap {
                    margin-top: 2px;
                }

                .dependency-row .secondary-button {
                    font-size: 14px;
                }

                .dependency-row .dependency-action-button[hidden] {
                    display: none;
                }

                .media-tool-row,
                .media-status-row {
                    grid-template-columns: minmax(0, 1fr) minmax(min(180px, 100%), auto);
                }

                .media-tool-description {
                    color: var(--text-secondary);
                    font-size: 13px;
                    line-height: 1.45;
                }

                .media-tool-row .setting-body {
                    gap: var(--space-1);
                }

                .media-status-actions {
                    flex-wrap: wrap;
                    justify-content: flex-end;
                    min-width: 0;
                }

                .media-status-actions .secondary-button,
                .media-tool-row .secondary-button {
                    font-size: 14px;
                }

                .dependency-state {
                    min-width: 92px;
                    border-radius: var(--radius-pill);
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 12px;
                    white-space: nowrap;
                }

                .dependency-state--ok {
                    color: var(--accent);
                }

                .dependency-state--warning {
                    color: var(--warning);
                }

                .dependency-state--missing {
                    color: var(--danger-text);
                }

                .dependency-state--running {
                    color: var(--info);
                }

                .dependency-state--failed {
                    color: var(--danger);
                }

                .job-state {
                    min-width: 92px;
                    border-radius: var(--radius-pill);
                    background: var(--surface-input);
                    color: var(--accent);
                    font-size: 12px;
                    white-space: nowrap;
                }

                .job-progress-wrap {
                    display: grid;
                    gap: var(--space-2);
                    margin-top: var(--space-2);
                }

                .job-progress-wrap.is-hidden {
                    display: none;
                }

                .job-progress-text {
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 600;
                    line-height: 1.35;
                }

                .job-progress {
                    position: relative;
                    height: 14px;
                    overflow: hidden;
                    border: 1px solid rgba(114, 224, 106, .28);
                    border-radius: 999px;
                    background: var(--surface-input);
                }

                .job-progress-fill {
                    position: absolute;
                    inset: 0 auto 0 0;
                    width: 0;
                    border-radius: inherit;
                    background: linear-gradient(90deg, var(--progress-start), var(--progress-end));
                    transition: width .18s ease;
                }

                .job-progress--determinate .job-progress-fill {
                    animation: none;
                }

                .job-progress--running:not(.job-progress--determinate) .job-progress-fill,
                .job-progress--waiting:not(.job-progress--determinate) .job-progress-fill {
                    width: 28%;
                    transition: none;
                    animation: jobProgressSlide 1.2s ease-in-out infinite;
                }

                .job-progress--waiting {
                    border-color: var(--warning-border);
                }

                .job-progress--waiting .job-progress-fill {
                    background: var(--warning-bg);
                }

                .job-progress--complete {
                    border-color: rgba(114, 224, 106, .58);
                }

                .job-progress--failed {
                    border-color: var(--danger-border);
                }

                .job-progress--failed .job-progress-fill {
                    background: var(--danger);
                }

                @keyframes jobProgressSlide {
                    0% {
                        transform: translateX(-100%);
                    }
                    55% {
                        transform: translateX(105%);
                    }
                    100% {
                        transform: translateX(105%);
                    }
                }

                .setting-number-wrap {
                    display: inline-flex;
                    align-items: center;
                    gap: var(--space-2);
                    justify-self: end;
                }

                .setting-folder-wrap {
                    display: inline-flex;
                    align-items: center;
                    justify-self: end;
                    gap: var(--space-2);
                    flex-wrap: wrap;
                    justify-content: flex-end;
                }

                .setting-number,
                .vscode-setting-number {
                    width: 92px;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding);
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                }

                .setting-number:focus,
                .vscode-setting-number:focus,
                .vscode-setting-textarea:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .vscode-ignore-row {
                    grid-template-columns: minmax(0, 1fr) minmax(320px, 42%);
                }

                .vscode-color-row {
                    grid-template-columns: minmax(0, 1fr) auto;
                }

                .vscode-setting-color-wrap {
                    display: inline-flex;
                    align-items: center;
                    gap: 10px;
                }

                .vscode-setting-color {
                    width: 44px;
                    height: 34px;
                    padding: 2px;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    cursor: pointer;
                }

                .vscode-setting-color:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                    outline: none;
                }

                .vscode-setting-color-value {
                    min-width: 74px;
                    color: var(--muted);
                    font-family: var(--font-mono, Consolas, monospace);
                    font-size: 13px;
                    letter-spacing: .04em;
                    text-transform: uppercase;
                }

                .vscode-setting-textarea {
                    width: 100%;
                    min-width: 0;
                    min-height: 118px;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding-wide);
                    background: var(--surface-input);
                    color: var(--text);
                    font: inherit;
                    line-height: 1.45;
                    resize: vertical;
                    outline: none;
                }

                .setting-number-suffix {
                    min-width: 28px;
                    color: var(--muted);
                    font-size: 13px;
                }

                .settings-actions {
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .transcript-rules-global-search {
                    width: 100%;
                    min-width: 0;
                    margin: 0 0 var(--space-2);
                }

                .transcript-rules-search-empty {
                    margin: 0 0 var(--space-2);
                }

                .transcript-style-form {
                    grid-column: 1 / -1;
                    display: grid;
                    grid-template-columns: minmax(160px, .85fr) minmax(160px, 1fr) auto;
                    align-items: center;
                    gap: var(--space-2);
                    margin-top: 0;
                }

                .transcript-style-form label {
                    min-width: 0;
                    display: grid;
                    gap: 0;
                    color: var(--muted);
                    font-size: 12px;
                }

                .transcript-style-form input {
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    border: none;
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-3);
                    background: rgba(154, 164, 178, .12);
                    box-shadow: none;
                    color: var(--text);
                    outline: none;
                }

                .transcript-style-form input:focus {
                    border: none;
                    outline: none;
                    background: rgba(154, 164, 178, .18);
                    box-shadow: var(--focus-ring);
                }

                .transcript-style-browser {
                    grid-column: 1 / -1;
                }

                .transcript-style-list {
                    display: grid;
                    gap: var(--spoiler-header-pad);
                    width: 100%;
                    min-width: 0;
                }

                .transcript-style-category-group {
                    border: 1px solid var(--line);
                    background: rgba(154, 164, 178, .035);
                }

                .transcript-style-category-group[open] {
                    background: rgba(154, 164, 178, .055);
                }

                .transcript-style-category-group > .transcript-autocorrect-group-toggle {
                    background: rgba(154, 164, 178, .08);
                }

                .transcript-style-category-group[open] > .transcript-autocorrect-group-toggle {
                    border-bottom: 1px solid var(--line);
                }

                .transcript-style-category-group > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-title {
                    font-weight: 700;
                }

                .transcript-style-category-group > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand,
                .transcript-style-rule-toggle .transcript-autocorrect-group-expand {
                    margin-left: auto;
                }

                .transcript-style-rule-toggle .transcript-style-rule-delete-all + .transcript-autocorrect-group-expand {
                    margin-left: 0;
                }

                .transcript-style-category-items {
                    gap: var(--spoiler-header-pad);
                }

                .transcript-style-rule-group {
                    background: rgba(154, 164, 178, .055);
                }

                .transcript-style-rule-group[open] {
                    background: rgba(154, 164, 178, .09);
                }

                .transcript-style-rule-group > .transcript-style-rule-toggle {
                    background: transparent;
                }

                .transcript-style-rule-group[open] > .transcript-style-rule-toggle {
                    border-bottom: 1px solid rgba(154, 164, 178, .12);
                }

                .transcript-style-manual-badge {
                    display: inline-flex;
                    align-items: center;
                    height: var(--spoiler-toggle-size);
                    padding: 0 8px;
                    border-radius: var(--radius-pill);
                    background: var(--accent-soft);
                    color: var(--accent-text);
                    font-size: 11px;
                    font-weight: 700;
                    line-height: 1;
                    white-space: nowrap;
                }

                .transcript-style-rule-items {
                    gap: var(--space-3);
                }

                .transcript-style-rule-context {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                }

                .transcript-style-match-options {
                    display: inline-flex;
                    align-items: center;
                    gap: 4px;
                    margin-left: auto;
                }

                .transcript-style-match-option {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    min-height: 24px;
                    padding: 0 8px;
                    border-radius: var(--radius-control);
                    background: rgba(66, 133, 244, .2);
                    color: var(--text);
                    font: 700 11px/1 var(--font-mono);
                    white-space: nowrap;
                }

                .transcript-style-rule-section {
                    display: grid;
                    gap: var(--space-2);
                    min-width: 0;
                    padding: var(--spoiler-header-pad);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .42);
                }

                .transcript-style-rule-section-title {
                    display: flex;
                    align-items: center;
                    gap: 6px;
                    color: var(--text);
                    font-size: 12px;
                    font-weight: 700;
                    line-height: 1.2;
                }

                .transcript-style-section-heading {
                    padding: 0;
                    background: transparent;
                    color: var(--text);
                    font-size: inherit;
                    font-weight: inherit;
                }

                .transcript-style-rule-section-title > span {
                    display: inline-flex;
                    align-items: center;
                    min-height: 18px;
                    padding: 0 6px;
                    border-radius: var(--radius-pill);
                    background: rgba(154, 164, 178, .14);
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 600;
                }

                .transcript-style-rule-section-title > .transcript-style-section-heading {
                    padding: 0;
                    background: transparent;
                    color: var(--text);
                    font-size: 12px;
                    font-weight: 700;
                }

                .transcript-style-rule-section-title > .transcript-style-disabled-count {
                    background: var(--danger-soft);
                    color: var(--danger-text);
                }

                .transcript-style-automatic-variants {
                    display: grid;
                    gap: 6px;
                    min-width: 0;
                }

                .transcript-style-automatic-section.is-expanded .transcript-style-automatic-variants {
                    display: grid;
                }

                .transcript-style-automatic-item,
                .transcript-autocorrect-group-items .transcript-style-automatic-item {
                    grid-template-columns: minmax(0, .85fr) minmax(0, 1fr) auto auto auto;
                }

                .transcript-style-automatic-item input[readonly] {
                    cursor: default;
                }

                .transcript-style-automatic-item.is-disabled {
                    opacity: .64;
                }

                .transcript-style-automatic-item.is-disabled input[readonly] {
                    text-decoration: line-through;
                    text-decoration-thickness: 1px;
                }

                .transcript-style-automatic-state {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    min-height: var(--chip-size);
                    padding: 0 8px;
                    border-radius: var(--radius-pill);
                    background: var(--accent-soft);
                    color: var(--accent-text);
                    font-size: 11px;
                    font-weight: 700;
                    white-space: nowrap;
                }

                .transcript-style-automatic-item.is-disabled .transcript-style-automatic-state {
                    background: var(--danger-soft);
                    color: var(--danger-text);
                }

                .transcript-style-automatic-item > .transcript-style-automatic-copy,
                .transcript-style-manual-item > .transcript-style-manual-save {
                    min-height: var(--chip-size);
                    height: var(--chip-size);
                    padding-inline: 10px;
                    font-size: 11px;
                }

                .transcript-style-automatic-toggle.is-enable {
                    border-color: var(--accent-border);
                    color: var(--accent-text);
                }

                .transcript-style-automatic-toggle.is-enable:hover,
                .transcript-style-automatic-toggle.is-enable:focus-visible {
                    border-color: var(--accent);
                    background: var(--accent-soft);
                    color: var(--accent-text);
                }

                .transcript-style-automatic-section > .transcript-style-variants-toggle {
                    justify-self: start;
                    min-height: var(--chip-size);
                    height: var(--chip-size);
                    padding-inline: 10px;
                    font-size: 11px;
                }

                .transcript-style-manual-list {
                    display: grid;
                    gap: 6px;
                    min-width: 0;
                }

                .transcript-style-manual-item,
                .transcript-autocorrect-group-items .transcript-style-manual-item {
                    grid-template-columns: minmax(0, .85fr) minmax(0, 1fr) auto auto;
                }

                .transcript-autocorrect-group-items .transcript-style-manual-item.is-dirty {
                    box-shadow: inset 2px 0 0 var(--accent);
                }

                .transcript-style-manual-item.is-new {
                    padding-left: 6px;
                    border-left: 2px solid var(--accent);
                }

                .transcript-style-manual-empty {
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                }

                .transcript-style-rule-actions {
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .transcript-style-rule-delete-all[aria-disabled='true'] {
                    opacity: .45;
                    pointer-events: none;
                }

                .transcript-filler-settings,
                .transcript-autocorrect-settings,
                .transcript-style-settings {
                    grid-template-columns: minmax(0, 1fr);
                    gap: var(--space-3);
                }

                .settings-row.settings-row--control.transcript-filler-settings,
                .settings-row.settings-row--control.transcript-autocorrect-settings,
                .settings-row.settings-row--control.transcript-style-settings {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr);
                    width: 100%;
                    min-width: 0;
                    box-sizing: border-box;
                }

                .transcript-rules-toolbar {
                    display: none;
                }

                .transcript-rules-composer,
                .transcript-rules-browser {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr);
                    gap: var(--spoiler-header-pad);
                    padding: var(--spoiler-header-pad);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    width: 100%;
                    min-width: 0;
                    box-sizing: border-box;
                }

                .transcript-rules-composer {
                    background: var(--surface-embed);
                }

                #jobTranscriptRulesSection.is-transcript-rules-searching .transcript-rules-composer {
                    display: none;
                }

                .transcript-rules-browser {
                    background: rgba(154, 164, 178, .06);
                    border: none;
                }

                .transcript-autocorrect-list {
                    grid-column: auto;
                    display: grid;
                    gap: var(--spoiler-header-pad);
                    max-height: none;
                    overflow: visible;
                    scrollbar-gutter: auto;
                    margin-top: 0;
                    padding: 0;
                    width: 100%;
                    min-width: 0;
                }

                .transcript-filler-list {
                    grid-column: auto;
                    display: grid;
                    gap: var(--spoiler-header-pad);
                    max-height: none;
                    overflow: visible;
                    scrollbar-gutter: auto;
                    margin-top: 0;
                    padding: 0;
                    width: 100%;
                    min-width: 0;
                }

                .transcript-autocorrect-group {
                    display: block;
                    border: none;
                    border-radius: var(--radius-control);
                    background: transparent;
                    padding: 0;
                    overflow: visible;
                }

                .transcript-autocorrect-group[open] {
                    background: rgba(154, 164, 178, .08);
                }

                .transcript-autocorrect-group[hidden] {
                    display: none;
                }

                .transcript-autocorrect-group-toggle {
                    display: flex;
                    align-items: center;
                    gap: var(--spoiler-header-pad);
                    list-style: none;
                    cursor: pointer;
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    height: auto;
                    min-height: 0;
                    max-height: none;
                    margin: 0;
                    padding: var(--spoiler-header-pad);
                    border: 0;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .08);
                    color: var(--text);
                    user-select: none;
                    font-size: 13px;
                    line-height: 1;
                    -webkit-appearance: none;
                    appearance: none;
                }

                .transcript-autocorrect-group[open] > .transcript-autocorrect-group-toggle {
                    border-radius: 0;
                    background: transparent;
                }

                .transcript-autocorrect-group-toggle::-webkit-details-marker {
                    display: none;
                }

                .transcript-autocorrect-group-toggle::marker {
                    content: none;
                    display: none;
                }

                .transcript-autocorrect-group-toggle-row {
                    display: flex;
                    align-items: center;
                    flex: 1 1 auto;
                    min-width: 0;
                    width: 100%;
                    gap: inherit;
                }

                .transcript-autocorrect-group-title {
                    display: inline-flex;
                    align-items: center;
                    align-self: center;
                    min-width: 0;
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    margin: 0;
                    padding: 0;
                    font-weight: 600;
                    font-size: 13px;
                    line-height: 1;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .transcript-autocorrect-group-meta {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    align-self: center;
                    flex: 0 0 auto;
                    box-sizing: border-box;
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    margin: 0;
                    padding: 0 8px;
                    border: none;
                    border-radius: var(--radius-pill);
                    background: rgba(154, 164, 178, .14);
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 600;
                    line-height: 1;
                    white-space: nowrap;
                }

                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset,
                .transcript-autocorrect-group-expand {
                    box-sizing: border-box;
                    width: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    margin: 0;
                    padding: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    flex: 0 0 var(--spoiler-toggle-size);
                    align-self: center;
                    display: inline-grid;
                    place-items: center;
                    overflow: hidden;
                }

                .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-reset {
                    margin-left: auto;
                    border-color: var(--danger-border);
                    background: rgba(15, 18, 23, .78);
                    color: var(--danger-text);
                    cursor: pointer;
                    font-size: 0;
                    line-height: 0;
                    appearance: none;
                    -webkit-appearance: none;
                    user-select: none;
                }

                .transcript-autocorrect-group-toggle .transcript-autocorrect-topics {
                    margin-left: auto;
                    flex: 0 1 auto;
                    max-width: min(180px, 36vw);
                    align-self: center;
                }

                .transcript-autocorrect-group-toggle .transcript-autocorrect-topics + .transcript-autocorrect-group-delete,
                .transcript-autocorrect-group-toggle .transcript-autocorrect-topics + .transcript-autocorrect-group-reset {
                    margin-left: 0;
                }

                .transcript-autocorrect-group-toggle .transcript-autocorrect-topics-summary {
                    max-width: 100%;
                    min-height: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    padding: 0 8px;
                    font: 600 11px/var(--spoiler-toggle-size) var(--font);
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

                .transcript-autocorrect-group-delete.is-disabled,
                .transcript-autocorrect-group-delete[aria-disabled='true'],
                .transcript-autocorrect-group-reset.is-disabled,
                .transcript-autocorrect-group-reset[aria-disabled='true'] {
                    opacity: .45;
                    cursor: default;
                    pointer-events: none;
                }

                .transcript-autocorrect-group-delete::before,
                .transcript-autocorrect-group-reset::before {
                    content: '';
                    display: block;
                    box-sizing: border-box;
                    width: 10px;
                    height: 8px;
                    border: 1.5px solid currentColor;
                    border-top-width: 2.5px;
                    border-radius: 2px;
                    background:
                        linear-gradient(currentColor, currentColor) 50% calc(100% - 1.5px) / 5px 1.5px no-repeat;
                }

                .transcript-autocorrect-group-delete:hover,
                .transcript-autocorrect-group-delete:focus-visible,
                .transcript-autocorrect-group-reset:hover,
                .transcript-autocorrect-group-reset:focus-visible {
                    border-color: var(--danger);
                    background: var(--danger-soft);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .transcript-autocorrect-system,
                .transcript-autocorrect-singles,
                .transcript-style-root-group {
                    margin: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-embed);
                    box-sizing: border-box;
                }

                .transcript-autocorrect-system > .transcript-autocorrect-group-toggle,
                .transcript-autocorrect-singles > .transcript-autocorrect-group-toggle,
                .transcript-style-root-group > .transcript-autocorrect-group-toggle {
                    background: transparent;
                    color: var(--text);
                }

                .transcript-autocorrect-system[open] > .transcript-autocorrect-group-toggle,
                .transcript-autocorrect-singles[open] > .transcript-autocorrect-group-toggle,
                .transcript-style-root-group[open] > .transcript-autocorrect-group-toggle {
                    background: transparent;
                    border-radius: var(--radius-control) var(--radius-control) 0 0;
                    border-bottom: 1px solid var(--line);
                }

                .transcript-autocorrect-system > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-title,
                .transcript-autocorrect-singles > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-title,
                .transcript-style-root-group > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-title {
                    letter-spacing: 0;
                    text-transform: none;
                    font-size: 13px;
                    font-weight: 700;
                }

                .transcript-autocorrect-singles > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand,
                .transcript-style-root-group > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand {
                    margin-left: auto;
                }

                .transcript-autocorrect-group-expand {
                    background-image:
                        linear-gradient(var(--muted), var(--muted)),
                        linear-gradient(var(--muted), var(--muted));
                    background-position: center center;
                    background-repeat: no-repeat;
                    background-size: 10px 1.5px, 1.5px 10px;
                    pointer-events: none;
                }

                .transcript-autocorrect-group[open] > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand {
                    background-image: linear-gradient(var(--muted), var(--muted));
                    background-size: 10px 1.5px;
                }

                .transcript-autocorrect-group-items {
                    display: grid;
                    gap: 6px;
                    padding: var(--spoiler-header-pad);
                    padding-top: var(--spoiler-header-pad);
                }

                .transcript-style-root-items {
                    gap: var(--space-3);
                }

                .transcript-rules-section-label {
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1;
                }

                .punctuation-comma-settings {
                    display: grid;
                    gap: var(--spoiler-header-pad);
                    width: 100%;
                    min-width: 0;
                }

                .punctuation-comma-list {
                    display: grid;
                    gap: var(--spoiler-header-pad);
                    width: 100%;
                    max-width: none;
                    min-width: 0;
                    margin: 0;
                    padding: 0;
                }

                .punctuation-comma-group-items {
                    display: grid;
                    gap: 6px;
                }

                .punctuation-comma-group > .transcript-autocorrect-group-toggle .transcript-autocorrect-group-expand {
                    margin-left: auto;
                }

                .punctuation-comma-group-items .punctuation-comma-row {
                    background: rgba(154, 164, 178, .06);
                }

                .punctuation-comma-group-items .punctuation-comma-row:hover {
                    background: rgba(154, 164, 178, .12);
                }

                .punctuation-comma-group-items .punctuation-comma-row.is-active {
                    background: rgba(114, 224, 106, .12);
                }

                .punctuation-comma-row {
                    box-sizing: border-box;
                    display: grid;
                    grid-template-columns: 18px minmax(0, 1fr);
                    align-items: center;
                    gap: var(--spoiler-header-pad);
                    width: 100%;
                    min-width: 0;
                    min-height: var(--spoiler-header-height);
                    margin: 0;
                    padding: var(--spoiler-header-pad);
                    border: 0;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .08);
                    color: var(--text);
                    cursor: pointer;
                    box-shadow: none;
                }

                .punctuation-comma-row:hover {
                    background: rgba(154, 164, 178, .14);
                }

                .punctuation-comma-row:focus-within {
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .punctuation-comma-row.is-active {
                    background: rgba(114, 224, 106, .12);
                }

                .punctuation-comma-row .setting-checkbox {
                    width: 16px;
                    height: 16px;
                    margin: 0;
                    justify-self: center;
                }

                .punctuation-comma-row .setting-body {
                    min-width: 0;
                    gap: 2px;
                }

                .punctuation-comma-row .setting-title {
                    font-size: 13px;
                    font-weight: 600;
                    line-height: 1.2;
                }

                .punctuation-comma-row .setting-description {
                    font-size: 11px;
                    line-height: 1.25;
                    color: var(--muted);
                }

                .transcript-filler-form,
                .transcript-autocorrect-form {
                    grid-column: auto;
                    display: grid;
                    grid-template-columns: minmax(160px, .85fr) minmax(160px, 1fr) auto auto auto;
                    align-items: center;
                    gap: var(--space-2);
                    margin-top: 0;
                }

                .transcript-filler-form {
                    grid-template-columns: minmax(180px, 1fr) auto auto;
                    align-items: end;
                }

                .transcript-filler-form label,
                .transcript-filler-form-options,
                .transcript-autocorrect-form > label,
                .transcript-autocorrect-form-options,
                .transcript-list-search {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                    color: var(--muted);
                    font-size: 12px;
                }

                .transcript-autocorrect-form > label,
                .transcript-autocorrect-form-options {
                    gap: 0;
                }

                .transcript-filler-form-options-row,
                .transcript-autocorrect-form-options-row {
                    display: inline-flex;
                    align-items: center;
                    gap: 4px;
                    min-height: var(--chip-size);
                }

                .transcript-autocorrect-option.transcript-autocorrect-regex-help,
                .transcript-autocorrect-option.transcript-autocorrect-rule-help {
                    font: 700 13px/1 var(--font);
                    color: var(--muted);
                }

                .transcript-autocorrect-option.transcript-autocorrect-regex-help:hover,
                .transcript-autocorrect-option.transcript-autocorrect-regex-help:focus-visible,
                .transcript-autocorrect-option.transcript-autocorrect-rule-help:hover,
                .transcript-autocorrect-option.transcript-autocorrect-rule-help:focus-visible {
                    color: var(--text);
                    background: rgba(154, 164, 178, .18);
                }

                .transcript-filler-form input,
                .transcript-filler-input,
                .transcript-autocorrect-form > label input,
                .transcript-autocorrect-source-input,
                .transcript-autocorrect-replacement-input,
                .transcript-list-search > input {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    min-height: var(--control-height);
                    border: none;
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-3);
                    background: rgba(154, 164, 178, .12);
                    box-shadow: none;
                    color: var(--text);
                    outline: none;
                    line-height: normal;
                }

                .transcript-list-search .search-input-shell {
                    width: 100%;
                    min-width: 0;
                    height: var(--search-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                }

                .transcript-list-search .search-input-shell input[type='search'],
                .transcript-list-search .search-input-shell input[type='text'] {
                    height: 100%;
                    min-height: 0;
                    border: 0;
                    border-radius: 0;
                    padding-block: 0;
                    background: transparent;
                    box-shadow: none;
                }

                .transcript-filler-form input:focus,
                .transcript-filler-input:focus,
                .transcript-autocorrect-form > label input:focus,
                .transcript-autocorrect-source-input:focus,
                .transcript-autocorrect-replacement-input:focus,
                .transcript-list-search > input:focus {
                    border: none;
                    outline: none;
                    box-shadow: var(--focus-ring);
                    background: rgba(154, 164, 178, .18);
                }

                .transcript-list-search .search-input-shell input[type='search']:focus,
                .transcript-list-search .search-input-shell input[type='text']:focus {
                    background: transparent;
                    box-shadow: none;
                }

                .transcript-list-search {
                    grid-column: auto;
                    margin-top: 0;
                    width: 100%;
                    min-width: 0;
                }

                .transcript-filler-item:not(.is-dirty) .transcript-filler-save,
                .transcript-autocorrect-item:not(.is-dirty) .transcript-autocorrect-save {
                    display: none;
                }

                .transcript-filler-item.is-dirty,
                .transcript-autocorrect-item.is-dirty {
                    box-shadow: inset 2px 0 0 var(--accent);
                }

                .transcript-filler-delete,
                .transcript-autocorrect-delete {
                    box-sizing: border-box;
                    width: var(--chip-size);
                    min-width: var(--chip-size);
                    max-width: var(--chip-size);
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    aspect-ratio: 1 / 1;
                    padding: 0;
                    display: inline-grid;
                    place-items: center;
                    font-size: 14px;
                    line-height: 1;
                    align-self: center;
                    flex: 0 0 auto;
                }

                .transcript-filler-item,
                .transcript-autocorrect-item {
                    box-sizing: border-box;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto auto;
                    align-items: center;
                    gap: var(--space-2);
                    min-height: var(--chip-size);
                    height: auto;
                    padding: 0;
                    border: none;
                    border-radius: var(--radius-control);
                    background: transparent;
                    box-shadow: none;
                }

                .transcript-filler-item {
                    grid-template-columns: minmax(0, 1fr) auto auto auto;
                }

                .transcript-filler-item .transcript-filler-input,
                .transcript-autocorrect-item .transcript-autocorrect-source-input,
                .transcript-autocorrect-item .transcript-autocorrect-replacement-input {
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .12);
                    box-shadow: none;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    padding-inline: var(--space-3);
                    line-height: normal;
                }

                .transcript-filler-item .transcript-filler-input:focus,
                .transcript-autocorrect-item .transcript-autocorrect-source-input:focus,
                .transcript-autocorrect-item .transcript-autocorrect-replacement-input:focus {
                    border: none;
                    outline: none;
                    background: rgba(154, 164, 178, .18);
                    box-shadow: var(--focus-ring);
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-item {
                    min-height: var(--chip-size);
                    height: auto;
                    padding: 0;
                    border: none;
                    background: transparent;
                    box-shadow: none;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-item.is-dirty,
                .transcript-filler-item.is-dirty {
                    box-shadow: inset 2px 0 0 var(--accent);
                }

                .transcript-autocorrect-group-toolbar {
                    display: none;
                }

                .transcript-autocorrect-topics {
                    position: relative;
                    display: inline-flex;
                    align-items: center;
                    max-width: 100%;
                    z-index: 2;
                }

                .transcript-autocorrect-topics[open] {
                    z-index: var(--z-dropdown);
                }

                .transcript-autocorrect-group:has(.transcript-autocorrect-topics[open]),
                .transcript-autocorrect-item:has(.transcript-autocorrect-topics[open]),
                .transcript-autocorrect-group-toggle:has(.transcript-autocorrect-topics[open]) {
                    position: relative;
                    z-index: var(--z-dropdown);
                }

                .transcript-autocorrect-topics-summary {
                    box-sizing: border-box;
                    max-width: 180px;
                    min-height: var(--chip-size);
                    padding: 0 8px;
                    border: 1px solid transparent;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .12);
                    color: var(--muted);
                    font: 600 12px/var(--chip-size) var(--font);
                    white-space: nowrap;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    cursor: pointer;
                    list-style: none;
                }

                .transcript-autocorrect-topics-summary::-webkit-details-marker {
                    display: none;
                }

                .transcript-autocorrect-topics.is-restricted > .transcript-autocorrect-topics-summary {
                    color: var(--accent-text);
                    background: rgba(114, 224, 106, .12);
                    border-color: rgba(114, 224, 106, .28);
                }

                .transcript-autocorrect-topics[open] > .transcript-autocorrect-topics-summary {
                    border-color: var(--accent-border-soft);
                    box-shadow: var(--focus-ring);
                }

                .transcript-autocorrect-topics-menu {
                    position: absolute;
                    top: calc(100% + 4px);
                    right: 0;
                    left: auto;
                    z-index: var(--z-dropdown);
                    box-sizing: border-box;
                    min-width: 220px;
                    max-width: min(300px, calc(100vw - 48px));
                    max-height: 260px;
                    overflow: auto;
                    display: grid;
                    gap: var(--space-1);
                    padding: var(--space-2);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-modal);
                    box-shadow: var(--modal-shadow);
                    pointer-events: auto;
                    isolation: isolate;
                }

                .transcript-autocorrect-topics-clear {
                    justify-self: stretch;
                    margin-bottom: 4px;
                    padding: 7px 8px;
                    border: 0;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .16);
                    color: var(--text);
                    font: 600 12px/1.2 var(--font);
                    text-align: left;
                    cursor: pointer;
                }

                .transcript-autocorrect-topics-clear:hover {
                    background: rgba(154, 164, 178, .24);
                }

                .transcript-autocorrect-topics-option {
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr);
                    align-items: center;
                    gap: var(--space-2);
                    padding: var(--space-2);
                    border-radius: var(--radius-control);
                    color: var(--text);
                    font: 500 12px/1.25 var(--font);
                    cursor: pointer;
                    user-select: none;
                }

                .transcript-autocorrect-topics-option:hover {
                    background: rgba(154, 164, 178, .14);
                }

                .transcript-autocorrect-topics-option input {
                    width: 15px;
                    height: 15px;
                    margin: 0;
                    accent-color: var(--accent);
                    pointer-events: auto;
                }

                .transcript-autocorrect-form .transcript-autocorrect-topics {
                    align-self: center;
                    justify-self: start;
                }

                .transcript-autocorrect-item {
                    grid-template-columns: minmax(0, .75fr) minmax(0, 1fr) auto auto auto auto;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-item {
                    grid-template-columns: minmax(0, .75fr) minmax(0, 1fr) auto auto auto;
                }

                .transcript-autocorrect-options {
                    min-width: max-content;
                    display: inline-flex;
                    align-items: center;
                    align-self: center;
                    gap: 4px;
                }

                .transcript-filler-options {
                    min-width: max-content;
                    display: inline-flex;
                    align-items: center;
                    align-self: center;
                    gap: 4px;
                }

                .transcript-autocorrect-option {
                    box-sizing: border-box;
                    width: var(--chip-size);
                    min-width: var(--chip-size);
                    max-width: var(--chip-size);
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    aspect-ratio: 1 / 1;
                    padding: 0;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .1);
                    color: var(--muted);
                    font: 700 11px/1 var(--font-mono);
                    letter-spacing: 0;
                    line-height: 1;
                    cursor: pointer;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 auto;
                }

                .transcript-filler-option {
                    box-sizing: border-box;
                    width: auto;
                    min-width: var(--chip-size);
                    max-width: none;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    max-height: var(--chip-size);
                    padding: 0 6px;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .1);
                    color: var(--muted);
                    font: 700 11px/1 var(--font-mono);
                    letter-spacing: 0;
                    line-height: 1;
                    cursor: pointer;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 auto;
                }

                .transcript-autocorrect-option:hover {
                    background: rgba(154, 164, 178, .18);
                    color: var(--text);
                }

                .transcript-filler-option:hover {
                    background: rgba(154, 164, 178, .18);
                    color: var(--text);
                }

                .transcript-autocorrect-option:focus-visible {
                    box-shadow: var(--focus-ring);
                    outline: none;
                }

                .transcript-filler-option:focus-visible {
                    box-shadow: var(--focus-ring);
                    outline: none;
                }

                .transcript-autocorrect-option.is-active {
                    background: var(--accent-softer);
                    color: var(--accent-text);
                }

                .transcript-autocorrect-option.is-mixed {
                    background:
                        linear-gradient(135deg, var(--warning-soft) 0 48%, rgba(154, 164, 178, .1) 48% 52%, var(--warning-soft) 52% 100%);
                    color: var(--warning-text);
                    box-shadow: inset 0 0 0 1px var(--warning-border);
                }

                .transcript-autocorrect-matrix {
                    --matrix-replacement-width: 120px;
                    --matrix-settings-width: 184px;
                    --matrix-columns: minmax(0, 1fr) var(--matrix-replacement-width) var(--matrix-settings-width);
                    --variant-min-width: 112px;
                    box-sizing: border-box;
                    display: grid;
                    gap: 5px;
                    width: 100%;
                    min-width: 0;
                    color: var(--text);
                }

                .transcript-autocorrect-matrix-head,
                .transcript-autocorrect-matrix-row {
                    box-sizing: border-box;
                    display: grid;
                    grid-template-columns: var(--matrix-columns);
                    grid-template-areas: "variants correct settings";
                    align-items: start;
                    gap: 6px;
                    width: 100%;
                    min-width: 0;
                }

                .transcript-autocorrect-matrix-head {
                    padding: 0 6px;
                }

                .transcript-autocorrect-matrix-heading {
                    box-sizing: border-box;
                    display: flex;
                    align-items: center;
                    height: 30px;
                    padding: 0 10px;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .1);
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    line-height: 30px;
                    white-space: nowrap;
                    overflow: hidden;
                    text-overflow: ellipsis;
                }

                .transcript-autocorrect-matrix-variants-heading,
                .transcript-autocorrect-matrix-variants-cell {
                    grid-area: variants;
                }

                .transcript-autocorrect-matrix-correct-heading,
                .transcript-autocorrect-matrix-correct-cell {
                    grid-area: correct;
                    position: relative;
                }

                .transcript-autocorrect-matrix-settings-heading,
                .transcript-autocorrect-matrix-settings-cell {
                    grid-area: settings;
                }

                .transcript-autocorrect-matrix-body {
                    display: grid;
                    gap: 5px;
                    min-width: 0;
                }

                .transcript-autocorrect-matrix-row {
                    padding: 5px;
                    border: 1px solid rgba(154, 164, 178, .08);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .34);
                    transition:
                        border-color .12s ease,
                        background-color .12s ease,
                        box-shadow .12s ease;
                }

                .transcript-autocorrect-matrix-row:hover {
                    background: rgba(154, 164, 178, .045);
                }

                .transcript-autocorrect-matrix-variants-cell,
                .transcript-autocorrect-matrix-correct-cell,
                .transcript-autocorrect-matrix-settings-cell {
                    box-sizing: border-box;
                    display: grid;
                    align-content: start;
                    gap: 5px;
                    min-width: 0;
                }

                .transcript-autocorrect-matrix-cell-label {
                    display: none;
                    color: var(--muted);
                    font-size: 10px;
                    font-weight: 700;
                    line-height: 1;
                    text-transform: uppercase;
                    letter-spacing: .03em;
                }

                .transcript-autocorrect-matrix-variants {
                    display: grid;
                    grid-template-columns: repeat(auto-fit, minmax(min(100%, var(--variant-min-width)), 1fr));
                    align-items: flex-start;
                    gap: 4px;
                    width: 100%;
                    min-width: 0;
                }

                .transcript-autocorrect-matrix-replacement-input {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    padding: 0 10px;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(114, 224, 106, .1);
                    color: var(--text);
                    outline: none;
                    font: 600 12px/normal var(--font);
                }

                .transcript-autocorrect-matrix-row.is-dirty .transcript-autocorrect-matrix-replacement-input {
                    padding-right: 38px;
                }

                .transcript-autocorrect-matrix-replacement-input:focus {
                    background: rgba(114, 224, 106, .16);
                    box-shadow: var(--focus-ring);
                }

                .transcript-autocorrect-matrix-settings {
                    box-sizing: border-box;
                    display: flex;
                    align-items: center;
                    gap: 4px;
                    width: var(--matrix-settings-width);
                    max-width: 100%;
                    height: var(--chip-size);
                    min-width: 0;
                    padding: 0 4px;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .06);
                    white-space: nowrap;
                }

                .transcript-autocorrect-matrix-settings .transcript-autocorrect-options {
                    flex: 0 0 auto;
                }

                .transcript-autocorrect-matrix-save {
                    box-sizing: border-box;
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    position: absolute;
                    right: 4px;
                    bottom: 4px;
                    width: 24px;
                    min-width: 24px;
                    height: 24px;
                    min-height: 24px;
                    padding: 0;
                    border-radius: 6px;
                    font-size: 0;
                    line-height: 1;
                    white-space: nowrap;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    transition:
                        opacity .12s ease,
                        visibility .12s ease;
                }

                .transcript-autocorrect-matrix-save::before {
                    content: '✓';
                    font-size: 14px;
                    font-weight: 800;
                    line-height: 1;
                }

                .transcript-autocorrect-matrix-row:not(.is-dirty) .transcript-autocorrect-matrix-save {
                    visibility: hidden;
                    opacity: 0;
                    pointer-events: none;
                }

                .transcript-autocorrect-matrix-row.is-dirty {
                    border-color: var(--accent-border-soft);
                    background: rgba(114, 224, 106, .045);
                    box-shadow: inset 2px 0 0 var(--accent);
                }

                .transcript-autocorrect-matrix-row.is-dirty .transcript-autocorrect-matrix-save {
                    visibility: visible;
                    opacity: 1;
                    pointer-events: auto;
                }

                .transcript-autocorrect-matrix-row.is-dirty .transcript-autocorrect-matrix-save:disabled {
                    opacity: .55;
                    cursor: default;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item {
                    position: relative;
                    display: block;
                    width: 100%;
                    max-width: none;
                    min-width: 0;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item.is-dirty {
                    box-shadow: none;
                }

                .transcript-autocorrect-matrix-item .transcript-autocorrect-source-input {
                    position: relative;
                    z-index: 0;
                    display: block;
                    box-sizing: border-box;
                    width: 100%;
                    max-width: none;
                    min-width: 0;
                    height: var(--chip-size);
                    min-height: var(--chip-size);
                    padding-right: 32px;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item > button.transcript-autocorrect-delete {
                    position: absolute;
                    top: 50%;
                    right: 4px;
                    transform: translateY(-50%);
                    z-index: 2;
                    width: 24px;
                    min-width: 24px;
                    max-width: 24px;
                    height: 24px;
                    min-height: 24px;
                    max-height: 24px;
                    border: 0;
                    border-radius: 6px;
                    background: transparent;
                    color: var(--muted);
                    opacity: .62;
                    font-size: 13px;
                    font-weight: 600;
                    cursor: pointer;
                    pointer-events: auto;
                    box-shadow: none;
                    transition:
                        opacity .12s ease,
                        color .12s ease,
                        background-color .12s ease,
                        transform .12s ease;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item:hover > button.transcript-autocorrect-delete,
                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item:focus-within > button.transcript-autocorrect-delete {
                    opacity: .8;
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item > button.transcript-autocorrect-delete:hover,
                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item > button.transcript-autocorrect-delete:focus-visible {
                    border: 0;
                    background: var(--danger-soft);
                    color: var(--danger-text);
                    opacity: 1;
                    transform: translateY(-50%) scale(1.08);
                    outline: none;
                    box-shadow: 0 0 0 1px var(--danger-border);
                }

                .transcript-autocorrect-group-items .transcript-autocorrect-matrix-item > button.transcript-autocorrect-delete:active {
                    transform: translateY(-50%) scale(.94);
                }

                .transcript-filler-option.is-active {
                    background: var(--info-soft);
                    color: var(--text);
                }

                .confirm-modal.transcript-regex-help-modal {
                    width: min(720px, 100%);
                    grid-template-rows: auto minmax(4rem, 1fr);
                }

                .transcript-regex-help-body {
                    display: grid;
                    gap: var(--space-3);
                    max-height: 560px;
                    overflow: auto;
                }

                .transcript-regex-help-patterns {
                    display: grid;
                    grid-template-columns: repeat(2, minmax(0, 1fr));
                    gap: 6px;
                }

                .transcript-regex-help-pattern {
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr) auto;
                    align-items: center;
                    gap: 8px;
                    min-width: 0;
                    min-height: 34px;
                    padding: 6px 8px;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .08);
                }

                .transcript-regex-help-pattern.is-plain {
                    grid-template-columns: auto minmax(0, 1fr);
                }

                .transcript-regex-help-token,
                .transcript-regex-help-sample,
                .transcript-regex-help-field {
                    box-sizing: border-box;
                    display: inline-flex;
                    align-items: center;
                    min-width: 0;
                    min-height: 24px;
                    margin: 0;
                    padding: 0 7px;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .14);
                    color: var(--text);
                    font: 700 12px/1 ui-monospace, SFMono-Regular, Consolas, monospace;
                    white-space: nowrap;
                }

                .transcript-regex-help-token {
                    justify-content: center;
                    justify-self: start;
                }

                .transcript-regex-help-desc {
                    min-width: 0;
                    overflow: hidden;
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 500;
                    line-height: 1.2;
                    white-space: nowrap;
                    text-overflow: ellipsis;
                }

                .transcript-regex-help-sample {
                    justify-self: end;
                    max-width: 100%;
                    overflow: hidden;
                    text-overflow: ellipsis;
                }

                .transcript-regex-help-examples {
                    display: grid;
                    gap: 6px;
                }

                .transcript-regex-help-example {
                    display: grid;
                    grid-template-columns: minmax(108px, 0.85fr) minmax(0, 1.2fr) auto minmax(0, 1fr);
                    align-items: center;
                    gap: 8px;
                    min-width: 0;
                    min-height: 34px;
                    padding: 6px 8px;
                    border: none;
                    border-radius: var(--radius-control);
                    background: rgba(154, 164, 178, .08);
                }

                .transcript-regex-help-example-title {
                    min-width: 0;
                    overflow: hidden;
                    color: var(--text);
                    font-size: 12px;
                    font-weight: 700;
                    line-height: 1.2;
                    white-space: nowrap;
                    text-overflow: ellipsis;
                }

                .transcript-regex-help-arrow {
                    color: var(--muted);
                    font-size: 13px;
                    font-weight: 700;
                    line-height: 1;
                }

                .transcript-regex-help-field {
                    width: 100%;
                    overflow: hidden;
                    text-overflow: ellipsis;
                }

                .transcript-autocorrect-help {
                    color: var(--muted);
                    font-size: 13px;
                }

                .space-visual-field {
                    position: relative;
                    display: block;
                    width: 100%;
                    min-width: 0;
                }

                .space-visual-field > input {
                    position: relative;
                    z-index: 1;
                }

                .space-visual-overlay {
                    position: absolute;
                    z-index: 2;
                    inset: 0;
                    overflow: hidden;
                    pointer-events: none;
                    white-space: pre;
                    color: transparent;
                }

                .space-visual-content {
                    display: inline-block;
                    white-space: pre;
                    color: transparent;
                }

                .space-visual-space-run {
                    position: relative;
                    display: inline-block;
                    color: transparent;
                    white-space: pre;
                    vertical-align: baseline;
                }

                .space-visual-space-run::before {
                    content: '';
                    position: absolute;
                    left: .05em;
                    right: .05em;
                    top: 50%;
                    display: inline-grid;
                    place-items: center;
                    height: 1.18em;
                    border: 1px solid var(--info-border);
                    border-radius: var(--radius-pill);
                    background: var(--info-bg);
                    transform: translateY(-50%);
                }

                .space-visual-space-run::after {
                    content: attr(data-space-label);
                    position: absolute;
                    left: 50%;
                    top: 50%;
                    color: var(--info-text);
                    font-family: ui-monospace, SFMono-Regular, Consolas, monospace;
                    font-size: .78em;
                    font-weight: 800;
                    line-height: 1;
                    transform: translate(-50%, -52%);
                }

                .space-visual-space-run.is-counted::after {
                    font-size: .68em;
                }

                .space-visual-tab {
                    min-width: 1.15em;
                }

                .space-visual-tab::after {
                    content: 'tab';
                    width: .92em;
                    font-size: .58em;
                    letter-spacing: 0;
                }

                .transcript-filler-empty,
                .transcript-autocorrect-empty,
                .transcript-style-empty {
                    color: var(--muted);
                    font-size: 13px;
                }

                .subtitle-correction-row {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    flex-wrap: wrap;
                    gap: 8px 16px;
                    padding: 10px 0;
                }

                .subtitle-correction-row + .subtitle-correction-row {
                    border-top: 1px solid var(--border);
                }

                .subtitle-correction-row > .setting-body,
                .subtitle-correction-row > .setting-folder-value {
                    flex: 1 1 220px;
                    min-width: 0;
                }

                .subtitle-correction-row .setting-folder-value {
                    overflow-wrap: anywhere;
                    white-space: normal;
                }

                .subtitle-correction-row .secondary-button {
                    white-space: normal;
                }

        )"
    }
}
