; Shared WebView2 design tokens and reusable UI styles for dashboard and dialogs.
class UiWebView {
    ; Resolve only static templates, before inserting any user data.
    static ExpandIconPaths(template) {
        static paths := Map(
            "jobsPanel", "M3 10v4M7 6v12M12 3v18M17 7v10M21 10v4",
            "hotstringsPanel", "M3 5h14M3 10h8M3 15h6M13 14h8m-4-4 4 4-4 4",
            "namesPanel", "M15 21v-2a5 5 0 0 0-5-5H7a5 5 0 0 0-5 5v2M8.5 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8M16 4a3.5 3.5 0 0 1 0 6.5M18 14a5 5 0 0 1 4 5v2",
            "mediaPanel", "M3 10v5M7 6v13M11 9v7M15 13v5M20 14v1M18 2q0 5 5 5-5 0-5 5 0-5-5-5 5 0 5-5Z",
            "vscodePanel", "M8 5 2 12l6 7m8-14 6 7-6 7M14 4l-4 16",
            "hotkeysPanel", "M4 5h16q2 0 2 2v10q0 2-2 2H4q-2 0-2-2V7q0-2 2-2M6 9h.2m3.8 0h.2m3.8 0h.2m3.8 0h.2M6 12h.2m3.8 0h.2m3.8 0h.2m3.8 0h.2M8 15h8",
            "dependenciesPanel", "M3 7l9-5 9 5v10l-9 5-9-5zM3 7l9 5 9-5M12 12v10M7 5l9 5",
            "settingsPanel", "M3 6h4m4 0h10M3 12h11m4 0h3M3 18h6m4 0h8M7 4h4v4H7zM14 10h4v4h-4zM9 16h4v4H9z",
            "archivePanel", "M3 4h18v5H3zM5 9v11h14V9m-9 4h4",
            "addName", "M14 21v-2q0-5-6-5t-6 5v2M12 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0M18 7v6m-3-3h6",
            "nameDictionary", "M4 19V5a2 2 0 0 1 2-2h13v18H6a2 2 0 1 1 0-4h13M8 3v14M12 8h4m-4 4h3",
            "importFile", "M3 15v5h18v-5M12 3v12m-5-5 5 5 5-5",
            "exportFile", "M3 15v5h18v-5M12 15V3M7 8l5-5 5 5",
            "reset", "M9 4 4 9l5 5M4 9h10a5.5 5.5 0 0 1 0 11H9"
        )
        for key, path in paths
            template := StrReplace(template, "__ICON_" key "__", path)
        return template
    }

