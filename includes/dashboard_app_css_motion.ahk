; Dashboard WebView CSS: shared interactive motion.
class DashboardAppCssMotion {
    static Part() {
        return "
        (
                :where(button:not(:disabled):not(.hotkey-group-toggle):not(.topic-archive), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card) {
                    translate: 0 0;
                    transition-property: translate, border-color, background, color, box-shadow;
                    transition-duration: .34s, .2s, .2s, .2s, .2s, .34s;
                    transition-timing-function: var(--interactive-ease), ease, ease, ease, ease, var(--interactive-ease);
                    will-change: translate;
                }

                :where(button:not(:disabled):not(.hotkey-group-toggle), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card):hover {
                    translate: 0 var(--interactive-hover-y);
                }

                :where(button:not(:disabled):not(.hotkey-group-toggle), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card):active {
                    translate: 0 var(--interactive-press-y);
                    transition-duration: .22s;
                }

                .hotkey-row:has(button:hover),
                .hotkey-row:has(button:focus-visible),
                .hotkey-row:has(button:active) {
                    translate: 0 0;
                }

                @media (prefers-reduced-motion: no-preference) {
                    @keyframes dashboard-feedback-in {
                        from { opacity: 0; }
                        to { opacity: 1; }
                    }

                    @keyframes dashboard-progress-turn {
                        to { transform: rotate(1turn); }
                    }

                    :is(.section-message, .dashboard-toolbar-feedback p).is-progress:not(:empty)::before {
                        animation: dashboard-progress-turn 1s linear infinite;
                    }

                    .section-message.settings-message:not(:empty),
                    .dashboard-toolbar-feedback.has-message {
                        animation: dashboard-feedback-in .14s ease-out;
                    }
                }

                @media (prefers-reduced-motion: reduce) {
                    :where(button:not(:disabled):not(.hotkey-group-toggle):not(.topic-archive), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card) {
                        translate: 0 0;
                        transition-property: border-color, background, color, box-shadow;
                        will-change: auto;
                    }
                }

        )"
    }
}
