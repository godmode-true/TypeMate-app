class AppPaths {
    static appName := "TypeMate"
    static selfTestRoot := ""

    static UserDataDir() {
        return A_IsCompiled
            ? this.PersistentUserDataDir()
                : A_ScriptDir "\data"
    }

    ; Participant names are shared with the VS Code extension, so their path
    ; must not change when TypeMate switches between source and compiled mode.
    static PersistentUserDataDir() {
        roaming := this.selfTestRoot != "" ? this.selfTestRoot "\Roaming" : A_AppData
        return roaming "\" this.appName
    }

    static NamesFile() {
        return this.PersistentUserDataDir() "\names.txt"
    }

    static GivenNamesPath() {
        file := "vscode-extension\typemate-vscode\dictionaries\given-names.txt"
        return A_IsCompiled ? this.RuntimeFile("given-names.txt") : A_ScriptDir "\" file
    }

    static RegionalTermsPath() {
        file := "vscode-extension\typemate-vscode\dictionaries\typemate-kz-terms.txt"
        return A_IsCompiled ? this.RuntimeFile("typemate-kz-terms.txt") : A_ScriptDir "\" file
    }

    static NamesLegacyFile() {
        return A_IsCompiled
            ? A_ScriptDir "\..\data\names.txt"
                : A_ScriptDir "\data\names.txt"
    }

    static NamesLegacyMigrationMarkerFile() {
        return this.PersistentUserDataDir() "\names-legacy-union-v1.done"
    }

    static RuntimeDir() {
        baseDir := this.SharedRuntimeDir()
        return AppUpdate.IsManaged() ? baseDir "\releases\" AppUpdate.Version() : baseDir
    }

    static SharedRuntimeDir() {
        return A_IsCompiled ? this.LocalAppDataDir() "\" this.appName "\Runtime" : A_ScriptDir
    }

    static PublishRuntimeSelection() {
        if !A_IsCompiled
            return

        selection := AppUpdate.IsManaged() ? AppUpdate.Version() : "shared"
        if !AppUtil.WriteTextAtomic(this.SharedRuntimeDir() "\current-release.txt", selection "`n", "UTF-8-RAW")
            throw Error("Could not publish the active TypeMate runtime.")
    }

    static UserDataFile(fileName) {
        return this.UserDataDir() "\" fileName
    }

    static JobsDir() {
        return this.UserDataFile("jobs")
    }

    static InboxDir() {
        return this.UserDataFile("inbox")
    }

    static VlcSubtitlesDir() {
        return this.UserDataFile("vlc-subtitles")
    }

    static RuntimeFile(relativePath) {
        return this.RuntimeDir() "\" relativePath
    }

    static WebView2LoaderDll() {
        return A_IsCompiled
            ? this.RuntimeFile("64bit\WebView2Loader.dll")
                : A_ScriptDir "\lib\64bit\WebView2Loader.dll"
    }

    static AppIconPath() {
        return A_IsCompiled
            ? this.RuntimeFile("TypeMate.ico")
                : A_ScriptDir "\resources\typemate.ico"
    }

    static AppIconPngPath() {
        return A_IsCompiled
            ? this.RuntimeFile("typemate-icon.png")
            : A_ScriptDir "\resources\typemate-icon.png"
    }

    static HotstringsIndexPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hotstrings.txt")
                : A_ScriptFullPath
    }

    static HotstringsCatalogPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hotstrings_catalog.txt")
                : A_ScriptDir "\resources\hotstrings_catalog.txt"
    }

    static HotstringBrandNamesPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hotstring-brand-names.json")
            : A_ScriptDir "\resources\hotstring-brand-names.json"
    }

    static TranscriptAutocorrectDefaultsPath() {
        return A_IsCompiled
            ? this.RuntimeFile("transcript_autocorrect_defaults.txt")
                : A_ScriptDir "\resources\transcript_autocorrect_defaults.txt"
    }

    static PurposeClauseRulesPath() {
        return A_IsCompiled ? this.RuntimeFile("purpose-clause-rules.txt")
            : A_ScriptDir "\vscode-extension\typemate-vscode\dictionaries\purpose-clause-rules.txt"
    }

    static RussianWordFormsPath() {
        return A_IsCompiled
            ? this.RuntimeFile("russian_word_forms.txt")
                : A_ScriptDir "\resources\russian_word_forms.txt"
    }

    static HyphenWordsPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hyphen_words.tsv")
                : A_ScriptDir "\resources\hyphen_words.tsv"
    }

    static HyphenSuffixRulesPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hyphen_suffix_rules.json")
                : A_ScriptDir "\resources\hyphen_suffix_rules.json"
    }

    static HyphenInstantWordsPath() {
        return A_IsCompiled
            ? this.RuntimeFile("hyphen_instant_words.tsv")
                : A_ScriptDir "\resources\hyphen_instant_words.tsv"
    }

    static HyphenEnginePath() {
        return A_IsCompiled
            ? this.RuntimeFile("hyphen_engine.json")
                : A_ScriptDir "\resources\hyphen_engine.json"
    }

    static MediaEnhanceScriptPath() {
        return A_IsCompiled
            ? this.RuntimeFile("media-enhance.ps1")
                : A_ScriptDir "\resources\media-enhance.ps1"
    }

    static TranscriptRewardSoundPath() {
        return A_IsCompiled
            ? this.RuntimeFile("transcript-reward.wav")
            : A_ScriptDir "\resources\transcript-reward.wav"
    }

    static TranscriptRewardEmojiPath() {
        return A_IsCompiled
            ? this.RuntimeFile("transcript-reward-emoji.png")
            : A_ScriptDir "\resources\transcript-reward-emoji.png"
    }

    static TaskSoundPath(kind) {
        switch kind {
            case "manual-fix": name := "manual-fix.wav"
            case "speaker-blocked": name := "speaker-blocked.wav"
            case "clipboard-copy": name := "clipboard-copy.wav"
            case "error": name := "task-attention.wav"
            default: name := "task-ready.wav"
        }
        return A_IsCompiled ? this.RuntimeFile(name) : A_ScriptDir "\resources\" name
    }

    static LocalAppDataDir() {
        if this.selfTestRoot != ""
            return this.selfTestRoot "\Local"
        localAppData := EnvGet("LOCALAPPDATA")
        return localAppData != ""
            ? localAppData
                : RegExReplace(A_AppData, "\\Roaming$", "\Local")
    }
}
