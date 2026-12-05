; Dashboard WebView CSS: shared primitives (visibility, inputs, chips, surfaces).
class DashboardAppCssPrimitives {
    static Part() {
        return "
        (
                /* --- Visibility --- */
                .app [hidden] {
                    display: none !important;
                }
                .visually-hidden {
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

                /* --- Action bars --- */
                .action-bar {
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .action-bar--end {
                    justify-content: flex-end;
                }

                /* --- Status chips --- */
                .status-chip {
                    box-sizing: border-box;
                    display: inline-grid;
                    place-items: center;
                    min-height: var(--chip-height);
                    padding-block: 0;
                    padding-inline: var(--space-3);
                    border-radius: var(--radius-pill);
                    background: var(--surface-input);
                    font-size: 12px;
                    line-height: 1;
                    text-align: center;
                    white-space: nowrap;
                }

                /* --- Accent / warning card surfaces --- */
                .surface-accent {
                    border-color: var(--accent-border-soft);
                    background: var(--accent-card-bg);
                }

                .surface-accent-strong {
                    border-color: var(--accent-border);
                    background: var(--accent-card-bg);
                }

                .surface-warning {
                    border-color: var(--warning-border-strong);
                    background: var(--warning-card-bg);
                }

                /* --- Form control base --- */
                .control-input {
                    box-sizing: border-box;
                    width: 100%;
                    min-width: 0;
                    height: var(--control-height);
                    margin: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding-block: 0;
                    padding-inline: var(--control-pad-inline);
                    background: var(--surface-input);
                    color: var(--text);
                    font: 14px/1 var(--font);
                    outline: none;
                }

                .control-input:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .control-input--search {
                    height: var(--search-height);
                    padding-inline: var(--space-4);
                }

                .disclosure-chevron {
                    display: inline-grid;
                    place-items: center;
                    width: var(--keycap-size);
                    height: var(--keycap-size);
                    color: var(--muted);
                }

                .disclosure-chevron::before {
                    content: '';
                    width: 7px;
                    height: 7px;
                    border-right: 1.5px solid currentColor;
                    border-bottom: 1.5px solid currentColor;
                    transform: translateY(-2px) rotate(45deg);
                }

                details[open] > summary > .disclosure-chevron::before {
                    transform: translateY(2px) rotate(225deg);
                }

                /* --- Accordion section headers --- */
                .accordion-header {
                    box-sizing: border-box;
                    width: 100%;
                    min-height: 0;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    column-gap: var(--space-2);
                    padding: var(--space-2);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: rgba(20, 24, 31, .72);
                    color: var(--text);
                    text-align: left;
                    cursor: pointer;
                    font: 700 13px/1.2 var(--font);
                    letter-spacing: 0;
                    text-transform: none;
                    transition: border-color .14s ease, background .14s ease, box-shadow .14s ease;
                }

                .accordion-header:hover {
                    background: rgba(24, 28, 36, .88);
                }

                .accordion-header:focus-visible {
                    outline: none;
                    box-shadow: inset 0 0 0 1px var(--accent-border-soft);
                }

                .accordion-header__title {
                    grid-column: 1;
                    justify-self: start;
                    min-width: 0;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .accordion-header__meta {
                    grid-column: 2;
                    justify-self: end;
                    display: inline-flex;
                    align-items: center;
                    gap: var(--space-2);
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 600;
                }

                .accordion-chevron {
                    position: relative;
                    box-sizing: border-box;
                    flex: 0 0 auto;
                    width: var(--compact-toggle-size);
                    height: var(--compact-toggle-size);
                    min-width: var(--compact-toggle-size);
                    min-height: var(--compact-toggle-size);
                    border: 1px solid var(--line-control);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    color: transparent;
                    font-size: 0;
                    line-height: 0;
                }

                .accordion-chevron::before {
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

                .is-expanded > .accordion-header .accordion-chevron::before,
                .accordion-header[aria-expanded='true'] .accordion-chevron::before {
                    transform: translate(-50%, -30%) rotate(225deg);
                }

                /* --- Collapse toggles (shared geometric plus/minus, no font metrics) --- */
                .help-details > summary::after,
                .transcript-autocorrect-help > summary::after,
                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label::after,
                .vscode-settings-group-toggle::after {
                    content: '';
                    box-sizing: border-box;
                    flex: 0 0 var(--spoiler-toggle-size);
                    align-self: center;
                    justify-self: end;
                    width: var(--spoiler-toggle-size);
                    height: var(--spoiler-toggle-size);
                    min-width: var(--spoiler-toggle-size);
                    min-height: var(--spoiler-toggle-size);
                    max-width: var(--spoiler-toggle-size);
                    max-height: var(--spoiler-toggle-size);
                    aspect-ratio: 1 / 1;
                    margin: 0;
                    padding: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background-color: var(--surface-input);
                    background-image:
                        linear-gradient(var(--muted), var(--muted)),
                        linear-gradient(var(--muted), var(--muted));
                    background-position: center center;
                    background-repeat: no-repeat;
                    background-size: 10px 1.5px, 1.5px 10px;
                    color: transparent;
                    font-size: 0;
                    line-height: 0;
                }

                .vscode-settings-group-toggle::after {
                    margin-left: auto;
                    flex: 0 0 var(--spoiler-toggle-size);
                }

                .vscode-settings-group-toggle:has(.vscode-settings-group-actions)::after {
                    margin-left: 0;
                }

                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label::after {
                    grid-column: 3;
                    grid-row: 1;
                }

                .help-details[open] > summary::after,
                .transcript-autocorrect-help[open] > summary::after,
                .hotstring-settings-group--advanced[open] > summary.hotstring-settings-group-label::after,
                .vscode-settings-group[open] > .vscode-settings-group-toggle::after {
                    background-image: linear-gradient(var(--muted), var(--muted));
                    background-size: 10px 1.5px;
                }

                /* --- Hidden filter rows (attribute, not class) --- */
                .transcript-filler-item[hidden],
                .transcript-autocorrect-item[hidden],
                .transcript-autocorrect-group[hidden],
                .transcript-filter-empty[hidden] {
                    display: none;
                }

        )"
    }
}
