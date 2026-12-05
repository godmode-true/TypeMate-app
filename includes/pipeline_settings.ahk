class PipelineSettings {
    static section := "Pipeline"
    static initialized := false
    static enhanceAudioEnabled := false

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.enhanceAudioEnabled := this.ReadBool("enhanceAudioEnabled")
        this.Apply()
        this.initialized := true
    }

    static IsEnhanceAudioEnabled() {
        if !this.initialized
            this.Init()
        return this.enhanceAudioEnabled
    }

    static SetEnhanceAudioEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.enhanceAudioEnabled := !!enabled
        IniWrite(this.enhanceAudioEnabled ? "1" : "0", this.SettingsPath(), this.section, "enhanceAudioEnabled")
        return this.enhanceAudioEnabled
    }

    static ResetToDefaults() {
        if !this.initialized
            this.Init()

        this.enhanceAudioEnabled := false
        this.Apply()
        return this.enhanceAudioEnabled
    }

    static Apply() {
        IniWrite(this.enhanceAudioEnabled ? "1" : "0", this.SettingsPath(), this.section, "enhanceAudioEnabled")
    }

    static ReadBool(key, defaultValue := false) {
        value := IniRead(this.SettingsPath(), this.section, key, defaultValue ? "1" : "0")
        return value = "1" || StrLower(value) = "true" || StrLower(value) = "yes"
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}