    static DesignTokensCss() {
        return "
        (
                :root {
                    color-scheme: dark;
                    --bg: #111318;
                    --panel: #181b22;
                    --panel-2: #20242d;
                    --panel-raised: #171b22;
                    --panel-sidebar: #14171d;
                    --panel-nested: #141820;
                    --text: #eef2f7;
                    --text-primary: var(--text);
                    --text-secondary: #b4bdc9;
                    --muted: #9aa4b2;
                    --font: 'Segoe UI', system-ui, sans-serif;
                    --font-mono: 'Cascadia Mono', 'Consolas', 'Segoe UI Mono', monospace;
                    --line: #2a303a;
                    --line-strong: #303844;
                    --line-control: #343b47;
                    --line-hover: #3b4452;
                    --accent: #72e06a;
                    --accent-2: #37b24d;
                    --accent-text: #9cf28f;
                    --primary-fill: #8fe286;
                    --primary-hover: #a3ec9a;
                    --primary-text: #102215;
                    --brand-mark-size: 42px;
                    --accent-border: rgba(114, 224, 106, .72);
                    --accent-border-soft: rgba(114, 224, 106, .55);
                    --accent-soft: rgba(114, 224, 106, .14);
                    --accent-softer: rgba(114, 224, 106, .08);
                    --warning: #ffd166;
                    --warning-solid: #eab308;
                    --warning-text: #ffe0a3;
                    --warning-border: rgba(255, 205, 86, .46);
                    --warning-border-strong: rgba(234, 179, 56, .52);
                    --warning-soft: rgba(255, 205, 86, .08);
                    --warning-bg: rgba(234, 179, 56, .72);
                    --warning-gradient-start: rgba(234, 179, 56, .12);
                    --warning-gradient-end: rgba(234, 179, 56, .04);
                    --danger: #ff6b6b;
                    --danger-text: #ff9b9b;
                    --danger-border: rgba(255, 102, 102, .48);
                    --danger-soft: rgba(255, 102, 102, .08);
                    --info: #8dc7ff;
                    --info-border: rgba(128, 166, 255, .55);
                    --info-border-strong: rgba(128, 166, 255, .78);
                    --info-soft: rgba(57, 91, 170, .32);
                    --info-bg: rgba(57, 91, 170, .4);
                    --info-text: #e0e8ff;
                    --state-cancelled: #d2d8e2;
                    --progress-start: #49c95f;
                    --progress-end: #9bf36f;
                    --surface-input: #0f1217;
                    --surface-hover: #151a22;
                    --surface-hover-strong: #1b2029;
                    --surface-embed: #11151c;
                    --surface-black: #06080c;
                    --surface-modal: #151922;
                    --surface-overlay: rgba(15, 18, 23, .72);
                    --surface-overlay-muted: rgba(15, 18, 23, .42);
                    --table-line: #242b35;
                    --accent-card-bg: linear-gradient(180deg, rgba(114, 224, 106, .11), rgba(114, 224, 106, .035)), var(--panel);
                    --accent-card-bg-soft: linear-gradient(180deg, var(--accent-soft), rgba(114, 224, 106, .04)), var(--panel);
                    --warning-card-bg: linear-gradient(180deg, var(--warning-gradient-start), var(--warning-gradient-end)), var(--panel);
                    --prose-max-width: 72ch;
                    --font-weight-normal: 400;
                    --font-weight-medium: 500;
                    --font-weight-semibold: 600;
                    --font-weight-bold: 700;
                    --font-weight-heavy: 800;
                    --text-micro: 10px;
                    --text-eyebrow: 11px;
                    --text-caption: 12px;
                    --text-body-secondary: 13px;
                    --text-body: 14px;
                    --text-title-sm: clamp(14px, 1.2vw, 15px);
                    --text-title-md: clamp(17px, 1.4vw, 18px);
                    --text-title-lg: 22px;
                    --text-page-title: clamp(22px, 2vw, 26px);
                    --text-modal-title: clamp(18px, 1.35vw, 22px);
                    --leading-display: 1.12;
                    --leading-title: 1.2;
                    --leading-heading: 1.25;
                    --leading-body: 1.5;
                    --leading-secondary: 1.45;
                    --leading-caption: 1.35;
                    --leading-ui: 1;
                    --line-height-tight: var(--leading-caption);
                    --tracking-tight: -0.01em;
                    --tracking-normal: 0;
                    --tracking-wide: 0.04em;
                    --tracking-wider: 0.08em;
                    --toast-text: #b9f7b4;
                    --radius-card: 8px;
                    --radius-control: 6px;
                    --radius-pill: 999px;
                    --divider: rgba(42, 48, 58, .72);
                    --divider-soft: rgba(42, 48, 58, .55);
                    --control-height: 38px;
                    --search-height: calc(var(--control-height) + 8px);
                    --chip-height: 32px;
                    --chip-size: var(--chip-height);
                    --spoiler-toggle-size: 24px;
                    --spoiler-header-pad: 8px;
                    --spoiler-header-height: calc(var(--spoiler-toggle-size) + var(--spoiler-header-pad) * 2);
                    --group-toggle-height: 46px;
                    --control-height-sm: 34px;
                    --control-font-size: var(--text-body);
                    --control-font-weight: var(--font-weight-semibold);
                    --control-pad-block-end: 0;
                    --control-text-shift: 0px;
                    --compact-toggle-size: var(--chip-size);
                    --control-text-line: var(--control-height);
                    --control-text-line-sm: var(--control-height-sm);
                    --chip-text-line: var(--chip-height);
                    --search-text-line: var(--search-height);
                    --icon-button-size: var(--control-height);
                    --icon-glyph-size: calc(var(--icon-button-size) * 0.55);
                    --space-1: 4px;
                    --space-2: 8px;
                    --space-3: 12px;
                    --space-4: 16px;
                    --space-5: 20px;
                    --space-6: 24px;
                    --space-7: 32px;
                    --content-pad-x: clamp(16px, 2.2vw, 30px);
                    --content-pad-y: var(--sidebar-pad-y);
                    --page-gap: clamp(12px, 1.5vw, 16px);
                    --section-gap: clamp(8px, 1.2vw, 12px);
                    --row-gap: clamp(8px, 1.1vw, 10px);
                    --grid-gap: clamp(10px, 1.5vw, 14px);
                    --field-gap: 6px;
                    --card-padding: clamp(14px, 1.6vw, 16px);
                    --toolbar-padding: var(--space-2) var(--space-3);
                    --modal-padding: var(--space-5);
                    --modal-backdrop-padding: var(--modal-padding);
                    --modal-gap: var(--space-3);
                    --modal-inset-padding: var(--space-3);
                    --hotstring-preview-gap: var(--space-2);
                    --hotstring-preview-line-height: 20px;
                    --hotstring-preview-line-gap: 4px;
                    --hotstring-demo-line-count: 1;
                    --hotstring-preview-status-height: 0px;
                    --hotstring-preview-frame-height: calc(var(--hotstring-preview-line-height) * var(--hotstring-demo-line-count) + var(--hotstring-preview-line-gap) * max(0, var(--hotstring-demo-line-count) - 1));
                    --hotstring-preview-body-gap: var(--hotstring-preview-gap);
                    --hotstring-preview-hint-font-size: 11px;
                    --hotstring-preview-hint-line-height: 1.35;
                    --hotstring-preview-hint-lines: 2;
                    --hotstring-preview-hint-height: calc(var(--hotstring-preview-hint-font-size) * var(--hotstring-preview-hint-line-height) * var(--hotstring-preview-hint-lines));
                    --hotstring-preview-body-height: calc(var(--hotstring-preview-frame-height) + var(--hotstring-preview-body-gap) + var(--hotstring-preview-hint-height));
                    --control-padding: 0 var(--control-pad-inline);
                    --control-padding-wide: 0 var(--control-pad-inline-wide);
                    --control-padding-sm: 0 10px;
                    --control-pad-inline: var(--space-4);
                    --control-pad-inline-wide: clamp(14px, 1.6vw, 16px);
                    --select-arrow-padding: 52px;
                    --select-arrow-right-a: 24px;
                    --select-arrow-right-b: 18px;
                    --pill-padding: var(--space-1) var(--space-2);
                    --pill-padding-tight: 2px 7px;
                    --kbd-padding: 2px 6px;
                    --keycap-size: 20px;
                    --keycap-font: 'Cascadia Mono', 'Consolas', 'Segoe UI Mono', monospace;
                    --quick-key-gap: var(--space-2);
                    --quick-key-inset: var(--space-4);
                    --quick-key-visual-offset: 0;
                    --quick-key-label-shift: -1px;
                    --shell-quick-key-width: calc(var(--keycap-size) + var(--quick-key-gap));
                    --list-header-padding: var(--space-2) var(--space-4);
                    --table-cell-padding: var(--space-2) var(--space-3);
                    --empty-padding: var(--modal-padding);
                    --scroll-gutter: var(--space-1);
                    --sidebar-pad-x: var(--space-4);
                    --sidebar-pad-y: var(--space-7);
                    --sidebar-tab-pad-y: var(--space-2);
                    --sidebar-tab-pad-x: var(--space-4);
                    --sidebar-tab-gap: var(--space-2);
                    --focus-ring: 0 0 0 2px rgba(114, 224, 106, .18);
                    --elevation-1: 0 8px 20px rgba(0, 0, 0, .22);
                    --elevation-2: 0 12px 28px var(--shadow);
                    --card-shadow: var(--elevation-2);
                    --toolbar-shadow: var(--elevation-1);
                    --modal-shadow: 0 24px 70px rgba(0, 0, 0, .55);
                    --interactive-hover-y: -.75px;
                    --interactive-press-y: .35px;
                    --interactive-ease: cubic-bezier(.22, 1, .36, 1);
                    --z-modal: 1000;
                    --z-dropdown: 1200;
                    --z-tooltip: 1300;
                    --hotstring-action-width: 84px;
                    --hotstring-actions-content-width: 176px;
                    --hotstring-actions-width: 220px;
                    --hotstring-row-grid: minmax(92px, 180px) minmax(180px, 360px) minmax(132px, 172px) minmax(var(--hotstring-actions-width), max-content);
                    --dialog-padding: var(--space-4);
                    --hint: #8994a4;
                    --inline-suggest-color: var(--hint);
                    --inline-suggest-opacity: 0.72;
                    --inline-suggest-badge-gap: 10px;
                    --inline-suggest-badge-height: 18px;
                    --inline-suggest-badge-padding: 0 6px;
                    --inline-suggest-badge-border: 1px solid rgba(154, 164, 178, .28);
                    --inline-suggest-badge-bg: rgba(154, 164, 178, .08);
                    --inline-suggest-badge-radius: 4px;
                    --inline-suggest-badge-font-size: var(--text-eyebrow);
                    --inline-suggest-badge-font-weight: var(--font-weight-semibold);
                    --feature-disabled-opacity: .42;
                    --feature-disabled-saturate: .55;
                    --shadow: rgba(0, 0, 0, .35);
                    --bp-wide: 1320px;
                    --bp-desktop: 1180px;
                    --bp-tablet: 860px;
                    --bp-sidebar-stack: 760px;
                    --bp-compact: 640px;
                    --bp-narrow: 520px;
                    --bp-minimal: 420px;
                }
        )"
    }

