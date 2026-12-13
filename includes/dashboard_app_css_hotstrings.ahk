; Dashboard WebView CSS: hotstrings, topics, archive.
class DashboardAppCssHotstrings {
    static Part() {
        return "
        (
                #hotstringsPanel:not(.is-hidden) {
                    height: 100%;
                    display: flex;
                    flex-direction: column;
                }

                #hotstringsPanel > :is(.page-header, .hotstring-management) {
                    flex: none;
                }

                #hotstringsPanel .page-heading {
                    flex-basis: 180px;
                }

                .hotstring-dashboard {
                    display: grid;
                    gap: var(--page-gap);
                }

                #hotstringsPanel > .hotstring-dashboard {
                    display: flex;
                    flex-direction: column;
                    flex: 1 0 auto;
                }

                .hotstring-dashboard > .hotstring-dashboard-toolbar {
                    min-width: 0;
                    width: 100%;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) 12rem;
                    gap: var(--row-gap);
                }

                .hotstring-management > summary,
                .names-history > summary {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    min-height: var(--group-toggle-height);
                    gap: var(--space-2);
                    list-style: none;
                    cursor: pointer;
                    font-weight: var(--font-weight-semibold);
                    padding: var(--space-2) var(--space-3);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    background: var(--panel-2);
                }

                :is(.hotstring-management, .names-history) > summary:is(:hover, :focus-visible) {
                    border-color: var(--accent-border-soft);
                }

                .hotstring-management > button {
                    margin-block: var(--section-gap);
                }

                .hotstring-global-search,
                .hotstring-global-form label {
                    min-width: 0;
                    width: 100%;
                    display: grid;
                    gap: var(--field-gap);
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotstring-global-search {
                    position: relative;
                }

                .hotstring-global-search-label {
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

                .hotstring-global-search input,
                .hotstring-global-form input,
                .hotstring-global-form select {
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

                .hotstring-global-search .search-input-shell,
                .hotstring-modal-category-search .search-input-shell {
                    grid-column: 1 / -1;
                }

                .hotstring-modal-category-search {
                    position: relative;
                    display: grid;
                    gap: var(--field-gap);
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotstring-modal-category-search input[type='search'] {
                    width: 100%;
                    min-width: 0;
                    height: var(--search-height);
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--control-padding);
                    background: var(--surface-input);
                    color: var(--text);
                    outline: none;
                }

                .hotstring-global-form input:focus,
                .hotstring-global-form select:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .hotstring-global-abbr-field .search-input-shell.has-hotstring-abbr-conflict {
                    border-color: var(--danger-text);
                    box-shadow: 0 0 0 2px rgba(255, 102, 102, .12);
                }

                .hotstring-global-abbr-field .search-input-shell.has-hotstring-abbr-conflict .completion {
                    color: var(--danger-text);
                    -webkit-text-fill-color: var(--danger-text);
                }

                .hotstring-global-form {
                    display: grid;
                    gap: var(--row-gap) var(--space-3);
                }

                .hotstring-global-form.is-hidden,
                .hotstring-global-new-category.is-hidden {
                    display: none;
                }

                .hotstring-global-actions {
                    display: flex;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .hotstring-duplicate-warning {
                    grid-column: 1 / -1;
                    display: grid;
                    gap: var(--hotstring-preview-gap);
                    padding: var(--modal-inset-padding);
                    border: 1px solid rgba(217, 170, 54, .36);
                    border-radius: 10px;
                    background: linear-gradient(180deg, rgba(217, 170, 54, .12), rgba(217, 170, 54, .04));
                    color: var(--text);
                }

                .hotstring-duplicate-warning:empty,
                .hotstring-duplicate-warning[hidden] {
                    display: none;
                }

                .hotstring-duplicate-title {
                    margin: 0;
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 600;
                    line-height: 1.3;
                }

                .hotstring-duplicate-note {
                    margin: 0;
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.35;
                }

                .hotstring-duplicate-list {
                    display: grid;
                    gap: 0;
                    min-width: 0;
                }

                .hotstring-duplicate-row {
                    min-width: 0;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-2);
                    min-height: var(--control-height);
                    padding: 0;
                    border: 0;
                    border-radius: 0;
                    background: transparent;
                }

                .hotstring-duplicate-body {
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    height: var(--control-height);
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-duplicate-pair {
                    display: inline-flex;
                    align-items: center;
                    gap: 6px;
                    min-width: 0;
                    max-width: 100%;
                    font: 600 14px/1 var(--font-mono);
                }

                .hotstring-duplicate-abbr {
                    color: var(--text);
                }

                .hotstring-duplicate-arrow {
                    color: var(--muted);
                    font-size: 14px;
                    font-weight: 600;
                    line-height: 1;
                }

                .hotstring-duplicate-replacement {
                    color: #9bdcff;
                }

                .hotstring-duplicate-meta {
                    color: var(--muted);
                    font: 500 11px/1.35 var(--font);
                }

                .hotstring-conflicts,
                .hotstring-global-results {
                    display: grid;
                    align-content: start;
                    gap: var(--row-gap);
                    width: 100%;
                    min-width: 0;
                    grid-template-columns: minmax(0, 1fr);
                    grid-auto-rows: max-content;
                }

                .hotstring-global-results > :is(.hotstring-global-results-header, .hotstring-result-row, .hotstring-empty, .hotstring-results-title) {
                    align-self: start;
                    width: 100%;
                    max-width: none;
                    box-sizing: border-box;
                }

                .hotstring-global-results:has(.hotstring-result-row) {
                    overflow-y: auto;
                    overflow-x: hidden;
                    scrollbar-gutter: auto;
                }

                #hotstringGlobalResults:has(.hotstring-result-row) {
                    /* Reserve two usable rows and give the list all remaining room. */
                    flex: 1 0 152px;
                    min-height: 152px;
                    height: 0;
                }

                .name-global-results:has(.hotstring-result-row) {
                    max-height: min(58vh, 640px);
                }

                .hotstring-global-results > .hotstring-result-row {
                    content-visibility: auto;
                    contain-intrinsic-block-size: auto 52px;
                }

                .hotstring-conflicts:empty,
                .hotstring-global-results:empty {
                    display: none;
                }

                .hotstring-conflict-alert {
                    border: 1px solid var(--warning-border);
                    border-radius: var(--radius-card);
                    padding: 0;
                    background: var(--warning-soft);
                    color: var(--warning-text);
                    overflow: hidden;
                }

                .hotstring-conflict-alert[open] {
                    display: block;
                }

                .hotstring-conflict-summary {
                    min-width: 0;
                    min-height: 76px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) 40px;
                    align-items: center;
                    gap: var(--space-4);
                    padding: 0 var(--card-padding);
                    cursor: pointer;
                    list-style: none;
                }

                .hotstring-conflict-summary::-webkit-details-marker {
                    display: none;
                }

                .hotstring-conflict-summary::after {
                    content: '';
                    grid-column: 2;
                    align-self: center;
                    justify-self: end;
                    width: 40px;
                    height: 40px;
                    flex: 0 0 auto;
                    display: grid;
                    place-items: center;
                    border: 1px solid var(--warning-border);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .72);
                    background-image:
                        linear-gradient(var(--warning-text), var(--warning-text)),
                        linear-gradient(var(--warning-text), var(--warning-text));
                    background-position: center;
                    background-repeat: no-repeat;
                    background-size: 16px 2px, 2px 16px;
                }

                .hotstring-conflict-alert[open] > .hotstring-conflict-summary::after {
                    background-image: linear-gradient(var(--warning-text), var(--warning-text));
                    background-size: 16px 2px;
                }

                .hotstring-conflict-body {
                    display: grid;
                    gap: var(--grid-gap);
                    padding: 0 var(--card-padding) var(--card-padding);
                }

                .hotstring-conflict-title,
                .hotstring-results-title {
                    color: var(--text);
                    font-weight: 700;
                    line-height: 1.25;
                }

                .hotstring-conflict-note {
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.4;
                }

                .hotstring-conflict-preview-list {
                    min-width: 0;
                    display: grid;
                    gap: var(--row-gap);
                    max-height: min(52vh, 560px);
                    overflow-y: auto;
                    overflow-x: hidden;
                    scrollbar-gutter: stable;
                    padding-right: var(--scroll-gutter);
                }

                .hotstring-global-results-header,
                .hotstring-result-row,
                .hotstring-category-results-header,
                .hotstring-category-result-row {
                    display: grid;
                    align-items: center;
                    gap: var(--space-3);
                    min-width: 0;
                }

                .hotstring-category-results {
                    display: grid;
                    align-content: start;
                    gap: var(--row-gap);
                    width: 100%;
                    min-width: 0;
                    grid-template-columns: minmax(0, 1fr);
                    grid-auto-rows: max-content;
                }

                .hotstring-category-results > :is(.hotstring-global-results-header, .hotstring-category-results-header, .hotstring-result-row, .hotstring-category-result-row, .hotstring-empty, .hotstring-results-title) {
                    align-self: start;
                    width: 100%;
                    max-width: none;
                    box-sizing: border-box;
                }

                .hotstring-category-results:has(.hotstring-category-result-row),
                .hotstring-category-results:has(.name-dictionary-result-row) {
                    max-height: min(54vh, 520px);
                    overflow-y: auto;
                    overflow-x: hidden;
                    scrollbar-gutter: auto;
                }

                :is(.hotstring-global-results, .hotstring-category-results):has(.hotstring-global-results-header) {
                    padding-inline-end: var(--scroll-gutter);
                    scroll-padding-top: var(--control-height);
                }

                .hotstring-category-results-header {
                    background: var(--surface-modal);
                }

                .hotstring-category-result-row.is-hidden {
                    display: none;
                }

                .hotstring-global-results-header {
                    position: sticky;
                    top: 0;
                    z-index: 1;
                    padding: var(--list-header-padding);
                    background: var(--panel);
                    color: var(--muted);
                    font-size: var(--text-eyebrow);
                    font-weight: var(--font-weight-bold);
                    text-transform: none;
                    letter-spacing: var(--tracking-normal);
                }

                .hotstring-global-results-header > * {
                    min-width: 0;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-result-row {
                    box-sizing: border-box;
                    min-height: calc(var(--control-height-sm) + var(--space-3) * 2);
                    padding-block: var(--space-3);
                    padding-inline: var(--space-4);
                }

                .hotstring-result-row.is-readonly {
                    opacity: .72;
                }

                .hotstring-result-row > * {
                    min-width: 0;
                }

                .hotstring-result-row > :is(.hotstring-result-abbr, .hotstring-result-actions) {
                    display: flex;
                    align-items: center;
                    align-self: center;
                    min-height: var(--control-height-sm);
                    line-height: 1;
                }

                .hotstring-conflict-group {
                    min-width: 0;
                    padding: 0;
                    overflow: visible;
                }

                .hotstring-conflict-group-summary {
                    width: 100%;
                    min-width: 0;
                    min-height: 64px;
                    display: grid;
                    grid-template-columns: minmax(92px, .24fr) minmax(0, 1fr) minmax(112px, auto) 36px;
                    align-items: center;
                    gap: var(--space-3);
                    border: 0;
                    padding: var(--space-3) var(--space-4);
                    background: transparent;
                    color: inherit;
                    cursor: pointer;
                    text-align: left;
                }

                .hotstring-conflict-group-summary::-webkit-details-marker {
                    display: none;
                }

                .hotstring-conflict-group-summary::after {
                    content: '';
                    width: 32px;
                    height: 32px;
                    justify-self: end;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    background: rgba(15, 18, 23, .64);
                    background-image:
                        linear-gradient(var(--muted), var(--muted)),
                        linear-gradient(var(--muted), var(--muted));
                    background-position: center;
                    background-repeat: no-repeat;
                    background-size: 14px 2px, 2px 14px;
                }

                .hotstring-conflict-group.is-open > .hotstring-conflict-group-summary::after {
                    background-image: linear-gradient(var(--muted), var(--muted));
                    background-size: 14px 2px;
                }

                .hotstring-conflict-abbr-box,
                .hotstring-conflict-variants {
                    min-width: 0;
                }

                .hotstring-conflict-abbr-box {
                    display: flex;
                    align-items: center;
                }

                .hotstring-conflict-abbr,
                .hotstring-result-abbr,
                .hotstring-abbr {
                    white-space: normal;
                    word-break: break-word;
                }

                .hotstring-result-abbr {
                    justify-content: flex-start;
                    color: var(--text);
                    font-weight: 700;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-conflict-items {
                    display: grid;
                    gap: var(--space-2);
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.35;
                }

                .hotstring-conflict-item {
                    min-width: 0;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-result-replacement {
                    color: var(--text);
                }

                .hotstring-conflict-item {
                    display: grid;
                    grid-template-columns: minmax(160px, .38fr) auto minmax(0, 1fr);
                    gap: var(--space-2);
                    align-items: baseline;
                }

                .hotstring-conflict-item-category {
                    min-width: 0;
                    color: var(--muted);
                    font-weight: 600;
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-conflict-item-replacement {
                    min-width: 0;
                    color: var(--text);
                    font-weight: 600;
                    overflow-wrap: anywhere;
                }

                .hotstring-conflict-item-separator {
                    color: var(--muted);
                    font-size: 12px;
                }

                .hotstring-result-actions {
                    display: flex;
                    justify-self: end;
                    width: var(--hotstring-actions-content-width);
                    align-items: center;
                    justify-content: center;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                    min-width: 0;
                }

                .hotstring-result-actions .hotstring-action {
                    box-sizing: border-box;
                    min-width: var(--hotstring-action-width);
                    width: var(--hotstring-action-width);
                    min-height: var(--control-height-sm);
                    height: var(--control-height-sm);
                    display: inline-grid;
                    place-items: center;
                    padding: 0;
                    font-size: var(--text-caption);
                    font-weight: var(--font-weight-semibold);
                    line-height: 1;
                    text-align: center;
                    transform: none;
                }

                :is(.hotstring-global-results, .hotstring-category-results):has(.hotstring-entry-grid) {
                    container: hotstring-list / inline-size;
                    gap: var(--space-1);
                    scroll-padding-block: var(--control-height) var(--space-2);
                }

                .hotstring-entry-grid {
                    --entry-actions: calc(var(--hotstring-action-width) + var(--space-2) + var(--control-height-sm));
                    grid-template-columns: clamp(100px, 17%, 180px) minmax(0, 1fr) var(--entry-actions);
                    column-gap: var(--space-4);
                }

                .hotstring-entry-grid.with-category {
                    grid-template-columns: clamp(100px, 17%, 180px) minmax(0, 1fr) 20% var(--entry-actions);
                }

                .hotstring-actions-title {
                    text-align: center;
                }

                .hotstring-result-row.hotstring-entry-grid {
                    padding-block: var(--space-2);
                    min-height: 0;
                }

                .hotstring-entry-grid > :is(.hotstring-result-abbr, .hotstring-result-replacement, .hotstring-result-category) {
                    display: block;
                    min-height: 0;
                    white-space: pre-wrap;
                    overflow-wrap: anywhere;
                    line-height: var(--leading-ui);
                    text-align: start;
                }

                .hotstring-entry-grid .hotstring-result-category,
                .hotstring-result-mode {
                    color: var(--muted);
                    font-size: var(--text-caption);
                }

                .hotstring-result-mode {
                    display: block;
                    margin-top: var(--space-1);
                }

                .hotstring-entry-grid .hotstring-result-actions {
                    width: auto;
                    flex-wrap: nowrap;
                }

                .hotstring-result-actions .hotstring-remove {
                    min-height: var(--control-height-sm);
                    flex: 0 0 var(--control-height-sm);
                    display: inline-grid;
                    place-items: center;
                    width: var(--control-height-sm);
                    min-width: var(--control-height-sm);
                    height: var(--control-height-sm);
                    padding: 0;
                    color: var(--muted);
                    background: transparent;
                    border-color: transparent;
                }

                .hotstring-remove .hotstring-delete-icon {
                    width: 17px;
                    height: 17px;
                }

                .hotstring-result-actions .hotstring-remove:is(:hover, :focus-visible):enabled {
                    color: var(--danger);
                    border-color: currentColor;
                }

                @container hotstring-list (max-width: 620px) {
                    .hotstring-entry-grid.hotstring-global-results-header {
                        display: none;
                    }

                    .hotstring-result-row.hotstring-entry-grid {
                        grid-template-columns: minmax(0, 1fr) auto;
                        gap: var(--space-1) var(--space-3);
                    }

                    .hotstring-entry-grid > :not(.hotstring-result-actions) {
                        grid-column: 1;
                    }

                    .hotstring-entry-grid .hotstring-result-actions {
                        grid-column: 2;
                        grid-row: 1 / span 2;
                    }

                    .hotstring-entry-grid.with-category .hotstring-result-actions {
                        grid-row: 1 / span 3;
                    }
                }

                @container hotstring-list (max-width: 350px) {
                    .hotstring-entry-grid.hotstring-result-row {
                        grid-template-columns: minmax(0, 1fr);
                    }

                    .hotstring-entry-grid.hotstring-result-row .hotstring-result-actions {
                        grid-column: 1;
                        grid-row: auto;
                        margin-top: var(--space-1);
                        justify-self: start;
                    }
                }

                .hotstring-conflict-count {
                    justify-self: end;
                    min-width: 0;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--pill-padding);
                    background: rgba(15, 18, 23, .42);
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.2;
                    white-space: nowrap;
                }

                .hotstring-conflict-entry-list {
                    border-top: 1px solid var(--line);
                    background: rgba(9, 12, 17, .24);
                    padding: var(--space-3);
                    display: flex;
                    flex-direction: column;
                    gap: var(--row-gap);
                }

                .hotstring-conflict-group:not(.is-open) .hotstring-conflict-entry-list {
                    display: none;
                }

                .hotstring-conflict-entry-header,
                .hotstring-conflict-entry {
                    display: grid;
                    grid-template-columns: minmax(92px, .42fr) minmax(160px, 1fr) minmax(128px, .58fr) minmax(190px, .9fr) minmax(180px, auto);
                    gap: var(--space-3);
                    align-items: center;
                }

                .hotstring-conflict-entry-header {
                    padding: 0 var(--space-2);
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    text-transform: none;
                    letter-spacing: 0;
                }

                .hotstring-conflict-entry {
                    border: 1px solid var(--line);
                    border-radius: var(--radius-control);
                    padding: var(--space-3);
                    background: rgba(15, 18, 23, .62);
                }

                .hotstring-conflict-entry > *,
                .hotstring-conflict-field {
                    min-width: 0;
                }

                .hotstring-conflict-field {
                    display: grid;
                    gap: var(--field-gap);
                }

                .hotstring-conflict-field-label {
                    display: none;
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    text-transform: none;
                }

                .hotstring-conflict-entry input,
                .hotstring-conflict-entry select {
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
                .hotstring-conflict-entry input:focus,
                .hotstring-conflict-entry select:focus {
                    border-color: var(--accent);
                    box-shadow: var(--focus-ring);
                }

                .hotstring-conflict-entry input:disabled,
                .hotstring-conflict-entry select:disabled {
                    opacity: .72;
                    cursor: not-allowed;
                }

                .hotstring-conflict-entry-category {
                    min-height: var(--control-height);
                    display: flex;
                    align-items: center;
                    color: var(--muted);
                    overflow: hidden;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .hotstring-conflict-entry-actions {
                    display: flex;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .hotstring-conflict-entry-actions .secondary-button {
                    min-width: 90px;
                }

                .hotstring-conflict-entry.is-busy {
                    opacity: .78;
                }

                .topic-list {
                    display: grid;
                    grid-template-columns: repeat(auto-fit, minmax(min(460px, 100%), 1fr));
                    gap: var(--grid-gap);
                    margin: 0;
                    padding: 0;
                    border: 0;
                }

                .topic-row {
                    position: relative;
                    min-height: 76px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) minmax(82px, auto);
                    align-items: center;
                    gap: var(--space-4);
                    padding: var(--card-padding);
                    cursor: pointer;
                }

                .topic-toggle:focus-visible {
                    outline: 2px solid var(--accent-border);
                    outline-offset: var(--space-1);
                }

                .topic-toggle {
                    background: transparent;
                    text-align: left;
                    padding: 0;
                    border: 0;
                    font: inherit;
                    color: inherit;
                    cursor: pointer;
                    min-width: 0;
                    height: 100%;
                    display: flex;
                    align-items: center;
                }

                .topic-body {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                    align-content: center;
                }

                .topic-title-line,
                .topic-meta-line,
                .archive-title-line {
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    flex-wrap: wrap;
                }

                .modal-title-block {
                    min-width: 0;
                }

                .topic-meta-line {
                    gap: 0;
                }

                .topic-title {
                    font-weight: 700;
                    font-size: 16px;
                    line-height: 1.25;
                    overflow-wrap: anywhere;
                }

                .topic-count {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    color: var(--accent-text);
                    font-size: 12px;
                    font-weight: 600;
                    line-height: 1;
                    white-space: nowrap;
                }

                .topic-count::before {
                    content: '·';
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    margin: 0 var(--space-2);
                    color: var(--muted);
                    font-weight: 500;
                    line-height: 1;
                }

                .topic-count:empty {
                    display: none;
                }

                .topic-row .topic-count {
                    color: var(--muted);
                }

                .topic-meta-line .topic-count::before {
                    content: none;
                    margin: 0;
                }

                .topic-state-badge {
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    color: var(--danger-text);
                    font-size: 12px;
                    font-weight: 600;
                    line-height: 1;
                    white-space: nowrap;
                }

                .topic-state-badge::before {
                    content: '·';
                    display: inline-flex;
                    align-items: center;
                    justify-content: center;
                    margin: 0 var(--space-2);
                    color: var(--muted);
                    font-weight: 500;
                    line-height: 1;
                }

                .topic-row.is-active .topic-state-badge {
                    display: none;
                }

                .topic-description {
                    display: block;
                    overflow: hidden;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                    text-overflow: ellipsis;
                    white-space: nowrap;
                }

                .topic-meta {
                    display: inline-flex;
                    align-items: center;
                    justify-content: flex-start;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1;
                }

                .topic-actions {
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .topic-action {
                    align-self: center;
                    min-width: 76px;
                    font-size: 12px;
                }

                .topic-manage {
                    min-width: 0;
                    padding-inline: var(--control-padding-sm);
                }

                .topic-action:hover,
                .topic-action:focus {
                    border-color: var(--accent);
                    background: var(--surface-hover);
                    color: var(--text);
                    outline: none;
                }

                .topic-row.is-user-category:not(.is-active) {
                    border-color: rgba(154, 164, 178, .28);
                }

                .topic-archive {
                    position: relative;
                    width: var(--control-height-sm);
                    min-width: var(--control-height-sm);
                    padding: 0;
                    font-size: 0;
                    line-height: 0;
                    color: var(--muted);
                }

                .topic-archive::before {
                    content: '';
                    display: block;
                    position: static;
                    box-sizing: border-box;
                    width: 13px;
                    height: 11px;
                    border: 1.5px solid currentColor;
                    border-top-width: 3.5px;
                    border-radius: 2px;
                    background:
                        linear-gradient(currentColor, currentColor) 50% calc(100% - 3px) / 7px 1.5px no-repeat;
                }

                .topic-archive::after {
                    content: none;
                }

                .archive-list {
                    display: grid;
                    gap: var(--row-gap);
                }

                .archive-row {
                    min-height: 82px;
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto;
                    align-items: center;
                    gap: var(--space-4);
                    padding: var(--card-padding);
                }

                .archive-body {
                    min-width: 0;
                    display: grid;
                    gap: var(--field-gap);
                }

                .archive-actions {
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    flex-wrap: wrap;
                    gap: var(--space-2);
                }

                .archive-title {
                    color: var(--text);
                    font-size: 16px;
                    font-weight: 700;
                    line-height: 1.25;
                    overflow-wrap: anywhere;
                }

                .archive-description {
                    color: var(--muted);
                    font-size: 13px;
                    line-height: 1.35;
                    overflow-wrap: anywhere;
                }

                .archive-empty {
                    border: 1px dashed var(--line-control);
                    border-radius: var(--radius-card);
                    padding: var(--empty-padding);
                    color: var(--muted);
                    text-align: center;
                }

                .hotstring-options-field {
                    display: grid;
                    gap: var(--space-2);
                    min-width: 0;
                }

                .hotstring-options-field > .dashboard-select-button {
                    display: none !important;
                }

                .hotstring-result-card {
                    display: grid;
                    gap: var(--hotstring-preview-gap);
                    padding: var(--modal-inset-padding);
                    border: 1px solid rgba(96, 165, 250, .22);
                    border-radius: 10px;
                    background: linear-gradient(180deg, rgba(37, 99, 235, .08), rgba(12, 15, 20, .24));
                }

                .hotstring-result-card.is-preview-empty {
                    border-color: var(--line);
                    background: rgba(12, 15, 20, .28);
                }

                .hotstring-result-kicker {
                    margin: 0;
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-result-body {
                    display: flex;
                    flex-direction: column;
                    gap: var(--hotstring-preview-body-gap);
                    min-width: 0;
                }

                .hotstring-live-preview {
                    --hotstring-demo-line-count: 1;
                    --hotstring-preview-frame-height: calc(var(--hotstring-preview-line-height) * var(--hotstring-demo-line-count) + var(--hotstring-preview-line-gap) * max(0, var(--hotstring-demo-line-count) - 1));
                    height: var(--hotstring-preview-frame-height);
                    min-height: var(--hotstring-preview-frame-height);
                    max-height: var(--hotstring-preview-frame-height);
                    overflow: hidden;
                }

                .hotstring-options-panel--simple {
                    border: 1px solid var(--line);
                    border-radius: 10px;
                    background: rgba(12, 15, 20, .34);
                    overflow: hidden;
                }

                .hotstring-options-panel--simple .hotstring-settings-group-label {
                    padding: var(--modal-inset-padding) var(--modal-inset-padding) 0;
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-settings-group--flat .hotstring-settings-group-list > .hotstring-option:first-child {
                    border-top: 0;
                }

                .hotstring-preview-panel {
                    display: grid;
                    gap: 10px;
                    border: 1px solid rgba(96, 165, 250, .22);
                    border-radius: var(--radius-card);
                    padding: 14px 16px;
                    background: rgba(12, 16, 22, .62);
                }

                .hotstring-preview-panel.is-empty {
                    border-style: dashed;
                    border-color: var(--line);
                    background: rgba(12, 16, 22, .38);
                }

                .hotstring-preview-title,
                .hotstring-settings-title {
                    margin: 0;
                    color: var(--text);
                    font-size: 13px;
                    font-weight: 600;
                    line-height: 1.25;
                }

                .hotstring-preview-rule.is-sr-only {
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

                .hotstring-preview-body {
                    min-height: 76px;
                    border: 1px solid rgba(255, 255, 255, .08);
                    border-radius: var(--radius-control);
                    padding: 12px;
                    background: rgba(0, 0, 0, .22);
                }

                .hotstring-preview-body.is-empty {
                    display: grid;
                    place-items: center;
                }

                .hotstring-preview-empty {
                    margin: 0;
                    max-width: 32em;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.45;
                    text-align: center;
                }

                .hotstring-preview-flow {
                    display: grid;
                    grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr);
                    align-items: stretch;
                    gap: 10px;
                }

                .hotstring-preview-side {
                    display: grid;
                    gap: 4px;
                    min-width: 0;
                    padding: 8px 10px;
                    border: 1px solid rgba(255, 255, 255, .08);
                    border-radius: 10px;
                    background: rgba(0, 0, 0, .16);
                }

                .hotstring-preview-side.is-result {
                    border-color: rgba(96, 165, 250, .26);
                    background: rgba(37, 99, 235, .1);
                }

                .hotstring-preview-kicker {
                    color: var(--muted);
                    font-size: 11px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-preview-code {
                    display: block;
                    min-width: 0;
                    margin: 0;
                    color: var(--text);
                    font: 500 13px/1.4 var(--font-mono);
                    overflow-wrap: anywhere;
                    white-space: pre-wrap;
                }

                .hotstring-preview-code.is-output {
                    color: #9bdcff;
                }

                .hotstring-preview-arrow {
                    align-self: center;
                    color: var(--info-text);
                    font-size: 18px;
                    font-weight: 700;
                    line-height: 1;
                }

                .hotstring-preview-case-note {
                    margin: 8px 0 0;
                    padding: 8px 10px;
                    border-radius: 8px;
                    background: rgba(255, 102, 102, .1);
                    color: var(--danger-text);
                    font-size: 11px;
                    line-height: 1.35;
                }

                .hotstring-preview-note {
                    margin: 0;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.4;
                }

                .hotstring-preview-note:empty {
                    display: none;
                }

                .hotstring-settings-panel {
                    display: grid;
                    gap: 10px;
                    min-width: 0;
                }

                .hotstring-settings-head {
                    display: grid;
                    gap: 4px;
                }

                .hotstring-settings-desc {
                    margin: 0;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.4;
                }

                .hotstring-options-panel {
                    display: grid;
                    gap: 12px;
                    border: 1px solid var(--line);
                    border-radius: var(--radius-card);
                    padding: 0;
                    background: rgba(15, 18, 23, .42);
                    overflow: hidden;
                }

                .hotstring-options-panel--compact {
                    gap: 8px;
                    padding: 8px;
                }

                .hotstring-settings-group {
                    display: grid;
                    gap: 0;
                    min-width: 0;
                }

                .hotstring-settings-group + .hotstring-settings-group,
                .hotstring-settings-group + .hotstring-settings-group--advanced,
                .hotstring-settings-group--advanced + .hotstring-settings-group {
                    border-top: 1px solid rgba(255, 255, 255, .06);
                }

                .hotstring-settings-group-label {
                    padding: 10px 14px 6px;
                    color: var(--muted);
                    font-size: 12px;
                    font-weight: 700;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1.2;
                }

                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label {
                    cursor: pointer;
                    list-style: none;
                    display: grid;
                    grid-template-columns: auto minmax(0, 1fr) var(--compact-toggle-size);
                    align-items: center;
                    column-gap: var(--space-2);
                    padding: var(--space-2);
                    user-select: none;
                }

                .hotstring-settings-group-title {
                    grid-column: 1;
                    min-width: 0;
                }

                .hotstring-settings-group-value {
                    grid-column: 2;
                    min-width: 0;
                    display: flex;
                    align-items: center;
                    justify-content: flex-end;
                    color: var(--text-secondary);
                    font-size: 12px;
                    font-weight: 600;
                    letter-spacing: 0;
                    text-transform: none;
                    line-height: 1;
                    text-align: right;
                    white-space: nowrap;
                    overflow: hidden;
                    text-overflow: ellipsis;
                }

                .hotstring-settings-group-value.is-default {
                    color: var(--text);
                }

                .hotstring-settings-group--advanced[open] > summary .hotstring-settings-group-value {
                    display: none;
                }

                .hotstring-settings-group--advanced > summary.hotstring-settings-group-label::-webkit-details-marker {
                    display: none;
                }

                .hotstring-settings-group-list {
                    display: grid;
                    gap: 0;
                }

                .hotstring-live-preview {
                    display: block;
                }

                .hotstring-live-main {
                    display: flex;
                    align-items: center;
                    justify-content: space-between;
                    gap: var(--space-2);
                    flex-wrap: wrap;
                }

                .hotstring-live-trigger {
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

                .hotstring-live-preview.is-empty {
                    display: block;
                }

                .hotstring-live-empty {
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.35;
                }

                .hotstring-live-pair {
                    display: inline-flex;
                    align-items: baseline;
                    flex-wrap: wrap;
                    gap: 7px;
                    min-width: 0;
                    font: 600 15px/1.25 var(--font-mono);
                }

                .hotstring-live-from {
                    color: var(--text);
                    overflow-wrap: anywhere;
                }

                .hotstring-live-to {
                    color: #9bdcff;
                    overflow-wrap: anywhere;
                }

                .hotstring-live-arrow {
                    color: var(--muted);
                    font-size: 14px;
                    font-weight: 600;
                    line-height: 1;
                }

                .hotstring-live-meta {
                    flex: 0 0 auto;
                    color: var(--muted);
                    font-size: 11px;
                    line-height: 1.3;
                    text-align: right;
                }

                .hotstring-live-hint {
                    margin: 0;
                    color: var(--muted);
                    font-size: 12px;
                    line-height: 1.4;
                }

                .hotstring-live-hint[hidden] {
                    display: none;
                }

                .hotstring-live-hint[hidden] {
                    display: none;
                }

                .hotstring-settings-group-list > .hotstring-option:first-child {
                    border-top: 0;
                }

                .hotstring-settings-group-list > .hotstring-option {
                    border-top: 1px solid rgba(255, 255, 255, .06);
                }

                .hotstring-option:hover {
                    background: rgba(255, 255, 255, .02);
                }

                .hotstring-option:focus-visible {
                    outline: 2px solid var(--accent-border);
                    outline-offset: -2px;
                }

                .hotstring-option:disabled {
                    cursor: default;
                    opacity: .55;
                }

                .hotstring-options-panel--compact .hotstring-option {
                    min-height: 44px;
                    padding: 8px 10px;
                }

                .hotstring-options-panel--compact .hotstring-settings-group-label {
                    padding: 8px 10px 4px;
                }

                @media (max-width: 560px) {
                    .hotstring-add-modal .hotstring-live-preview {
                        flex-direction: column;
                        align-items: flex-start;
                        gap: 6px;
                    }

                    .hotstring-add-modal .hotstring-live-meta {
                        text-align: left;
                        white-space: normal;
                    }
                }

        )"
    }
}
