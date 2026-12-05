; Dashboard WebView CSS: help and quick start.
class DashboardAppCssHelp {
    static Part() {
        return "
        (
                #quickStartPanel > * {
                    min-width: 0;
                    max-width: 1000px;
                }

                .quick-start-header .page-heading > p {
                    margin-top: var(--space-2);
                    font-size: var(--text-body);
                }

                .quick-start-duration {
                    align-self: start;
                    padding: var(--space-1) var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    color: var(--text-secondary);
                    font-size: var(--text-body-secondary);
                    white-space: nowrap;
                }

                .quick-start-overview {
                    display: grid;
                    gap: var(--space-4);
                    padding: clamp(16px, 2vw, 24px);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel);
                }

                .quick-start-overview h2,
                .quick-start-chapter h2 {
                    margin: 0;
                    color: var(--text);
                    font-size: clamp(18px, 1.8vw, 23px);
                    line-height: 1.25;
                    letter-spacing: var(--tracking-tight);
                }

                .quick-start-overview p {
                    max-width: 67ch;
                    margin: var(--space-2) 0 0;
                    color: var(--text-secondary);
                    line-height: 1.55;
                }

                .quick-start-contents {
                    display: grid;
                    grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
                    gap: var(--space-1) var(--space-6);
                    margin: 0;
                    padding-inline-start: var(--space-6);
                }

                .quick-start-contents li::marker {
                    color: var(--muted);
                    font-variant-numeric: tabular-nums;
                }

                .quick-start-contents a {
                    display: block;
                    padding-block: var(--space-2);
                }

                #quickStartPanel a,
                .help-text-link {
                    color: var(--accent-text);
                    text-decoration: underline;
                    text-decoration-thickness: 1px;
                    text-underline-offset: .18em;
                    text-decoration-color: var(--accent-border-soft);
                    overflow-wrap: anywhere;
                }

                #quickStartPanel a:hover,
                .help-text-link:hover {
                    text-decoration-color: currentColor;
                }

                #quickStartPanel :is(a, [tabindex='-1']):focus-visible,
                .help-card:focus-visible,
                .help-text-link:focus-visible {
                    outline: 2px solid var(--accent-border-soft);
                    outline-offset: 2px;
                    border-radius: var(--radius-control);
                }

                .help-start-button {
                    text-decoration: none;
                }

                .quick-start-overview .quick-start-note {
                    margin: 0;
                    padding-top: var(--space-3);
                    border-top: 1px solid var(--line);
                    color: var(--muted);
                    font-size: var(--text-body-secondary);
                }

                .quick-start-course {
                    min-width: 0;
                }

                .quick-start-chapter {
                    display: grid;
                    gap: var(--space-4);
                    padding-block: var(--space-6);
                    scroll-margin-block-start: var(--space-4);
                }

                .quick-start-chapter + .quick-start-chapter {
                    border-top: 1px solid var(--line);
                }

                .quick-start-body {
                    display: flex;
                    flex-wrap: wrap;
                    align-items: flex-start;
                    gap: var(--space-4) var(--space-6);
                    min-width: 0;
                }

                .quick-start-prose {
                    flex: 2 1 24rem;
                    min-width: 0;
                    max-width: 70ch;
                    color: var(--text-secondary);
                    font-size: 15px;
                    line-height: 1.6;
                }

                .quick-start-prose strong {
                    color: var(--text);
                }

                .quick-start-prose p,
                .quick-start-example p {
                    margin: 0;
                }

                .quick-start-prose p + p,
                .quick-start-example p + p {
                    margin-top: var(--space-3);
                }

