; Dashboard WebView CSS: jobs, help.
class DashboardAppCssJobs {
    static Part() {
        return "
        (
                .job-workflow {
                    display: grid;
                    gap: var(--section-gap);
                }

                .job-actions {
                    margin-top: 0;
                }

                .job-list {
                    display: grid;
                    gap: var(--row-gap);
                }

                .job-empty {
                    display: grid;
                    gap: var(--space-3);
                    justify-items: center;
                    border: 1px dashed var(--line-control);
                    border-radius: var(--radius-card);
                    padding: var(--empty-padding);
                    color: var(--muted);
                    text-align: center;
                }

                .job-empty--start {
                    justify-items: start;
                    gap: var(--space-3);
                    border-style: solid;
                    padding: clamp(18px, 4vw, 36px);
                    background: var(--panel);
                    text-align: start;
                }

                .job-empty--start h2,
                .job-empty--start p {
                    margin: 0;
                    max-width: var(--prose-max-width);
                }

                .job-empty--start h2 {
                    color: var(--text);
                }

                .job-empty-actions {
                    justify-content: flex-start;
                }

                .job-card {
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr);
                    gap: 0;
                    align-items: stretch;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: 0;
                    overflow: visible;
                    background: var(--panel);
                    box-shadow: var(--card-shadow);
                    transition: border-color .12s ease, background .12s ease, opacity .12s ease;
                }

                .job-card-preview {
                    position: relative;
                    box-sizing: border-box;
                    aspect-ratio: 16 / 9;
                    height: 100%;
                    width: auto;
                    min-width: 148px;
                    max-width: 228px;
                    min-height: 100%;
                    background: #0f1217;
                    overflow: hidden;
                    align-self: stretch;
                    justify-self: start;
                    border-top-left-radius: calc(var(--radius-card) - 1px);
                    border-bottom-left-radius: calc(var(--radius-card) - 1px);
                }

                .job-card-preview::after {
                    content: '';
                    position: absolute;
                    inset: 0;
                    pointer-events: none;
                    box-shadow: inset -1px 0 0 rgba(42, 48, 58, .72);
                    border-top-left-radius: inherit;
                    border-bottom-left-radius: inherit;
                }

                .job-card-preview img {
                    display: block;
                    width: 100%;
                    height: 100%;
                    object-fit: cover;
                    object-position: center;
                    background: #0f1217;
                }

                .job-card-duration {
                    position: absolute;
                    top: 8px;
                    left: 8px;
                    z-index: 1;
                    box-sizing: border-box;
                    max-width: calc(100% - 16px);
                    padding: 3px 7px;
                    border-radius: 5px;
                    background: rgba(8, 10, 14, .78);
                    color: #f4f7fb;
                    font-size: 13px;
                    font-weight: 700;
                    font-variant-numeric: tabular-nums;
                    letter-spacing: .02em;
                    line-height: 1.15;
                    white-space: nowrap;
                    pointer-events: none;
                    box-shadow: 0 1px 2px rgba(0, 0, 0, .35);
                }

                .job-card-preview--audio::before,
                .job-card-preview--empty::before {
                    content: '';
                    position: absolute;
                    inset: 0;
                    margin: auto;
                    width: 36px;
                    height: 28px;
                    background:
                        linear-gradient(currentColor, currentColor) 4px 50% / 3px 10px no-repeat,
                        linear-gradient(currentColor, currentColor) 11px 50% / 3px 18px no-repeat,
                        linear-gradient(currentColor, currentColor) 18px 50% / 3px 14px no-repeat,
                        linear-gradient(currentColor, currentColor) 25px 50% / 3px 22px no-repeat,
                        linear-gradient(currentColor, currentColor) 32px 50% / 3px 12px no-repeat;
                    color: rgba(154, 164, 178, .72);
                    pointer-events: none;
                }

                .job-card-body {
                    min-width: 0;
                    display: grid;
                    gap: var(--row-gap);
                    padding: var(--card-padding);
                }

                .job-card:hover {
                    border-color: var(--line-hover);
                }

                .job-card:is(.is-active:not(.is-waiting):not(.is-running)) {
                    border-color: rgba(114, 224, 106, .55);
                    background: var(--accent-card-bg);
                }

                .job-card:is(.is-active.is-running, .is-running:not(.is-active), .is-active.is-waiting, .is-waiting.is-active, .is-waiting:not(.is-active)) {
                    border-color: var(--warning-border-strong);
                    background: var(--warning-card-bg);
                }

                .job-card.is-running:not(.is-active),
                .job-card.is-waiting:not(.is-active) {
                    border-color: var(--warning-border);
                }

                .job-card.is-complete:not(.is-active):not(.is-running) {
                    border-color: rgba(125, 144, 169, .24);
                    background: rgba(21, 26, 34, .72);
                    box-shadow: none;
                }

                .job-card-main {
                    min-width: 0;
                    display: grid;
                    gap: var(--space-2);
                }

                .job-card-title-line {
                    min-width: 0;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-2);
                }

                .job-card[data-queue-reorderable="1"] {
                    cursor: grab;
                }

                .job-card[data-queue-reorderable="1"].is-dragging {
                    cursor: grabbing;
                }

