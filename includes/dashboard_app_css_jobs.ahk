; Dashboard WebView CSS: jobs, help.
class DashboardAppCssJobs {
    static Part() {
        return "
        (
                .job-workflow {
                    display: grid;
                    grid-template-rows: 1fr auto;
                    align-items: start;
                    gap: var(--page-gap);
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
                    width: clamp(120px, 15vw, 204px);
                    min-height: 106px;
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
                    position: absolute;
                    inset: 0;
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

                .job-card-preview--empty {
                    background: radial-gradient(ellipse at center, #1f3335 0, #131b22 80%);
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
                    color: #7db5ad;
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
                    border-color: rgba(114, 224, 106, .35);
                    background: linear-gradient(95deg, #192925, var(--panel) 80%);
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
                    font-size: 16px;
                    line-height: 1.35;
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

                .job-card-actions > .job-action {
                    min-height: var(--control-height);
                    height: auto;
                    line-height: 1.3;
                    padding-block: var(--space-1);
                    white-space: normal;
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

                .job-card-badges .job-card-state {
                    white-space: normal;
                    height: auto;
                    text-align: center;
                    padding-block: var(--space-1);
                    line-height: 1.3;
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
                    padding-top: var(--space-1);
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

                .job-card-more {
                    position: relative;
                }

                .job-card-more > summary.job-card-more-toggle {
                    display: grid;
                    place-items: center;
                    list-style: none;
                    width: var(--icon-button-size);
                    height: var(--icon-button-size);
                    padding: 0;
                    cursor: pointer;
                    user-select: none;
                    line-height: 1;
                    font-size: calc(var(--icon-glyph-size) + 4px);
                }

                .job-card-more > summary::-webkit-details-marker {
                    display: none;
                }

                .job-card-more[open] > summary {
                    border-color: var(--accent-border);
                    color: var(--accent-text);
                    background: var(--accent-soft);
                    box-shadow: none;
                }

                .job-card-more-menu {
                    position: fixed;
                    z-index: 70;
                    width: min(310px, 100vw - 24px);
                    max-height: calc(100vh - 24px);
                    overflow-y: auto;
                    overscroll-behavior: contain;
                    padding: var(--space-1);
                    border: 1px solid var(--line-hover);
                    border-radius: 10px;
                    background: var(--panel);
                    box-shadow: 0 12px 36px rgba(0, 0, 0, .42);
                }

                .job-card-more-menu .job-action {
                    display: flex;
                    width: 100%;
                    min-height: var(--control-height-sm);
                    height: auto;
                    padding: var(--space-1) var(--space-3);
                    justify-content: flex-start;
                    text-align: left;
                    line-height: 1.35;
                    white-space: normal;
                    overflow-wrap: anywhere;
                    font-weight: 500;
                    font-size: var(--text-body);
                    background: transparent;
                    border-color: transparent;
                    box-shadow: none;
                }

                .job-card-more-menu .job-action + .job-action {
                    margin-top: var(--space-1);
                }

                .job-card-more-menu .job-action:not(:disabled):is(:hover, :focus-visible) {
                    background: var(--line);
                    box-shadow: none;
                }

                .job-card-more-menu .job-action.danger-button:not(:disabled):is(:hover, :focus-visible) {
                    background: var(--danger-soft);
                }

                .job-card-more-menu .job-action:focus-visible {
                    outline: 2px solid var(--accent);
                    outline-offset: -2px;
                }

                .job-card-more-menu hr {
                    height: 1px;
                    margin: 4px 8px;
                    border: 0;
                    background: var(--line-strong);
                }

        )"
    }
}
