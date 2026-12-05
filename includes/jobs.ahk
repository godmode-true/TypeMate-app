class JobManager {
    static settingsSection := "Jobs"
    static activeJobId := ""
    static transcriptionPid := 0
    static transcriptionJobId := ""
    static transcriptionMonitorCallback := ""
    static mediaPreparationPid := 0
    static mediaPreparationJobId := ""
    static mediaPreparationMonitorCallback := ""
    static retryCallback := ""
    static defaultTranscriptionLanguage := "ru"
    static defaultSonaGpuDevice := ""
    static transcriptionChunkSeconds := 600
    static subtitleMaxCharsPerLine := 42
    static subtitleMaxLines := 2
    static subtitleMaxCharsPerCue := 84
    static subtitleGapPlaceholderText := "[TypeMate: нет распознанной речи]"
    static subtitleGapPlaceholderMinSeconds := 8
    static sonaRunawayTextChars := 1000
    static sonaRunawayBegMarkers := 6
    static sonaRunawayTimeMarkers := 40
    static subtitleStutterMinRun := 5
    static subtitleStutterMinDurationSeconds := 8
    static transcriptionPromptMaxChars := 1400
    static transcriptionPromptMaxTerms := 120
    static transcriptionPromptTopicTerms := 70
    static transcriptionPromptCorrectionTerms := 18
    static mediaExtensionsPattern := AppUtil.MediaExtensionsPattern()
    static transcriptFillerPhrasesCache := ""
    static transcriptFillerPhrasesCacheRevision := ""
    static transcriptFillerPatternsCache := ""
    static transcriptFillerPatternsCacheRevision := ""
    static transcriptAutocorrectRulesCache := ""
    static transcriptAutocorrectRulesCacheRevision := ""
    static transcriptAutocorrectEntriesCache := ""
    static transcriptAutocorrectEntriesCacheRevision := ""
    static polishRunningJobId := ""
    static polishCancelJobId := ""
    static polishPauseJobId := ""
    static polishActiveToken := 0
    static polishProgressLastPostTick := 0
    static pendingAutoPolishJobId := ""
    static autoPolishCallback := ""


    #Include job_manager\lifecycle.ahk
    #Include job_manager\catalog.ahk
    #Include job_manager\paths_playback.ahk
    #Include job_manager\pipeline_playback.ahk
    #Include job_manager\sidecars.ahk
    #Include job_manager\transcription_control.ahk
    #Include job_manager\process_io.ahk
    #Include job_manager\transcription_scripts.ahk
    #Include job_manager\prompt.ahk
    #Include job_manager\subtitle_polish.ahk
    #Include job_manager\transcript_cleanup.ahk
    #Include job_manager\transcript_style.ahk
    #Include job_manager\sona_queue.ahk
    #Include job_manager\adopt_recovery.ahk
    #Include job_manager\job_storage.ahk
    #Include job_manager\state_util.ahk
}
