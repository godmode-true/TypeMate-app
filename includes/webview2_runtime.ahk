class WebView2Runtime {
    static clientGuid := "{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
    static bootstrapperUrl := "https://go.microsoft.com/fwlink/p/?LinkId=2124703"
    static installPromptShown := false
    static installing := false

    static EnsureInstalled() {
        if this.IsInstalled()
            return true

        if this.installPromptShown
            return false

        this.installPromptShown := true
        result := ThemedDialog.Confirm(
            "WebView2 Runtime",
            "Для рабочей панели TypeMate нужен Microsoft Edge WebView2 Runtime.`n"
            . "(Также используется для Google-окна.)`n`n"
            . "AutoHotkey устанавливать не нужно: он уже внутри TypeMate.exe.`n`n"
            . "Установить WebView2 Runtime автоматически? Нужен интернет.",
            "Установить",
            "Не сейчас"
        )

        if !result
            return false

        return this.Install()
    }

    static IsInstalled() {
        for key in this.RegistryKeys() {
            try {
                version := RegRead(key, "pv")
                if (version != "" && version != "0.0.0.0")
                    return true
            }
        }
        return false
    }

    static Install(background := false) {
        if this.installing
            return false
        this.installing := true
        try {
            installerPath := A_Temp "\TypeMate-WebView2Setup.exe"

            try {
                if FileExist(installerPath)
                    FileDelete(installerPath)

                Download(this.bootstrapperUrl, installerPath)
                HiddenProcess.RunWait('"' installerPath '" /silent /install', "", 900000)
            } catch as err {
                this.InstallError(background,
                    "Не удалось автоматически установить WebView2 Runtime.`n`n"
                    . "Можно установить вручную с сайта Microsoft:`n"
                    . "https://developer.microsoft.com/microsoft-edge/webview2/`n`n"
                    . err.Message
                )
                return false
            }

            if this.IsInstalled()
                return true

            this.InstallError(background,
                "Установщик WebView2 завершился, но Runtime пока не найден.`n"
                . "Попробуй перезапустить TypeMate или установить WebView2 Runtime вручную."
            )
            return false
        } finally {
            this.installing := false
        }
    }

    static InstallError(background, message) {
        if background {
            this.installPromptShown := false
            NotificationCenter.Show("WebView2 Runtime", "Не удалось установить компонент. Откройте TypeMate для повтора.", "error")
        } else
            ThemedDialog.Alert("WebView2 Runtime", message)
    }

    static RegistryKeys() {
        guid := this.clientGuid
        return [
            "HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\" guid,
            "HKLM\SOFTWARE\Microsoft\EdgeUpdate\Clients\" guid,
            "HKCU\Software\Microsoft\EdgeUpdate\Clients\" guid
        ]
    }
}