    static BaseDocumentCss() {
        return "
        (
                * {
                    box-sizing: border-box;
                    scrollbar-width: thin;
                    scrollbar-color: rgba(154, 164, 178, .5) rgba(15, 18, 23, .38);
                }

                *::-webkit-scrollbar {
                    width: 10px;
                    height: 10px;
                }

                *::-webkit-scrollbar-track {
                    border-radius: 999px;
                    background: rgba(15, 18, 23, .38);
                }

                *::-webkit-scrollbar-thumb {
                    border: 2px solid rgba(15, 18, 23, .38);
                    border-radius: 999px;
                    background: rgba(154, 164, 178, .5);
                }

                *::-webkit-scrollbar-thumb:hover {
                    background: rgba(185, 194, 208, .68);
                }

                *::-webkit-scrollbar-corner {
                    background: transparent;
                }

                html, body {
                    width: 100%;
                    height: 100%;
                    margin: 0;
                    background: var(--bg);
                    color: var(--text);
                    font: var(--text-body)/var(--leading-secondary) var(--font);
                    -webkit-font-smoothing: antialiased;
                }

                button,
                input,
                select {
                    font: inherit;
                }

                input,
                select,
                textarea {
                    max-width: 100%;
                }

                button {
                    margin: 0;
                    appearance: none;
                    -webkit-appearance: none;
                    min-width: 0;
                    letter-spacing: 0;
                    line-height: 1;
                    vertical-align: middle;
                }

                kbd,
                .quick-key-badge {
                    box-sizing: border-box;
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    line-height: 1;
                    text-align: center;
                    letter-spacing: 0;
                    font-family: var(--keycap-font);
                    font-variant-numeric: tabular-nums;
                }

                button:not(:disabled),
                select:not(:disabled),
                summary,
                [role='button'],
                input[type='checkbox']:not(:disabled),
                input[type='radio']:not(:disabled) {
                    cursor: pointer;
                }

                button:disabled,
                select:disabled,
                input[type='checkbox']:disabled,
                input[type='radio']:disabled {
                    cursor: default;
                }
        )"
    }

    static ButtonComponentsCss() {
        return "
        (
                .primary-button,
                .secondary-button,
                .topic-action,
                .topic-manage,
                .hotstring-action,
                .hotkey-reset,
                .hotkey-capture {
                    box-sizing: border-box;
                    min-height: var(--control-height);
                    height: var(--control-height);
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    gap: var(--space-2);
                    border-radius: var(--radius-control);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    font: var(--control-font-weight) var(--control-font-size)/1 var(--font);
                    text-align: center;
                    white-space: nowrap;
                    cursor: pointer;
                    transition: border-color .12s ease, background .12s ease, color .12s ease, opacity .12s ease;
                }

                .primary-button {
                    border: 1px solid var(--accent-border-soft);
                    padding-inline: var(--control-pad-inline-wide);
                    background: linear-gradient(180deg, rgba(114, 224, 106, .18), rgba(114, 224, 106, .08));
                    color: var(--text);
                }

                .primary-button:hover,
                .primary-button:focus-visible {
                    border-color: var(--accent);
                    background: linear-gradient(180deg, rgba(114, 224, 106, .22), rgba(114, 224, 106, .11));
                    color: var(--text);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .secondary-button,
                .topic-action,
                .topic-manage,
                .hotstring-action,
                .hotkey-reset,
                .hotkey-capture {
                    border: 1px solid var(--line-control);
                    background: var(--panel-2);
                    color: var(--text);
                }

                .secondary-button:hover,
                .secondary-button:focus-visible,
                .topic-action:hover,
                .topic-action:focus-visible,
                .topic-manage:hover,
                .topic-manage:focus-visible,
                .hotstring-action:hover,
                .hotstring-action:focus-visible,
                .hotkey-reset:hover,
                .hotkey-reset:focus-visible,
                .hotkey-capture:hover,
                .hotkey-capture:focus-visible {
                    border-color: var(--accent);
                    background: var(--surface-hover);
                    outline: none;
                    box-shadow: var(--focus-ring);
                }

                .primary-button:disabled,
                .secondary-button:disabled,
                .topic-action:disabled,
                .hotstring-action:disabled,
                .hotkey-reset:disabled,
                .hotkey-capture:disabled {
                    cursor: default;
                    opacity: .45;
                }

                .quick-key-row {
                    display: inline-flex;
                    align-items: center;
                    gap: var(--quick-key-gap);
                    flex: 0 0 auto;
                    line-height: 1;
                    min-height: 0;
                }

                button[data-quick-key] {
                    align-items: center;
                    justify-content: center;
                    gap: 0;
                    line-height: 1;
                }

                button[data-quick-key] .quick-key-badge {
                    box-sizing: border-box;
                    flex: 0 0 auto;
                    display: inline-grid;
                    place-items: center;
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
                    flex: 0 0 auto;
                    margin: 0;
                    padding: 0;
                    line-height: 1;
                    transform: translateY(var(--quick-key-label-shift));
                }

                .quick-key-badge {
                    flex: 0 0 auto;
                    width: var(--keycap-size);
                    min-width: var(--keycap-size);
                    height: var(--keycap-size);
                    border: 1px solid var(--line-control);
                    border-radius: 5px;
                    padding: 0;
                    background: var(--surface-input);
                    color: var(--muted);
                    font-size: 10px;
                    font-weight: 700;
                    text-transform: uppercase;
                }

                .quick-key-badge.is-inactive {
                    opacity: .42;
                }

                button[data-quick-action] {
                    gap: var(--quick-key-gap);
                }

                .search-input-shell > .quick-key-badge {
                    position: absolute;
                    left: var(--quick-key-inset);
                    top: 50%;
                    z-index: 3;
                    transform: translateY(-50%);
                    pointer-events: none;
                }
        )"
    }

    static SelectButtonCss() {
        return "
        (
                select.dashboard-native-select {
                    position: fixed;
                    left: -9999px;
                    width: 1px;
                    height: 1px;
                    min-width: 1px;
                    max-width: 1px;
                    min-height: 1px;
                    margin: -1px;
                    border: 0;
                    padding: 0;
                    overflow: hidden;
                    clip: rect(0, 0, 0, 0);
                    clip-path: inset(50%);
                    white-space: nowrap;
                    opacity: 0;
                    pointer-events: none;
                    appearance: none;
                    -webkit-appearance: none;
                }

                .dashboard-select-button {
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    display: inline-flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--space-2);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    font: 14px/1.2 var(--font);
                    line-height: 1.2;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                    text-align: left;
                    transition: border-color .12s ease, background .12s ease, color .12s ease, opacity .12s ease;
                }

                .dashboard-select-button:hover,
                .dashboard-select-button:focus,
                .dashboard-select-button.is-open {
                    border-color: var(--accent);
                    background: var(--surface-hover);
                    box-shadow: var(--focus-ring);
                }

                .dashboard-select-button:disabled,
                .dashboard-select-button.is-disabled {
                    cursor: default;
                    opacity: .55;
                    box-shadow: none;
                }

                .dashboard-select-button-label {
                    flex: 1 1 auto;
                    align-self: center;
                    min-width: 0;
                    height: auto;
                    display: flex;
                    align-items: center;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                    line-height: 1.2;
                    transform: none;
                }

                .dashboard-select-button::after {
                    content: '';
                    flex: 0 0 var(--icon-glyph-size);
                    align-self: center;
                    width: var(--icon-glyph-size);
                    height: var(--icon-glyph-size);
                    margin: 0;
                    border: 0;
                    background-color: currentColor;
                    opacity: .82;
                    -webkit-mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath fill='black' d='M4.25 6.25 8 10l3.75-3.75'/%3E%3C/svg%3E") center / contain no-repeat;
                    mask: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath fill='black' d='M4.25 6.25 8 10l3.75-3.75'/%3E%3C/svg%3E") center / contain no-repeat;
                    transform: none;
                    transition: transform .12s ease;
                }

                .dashboard-select-button.is-open::after {
                    transform: rotate(180deg);
                }
        )"
    }

