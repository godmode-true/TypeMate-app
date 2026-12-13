; НАСТРОЙКИ СКРИПТА
#Requires AutoHotkey v2
;@Ahk2Exe-SetName TypeMate
;@Ahk2Exe-SetDescription TypeMate for Windows
;@Ahk2Exe-SetOrigFilename TypeMate.exe
; Single instance is enforced by AppLaunch.AcquireInstanceOrExit() via a named mutex.
#SingleInstance Off
#Warn VarUnset, Off

; ПОДКЛЮЧЕНИЕ МОДУЛЕЙ
#Include includes\app_paths.ahk
#Include includes\app_util.ahk
#Include includes\app_error_handler.ahk
#Include includes\app_assets.ahk
#Include includes\hidden_process.ahk
#Include includes\vibe_setup.ahk
#Include includes\pipeline_settings.ahk
#Include includes\deepfilter_setup.ahk
#Include includes\audio_enhance.ahk
#Include includes\ui_webview.ahk
#Include includes\ui_native.ahk
#Include includes\themed_dialog.ahk
#Include includes\transcription_setup_dialog.ahk
#Include includes\notification_center.ahk
#Include includes\jobs.ahk
#Include includes\subtitle_correction_suggestions.ahk
#Include includes\media_actions.ahk
#Include includes\transcript_media_duration.ahk
#Include includes\social_profile.ahk
#Include includes\word_export.ahk
#Include includes\media_folder_watcher.ahk
#Include includes\shell_context_menu.ahk
#Include includes\app_controller.ahk
#Include includes\app_launch.ahk
#Include scripts\setup-diagnostics.ahk
#Include includes\app_update.ahk
#Include includes\window_bounds.ahk
; Dashboard WebView split: shell/css/script/panels must load before dashboard.ahk.
; dashboard_bridge.ahk loads before dashboard.ahk; sage_setup follows dashboard (Dashboard.DependencyStatuses).
#Include includes\dashboard_shell.ahk
#Include includes\dashboard_app_css_primitives.ahk
#Include includes\dashboard_app_css_layout.ahk
#Include includes\dashboard_app_css_hotstrings.ahk
#Include includes\dashboard_app_css_settings.ahk
#Include includes\dashboard_app_css_names.ahk
#Include includes\dashboard_app_css_jobs.ahk
#Include includes\dashboard_app_css_help.ahk
#Include includes\dashboard_app_css_components.ahk
#Include includes\dashboard_app_css_modals.ahk
#Include includes\dashboard_app_css_hotkeys.ahk
#Include includes\dashboard_app_css_controls.ahk
#Include includes\dashboard_app_css_typography.ahk
#Include includes\dashboard_app_css_alignment.ahk
#Include includes\dashboard_app_css_motion.ahk
#Include includes\dashboard_app_css_responsive.ahk
#Include includes\dashboard_app_css.ahk
#Include includes\dashboard_script_bootstrap.ahk
#Include includes\dashboard_script_select.ahk
#Include includes\dashboard_script_shared.ahk
#Include includes\dashboard_script_names.ahk
#Include includes\dashboard_script_transcript.ahk
#Include includes\dashboard_script_settings.ahk
#Include includes\dashboard_script_jobs.ahk
#Include includes\dashboard_script_ui.ahk
#Include includes\dashboard_script_hotstrings.ahk
#Include includes\dashboard_script_hotkeys.ahk
#Include includes\dashboard_script_search_inputs.ahk
#Include includes\dashboard_script_section_search.ahk
#Include includes\dashboard_script_shell.ahk
#Include includes\dashboard_script_runtime.ahk
#Include includes\dashboard_script.ahk
#Include includes\dashboard_panels.ahk
#Include includes\dashboard_quick_start.ahk
#Include includes\dashboard_bridge.ahk
#Include includes\dashboard.ahk
#Include includes\vscode_ipc.ahk
#Include includes\sage_setup.ahk
#Include includes\russian_morph.ahk
#Include includes\editor_context.ahk
#Include includes\google_window.ahk
#Include includes\workflow_search.ahk
#Include includes\workflow_tips.ahk
#Include includes\hotkeys.ahk
#Include includes\hotstring_settings.ahk
#Include includes\hotstring_editor.ahk
#Include includes\hotstring_runtime.ahk
#Include includes\user_config.ahk
#Include includes\hotstring_guard.ahk
#Include includes\hotstring_brand_suggestions.ahk
#Include includes\hotstring_create_dialog.ahk
#Include includes\name_input_dialog.ahk
#Include includes\names_confirm_dialog.ahk
#Include includes\names_manager.ahk
#Include includes\accepted_words_manager.ahk
#Include includes\spelling_replacement_manager.ahk
#Include includes\find_replace_dialog.ahk
#Include includes\startup_settings.ahk
#Include includes\vlc_behavior_settings.ahk
#Include includes\vlc_controller.ahk
#Include includes\vlc_setup.ahk
#Include includes\vscode_extension_setup.ahk
#Include includes\webview2_runtime.ahk

TypeMateDashboardBeginNativeDialog() {
    try Dashboard.BeginNativeDialog()
}

TypeMateDashboardEndNativeDialog() {
    try Dashboard.EndNativeDialog()
}

TypeMateDashboardPostJobSummary() {
    try Dashboard.PostJobSummary()
}

TypeMateScheduleActiveSubtitleLoad() {
    ; Force: pipeline finalize often runs while the dashboard is open.
    try AppController.ScheduleActiveSubtitleLoad(true)
}

TypeMateNotificationShow(title, message, kind := "info", durationMs := 3600) {
    try NotificationCenter.Show(title, message, kind, durationMs)
}

TypeMateVibeEnsureReady() {
    return VibeSetup.EnsureReady()
}

TypeMateVibeProgressSummary() {
    return VibeSetup.ProgressSummary()
}

TypeMateSageFindInstallation() {
    return SageSetup.FindInstallation()
}

TypeMateSageEnsureReady() {
    return SageSetup.EnsureReady()
}

TypeMateSageEnsureServerRunning(timeoutMs := 120000, cancelCallback := "") {
    return SageSetup.EnsureServerRunning(timeoutMs, cancelCallback)
}

TypeMateSageApplyToTexts(texts, &appliedCount, &reviewRows := unset, progressCallback := "", cancelCallback := "", ensureServer := true) {
    return SageSetup.ApplyToTextsInternal(texts, &appliedCount, &reviewRows, progressCallback, cancelCallback, ensureServer)
}

if (A_Args.Length > 0 && A_Args[1] = "--self-test") {
    A_IconHidden := true
    AppPaths.selfTestRoot := EnvGet("TYPEMATE_SELF_TEST_ROOT")
    temporarySelfTest := AppPaths.selfTestRoot = ""
    if temporarySelfTest {
        AppPaths.selfTestRoot := A_Temp "\typemate-self-test-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount
        if DirExist(AppPaths.selfTestRoot)
            ExitApp(2)
    }
    includeMorphology := A_Args.Length = 2 && A_Args[2] = "--with-morphology"
    try selfTestCode := RunSelfTest(includeMorphology)
    catch as err {
        AppErrorHandler.WriteStdOut("TypeMate self-test: " err.Message " (" err.What ", line " err.Line ")")
        selfTestCode := 1
    } finally {
        if temporarySelfTest && DirExist(AppPaths.selfTestRoot)
            try DirDelete(AppPaths.selfTestRoot, true)
    }
    ExitApp(selfTestCode)
}

TypeMateReportDeployment() => A_IsCompiled ? "__REPORT_DEPLOYMENT__" : ""

