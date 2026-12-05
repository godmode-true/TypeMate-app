class AudioEnhance {
    static ProfileListening := "listening"
    static ProfileAsr := "asr"

    static PlanPath(job) {
        return IsObject(job) ? job.dir "\audio-enhance-plan.json" : ""
    }

    static WritePlan(job, plan) {
        if !IsObject(job) || !IsObject(plan)
            return false

        return this.WritePlanToPath(this.PlanPath(job), plan)
    }

    static WritePlanToPath(path, plan) {
        if (path = "" || !IsObject(plan))
            return false

        profile := plan.HasOwnProp("profile") ? plan.profile : this.ProfileAsr
        json := "{"
            . '"enabled":' (plan.HasOwnProp("enabled") && !plan.enabled ? "false" : "true") ","
            . '"profile":"' JobManager.JsonEscape(profile) '",'
            . '"useDeepFilter":' (plan.useDeepFilter ? "true" : "false") ","
            . '"attenLimDb":' (plan.HasOwnProp("attenLimDb") ? plan.attenLimDb : 12) ","
            . '"ffmpegFilter":"' JobManager.JsonEscape(plan.ffmpegFilter) '",'
            . '"summary":"' JobManager.JsonEscape(plan.summary) '",'
            . '"meanVolumeDb":' (plan.HasOwnProp("meanVolumeDb") ? plan.meanVolumeDb : 0) ","
            . '"maxVolumeDb":' (plan.HasOwnProp("maxVolumeDb") ? plan.maxVolumeDb : 0) ","
            . '"dynamicRangeDb":' (plan.HasOwnProp("dynamicRangeDb") ? plan.dynamicRangeDb : 0)
            . "}"
        return AppUtil.WriteTextAtomic(path, Chr(0xFEFF) json, "UTF-8-RAW")
    }

    static BuildStandalonePlan(mediaPath, ffmpegPath, workDir) {
        if (mediaPath = "" || !FileExist(mediaPath) || ffmpegPath = "" || !FileExist(ffmpegPath) || workDir = "") {
            return this.FallbackPlan(this.ProfileListening, "Не удалось проанализировать запись. Использую базовую очистку для прослушивания.")
        }

        levels := this.AnalyzeLevels(mediaPath, ffmpegPath, workDir)
        plan := this.PlanFromLevelsForListening(levels)
        return this.ApplyDeepFilterAvailability(plan)
    }

    static BuildPlan(job, ffmpegPath, analyzeLevels := true) {
        if !IsObject(job) || ffmpegPath = "" || !FileExist(ffmpegPath) || job.mediaPath = "" || !FileExist(job.mediaPath) {
            return this.FallbackPlan(this.ProfileAsr, "Не удалось проанализировать запись. Оставляю оригинал для Whisper.")
        }

        if !JobManager.IsEnhanceAudioEnabledForJob(job) {
            return {
                enabled: false,
                profile: this.ProfileAsr,
                useDeepFilter: false,
                attenLimDb: 0,
                ffmpegFilter: "",
                summary: "Улучшение звука отключено для этой записи."
            }
        }

        if !analyzeLevels
            return this.BuildPipelinePlan(job)

        levels := this.AnalyzeLevels(job.mediaPath, ffmpegPath, job.dir)
        plan := this.PlanFromLevelsForAsr(levels)
        plan := this.ApplyDeepFilterAvailability(plan)

        this.WritePlan(job, plan)
        return plan
    }

    static BuildPipelinePlan(job) {
        plan := {
            enabled: true,
            profile: this.ProfileAsr,
            useDeepFilter: true,
            attenLimDb: 12,
            ffmpegFilter: "highpass=f=60",
            summary: "Лёгкая нейро-очистка по запросу пользователя.",
            meanVolumeDb: 0,
            maxVolumeDb: 0,
            dynamicRangeDb: 0
        }
        plan := this.ApplyDeepFilterAvailability(plan)
        this.WritePlan(job, plan)
        return plan
    }

    static ApplyDeepFilterAvailability(plan) {
        if !IsObject(plan) || !plan.useDeepFilter
            return plan

        ready := DeepFilterSetup.EnsureReady()
        if ready.ok
            return plan

        plan.useDeepFilter := false
        plan.summary .= ready.HasOwnProp("downloading") && ready.downloading
            ? " Модуль нейро-очистки скачивается, применяю базовую обработку."
            : " Нейро-очистка недоступна, применяю базовую обработку."
        return plan
    }

    static NoiseTier(levels) {
        mean := levels.meanVolumeDb
        dynamicRange := levels.dynamicRangeDb

        ; Широкий перепад громкости у нормальной речи не считаем «тяжёлым шумом».
        if (mean > -26)
            return "clean"
        if (mean > -32)
            return "light"
        if (mean <= -38 && dynamicRange < 14)
            return "heavy"
        return "moderate"
    }

    static PlanFromLevelsForListening(levels) {
        tier := this.NoiseTier(levels)
        plan := {
            enabled: true,
            profile: this.ProfileListening,
            useDeepFilter: false,
            attenLimDb: 0,
            ffmpegFilter: "highpass=f=60,loudnorm=I=-18:TP=-1.5:LRA=14",
            summary: "Слегка выравниваю громкость без нейро-очистки.",
            meanVolumeDb: levels.meanVolumeDb,
            maxVolumeDb: levels.maxVolumeDb,
            dynamicRangeDb: levels.dynamicRangeDb
        }

        switch tier {
            case "clean":
            plan.summary := "Запись звучит чисто. Слегка выравниваю громкость без нейро-очистки."
            case "light":
            plan.useDeepFilter := true
            plan.attenLimDb := 12
            plan.summary := "Слабый фон. Очень мягкая нейро-очистка для прослушивания."
            case "moderate":
            plan.useDeepFilter := true
            plan.attenLimDb := 18
            plan.ffmpegFilter := "highpass=f=60,loudnorm=I=-17:TP=-1.5:LRA=13"
            plan.summary := "Заметный фон. Мягкая нейро-очистка без изменения тембра голоса."
            case "heavy":
            plan.useDeepFilter := true
            plan.attenLimDb := 24
            plan.ffmpegFilter := "highpass=f=60,loudnorm=I=-17:TP=-1.5:LRA=12"
            plan.summary := "Сильный постоянный шум. Лёгкая нейро-очистка для комфортного прослушивания."
        }

        return plan
    }

    static PlanFromLevelsForAsr(levels) {
        tier := this.NoiseTier(levels)
        plan := {
            enabled: false,
            profile: this.ProfileAsr,
            useDeepFilter: false,
            attenLimDb: 0,
            ffmpegFilter: "",
            summary: "Оставляю оригинал — обработка не нужна для распознавания речи.",
            meanVolumeDb: levels.meanVolumeDb,
            maxVolumeDb: levels.maxVolumeDb,
            dynamicRangeDb: levels.dynamicRangeDb
        }

        switch tier {
            case "clean":
            plan.summary := "Запись достаточно чистая — оставляю оригинал, чтобы не ухудшить речь."
            case "light":
            plan.summary := "Слабый фон не мешает распознаванию — оставляю оригинал."
            case "moderate":
            plan.enabled := true
            plan.useDeepFilter := true
            plan.attenLimDb := 12
            plan.ffmpegFilter := "highpass=f=60"
            plan.summary := "Заметный фон. Мягкая нейро-очистка без изменения тембра голоса."
            case "heavy":
            plan.enabled := true
            plan.useDeepFilter := true
            plan.attenLimDb := 18
            plan.ffmpegFilter := "highpass=f=60"
            plan.summary := "Сильный постоянный шум. Лёгкая нейро-очистка только для Whisper."
        }

        return plan
    }

    static FallbackPlan(profile := "", message := "") {
        profile := profile != "" ? profile : this.ProfileAsr
        isListening := profile = this.ProfileListening

        return {
            enabled: isListening,
            profile: profile,
            useDeepFilter: false,
            attenLimDb: 0,
            ffmpegFilter: isListening ? "highpass=f=60,loudnorm=I=-18:TP=-1.5:LRA=14" : "",
            summary: message != "" ? message : (isListening
                ? "Использую лёгкую обработку для прослушивания."
                : "Не удалось оценить запись — оставляю оригинал для Whisper."),
            meanVolumeDb: 0,
            maxVolumeDb: 0,
            dynamicRangeDb: 0
        }
    }

    static AnalyzeLevels(mediaPath, ffmpegPath, jobDir) {
        result := { meanVolumeDb: -28, maxVolumeDb: -8, dynamicRangeDb: 20 }
        if (mediaPath = "" || !FileExist(mediaPath) || ffmpegPath = "" || !FileExist(ffmpegPath))
            return result

        durationSeconds := JobManager.ProbeMediaDuration({ mediaPath: mediaPath, dir: jobDir }, ffmpegPath)
        sampleSeconds := durationSeconds > 0 ? Min(120, Max(20, durationSeconds)) : 90
        stderrPath := jobDir "\audio-analyze.ffmpeg.log"
        try FileDelete(stderrPath)

        command := JobManager.QuoteArg(ffmpegPath)
            . " -hide_banner -nostats -t " sampleSeconds
            . " -i " JobManager.QuoteArg(mediaPath)
            . " -af volumedetect -f null NUL"

        try HiddenProcess.RunWithOutputWait(command, jobDir, jobDir "\audio-analyze.out", stderrPath)
        catch
            return result

        text := ""
        try text := FileRead(stderrPath, "UTF-8")
        catch
            return result

        meanVolume := this.ParseVolumeTag(text, "mean_volume")
        maxVolume := this.ParseVolumeTag(text, "max_volume")
        if (meanVolume = "" || maxVolume = "")
            return result

        result.meanVolumeDb := meanVolume
        result.maxVolumeDb := maxVolume
        result.dynamicRangeDb := Max(0, maxVolume - meanVolume)
        return result
    }

    static ParseVolumeTag(text, tagName) {
        if RegExMatch(text, "i)" tagName ":\s*(-?\d+(?:\.\d+)?)\s*dB", &match) {
            try return Round(match[1] + 0, 1)
        }
        return ""
    }
}
