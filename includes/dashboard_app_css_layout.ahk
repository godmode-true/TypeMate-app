; Dashboard WebView CSS: app shell, sidebar, tabs, panels.
class DashboardAppCssLayout {
    static Part() {
        return "
        (
                .nav-icon {
                    width: 18px;
                    height: 18px;
                    stroke: currentColor;
                    stroke-width: 1.7;
                    fill: none;
                    stroke-linecap: round;
                    stroke-linejoin: round;
                    pointer-events: none;
                }

                .dashboard-toolbar-row .dashboard-search-field {
                    position: relative;
                    --search-height: var(--control-height);
                }

                .search-shortcut {
                    position: absolute;
                    top: 50%;
                    right: var(--space-3);
                    transform: translateY(-50%);
                    padding: 2px 6px;
                    color: var(--muted);
                    border: 1px solid var(--line-control);
                    border-radius: 4px;
                    pointer-events: none;
                    font-size: var(--text-caption);
                }

                .dashboard-search-field:focus-within .search-shortcut,
                .dashboard-search-field:has(input:not(:placeholder-shown)) .search-shortcut {
                    display: none;
                }

                @media (max-width: 860px) {
                    .search-shortcut,
                    .tabs .nav-icon {
                        display: none;
                    }

                    .tabs :is(.tab, .nav-extras-toggle) {
                        grid-template-columns: minmax(0, 1fr) auto;
                    }
                }

                .panel:not(#jobPanel) .page-actions > .primary-button:not(:disabled):not(.warning-button),
                .modal-backdrop .primary-button:not(:disabled),
                .job-card[data-card-kind="ready"].is-active .job-card-actions > .primary-button:not(:disabled),
                .job-empty .primary-button {
                    color: var(--primary-text);
                    background: var(--primary-fill);
                    border-color: transparent;
                    box-shadow: none;
                }

                .app .primary-button:not(:disabled):not(.warning-button):hover {
                    color: var(--primary-text);
                    background: var(--primary-hover);
                    border-color: transparent;
                    box-shadow: none;
                }

                .app :is(button, summary):focus-visible {
                    outline: 2px solid var(--accent);
                    outline-offset: 2px;
                }

                .app .danger-button:focus-visible {
                    outline-color: var(--danger-text);
                }

                .app .primary-button:not(:disabled):not(.warning-button) .quick-key-badge {
                    background: rgba(16, 34, 21, .86);
                    color: var(--text);
                }

                .app {
                    --content-pad-x: clamp(16px, round(nearest, 1.4vw, 4px), 24px);
                    --sidebar-pad-x: var(--content-pad-x);
                    --sidebar-pad-y: var(--space-3);
                    --brand-mark-size: var(--control-height);
                    --page-gap: var(--space-4);
                    width: 100%;
                    height: 100%;
                    overflow: hidden;
                    min-height: 100%;
                    display: grid;
                    grid-template-columns: clamp(252px, 20vw, 278px) minmax(0, 1fr);
                    background:
                        linear-gradient(180deg, rgba(255, 255, 255, .035), transparent 280px),
                        var(--bg);
                }

                .sidebar {
                    min-width: 0;
                    min-height: 0;
                    border-right: 1px solid var(--line);
                    display: flex;
                    flex-direction: column;
                    padding: var(--sidebar-pad-y) var(--sidebar-pad-x) var(--content-pad-x);
                    background: var(--panel-sidebar);
                    overflow: auto;
                }

                .brand {
                    display: flex;
                    align-items: center;
                    gap: var(--space-3);
                    flex: none;
                    margin-bottom: calc(var(--sidebar-pad-y) + 1px + var(--page-gap));
                    padding-inline-start: var(--space-1);
                }

                .brand-mark {
                    flex: 0 0 var(--brand-mark-size);
                    width: var(--brand-mark-size);
                    height: var(--brand-mark-size);
                    display: grid;
                    place-items: center;
                    object-fit: contain;
                    color: var(--accent-text);
                }

                .brand-title {
                    min-width: 0;
                    font-weight: var(--font-weight-bold);
                    font-size: 18px;
                    letter-spacing: var(--tracking-normal);
                    overflow-wrap: anywhere;
                }

                .global-progress {
                    width: 100%;
                    display: grid;
                    gap: var(--field-gap);
                    margin: 0 0 var(--section-gap);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel-raised);
                    color: var(--text);
                    text-align: left;
                    cursor: pointer;
                }

                .global-progress.is-hidden {
                    display: none;
                }

                .global-progress:hover {
                    border-color: var(--line-hover);
                    background: var(--surface-hover-strong);
                }

                .global-progress-title {
                    overflow: hidden;
                    color: var(--text);
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-heading);
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .global-progress-text {
                    overflow: hidden;
                    color: var(--muted);
                    font-size: var(--text-eyebrow);
                    line-height: var(--leading-heading);
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .global-progress-bar {
                    height: 6px;
                }

                .tabs {
                    display: flex;
                    flex-direction: column;
                    flex: 1 0 auto;
                    gap: var(--sidebar-tab-gap);
                }

                .nav-group {
                    display: grid;
                    gap: var(--sidebar-tab-gap);
                }

                .nav-extras,
                .nav-utility {
                    margin-top: var(--space-3);
                    padding-top: var(--space-3);
                    border-top: 1px solid var(--divider);
                }

                .nav-utility {
                    margin-top: auto;
                }

                .nav-extras-toggle {
                    list-style: none;
                    cursor: pointer;
                }

                .nav-extras-toggle::-webkit-details-marker {
                    display: none;
                }

                .nav-extras-toggle > .disclosure-chevron {
                    grid-column: -2;
                    justify-self: end;
                }

                .nav-extras-links {
                    margin-top: var(--space-3);
                }

                .nav-group-label {
                    display: flex;
                    align-items: center;
                    min-height: var(--control-height);
                    min-width: 0;
                    padding: 0 var(--space-3);
                    color: var(--hint);
                    font-size: var(--text-micro);
                    font-weight: var(--font-weight-bold);
                    letter-spacing: var(--tracking-normal);
                    text-transform: none;
                    overflow-wrap: anywhere;
                }

                .tab,
                .nav-extras-toggle {
                    min-width: 0;
                    width: 100%;
                    min-height: var(--control-height);
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr) auto;
                    align-items: center;
                    column-gap: var(--space-3);
                    padding-block: 0;
                    padding-inline: var(--space-3);
                    border: 1px solid transparent;
                    border-radius: var(--radius-control);
                    color: var(--muted);
                    background: transparent;
                    font: var(--text-body)/var(--leading-ui) var(--font);
                    text-align: left;
                    transition: border-color .14s ease, background .14s ease, color .14s ease, box-shadow .14s ease;
                }

                .tab > .tab-controls,
                .tab > kbd {
                    grid-column: -2;
                    justify-self: end;
                }

                .tab-label {
                    min-width: 0;
                    display: block;
                    line-height: var(--leading-ui);
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .tab-controls {
                    min-width: 0;
                    display: inline-flex;
                    align-items: center;
                    justify-content: flex-end;
                    gap: var(--space-2);
                    flex: 0 0 auto;
                }

                .tab .archive-tab-label {
                    display: inline-flex;
                    align-items: center;
                }

                .archive-tab-dot {
                    flex: none;
                    width: 6px;
                    height: 6px;
                    margin-inline-start: var(--space-2);
                    border-radius: var(--radius-pill);
                    background: var(--hint);
                }

                .archive-tab-dot.is-hidden {
                    display: none;
                }

                .tab kbd {
                    flex: 0 0 auto;
                    width: var(--keycap-size);
                    min-width: var(--keycap-size);
                    height: var(--keycap-size);
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: 0;
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 12px;
                }

                .tab:hover:not(.active):not(:disabled),
                .nav-extras-toggle:hover {
                    background: var(--surface-hover);
                    border-color: var(--line);
                    color: var(--text-secondary);
                }

                .tab.active {
                    background: var(--accent-softer);
                    border-color: transparent;
                    color: var(--accent-text);
                }

                .tab.active kbd {
                    color: var(--accent-text);
                    border-color: var(--accent-border-soft);
                }

                .tab:focus-visible,
                .nav-extras-toggle:focus-visible {
                    outline: none;
                    border-color: var(--accent-border-soft);
                    box-shadow: var(--focus-ring);
                }

                .feature-switch {
                    position: relative;
                    width: 32px;
                    height: 20px;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 auto;
                }

                .feature-toggle {
                    position: absolute;
                    inset: 0;
                    width: 100%;
                    height: 100%;
                    margin: 0;
                    opacity: 0;
                    cursor: pointer;
                }

                .feature-switch-track {
                    width: 32px;
                    height: 20px;
                    display: block;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-pill);
                    background: var(--surface-input);
                    transition: border-color .14s ease, background .14s ease, box-shadow .14s ease;
                }

                .feature-switch-thumb {
                    width: 14px;
                    height: 14px;
                    display: block;
                    margin: 2px;
                    border-radius: var(--radius-pill);
                    background: var(--muted);
                    box-shadow: 0 2px 6px rgba(0, 0, 0, .35);
                    transform: translateX(0);
                    transition: transform .16s var(--interactive-ease), background .14s ease;
                }

                .feature-toggle:checked + .feature-switch-track {
                    border-color: var(--accent-border);
                    background: rgba(114, 224, 106, .18);
                }

                .feature-toggle:checked + .feature-switch-track .feature-switch-thumb {
                    background: var(--accent);
                    transform: translateX(12px);
                }

                .feature-switch:focus-within .feature-switch-track {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .feature-switch:hover .feature-switch-track {
                    border-color: var(--line-hover);
                }

                .tab:disabled {
                    opacity: .42;
                }

                .workspace {
                    container: workspace / inline-size;
                    display: grid;
                    grid-template-rows: auto minmax(0, 1fr);
                    min-width: 0;
                    min-height: 0;
                }

                .content {
                    min-width: 0;
                    min-height: 0;
                    --search-height: var(--control-height);
                    --search-text-line: var(--control-height);
                    padding-block: var(--page-gap) var(--content-pad-x);
                    overflow: auto;
                    scrollbar-gutter: stable both-edges;
                    scroll-padding-block: var(--page-gap);
                }

                /* Match both toolbar edges even with classic or overlay scrollbars. */
                .content > .panel {
                    width: min(100%, calc(100cqi - 2 * var(--content-pad-x)));
                    margin-inline: auto;
                }

                .app.has-modal-open .content {
                    overflow: hidden;
                    pointer-events: none;
                }

                .dashboard-toolbar {
                    min-width: 0;
                    padding: var(--sidebar-pad-y) var(--content-pad-x);
                    overflow: hidden;
                    border-bottom: 1px solid var(--divider);
                    background: var(--bg);
                }

                .app.has-modal-open .dashboard-toolbar {
                    pointer-events: none;
                }

                .dashboard-toolbar-row {
                    display: flex;
                    flex-wrap: wrap;
                    align-items: center;
                    gap: var(--space-2) var(--space-3);
                }

                .dashboard-wide-search {
                    flex: 1 1 232px;
                    min-width: 0;
                }

                .dashboard-toolbar-actions {
                    min-width: 0;
                }

                .dashboard-toolbar-actions > button {
                    min-width: 0;
                    max-width: 100%;
                    width: auto;
                }

                #dashboardGuide {
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 var(--control-height);
                    width: var(--control-height);
                    height: var(--control-height);
                    padding: 0;
                    color: var(--muted);
                }

                #dashboardGuide:is(:hover, :focus-visible) {
                    color: var(--text);
                }

                .dashboard-toolbar-actions > button[aria-disabled='true'],
                [data-user-config='export'][aria-disabled='true'] {
                    opacity: .65;
                    cursor: default;
                }

                .dashboard-toolbar-feedback.has-message {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: start;
                    gap: var(--space-2);
                    margin-top: var(--space-2);
                    padding: var(--space-2) var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                }

                .dashboard-toolbar-feedback p {
                    margin: 0;
                    overflow: auto;
                    overflow-wrap: anywhere;
                    white-space: pre-line;
                    color: var(--text-secondary);
                    font-size: var(--text-body-secondary);
                    line-height: var(--leading-secondary);
                }

                .dashboard-toolbar-feedback.has-message p {
                    padding: 6px 0 6px 24px;
                    max-height: min(24vh, 144px);
                    color: var(--accent-text);
                }

                .dashboard-toolbar-feedback.has-message p.is-error {
                    color: var(--danger-text);
                }

                .dashboard-toolbar-feedback.has-message p.is-progress {
                    color: var(--info-text);
                }

                .dashboard-search-field {
                    display: block;
                    width: 100%;
                    min-width: 0;
                }

                .dashboard-search-field input {
                    width: 100%;
                }

                .dashboard-search-results {
                    order: 1;
                    flex: 1 0 100%;
                    min-width: 0;
                    max-height: min(28vh, 288px);
                    overflow: auto;
                    padding: var(--space-2);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel-sidebar);
                }

