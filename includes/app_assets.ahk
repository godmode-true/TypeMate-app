class AppAssets {
    static InstallCompiledAssets() {
        if !A_IsCompiled
            return

        this.RemoveLegacySoundAssets()
        DirCreate(AppPaths.RuntimeDir() "\64bit")
        DirCreate(AppPaths.RuntimeFile("scripts"))
        DirCreate(AppPaths.RuntimeFile("vlc\lua\extensions"))
        DirCreate(AppPaths.RuntimeFile("vlc\lua\intf\modules"))
        DirCreate(AppPaths.RuntimeFile("vscode-extension"))
        DirCreate(AppPaths.RuntimeFile("vscode-extension\typemate-vscode"))
        DirCreate(AppPaths.RuntimeFile("win11-context-menu"))
        this.InstallLiteralAsset("resources\typemate.ico", AppPaths.AppIconPath(), true)
        this.InstallLiteralAsset("resources\typemate-icon.png", AppPaths.AppIconPngPath(), true)
        if (AppUpdate.bootNonce = "" && AppPaths.selfTestRoot = "")
            this.InstallExplorerDll()
        this.InstallLiteralAsset("resources\win11-context-menu\TypeMate.ContextMenu.msix",
            AppPaths.RuntimeFile("win11-context-menu\TypeMate.ContextMenu.msix"), true)
        this.InstallLiteralAsset("resources\win11-context-menu\certs\TypeMate-ContextMenu.cer",
            AppPaths.RuntimeFile("win11-context-menu\TypeMate-ContextMenu.cer"), true)
        this.InstallLiteralAsset("scripts\register-win11-context-menu.ps1",
            AppPaths.RuntimeFile("scripts\register-win11-context-menu.ps1"), true)
        ; Keep a copy of the DLL in Runtime assets so register.ps1 can refresh ExternalLocation.
        this.InstallLiteralAsset("resources\win11-context-menu\TypeMateContextMenu.dll",
            AppPaths.RuntimeFile("win11-context-menu\TypeMateContextMenu.dll"), true)
        this.InstallLiteralAsset("lib\64bit\WebView2Loader.dll", AppPaths.WebView2LoaderDll())
        this.InstallLiteralAsset("resources\hotstrings.txt", AppPaths.HotstringsIndexPath())
        this.InstallLiteralAsset("resources\hotstrings_catalog.txt", AppPaths.HotstringsCatalogPath())
        this.InstallLiteralAsset("resources\hotstring-brand-names.json", AppPaths.HotstringBrandNamesPath(), true)
        this.InstallLiteralAsset("resources\transcript_autocorrect_defaults.txt", AppPaths.TranscriptAutocorrectDefaultsPath(), true)
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\dictionaries\purpose-clause-rules.txt", AppPaths.PurposeClauseRulesPath(), true)
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\dictionaries\given-names.txt", AppPaths.GivenNamesPath(), true)
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\dictionaries\typemate-kz-terms.txt", AppPaths.RegionalTermsPath(), true)
        this.InstallLiteralAsset("resources\russian_word_forms.txt", AppPaths.RussianWordFormsPath())
        this.InstallLiteralAsset("resources\hyphen_words.tsv", AppPaths.HyphenWordsPath(), true)
        this.InstallLiteralAsset("resources\hyphen_instant_words.tsv", AppPaths.HyphenInstantWordsPath(), true)
        this.InstallLiteralAsset("resources\hyphen_suffix_rules.json", AppPaths.HyphenSuffixRulesPath(), true)
        this.InstallLiteralAsset("resources\hyphen_engine.json", AppPaths.HyphenEnginePath(), true)
        this.InstallLiteralAsset("resources\media-enhance.ps1", AppPaths.MediaEnhanceScriptPath(), true)
        this.InstallLiteralAsset("scripts\prepare-telegram-media.ps1", AppPaths.RuntimeFile("scripts\prepare-telegram-media.ps1"), true)
        ; Edited CC0 recording by Valenspire (Freesound 699496).
        this.InstallLiteralAsset("resources\transcript-reward.wav", AppPaths.TranscriptRewardSoundPath(), true)
        ; CC0 mix: Kenney (switch11), unicaegames (keypress-030), StarNinjas (click.3).
        this.InstallLiteralAsset("resources\manual-fix.wav", AppPaths.TaskSoundPath("manual-fix"), true)
        ; Lower, single-tap edit of the same CC0 mix.
        this.InstallLiteralAsset("resources\speaker-blocked.wav", AppPaths.TaskSoundPath("speaker-blocked"), true)
        ; Two-note edit of glass_006 from Kenney's Interface Sounds (CC0).
        this.InstallLiteralAsset("resources\clipboard-copy.wav", AppPaths.TaskSoundPath("clipboard-copy"), true)
        this.InstallLiteralAsset("resources\task-ready.wav", AppPaths.TaskSoundPath("success"), true)
        this.InstallLiteralAsset("resources\task-attention.wav", AppPaths.TaskSoundPath("error"), true)
        this.InstallLiteralAsset("resources\transcript-reward-emoji.png", AppPaths.TranscriptRewardEmojiPath(), true)
        this.InstallLiteralAsset("resources\FLUENT-EMOJI-LICENSE.txt", AppPaths.RuntimeFile("FLUENT-EMOJI-LICENSE.txt"), true)
        this.InstallLiteralAsset("scripts\sage-correction-server.py", AppPaths.RuntimeFile(
            "scripts\sage-correction-server.py"), true)
        this.InstallLiteralAsset("scripts\sage_correction_lib.py", AppPaths.RuntimeFile(
            "scripts\sage_correction_lib.py"), true)
        this.InstallLiteralAsset("scripts\sage-correction-client.py", AppPaths.RuntimeFile(
            "scripts\sage-correction-client.py"), true)
        this.InstallLiteralAsset("scripts\sage-correction-cli.py", AppPaths.RuntimeFile(
            "scripts\sage-correction-cli.py"), true)
        this.InstallLiteralAsset("scripts\russian_morph_lib.py", AppPaths.RuntimeFile(
            "scripts\russian_morph_lib.py"), true)
        this.InstallLiteralAsset("scripts\russian-morph-cli.py", AppPaths.RuntimeFile(
            "scripts\russian-morph-cli.py"), true)
        this.InstallLiteralAsset("scripts\sage-download-model.py", AppPaths.RuntimeFile(
            "scripts\sage-download-model.py"), true)
        this.InstallLiteralAsset("scripts\install-sage-deps.ps1", AppPaths.RuntimeFile(
            "scripts\install-sage-deps.ps1"), true)
        this.InstallLiteralAsset("resources\vlc\lua\extensions\time_ext.lua", AppPaths.RuntimeFile(
            "vlc\lua\extensions\time_ext.lua"))
        this.InstallLiteralAsset("resources\vlc\lua\intf\time_intf.lua", AppPaths.RuntimeFile("vlc\lua\intf\time_intf.lua"))
        this.InstallLiteralAsset("resources\vlc\lua\intf\modules\time_intf.lua", AppPaths.RuntimeFile(
            "vlc\lua\intf\modules\time_intf.lua"))
        this.InstallLiteralAsset("resources\vscode\install-profile-extension.ps1", AppPaths.RuntimeFile(
            "vscode-extension\install-profile-extension.ps1"), true)
        this.InstallLiteralAsset("scripts\setup-transcriber-profile.ps1", AppPaths.RuntimeFile(
            "vscode-extension\setup-transcriber-profile.ps1"), true)
        this.InstallLiteralAsset("resources\vscode\transcriber-profile.json", AppPaths.RuntimeFile(
            "vscode-extension\transcriber-profile.json"), true)
        this.InstallLiteralAsset("resources\vscode\typemate-vscode.vsix", AppPaths.RuntimeFile(
            "vscode-extension\typemate-vscode.vsix"), true)
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\package.json", AppPaths.RuntimeFile(
            "vscode-extension\typemate-vscode\package.json"), true)
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\extension.js", AppPaths.RuntimeFile(
            "vscode-extension\typemate-vscode\extension.js"))
        this.InstallLiteralAsset("vscode-extension\typemate-vscode\README.md", AppPaths.RuntimeFile(
            "vscode-extension\typemate-vscode\README.md"))
    }

    static InstallExplorerDll() {
        if A_IsCompiled
            this.InstallLiteralAsset("resources\win11-context-menu\TypeMateContextMenu.dll",
                A_ScriptDir "\TypeMateContextMenu.dll", true)
    }

    static RemoveLegacySoundAssets() {
        if !A_IsCompiled
            return

        legacyDir := AppPaths.RuntimeFile("sounds")
        if !DirExist(legacyDir)
            return

        try {
            DirDelete(legacyDir, true)
        } catch as err {
            try AppErrorHandler.WriteLog(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")
                " [AppAssets.RemoveLegacySoundAssets] failed | path=" legacyDir " | error=" err.Message)
        }
    }

    static InstallLiteralAsset(source, destination, replaceExisting := false) {
        pendingDestination := destination ".pending"

        ; A prior extraction may have been interrupted at any byte.
        ; Only publish a file extracted by this run of the embedded installer.
        if !replaceExisting && this.HasValidInstalledAsset(destination) {
            try FileDelete(pendingDestination)
            return
        }

        try FileDelete(pendingDestination)
        try {
            if (source = "resources\typemate.ico")
                FileInstall "resources\typemate.ico", pendingDestination, 1
            else if (source = "resources\typemate-icon.png")
                FileInstall "resources\typemate-icon.png", pendingDestination, 1
            else if (source = "resources\win11-context-menu\TypeMateContextMenu.dll")
                FileInstall "resources\win11-context-menu\TypeMateContextMenu.dll", pendingDestination, 1
            else if (source = "resources\win11-context-menu\TypeMate.ContextMenu.msix")
                FileInstall "resources\win11-context-menu\TypeMate.ContextMenu.msix", pendingDestination, 1
            else if (source = "resources\win11-context-menu\certs\TypeMate-ContextMenu.cer")
                FileInstall "resources\win11-context-menu\certs\TypeMate-ContextMenu.cer", pendingDestination, 1
            else if (source = "scripts\register-win11-context-menu.ps1")
                FileInstall "scripts\register-win11-context-menu.ps1", pendingDestination, 1
            else if (source = "lib\64bit\WebView2Loader.dll")
                FileInstall "lib\64bit\WebView2Loader.dll", pendingDestination, 1
            else if (source = "resources\hotstrings.txt")
                FileInstall "resources\hotstrings.txt", pendingDestination, 1
            else if (source = "resources\hotstrings_catalog.txt")
                FileInstall "resources\hotstrings_catalog.txt", pendingDestination, 1
            else if (source = "resources\hotstring-brand-names.json")
                FileInstall "resources\hotstring-brand-names.json", pendingDestination, 1
            else if (source = "resources\transcript_autocorrect_defaults.txt")
                FileInstall "resources\transcript_autocorrect_defaults.txt", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\dictionaries\purpose-clause-rules.txt")
                FileInstall "vscode-extension\typemate-vscode\dictionaries\purpose-clause-rules.txt", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\dictionaries\given-names.txt")
                FileInstall "vscode-extension\typemate-vscode\dictionaries\given-names.txt", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\dictionaries\typemate-kz-terms.txt")
                FileInstall "vscode-extension\typemate-vscode\dictionaries\typemate-kz-terms.txt", pendingDestination, 1
            else if (source = "resources\russian_word_forms.txt")
                FileInstall "resources\russian_word_forms.txt", pendingDestination, 1
            else if (source = "resources\hyphen_words.tsv")
                FileInstall "resources\hyphen_words.tsv", pendingDestination, 1
            else if (source = "resources\hyphen_instant_words.tsv")
                FileInstall "resources\hyphen_instant_words.tsv", pendingDestination, 1
            else if (source = "resources\hyphen_suffix_rules.json")
                FileInstall "resources\hyphen_suffix_rules.json", pendingDestination, 1
            else if (source = "resources\hyphen_engine.json")
                FileInstall "resources\hyphen_engine.json", pendingDestination, 1
            else if (source = "resources\media-enhance.ps1")
                FileInstall "resources\media-enhance.ps1", pendingDestination, 1
            else if (source = "scripts\prepare-telegram-media.ps1")
                FileInstall "scripts\prepare-telegram-media.ps1", pendingDestination, 1
            else if (source = "resources\transcript-reward.wav")
                FileInstall "resources\transcript-reward.wav", pendingDestination, 1
            else if (source = "resources\manual-fix.wav")
                FileInstall "resources\manual-fix.wav", pendingDestination, 1
            else if (source = "resources\speaker-blocked.wav")
                FileInstall "resources\speaker-blocked.wav", pendingDestination, 1
            else if (source = "resources\clipboard-copy.wav")
                FileInstall "resources\clipboard-copy.wav", pendingDestination, 1
            else if (source = "resources\task-ready.wav")
                FileInstall "resources\task-ready.wav", pendingDestination, 1
            else if (source = "resources\task-attention.wav")
                FileInstall "resources\task-attention.wav", pendingDestination, 1
            else if (source = "resources\transcript-reward-emoji.png")
                FileInstall "resources\transcript-reward-emoji.png", pendingDestination, 1
            else if (source = "resources\FLUENT-EMOJI-LICENSE.txt")
                FileInstall "resources\FLUENT-EMOJI-LICENSE.txt", pendingDestination, 1
            else if (source = "scripts\sage-correction-server.py")
                FileInstall "scripts\sage-correction-server.py", pendingDestination, 1
            else if (source = "scripts\sage_correction_lib.py")
                FileInstall "scripts\sage_correction_lib.py", pendingDestination, 1
            else if (source = "scripts\sage-correction-client.py")
                FileInstall "scripts\sage-correction-client.py", pendingDestination, 1
            else if (source = "scripts\sage-correction-cli.py")
                FileInstall "scripts\sage-correction-cli.py", pendingDestination, 1
            else if (source = "scripts\russian_morph_lib.py")
                FileInstall "scripts\russian_morph_lib.py", pendingDestination, 1
            else if (source = "scripts\russian-morph-cli.py")
                FileInstall "scripts\russian-morph-cli.py", pendingDestination, 1
            else if (source = "scripts\sage-download-model.py")
                FileInstall "scripts\sage-download-model.py", pendingDestination, 1
            else if (source = "scripts\install-sage-deps.ps1")
                FileInstall "scripts\install-sage-deps.ps1", pendingDestination, 1
            else if (source = "resources\vlc\lua\extensions\time_ext.lua")
                FileInstall "resources\vlc\lua\extensions\time_ext.lua", pendingDestination, 1
            else if (source = "resources\vlc\lua\intf\time_intf.lua")
                FileInstall "resources\vlc\lua\intf\time_intf.lua", pendingDestination, 1
            else if (source = "resources\vlc\lua\intf\modules\time_intf.lua")
                FileInstall "resources\vlc\lua\intf\modules\time_intf.lua", pendingDestination, 1
            else if (source = "resources\vscode\install-profile-extension.ps1")
                FileInstall "resources\vscode\install-profile-extension.ps1", pendingDestination, 1
            else if (source = "scripts\setup-transcriber-profile.ps1")
                FileInstall "scripts\setup-transcriber-profile.ps1", pendingDestination, 1
            else if (source = "scripts\update-release.ps1")
                FileInstall "scripts\update-release.ps1", pendingDestination, 1
            else if (source = "resources\vscode\transcriber-profile.json")
                FileInstall "resources\vscode\transcriber-profile.json", pendingDestination, 1
            else if (source = "resources\vscode\typemate-vscode.vsix")
                FileInstall "resources\vscode\typemate-vscode.vsix", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\package.json")
                FileInstall "vscode-extension\typemate-vscode\package.json", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\extension.js")
                FileInstall "vscode-extension\typemate-vscode\extension.js", pendingDestination, 1
            else if (source = "vscode-extension\typemate-vscode\README.md")
                FileInstall "vscode-extension\typemate-vscode\README.md", pendingDestination, 1

            else
                throw Error("Unknown embedded asset: " source)
            if !this.PromotePendingAsset(pendingDestination, destination, replaceExisting)
                throw Error("Could not publish embedded asset: " source)
        } catch as err {
            try FileDelete(pendingDestination)
            if this.HasValidInstalledAsset(destination)
                return
            AppErrorHandler.Report("AppAssets.InstallCompiledAsset (" destination ")", err)
        }
    }

    static HasValidInstalledAsset(path) {
        if !FileExist(path)
            return false

        try return FileGetSize(path) > 0
        return false
    }

    static PromotePendingAsset(source, destination, replaceExisting := false) {
        if !this.HasValidInstalledAsset(source)
            return false

        destDir := ""
        try SplitPath(destination, , &destDir)
        if (destDir != "")
            DirCreate(destDir)

        if this.HasValidInstalledAsset(destination) {
            if replaceExisting {
                try {
                    if (FileGetSize(source) = FileGetSize(destination)) {
                        incoming := FileRead(source, "RAW")
                        installed := FileRead(destination, "RAW")
                        if (incoming.Size = installed.Size && !DllCall("msvcrt\memcmp", "Ptr", incoming.Ptr,
                            "Ptr", installed.Ptr, "UPtr", incoming.Size, "CDecl Int")) {
                            FileDelete(source)
                            return true
                        }
                    }
                }
            } else {
                try FileDelete(source)
                return true
            }
        }

        ; Same-directory replacement must keep the working copy if the target is locked.
        return AppUtil.CommitDurableFile(source, destination)
    }
}