                .quick-start-example {
                    flex: 1 1 15rem;
                    min-width: 0;
                    max-width: 70ch;
                    padding: var(--space-4);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel);
                    color: var(--text-secondary);
                    font-size: var(--text-body);
                    line-height: 1.55;
                }

                .quick-start-example h3 {
                    margin: 0 0 var(--space-2);
                    color: var(--text);
                    font-size: var(--text-body);
                    font-weight: var(--font-weight-bold);
                }

                .quick-start-course :is(code, pre) {
                    font-family: var(--font-mono);
                    color: var(--text);
                }

                .quick-start-example pre {
                    margin: var(--space-3) 0 0;
                    padding: var(--space-2) var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: var(--surface-input);
                    white-space: pre-wrap;
                    overflow-wrap: anywhere;
                }

                @media (max-width: 760px) {
                    .quick-start-body > * {
                        flex-basis: 100%;
                    }
                }

                .quick-start-footer {
                    display: flex;
                    flex-wrap: wrap;
                    gap: var(--space-2) var(--space-5);
                    padding-top: var(--space-4);
                    border-top: 1px solid var(--line);
                }

                .help-layout {
                    display: grid;
                    gap: var(--grid-gap);
                }

                .help-card {
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: var(--card-padding);
                    background: var(--panel);
                    box-shadow: var(--card-shadow);
                }

                .help-card > :not(summary) {
                    margin-block: var(--space-3) 0;
                }

                .help-summary {
                    min-width: 0;
                    min-height: 42px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-1) var(--space-3);
                    color: var(--text);
                    cursor: pointer;
                    list-style: none;
                }

                .help-summary::-webkit-details-marker {
                    display: none;
                }

                .help-summary > .disclosure-chevron {
                    grid-column: 2;
                    grid-row: 1 / span 2;
                    align-self: center;
                    justify-self: end;
                }

                .help-summary:hover > .disclosure-chevron {
                    color: var(--text);
                }

                .help-summary:focus-visible {
                    outline: 2px solid var(--accent-border-soft);
                    outline-offset: var(--space-1);
                    border-radius: var(--radius-control);
                }

                .help-summary-title {
                    align-self: center;
                    margin: 0;
                    color: var(--text);
                    font-size: clamp(16px, 1.6vw, 18px);
                    font-weight: 700;
                    line-height: 1.25;
                    letter-spacing: 0;
                }

                .help-summary-text {
                    align-self: start;
                    grid-column: 1;
                    max-width: var(--prose-max-width);
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.45;
                }

                .help-card p {
                    max-width: var(--prose-max-width);
                    font-size: 13px;
                    line-height: 1.5;
                }

                .help-steps {
                    display: grid;
                    gap: var(--space-2);
                    margin: 0;
                    padding-left: var(--space-6);
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.5;
                }

                .help-workflow {
                    gap: var(--space-3);
                    max-width: var(--prose-max-width);
                    font-size: 14px;
                }

                .help-workflow strong {
                    color: var(--text);
                }

                .help-actions {
                    display: flex;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .help-details {
                    border-top: 1px solid var(--divider);
                    padding-top: var(--space-3);
                }

                .help-details > summary {
                    min-height: 34px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) 24px;
                    align-items: center;
                    gap: var(--space-3);
                    color: var(--text);
                    font-weight: 700;
                    cursor: pointer;
                    list-style: none;
                }

                .help-details > summary::-webkit-details-marker {
                    display: none;
                }

                .help-rows {
                    display: grid;
                    gap: var(--space-2);
                    margin-top: var(--space-2);
                }

                .help-row {
                    display: grid;
                    grid-template-columns: minmax(140px, .35fr) minmax(0, 1fr);
                    gap: var(--space-3);
                    border-top: 1px solid var(--divider);
                    padding-top: var(--space-2);
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.45;
                }

                .help-row:first-child {
                    border-top: 0;
                    padding-top: 0;
                }

                .help-row strong {
                    color: var(--text);
                    font-weight: 700;
                }

                .help-row > span {
                    min-width: 0;
                    display: grid;
                    gap: var(--space-1);
                }

                .help-row .secondary-button {
                    justify-self: start;
                    margin-top: var(--space-1);
                }

        )"
    }
}