    static SelectLayerCss() {
        return "
        (
                .dashboard-select-layer {
                    position: fixed;
                    left: 0;
                    top: 0;
                    z-index: var(--z-dropdown);
                    display: none;
                    min-width: 180px;
                    max-width: calc(100vw - 16px);
                    overflow-y: auto;
                    overflow-x: hidden;
                    scrollbar-gutter: stable;
                    border: 1px solid rgba(72, 84, 100, .94);
                    border-radius: var(--radius-control);
                    padding: 6px;
                    background:
                        linear-gradient(180deg, rgba(255, 255, 255, .04), transparent 72px),
                        rgba(15, 18, 23, .98);
                    box-shadow: 0 22px 54px rgba(0, 0, 0, .58), inset 0 1px 0 rgba(255, 255, 255, .035);
                }

                .dashboard-select-layer.is-open {
                    display: grid;
                    gap: var(--space-1);
                    align-content: start;
                    justify-items: stretch;
                }

                .dashboard-select-option,
                .dashboard-select-group-label {
                    min-width: 0;
                    width: 100%;
                    border-radius: var(--radius-control);
                    padding: 8px 10px;
                    line-height: 1.25;
                    overflow-wrap: anywhere;
                    text-align: left;
                }

                .dashboard-select-option {
                    border: 0;
                    background: transparent;
                    color: var(--text);
                    cursor: pointer;
                }

                .dashboard-select-option:hover,
                .dashboard-select-option.is-active {
                    background: var(--surface-hover-strong);
                }

                .dashboard-select-option.is-selected {
                    background: var(--accent-soft);
                    color: var(--accent-text);
                }

                .dashboard-select-option:disabled {
                    color: var(--muted);
                    cursor: default;
                    opacity: .55;
                }

                .dashboard-select-group-label {
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    text-transform: none;
                }
        )"
    }

    static DragScrollCss() {
        return "
        (
                [data-ui-drag-scroll] {
                    overscroll-behavior-inline: contain;
                    touch-action: pan-y;
                    cursor: grab;
                    scroll-behavior: auto;
                }

                [data-ui-drag-scroll].is-ui-drag-armed,
                [data-ui-drag-scroll].is-ui-drag-scrolling,
                [data-ui-drag-scroll].is-ui-drag-armed *,
                [data-ui-drag-scroll].is-ui-drag-scrolling * {
                    cursor: grabbing !important;
                }

                [data-ui-drag-scroll].is-ui-drag-armed,
                [data-ui-drag-scroll].is-ui-drag-armed *,
                [data-ui-drag-scroll].is-ui-drag-scrolling,
                [data-ui-drag-scroll].is-ui-drag-scrolling * {
                    -webkit-user-select: none !important;
                    user-select: none !important;
                }
        )"
    }

    static PaintToggleCss() {
        return "
        (
                [data-ui-paint-toggle].is-ui-paint-armed,
                [data-ui-paint-toggle].is-ui-paint-toggling,
                [data-ui-paint-toggle].is-ui-paint-armed *,
                [data-ui-paint-toggle].is-ui-paint-toggling * {
                    -webkit-user-select: none !important;
                    user-select: none !important;
                }

                [data-ui-paint-toggle].is-ui-paint-toggling [data-ui-paint-toggle-item] {
                    cursor: pointer !important;
                }
        )"
    }

