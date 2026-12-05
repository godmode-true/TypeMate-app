    static JobMatchesVlcMedia(job, currentMedia) {
        if !IsObject(job)
            return false

        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        return currentMedia.path != ""
            && this.JobPathMatchesVlcMedia(job, currentMedia)
            && this.IsUniqueVlcMediaPathMatch(job, currentMedia)
    }

    static JobSourceMediaMatchesVlcMedia(job, currentMedia) {
        if !IsObject(job)
            return false

        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        currentPath := currentMedia.path
        return currentPath != ""
            && this.JobSourcePathMatches(job, currentPath)
            && this.IsUniqueVlcMediaPathMatch(job, currentMedia, "source")
    }

    static JobOriginalMediaMatchesVlcMedia(job, currentMedia) {
        if !IsObject(job)
            return false

        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        currentPath := currentMedia.path
        return currentPath != ""
            && this.JobOriginalPathMatches(job, currentPath)
            && this.IsUniqueVlcMediaPathMatch(job, currentMedia, "original")
    }

    static JobPathMatchesVlcMedia(job, currentMedia) {
        if !IsObject(job)
            return false

        currentPath := currentMedia.path
        if (currentPath = "")
            return false

        return this.PathsMatch(currentPath, job.sourcePath)
            || this.PathsMatch(currentPath, job.mediaPath)
            || this.PathsMatch(currentPath, JobManager.PreparedPlaybackVideoPath(job))
            || this.PathsMatch(currentPath, JobManager.PreparedPlaybackPath(job))
            || this.PathsMatch(currentPath, JobManager.DesktopPreparedPlaybackPath(job))
            || this.PathsMatch(currentPath, JobManager.EnhancedPlaybackVideoPath(job))
            || this.PathsMatch(currentPath, JobManager.EnhancedPlaybackPath(job))
            || this.PathsMatch(currentPath, JobManager.EnhancedAudioPath(job))
            || this.PathsMatch(currentPath, JobManager.DesktopEnhancedPath(job))
            || this.PathsMatch(currentPath, JobManager.VlcEnhancedPlaybackPath(job))
    }

    static JobSourcePathMatches(job, currentPath) {
        return IsObject(job) && currentPath != ""
            && (this.PathsMatch(currentPath, job.sourcePath)
                || this.PathsMatch(currentPath, job.mediaPath))
    }

    static JobOriginalPathMatches(job, currentPath) {
        return IsObject(job) && currentPath != ""
            && (this.JobSourcePathMatches(job, currentPath)
                || this.PathsMatch(currentPath, JobManager.PreparedPlaybackVideoPath(job))
                || this.PathsMatch(currentPath, JobManager.PreparedPlaybackPath(job))
                || this.PathsMatch(currentPath, JobManager.DesktopPreparedPlaybackPath(job)))
    }

    static IsUniqueVlcMediaPathMatch(job, currentMedia, matchKind := "all") {
        targetKey := this.JobMediaIdentityKey(job)
        currentPath := IsObject(currentMedia) ? currentMedia.path : ""
        if (targetKey = "" || currentPath = "")
            return false

        matched := Map(targetKey, true)
        for candidate in JobManager.Jobs() {
            isMatch := matchKind = "source"
                ? this.JobSourcePathMatches(candidate, currentPath)
                : matchKind = "original"
                    ? this.JobOriginalPathMatches(candidate, currentPath)
                    : this.JobPathMatchesVlcMedia(candidate, currentMedia)
            if !isMatch
                continue

            candidateKey := this.JobMediaIdentityKey(candidate)
            if (candidateKey != "")
                matched[candidateKey] := true
            if (matched.Count > 1)
                return false
        }

        return matched.Count = 1 && matched.Has(targetKey)
    }

    static JobsForVlcMedia(currentMedia) {
        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        matches := []
        seen := Map()
        if (currentMedia.path = "")
            return matches

        for job in JobManager.Jobs() {
            if !this.JobPathMatchesVlcMedia(job, currentMedia)
                continue

            key := this.JobMediaIdentityKey(job)
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            matches.Push(job)
        }

        return matches
    }

    static UniqueJobForVlcMedia(currentMedia, requireSubtitle := false) {
        matches := this.JobsForVlcMedia(currentMedia)

        if (matches.Length != 1)
            return ""

        matchedJob := matches[1]
        return requireSubtitle && !this.JobHasVlcSubtitle(matchedJob) ? "" : matchedJob
    }

    static JobMediaIdentityKey(job) {
        if !IsObject(job)
            return ""

        jobId := ""
        try jobId := Trim(job.id)
        if (jobId != "")
            return "job:" StrLower(jobId)

        for mediaPath in [job.sourcePath, job.mediaPath] {
            pathKey := this.PathKey(mediaPath)
            if (pathKey != "")
                return "path:" pathKey
        }
        return ""
    }

    static NormalizeVlcMediaInput(value) {
        if IsObject(value)
            return value

        return {
            name: value,
            path: "",
            uri: "",
            playlistId: ""
        }
    }

    static PathsMatch(left, right) {
        leftKey := this.PathKey(left)
        rightKey := this.PathKey(right)
        return leftKey != "" && rightKey != "" && leftKey = rightKey
    }

    static PathKey(path) {
        return AppUtil.PathKey(path)
    }

    static CurrentMediaLoadKey(currentMedia) {
        return this.ManagedVlcMediaSessionKey(currentMedia)
    }

    static ManagedVlcMediaIdentityKey(currentMedia) {
        currentMedia := this.NormalizeVlcMediaInput(currentMedia)

        pathKey := this.PathKey(currentMedia.path)
        if (pathKey != "")
            return "path:" pathKey

        uri := Trim(currentMedia.uri)
        if (uri != "")
            return "uri:" StrLower(StrReplace(uri, "/", "\"))

        return ""
    }

    static ManagedVlcMediaSessionKey(currentMedia) {
        currentMedia := this.NormalizeVlcMediaInput(currentMedia)
        identityKey := this.ManagedVlcMediaIdentityKey(currentMedia)
        if (identityKey = "")
            return ""

        playlistId := Trim(currentMedia.playlistId)
        return playlistId != ""
            ? identityKey "|playlist:" StrLower(playlistId)
            : identityKey
    }

    static SiblingSubtitleForVlcMedia(currentMedia) {
        mediaPath := currentMedia.path
        if (mediaPath = "")
            return ""

        SplitPath(mediaPath, , &dir, , &nameNoExt)
        if (dir = "" || nameNoExt = "")
            return ""

        names := []
        seen := Map()
        this.AddUniqueName(names, seen, nameNoExt)

        for _, suffix in ["-vlc-video", "-vlc-light", "-speech-clean", "_enhanced", "-enhanced"] {
            key := StrLower(nameNoExt)
            if (StrLen(key) >= StrLen(suffix)
                && SubStr(key, StrLen(key) - StrLen(suffix) + 1) = suffix) {
                baseName := Trim(SubStr(nameNoExt, 1, StrLen(nameNoExt) - StrLen(suffix)))
                this.AddUniqueName(names, seen, baseName)
            }
        }

        for _, name in names {
            for _, ext in ["srt", "vtt", "ass", "ssa"] {
                subtitlePath := dir "\" name "." ext
                if FileExist(subtitlePath)
                    return subtitlePath
            }
        }

        return ""
    }

    static AddUniqueName(names, seen, value) {
        value := Trim(value)
        if (value = "")
            return

        key := StrLower(value)
        if seen.Has(key)
            return

        seen[key] := true
        names.Push(value)
    }