if (A_Args.Length = 1 && A_Args[1] = "--retry-reports") {
    A_IconHidden := true
    if AppUpdate.IsManaged()
        try AppUpdate.Diagnostics().Retry()
    ExitApp()
}

if !AppUpdate.AllowStartup()
    ExitApp(0)

if (A_Args.Length >= 2 && A_Args.Length <= 3 && A_Args[1] = "--export-word") {
    A_IconHidden := true
    ExitApp(WordExport.Run(A_Args[2], A_Args.Length = 3 ? A_Args[3] : ""))
}
if (A_Args.Length = 2 && A_Args[1] = "--remember-transcript-duration") {
    A_IconHidden := true
    media := AppController.LaunchArgumentMediaPath(A_Args[2])
    if (media != "")
        TranscriptMediaDuration.RememberMedia(media)
    ExitApp(0)
}
if (A_Args.Length = 2 && A_Args[1] = "--open-transcript") {
    A_IconHidden := true
    try {
        path := A_Args[2]
        if !FileExist(path) || DirExist(path)
            throw Error("Файл недоступен.")
        VSCodeExtensionSetup.OpenTranscript(path)
    } catch as err {
        MsgBox("Не удалось открыть файл в VS Code.`n`n" err.Message, "TypeMate", 0x10)
        ExitApp(1)
    }
    ExitApp(0)
}
if (A_Args.Length = 2 && A_Args[1] = "--create-text") {
    A_IconHidden := true
    ExitApp(ShellContextMenu.CreateCompanionText(A_Args[2]))
}
if (A_Args.Length = 2 && A_Args[1] = "--create-text-interview") {
    A_IconHidden := true
    ExitApp(ShellContextMenu.CreateCompanionText(A_Args[2], true))
}
if (A_Args.Length = 2 && (A_Args[1] = "--open-or-create-text" || A_Args[1] = "--open-or-create-text-interview")) {
    A_IconHidden := true
    ExitApp(ShellContextMenu.CreateCompanionText(A_Args[2], A_Args[1] = "--open-or-create-text-interview", true))
}

if !AppLaunch.WaitForRestartParent()
    ExitApp(1)

; КОНФИГ СКРИПТА
try ProcessSetPriority("High")
TYPEMATE_EXIT_CLEANUP_DONE := false
OnExit(TypeMateCleanupOnExit, 1)
SetKeyDelay(-1, -1)
SetWinDelay(10)
SetMouseDelay(-1)
; A_PriorKey distinguishes a bare right Shift tap from Shift combined with another key.
KeyHistory(8)
WebViewToo.Template.Framework := StrReplace(WebViewToo.Template.Framework, "<html>", "<html lang='ru'>")
; Utility modes must not leave a tray icon (especially if force-killed mid-run).
if TypeMateIsUtilityLaunch()
    try A_IconHidden := true
; CapsLock is a VLC hotkey — keep lock LEDs in a known-good state for the whole
; session. A restart must always clear stuck Caps/Scroll and restore NumLock.
HotkeySettings.ForceNormalLockStates(true)
OnError(ObjBindMethod(AppErrorHandler, "Handle"))
TYPEMATE_READY := false
TYPEMATE_INSTANCE_RECEIVER := ""
TYPEMATE_INSTANCE_MUTEX := 0
TYPEMATE_STARTED_TICK := 0

; Always recover stuck modifiers/locks on launch (reload and cold start).
EnvSet("TYPEMATE_RELEASE_MODIFIERS_ON_START", "")
if !TypeMateIsUtilityLaunch() {
    SetTimer(() => HotkeySettings.ReleaseStuckInputState(), -100)
    SetTimer(() => HotkeySettings.ForceNormalLockStates(true), -450)
    ; Keep recovery below a perceptible key repeat while the guarded, selective
    ; release avoids disturbing modifiers which are still physically held.
    SetTimer(() => HotkeySettings.WatchLockStates(), 50)
}

if (A_Args.Length > 0 && InStr(A_Args[1], "--dump-transcript-style-dictionary") = 1) {
    AppAssets.InstallCompiledAssets()
    dictionaryContent := JobManager.TranscriptStyleDictionaryContent()
    dumpPath := ""
    dumpCommand := "--dump-transcript-style-dictionary"
    if (A_Args[1] != dumpCommand) {
        dumpPath := Trim(SubStr(A_Args[1], StrLen(dumpCommand) + 1))
        if (SubStr(dumpPath, 1, 1) = "=")
            dumpPath := Trim(SubStr(dumpPath, 2))
    }
    if (dumpPath = "" && A_Args.Length > 1)
        dumpPath := A_Args[2]

    if (dumpPath != "") {
        try {
            SplitPath(dumpPath, , &dumpDir)
            if (dumpDir != "")
                DirCreate(dumpDir)
            dictionaryFile := FileOpen(dumpPath, "w", "UTF-8")
            if !IsObject(dictionaryFile)
                ExitApp(2)
            dictionaryFile.Write(dictionaryContent)
            dictionaryFile.Close()
        } catch as err {
            FileAppend("Failed to write transcript style dictionary dump: " err.Message "`n", "*", "UTF-8")
            ExitApp(2)
        }
    } else {
        FileAppend(dictionaryContent, "*", "UTF-8")
    }
    ExitApp(0)
}

if (A_Args.Length > 0 && A_Args[1] = "--configure-vlc") {
    AppAssets.InstallCompiledAssets()
    VlcSetup.InstallTimeExtension()
    VlcSetup.ApplyConfig(true)
    ExitApp(0)
}

AppLaunch.ConfigureFromArguments()
if !AppLaunch.AcquireInstanceOrExit()
    ExitApp(0)

TYPEMATE_INSTANCE_MUTEX := AppLaunch.mutex
AppLaunch.StartInstanceReceiver()
OnMessage(AppLaunch.InstanceMessage(), TypeMateHandleInstanceMessage)

if AppUpdate.bootNonce != ""
    NotificationCenter.ShowProgress("Обновление TypeMate", "Шаг 2 из 2 · Запуск новой версии", 90)

AppBootstrap.InitCore()
AppBootstrap.InitApplication()
AppBootstrap.OpenDashboardIfNeeded()
AppBootstrap.InitHotstrings()
AppBootstrap.MarkReady()
if !AppUpdate.ConfirmBoot()
    ExitApp(1)
AppBootstrap.CompleteStartupActions()
AppUpdate.Start()