    static DragScrollScript() {
        return "
        (
                function installUiDragScroll(root) {
                    root = root || document;
                    if (!root || root.__typeMateDragScrollInstalled) {
                        return;
                    }
                    root.__typeMateDragScrollInstalled = true;

                    var dragState = null;
                    var dragFrame = 0;
                    var queuedScrollLeft = 0;
                    var suppressedClick = null;
                    var dragThreshold = 5;

                    function dragScrollElement(target) {
                        if (!target || !target.closest) {
                            return null;
                        }
                        var element = target.closest('[data-ui-drag-scroll]');
                        if (!element) {
                            return null;
                        }
                        if (root.nodeType === 1 && !root.contains(element)) {
                            return null;
                        }
                        return element;
                    }

                    function dragScrollExcluded(target, element) {
                        if (!target || !target.closest) {
                            return false;
                        }
                        var excluded = target.closest('input, textarea, select, [contenteditable="true"], [data-ui-drag-scroll-ignore]');
                        return !!(excluded && element.contains(excluded));
                    }

                    function flushDragScroll() {
                        dragFrame = 0;
                        if (!dragState) {
                            return;
                        }
                        dragState.element.scrollLeft = queuedScrollLeft;
                    }

                    function queueDragScroll(scrollLeft) {
                        queuedScrollLeft = scrollLeft;
                        if (!dragFrame) {
                            dragFrame = requestAnimationFrame(flushDragScroll);
                        }
                    }

                    function finishDragScroll(event, cancelled) {
                        if (!dragState || (event && event.pointerId != null && event.pointerId !== dragState.pointerId)) {
                            return;
                        }

                        var state = dragState;
                        dragState = null;
                        if (dragFrame) {
                            cancelAnimationFrame(dragFrame);
                            dragFrame = 0;
                            state.element.scrollLeft = queuedScrollLeft;
                        }
                        state.element.classList.remove('is-ui-drag-armed', 'is-ui-drag-scrolling');
                        if (state.moved && !cancelled) {
                            suppressedClick = {
                                element: state.element,
                                expiresAt: Date.now() + 500
                            };
                        }
                        try {
                            if (state.element.hasPointerCapture(state.pointerId)) {
                                state.element.releasePointerCapture(state.pointerId);
                            }
                        } catch (error) {
                        }
                    }

                    root.addEventListener('pointerdown', function (event) {
                        if (!event.isPrimary || event.button !== 0 || event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) {
                            return;
                        }
                        suppressedClick = null;
                        finishDragScroll(null, true);
                        var element = dragScrollElement(event.target);
                        if (!element || dragScrollExcluded(event.target, element)) {
                            return;
                        }
                        if (element.scrollWidth <= element.clientWidth + 1) {
                            return;
                        }

                        dragState = {
                            element: element,
                            pointerId: event.pointerId,
                            startX: event.clientX,
                            startY: Number(event.clientY) || 0,
                            startScrollLeft: element.scrollLeft,
                            moved: false
                        };
                        queuedScrollLeft = element.scrollLeft;
                        element.classList.add('is-ui-drag-armed');
                    }, true);

                    root.addEventListener('pointermove', function (event) {
                        if (!dragState || event.pointerId !== dragState.pointerId) {
                            return;
                        }
                        if ((event.buttons & 1) === 0) {
                            finishDragScroll(event, true);
                            return;
                        }
                        if (dragState.element.classList
                            && dragState.element.classList.contains
                            && dragState.element.classList.contains('is-ui-paint-toggling')) {
                            finishDragScroll(event, true);
                            return;
                        }
                        var deltaX = event.clientX - dragState.startX;
                        var deltaY = (Number(event.clientY) || 0) - dragState.startY;
                        if (!dragState.moved) {
                            if (Math.abs(deltaX) < dragThreshold || Math.abs(deltaX) <= Math.abs(deltaY)) {
                                return;
                            }
                        }
                        if (!dragState.moved) {
                            dragState.moved = true;
                            dragState.element.classList.add('is-ui-drag-scrolling');
                            try {
                                dragState.element.setPointerCapture(event.pointerId);
                            } catch (error) {
                            }
                        }
                        event.preventDefault();
                        queueDragScroll(dragState.startScrollLeft - deltaX);
                    }, { capture: true, passive: false });

                    root.addEventListener('pointerup', function (event) {
                        finishDragScroll(event, false);
                    }, true);
                    root.addEventListener('pointercancel', function (event) {
                        finishDragScroll(event, true);
                    }, true);
                    root.addEventListener('lostpointercapture', function (event) {
                        finishDragScroll(event, true);
                    }, true);

                    root.addEventListener('click', function (event) {
                        if (!suppressedClick) {
                            return;
                        }
                        if (Date.now() > suppressedClick.expiresAt) {
                            suppressedClick = null;
                            return;
                        }
                        if (!suppressedClick.element.contains(event.target)) {
                            suppressedClick = null;
                            return;
                        }
                        suppressedClick = null;
                        event.preventDefault();
                        event.stopImmediatePropagation();
                    }, true);

                    window.addEventListener('blur', function () {
                        finishDragScroll(null, true);
                    });
                }
        )"
    }

