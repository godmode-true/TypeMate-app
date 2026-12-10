; Dashboard WebView client script (composed from panel modules).
class DashboardScript {
    static Content() {
        return UiWebView.DragScrollScript()
            . UiWebView.PaintToggleScript()
            . UiWebView.InlineCompletionScript()
            . NameInputDialog.InputScript()
            . HotstringBrandSuggestions.Script()
            . DashboardScriptBootstrap.Part()
            . DashboardScriptSelect.Part()
            . DashboardScriptShared.Part()
            . DashboardScriptNames.Part()
            . DashboardScriptTranscript.Part()
            . DashboardScriptSettings.Part()
            . DashboardScriptJobs.Part()
            . DashboardScriptUi.Part()
            . DashboardScriptHotstrings.Part()
            . DashboardScriptHotkeys.Part()
            . DashboardScriptSearchInputs.Part()
            . DashboardScriptSectionSearch.Part()
            . DashboardScriptShell.Part()
            . DashboardScriptRuntime.Part()
    }
}
