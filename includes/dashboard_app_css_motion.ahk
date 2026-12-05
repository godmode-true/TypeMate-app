; Dashboard WebView CSS: shared interactive motion.
class DashboardAppCssMotion {
    static Part() {
        return "
        (
                :where(button:not(:disabled):not(.hotkey-group-toggle):not(.topic-archive), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .topic-row[role='button'], .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card) {
                    translate: 0 0;
                    transition-property: translate, border-color, background, color, box-shadow;
                    transition-duration: .34s, .2s, .2s, .2s, .2s, .34s;
                    transition-timing-function: var(--interactive-ease), ease, ease, ease, ease, var(--interactive-ease);
                    will-change: translate;
                }

                :where(button:not(:disabled):not(.hotkey-group-toggle), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .topic-row[role='button'], .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card):hover {
                    translate: 0 var(--interactive-hover-y);
                }

                :where(button:not(:disabled):not(.hotkey-group-toggle), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .topic-row[role='button'], .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card):active {
                    translate: 0 var(--interactive-press-y);
                    transition-duration: .22s;
                }

                :is(.topic-row[role='button'], .hotkey-row):has(button:hover),
                :is(.topic-row[role='button'], .hotkey-row):has(button:focus-visible),
                :is(.topic-row[role='button'], .hotkey-row):has(button:active) {
                    translate: 0 0;
                }

                @media (prefers-reduced-motion: reduce) {
                    :where(button:not(:disabled):not(.hotkey-group-toggle):not(.topic-archive), summary:not(.transcript-autocorrect-group-toggle):not(.vscode-settings-group-toggle), .topic-row[role='button'], .settings-row:not(.settings-row--control):not(.settings-row--job), .hotkey-row:not(.is-saving), .help-card) {
                        translate: 0 0;
                        transition-property: border-color, background, color, box-shadow;
                        will-change: auto;
                    }
                }

        )"
    }
}