    static PaintToggleScript() {
        return "
        (
                function installUiPaintToggle(root) {
                    root = root || document;
                    if (!root || root.__typeMatePaintToggleInstalled) {
                        return;
                    }
                    root.__typeMatePaintToggleInstalled = true;

                    var paintState = null;
                    var suppressedClick = null;
                    var paintThreshold = 5;

                    function paintContainer(target) {
                        if (!target || !target.closest) {
                            return null;
                        }
                        var container = target.closest('[data-ui-paint-toggle]');
                        if (!container) {
                            return null;
                        }
                        if (root.nodeType === 1 && !root.contains(container)) {
                            return null;
                        }
                        return container;
                    }

                    function paintItem(target, container) {
                        if (!target || !target.closest || !container) {
                            return null;
                        }
                        var item = target.closest('[data-ui-paint-toggle-item]');
                        return item && container.contains(item) ? item : null;
                    }

                    function paintItemCheckbox(item) {
                        if (!item) {
                            return null;
                        }
                        if (item.matches && item.matches('input[type="checkbox"]')) {
                            return item;
                        }
                        return item.querySelector ? item.querySelector('input[type="checkbox"]') : null;
                    }

                    function paintItemState(item) {
                        if (!item || item.disabled || (item.getAttribute && item.getAttribute('aria-disabled') === 'true')) {
                            return null;
                        }
                        var checkbox = paintItemCheckbox(item);
                        if (checkbox) {
                            return checkbox.disabled ? null : !!checkbox.checked;
                        }
                        if (!item.getAttribute || item.getAttribute('aria-pressed') == null) {
                            return null;
                        }
                        var pressed = item.getAttribute('aria-pressed');
                        return pressed === 'true' ? true : (pressed === 'false' ? false : null);
                    }

                    function paintItemExcluded(target, item) {
                        if (!target || !target.closest || !item) {
                            return false;
                        }
                        var ignored = target.closest('[data-ui-paint-toggle-ignore]');
                        return !!(ignored && item.contains(ignored));
                    }

                    function dispatchPaintInput(checkbox, type) {
                        checkbox.dispatchEvent(new Event(type, { bubbles: true }));
                    }

                    function applyPaintState(item, pressed) {
                        var current = paintItemState(item);
                        if (current == null || current === pressed) {
                            return false;
                        }
                        var checkbox = paintItemCheckbox(item);
                        if (checkbox) {
                            checkbox.checked = pressed;
                            dispatchPaintInput(checkbox, 'input');
                            dispatchPaintInput(checkbox, 'change');
                            return true;
                        }
                        if (typeof item.click === 'function') {
                            item.click();
                            return true;
                        }
                        return false;
                    }

                    function paintItemAtPoint(state, clientX, clientY) {
                        var doc = state.container.ownerDocument || (root.nodeType === 9 ? root : document);
                        if (!doc || typeof doc.elementFromPoint !== 'function') {
                            return null;
                        }
                        return paintItem(doc.elementFromPoint(clientX, clientY), state.container);
                    }

                    function paintItemsAlongPath(state, clientX, clientY) {
                        var deltaX = clientX - state.lastX;
                        var deltaY = clientY - state.lastY;
                        var distance = Math.max(Math.abs(deltaX), Math.abs(deltaY));
                        var steps = Math.max(1, Math.min(160, Math.ceil(distance / 8)));
                        for (var step = 1; step <= steps; step += 1) {
                            var progress = step / steps;
                            var item = paintItemAtPoint(state,
                                state.lastX + deltaX * progress,
                                state.lastY + deltaY * progress);
                            if (item) {
                                applyPaintState(item, state.pressed);
                            }
                        }
                        state.lastX = clientX;
                        state.lastY = clientY;
                    }

                    function dispatchPaintEnd(state) {
                        try {
                            state.container.dispatchEvent(new CustomEvent('ui-paint-toggle-end', {
                                bubbles: true,
                                detail: { pressed: state.pressed }
                            }));
                        } catch (error) {
                        }
                    }

                    function finishPaint(event, cancelled) {
                        if (!paintState || (event && event.pointerId != null && event.pointerId !== paintState.pointerId)) {
                            return;
                        }
                        var state = paintState;
                        paintState = null;
                        state.container.classList.remove('is-ui-paint-armed', 'is-ui-paint-toggling');
                        if (state.started) {
                            dispatchPaintEnd(state);
                        }
                        if (state.started && !cancelled) {
                            suppressedClick = {
                                container: state.container,
                                expiresAt: Date.now() + 500
                            };
                        }
                        try {
                            if (state.container.hasPointerCapture(state.pointerId)) {
                                state.container.releasePointerCapture(state.pointerId);
                            }
                        } catch (error) {
                        }
                    }

                    root.addEventListener('pointerdown', function (event) {
                        if (!event.isPrimary || event.button !== 0 || event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) {
                            return;
                        }
                        if (event.pointerType && event.pointerType !== 'mouse') {
                            return;
                        }
                        suppressedClick = null;
                        finishPaint(null, true);
                        var container = paintContainer(event.target);
                        var item = paintItem(event.target, container);
                        if (!container || !item || paintItemExcluded(event.target, item)) {
                            return;
                        }
                        var initialState = paintItemState(item);
                        if (initialState == null) {
                            return;
                        }
                        paintState = {
                            container: container,
                            pointerId: event.pointerId,
                            startX: Number(event.clientX) || 0,
                            startY: Number(event.clientY) || 0,
                            lastX: Number(event.clientX) || 0,
                            lastY: Number(event.clientY) || 0,
                            initialItem: item,
                            pressed: !initialState,
                            started: false
                        };
                        container.classList.add('is-ui-paint-armed');
                    }, true);

                    root.addEventListener('pointermove', function (event) {
                        if (!paintState || event.pointerId !== paintState.pointerId) {
                            return;
                        }
                        if ((event.buttons & 1) === 0) {
                            finishPaint(event, true);
                            return;
                        }
                        var deltaX = (Number(event.clientX) || 0) - paintState.startX;
                        var deltaY = (Number(event.clientY) || 0) - paintState.startY;
                        if (!paintState.started) {
                            if (Math.max(Math.abs(deltaX), Math.abs(deltaY)) < paintThreshold) {
                                return;
                            }
                            if (Math.abs(deltaY) <= Math.abs(deltaX)) {
                                finishPaint(event, true);
                                return;
                            }
                            paintState.started = true;
                            paintState.container.classList.add('is-ui-paint-toggling');
                            try {
                                paintState.container.setPointerCapture(event.pointerId);
                            } catch (error) {
                            }
                            applyPaintState(paintState.initialItem, paintState.pressed);
                        }
                        event.preventDefault();
                        paintItemsAlongPath(paintState,
                            Number(event.clientX) || 0,
                            Number(event.clientY) || 0);
                    }, { capture: true, passive: false });

                    root.addEventListener('pointerup', function (event) {
                        finishPaint(event, false);
                    }, true);
                    root.addEventListener('pointercancel', function (event) {
                        finishPaint(event, true);
                    }, true);
                    root.addEventListener('lostpointercapture', function (event) {
                        finishPaint(event, true);
                    }, true);

                    root.addEventListener('click', function (event) {
                        if (!suppressedClick) {
                            return;
                        }
                        if (Date.now() > suppressedClick.expiresAt) {
                            suppressedClick = null;
                            return;
                        }
                        if (!suppressedClick.container.contains(event.target)) {
                            suppressedClick = null;
                            return;
                        }
                        suppressedClick = null;
                        event.preventDefault();
                        event.stopImmediatePropagation();
                    }, true);

                    window.addEventListener('blur', function () {
                        finishPaint(null, true);
                    });
                }
        )"
    }

