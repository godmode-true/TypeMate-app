class VlcBehaviorSettings {
    static section := "VlcBehavior"
    static initialized := false
    static layoutWithVscode := true
    static layoutTopOffset := 15
    static layoutWidthPercent := 99.9
    static layoutHeightPercent := 77.7
    static autoSwitchEnhancedPlayback := true
    static pauseBackstepSeconds := 0.75

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.layoutWithVscode := this.ReadBool("layoutWithVscode", true)
        this.layoutTopOffset := this.ReadPixels("layoutTopOffset", 15)
        this.layoutWidthPercent := this.ReadPercent("layoutWidthPercent", 99.9)
        this.layoutHeightPercent := this.ReadPercent("layoutHeightPercent", 77.7)
        this.autoSwitchEnhancedPlayback := this.ReadBool("autoSwitchEnhancedPlayback", true)
        this.pauseBackstepSeconds := this.ReadSeconds("pauseBackstepSeconds", 0.75)
        this.Apply()
        this.initialized := true
    }

    static IsLayoutWithVscodeEnabled() {
        if !this.initialized
            this.Init()

        return this.layoutWithVscode
    }

    static IsDoubleEscFocusEnabled() {
        return this.IsLayoutWithVscodeEnabled()
    }

    static IsAutoSwitchEnhancedPlaybackEnabled() {
        if !this.initialized
            this.Init()

        return this.autoSwitchEnhancedPlayback
    }

    static PauseBackstepSecondsValue() {
        if !this.initialized
            this.Init()

        return this.pauseBackstepSeconds
    }

    static LayoutTopOffsetValue() {
        if !this.initialized
            this.Init()

        return this.layoutTopOffset
    }

    static LayoutWidthPercentValue() {
        if !this.initialized
            this.Init()

        return this.layoutWidthPercent
    }

    static LayoutHeightPercentValue() {
        if !this.initialized
            this.Init()

        return this.layoutHeightPercent
    }

    static LayoutWidthFraction() {
        return this.LayoutWidthPercentValue() / 100
    }

    static LayoutHeightFraction() {
        return this.LayoutHeightPercentValue() / 100
    }

    static SetLayoutWithVscodeEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.layoutWithVscode := !!enabled
        IniWrite(this.layoutWithVscode ? "1" : "0", this.SettingsPath(), this.section, "layoutWithVscode")
        return this.layoutWithVscode
    }

    static SetLayoutTopOffset(value) {
        if !this.initialized
            this.Init()

        this.layoutTopOffset := this.NormalizePixels(value, 15)
        IniWrite(String(this.layoutTopOffset), this.SettingsPath(), this.section, "layoutTopOffset")
        return this.layoutTopOffset
    }

    static SetLayoutWidthPercent(value) {
        if !this.initialized
            this.Init()

        this.layoutWidthPercent := this.NormalizePercent(value, 99.9)
        IniWrite(this.FormatPercent(this.layoutWidthPercent), this.SettingsPath(), this.section, "layoutWidthPercent")
        return this.layoutWidthPercent
    }

    static SetLayoutHeightPercent(value) {
        if !this.initialized
            this.Init()

        this.layoutHeightPercent := this.NormalizePercent(value, 77.7)
        IniWrite(this.FormatPercent(this.layoutHeightPercent), this.SettingsPath(), this.section, "layoutHeightPercent")
        return this.layoutHeightPercent
    }

    static SetAutoSwitchEnhancedPlaybackEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.autoSwitchEnhancedPlayback := !!enabled
        IniWrite(this.autoSwitchEnhancedPlayback ? "1" : "0", this.SettingsPath(), this.section, "autoSwitchEnhancedPlayback")
        return this.autoSwitchEnhancedPlayback
    }

    static SetPauseBackstepSeconds(value) {
        if !this.initialized
            this.Init()

        this.pauseBackstepSeconds := this.NormalizeSeconds(value, 0.75)
        IniWrite(this.FormatSeconds(this.pauseBackstepSeconds), this.SettingsPath(), this.section, "pauseBackstepSeconds")
        this.Apply()
        return this.pauseBackstepSeconds
    }

    static ResetToDefaults() {
        if !this.initialized
            this.Init()

        this.layoutWithVscode := true
        this.layoutTopOffset := 15
        this.layoutWidthPercent := 99.9
        this.layoutHeightPercent := 77.7
        this.autoSwitchEnhancedPlayback := true
        this.pauseBackstepSeconds := 0.75
        IniWrite("1", this.SettingsPath(), this.section, "layoutWithVscode")
        IniWrite("15", this.SettingsPath(), this.section, "layoutTopOffset")
        IniWrite(this.FormatPercent(this.layoutWidthPercent), this.SettingsPath(), this.section, "layoutWidthPercent")
        IniWrite(this.FormatPercent(this.layoutHeightPercent), this.SettingsPath(), this.section, "layoutHeightPercent")
        IniWrite("1", this.SettingsPath(), this.section, "autoSwitchEnhancedPlayback")
        IniWrite(this.FormatSeconds(this.pauseBackstepSeconds), this.SettingsPath(), this.section, "pauseBackstepSeconds")
        this.Apply()
        return true
    }

    static Apply() {
        try VlcController.pauseBackstepSeconds := this.pauseBackstepSeconds
    }

    static ReadBool(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, defaultValue ? "1" : "0")
        enabled := value = "1"
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, key)
        return enabled
    }

    static ReadSeconds(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, this.FormatSeconds(defaultValue))
        seconds := this.NormalizeSeconds(value, defaultValue)
        IniWrite(this.FormatSeconds(seconds), this.SettingsPath(), this.section, key)
        return seconds
    }

    static ReadPixels(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, String(defaultValue))
        pixels := this.NormalizePixels(value, defaultValue)
        IniWrite(String(pixels), this.SettingsPath(), this.section, key)
        return pixels
    }

    static ReadPercent(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, this.FormatPercent(defaultValue))
        percent := this.NormalizePercent(value, defaultValue)
        IniWrite(this.FormatPercent(percent), this.SettingsPath(), this.section, key)
        return percent
    }

    static NormalizeSeconds(value, defaultValue) {
        try seconds := value + 0
        catch
            seconds := defaultValue

        if (seconds < 0)
            seconds := 0
        if (seconds > 10)
            seconds := 10

        return Round(seconds, 2)
    }

    static NormalizePixels(value, defaultValue) {
        try pixels := Round(value + 0)
        catch
            pixels := defaultValue

        if (pixels < 0)
            pixels := 0
        if (pixels > 400)
            pixels := 400

        return pixels
    }

    static NormalizePercent(value, defaultValue) {
        try percent := value + 0
        catch
            percent := defaultValue

        if (percent < 20)
            percent := 20
        if (percent > 100)
            percent := 100

        return Round(percent, 1)
    }

    static FormatSeconds(seconds) {
        value := StrReplace(Format("{:.2f}", seconds), ",", ".")
        value := RegExReplace(value, "0+$", "")
        value := RegExReplace(value, "\.$", "")
        return value = "" ? "0" : value
    }

    static FormatPercent(percent) {
        value := StrReplace(Format("{:.1f}", percent), ",", ".")
        value := RegExReplace(value, "0+$", "")
        value := RegExReplace(value, "\.$", "")
        return value = "" ? "0" : value
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }
}