                .dashboard-search-results ul {
                    display: grid;
                    gap: 4px;
                    margin: 0;
                    padding: 0;
                    list-style: none;
                }

                .dashboard-search-results .dashboard-search-result {
                    width: 100%;
                    height: auto;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) fit-content(38%);
                    align-items: center;
                    padding-block: var(--space-2);
                    gap: 4px var(--space-3);
                    text-align: left;
                    line-height: 1.35;
                    overflow-wrap: anywhere;
                }

                .dashboard-search-result small {
                    color: var(--muted);
                    justify-self: end;
                    text-align: right;
                }

                .dashboard-search-result:focus-visible,
                .dashboard-search-target:focus {
                    outline: 2px solid var(--accent-border-soft);
                    outline-offset: -2px;
                }

                .is-dashboard-search-hidden {
                    display: none !important;
                }

                .app.has-modal-open .sidebar {
                    pointer-events: none;
                }

                .panel {
                    min-width: 0;
                    display: grid;
                    align-content: start;
                    gap: var(--page-gap);
                }

                :is(#jobPanel, #namesPanel) {
                    min-height: 100%;
                    grid-template-rows: max-content 1fr;
                }

                .panel.is-hidden {
                    display: none;
                }

                .panel:focus {
                    outline: none;
                }

                .panel > :is(header, section, fieldset, form, div) {
                    width: 100%;
                    max-width: none;
                    min-width: 0;
                }

                .page-header {
                    display: flex;
                    min-height: var(--control-height);
                    align-items: center;
                    justify-content: space-between;
                    flex-wrap: wrap;
                    gap: var(--space-3) var(--space-6);
                    margin-bottom: 0;
                }

                .page-header > div {
                    min-width: 0;
                }

                .page-heading {
                    flex: 1 1 220px;
                    min-width: 0;
                }

                .page-title-row {
                    max-width: 100%;
                }

                h1 {
                    margin: 0;
                    font-size: var(--text-page-title);
                    font-weight: var(--font-weight-bold);
                    line-height: var(--leading-display);
                    letter-spacing: var(--tracking-tight);
                    overflow-wrap: anywhere;
                }

                .page-heading > p {
                    margin: var(--space-1) 0 0;
                }

                .section-message.settings-message {
                    box-sizing: border-box;
                    min-width: 0;
                    max-width: 100%;
                    margin: 0;
                    line-height: var(--leading-caption);
                    overflow-wrap: anywhere;
                    white-space: pre-line;
                    max-height: min(24vh, 144px);
                    overflow: auto;
                }

                .section-message.settings-message:not(:empty) {
                    display: block;
                    height: auto;
                    padding: 6px var(--space-3) 6px 34px;
                    border: 1px solid rgba(114, 224, 106, .22);
                    border-radius: 10px;
                    background-color: rgba(114, 224, 106, .06);
                    background-image: linear-gradient(115deg, color-mix(in srgb, currentColor 7%, transparent), transparent 85%);
                    box-shadow: inset 0 1px rgba(255, 255, 255, .05);
                    color: var(--accent-text);
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-semibold);
                }

                :is(.section-message.settings-message, .dashboard-toolbar-feedback p):not(:empty) {
                    position: relative;
                    text-wrap: pretty;
                }

                :is(.section-message.settings-message, .dashboard-toolbar-feedback p):not(:empty)::before {
                    content: '';
                    position: absolute;
                    top: calc(6px + .5lh - 8px);
                    left: 10px;
                    width: 16px;
                    height: 16px;
                    border-radius: 50%;
                    background: currentColor;
                    mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath fill-rule='evenodd' d='M0 0H16V16H0ZM3 8L6.6 11.6 13 5.2 11.7 3.9 6.6 9 4.3 6.7Z'/%3E%3C/svg%3E") center / contain;
                }

                :is(.section-message.settings-message, .dashboard-toolbar-feedback p).is-error:not(:empty)::before {
                    mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath fill-rule='evenodd' d='M0 0H16V16H0ZM7 3H9V9H7ZM7 10.5H9V12.5H7Z'/%3E%3C/svg%3E") center / contain;
                }

                :is(.section-message.settings-message, .dashboard-toolbar-feedback p).is-progress:not(:empty)::before {
                    background: conic-gradient(transparent, currentColor);
                    mask: radial-gradient(circle closest-side, transparent 65%, black 72%);
                }

                .dashboard-toolbar-feedback.has-message p:not(:empty)::before {
                    left: 0;
                }

                .section-message.settings-message:empty {
                    display: none;
                    border: 0;
                    padding: 0;
                    min-height: 0;
                    height: 0;
                }

                .section-message.settings-message.is-error {
                    border-color: rgba(255, 102, 102, .32);
                    background-color: var(--danger-soft);
                    color: var(--danger-text);
                }

                .section-message.settings-message.is-progress {
                    border-color: var(--info-border);
                    background-color: var(--info-soft);
                    color: var(--info-text);
                }

                p {
                    margin: 0;
                    color: var(--muted);
                    overflow-wrap: anywhere;
                }

                .field-as-placeholder {
                    position: relative;
                    gap: 0;
                }

                input[type='search'] {
                    appearance: none;
                    -webkit-appearance: none;
                    margin: 0;
                }

                input[type='search']::-webkit-search-decoration,
                input[type='search']::-webkit-search-cancel-button,
                input[type='search']::-webkit-search-results-button {
                    display: none;
                }

                input::placeholder,
                textarea::placeholder {
                    color: var(--hint);
                    opacity: 1;
                }

                .search-field input[type='search'],
                input[type='search'].search-input {
                    width: 100%;
                    min-width: 0;
                    height: var(--search-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-4);
                    background: var(--surface-input);
                    color: var(--text);
                    font: var(--text-body)/var(--leading-ui) var(--font);
                    outline: none;
                    transition: border-color .12s ease, box-shadow .12s ease;
                }

                .search-field input[type='search']:focus,
                input[type='search'].search-input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .status {
                    min-width: 108px;
                    color: var(--muted);
                    font-size: 13px;
                    white-space: nowrap;
                }

                .page-header > .status {
                    min-height: var(--control-height);
                    align-self: center;
                }

                .page-header .page-actions .status {
                    align-self: center;
                }

                .page-actions {
                    min-width: 0;
                    min-height: var(--brand-mark-size);
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-3);
                    margin-top: 0;
                }

                .ui-card {
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel);
                    color: var(--text);
                    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .02);
                    transition: border-color .12s ease, background .12s ease, opacity .12s ease, box-shadow .12s ease;
                }

                .ui-card--raised {
                    box-shadow: var(--card-shadow);
                }

                .ui-card:hover {
                    border-color: var(--line-hover);
                }

                .panel-intro {
                    margin: 0;
                    color: var(--text-secondary);
                    font-size: var(--text-body-secondary);
                    line-height: var(--leading-body);
                    max-width: var(--prose-max-width);
                    overflow-wrap: anywhere;
                }

                .panel-intro strong {
                    color: var(--text-primary);
                    font-weight: var(--font-weight-semibold);
                }

                .panel-section-note {
                    margin: calc(var(--space-2) * -1) 0 var(--space-2);
                    color: var(--text-secondary);
                    font-size: var(--text-body-secondary);
                    line-height: var(--leading-secondary);
                    max-width: var(--prose-max-width);
                    overflow-wrap: anywhere;
                }

                .panel-toolbar {
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    padding: var(--toolbar-padding);
                    min-height: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background:
                        linear-gradient(180deg, rgba(255, 255, 255, .025), transparent),
                        rgba(15, 18, 23, .68);
                    box-shadow: var(--toolbar-shadow);
                }

                .panel-toolbar-group {
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    gap: var(--space-2);
                    flex-wrap: wrap;
                }

                .panel-toolbar-group--end {
                    margin-left: auto;
                }

        )"
    }
}
