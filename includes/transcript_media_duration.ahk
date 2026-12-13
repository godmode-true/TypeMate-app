class TranscriptMediaDuration {
    static Read(mediaPath, timeoutMs := 8000) {
        attributes := FileExist(mediaPath)
        if (attributes = "" || InStr(attributes, "D"))
            return 0

        try {
            SplitPath(mediaPath, &name, &parent)
            shell := ComObject("Shell.Application")
            ticks := shell.NameSpace(parent).ParseName(name).ExtendedProperty("System.Media.Duration")
            if IsNumber(ticks) && ticks > 0
                return ticks / 10000000
        }

        try {
            ffmpeg := MediaActions.FindFfmpeg()
            if (ffmpeg != "")
                return MediaActions.ProbeDuration(mediaPath, ffmpeg, timeoutMs)
        }
        return 0
    }

    static ForTranscript(textPath) {
        stored := this.Stored(textPath)
        if (stored > 0)
            return stored

        SplitPath(textPath, , &parent, , &baseName)
        siblings := []
        loop files parent "\" baseName ".*", "F" {
            SplitPath(A_LoopFileName, , , &extension, &mediaBaseName)
            if (mediaBaseName = baseName && AppUtil.IsMediaExtension(extension))
                siblings.Push(A_LoopFileFullPath)
        }
        if (siblings.Length = 1) {
            seconds := this.RememberMedia(siblings[1], textPath)
            if (seconds > 0)
                return seconds
        }

        key := AppUtil.PathKey(textPath)
        linkedJobs := []
        namedJobs := []
        for job in JobManager.Jobs() {
            managed := AppUtil.CompanionTextPath(job.mediaPath, JobManager.WorkingTranscriptDirectory(job.id))
            sibling := AppUtil.CompanionTextPath(job.sourcePath)
            if (key = AppUtil.PathKey(managed) || key = AppUtil.PathKey(sibling))
                linkedJobs.Push(job)
            else {
                SplitPath(job.mediaPath, , , , &mediaBaseName)
                if (mediaBaseName = baseName)
                    namedJobs.Push(job)
            }
        }
        if (linkedJobs.Length = 1)
            return this.ForJob(linkedJobs[1], textPath)
        if (linkedJobs.Length = 0 && siblings.Length = 0 && namedJobs.Length = 1)
            return this.ForJob(namedJobs[1], textPath)
        return 0
    }

    static ForJob(job, textPath) {
        seconds := JobManager.JobMediaDuration(job.id)
        if (seconds > 0) {
            this.Remember(textPath, seconds, job.mediaPath != "" ? job.mediaPath : job.sourcePath)
            return seconds
        }

        seconds := this.RememberMedia(job.mediaPath, textPath)
        if (seconds <= 0)
            seconds := this.RememberMedia(job.sourcePath, textPath)
        if (seconds > 0)
            try JobManager.SetJobMediaDuration(job.id, seconds)
        return seconds
    }

    static RememberMedia(mediaPath, textPath := "") {
        if (textPath = "")
            textPath := AppUtil.CompanionTextPath(mediaPath)
        seconds := this.Read(mediaPath)
        if (seconds > 0 && textPath != "")
            this.Remember(textPath, seconds, mediaPath)
        return seconds
    }

    static Remember(textPath, seconds, mediaPath) {
        if (textPath = "" || mediaPath = "" || seconds <= 0)
            return

        try {
            signature := JobManager.FileSignatureForPath(mediaPath)
            value := Round(seconds, 3) "|" mediaPath
            if IsObject(signature)
                value .= "|" signature.size "|" signature.modified
            DirCreate(AppPaths.PersistentUserDataDir())
            IniWrite(value, this.StoragePath(), "Durations", this.StorageKey(textPath))
        } catch as err {
            AppErrorHandler.Report("TranscriptMediaDuration.Remember", err)
        }
    }

    static Stored(textPath) {
        parts := StrSplit(IniRead(this.StoragePath(), "Durations", this.StorageKey(textPath), ""), "|")
        if (parts.Length < 2 || !IsNumber(parts[1]))
            return 0
        SplitPath(parts[2], , , &extension, &mediaBaseName)
        SplitPath(textPath, &textName, , , &textBaseName)
        if !AppUtil.IsMediaExtension(extension)
            || (mediaBaseName != textBaseName && AppUtil.FileName(AppUtil.CompanionTextPath(parts[2])) != textName)
            return 0

        signature := JobManager.FileSignatureForPath(parts[2])
        if IsObject(signature) && (parts.Length != 4 || signature.size != parts[3] || signature.modified != parts[4])
            return 0
        return Number(parts[1])
    }

    static StoragePath() {
        return AppPaths.PersistentUserDataDir() "\transcript-media.ini"
    }

    static StorageKey(textPath) {
        return StrReplace(StrReplace(AppUtil.PathKey(textPath), "%", "%25"), "=", "%3D")
    }
}
