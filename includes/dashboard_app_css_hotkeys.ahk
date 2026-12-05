; Dashboard WebView CSS: hotkeys panel.
class DashboardAppCssHotkeys {
    static Part() {
        return "
        (
                .hotkey-row.is-hotkey-match {
                    border-color: var(--accent);
                    box-shadow: 0 0 0 1px color-mix(in srgb, var(--accent) 45%, transparent);
                    background: color-mix(in srgb, var(--accent) 10%, transparent);
                }

                #hotkeyPreviewChip:not(.is-hidden) {
                    color: var(--accent);
                }

                .hotkeys-toolbar {
                    min-width: 0;
                    margin-bottom: 0;
                    align-items: center;
                }

                .hotkeys-toolbar .hotkey-search {
                    flex: 1 1 360px;
                    max-width: min(520px, 100%);
                }

                .hotkeys-toolbar .secondary-button {
                    flex: 0 0 auto;
                    align-self: center;
                }

                .hotkey-search {
                    min-width: min(280px, 100%);
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotkey-search.field-as-placeholder {
                    gap: 0;
                }

                .hotkey-search input {
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding-inline: var(--space-4);
                    padding-block: 0;
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                    font: 14px/1 var(--font);
                }

                .hotkey-search input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .danger-button,
                .hotkey-reset {
                    border-color: var(--danger-border);
                    color: var(--danger-text);
                }

                .danger-button:hover,
                .danger-button:focus-visible,
                .hotkey-reset:hover,
                .hotkey-reset:focus-visible {
                    border-color: var(--danger);
                    background: var(--danger-soft);
                    color: var(--danger-text);
                }

                .primary-button.warning-button {
                    border-color: var(--warning-border-strong);
                    background: linear-gradient(180deg, rgba(255, 209, 102, .95), rgba(234, 179, 8, .92));
                    color: #1a1408;
                }

                .primary-button.warning-button:hover,
                .primary-button.warning-button:focus-visible {
                    border-color: var(--warning);
                    background: linear-gradient(180deg, #ffe08a, #f0c14a);
                    color: #1a1408;
                }

                .primary-button.warning-button:disabled {
                    opacity: .55;
                }

                .hotkey-list {
                    display: grid;
                    gap: var(--space-2);
                }

                .hotkey-group {
                    display: grid;
                    gap: 0;
                    margin: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .42);
                    overflow: hidden;
                }

                .hotkey-group.is-hidden {
                    display: none;
                }

                .hotkey-group-toggle {
                    box-sizing: border-box;
                    width: 100%;
                    min-height: 0;
                    height: auto;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    column-gap: var(--space-2);
                    margin: 0;
                    padding: var(--space-2) var(--space-2) var(--space-2) var(--space-3);
                    border: 0;
                    border-bottom: 1px solid transparent;
                    border-radius: 0;
                    background: rgba(20, 24, 31, .72);
                    color: var(--text);
                    text-align: left;
                    cursor: pointer;
                    font: 700 13px/1.2 var(--font);
                    letter-spacing: 0;
                    text-transform: none;
                    transition: border-color .14s ease, background .14s ease, box-shadow .14s ease;
                }

                .hotkey-group:not(.is-collapsed) > .hotkey-group-toggle {
                    border-bottom-color: var(--divider-soft);
                }

                .hotkey-group-toggle:hover {
                    background: rgba(24, 28, 36, .88);
                }

                .hotkey-group-toggle:focus-visible {
                    outline: none;
                    box-shadow: inset 0 0 0 1px var(--accent-border-soft);
                }

                .hotkey-group-title {
                    grid-column: 1;
                    justify-self: start;
                    min-width: 0;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                    font-size: 12px;
                    font-weight: 700;
                    letter-spacing: .04em;
                }

                .hotkey-group-meta {
                    grid-column: 2;
                    justify-self: end;
                    display: inline-flex;
                    align-items: center;
                    gap: var(--space-2);
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 600;
                }

                .hotkey-group-count {
                    box-sizing: border-box;
                    width: auto;
                    min-width: var(--compact-toggle-size);
                    height: var(--compact-toggle-size);
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: 0 4px;
                    background: var(--surface-input);
                    font-variant-numeric: tabular-nums;
                    font-size: 11px;
                    line-height: 1;
                }

                .hotkey-group-icon {
                    position: relative;
                    box-sizing: border-box;
                    width: var(--compact-toggle-size);
                    height: var(--compact-toggle-size);
                    flex: 0 0 auto;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    color: transparent;
                    font-size: 0;
                    line-height: 0;
                }

                .hotkey-group-icon::before {
                    content: '';
                    position: absolute;
                    left: 50%;
                    top: 50%;
                    width: 7px;
                    height: 7px;
                    border-right: 2px solid var(--text);
                    border-bottom: 2px solid var(--text);
                    transform: translate(-50%, -70%) rotate(45deg);
                    transition: transform .16s var(--interactive-ease);
                }

                .hotkey-group:not(.is-collapsed) .hotkey-group-icon::before {
                    transform: translate(-50%, -30%) rotate(225deg);
                }

                .hotkey-group-body {
                    display: grid;
                    gap: var(--space-2);
                    padding: var(--space-3);
                }

                .hotkey-group-body[hidden] {
                    display: none;
                }

                .hotkey-row {
                    min-height: 0;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) minmax(220px, auto);
                    align-items: center;
                    gap: var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--space-3);
                    background: var(--panel);
                    box-shadow: none;
                    transition: border-color .12s ease, background .12s ease, opacity .12s ease;
                }

                .hotkey-row:hover {
                    border-color: var(--line-hover);
                }

                .hotkey-row.is-custom {
                    border-color: rgba(114, 224, 106, .55);
                    background: var(--accent-card-bg);
                }

                .hotkey-row.is-capturing {
                    border-color: var(--accent);
                    box-shadow: 0 0 0 2px rgba(114, 224, 106, .15), 0 12px 28px var(--shadow);
                }

                .hotkey-row.is-saving {
                    opacity: .72;
                }

                .hotkey-row.is-hidden {
                    display: none;
                }

                .hotkey-title-line {
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    margin-bottom: var(--space-1);
                }

                .hotkey-title-line h3 {
                    margin: 0;
                    font-size: 15px;
                    line-height: 1.25;
                    letter-spacing: 0;
                }

                .hotkey-context {
                    flex: 0 0 auto;
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-pill);
                    padding: var(--pill-padding-tight);
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.1;
                }

                .hotkey-default {
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotkey-description {
                    margin-bottom: var(--space-1);
                    color: var(--muted);
                    font-size: 12px;
                    line-height: var(--line-height-tight);
                }

                .hotkey-default kbd,
                .hotkey-capture kbd {
                    font-size: 12px;
                }

                .hotkey-default kbd {
                    min-width: var(--keycap-size);
                    min-height: var(--keycap-size);
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: var(--kbd-padding);
                    background: var(--surface-input);
                    color: var(--muted);
                }

                .hotkey-controls {
                    display: flex;
                    justify-content: flex-end;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .hotkey-capture {
                    min-width: 136px;
                }

                .hotkey-capture kbd {
                    color: var(--muted);
                }

                .hotkey-row.is-capturing .hotkey-capture {
                    border-color: var(--accent);
                    color: var(--accent);
                }

        )"
    }
}