                .job-card.is-dragging {
                    opacity: .72;
                }

                .job-card.is-drop-before {
                    box-shadow: inset 0 3px 0 var(--warning-solid);
                }

                .job-card.is-drop-after {
                    box-shadow: inset 0 -3px 0 var(--warning-solid);
                }

                .job-card-title-line h3 {
                    min-width: 0;
                    margin: 0;
                    overflow: hidden;
                    font-size: 15px;
                    line-height: 1.25;
                    letter-spacing: 0;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .job-card-badges {
                    min-width: 0;
                    display: flex;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--field-gap);
                }

                .job-card-meta {
                    overflow: hidden;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .job-card-state {
                    flex: 0 0 auto;
                    min-width: 82px;
                    border-radius: 999px;
                    background: var(--surface-input);
                    color: var(--accent);
                    font-size: 12px;
                    white-space: nowrap;
                }

                .job-card-polish {
                    flex: 0 0 auto;
                    border: 1px solid rgba(114, 224, 106, .38);
                    border-radius: 999px;
                    background: rgba(114, 224, 106, .1);
                    color: var(--accent-text);
                    font-size: 12px;
                    white-space: nowrap;
                }

                .job-card-state--failed {
                    color: var(--danger-text);
                }

                .job-card-state--waiting,
                .job-card-state--running {
                    border: 1px solid var(--warning-border);
                    background: var(--warning-soft);
                    color: var(--warning-solid);
                }

                .job-card-state--cancelled {
                    color: var(--state-cancelled);
                }

                .job-card-actions {
                    display: flex;
                    justify-content: flex-start;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    border-top: 1px solid var(--divider);
                    padding-top: var(--row-gap);
                    align-items: center;
                }

                .job-card-active {
                    flex: 0 0 auto;
                    box-sizing: border-box;
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    height: var(--chip-height);
                    min-height: var(--chip-height);
                    padding: 0 var(--space-3);
                    border: 1px solid rgba(114, 224, 106, .45);
                    border-radius: 999px;
                    background: rgba(114, 224, 106, .14);
                    color: var(--accent-text);
                    font-size: 12px;
                    font-weight: 600;
                    line-height: 1;
                    text-align: center;
                    white-space: nowrap;
                }

                .job-card {
                    cursor: pointer;
                }

                .job-card.is-active {
                    cursor: default;
                }

                .job-panel-hint {
                    margin: 0 0 var(--row-gap);
                }

                .text-button {
                    display: inline;
                    margin: 0;
                    padding: 0;
                    border: 0;
                    background: transparent;
                    color: var(--accent-text);
                    font: inherit;
                    text-decoration: underline;
                    cursor: pointer;
                }

                .text-button:hover,
                .text-button:focus-visible {
                    color: var(--accent);
                }

                .job-empty-hint {
                    margin: 0;
                    color: var(--muted);
                    font-size: 12px;
                }

                .job-card-more {
                    position: relative;
                    z-index: 2;
                }

                .job-card-more[open] {
                    z-index: 40;
                }

                .job-card-more > summary {
                    list-style: none;
                    cursor: pointer;
                    min-width: 2.5rem;
                    text-align: center;
                    user-select: none;
                }

                .job-card-more > summary::-webkit-details-marker {
                    display: none;
                }

                .job-card-more-menu {
                    position: absolute;
                    right: 0;
                    bottom: calc(100% + 6px);
                    z-index: 50;
                    display: grid;
                    gap: var(--space-2);
                    min-width: 14rem;
                    max-width: min(20rem, 70vw);
                    max-height: min(40vh, 280px);
                    overflow-x: hidden;
                    overflow-y: auto;
                    padding: var(--space-2);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel);
                    box-shadow: var(--card-shadow);
                }

                .job-card-more-menu .secondary-button,
                .job-card-more-menu .primary-button {
                    width: 100%;
                    justify-content: flex-start;
                    white-space: normal;
                    overflow-wrap: anywhere;
                    text-align: left;
                    height: auto;
                    min-height: var(--control-height);
                    line-height: 1.25;
                    padding-block: 8px;
                }

                .job-action-icon {
                    box-sizing: border-box;
                    width: var(--icon-button-size);
                    min-width: var(--icon-button-size);
                    max-width: var(--icon-button-size);
                    height: var(--icon-button-size);
                    min-height: var(--icon-button-size);
                    max-height: var(--icon-button-size);
                    padding: 0;
                    display: inline-grid;
                    place-items: center;
                    flex: 0 0 auto;
                }

                .job-card-more > summary.job-card-more-toggle {
                    box-sizing: border-box;
                    width: var(--icon-button-size);
                    min-width: var(--icon-button-size);
                    max-width: var(--icon-button-size);
                    height: var(--icon-button-size);
                    min-height: var(--icon-button-size);
                    max-height: var(--icon-button-size);
                    padding: 0;
                    display: inline-grid;
                    place-items: center;
                    font-size: calc(var(--icon-glyph-size) + 4px);
                    line-height: 1;
                    letter-spacing: 0;
                }

                .job-trash-icon {
                    display: block;
                    width: var(--icon-glyph-size);
                    height: var(--icon-glyph-size);
                    margin: 0;
                    flex: 0 0 auto;
                }

        )"
    }
}