    static DialogShellCss() {
        return "
        (

                html, body {
                    background:
                        linear-gradient(180deg, rgba(255, 255, 255, .035), transparent),
                        var(--bg);
                }

                html {
                    overflow-x: hidden;
                    overflow-y: auto;
                    overscroll-behavior: contain;
                }

                body {
                    height: auto;
                }

                main {
                    width: 100%;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr);
                    gap: var(--space-2);
                    padding: var(--dialog-padding);
                    box-sizing: border-box;
                    align-content: start;
                }

                header {
                    min-width: 0;
                }

                header h1 {
                    margin: 0;
                    font-size: 22px;
                    line-height: 1.2;
                    color: var(--text);
                }

                header p,
                .file-name {
                    margin: var(--space-1) 0 0;
                    overflow: hidden;
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.35;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .body {
                    min-height: 0;
                    display: grid;
                    align-content: start;
                    gap: var(--space-3);
                    border-top: 1px solid var(--line);
                    padding-top: var(--space-3);
                }

                .content {
                    min-height: 0;
                    overflow: auto;
                    display: grid;
                    gap: var(--space-3);
                    padding-right: var(--space-1);
                }

                form {
                    min-height: 0;
                    display: grid;
                    gap: 8px;
                    align-content: start;
                }

                label {
                    display: grid;
                    gap: 4px;
                    color: var(--muted);
                    font-size: 13px;
                    min-width: 0;
                }

                .field-title {
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 700;
                }

                footer {
                    display: flex;
                    flex-direction: row;
                    flex-wrap: wrap;
                    justify-content: space-between;
                    align-items: center;
                    gap: var(--space-2);
                    margin: 0;
                    border-top: 1px solid var(--line);
                    padding-top: var(--space-2);
                    padding-bottom: 0;
                }

                .footer-actions {
                    display: flex;
                    align-items: center;
                    gap: 8px;
                    min-width: 0;
                }

                .footer-actions:only-child,
                .footer-actions--fill {
                    flex: 1 1 100%;
                    width: 100%;
                }

                .footer-actions:only-child > .primary:only-child,
                .footer-actions--fill > .primary {
                    flex: 1 1 auto;
                    width: 100%;
                    min-width: 0;
                }

                .message {
                    margin-left: auto;
                    align-self: center;
                    color: var(--muted);
                    font-size: 13px;
                }

                .message.is-error {
                    color: var(--danger);
                }

                .badge {
                    width: max-content;
                    max-width: 100%;
                    border: 1px solid rgba(114, 224, 106, .4);
                    border-radius: var(--radius-control);
                    padding: 6px 10px;
                    background: rgba(114, 224, 106, .1);
                    color: var(--accent);
                    font: 700 13px/1.25 Segoe UI, system-ui, sans-serif;
                }

                .card {
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: rgba(15, 19, 26, .72);
                    padding: 14px;
                    display: grid;
                    gap: var(--space-3);
                }

                .input-shell {
                    position: relative;
                    width: 100%;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    overflow: hidden;
                }

                .input-shell:focus-within {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                input[type='text'],
                input[type='number'],
                input:not([type]) {
                    width: 100%;
                    height: var(--control-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: 0 var(--space-3);
                    background: var(--surface-input);
                    color: var(--text);
                    font: 15px/var(--control-height) Segoe UI, system-ui, sans-serif;
                    outline: none;
                }

                input[type='text']:focus,
                input[type='number']:focus,
                input:not([type]):focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .inline-hint,
                .input-shell input {
                    position: absolute;
                    inset: 0;
                    width: 100%;
                    height: 100%;
                    border: 0;
                    padding: 0 var(--space-3);
                    font-size: 17px;
                    font-family: Segoe UI, system-ui, sans-serif;
                    line-height: var(--control-height);
                    white-space: pre;
                }

                .inline-hint {
                    display: flex;
                    align-items: center;
                    pointer-events: none;
                    overflow: hidden;
                    white-space: pre;
                }

                .input-shell input {
                    background: transparent;
                    caret-color: var(--text);
                    outline: none;
                }

                button,
                button.secondary {
                    min-width: 104px;
                    min-height: var(--control-height-sm);
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding-sm);
                    background: var(--panel-2);
                    color: var(--text);
                    font: 600 13px/1 Segoe UI, system-ui, sans-serif;
                    cursor: pointer;
                    transition: border-color .12s ease, background .12s ease, color .12s ease, opacity .12s ease;
                }

                button.primary:not(:disabled):not(.danger) {
                    background: var(--primary-fill);
                    border-color: transparent;
                    color: var(--primary-text);
                }

                button.danger {
                    border-color: var(--danger-border);
                    color: var(--danger-text);
                }

                button:disabled {
                    border-color: rgba(125, 144, 169, .16);
                    background: rgba(26, 32, 42, .55);
                    color: var(--muted);
                    cursor: default;
                    opacity: 1;
                }

                button:not(:disabled):hover,
                button:not(:disabled):focus {
                    border-color: var(--accent);
                    outline: none;
                }

                button.primary:not(:disabled):not(.danger):hover {
                    background: var(--primary-hover);
                }

                button:not(:disabled):focus-visible {
                    outline: 2px solid var(--accent);
                    outline-offset: 2px;
                }

        )"
    }

    static ObserveDialogHeightScript() {
        return "
        (
        (() => {
            const main = document.querySelector('main');
            let previousHeight = 0;
            function reportHeight() {
                const height = Math.ceil(main.getBoundingClientRect().height * window.devicePixelRatio);
                if (height > 0 && height !== previousHeight) {
                    previousHeight = height;
                    chrome.webview.postMessage('layout|' + height);
                }
            }
            new ResizeObserver(reportHeight).observe(main);
            window.addEventListener('resize', reportHeight);
        })();
        )"
    }

    static InlineSuggestionCss() {
        return "
        (
                /* --- Inline suggestions: VS Code ghost text + Tab badge --- */
                .inline-completion-field {
                    position: relative;
                    display: block;
                    width: 100%;
                    min-width: 0;
                }

                .inline-completion-field > input {
                    display: block;
                }

                .inline-completion-field > .inline-hint {
                    position: absolute;
                    inset: 0;
                    z-index: 1;
                    box-sizing: border-box;
                    display: flex;
                    align-items: center;
                    white-space: pre;
                }

                .inline-hint {
                    pointer-events: none;
                    overflow: hidden;
                }

                .inline-hint-line {
                    display: inline-flex;
                    align-items: center;
                    flex-wrap: nowrap;
                    white-space: inherit;
                    line-height: 1;
                    will-change: transform;
                }

                .inline-hint-line[hidden] {
                    display: none !important;
                }

                .inline-hint-prefix,
                .inline-hint .completion {
                    flex: 0 0 auto;
                    line-height: 1;
                }

                .inline-hint-prefix {
                    color: transparent;
                    -webkit-text-fill-color: transparent;
                }

                .inline-hint .completion {
                    color: var(--inline-suggest-color);
                    -webkit-text-fill-color: var(--inline-suggest-color);
                    opacity: var(--inline-suggest-opacity);
                }

                .inline-hint .tab-badge,
                .inline-hint .inline-tab-badge {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    flex: 0 0 auto;
                    height: var(--inline-suggest-badge-height);
                    margin-inline-start: var(--inline-suggest-badge-gap);
                    padding: var(--inline-suggest-badge-padding);
                    border: var(--inline-suggest-badge-border);
                    border-radius: var(--inline-suggest-badge-radius);
                    background: var(--inline-suggest-badge-bg);
                    color: var(--inline-suggest-color);
                    font: var(--inline-suggest-badge-font-weight) var(--inline-suggest-badge-font-size)/1 var(--font);
                    line-height: 1;
                    pointer-events: none;
                }

                .inline-hint .tab-badge[hidden],
                .inline-hint .inline-tab-badge[hidden] {
                    display: none;
                }

        )"
    }

    static InlineCompletionScript() {
        return "
        (
            function inlineCompletionKey(value) {
                return value.normalize('NFC').toLowerCase().replace(/ё/g, 'е');
            }

            function inlineCompletionTail(typed, replacement) {
                if (replacement.length > typed.length &&
                    inlineCompletionKey(replacement.slice(0, typed.length)) === inlineCompletionKey(typed))
                    return replacement.slice(typed.length);
                return replacement === typed ? '' : ' → ' + replacement;
            }

            function canPreviewInlineCompletion(input) {
                return document.activeElement === input && !input.disabled && !input.readOnly
                    && input.selectionStart === input.value.length && input.selectionEnd === input.value.length;
            }

            function isInlineCompletionKey(event, arrowRight = false) {
                return !event.defaultPrevented && !event.isComposing && event.keyCode !== 229
                    && !event.shiftKey && !event.ctrlKey && !event.altKey && !event.metaKey
                    && (event.key === 'Tab' || (arrowRight && event.key === 'ArrowRight'));
            }

            function attachInlineInputCompletion(input, getCompletion, options = {}) {
                const hint = options.hint || document.createElement('span');
                const line = document.createElement('span');
                const prefix = document.createElement('span');
                const tail = document.createElement('span');
                const badge = document.createElement('span');
                hint.classList.add('inline-hint');
                hint.setAttribute('aria-hidden', 'true');
                line.className = 'inline-hint-line';
                prefix.className = 'inline-hint-prefix';
                tail.className = 'completion';
                badge.className = 'tab-badge';
                badge.textContent = 'Tab';
                line.append(prefix, tail, badge);
                hint.replaceChildren(line);
                if (!options.hint) input.closest('.inline-completion-field').append(hint);
                input.setAttribute('aria-autocomplete', options.mode || 'inline');

                let composing = false;
                let accepted = '';
                let displayed = '';
                let source = '';

                function syncScroll() {
                    line.style.transform = 'translateX(' + (-input.scrollLeft) + 'px)';
                }

                function align() {
                    if (options.hint) return;
                    const style = getComputedStyle(input);
                    hint.style.fontFamily = style.fontFamily;
                    hint.style.fontSize = style.fontSize;
                    hint.style.fontWeight = style.fontWeight;
                    hint.style.fontStyle = style.fontStyle;
                    hint.style.letterSpacing = style.letterSpacing;
                    hint.style.paddingLeft = 'calc(' + style.paddingLeft + ' + ' + style.borderLeftWidth + ')';
                    hint.style.paddingRight = 'calc(' + style.paddingRight + ' + ' + style.borderRightWidth + ')';
                }

                function refresh() {
                    const value = input.value;
                    const next = !composing && value && value !== accepted && canPreviewInlineCompletion(input)
                        ? getCompletion(value) : '';
                    const visible = next && next !== value && (input.maxLength < 0 || next.length <= input.maxLength);
                    source = value;
                    displayed = visible ? next : '';
                    line.hidden = !displayed;
                    if (displayed) {
                        if (prefix.textContent !== value) prefix.textContent = value;
                        const completion = inlineCompletionTail(value, displayed);
                        if (tail.textContent !== completion) tail.textContent = completion;
                        syncScroll();
                        const right = hint.getBoundingClientRect().right - (parseFloat(getComputedStyle(hint).paddingRight) || 0);
                        if (tail.getBoundingClientRect().left + 4 >= right) {
                            displayed = '';
                            line.hidden = true;
                        }
                    }
                    if (displayed) {
                        input.setAttribute('aria-keyshortcuts', 'Tab');
                    } else {
                        input.removeAttribute('aria-keyshortcuts');
                    }
                    if (options.onVisibility) options.onVisibility(!!displayed);
                }

                input.addEventListener('focus', function () { align(); refresh(); });
                input.addEventListener('blur', refresh);
                input.addEventListener('input', function (event) {
                    if (input.value !== accepted) accepted = '';
                    if (!event.isComposing) refresh();
                });
                input.addEventListener('compositionstart', function () { composing = true; refresh(); });
                input.addEventListener('compositionend', function () { composing = false; refresh(); });
                input.addEventListener('select', refresh);
                input.addEventListener('selectionchange', refresh);
                input.addEventListener('scroll', syncScroll);
                input.addEventListener('keydown', function (event) {
                    if (composing || !isInlineCompletionKey(event, options.arrowRight) ||
                        !displayed || source !== input.value || !canPreviewInlineCompletion(input))
                        return;
                    event.preventDefault();
                    accepted = displayed;
                    input.value = accepted;
                    input.setSelectionRange(accepted.length, accepted.length);
                    input.dispatchEvent(new Event('input', { bubbles: true }));
                    if (options.onAccept) options.onAccept();
                });
                if (document.activeElement === input) align();
                refresh();
                return refresh;
            }
        )"
    }

    static FoundationCss() {
        return this.DesignTokensCss()
            . this.BaseDocumentCss()
            . this.ButtonComponentsCss()
            . this.SelectLayerCss()
            . this.DragScrollCss()
            . this.PaintToggleCss()
            . this.InlineSuggestionCss()
    }

    static StylesForDialog() {
        return this.DesignTokensCss()
            . this.BaseDocumentCss()
            . this.ButtonComponentsCss()
            . this.SelectButtonCss()
            . this.SelectLayerCss()
            . this.DragScrollCss()
            . this.PaintToggleCss()
            . this.InlineSuggestionCss()
            . this.DialogShellCss()
    }
}