RunSelfTest(includeMorphology := false) {
    missing := []

    try AppAssets.InstallCompiledAssets()
    catch as err {
        missing.Push("Runtime assets could not be installed: " err.Message)
    }

    AddMissingFile(missing, "WebView2Loader.dll", AppPaths.WebView2LoaderDll())
    AddMissingFile(missing, "app icon", AppPaths.AppIconPath())
    AddMissingFile(missing, "hotstrings index", AppPaths.HotstringsIndexPath())
    AddMissingFile(missing, "hotstrings catalog", AppPaths.HotstringsCatalogPath())
    AddMissingFile(missing, "brand names", AppPaths.HotstringBrandNamesPath())
    AddMissingFile(missing, "transcript autocorrect defaults", AppPaths.TranscriptAutocorrectDefaultsPath())
    AddMissingFile(missing, "purpose clause rules", AppPaths.PurposeClauseRulesPath())
    AssertSelfTestEqual(missing, "compiled given names are available to the dashboard",
        InStr(NamesManager.GivenNamesJson(), "Нилуфар") > 0, true)
    AddMissingFile(missing, "Telegram video worker", AppPaths.RuntimeFile("scripts\prepare-telegram-media.ps1"))
    AddMissingFile(missing, "Russian morphology worker", AppPaths.RuntimeFile("scripts\russian-morph-cli.py"))
    AddMissingFile(missing, "Russian morphology library", AppPaths.RuntimeFile("scripts\russian_morph_lib.py"))

    if A_IsCompiled {
        worker := AppPaths.RuntimeFile("scripts\update-release.ps1")
        AppAssets.InstallLiteralAsset("scripts\update-release.ps1", worker, true)
        AddMissingFile(missing, "update worker", worker)
        for file in ["typemate-vscode.vsix", "typemate-vscode\package.json", "setup-transcriber-profile.ps1", "transcriber-profile.json"]
            AddMissingFile(missing, file, AppPaths.RuntimeFile("vscode-extension\" file))
    }

    ; A source checkout is optional for a packaged installation.
    sourceDir := VSCodeExtensionSetup.SourceDir()
    if (sourceDir != "") {
        AddMissingFile(missing, "VS Code extension package", sourceDir "\package.json")
        AddMissingFile(missing, "VS Code extension script", sourceDir "\extension.js")
    }

    if (VSCodeExtensionSetup.VsixPath() = "") {
        missing.Push("VS Code extension VSIX is not available.")
        if (sourceDir = "")
            missing.Push("VS Code extension source directory is not available.")
    }

    if (VSCodeExtensionSetup.ProfileInstallerPath() = "")
        missing.Push("VS Code extension profile installer is not available.")

    AssertSelfTestEqual(missing, "VLC jump forty minutes from the end",
        VlcController.SecondsFromEnd(9175, "40"), 6775)
    AssertSelfTestEqual(missing, "VLC jump with comma decimal minutes",
        VlcController.SecondsFromEnd(90, "0,5"), 60)
    AssertSelfTestEqual(missing, "VLC jump to start of the recording",
        VlcController.SecondsFromEnd(2400, "40"), 0)
    AssertSelfTestEqual(missing, "VLC jump rejects an out-of-range offset",
        VlcController.SecondsFromEnd(1200, "40"), "")

    if A_IsCompiled {
        AssertSelfTestEqual(missing, "default transcript rules are applied to clean subtitles",
            JobManager.ApplyTranscriptAutocorrect("Сначала оффлайн. Потом тоже самое."),
            "Сначала офлайн. Потом то же самое.")
        preparedContext := { autocorrectRules: JobManager.TranscriptAutocorrectRules(), fillerPatterns: [],
            punctuationCommaRules: [], russianHyphenatedRules: JobManager.RussianHyphenatedWordRules() }
        originalSrt := "3`r`n00:00:12,100 --> 00:00:15,000`r`nСначала оффлайн и чтото ещё.`r`n`r`n"
            . "8`r`n00:00:18,100 --> 00:00:19,122`r`n<i>Говорит оффлайн.</i>`r`n"
        preparedSrt := StrReplace(originalSrt, "Сначала оффлайн и чтото", "Сначала офлайн и что-то")
        AssertSelfTestEqual(missing, "existing SRT preparation keeps cue IDs, timecodes, and formatted text",
            JobManager.PrepareExistingSubtitleCues(originalSrt, preparedContext), preparedSrt)
        AssertSelfTestEqual(missing, "existing SRT preparation is safe to retry",
            JobManager.PrepareExistingSubtitleCues(preparedSrt, preparedContext), preparedSrt)
        SpellingReplacementManager.SeedDefaults()
        AssertSelfTestEqual(missing, "default typing replacement is installed",
            Trim(FileRead(SpellingReplacementManager.Directory() "\когад.txt", "UTF-8"), "`r`n"), "когда")
    }
    AssertSelfTestEqual(missing, "subtitle hyphenation preserves an independent pronoun",
        JobManager.ApplyRussianHyphenatedWords("Мы чтото нашли, потому что то письмо сохранилось."),
        "Мы что-то нашли, потому что то письмо сохранилось.")

    AssertSelfTestEqual(
        missing,
        "speaker dash cleanup at transcript start",
        JobManager.RemoveTranscriptSpeakerBulletDashes("- Сзади как сзади."),
        "Сзади как сзади."
    )
    AssertSelfTestEqual(
        missing,
        "speaker dash cleanup between completed replicas",
        JobManager.RemoveTranscriptSpeakerBulletDashes("Так, и чем вы обычно там занимаетесь? - Весело проводим время."
        ),
        "Так, и чем вы обычно там занимаетесь? Весело проводим время."
    )
    AssertSelfTestEqual(
        missing,
        "speaker dash cleanup keeps quoted direct speech dash",
        JobManager.RemoveTranscriptSpeakerBulletDashes("Потом говорит: «Мама?» — «Да»."),
        "Потом говорит: «Мама?» — «Да»."
    )
    AssertSelfTestEqual(
        missing,
        "speaker dash cleanup keeps non-bullet dash text",
        JobManager.RemoveTranscriptSpeakerBulletDashes("Сзади как сзади - это нормально."),
        "Сзади как сзади - это нормально."
    )

    fillerPhrases := JobManager.DefaultTranscriptFillerPhrases()
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup at sentence start",
        JobManager.RemoveTranscriptFillersFromList("Собственно говоря, да, это так.", fillerPhrases),
        "Да, это так."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Да, это так, собственно говоря.", fillerPhrases),
        "Да, это так."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup inside sentence",
        JobManager.RemoveTranscriptFillersFromList("Да, собственно говоря, это так.", fillerPhrases),
        "Да, это так."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup keeps example word",
        JobManager.RemoveTranscriptFillersFromList("только два сладкого, например.", fillerPhrases),
        "только два сладкого, например."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup keeps lexical tam/vot/prosto",
        JobManager.RemoveTranscriptFillersFromList("там просто вот это место.", fillerPhrases),
        "там просто вот это место."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup removes parenthetical vot",
        JobManager.RemoveTranscriptFillersFromList("я думаю, вот, что это так.", fillerPhrases),
        "я думаю, что это так."
    )
    legacyFillerPhrases := fillerPhrases.Clone()
    legacyFillerPhrases.Push("да", "нет", "ага", "угу")
    for reply in ["Да.", "Нет."] {
        AssertSelfTestEqual(
            missing,
            "transcript filler cleanup preserves short reply " reply,
            JobManager.RemoveTranscriptFillersFromList(reply, legacyFillerPhrases),
            reply
        )
    }
    for reaction in ["Ага.", "Угу."] {
        AssertSelfTestEqual(
            missing,
            "transcript filler cleanup drops an enabled reaction " reaction,
            JobManager.RemoveTranscriptFillersFromList(reaction, legacyFillerPhrases),
            ""
        )
    }
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup keeps the answer and removes a redundant acknowledgement",
        JobManager.RemoveTranscriptFillersFromList("Да, угу, это так.", legacyFillerPhrases),
        "Да, это так."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup preserves quoted acknowledgements",
        JobManager.RemoveTranscriptFillersFromList("Ответили «да, угу, это так».", legacyFillerPhrases),
        "Ответили «да, угу, это так»."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler cleanup keeps a short answer between two pauses",
        JobManager.RemoveTranscriptFillersFromList("Угу, игривое, угу.", legacyFillerPhrases),
        "Игривое."
    )
    particleContext := { fillerPatterns: JobManager.TranscriptFillerPatterns(fillerPhrases),
        autocorrectRules: [], punctuationCommaRules: [], russianHyphenatedRules: [] }
    AssertSelfTestEqual(
        missing,
        "transcript polish expands the conjunction and preserves emphasis",
        JobManager.ApplyTranscriptTextRules("Хочу, чтоб было прям отлично.", particleContext),
        "Хочу, чтобы было прямо отлично."
    )
    AssertSelfTestEqual(
        missing,
        "transcript polish keeps emphasis between pause commas",
        JobManager.ApplyTranscriptTextRules("Я, прям, устал.", particleContext),
        "Я прямо устал."
    )
    tipaCommaOnly := [JobManager.TranscriptFillerEntry("типа", { comma: true, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode keeps embedded tipa",
        JobManager.RemoveTranscriptFillersFromList("У него диабет второго типа.", tipaCommaOnly),
        "У него диабет второго типа."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode removes parenthetical tipa",
        JobManager.RemoveTranscriptFillersFromList("Я, типа, думаю.", tipaCommaOnly),
        "Я думаю."
    )
    tipaWordOnly := [JobManager.TranscriptFillerEntry("типа", { comma: false, word: true })]
    AssertSelfTestEqual(
        missing,
        "transcript filler word mode preserves a meaningful noun",
        JobManager.RemoveTranscriptFillersFromList("У него диабет второго типа.", tipaWordOnly),
        "У него диабет второго типа."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler word mode still removes parenthetical tipa",
        JobManager.RemoveTranscriptFillersFromList("Типа, говорю.", tipaWordOnly),
        "Говорю."
    )
    tipaDisabled := [JobManager.TranscriptFillerEntry("типа", { comma: false, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler disabled mode keeps tipa",
        JobManager.RemoveTranscriptFillersFromList("Я, типа, думаю.", tipaDisabled),
        "Я, типа, думаю."
    )
    nuCommaOnly := [JobManager.TranscriptFillerEntry("ну", { comma: true, word: false })]
    kakByCommaOnly := [JobManager.TranscriptFillerEntry("как бы", { comma: true, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode removes nu at sentence start",
        JobManager.RemoveTranscriptFillersFromList("Ну, потому что я так думал.", nuCommaOnly),
        "Потому что я так думал."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode removes kak by at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Я так думал, как бы.", kakByCommaOnly),
        "Я так думал."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode removes nu and kak by edges",
        JobManager.RemoveTranscriptFillersFromList("Ну, потому что я так думал, как бы.", [nuCommaOnly[1], kakByCommaOnly[1]]),
        "Потому что я так думал."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler comma mode keeps nu without discourse comma",
        JobManager.RemoveTranscriptFillersFromList("Нужен ответ сейчас.", nuCommaOnly),
        "Нужен ответ сейчас."
    )
    poluchaetsyaEdgeOnly := [JobManager.TranscriptFillerEntry("получается", { commaMid: false, commaEdge: true, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler edge mode removes poluchaetsya at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Вы это делаете, да, получается?", poluchaetsyaEdgeOnly),
        "Вы это делаете, да?"
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler edge mode keeps parenthetical poluchaetsya",
        JobManager.RemoveTranscriptFillersFromList("Вы, получается, не всегда делаете это?", poluchaetsyaEdgeOnly),
        "Вы, получается, не всегда делаете это?"
    )
    poluchaetsyaMidOnly := [JobManager.TranscriptFillerEntry("получается", { commaMid: true, commaEdge: false, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler mid mode removes parenthetical poluchaetsya",
        JobManager.RemoveTranscriptFillersFromList("Вы, получается, не всегда делаете это?", poluchaetsyaMidOnly),
        "Вы, не всегда делаете это?"
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler mid mode keeps poluchaetsya at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Вы это делаете, да, получается?", poluchaetsyaMidOnly),
        "Вы это делаете, да, получается?"
    )
    nuStartOnly := [JobManager.TranscriptFillerEntry("ну", { commaMid: false, commaStart: true, commaEnd: false, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler start mode removes nu at sentence start",
        JobManager.RemoveTranscriptFillersFromList("Ну, потому что я так думал.", nuStartOnly),
        "Потому что я так думал."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler start mode keeps nu at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Я так думал, ну?", nuStartOnly),
        "Я так думал, ну?"
    )
    kakByEndOnly := [JobManager.TranscriptFillerEntry("как бы", { commaMid: false, commaStart: false, commaEnd: true, word: false })]
    AssertSelfTestEqual(
        missing,
        "transcript filler end mode removes kak by at sentence end",
        JobManager.RemoveTranscriptFillersFromList("Я так думал, как бы.", kakByEndOnly),
        "Я так думал."
    )
    AssertSelfTestEqual(
        missing,
        "transcript filler end mode keeps kak by at sentence start",
        JobManager.RemoveTranscriptFillersFromList("Как бы, я так думал.", kakByEndOnly),
        "Как бы, я так думал."
    )
    autocorrectRules := [{ source: "Алма-Ата", replacement: "Алматы", pattern: JobManager.TranscriptAutocorrectPatternFromSource(
        "Алма-Ата") }, { source: "как раз-таки", replacement: "как раз таки", pattern: JobManager.TranscriptAutocorrectPatternFromSource(
            "как раз-таки") }
    ]
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect applies hygiene rules only",
        JobManager.ApplyTranscriptAutocorrectRules("В Алма-Ата как раз-таки тепло.", autocorrectRules),
        "В Алматы как раз таки тепло."
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect keeps colloquial speech",
        JobManager.ApplyTranscriptAutocorrectRules("Че, нету смысла.", autocorrectRules),
        "Че, нету смысла."
    )
    dashAutocorrectRule := {
        source: "(\s)[-‐‑‒–](\s)",
        replacement: "$1—$2",
        pattern: JobManager.TranscriptAutocorrectPatternFromEntry({ source: "(\s)[-‐‑‒–](\s)", regex: true, matchCase: false }),
        matchCase: false,
        wholeWord: false,
        regex: true,
        preserveCase: false
    }
    yoAutocorrectRule := {
        source: "ё",
        replacement: "е",
        pattern: JobManager.TranscriptAutocorrectPatternFromEntry({ source: "ё", regex: false, matchCase: false }),
        matchCase: false,
        wholeWord: false,
        regex: false,
        preserveCase: true
    }
    phraseAutocorrectRule := {
        source: "как раз-таки",
        replacement: "как раз таки",
        pattern: JobManager.TranscriptAutocorrectPatternFromSource("как раз-таки"),
        matchCase: false,
        wholeWord: true,
        regex: false,
        preserveCase: true
    }
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect replaces only spaced dashes",
        JobManager.ApplyTranscriptAutocorrectRules("A–B - C – D", [dashAutocorrectRule]),
        "A–B — C — D"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect preserves yo replacement case",
        JobManager.ApplyTranscriptAutocorrectRules("Ёлка и ёж.", [yoAutocorrectRule]),
        "Елка и еж."
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect phrase ignores case and preserves phrase case",
        JobManager.ApplyTranscriptAutocorrectRules("КАК РАЗ-ТАКИ это оно.", [phraseAutocorrectRule]),
        "КАК РАЗ ТАКИ это оно."
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect quoted replacement becomes titled guillemets",
        JobManager.NormalizeTranscriptAutocorrectReplacement('"гликлазид"'),
        "«Гликлазид»"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect fixes erratic replacement casing",
        JobManager.NormalizeTranscriptAutocorrectReplacement("еЛоЧкой"),
        "елочкой"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect quoted erratic casing becomes titled name",
        JobManager.NormalizeTranscriptAutocorrectReplacement('"еЛоЧкой"'),
        "«Елочкой»"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect keeps intentional title case",
        JobManager.NormalizeTranscriptAutocorrectReplacement("Гликлазид"),
        "Гликлазид"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect keeps Latin CamelCase brands",
        JobManager.NormalizeTranscriptAutocorrectReplacement("MedElement"),
        "MedElement"
    )
    AssertSelfTestEqual(
        missing,
        "canonical replacement keeps Latin CamelCase brands",
        JobManager.TranscriptAutocorrectEntry("медэлементами", "MedElement").replacement,
        "MedElement"
    )
    AssertSelfTestEqual(
        missing,
        "same-lemma wrap stays lowercase unless quoted",
        JobManager.TranscriptAutocorrectWrapLike("Гастроэнтеролог", "гастроэнтеролога", "Гастроэнтеролог"),
        "гастроэнтеролога"
    )
    AssertSelfTestEqual(
        missing,
        "truncated same-word wrap stays lowercase unless quoted",
        JobManager.TranscriptAutocorrectWrapLike("Гастроэнтеролог", "гастроэнтеролог", "гастроэнтерол"),
        "гастроэнтеролог"
    )
    AssertSelfTestEqual(
        missing,
        "quoted wrap keeps titled guillemets",
        JobManager.TranscriptAutocorrectWrapLike('"Метформин"', "метформина", "метформин"),
        "«Метформина»"
    )
    AssertSelfTestEqual(
        missing,
        "typedCase wrap keeps brand internal capitals",
        JobManager.TranscriptAutocorrectWrapLike('"ГлиДиа"', "глидиа", "глидия", { typedCase: true }),
        "«ГлиДиа»"
    )
    AssertSelfTestEqual(
        missing,
        "typedCase wrap maps stem capitals onto declined forms",
        JobManager.TranscriptAutocorrectWrapLike('"ГлиДиа"', "глидии", "глидии", { typedCase: true }),
        "«ГлиДии»"
    )
    AssertSelfTestEqual(
        missing,
        "typedCase entry keeps quoted brand spelling",
        JobManager.TranscriptAutocorrectEntry("глидия", '"ГлиДиа"', { typedCase: true }).replacement,
        "«ГлиДиа»"
    )
    AssertSelfTestEqual(
        missing,
        "unquoted brand template stays lowercase without quotes",
        JobManager.TranscriptAutocorrectWrapLike("Траженту", "тражента", "роженту"),
        "тражента"
    )
    AssertSelfTestEqual(
        missing,
        "fixed Latin ALL CAPS wrap keeps abbreviation casing",
        JobManager.TranscriptAutocorrectWrapLike("FODMAP", "FODMAP", "фудмапти"),
        "FODMAP"
    )
    AssertSelfTestEqual(
        missing,
        "fixed Latin brand wrap keeps typed Title Case",
        JobManager.TranscriptAutocorrectWrapLike("AstraZeneca", "AstraZeneca", "астрозенека"),
        "AstraZeneca"
    )
    AssertSelfTestEqual(
        missing,
        "Cyrillic ALL CAPS wrap keeps abbreviation casing",
        JobManager.TranscriptAutocorrectWrapLike("ЖКТ", "ЖКТ", "жкт"),
        "ЖКТ"
    )
    AssertSelfTestEqual(
        missing,
        "ALL CAPS replacement ignores source title case",
        JobManager.MatchWordCase("Фудмапти", "FODMAP"),
        "FODMAP"
    )
    AssertSelfTestEqual(
        missing,
        "canonical replacement lowercases unquoted cyrillic",
        JobManager.TranscriptAutocorrectEntry("гастроэнтерол", "Гастроэнтеролог").replacement,
        "гастроэнтеролог"
    )
    AssertSelfTestEqual(
        missing,
        "canonical replacement keeps quoted title case",
        JobManager.TranscriptAutocorrectEntry("метформин", "«метформин»").replacement,
        "«Метформин»"
    )
    AssertSelfTestEqual(
        missing,
        "list lemma titles unquoted group headers",
        JobManager.TranscriptAutocorrectListLemma("гастроэнтеролог"),
        "Гастроэнтеролог"
    )
    AssertSelfTestEqual(
        missing,
        "list lemma keeps quoted title headers",
        JobManager.TranscriptAutocorrectListLemma("«метформин»"),
        "«Метформин»"
    )
    adjForms := JobManager.InflectedCyrillicForms("гликозилированный")
    AssertSelfTestEqual(
        missing,
        "adjective inflection classifies hard -ный forms",
        JobManager.CyrillicInflectionInfo("глюкализованный").kind,
        "adj-hard"
    )
    AssertSelfTestContains(
        missing,
        "adjective inflection includes genitive masculine",
        JobManager.JoinText(adjForms, "|"),
        "гликозилированного"
    )
    AssertSelfTestContains(
        missing,
        "adjective inflection includes feminine",
        JobManager.JoinText(adjForms, "|"),
        "гликозилированная"
    )
    AssertSelfTestNotContains(
        missing,
        "adjective inflection avoids noun-style -нии nonsense",
        JobManager.JoinText(adjForms, "|"),
        "гликозилированнии"
    )
    AssertSelfTestEqual(
        missing,
        "noun -ий stays noun paradigm not soft adjective",
        JobManager.CyrillicInflectionInfo("сценарий").kind,
        "noun-y"
    )
    groupedLoose := JobManager.AssignTranscriptAutocorrectGroups([
        JobManager.TranscriptAutocorrectEntry("гликизит", "«Гликизит»"),
        JobManager.TranscriptAutocorrectEntry("гликизита", "«Гликизита»"),
        JobManager.TranscriptAutocorrectEntry("че", "что")
    ])
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect groups matching stems under one spoiler",
        (groupedLoose[1].HasOwnProp("groupId") && groupedLoose[2].HasOwnProp("groupId")
            && groupedLoose[1].groupId = groupedLoose[2].groupId ? "grouped" : "flat"),
        "grouped"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect leaves unrelated entries ungrouped",
        (groupedLoose[3].HasOwnProp("groupId") && groupedLoose[3].groupId != "" ? "grouped" : "flat"),
        "flat"
    )
    fibGrouped := JobManager.AssignTranscriptAutocorrectGroups([
        JobManager.TranscriptAutocorrectEntry("фиб-4", "FIB-4"),
        JobManager.TranscriptAutocorrectEntry("фип-4", "FIB-4"),
        JobManager.TranscriptAutocorrectEntry("сои", "СОЭ")
    ])
    AssertSelfTestEqual(
        missing,
        "same-replacement singles cluster into one multi-form group",
        (fibGrouped[1].HasOwnProp("groupId") && fibGrouped[2].HasOwnProp("groupId")
            && fibGrouped[1].groupId != "" && fibGrouped[1].groupId = fibGrouped[2].groupId
            ? "grouped" : "flat"),
        "grouped"
    )
    AssertSelfTestEqual(
        missing,
        "same-replacement cluster keeps typed brand lemma",
        fibGrouped[1].groupLemma,
        "FIB-4"
    )
    AssertSelfTestEqual(
        missing,
        "unrelated singles stay outside replacement clusters",
        (fibGrouped[3].HasOwnProp("groupId") && fibGrouped[3].groupId != "" ? "grouped" : "flat"),
        "flat"
    )
    AssertSelfTestEqual(
        missing,
        "system useful-rules spoiler title",
        JobManager.TranscriptAutocorrectSystemGroupLemma(),
        "Полезные"
    )
    displaySorted := JobManager.SortTranscriptAutocorrectEntriesForDisplay([
        JobManager.TranscriptAutocorrectEntry("глюконил", "«Глюконил»", { groupId: "глюконил", groupLemma: "«Глюконил»" }),
        JobManager.TranscriptAutocorrectEntry("глюконила", "«Глюконила»", { groupId: "глюконил", groupLemma: "«Глюконил»" }),
        JobManager.TranscriptAutocorrectEntry("Алма-Ата", "Алматы"),
        JobManager.TranscriptAutocorrectEntry("антарис", "«Антарис»")
    ])
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect display sort puts quoted lemmas before plain letters",
        displaySorted[1].source "|" displaySorted[2].source "|" displaySorted[3].source,
        "глюконил|глюконила|алма-ата"
    )
    quotedBeforeLetter := StrCompare(
        JobManager.TranscriptAutocorrectDisplaySortKey("«Метформин»"),
        JobManager.TranscriptAutocorrectDisplaySortKey("коморбидный"),
        "Locale"
    )
    AssertSelfTestEqual(
        missing,
        "transcript autocorrect locale sort keeps guillemets so symbols precede letters",
        quotedBeforeLetter < 0 ? "quoted-first" : "letter-first",
        "quoted-first"
    )
    sortedFillers := JobManager.SortLocaleStrings(["яблоко", "арбуз", "вишня"])
    AssertSelfTestEqual(
        missing,
        "transcript filler phrases sort alphabetically for display",
        sortedFillers[1] "|" sortedFillers[2] "|" sortedFillers[3],
        "арбуз|вишня|яблоко"
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup before statement",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Она говорит: это мне серия нужна."),
        "Она говорит: «Это мне серия нужна»."
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup before question",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Она говорит: эта серия мне нужна?"),
        "Она говорит: «Эта серия мне нужна?»"
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup only quotes first sentence",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Она говорит: это мне серия нужна. Потом берет вторую."),
        "Она говорит: «Это мне серия нужна». Потом берет вторую."
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup keeps existing quotes",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Она говорит: «Это мне серия нужна»."),
        "Она говорит: «Это мне серия нужна»."
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup skips indirect что",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Она говорит: что серия нужна."),
        "Она говорит: что серия нужна."
    )
    AssertSelfTestEqual(
        missing,
        "direct speech quote cleanup skips non-speech author",
        JobManager.ApplyTranscriptDirectSpeechQuotes("Это значит: серия нужна."),
        "Это значит: серия нужна."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes lowercase inflected cyrillic brand",
        JobManager.ApplyTranscriptStyle("Она взяла спрайтом."),
        "Она взяла Sprite."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps dative pronoun im",
        JobManager.ApplyTranscriptStyle("Дали им книгу."),
        "Дали им книгу."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style expands im brand abbr forms",
        JobManager.ApplyTranscriptStyle("Купили айэм и ай эм."),
        "Купили I'M и I'M."
    )
    AssertSelfTestEqual(
        missing,
        "built-in punctuation keeps compound potomu chto",
        JobManager.ApplyCommaBeforeSubordinateConnector("Он сказал потому что устал.", "что"),
        "Он сказал потому что устал."
    )
    AssertSelfTestEqual(
        missing,
        "built-in punctuation inserts comma before bare chto",
        JobManager.ApplyCommaBeforeSubordinateConnector("Я знаю что это возможно.", "что"),
        "Я знаю, что это возможно."
    )
    AssertSelfTestEqual(
        missing,
        "built-in punctuation inserts comma before potomu chto whole",
        JobManager.ApplyCommaBeforeSubordinateConnector("Он сказал потому что устал.", "потому что"),
        "Он сказал, потому что устал."
    )
    AssertSelfTestEqual(
        missing,
        "built-in punctuation inserts comma before no",
        JobManager.ApplyCommaBeforeSubordinateConnector("Гепатиты редко встречаются но мне надо было сказать.", "но", "coordinate"),
        "Гепатиты редко встречаются, но мне надо было сказать."
    )
    AssertSelfTestEqual(
        missing,
        "built-in punctuation inserts comma before kotorym",
        JobManager.ApplyCommaBeforeSubordinateConnector("Пациенты долго ходят которым диагноз не могут поставить.", "которым", "relative"),
        "Пациенты долго ходят, которым диагноз не могут поставить."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes lowercase latin brand",
        JobManager.ApplyTranscriptStyle("Это kinder слово."),
        "Это Kinder слово."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes adrenaline pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли адреналайн и adrenaline."),
        "Взяли Adrenaline и Adrenaline."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes adrenaline rush pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли Адреналин раш и адреналайн раш."),
        "Взяли Adrenaline Rush и Adrenaline Rush."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes fuse pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли фьюс, фьюз и fuse."),
        "Взяли Fuse, Fuse и Fuse."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes grizzly pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли гризли, гриззли и grizzly."),
        "Взяли гризли, Grizzly и Grizzly."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps safe gold transliterations",
        JobManager.ApplyTranscriptStyle("Взяли голд и голда."),
        "Взяли Gold и Gold."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps ordinary topic word but fixes temu spelling",
        JobManager.ApplyTranscriptStyle("Обсудили тему и открыли тэму."),
        "Обсудили тему и открыли Temu."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps future verb but fixes bud pronunciation",
        JobManager.ApplyTranscriptStyle("Я буду пить бад."),
        "Я буду пить Bud."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps ambiguous yeti word but fixes safe yeti spellings",
        JobManager.ApplyTranscriptStyle("Встретили йети, ети и yeti."),
        "Встретили йети, YETI и YETI."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes spaced playstation pronunciation",
        JobManager.ApplyTranscriptStyle("Запустили плей стейшн и playstation."),
        "Запустили PlayStation и PlayStation."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes captain black natural pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли кэптан блэк, кептан блек и кэпитан блэк."),
        "Взяли Captain Black, Captain Black и Captain Black."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style keeps aqua narrow",
        JobManager.ApplyTranscriptStyle("Взяли аква, акву и aqua."),
        "Взяли Aqua, акву и Aqua."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style inflects only chat in chatgpt pronunciations",
        JobManager.ApplyTranscriptStyle("Попросили чата джипити, чат гпт и chatgpt."),
        "Попросили ChatGPT, ChatGPT и ChatGPT."
    )
    generatedHotstringForms := JobManager.JoinText(JobManager.TranscriptDisplayFormsFromHotstring("зенмо", "Zenmo"),
    ", ")
    AssertSelfTestContains(
        missing,
        "transcript style auto-generates forms for newly added latin hotstrings",
        generatedHotstringForms,
        "зенмо, Зенмо"
    )
    generatedLeopardForms := JobManager.JoinText(JobManager.TranscriptDisplayFormsFromHotstring("леопард", "Leopard"),
    ", ")
    AssertSelfTestEqual(
        missing,
        "transcript style blocks newly added hotstring when cyrillic form is a dictionary word",
        generatedLeopardForms,
        "leopard"
    )
    generatedStanleyForms := JobManager.JoinText(JobManager.TranscriptDisplayFormsFromHotstring("стэнли", "Stanley"),
    ", ")
    AssertSelfTestContains(
        missing,
        "transcript style keeps strong ley pronunciation for newly added hotstrings",
        generatedStanleyForms,
        "станли, Станли"
    )
    generatedSovereignForms := JobManager.JoinText(JobManager.TranscriptDisplayFormsFromHotstring("сов", "Sovereign"),
    ", ")
    AssertSelfTestEqual(
        missing,
        "transcript style drops weak automatic sovereign pronunciation for newly added hotstrings",
        generatedSovereignForms,
        "sovereign"
    )
    generatedExchangeForms := JobManager.JoinText(JobManager.TranscriptDisplayFormsFromHotstring("экс", "Exchange"),
    ", ")
    AssertSelfTestEqual(
        missing,
        "transcript style drops weak automatic exchange pronunciation for newly added hotstrings",
        generatedExchangeForms,
        "exchange"
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes mms pronunciations",
        JobManager.ApplyTranscriptStyle("Купили эм энд эмс, эм эм дэмс и m&m's."),
        "Купили M&M's, M&M's и M&M's."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style auto-generates apple and samsung pronunciations",
        JobManager.ApplyTranscriptStyle("Купили самсунг, samsung, эпл и эппл."),
        "Купили Samsung, Samsung, Apple и Apple."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style auto-generates xiaomi pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли сяоми и ксяоми."),
        "Взяли Xiaomi и Xiaomi."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style auto-generates iphone pronunciations",
        JobManager.ApplyTranscriptStyle("Купили айфон и iphone."),
        "Купили iPhone и iPhone."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes bmw spelled pronunciations",
        JobManager.ApplyTranscriptStyle("Выбрали бмв, бээмвэ, бэ эм вэ и BMW."),
        "Выбрали BMW, BMW, BMW и BMW."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes byd pronunciations",
        JobManager.ApplyTranscriptStyle("Сравнили бивайди, би вай ди и BYD."),
        "Сравнили BYD, BYD и BYD."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes oppo but ignores orro typo",
        JobManager.ApplyTranscriptStyle("Купили оппо, а не орро."),
        "Купили OPPO, а не орро."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes full rolls royce pronunciation",
        JobManager.ApplyTranscriptStyle("Он приехал на роллс ройсе."),
        "Он приехал на Rolls-Royce."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style ignores hotstring-only rolls shortcut",
        JobManager.ApplyTranscriptStyle("Он сказал ролс отдельно."),
        "Он сказал ролс отдельно."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes rapid pronunciation",
        JobManager.ApplyTranscriptStyle("Он приехал на рапиде."),
        "Он приехал на Rapid."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style ignores mistyped rapid variant",
        JobManager.ApplyTranscriptStyle("Он сказал парид."),
        "Он сказал парид."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes bentley pronunciation",
        JobManager.ApplyTranscriptStyle("Он приехал на бентли и bentley."),
        "Он приехал на Bentley и Bentley."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes bremen pronunciation",
        JobManager.ApplyTranscriptStyle("Взяли бремен и bremen."),
        "Взяли Bremen и Bremen."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes common beer pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли хайнекен и гиннесс."),
        "Взяли Heineken и Guinness."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes common car pronunciations",
        JobManager.ApplyTranscriptStyle("Купили ауди, хонду, ладу и линк."),
        "Купили Audi, Honda, Lada и Lynk."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes corolla and daewoo pronunciations",
        JobManager.ApplyTranscriptStyle("Сравнили королу, короллу, дэу и деу."),
        "Сравнили Corolla, Corolla, Daewoo и Daewoo."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes granta and jac pronunciations",
        JobManager.ApplyTranscriptStyle("Взяли гранту, жак и джак."),
        "Взяли Granta, JAC и JAC."
    )
    AssertSelfTestEqual(
        missing,
        "transcript style fixes fortebank but ignores bank shortcut",
        JobManager.ApplyTranscriptStyle("Открыли форте банк, были в фортебанке и форте банке, но не фобанк."),
        "Открыли ForteBank, были в ForteBank и ForteBank, но не фобанк."
    )
    dictionaryContent := JobManager.TranscriptStyleDictionaryContent()
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows lowercase iphone variants",
        dictionaryContent,
        "айфон, Айфон"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows lowercase samsung variants",
        dictionaryContent,
        "самсунг, Самсунг"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows lowercase oppo variant",
        dictionaryContent,
        "оппо, Оппо, oppo"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows adrenaline english pronunciation",
        dictionaryContent,
        "адреналайн, Адреналайн"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows sentence-case rush phrase",
        dictionaryContent,
        "адреналин раш, Адреналин раш, Адреналин Раш"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows fuse fьюs pronunciation",
        dictionaryContent,
        "фьюс, Фьюс"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows fuse fьюz pronunciation",
        dictionaryContent,
        "фьюз, Фьюз"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows mms pronunciations",
        dictionaryContent,
        "эм эм дэмс, Эм эм дэмс, Эм Эм Дэмс"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary keeps gold transliterations",
        dictionaryContent,
        "голд, Голд, голда, Голда"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary keeps safe temu spelling",
        dictionaryContent,
        "тэму, Тэму, temu"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not replace ordinary topic word",
        dictionaryContent,
        "тему, Тему, temu"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not replace ambiguous yeti word",
        dictionaryContent,
        "йети, Йети"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary keeps safe yeti spelling",
        dictionaryContent,
        "ети, Ети, yeti"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows spaced playstation",
        dictionaryContent,
        "плей стейшн, Плей стейшн, Плей Стейшн"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows captain black natural pronunciation",
        dictionaryContent,
        "кэптан блэк, Кэптан блэк, Кэптан Блэк"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary keeps aqua narrow",
        dictionaryContent,
        "аква, Аква, aqua"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not inflect aqua",
        dictionaryContent,
        "аквы, Аквы"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use literal black transliteration",
        dictionaryContent,
        "блак, Блак"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary inflects chatgpt head word",
        dictionaryContent,
        "чата джипити, Чата джипити, Чата Джипити"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use compact chatgpt cyrillic",
        dictionaryContent,
        "чатгпт"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not inflect gpt tail",
        dictionaryContent,
        "чат гпта"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not pluralize chatgpt head",
        dictionaryContent,
        "чаты джипити"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows bentley pronunciation",
        dictionaryContent,
        "бентли, Бентли, bentley"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use bentley literal y transliteration",
        dictionaryContent,
        "бентлеи"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows bremen pronunciation",
        dictionaryContent,
        "бремен, Бремен"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows audi pronunciation",
        dictionaryContent,
        "ауди, Ауди, audi"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows corolla single-l pronunciation",
        dictionaryContent,
        "корола, Корола"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows corolla double-l pronunciation",
        dictionaryContent,
        "королла, Королла"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows daewoo pronunciations",
        dictionaryContent,
        "дэу, Дэу, деу, Деу"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use daewoo literal transliteration",
        dictionaryContent,
        "даеву"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows granta pronunciation",
        dictionaryContent,
        "гранта, Гранта"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows honda pronunciation",
        dictionaryContent,
        "хонда, Хонда"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows jac zh pronunciation",
        dictionaryContent,
        "жак, Жак"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows lada pronunciation",
        dictionaryContent,
        "лада, Лада"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows lynk pronunciation",
        dictionaryContent,
        "линк, Линк"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows fortebank natural pronunciation",
        dictionaryContent,
        "форте банк, Форте банк, Форте Банк"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows fortebank inflected pronunciation",
        dictionaryContent,
        "форте банке, Форте банке, Форте Банке"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use bank typing shortcut",
        dictionaryContent,
        "фобанк"
    )
    AssertSelfTestContains(
        missing,
        "transcript style dictionary shows heineken pronunciation",
        dictionaryContent,
        "хайнекен, Хайнекен"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use heineken literal transliteration",
        dictionaryContent,
        "хеинекен"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use dodge weak final ge transliteration",
        dictionaryContent,
        "доддже"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use sovereign weak fallback",
        dictionaryContent,
        "совереигн"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use exchange weak fallback",
        dictionaryContent,
        "ексчандже"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use unsafe garage transliteration",
        dictionaryContent,
        "гарадже"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not replace common garage word",
        dictionaryContent,
        "гараж, Гараж"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not spell pronounceable yeti as acronym",
        dictionaryContent,
        "вайитиай"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not show spaced yeti acronym",
        dictionaryContent,
        "вай и ти ай"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not replace animal grizzly word",
        dictionaryContent,
        "гризли,"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not replace title-case animal grizzly word",
        dictionaryContent,
        "Гризли"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not show uppercase cyrillic oppo",
        dictionaryContent,
        "ОППО, oppo"
    )
    AssertSelfTestNotContains(
        missing,
        "transcript style dictionary does not use hotstring-only mms shortcut",
        dictionaryContent,
        "ммд,"
    )

    if includeMorphology
        RunMorphologySelfTest(missing)

    if (missing.Length = 0)
        return 0

    for message in missing
        AppErrorHandler.WriteStdOut("TypeMate self-test: " message)

    return 1
}

RunMorphologySelfTest(missing) {
    if !RussianMorph.EnsureReady(false) {
        missing.Push("Russian morphology tests require Python with pymorphy3 and pymorphy3-dicts-ru.")
        return
    }

    sameCaseForms := JobManager.ProposeTranscriptAutocorrectWordForms("Гастроэнтеролог", "Гастроэнтеролог")
    AssertSelfTestEqual(
        missing,
        "same-lemma unquoted pairs propose no identity word forms",
        sameCaseForms.Length = 0 ? "ok" : "bad:" sameCaseForms.Length,
        "ok"
    )
    wordForms := JobManager.ProposeTranscriptAutocorrectWordForms("ГЛИКИЗИТ", '"Гликизит"')
    wordFormsText := SelfTestJoinPairLabels(wordForms)
    AssertSelfTestEqual(
        missing,
        "transcript word forms proposal available for glykizit",
        wordForms.Length >= 5 ? "ok" : "too-few:" wordForms.Length,
        "ok"
    )
    AssertSelfTestContains(
        missing,
        "transcript word forms proposal includes nominative",
        wordFormsText,
        "гликизит => «Гликизит»"
    )
    AssertSelfTestContains(
        missing,
        "transcript word forms proposal includes instrumental",
        wordFormsText,
        "гликизитом => «Гликизитом»"
    )
    verbForms := JobManager.ProposeTranscriptAutocorrectWordForms("дилать", "делать")
    verbFormsText := SelfTestJoinPairFinds(verbForms)
    AssertSelfTestEqual(
        missing,
        "verb word forms use conjugation not noun endings",
        verbForms.Length >= 5 ? "ok" : "too-few:" verbForms.Length,
        "ok"
    )
    AssertSelfTestContains(
        missing,
        "verb word forms include 3rd person",
        verbFormsText,
        "дилает"
    )
    AssertSelfTestNotContains(
        missing,
        "verb word forms reject nonsense noun-like endings",
        verbFormsText,
        "делатя"
    )
    sameLemmaForms := JobManager.ProposeTranscriptAutocorrectWordForms("койки", "коек")
    AssertSelfTestEqual(
        missing,
        "same-lemma word forms keep only the typed correction",
        sameLemmaForms.Length = 1
            && sameLemmaForms[1].find = "койки"
            && sameLemmaForms[1].replacement = "коек" ? "ok" : "bad",
        "ok"
    )
    identityForms := JobManager.ProposeTranscriptAutocorrectWordForms("делать", "делать")
    AssertSelfTestEqual(
        missing,
        "identical find/replace proposes no identity word forms",
        identityForms.Length = 0 ? "ok" : "bad:" identityForms.Length,
        "ok"
    )
    brandForms := JobManager.ProposeTranscriptAutocorrectWordForms("роженту", '"Траженту"')
    brandFormsText := SelfTestJoinPairLabels(brandForms)
    AssertSelfTestEqual(
        missing,
        "brand word forms inferred from base lemma",
        brandForms.Length >= 5 ? "ok" : "too-few:" brandForms.Length,
        "ok"
    )
    AssertSelfTestContains(
        missing,
        "brand word forms include nominative base",
        brandFormsText,
        "рожента => «Тражента»"
    )
    AssertSelfTestContains(
        missing,
        "brand word forms keep typed oblique pair",
        brandFormsText,
        "роженту => «Траженту»"
    )
}

AddMissingFile(missing, label, path) {
    if (path = "" || !FileExist(path))
        missing.Push(label " is not available: " path)
}

AssertSelfTestEqual(missing, label, actual, expected) {
    if (StrCompare(actual, expected, true) != 0)
        missing.Push(label " failed: expected '" expected "', got '" actual "'.")
}

AssertSelfTestContains(missing, label, actual, expectedFragment) {
    if !InStr(actual, expectedFragment)
        missing.Push(label " failed: missing '" expectedFragment "'.")
}

AssertSelfTestNotContains(missing, label, actual, unexpectedFragment) {
    if InStr(actual, unexpectedFragment)
        missing.Push(label " failed: unexpected '" unexpectedFragment "'.")
}

SelfTestJoinPairLabels(pairs) {
    text := ""
    if !IsObject(pairs)
        return text
    for pair in pairs {
        if !IsObject(pair)
            continue
        text .= (text = "" ? "" : "|") pair.find " => " pair.replacement
    }
    return text
}

SelfTestJoinPairFinds(pairs) {
    text := ""
    if !IsObject(pairs)
        return text
    for pair in pairs {
        if !IsObject(pair)
            continue
        text .= (text = "" ? "" : "|") pair.find
    }
    return text
}

SafeCall(source, callback) {
    if !HasMethod(callback)
        return ""

    try return callback.Call()
    catch as err {
        AppErrorHandler.Report(source, err)
        return ""
    }
}

TypeMateHandleInstanceMessage(wParam, lParam, msg, hwnd) {
    return AppLaunch.HandleInstanceMessage(wParam, lParam, msg, hwnd)
}

TypeMateIsUtilityLaunch() {
    if (A_Args.Length = 0)
        return false

    arg := A_Args[1]
    return arg = "--self-test"
        || arg = "--shutdown"
        || arg = "--configure-vlc"
        || InStr(arg, "--dump-transcript-style-dictionary") = 1
}

TypeMateCleanupOnExit(*) {
    global TYPEMATE_EXIT_CLEANUP_DONE

    if TYPEMATE_EXIT_CLEANUP_DONE
        return

    TYPEMATE_EXIT_CLEANUP_DONE := true
    ; Remove the live icon before any cleanup that can hang (force-kill otherwise leaves ghosts).
    TypeMateCleanupSafeCall(() => AppController.HideTrayIcon())
    TypeMateCleanupSafeCall(() => AppController.Shutdown())
    TypeMateCleanupSafeCall(() => ThemedDialog.CloseActive("cancel"))
    TypeMateCleanupSafeCall(() => GoogleWindow.Shutdown())
    TypeMateCleanupSafeCall(() => Dashboard.ResetWindowState())
    TypeMateCleanupSafeCall(() => DashboardTaskbarHost.Hide())
    TypeMateCleanupSafeCall(() => NotificationCenter.Shutdown())
    TypeMateCleanupSafeCall(() => MediaFolderWatcher.StopWatcher())
    TypeMateCleanupSafeCall(() => SageSetup.StopServer())
    TypeMateCleanupSafeCall(() => HotkeySettings.ReleaseModifiers())
    ; Leave the OS in the same normal lock state — never restore a stuck Caps On
    ; captured before launch (that made restarts re-stick the keyboard).
    TypeMateCleanupSafeCall(() => HotkeySettings.ForceNormalLockStates(false))
}

TypeMateCleanupSafeCall(callback) {
    if !HasMethod(callback)
        return

    try callback.Call()
}
