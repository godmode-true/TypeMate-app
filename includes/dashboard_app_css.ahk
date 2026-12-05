; Dashboard-specific WebView styles layered on UiWebView tokens.
class DashboardAppCss {
    static Content() {
        return DashboardAppCssPrimitives.Part()
            . DashboardAppCssLayout.Part()
            . DashboardAppCssHotstrings.Part()
            . DashboardAppCssSettings.Part()
            . DashboardAppCssNames.Part()
            . DashboardAppCssJobs.Part()
            . DashboardAppCssHelp.Part()
            . DashboardAppCssComponents.Part()
            . DashboardAppCssModals.Part()
            . DashboardAppCssHotkeys.Part()
            . DashboardAppCssControls.Part()
            . DashboardAppCssTypography.Part()
            . DashboardAppCssAlignment.Part()
            . DashboardAppCssMotion.Part()
            . DashboardAppCssResponsive.Part()
    }
}
