; Dashboard WebView CSS: shared overlays, selects, tooltips.
class DashboardAppCssComponents {
    static Part() {
        return "
        (
                .modal-backdrop {
                    position: fixed;
                    inset: 0;
                    z-index: var(--z-modal);
                    display: grid;
                    place-items: center;
                    place-content: center;
                    justify-items: center;
                    align-items: center;
                    padding: var(--modal-backdrop-padding);
                    background: rgba(5, 7, 10, .62);
                    backdrop-filter: blur(2px);
                    overflow: auto;
                }

                .modal-backdrop > .text-file-modal,
                .modal-backdrop > .confirm-modal,
                .modal-backdrop > .category-modal,
                .modal-backdrop > .hotstring-add-modal,
                .modal-backdrop > .hotstring-modal {
                    justify-self: center;
                    align-self: center;
                    margin-inline: auto;
                }

                .modal-backdrop.is-hidden {
                    display: none;
                }
        )"
            . UiWebView.SelectButtonCss()
            . "
        (
                .dashboard-tooltip {
                    position: fixed;
                    left: 0;
                    top: 0;
                    z-index: var(--z-tooltip);
                    max-width: min(360px, calc(100vw - 32px));
                    border: 1px solid rgba(114, 224, 106, .34);
                    border-radius: var(--radius-control);
                    padding: 8px 10px;
                    background: rgba(21, 25, 34, .98);
                    color: var(--text);
                    box-shadow: 0 14px 34px rgba(0, 0, 0, .48), inset 0 1px 0 rgba(255, 255, 255, .04);
                    font-size: 12px;
                    font-weight: 600;
                    line-height: 1.35;
                    overflow-wrap: anywhere;
                    pointer-events: none;
                    white-space: normal;
                    opacity: 0;
                    transform: translateY(4px);
                    transition: opacity .15s ease, transform .15s ease;
                }

                .dashboard-tooltip::after {
                    content: '';
                    position: absolute;
                    left: var(--tooltip-arrow-left, 50%);
                    bottom: -5px;
                    width: 9px;
                    height: 9px;
                    border-right: 1px solid rgba(114, 224, 106, .34);
                    border-bottom: 1px solid rgba(114, 224, 106, .34);
                    background: rgba(21, 25, 34, .98);
                    transform: translateX(-50%) rotate(45deg);
                }

                .dashboard-tooltip.is-below::after {
                    top: -5px;
                    bottom: auto;
                    border: 0;
                    border-left: 1px solid rgba(114, 224, 106, .34);
                    border-top: 1px solid rgba(114, 224, 106, .34);
                }

                .dashboard-tooltip.is-visible {
                    opacity: 1;
                    transform: translateY(0);
                }

                .dashboard-tooltip.is-hidden {
                    display: none;
                }

                .dashboard-tooltip.is-following::after {
                    display: none;
                }

                @media (prefers-reduced-motion: reduce) {
                    .dashboard-tooltip {
                        transition: none;
                    }
                }

        )"
    }
}
