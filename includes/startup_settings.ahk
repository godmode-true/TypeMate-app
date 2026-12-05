class StartupSettings {
    static section := "Startup"
    static key := "autoStartWithWindows"
    static runValueName := "TypeMate"
    static initialized := false
    static enabled := true

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        value := IniRead(this.SettingsPath(), this.section, this.key, "__missing__")
        if (value = "__missing__") {
            this.enabled := true
            IniWrite("1", this.SettingsPath(), this.section, this.key)
        } else {
            this.enabled := value = "1"
        }

        this.Apply()
        this.initialized := true
    }

    static IsEnabled() {
        if !this.initialized
            this.Init()

        return this.enabled
    }

    static SetEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.enabled := !!enabled
        IniWrite(this.enabled ? "1" : "0", this.SettingsPath(), this.section, this.key)
        this.Apply()
        return this.enabled
    }

    static ResetToDefault() {
        if !this.initialized
            this.Init()

        this.enabled := true
        IniWrite("1", this.SettingsPath(), this.section, this.key)
        this.Apply()
        return this.enabled
    }

    static Apply() {
        try {
            if this.enabled {
                command := this.StartupCommand()
                if (command != "")
                    RegWrite(command, "REG_SZ", this.RunKeyPath(), this.runValueName)
                return
            }

            try RegDelete(this.RunKeyPath(), this.runValueName)
        }
    }

    static StartupCommand() {
        if A_IsCompiled
            return '"' A_ScriptFullPath '" --background --windows-startup'

        if (A_AhkPath = "")
            return ""

        return '"' A_AhkPath '" "' A_ScriptFullPath '" --background --windows-startup'
    }

    static RunKeyPath() {
        return "HKCU\Software\Microsoft\Windows\CurrentVersion\Run"
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}
