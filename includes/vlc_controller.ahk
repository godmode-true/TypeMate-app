class VlcController {
    static pauseBackstepSeconds := 0.75
    ; Audible stutter rewind (VLC has no true reverse — rate must be > 0).
    ; Jump back a fraction of a second, then let a short word/syllable play so the
    ; typist hears voice jerks and knows when to release. Net reverse ≈ step - play.
    static rewindBaseStepSeconds := 0.6
    static rewindMaxStepSeconds := 2.1
    static transportGesture := ""
    static rewindPlayWindowMs := 180
    static forwardScrubHoldThresholdMs := 180
    static forwardScrubIntervalMs := 140
    static forwardScrubBaseStepSeconds := 0.35
    static forwardScrubMaxStepSeconds := 2.5
    static scrubAcceleration := 0.035
    static statusUrl := "http://127.0.0.1:8080/requests/status.xml"
    static playlistUrl := "http://127.0.0.1:8080/requests/playlist.xml"
    static httpAuthHeader := "Basic OjAwMDA="
    static lastUnavailableTipTick := 0
    static controlBusyUntil := 0
    static httpFailUntil := 0
    static subtitleWaitGeneration := 0
    static cachedMediaInfo := ""
    static cachedMediaInfoTick := 0
    static cachedMediaInfoKey := ""
    static mediaInfoCacheTtlMs := 800
    static subtitleTrackProbeTimeoutMs := 180
    static subtitleAttachWaitMs := 900
    static subtitleAttachMaxPolls := 5
    static playbackRestoreToleranceSeconds := 0.75
    static lastSubtitleFallbackKey := ""
    static lastSubtitleFallbackTick := 0
    static subtitleFallbackReservationToken := 0
    static subtitleFallbackCooldownMs := 30000
    static subtitleSessionMediaKey := ""
    static subtitleSessionPlaylistId := ""
    static subtitleSessionPathKey := ""
    static subtitleSessionTrackId := ""
    static subtitleSessionRevision := ""
    static processSessionGeneration := 0
    static subtitleFallbackTimelineToken := 0
    static subtitleFallbackTimeline := ""
    ; Fresh play/pause state avoids a status.xml round-trip on every CapsLock tap.
    static lastKnownPlaybackState := ""
    static lastKnownPlaybackStateTick := 0
    ; Open-loop stutter scrub: reuse a projected position so re-holds skip status.xml.
    static lastScrubLength := 0.0
    static lastScrubPosition := 0.0
    static lastScrubTick := 0

    static GetStatus() {
        if this.IsHttpCoolingDown()
            return Map()

        xmlText := this.TryGetVlcXml(this.statusUrl, 100)
        if (xmlText = "")
            return Map()

        return this._ParseStatusFields(xmlText)
    }

    static SendCommand(command, responseTimeoutMs := 100, allowDuringCooldown := false) {
        this.MarkControlBusy()
        if !allowDuringCooldown && this.IsHttpCoolingDown()
            return false

        try {
            ; Every stock VLC HTTP request template processes commands. playlist.xml keeps
            ; command responses small; status.xml remains reserved for state verification.
            this._SendVlcRequest(this.playlistUrl "?command=" command, responseTimeoutMs, false)
            return true
        } catch {
            this.MarkHttpFailure()
            return false
        }
    }

    static SendStatusCommand(command, responseTimeoutMs := 100, allowDuringCooldown := false) {
        this.MarkControlBusy()
        if !allowDuringCooldown && this.IsHttpCoolingDown()
            return false

        try {
            ; VLC documents addsubtitle on status.xml. Keep the mutation and the
            ; subsequent exact-track verification on the same status surface.
            this._SendVlcRequest(this.statusUrl "?command=" command, responseTimeoutMs, false)
            return true
        } catch {
            this.MarkHttpFailure()
            return false
        }
    }

    ; CapsLock / Esc / scrub: never enter HTTP cooldown. Pollers yield while busy.
    static BeginUserControlSession(busyMs := 1500) {
        this.httpFailUntil := 0
        this.MarkControlBusy(busyMs)
        return true
    }

    static BeginScrubSession() {
        return this.BeginUserControlSession(1500)
    }

    static EndScrubSession() {
        this.httpFailUntil := 0
        this.MarkControlBusy(500)
        return true
    }

    static SendControlCommand(command, responseTimeoutMs := 35) {
        this.httpFailUntil := 0
        this.MarkControlBusy(220)
        try {
            ; status.xml is the documented command endpoint for play/pause/seek.
            ; playlist.xml sometimes accepts the same URL but can no-op under load.
            this._SendVlcRequest(this.statusUrl "?command=" command, responseTimeoutMs, false, false)
            return true
        } catch {
            try {
                this._SendVlcRequest(this.playlistUrl "?command=" command, responseTimeoutMs, false, false)
                return true
            } catch {
                return false
            }
        }
    }

    static RememberPlaybackState(state) {
        state := StrLower(Trim(state))
        if (state != "playing" && state != "paused")
            return false
        this.lastKnownPlaybackState := state
        this.lastKnownPlaybackStateTick := A_TickCount
        return true
    }

    static CachedPlaybackState(maxAgeMs := 1500) {
        if (this.lastKnownPlaybackState = "")
            return ""
        if (A_TickCount - this.lastKnownPlaybackStateTick > Max(200, maxAgeMs))
            return ""
        return this.lastKnownPlaybackState
    }

    static LivePlaybackStateForControl() {
        ; Prefer a fresh remembered state so CapsLock does not wait on status.xml.
        ; Fall back to a live probe only when we have never observed playback yet.
        cached := this.CachedPlaybackState(8000)
        if (cached != "")
            return cached

        status := this.ProbeStatusForControl(40)
        state := status.Has("state") ? StrLower(Trim(status["state"])) : ""
        if (state != "")
            this.RememberPlaybackState(state)
        return state
    }

    static EnsureControlPlaybackState(shouldPlay) {
        desired := shouldPlay ? "playing" : "paused"
        primary := shouldPlay ? "pl_forceresume" : "pl_forcepause"
        if !this.SendControlCommand(primary, 35)
            if !this.SendControlCommand("pl_pause", 35)
                return false

        ; Optimistic: force*/pl_pause apply immediately on a healthy VLC HTTP path.
        ; A sync status probe here roughly doubles CapsLock latency for no gain.
        this.RememberPlaybackState(desired)
        return true
    }

    static SendScrubCommand(command, responseTimeoutMs := 18) {
        ; Stutter scrub prefers playlist.xml: tiny response, lower per-tick latency.
        ; Fall back to status.xml if playlist no-ops under load.
        this.httpFailUntil := 0
        this.MarkControlBusy(220)
        try {
            this._SendVlcRequest(this.playlistUrl "?command=" command, responseTimeoutMs, false, false)
            return true
        } catch {
            return this.SendControlCommand(command, responseTimeoutMs)
        }
    }

    static SeekScrubPosition(position) {
        position := this.Clamp(position, 0, 1)
        ok := this.SendScrubCommand("seek&val=" . this.FormatNumber(position * 100) . "%25")
        if ok
            this.RememberScrubPosition(position, this.lastScrubLength)
        return ok
    }

    static ForceResumeScrub() {
        return this.SendScrubCommand("pl_forceresume", 25)
    }

    static RememberScrubPosition(position, length := 0) {
        try position := position + 0
        catch
            return false
        this.lastScrubPosition := this.Clamp(position, 0, 1)
        if (length > 0)
            this.lastScrubLength := length + 0
        this.lastScrubTick := A_TickCount
        return true
    }

    static ProjectCachedScrubSnapshot(maxAgeMs := 700) {
        if (this.lastScrubLength <= 0 || this.lastScrubTick <= 0)
            return ""
        ageMs := A_TickCount - this.lastScrubTick
        if (ageMs > Max(50, maxAgeMs))
            return ""

        position := this.lastScrubPosition
        state := this.CachedPlaybackState(maxAgeMs + 300)
        if (state = "playing" || state = "")
            position += (ageMs / 1000) / this.lastScrubLength
        return {
            length: this.lastScrubLength,
            position: this.Clamp(position, 0, 1),
            canSeekByPosition: true,
            canUseHttp: true,
            error: ""
        }
    }

    static ProbeStatusForControl(responseTimeoutMs := 35) {
        this.httpFailUntil := 0
        this.MarkControlBusy(220)
        try {
            xmlText := this._SendVlcRequest(this.statusUrl, responseTimeoutMs, true, false)
            status := this._ParseStatusFields(xmlText)
            if status.Has("state")
                this.RememberPlaybackState(status["state"])
            return status
        } catch {
            return Map()
        }
    }

    static GetScrubSeekSnapshot(allowCached := true) {
        if allowCached {
            cached := this.ProjectCachedScrubSnapshot()
            if IsObject(cached)
                return cached
        }

        ; One lightweight status probe for open-loop %-scrub. Never MarkHttpFailure.
        status := this.ProbeStatusForControl(35)
        vlcRunning := !!ProcessExist("vlc.exe")
        if (status.Count = 0) {
            return {
                length: 0,
                position: 0,
                canSeekByPosition: false,
                canUseHttp: vlcRunning,
                playbackState: "",
                error: vlcRunning ? "" : "VLC не запущен."
            }
        }

        length := status.Has("length") ? status["length"] + 0 : 0
        position := status.Has("position") ? status["position"] + 0 : 0
        if (length > 0)
            this.RememberScrubPosition(position, length)
        return {
            length: length,
            position: position,
            canSeekByPosition: length > 0 && status.Has("position"),
            canUseHttp: true,
            playbackState: status.Get("state", ""),
            error: ""
        }
    }

    static MarkControlBusy(durationMs := 1200) {
        this.controlBusyUntil := Max(this.controlBusyUntil, A_TickCount + Max(200, durationMs))
        return true
    }

    static IsControlBusy() {
        return A_TickCount < this.controlBusyUntil
            || this.IsHttpCoolingDown()
            || this.IsSubtitleFallbackTimelineActive()
    }

    static AbortSubtitleWait() {
        this.subtitleWaitGeneration += 1
        return this.subtitleWaitGeneration
    }

    static SubtitleOperationIsCurrent(generation, operationSession := "") {
        return generation = this.subtitleWaitGeneration
            && (!IsObject(operationSession) || this.ProcessSessionIsCurrent(operationSession))
    }

    static IsSubtitleOperationCancelledError(err) {
        try return InStr(err.Message, "Загрузка субтитров отменена") = 1
        return false
    }

    static MarkHttpFailure(durationMs := 1500) {
        this.httpFailUntil := Max(this.httpFailUntil, A_TickCount + Max(300, durationMs))
        return true
    }

    static IsHttpCoolingDown() {
        return A_TickCount < this.httpFailUntil
    }

    static ResetProcessSessionState() {
        ; VLC restarts its playlist and track id sequences for every process. Any
        ; cached id or delayed command from the previous process is therefore unsafe,
        ; even when the same media path is opened again immediately.
        this.processSessionGeneration += 1
        this.CancelScheduledSeek()
        this.InvalidateMediaCache()
        this.controlBusyUntil := 0
        this.httpFailUntil := 0
        this.subtitleFallbackReservationToken += 1
        this.lastSubtitleFallbackKey := ""
        this.lastSubtitleFallbackTick := 0
        this.subtitleSessionMediaKey := ""
        this.subtitleSessionPlaylistId := ""
        this.subtitleSessionPathKey := ""
        this.subtitleSessionTrackId := ""
        this.subtitleSessionRevision := ""
        this.subtitleFallbackTimelineToken += 1
        this.subtitleFallbackTimeline := ""
        return true
    }

    static CaptureProcessSession() {
        pid := ProcessExist("vlc.exe")
        return pid ? {
            pid: pid + 0,
            generation: this.processSessionGeneration
        } : ""
    }

    static ProcessSessionIsCurrent(session) {
        if (!IsObject(session)
            || !session.HasOwnProp("pid")
            || !session.HasOwnProp("generation")) {
            return false
        }
        pid := ProcessExist("vlc.exe")
        return pid
            && pid = session.pid
            && session.generation = this.processSessionGeneration
    }

    static OperationGuardIsCurrent(operationGuard := "") {
        if !IsObject(operationGuard)
            return true
        try return operationGuard.Call()
        return false
    }

    static LoadSubtitle(subtitlePath, allowFallback := false, mediaPathHint := "", expectedMedia := "") {
        if (subtitlePath = "" || !FileExist(subtitlePath))
            throw Error("Файл субтитров не найден.")

        operationSession := this.CaptureProcessSession()
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        subtitleOperationGeneration := this.subtitleWaitGeneration
        subtitleRevision := JobManager.SubtitleFileRevision(subtitlePath)
        if (subtitleRevision = "")
            throw Error("Не удалось прочитать файл субтитров.")

        ; Synchronous COM calls run on the AHK UI thread. Keep every individual probe
        ; short; bounded polling below yields between attempts so hotkeys can interrupt it.
        xmlTimeoutMs := this.subtitleTrackProbeTimeoutMs

        positionSnapshot := this.CapturePlaybackPositionSnapshot(xmlTimeoutMs)
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if ((positionSnapshot.mediaPath = "" || !FileExist(positionSnapshot.mediaPath))
            && mediaPathHint != "" && FileExist(mediaPathHint)) {
            positionSnapshot.mediaPath := mediaPathHint
            positionSnapshot.mediaKey := this.MediaIdentityKey(mediaPathHint)
        }
        if (positionSnapshot.mediaKey = ""
            || positionSnapshot.playlistId = ""
            || !this.CurrentMediaMatchesSnapshot(positionSnapshot, xmlTimeoutMs)) {
            throw Error("VLC не подтвердил точную медиасессию.")
        }
        if IsObject(expectedMedia) {
            expectedKey := this.MediaIdentityKey(
                expectedMedia.path != "" ? expectedMedia.path : expectedMedia.uri
            )
            expectedPlaylistId := expectedMedia.HasOwnProp("playlistId") ? Trim(expectedMedia.playlistId) : ""
            if (expectedKey = ""
                || expectedPlaylistId = ""
                || positionSnapshot.mediaKey != expectedKey
                || positionSnapshot.playlistId != expectedPlaylistId) {
                throw Error("VLC сменил медиафайл.")
            }
        }

        sessionTrackId := this.ReusableSubtitleSessionTrack(positionSnapshot, subtitlePath, subtitleRevision)
        if (sessionTrackId != ""
            && this.SelectSubtitleTrackAndVerify(
                sessionTrackId,
                xmlTimeoutMs,
                operationSession,
                positionSnapshot,
                subtitlePath,
                subtitleOperationGeneration
            ))
            return this.ConfirmedSubtitleLoadResult(sessionTrackId, positionSnapshot, xmlTimeoutMs)

        existingTrackId := this.SubtitleTrackIdForPath(subtitlePath, xmlTimeoutMs)
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        if (!this.SubtitleSessionHasDifferentRevision(positionSnapshot, subtitlePath, subtitleRevision)
            && existingTrackId != ""
            && this.SelectSubtitleTrackAndVerify(
                existingTrackId,
                xmlTimeoutMs,
                operationSession,
                positionSnapshot,
                subtitlePath,
                subtitleOperationGeneration
            )) {
            if (JobManager.SubtitleFileRevision(subtitlePath) != subtitleRevision)
                throw Error("Файл субтитров изменился во время загрузки.")
            this.RememberSubtitleSessionTrack(positionSnapshot, subtitlePath, existingTrackId, subtitleRevision)
            return this.ConfirmedSubtitleLoadResult(existingTrackId, positionSnapshot, xmlTimeoutMs)
        }

        ; Always prefer reuse or an in-place attach. allowFallback only permits one
        ; guarded replacement playlist item after no new track became observable.
        try {
            trackId := this.AddSubtitleTrackAndSelect(
                subtitlePath,
                positionSnapshot,
                xmlTimeoutMs,
                operationSession,
                subtitleRevision,
                subtitleOperationGeneration
            )
            return this.ConfirmedSubtitleLoadResult(trackId, positionSnapshot, xmlTimeoutMs)
        } catch as err {
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                throw Error("Загрузка субтитров отменена.")
            ; Polling can take close to a second. Snapshot the user's latest exact
            ; position/state immediately before the destructive reopen fallback.
            fallbackSnapshot := this.CapturePlaybackPositionSnapshot(xmlTimeoutMs)
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                throw Error("Загрузка субтитров отменена.")
            sameMedia := (fallbackSnapshot.mediaKey != ""
                && fallbackSnapshot.mediaKey = positionSnapshot.mediaKey
                && fallbackSnapshot.playlistId != ""
                && fallbackSnapshot.playlistId = positionSnapshot.playlistId)
            if (allowFallback
                && this.IsUnobservedSubtitleAttachError(err)
                && sameMedia
                && this.CurrentMediaMatchesSnapshot(fallbackSnapshot, xmlTimeoutMs)) {
                if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                    throw Error("Загрузка субтитров отменена.")
                if this.IsScheduledSeekPendingFor(fallbackSnapshot.mediaPath, fallbackSnapshot.playlistId)
                    throw Error("Загрузка субтитров отменена: VLC восстанавливает позицию.")
                fallbackReservation := this.BeginSubtitleFallback(fallbackSnapshot, subtitlePath)
                if IsObject(fallbackReservation) {
                    try {
                        return this.OpenMediaWithSubtitleFile(
                            fallbackSnapshot.mediaPath,
                            subtitlePath,
                            fallbackSnapshot,
                            operationSession,
                            subtitleRevision,
                            subtitleOperationGeneration
                        )
                    } catch as fallbackErr {
                        ; A request that never produced a confirmed replacement session
                        ; must not consume the one guarded fallback attempt. This matters
                        ; most when VLC's HTTP endpoint is only briefly unavailable.
                        if (this.SubtitleFallbackPlaylistIdFromError(fallbackErr) = "")
                            this.RollbackSubtitleFallback(fallbackReservation)
                        throw fallbackErr
                    }
                }
            }
            throw err
        }
    }

    static ConfirmedSubtitleLoadResult(trackId, snapshot, xmlTimeoutMs := 180) {
        if (trackId = "" || !IsObject(snapshot))
            throw Error("VLC не подтвердил дорожку субтитров.")

        playlistId := snapshot.HasOwnProp("playlistId") ? Trim(snapshot.playlistId) : ""
        if (playlistId = "" || !this.CurrentMediaMatchesSnapshot(snapshot, xmlTimeoutMs))
            throw Error("VLC сменил медиафайл.")

        return this.SubtitleLoadResult(trackId, playlistId)
    }

    static SelectObservedSubtitleTrack(subtitlePath, xmlTimeoutMs := 180, expectedMedia := "") {
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return ""

        operationSession := this.CaptureProcessSession()
        if !this.ProcessSessionIsCurrent(operationSession)
            return ""
        revision := JobManager.SubtitleFileRevision(subtitlePath)
        if (revision = "")
            return ""

        snapshot := this.CapturePlaybackPositionSnapshot(xmlTimeoutMs)
        if (snapshot.mediaKey = "" || snapshot.playlistId = ""
            || !this.ProcessSessionIsCurrent(operationSession)) {
            return ""
        }
        if IsObject(expectedMedia) {
            expectedKey := this.MediaIdentityKey(
                expectedMedia.path != "" ? expectedMedia.path : expectedMedia.uri
            )
            expectedPlaylistId := expectedMedia.HasOwnProp("playlistId") ? Trim(expectedMedia.playlistId) : ""
            if (expectedKey = "" || expectedPlaylistId = ""
                || snapshot.mediaKey != expectedKey || snapshot.playlistId != expectedPlaylistId) {
                return ""
            }
        }

        ; A generic same-path SRT may still refer to an older in-memory VLC track.
        ; Content-addressed TypeMate filenames remain exact across late attachment.
        if (this.SubtitleSessionHasDifferentRevision(snapshot, subtitlePath, revision)
            && !this.SubtitlePathHasContentAddressedIdentity(subtitlePath)) {
            return ""
        }

        trackId := this.SubtitleTrackIdForPath(subtitlePath, xmlTimeoutMs)
        if (trackId = "" || !this.ProcessSessionIsCurrent(operationSession))
            return ""
        if !this.SelectSubtitleTrackAndVerify(trackId, xmlTimeoutMs, operationSession, snapshot, subtitlePath)
            return ""
        if (JobManager.SubtitleFileRevision(subtitlePath) != revision
            || !this.CurrentMediaMatchesSnapshot(snapshot, xmlTimeoutMs)
            || !this.ProcessSessionIsCurrent(operationSession)) {
            return ""
        }

        this.RememberSubtitleSessionTrack(snapshot, subtitlePath, trackId, revision)
        return this.SubtitleLoadResult(trackId, snapshot.playlistId)
    }

    static SubtitleLoadResult(trackId, playlistId) {
        trackId := Trim(trackId "")
        playlistId := Trim(playlistId "")
        if (trackId = "" || playlistId = "")
            throw Error("VLC не подтвердил сессию дорожки субтитров.")

        return {
            trackId: trackId,
            playlistId: playlistId
        }
    }

    static AddSubtitleTrackAndSelect(subtitlePath, positionSnapshot := "", xmlTimeoutMs := 180,
        operationSession := "", expectedSubtitleRevision := "", subtitleOperationGeneration := -1) {
        if !IsObject(operationSession)
            operationSession := this.CaptureProcessSession()
        if (subtitleOperationGeneration < 0)
            subtitleOperationGeneration := this.subtitleWaitGeneration
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if (expectedSubtitleRevision = "")
            expectedSubtitleRevision := JobManager.SubtitleFileRevision(subtitlePath)
        if (expectedSubtitleRevision = ""
            || JobManager.SubtitleFileRevision(subtitlePath) != expectedSubtitleRevision) {
            throw Error("Файл субтитров изменился во время загрузки.")
        }
        if IsObject(positionSnapshot) && !this.CurrentMediaMatchesSnapshot(positionSnapshot, xmlTimeoutMs)
            throw Error("VLC сменил медиафайл.")
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if (JobManager.SubtitleFileRevision(subtitlePath) != expectedSubtitleRevision)
            throw Error("Файл субтитров изменился во время загрузки.")

        ; VLC 3's Windows HTTP addsubtitle handler expects a decoded native path.
        ; A file:/// MRL is accepted by in_play but silently ignored here.
        subtitleInput := subtitlePath
        if (subtitleInput = "")
            throw Error("Файл субтитров не найден.")

        ; Take the track baseline only after all slower file validation. Its XML is
        ; the final authoritative path+currentplid precondition before addsubtitle.
        before := this.CaptureSubtitleTrackSnapshot(xmlTimeoutMs)
        if !before.ok
            throw Error("VLC HTTP недоступен.")
        if IsObject(positionSnapshot) && !this.StatusXmlMatchesSnapshot(before.xmlText, positionSnapshot)
            throw Error("VLC сменил медиафайл.")
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if !this.SendStatusCommand("addsubtitle&val=" this.UrlEncode(subtitleInput), 350)
            throw Error("VLC HTTP недоступен.")
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")

        selectedTrackId := this.WaitForSubtitleTrack(
            subtitlePath,
            before.ids,
            this.subtitleAttachWaitMs,
            positionSnapshot,
            operationSession,
            subtitleOperationGeneration
        )
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if (selectedTrackId = "")
            throw Error(
                "VLC не добавил дорожку субтитров.",
                "VlcController.AddSubtitleTrackAndSelect",
                "subtitle-attach-not-observed"
            )
        if IsObject(positionSnapshot) && !this.CurrentMediaMatchesSnapshot(positionSnapshot, xmlTimeoutMs)
            throw Error("VLC сменил медиафайл.")
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if (JobManager.SubtitleFileRevision(subtitlePath) != expectedSubtitleRevision)
            throw Error("Файл субтитров изменился во время загрузки.")

        this.RememberSubtitleSessionTrack(
            positionSnapshot,
            subtitlePath,
            selectedTrackId,
            expectedSubtitleRevision
        )
        return selectedTrackId
    }

    static OpenMediaWithSubtitleFile(mediaPath, subtitlePath, positionSnapshot := "", operationSession := "",
        expectedSubtitleRevision := "", subtitleOperationGeneration := -1) {
        if (mediaPath = "" || !FileExist(mediaPath))
            throw Error("Медиафайл не найден.")
        if (subtitlePath = "" || !FileExist(subtitlePath))
            throw Error("Файл субтитров не найден.")

        if !IsObject(operationSession)
            operationSession := this.CaptureProcessSession()
        if (subtitleOperationGeneration < 0)
            subtitleOperationGeneration := this.subtitleWaitGeneration
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if (expectedSubtitleRevision = "")
            expectedSubtitleRevision := JobManager.SubtitleFileRevision(subtitlePath)
        if (expectedSubtitleRevision = "")
            throw Error("Не удалось прочитать файл субтитров.")

        if !IsObject(positionSnapshot)
            positionSnapshot := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if !this.CurrentMediaMatchesSnapshot(positionSnapshot, this.subtitleTrackProbeTimeoutMs)
            throw Error("VLC сменил медиафайл.")
        if (positionSnapshot.mediaKey != this.MediaIdentityKey(mediaPath))
            throw Error("VLC сменил медиафайл.")

        playbackSecond := positionSnapshot.HasOwnProp("playbackSecond")
            ? positionSnapshot.playbackSecond + 0
            : -1
        previousPlaylistId := positionSnapshot.HasOwnProp("playlistId") ? positionSnapshot.playlistId : ""

        mrl := this.MediaInputMrl(mediaPath)
        subFile := StrReplace(subtitlePath, "\", "/")
        command := "in_play&input=" this.UrlEncode(mrl)
            . "&option=" this.UrlEncode("sub-file=" subFile)
            ; The running VLC process may still have an older autodetect config cached.
            ; Disable it for this replacement input: sub-file already supplies the
            ; exact target and neighbouring Cyrillic names are ambiguous in VLC 3.
            . "&option=" this.UrlEncode("no-sub-autodetect-file")
            . "&option=" this.UrlEncode("sub-autodetect-fuzzy=0")
        if (positionSnapshot.playbackState = "paused")
            command .= "&option=" this.UrlEncode("start-paused")
        else if (positionSnapshot.playbackState = "playing")
            command .= "&option=" this.UrlEncode("no-start-paused")
        if (playbackSecond > 0.01)
            command .= "&option=" this.UrlEncode("start-time=" this.FormatNumber(playbackSecond))

        this.InvalidateMediaCache()
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if this.IsScheduledSeekPendingFor(mediaPath, previousPlaylistId)
            throw Error("Загрузка субтитров отменена: VLC восстанавливает позицию.")
        if !this.CurrentMediaMatchesSnapshot(positionSnapshot, this.subtitleTrackProbeTimeoutMs)
            throw Error("VLC сменил медиафайл.")
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            throw Error("Загрузка субтитров отменена.")
        if this.IsScheduledSeekPendingFor(mediaPath, previousPlaylistId)
            throw Error("Загрузка субтитров отменена: VLC восстанавливает позицию.")

        ; Reopen is the last-resort transaction. The subtitle is an input option of
        ; the replacement itself, so this path remains independent of addsubtitle.
        fallbackTimelineToken := this.BeginSubtitleFallbackTimelineTransaction(
            positionSnapshot,
            operationSession,
            "",
            positionSnapshot.playbackState = "paused"
        )
        if !fallbackTimelineToken
            throw Error("VLC: нет достоверной позиции для загрузки субтитров.")

        operationError := ""
        selectedTrackId := ""
        restored := false
        fallbackPlaylistId := ""
        replacementSnapshot := ""
        keepFallbackTimeline := false
        try {
            dispatchAccepted := false
            ; Never hold Critical across WinHttp — that freezes CapsLock/Esc until
            ; the request returns. Critical only protects in-memory timeline phase.
            Critical "On"
            try {
                if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                    throw Error("Загрузка субтитров отменена.")
                this.SetSubtitleFallbackTimelinePhase(fallbackTimelineToken, "dispatching")
            } finally {
                Critical "Off"
            }
            dispatchAccepted := this.SendCommand(command, 350, true)
            ; A WinHTTP timeout is an unknown outcome: VLC may already have
            ; accepted in_play. Always observe old/new currentplid before failing.
            Critical "On"
            try {
                this.SetSubtitleFallbackTimelinePhase(fallbackTimelineToken, "awaiting")
            } finally {
                Critical "Off"
            }

            openedMedia := this.WaitForExactMedia(
                mediaPath,
                previousPlaylistId,
                2200,
                operationSession,
                fallbackTimelineToken
            )
            if !IsObject(openedMedia)
                throw Error(dispatchAccepted
                    ? "VLC не подтвердил новую медиасессию."
                    : "VLC HTTP недоступен.")
            if (openedMedia.playlistId = "" || openedMedia.playlistId = previousPlaylistId)
                throw Error("VLC не подтвердил новую медиасессию.")
            fallbackPlaylistId := openedMedia.playlistId
            this.SetSubtitleFallbackTimelinePhase(
                fallbackTimelineToken,
                "confirmed",
                fallbackPlaylistId
            )
            ; A hotkey/native action may have landed on the old item after in_play
            ; was accepted but before currentplid changed. Reapply that logical
            ; intent only now, against the confirmed replacement id.
            try this.ApplyQueuedSubtitleFallbackUserTimeline(fallbackTimelineToken)

            replacementReadiness := this.WaitForManagedReplacementTimeline(
                positionSnapshot,
                fallbackPlaylistId,
                operationSession,
                subtitleOperationGeneration,
                fallbackTimelineToken,
                900
            )
            replacementSnapshot := replacementReadiness.snapshot
            if replacementReadiness.cancelled
                throw Error("Загрузка субтитров отменена.")
            if (!IsObject(replacementSnapshot)
                || replacementSnapshot.mediaKey != positionSnapshot.mediaKey
                || replacementSnapshot.playlistId != fallbackPlaylistId) {
                throw Error("VLC сменил медиафайл.")
            }
            if replacementReadiness.userOwned
                this.MarkSubtitleFallbackTimelineUserOwned(fallbackTimelineToken)
            if (!replacementReadiness.managed
                && !replacementReadiness.provisional
                && !replacementReadiness.userOwned) {
                throw Error("Загрузка субтитров отменена: VLC ещё не подтвердил таймлайн.")
            }
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                throw Error("Загрузка субтитров отменена.")

            selectedTrackId := this.WaitForConfiguredSubtitleTrack(
                subtitlePath,
                replacementSnapshot,
                this.subtitleAttachWaitMs,
                operationSession,
                subtitleOperationGeneration
            )
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                throw Error("Загрузка субтитров отменена.")
            if (selectedTrackId = "")
                throw Error("VLC не подтвердил дорожку субтитров.")
            if (JobManager.SubtitleFileRevision(subtitlePath) != expectedSubtitleRevision)
                throw Error("Файл субтитров изменился во время загрузки.")
            this.RememberSubtitleSessionTrack(
                replacementSnapshot,
                subtitlePath,
                selectedTrackId,
                expectedSubtitleRevision
            )
        } catch as err {
            operationError := err
        } finally {
            if (fallbackPlaylistId != "" && this.ProcessSessionIsCurrent(operationSession)) {
                transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                if IsObject(transaction) && transaction.userOwned {
                    appliedUserTimeline := !IsObject(transaction.queuedTimeline)
                    if !appliedUserTimeline
                        try appliedUserTimeline := this.ApplyQueuedSubtitleFallbackUserTimeline(
                            fallbackTimelineToken
                        )
                    if !appliedUserTimeline
                        keepFallbackTimeline := this.ScheduleQueuedSubtitleFallbackUserTimeline(
                            fallbackTimelineToken
                        )
                    restored := appliedUserTimeline || keepFallbackTimeline
                } else {
                    cleanupCurrent := this.CapturePlaybackPositionSnapshot(
                        this.subtitleTrackProbeTimeoutMs
                    )
                    this.ObserveScopedVlcTimeline(fallbackTimelineToken, cleanupCurrent)
                    transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                    exactReplacement := (cleanupCurrent.mediaKey = positionSnapshot.mediaKey
                        && cleanupCurrent.playlistId = fallbackPlaylistId)
                    timelineStillOwned := exactReplacement
                        && this.ReplacementTimelineLooksOperationOwned(
                            positionSnapshot,
                            cleanupCurrent,
                            replacementSnapshot
                        )
                    if (!exactReplacement || !timelineStillOwned
                        || (IsObject(transaction) && transaction.userOwned)) {
                        if IsObject(transaction) && !timelineStillOwned
                            transaction.userOwned := true
                        appliedUserTimeline := true
                        if (IsObject(transaction) && transaction.userOwned
                            && IsObject(transaction.queuedTimeline)) {
                            appliedUserTimeline := false
                            try appliedUserTimeline := this.ApplyQueuedSubtitleFallbackUserTimeline(
                                fallbackTimelineToken
                            )
                            if !appliedUserTimeline
                                keepFallbackTimeline := this.ScheduleQueuedSubtitleFallbackUserTimeline(
                                    fallbackTimelineToken
                                )
                        }
                        restored := appliedUserTimeline || keepFallbackTimeline
                    } else {
                        desiredTimeline := this.PlaybackPositionSnapshotAtTick(positionSnapshot)
                        desiredTimeline.playlistId := fallbackPlaylistId
                        if this.PlaybackTimelineSnapshotsMatch(
                            desiredTimeline,
                            cleanupCurrent,
                            1.5,
                            0.3
                        ) {
                            restored := true
                            continueCleanup := false
                        } else {
                            continueCleanup := true
                        }
                        ; Pause only as the final guarded restore precondition. A false
                        ; HTTP result is ambiguous, so verify the observed state rather
                        ; than treating the response itself as authoritative.
                        if continueCleanup {
                            shouldPause := false
                            Critical "On"
                            try {
                                this.ObserveScopedVlcTimeline(fallbackTimelineToken)
                                transaction := this.SubtitleFallbackTimelineForToken(
                                    fallbackTimelineToken
                                )
                                shouldPause := IsObject(transaction) && !transaction.userOwned
                            } finally {
                                Critical "Off"
                            }
                            if shouldPause
                                this.SendCommand("pl_forcepause", 180, true)
                            pausedCurrent := this.CapturePlaybackPositionSnapshot(
                                this.subtitleTrackProbeTimeoutMs
                            )
                            this.ObserveScopedVlcTimeline(fallbackTimelineToken, pausedCurrent)
                            transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                            pausedTimelineOwned := this.ReplacementTimelineLooksOperationOwned(
                                positionSnapshot,
                                pausedCurrent,
                                cleanupCurrent,
                                true
                            )
                            if (!IsObject(transaction) || transaction.userOwned
                                || pausedCurrent.mediaKey != positionSnapshot.mediaKey
                                || pausedCurrent.playlistId != fallbackPlaylistId
                                || !pausedTimelineOwned) {
                                if IsObject(transaction) && !pausedTimelineOwned
                                    transaction.userOwned := true
                                appliedUserTimeline := true
                                if (IsObject(transaction) && transaction.userOwned
                                    && IsObject(transaction.queuedTimeline)) {
                                    appliedUserTimeline := false
                                    try appliedUserTimeline := this.ApplyQueuedSubtitleFallbackUserTimeline(
                                        fallbackTimelineToken
                                    )
                                    if !appliedUserTimeline
                                        keepFallbackTimeline := this.ScheduleQueuedSubtitleFallbackUserTimeline(
                                            fallbackTimelineToken
                                        )
                                }
                                restored := appliedUserTimeline || keepFallbackTimeline
                            } else if (pausedCurrent.playbackState = "paused") {
                                canRestore := false
                                Critical "On"
                                try {
                                    this.ObserveScopedVlcTimeline(fallbackTimelineToken)
                                    transaction := this.SubtitleFallbackTimelineForToken(
                                        fallbackTimelineToken
                                    )
                                    canRestore := IsObject(transaction) && !transaction.userOwned
                                    if !canRestore
                                        restored := true
                                } finally {
                                    Critical "Off"
                                }
                                if canRestore {
                                    try restored := this.RestorePlaybackPositionSnapshot(
                                        desiredTimeline,
                                        fallbackPlaylistId,
                                        operationSession,
                                        pausedCurrent
                                    )
                                }
                            } else {
                                ; Exact new currentplid can stay stopped/time=-1 while
                                ; VLC initializes the input. Arm the same guarded,
                                ; exact-id recovery instead of abandoning the item at
                                ; startup or misclassifying missing metadata as a seek.
                                restored := this.ScheduleSeekToSecond(
                                    mediaPath,
                                    desiredTimeline.playbackSecond,
                                    true,
                                    desiredTimeline.wasPlaying,
                                    fallbackPlaylistId,
                                    operationSession,
                                    "",
                                    fallbackTimelineToken
                                )
                                keepFallbackTimeline := restored
                            }
                        }
                    }
                }
            }
            if (fallbackPlaylistId = "") {
                transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                if (IsObject(transaction) && transaction.userOwned
                    && IsObject(transaction.queuedTimeline)) {
                    current := this.CapturePlaybackPositionSnapshot(
                        this.subtitleTrackProbeTimeoutMs
                    )
                    if (current.mediaKey = positionSnapshot.mediaKey
                        && current.playlistId = previousPlaylistId) {
                        this.SetSubtitleFallbackTimelinePhase(
                            fallbackTimelineToken,
                            "confirmed",
                            previousPlaylistId
                        )
                        appliedUserTimeline := false
                        try appliedUserTimeline := this.ApplyQueuedSubtitleFallbackUserTimeline(
                            fallbackTimelineToken
                        )
                        if !appliedUserTimeline
                            keepFallbackTimeline := this.ScheduleQueuedSubtitleFallbackUserTimeline(
                                fallbackTimelineToken
                            )
                    }
                }
            }
            Critical "On"
            try {
                transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                if (IsObject(transaction) && transaction.userOwned
                    && IsObject(transaction.queuedTimeline)
                    && transaction.lastAppliedRevision != transaction.queuedRevision) {
                    keepFallbackTimeline := this.ScheduleQueuedSubtitleFallbackUserTimeline(
                        fallbackTimelineToken
                    )
                }
                if !keepFallbackTimeline
                    this.EndSubtitleFallbackTimelineTransaction(fallbackTimelineToken)
            } finally {
                Critical "Off"
            }
        }

        if IsObject(operationError) {
            if (fallbackPlaylistId != "")
                throw this.WithSubtitleFallbackSession(operationError, fallbackPlaylistId)
            throw operationError
        }
        if !restored {
            restoreError := Error("VLC не сохранил позицию воспроизведения.")
            if (fallbackPlaylistId != "")
                throw this.WithSubtitleFallbackSession(restoreError, fallbackPlaylistId)
            throw restoreError
        }

        return this.SubtitleLoadResult(selectedTrackId, fallbackPlaylistId)
    }

    static WithSubtitleFallbackSession(err, playlistId) {
        playlistId := Trim(playlistId)
        if !IsObject(err) || playlistId = ""
            return err

        return Error(err.Message, err.What, "subtitle-fallback-session:" playlistId)
    }

    static SubtitleFallbackPlaylistIdFromError(err) {
        if !IsObject(err)
            return ""

        try extra := Trim(err.Extra)
        catch
            return ""
        if RegExMatch(extra, "^subtitle-fallback-session:(\d+)$", &match)
            return match[1]
        return ""
    }

    static WaitForSubtitleTrack(subtitlePath, previousTrackIds, waitMs := 900, expectedMedia := "",
        operationSession := "", subtitleOperationGeneration := -1) {
        if !IsObject(previousTrackIds)
            previousTrackIds := Map()

        if (subtitleOperationGeneration < 0)
            subtitleOperationGeneration := this.subtitleWaitGeneration
        deadline := A_TickCount + Max(200, waitMs)
        attempts := 0
        while (A_TickCount < deadline && attempts < this.subtitleAttachMaxPolls) {
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                return ""
            attempts += 1
            Sleep(45)
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                return ""

            after := this.CaptureSubtitleTrackSnapshot(this.subtitleTrackProbeTimeoutMs)
            if !after.ok
                continue
            if IsObject(expectedMedia) && !this.StatusXmlMatchesSnapshot(after.xmlText, expectedMedia)
                return ""

            trackId := this.NewSubtitleTrackId(after, previousTrackIds, subtitlePath)
            if (trackId != ""
                && (!IsObject(operationSession) || this.ProcessSessionIsCurrent(operationSession))
                && this.SelectSubtitleTrackAndVerify(
                    trackId,
                    this.subtitleTrackProbeTimeoutMs,
                    operationSession,
                    expectedMedia,
                    subtitlePath,
                    subtitleOperationGeneration
                ))
                return trackId
        }

        return ""
    }

    static WaitForConfiguredSubtitleTrack(subtitlePath, expectedMedia, waitMs := 900,
        operationSession := "", subtitleOperationGeneration := -1) {
        if (subtitleOperationGeneration < 0)
            subtitleOperationGeneration := this.subtitleWaitGeneration
        targetKey := this.SubtitleTrackKeyForPath(subtitlePath)
        if (targetKey = "" || !IsObject(expectedMedia))
            return ""

        deadline := A_TickCount + Max(200, waitMs)
        attempts := 0
        while (A_TickCount < deadline && attempts < this.subtitleAttachMaxPolls) {
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                return ""
            attempts += 1
            Sleep(45)
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
                return ""

            snapshot := this.CaptureSubtitleTrackSnapshot(this.subtitleTrackProbeTimeoutMs)
            if !snapshot.ok
                continue
            if !this.StatusXmlMatchesSnapshot(snapshot.xmlText, expectedMedia)
                return ""
            trackId := this.SubtitleTrackIdForKeyInDocument(snapshot.doc, targetKey)
            if (trackId != ""
                && this.SelectSubtitleTrackAndVerify(
                    trackId,
                    this.subtitleTrackProbeTimeoutMs,
                    operationSession,
                    expectedMedia,
                    subtitlePath,
                    subtitleOperationGeneration
                )) {
                return trackId
            }
        }
        return ""
    }

    static CapturePlaybackPositionSnapshot(xmlTimeoutMs := 4000) {
        snapshot := {
            mediaPath: "",
            mediaUri: "",
            mediaKey: "",
            playlistId: "",
            playbackSecond: -1.0,
            mediaLength: 0.0,
            playbackState: "",
            wasPlaying: false,
            capturedTick: A_TickCount
        }

        try {
            xmlText := this.TryGetVlcXml(this.statusUrl, xmlTimeoutMs)
            if (xmlText = "")
                return snapshot

            media := this.MediaInfoFromStatusXml(xmlText)
            if IsObject(media) {
                if media.HasOwnProp("path")
                    snapshot.mediaPath := media.path
                if media.HasOwnProp("uri")
                    snapshot.mediaUri := media.uri
                if media.HasOwnProp("playlistId")
                    snapshot.playlistId := media.playlistId
                snapshot.mediaKey := this.MediaIdentityKey(
                    snapshot.mediaPath != "" ? snapshot.mediaPath : snapshot.mediaUri
                )
            }

            status := this._ParseStatusFields(xmlText)
            snapshot.playbackSecond := this.PrecisePlaybackSecond(status)
            if status.Has("length")
                try snapshot.mediaLength := status["length"] + 0
            if RegExMatch(xmlText, "i)<state>\s*([^<]*?)\s*</state>", &stateMatch) {
                snapshot.playbackState := StrLower(Trim(stateMatch[1]))
                snapshot.wasPlaying := snapshot.playbackState = "playing"
            }
            snapshot.capturedTick := A_TickCount
        }

        return snapshot
    }

    static PlaybackTimelineSnapshotFromSession(currentMedia, status) {
        snapshot := {
            mediaPath: "",
            mediaUri: "",
            mediaKey: "",
            playlistId: "",
            playbackSecond: -1.0,
            mediaLength: 0.0,
            playbackState: "",
            wasPlaying: false,
            capturedTick: A_TickCount
        }
        if !IsObject(currentMedia) || !IsObject(status)
            return snapshot

        try snapshot.mediaPath := currentMedia.path
        try snapshot.mediaUri := currentMedia.uri
        try snapshot.playlistId := Trim(currentMedia.playlistId)
        snapshot.mediaKey := this.MediaIdentityKey(
            snapshot.mediaPath != "" ? snapshot.mediaPath : snapshot.mediaUri
        )
        snapshot.playbackSecond := this.PrecisePlaybackSecond(status)
        if status.Has("length")
            try snapshot.mediaLength := status["length"] + 0
        if status.Has("state") {
            snapshot.playbackState := StrLower(Trim(status["state"]))
            snapshot.wasPlaying := snapshot.playbackState = "playing"
        }
        return snapshot
    }

    static PlaybackTimelineSnapshotsMatch(expected, current, playingToleranceSeconds := 1.5,
        pausedToleranceSeconds := 0.3) {
        if !IsObject(expected) || !IsObject(current)
            return false

        expectedKey := expected.HasOwnProp("mediaKey") ? expected.mediaKey : ""
        currentKey := current.HasOwnProp("mediaKey") ? current.mediaKey : ""
        expectedPlaylistId := expected.HasOwnProp("playlistId") ? Trim(expected.playlistId) : ""
        currentPlaylistId := current.HasOwnProp("playlistId") ? Trim(current.playlistId) : ""
        if (expectedKey = "" || currentKey != expectedKey
            || expectedPlaylistId = "" || currentPlaylistId != expectedPlaylistId) {
            return false
        }

        expectedState := expected.HasOwnProp("playbackState") ? StrLower(Trim(expected.playbackState)) : ""
        currentState := current.HasOwnProp("playbackState") ? StrLower(Trim(current.playbackState)) : ""
        if ((expectedState != "playing" && expectedState != "paused") || currentState != expectedState)
            return false

        expectedSecond := expected.HasOwnProp("playbackSecond") ? expected.playbackSecond + 0 : -1
        currentSecond := current.HasOwnProp("playbackSecond") ? current.playbackSecond + 0 : -1
        if (expectedSecond < 0 || currentSecond < 0)
            return false

        expectedTick := expected.HasOwnProp("capturedTick") ? expected.capturedTick + 0 : A_TickCount
        currentTick := current.HasOwnProp("capturedTick") ? current.capturedTick + 0 : A_TickCount
        if (expectedState = "playing")
            expectedSecond += Max(0, (currentTick - expectedTick) / 1000)
        tolerance := expectedState = "playing" ? playingToleranceSeconds : pausedToleranceSeconds
        return Abs(currentSecond - expectedSecond) <= tolerance
    }

    static PlaybackTimelineSnapshotIsCurrent(snapshot, xmlTimeoutMs := 180,
        playingToleranceSeconds := 1.5, pausedToleranceSeconds := 0.3) {
        current := this.CapturePlaybackPositionSnapshot(xmlTimeoutMs)
        return this.PlaybackTimelineSnapshotsMatch(
            snapshot,
            current,
            playingToleranceSeconds,
            pausedToleranceSeconds
        )
    }

    static PlaybackPositionSnapshotAtTick(snapshot, tick := 0) {
        if !IsObject(snapshot)
            return ""
        if !tick
            tick := A_TickCount

        projected := {
            mediaPath: snapshot.HasOwnProp("mediaPath") ? snapshot.mediaPath : "",
            mediaUri: snapshot.HasOwnProp("mediaUri") ? snapshot.mediaUri : "",
            mediaKey: snapshot.HasOwnProp("mediaKey") ? snapshot.mediaKey : "",
            playlistId: snapshot.HasOwnProp("playlistId") ? Trim(snapshot.playlistId) : "",
            playbackSecond: snapshot.HasOwnProp("playbackSecond") ? snapshot.playbackSecond + 0 : -1.0,
            mediaLength: snapshot.HasOwnProp("mediaLength") ? snapshot.mediaLength + 0 : 0.0,
            playbackState: snapshot.HasOwnProp("playbackState")
                ? StrLower(Trim(snapshot.playbackState))
                : "",
            wasPlaying: snapshot.HasOwnProp("wasPlaying") && snapshot.wasPlaying,
            capturedTick: tick
        }
        sourceTick := snapshot.HasOwnProp("capturedTick") ? snapshot.capturedTick + 0 : tick
        if (projected.playbackState = "playing" && projected.playbackSecond >= 0)
            projected.playbackSecond += Max(0, (tick - sourceTick) / 1000)
        if (projected.mediaLength > 0 && projected.playbackSecond >= 0)
            projected.playbackSecond := Min(projected.playbackSecond, Max(0, projected.mediaLength - 0.01))
        return projected
    }

    static BeginSubtitleFallbackTimelineTransaction(original, operationSession,
        targetMediaPath := "", replacementStartsPaused := unset) {
        if !IsObject(original) || original.mediaKey = "" || original.playlistId = ""
            return 0
        if this.IsSubtitleFallbackTimelineActive()
            return 0

        if (targetMediaPath = "")
            targetMediaPath := original.mediaPath
        targetMediaKey := this.MediaIdentityKey(targetMediaPath)
        if (targetMediaKey = "")
            return 0
        if !IsSet(replacementStartsPaused)
            replacementStartsPaused := original.playbackState = "paused"

        this.subtitleFallbackTimelineToken += 1
        token := this.subtitleFallbackTimelineToken
        ; No global input hooks: user ownership comes from TypeMate hotkeys/dashboard
        ; cancels plus VLC status divergence against the expected restore trajectory.
        this.subtitleFallbackTimeline := {
            token: token,
            original: this.PlaybackPositionSnapshotAtTick(original, original.capturedTick),
            targetMediaPath: targetMediaPath,
            targetMediaUri: this.MediaInputMrl(targetMediaPath),
            targetMediaKey: targetMediaKey,
            replacementStartsPaused: !!replacementStartsPaused,
            operationSession: operationSession,
            phase: "predispatch",
            replacementPlaylistId: "",
            userOwned: false,
            queuedTimeline: "",
            queuedRevision: 0,
            lastAppliedRevision: 0,
            handoffPending: false,
            timelineRecoveryPending: false,
            lastReplacementTimeline: ""
        }
        return token
    }

    static SubtitleFallbackTimelineForToken(token := 0) {
        transaction := this.subtitleFallbackTimeline
        if (!IsObject(transaction)
            || (token && transaction.token != token)
            || !this.ProcessSessionIsCurrent(transaction.operationSession)) {
            return ""
        }
        return transaction
    }

    static IsSubtitleFallbackTimelineActive() {
        return IsObject(this.SubtitleFallbackTimelineForToken())
    }

    static SetSubtitleFallbackTimelinePhase(token, phase, replacementPlaylistId := "") {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return false
        transaction.phase := phase
        if (replacementPlaylistId != "")
            transaction.replacementPlaylistId := Trim(replacementPlaylistId)
        return true
    }

    static MarkSubtitleFallbackTimelineUserOwned(token := 0) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return false
        transaction.userOwned := true
        return true
    }

    static ObserveScopedVlcTimeline(token, observed := "") {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return false
        if !IsObject(observed) || observed.mediaKey = ""
            observed := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || !IsObject(observed) || observed.mediaKey = ""
            return false

        isReplacement := transaction.replacementPlaylistId != ""
            && observed.mediaKey = transaction.targetMediaKey
            && observed.playlistId = transaction.replacementPlaylistId
        if (isReplacement && IsObject(transaction.lastReplacementTimeline)) {
            previousState := transaction.lastReplacementTimeline.playbackState
            previousActive := transaction.lastReplacementTimeline.playbackSecond >= 0
                && (previousState = "playing" || previousState = "paused")
            observedActive := observed.playbackSecond >= 0
                && (observed.playbackState = "playing"
                    || observed.playbackState = "paused")
            expectedStartupState := transaction.replacementStartsPaused
                ? "paused"
                : transaction.original.playbackState
            if (!previousActive && observedActive
                && observed.playbackState != expectedStartupState) {
                return this.StageObservedSubtitleFallbackTimeline(token, observed)
            }
            if (previousActive
                && observed.playbackState != previousState
                && (observed.playbackState = "playing"
                    || observed.playbackState = "paused")
                && observed.playbackState != transaction.original.playbackState) {
                return this.StageObservedSubtitleFallbackTimeline(token, observed)
            }
        }
        if (isReplacement
            && !(IsObject(transaction.queuedTimeline)
                && transaction.lastAppliedRevision = transaction.queuedRevision)
            && this.ReplacementTimelineLooksOperationOwned(
                transaction.original,
                observed,
                transaction.lastReplacementTimeline,
                false,
                transaction.targetMediaKey
            )) {
            transaction.lastReplacementTimeline := observed
            return false
        }

        baseline := (isReplacement
            && IsObject(transaction.queuedTimeline)
            && transaction.lastAppliedRevision = transaction.queuedRevision)
            ? transaction.queuedTimeline
            : transaction.original
        expected := this.PlaybackPositionSnapshotAtTick(baseline, observed.capturedTick)
        if !IsObject(expected)
            return false
        expected.mediaPath := observed.mediaPath
        expected.mediaUri := observed.mediaUri
        expected.mediaKey := observed.mediaKey
        expected.playlistId := observed.playlistId
        if this.PlaybackTimelineSnapshotsMatch(expected, observed, 1.75, 0.4)
            return false
        return this.StageObservedSubtitleFallbackTimeline(token, observed)
    }

    static EndSubtitleFallbackTimelineTransaction(token) {
        transaction := this.subtitleFallbackTimeline
        if !IsObject(transaction) || transaction.token != token
            return false
        this.subtitleFallbackTimelineToken += 1
        this.subtitleFallbackTimeline := ""
        return true
    }

    static ReleaseSubtitleFallbackTimelineForUserControl() {
        ; CapsLock / dashboard owns the player now. Drop any logical fallback
        ; timeline so play/pause and scrub talk to VLC HTTP directly and pending
        ; TryQueuedSubtitleFallbackUserTimeline timers become no-ops.
        if !IsObject(this.subtitleFallbackTimeline)
            return false
        this.subtitleFallbackTimelineToken += 1
        this.subtitleFallbackTimeline := ""
        return true
    }

    static SubtitleFallbackLogicalTimeline(token := 0) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return ""

        baseline := IsObject(transaction.queuedTimeline)
            ? transaction.queuedTimeline
            : transaction.original
        logical := this.PlaybackPositionSnapshotAtTick(baseline)
        if !IsObject(logical)
            return ""
        if (transaction.replacementPlaylistId != "")
            logical.playlistId := transaction.replacementPlaylistId
        logical.fallbackToken := transaction.token
        logical.fallbackPhase := transaction.phase
        return logical
    }

    static QueueSubtitleFallbackUserTimeline(second, shouldPlay, token := 0) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || transaction.phase = "predispatch"
            return false
        try second := second + 0
        catch
            return false
        second := Max(0, second)
        length := transaction.original.mediaLength + 0
        if (length > 0)
            second := Min(second, Max(0, length - 0.01))

        transaction.userOwned := true
        transaction.queuedRevision += 1
        transaction.queuedTimeline := {
            mediaPath: transaction.original.mediaPath,
            mediaUri: transaction.original.mediaUri,
            mediaKey: transaction.original.mediaKey,
            playlistId: transaction.replacementPlaylistId,
            playbackSecond: second,
            mediaLength: length,
            playbackState: shouldPlay ? "playing" : "paused",
            wasPlaying: shouldPlay,
            capturedTick: A_TickCount
        }
        if (transaction.phase != "confirmed" || transaction.replacementPlaylistId = "")
            return true
        ; The user intent is durably staged before the first HTTP attempt. A timeout
        ; is therefore an unknown transport outcome, not a reason for the caller to
        ; report that the action was rejected; bounded retries verify the postcondition.
        appliedRevision := 0
        try appliedRevision := this.ApplyQueuedSubtitleFallbackUserTimeline(transaction.token)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if (IsObject(transaction) && transaction.timelineRecoveryPending) {
            activeToken := transaction.token
            if appliedRevision
                this.EndSubtitleFallbackTimelineTransaction(activeToken)
            else
                this.ScheduleQueuedSubtitleFallbackUserTimeline(activeToken)
        }
        return true
    }

    static ApplyQueuedSubtitleFallbackUserTimeline(token) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if (!IsObject(transaction) || !IsObject(transaction.queuedTimeline)
            || transaction.phase != "confirmed" || transaction.replacementPlaylistId = "") {
            return false
        }

        queuedRevision := transaction.queuedRevision
        ; A later scoped native VLC action supersedes the queued TypeMate intent.
        ; Settle and classify it before every destructive boundary.
        this.ObserveScopedVlcTimeline(token)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || transaction.queuedRevision != queuedRevision
            return false
        current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if (current.mediaKey != transaction.targetMediaKey
            || current.playlistId != transaction.replacementPlaylistId) {
            return false
        }
        desired := this.PlaybackPositionSnapshotAtTick(transaction.queuedTimeline)
        if !IsObject(desired) || desired.playbackSecond < 0
            return false
        desired.mediaPath := transaction.targetMediaPath
        desired.mediaUri := transaction.targetMediaUri
        desired.mediaKey := transaction.targetMediaKey
        desired.playlistId := transaction.replacementPlaylistId

        ; This is a user-owned handoff, not an automatic restore. Never hold
        ; Critical across status.xml / seek HTTP — CapsLock must stay preemptible.
        Critical "On"
        try {
            this.ObserveScopedVlcTimeline(token)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if (!IsObject(transaction) || transaction.queuedRevision != queuedRevision) {
                return false
            }
        } finally {
            Critical "Off"
        }
        if !this.CurrentMediaMatchesSnapshot(current, this.subtitleTrackProbeTimeoutMs)
            return false
        this.SeekAbsoluteSeconds(desired.playbackSecond)
        current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return false
        if (current.mediaKey != transaction.targetMediaKey
            || current.playlistId != transaction.replacementPlaylistId) {
            return false
        }
        Critical "On"
        try {
            this.ObserveScopedVlcTimeline(token)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if (!IsObject(transaction) || transaction.queuedRevision != queuedRevision) {
                return false
            }
        } finally {
            Critical "Off"
        }
        if !this.CurrentMediaMatchesSnapshot(current, this.subtitleTrackProbeTimeoutMs)
            return false
        this.SetPlaybackState(desired.wasPlaying)

        ; Both HTTP calls have ambiguous timeout semantics. Only an exact observed
        ; path/currentplid + projected T/state postcondition completes the handoff.
        Sleep(45)
        this.ObserveScopedVlcTimeline(token)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || transaction.queuedRevision != queuedRevision
            return false
        verified := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || transaction.queuedRevision != queuedRevision
            return false
        desired.playlistId := transaction.replacementPlaylistId
        if !this.PlaybackTimelineSnapshotsMatch(desired, verified, 1.5, 0.4)
            return false
        transaction.lastAppliedRevision := queuedRevision
        return queuedRevision
    }

    static ScheduleQueuedSubtitleFallbackUserTimeline(token) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if (!IsObject(transaction) || !IsObject(transaction.queuedTimeline)
            || transaction.replacementPlaylistId = "") {
            return false
        }
        if transaction.handoffPending
            return true
        transaction.handoffPending := true
        for delay in [80, 200, 450, 900, 1600, 2800]
            SetTimer(ObjBindMethod(this, "TryQueuedSubtitleFallbackUserTimeline", token, delay = 2800), -delay)
        return true
    }

    static TryQueuedSubtitleFallbackUserTimeline(token, finalAttempt := false, *) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return false
        appliedRevision := this.ApplyQueuedSubtitleFallbackUserTimeline(token)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if (appliedRevision && IsObject(transaction)
            && transaction.queuedRevision = appliedRevision) {
            Critical "On"
            try {
                transaction := this.SubtitleFallbackTimelineForToken(token)
                if (IsObject(transaction) && transaction.queuedRevision = appliedRevision)
                    this.EndSubtitleFallbackTimelineTransaction(token)
            } finally {
                Critical "Off"
            }
            return true
        }

        current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if (current.mediaKey != "" && (current.mediaKey != transaction.targetMediaKey
            || (transaction.replacementPlaylistId != ""
                && current.playlistId != ""
                && current.playlistId != transaction.replacementPlaylistId))) {
            ; A later exact media choice owns the player; never chase it with an old seek.
            this.EndSubtitleFallbackTimelineTransaction(token)
            return false
        }
        if finalAttempt {
            this.EndSubtitleFallbackTimelineTransaction(token)
            try TypeMateNotificationShow(
                "VLC: действие не применено",
                "VLC не подтвердил пользовательскую позицию после смены медиасессии.",
                "error",
                4200
            )
        }
        return false
    }

    static ObserveSubtitleFallbackNativeTimeline(token, currentMedia, status) {
        return this.ObserveScopedVlcTimeline(
            token,
            this.PlaybackTimelineSnapshotFromSession(currentMedia, status)
        )
    }

    static StageObservedSubtitleFallbackTimeline(token, observed) {
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction) || !IsObject(observed)
            return false
        isOriginal := observed.mediaKey = transaction.original.mediaKey
            && observed.playlistId = transaction.original.playlistId
        isReplacement := transaction.replacementPlaylistId != ""
            && observed.mediaKey = transaction.targetMediaKey
            && observed.playlistId = transaction.replacementPlaylistId
        if ((!isOriginal && !isReplacement)
            || observed.playbackSecond < 0
            || (observed.playbackState != "playing" && observed.playbackState != "paused")) {
            return false
        }
        transaction.queuedRevision += 1
        transaction.queuedTimeline := observed
        transaction.userOwned := true
        return true
    }

    static ReplacementTimelineMatchesManagedTarget(original, candidate, toleranceSeconds := 1.5,
        targetMediaKey := "") {
        if !IsObject(original) || !IsObject(candidate)
            return false
        expected := this.PlaybackPositionSnapshotAtTick(original, candidate.capturedTick)
        if !IsObject(expected)
            return false
        if (targetMediaKey != "")
            expected.mediaKey := targetMediaKey
        expected.playlistId := candidate.playlistId
        return (candidate.mediaKey = expected.mediaKey
            && candidate.playlistId != ""
            && candidate.playbackState = expected.playbackState
            && candidate.playbackSecond >= 0
            && Abs(candidate.playbackSecond - expected.playbackSecond) <= toleranceSeconds)
    }

    static ReplacementTimelineLooksOperationOwned(original, candidate, baseline := "",
        allowManagedPauseTransition := false, targetMediaKey := "") {
        if !IsObject(original) || !IsObject(candidate)
            return false
        if (targetMediaKey = "")
            targetMediaKey := original.mediaKey
        if (candidate.mediaKey != targetMediaKey || candidate.playlistId = "")
            return false

        candidateActive := candidate.playbackSecond >= 0
            && (candidate.playbackState = "playing" || candidate.playbackState = "paused")
        if !candidateActive {
            ; A just-created VLC item may report stopped/opening and no time while
            ; its input options are still initializing. It is provisional until an
            ; active sample exists. Returning to that state after an active baseline
            ; is instead an external transition and must never be overwritten.
            if IsObject(baseline) {
                baselineActive := baseline.playbackSecond >= 0
                    && (baseline.playbackState = "playing"
                        || baseline.playbackState = "paused")
                if baselineActive
                    return false
            }
            return true
        }

        expected := this.PlaybackPositionSnapshotAtTick(original, candidate.capturedTick)
        if !IsObject(expected) || expected.playbackSecond < 0
            return false
        atStartup := candidate.playbackSecond <= 0.75
        nearTarget := Abs(candidate.playbackSecond - expected.playbackSecond) <= 2.0
        if !atStartup && !nearTarget
            return false

        if IsObject(baseline) {
            baselineExpected := this.PlaybackPositionSnapshotAtTick(original, baseline.capturedTick)
            baselineNearTarget := IsObject(baselineExpected)
                && baseline.playbackSecond >= 0
                && Abs(baseline.playbackSecond - baselineExpected.playbackSecond) <= 2.0
            ; Once VLC reached the requested target, a jump back to zero is not a
            ; delayed start-time transition; it is an external seek.
            if (baselineNearTarget && expected.playbackSecond > 2 && atStartup)
                return false
            if (baselineNearTarget && candidate.playbackState != baseline.playbackState
                && !(allowManagedPauseTransition && candidate.playbackState = "paused")) {
                return false
            }
        }
        return true
    }

    static WaitForManagedReplacementTimeline(original, expectedPlaylistId, operationSession,
        subtitleOperationGeneration, fallbackTimelineToken, timeoutMs := 900,
        targetMediaKey := "", acceptManagedPauseAtTarget := false) {
        result := {
            snapshot: "",
            managed: false,
            provisional: false,
            userOwned: false,
            cancelled: false
        }
        if !IsObject(original) || original.mediaKey = "" || expectedPlaylistId = ""
            return result
        if (targetMediaKey = "")
            targetMediaKey := original.mediaKey

        deadline := A_TickCount + Max(250, timeoutMs)
        previousCandidate := ""
        while (A_TickCount < deadline) {
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession) {
                result.cancelled := true
                return result
            }

            candidate := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
            if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession) {
                result.cancelled := true
                return result
            }
            if (candidate.mediaKey != "" && candidate.mediaKey != targetMediaKey)
                return { snapshot: candidate, managed: false, provisional: false,
                    userOwned: true, cancelled: false }
            if (candidate.playlistId != "" && candidate.playlistId != expectedPlaylistId)
                return { snapshot: candidate, managed: false, provisional: false,
                    userOwned: true, cancelled: false }
            if (candidate.mediaKey = targetMediaKey && candidate.playlistId = expectedPlaylistId) {
                result.snapshot := candidate
                result.provisional := true
                if (IsObject(previousCandidate)
                    && !this.ReplacementTimelineLooksOperationOwned(
                        original,
                        candidate,
                        previousCandidate,
                        false,
                        targetMediaKey
                    )) {
                    result.userOwned := true
                    return result
                }
                if (candidate.playbackSecond >= 0
                    && (candidate.playbackState = "playing" || candidate.playbackState = "paused")) {
                    managedMatch := this.ReplacementTimelineMatchesManagedTarget(
                        original,
                        candidate,
                        1.5,
                        targetMediaKey
                    )
                    if (!managedMatch && acceptManagedPauseAtTarget
                        && original.playbackState = "playing"
                        && candidate.playbackState = "paused") {
                        expected := this.PlaybackPositionSnapshotAtTick(
                            original,
                            candidate.capturedTick
                        )
                        managedMatch := IsObject(expected)
                            && expected.playbackSecond >= 0
                            && Abs(candidate.playbackSecond - expected.playbackSecond) <= 1.5
                    }
                    if managedMatch {
                        result.managed := true
                        result.provisional := false
                    }
                }
                if this.ObserveScopedVlcTimeline(fallbackTimelineToken, candidate) {
                    result.userOwned := true
                }
                if result.managed || result.userOwned
                    return result
                previousCandidate := candidate
                transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                if IsObject(transaction)
                    transaction.lastReplacementTimeline := candidate
            }
            Sleep(45)
        }
        return result
    }

    static RestorePlaybackPositionSnapshot(snapshot, expectedPlaylistId := "", operationSession := "",
        expectedCurrentTimeline := "") {
        if !IsObject(snapshot)
            return false

        if IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession)
            return false

        expectedPlaylistId := Trim(expectedPlaylistId)
        if (expectedPlaylistId = "")
            return false

        playbackSecond := snapshot.HasOwnProp("playbackSecond") ? snapshot.playbackSecond + 0 : -1
        if (playbackSecond < 0)
            return false
        if snapshot.HasOwnProp("mediaLength") && snapshot.mediaLength > 0
            playbackSecond := Min(playbackSecond, Max(0, snapshot.mediaLength - 0.01))

        session := this.GetCurrentSessionSnapshot()
        if IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession)
            return false
        currentMedia := session.media
        currentKey := this.MediaIdentityKey(currentMedia.path != "" ? currentMedia.path : currentMedia.uri)
        currentPlaylistId := Trim(currentMedia.playlistId)
        statusPlaylistId := session.status.Has("currentplid") ? Trim(session.status["currentplid"]) : ""
        ; A known mismatch means the user moved elsewhere. Empty metadata is only a
        ; short VLC readiness gap; the exact-id scheduled seek will keep checking.
        if (currentKey != "" && currentKey != snapshot.mediaKey)
            return false
        if ((currentPlaylistId != "" && currentPlaylistId != expectedPlaylistId)
            || (statusPlaylistId != "" && statusPlaylistId != expectedPlaylistId)) {
            return false
        }
        currentTimeline := this.PlaybackTimelineSnapshotFromSession(currentMedia, session.status)
        if (IsObject(expectedCurrentTimeline)
            && !this.PlaybackTimelineSnapshotsMatch(
                expectedCurrentTimeline,
                currentTimeline,
                1.5,
                0.3
            )) {
            return false
        }

        wasPlaying := snapshot.HasOwnProp("wasPlaying") && snapshot.wasPlaying
        if (currentKey = snapshot.mediaKey
            && currentPlaylistId = expectedPlaylistId
            && statusPlaylistId = expectedPlaylistId) {
            currentSecond := this.PrecisePlaybackSecond(session.status)
            if (currentSecond >= 0
                && Abs(currentSecond - playbackSecond) <= this.playbackRestoreToleranceSeconds) {
                if IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession)
                    return false
                return this.SetPlaybackState(wasPlaying, session.status)
            }
        }

        mediaPath := snapshot.HasOwnProp("mediaPath") ? snapshot.mediaPath : ""
        if (mediaPath != "" && FileExist(mediaPath))
            return this.ScheduleSeekToSecond(
                mediaPath,
                playbackSecond,
                true,
                wasPlaying,
                expectedPlaylistId,
                operationSession,
                currentTimeline
            )

        return false
    }

    static OpenMedia(mediaPath, startSeconds := -1, keepPausedUntilSeeked := false, resumeAfterSeek := false,
        sourcePrecondition := "", operationGuard := "") {
        if (mediaPath = "" || !FileExist(mediaPath))
            throw Error("Медиафайл не найден.")

        operationSession := this.CaptureProcessSession()
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        if !this.OperationGuardIsCurrent(operationGuard)
            throw Error("VLC: операция переключения отменена.")

        this.InvalidateMediaCache()
        previousSession := this.GetCurrentSessionSnapshot()
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        if !this.OperationGuardIsCurrent(operationGuard)
            throw Error("VLC: операция переключения отменена.")
        previousMedia := previousSession.media
        previousPlaylistId := IsObject(previousMedia) ? Trim(previousMedia.playlistId) : ""
        previousMediaKey := IsObject(previousMedia)
            ? this.MediaIdentityKey(previousMedia.path != "" ? previousMedia.path : previousMedia.uri)
            : ""
        if !IsObject(sourcePrecondition)
            sourcePrecondition := this.PlaybackTimelineSnapshotFromSession(
                previousMedia,
                previousSession.status
            )
        if (!IsObject(sourcePrecondition)
            || sourcePrecondition.mediaKey = ""
            || sourcePrecondition.mediaKey != previousMediaKey
            || sourcePrecondition.playlistId != previousPlaylistId
            || sourcePrecondition.playbackSecond < 0
            || (sourcePrecondition.playbackState != "playing"
                && sourcePrecondition.playbackState != "paused")) {
            throw Error("VLC: нет достоверной позиции для смены медиа.")
        }
        if !this.PlaybackTimelineSnapshotIsCurrent(
            sourcePrecondition,
            this.subtitleTrackProbeTimeoutMs
        ) {
            throw Error("VLC: пользователь изменил позицию или состояние воспроизведения.")
        }
        previousSnapshot := (previousMediaKey != "" && previousPlaylistId != "")
            ? { mediaKey: previousMediaKey, playlistId: previousPlaylistId }
            : ""

        this.InvalidateMediaCache()
        if IsObject(previousSnapshot)
            && !this.CurrentMediaMatchesSnapshot(previousSnapshot, this.subtitleTrackProbeTimeoutMs) {
            throw Error("VLC сменил медиафайл.")
        }
        if !this.OperationGuardIsCurrent(operationGuard)
            throw Error("VLC: операция переключения отменена.")
        if !this.PlaybackTimelineSnapshotIsCurrent(
            sourcePrecondition,
            this.subtitleTrackProbeTimeoutMs
        ) {
            throw Error("VLC: пользователь изменил позицию или состояние воспроизведения.")
        }
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        if !this.OperationGuardIsCurrent(operationGuard)
            throw Error("VLC: операция переключения отменена.")
        ; Project playing time at the last pre-dispatch boundary. Both the target
        ; timestamp and paused startup are input options of the same in_play request,
        ; so VLC never exposes a replacement that starts at zero and runs freely.
        dispatchTimeline := this.PlaybackPositionSnapshotAtTick(sourcePrecondition)
        startSeconds := dispatchTimeline.playbackSecond
        resumeAfterSeek := dispatchTimeline.playbackState = "playing"
        command := "in_play&input=" this.UrlEncode(this.MediaInputMrl(mediaPath))
        if (startSeconds > 0.01)
            command .= "&option=" this.UrlEncode("start-time=" this.FormatNumber(startSeconds))
        if keepPausedUntilSeeked || !resumeAfterSeek
            command .= "&option=" this.UrlEncode("start-paused")
        else
            command .= "&option=" this.UrlEncode("no-start-paused")

        timelineToken := this.BeginSubtitleFallbackTimelineTransaction(
            sourcePrecondition,
            operationSession,
            mediaPath,
            keepPausedUntilSeeked || sourcePrecondition.playbackState = "paused"
        )
        if !timelineToken
            throw Error("VLC: не удалось защитить таймлайн переключения.")

        openedMedia := ""
        finalizeResult := ""
        operationError := ""
        subtitleOperationGeneration := this.subtitleWaitGeneration
        try {
            dispatchAccepted := false
            Critical "On"
            try {
                if !this.OperationGuardIsCurrent(operationGuard)
                    throw Error("VLC: операция переключения отменена.")
                this.SetSubtitleFallbackTimelinePhase(timelineToken, "dispatching")
                dispatchAccepted := this.SendCommand(command, 350, true)
                this.SetSubtitleFallbackTimelinePhase(timelineToken, "awaiting")
            } finally {
                Critical "Off"
            }

            ; A timeout is an unknown outcome. Observe exact path + a genuinely new
            ; currentplid before deciding whether VLC accepted the request.
            openedMedia := this.WaitForExactMedia(
                mediaPath,
                previousPlaylistId,
                2800,
                operationSession,
                timelineToken
            )
            if !IsObject(openedMedia)
                throw Error(dispatchAccepted
                    ? "VLC не подтвердил новую медиасессию."
                    : "VLC HTTP недоступен.")
            if (openedMedia.playlistId = "" || openedMedia.playlistId = previousPlaylistId)
                throw Error("VLC не подтвердил новую медиасессию.")

            this.SetSubtitleFallbackTimelinePhase(
                timelineToken,
                "confirmed",
                openedMedia.playlistId
            )
            try this.ApplyQueuedSubtitleFallbackUserTimeline(timelineToken)
            readiness := this.WaitForManagedReplacementTimeline(
                sourcePrecondition,
                openedMedia.playlistId,
                operationSession,
                subtitleOperationGeneration,
                timelineToken,
                1200,
                this.MediaIdentityKey(mediaPath),
                keepPausedUntilSeeked
            )
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if (readiness.cancelled
                && (!IsObject(transaction) || !transaction.userOwned)) {
                throw Error("VLC: операция переключения отменена.")
            }
            if (IsObject(readiness.snapshot)
                && (readiness.snapshot.mediaKey != this.MediaIdentityKey(mediaPath)
                    || readiness.snapshot.playlistId != openedMedia.playlistId)) {
                throw Error("VLC сменил медиафайл.")
            }

            finalizeResult := this.FinalizeOpenMediaTimelineTransaction(
                timelineToken,
                sourcePrecondition,
                mediaPath,
                openedMedia.playlistId,
                operationSession,
                keepPausedUntilSeeked,
                resumeAfterSeek
            )
            if !finalizeResult.ok
                throw Error("VLC не сохранил позицию воспроизведения.")
        } catch as err {
            operationError := err
        } finally {
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if IsObject(transaction) {
                current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
                if (current.mediaKey = transaction.targetMediaKey
                    && current.playlistId != ""
                    && current.playlistId != previousPlaylistId) {
                    this.SetSubtitleFallbackTimelinePhase(
                        timelineToken,
                        "confirmed",
                        current.playlistId
                    )
                    try finalizeResult := this.FinalizeOpenMediaTimelineTransaction(
                        timelineToken,
                        sourcePrecondition,
                        mediaPath,
                        current.playlistId,
                        operationSession,
                        keepPausedUntilSeeked,
                        resumeAfterSeek
                    )
                    if !IsObject(openedMedia)
                        openedMedia := {
                            path: mediaPath,
                            uri: this.MediaInputMrl(mediaPath),
                            name: "",
                            playlistId: current.playlistId
                        }
                } else if (current.mediaKey = transaction.original.mediaKey
                    && current.playlistId = transaction.original.playlistId
                    && transaction.userOwned
                    && IsObject(transaction.queuedTimeline)) {
                    ; Definitive no-switch outcome: replay a TypeMate action against
                    ; the still-current source item instead of dropping it.
                    transaction.targetMediaPath := transaction.original.mediaPath
                    transaction.targetMediaUri := transaction.original.mediaUri
                    transaction.targetMediaKey := transaction.original.mediaKey
                    this.SetSubtitleFallbackTimelinePhase(
                        timelineToken,
                        "confirmed",
                        transaction.original.playlistId
                    )
                    applied := false
                    try applied := this.ApplyQueuedSubtitleFallbackUserTimeline(timelineToken)
                    if !applied
                        try this.ScheduleQueuedSubtitleFallbackUserTimeline(timelineToken)
                } else {
                    this.EndSubtitleFallbackTimelineTransaction(timelineToken)
                }
            }
        }

        if IsObject(operationError)
            throw operationError
        if !IsObject(openedMedia) || !IsObject(finalizeResult) || !finalizeResult.ok
            throw Error("VLC не подтвердил новую медиасессию.")
        if !this.ProcessSessionIsCurrent(operationSession)
            throw Error("Сессия VLC сменилась.")
        if !this.OperationGuardIsCurrent(operationGuard)
            throw Error("VLC: операция переключения отменена.")

        openedMedia.timelineUserOwned := finalizeResult.userOwned
        openedMedia.timeline := finalizeResult.timeline
        return openedMedia
    }

    static FinalizeOpenMediaTimelineTransaction(token, sourceTimeline, mediaPath,
        expectedPlaylistId, operationSession, keepPausedUntilSeeked, resumeAfterSeek) {
        result := { ok: false, userOwned: false, timeline: "" }
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return result

        current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if (current.mediaKey != transaction.targetMediaKey
            || current.playlistId != expectedPlaylistId) {
            this.EndSubtitleFallbackTimelineTransaction(token)
            return result
        }
        this.ObserveScopedVlcTimeline(token, current)
        transaction := this.SubtitleFallbackTimelineForToken(token)
        if !IsObject(transaction)
            return result

        if transaction.userOwned {
            result.userOwned := true
            result.timeline := this.SubtitleFallbackLogicalTimeline(token)
            applied := !IsObject(transaction.queuedTimeline)
            if !applied
                try applied := this.ApplyQueuedSubtitleFallbackUserTimeline(token)
            if applied {
                this.EndSubtitleFallbackTimelineTransaction(token)
                result.ok := true
                return result
            }
            result.ok := this.ScheduleQueuedSubtitleFallbackUserTimeline(token)
            return result
        }

        desired := this.PlaybackPositionSnapshotAtTick(sourceTimeline)
        desired.mediaPath := mediaPath
        desired.mediaUri := this.MediaInputMrl(mediaPath)
        desired.mediaKey := transaction.targetMediaKey
        desired.playlistId := expectedPlaylistId
        result.timeline := desired
        if this.PlaybackTimelineSnapshotsMatch(desired, current, 1.5, 0.4) {
            this.EndSubtitleFallbackTimelineTransaction(token)
            result.ok := true
            return result
        }

        if (keepPausedUntilSeeked && desired.wasPlaying
            && current.playbackState = "paused"
            && current.playbackSecond >= 0
            && Abs(current.playbackSecond - desired.playbackSecond) <= 1.5) {
            this.ObserveScopedVlcTimeline(token)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if IsObject(transaction) && !transaction.userOwned
                this.SetPlaybackState(true)
            Sleep(40)
            verified := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if (IsObject(transaction) && !transaction.userOwned
                && this.PlaybackTimelineSnapshotsMatch(desired, verified, 1.6, 0.4)) {
                this.EndSubtitleFallbackTimelineTransaction(token)
                result.ok := true
                result.timeline := desired
                return result
            }
            current := verified
        }

        if (keepPausedUntilSeeked && current.playbackState = "playing") {
            this.ObserveScopedVlcTimeline(token)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if IsObject(transaction) && !transaction.userOwned
                this.SendCommand("pl_forcepause", 180, true)
            current := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
            this.ObserveScopedVlcTimeline(token, current)
            transaction := this.SubtitleFallbackTimelineForToken(token)
            if IsObject(transaction) && transaction.userOwned
                return this.FinalizeOpenMediaTimelineTransaction(
                    token,
                    sourceTimeline,
                    mediaPath,
                    expectedPlaylistId,
                    operationSession,
                    keepPausedUntilSeeked,
                    resumeAfterSeek
                )
        }

        desired := this.PlaybackPositionSnapshotAtTick(sourceTimeline)
        desired.mediaPath := mediaPath
        desired.mediaUri := this.MediaInputMrl(mediaPath)
        desired.mediaKey := transaction.targetMediaKey
        desired.playlistId := expectedPlaylistId
        activeCurrent := current.playbackSecond >= 0
            && (current.playbackState = "playing" || current.playbackState = "paused")
        expectedCurrent := activeCurrent ? current : ""
        scheduled := this.ScheduleSeekToSecond(
            mediaPath,
            desired.playbackSecond,
            keepPausedUntilSeeked,
            desired.wasPlaying,
            expectedPlaylistId,
            operationSession,
            expectedCurrent,
            token
        )
        if scheduled {
            result.ok := true
            return result
        }
        this.EndSubtitleFallbackTimelineTransaction(token)

        ; A native mutation racing the schedule precondition wins. It is a successful
        ; handoff even though TypeMate deliberately declined to restore the old target.
        fresh := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if (fresh.mediaKey = desired.mediaKey && fresh.playlistId = expectedPlaylistId
            && !this.PlaybackTimelineSnapshotsMatch(expectedCurrent, fresh, 1.5, 0.4)) {
            result.ok := true
            result.userOwned := true
            result.timeline := fresh
        }
        return result
    }

    static MediaInputMrl(mediaPath) {
        path := Trim(mediaPath)
        if (path = "")
            return ""

        normalized := StrReplace(path, "\", "/")
        if RegExMatch(normalized, "i)^[a-z]:/")
            return "file:///" normalized
        if (SubStr(normalized, 1, 2) = "//")
            return "file:" normalized
        return path
    }

    static MediaIdentityKey(value) {
        raw := Trim(value)
        if (raw = "")
            return ""

        filePath := this.FilePathFromValue(raw)
        if (filePath != "")
            return "path:" AppUtil.PathKey(filePath)

        return "uri:" StrLower(raw)
    }

    static CurrentMediaMatchesSnapshot(snapshot, xmlTimeoutMs := 180) {
        if !IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey") || snapshot.mediaKey = ""
            return false

        xmlText := this.TryGetVlcXml(this.statusUrl, xmlTimeoutMs)
        return xmlText != "" && this.StatusXmlMatchesSnapshot(xmlText, snapshot)
    }

    static StatusXmlMatchesSnapshot(xmlText, snapshot) {
        if (xmlText = "" || !IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey"))
            return false

        media := this.MediaInfoFromStatusXml(xmlText)
        currentKey := this.MediaIdentityKey(media.path != "" ? media.path : media.uri)
        if (currentKey = "" || currentKey != snapshot.mediaKey)
            return false

        expectedPlaylistId := snapshot.HasOwnProp("playlistId") ? Trim(snapshot.playlistId) : ""
        return expectedPlaylistId != "" && media.playlistId = expectedPlaylistId
    }

    static WaitForExactMedia(mediaPath, previousPlaylistId := "", timeoutMs := 1200,
        operationSession := "", fallbackTimelineToken := 0) {
        targetKey := this.MediaIdentityKey(mediaPath)
        if (targetKey = "")
            return ""

        deadline := A_TickCount + Max(200, timeoutMs)
        while (A_TickCount < deadline) {
            if (IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession))
                return ""
            Sleep(60)
            if (IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession))
                return ""
            this.InvalidateMediaCache()
            xmlText := this.TryGetVlcXml(this.statusUrl, this.subtitleTrackProbeTimeoutMs)
            if (xmlText = "")
                continue

            media := this.MediaInfoFromStatusXml(xmlText)
            currentKey := this.MediaIdentityKey(media.path != "" ? media.path : media.uri)
            if fallbackTimelineToken {
                transaction := this.SubtitleFallbackTimelineForToken(fallbackTimelineToken)
                if (IsObject(transaction)
                    && currentKey = transaction.original.mediaKey
                    && media.playlistId = transaction.original.playlistId) {
                    this.ObserveSubtitleFallbackNativeTimeline(
                        fallbackTimelineToken,
                        media,
                        this._ParseStatusFields(xmlText)
                    )
                }
            }
            if (currentKey != targetKey)
                continue
            if (media.playlistId = "" || media.playlistId = previousPlaylistId) {
                continue
            }
            if (IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession))
                return ""

            return media
        }

        return ""
    }

    static BeginSubtitleFallback(snapshot, subtitlePath) {
        if !IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey") || snapshot.mediaKey = ""
            return ""
        if !snapshot.HasOwnProp("mediaPath") || snapshot.mediaPath = "" || !FileExist(snapshot.mediaPath)
            return ""

        playlistId := snapshot.HasOwnProp("playlistId") ? Trim(snapshot.playlistId) : ""
        if (playlistId = "")
            return ""

        playbackState := snapshot.HasOwnProp("playbackState") ? StrLower(Trim(snapshot.playbackState)) : ""
        playbackSecond := snapshot.HasOwnProp("playbackSecond") ? snapshot.playbackSecond + 0 : -1
        ; A destructive reopen can faithfully restore only active playback states.
        ; Never turn stopped/opening/buffering media into a paused replacement item.
        if ((playbackState != "playing" && playbackState != "paused") || playbackSecond < 0)
            return ""

        subtitleRevision := JobManager.SubtitleFileRevision(subtitlePath)
        if (subtitleRevision = "")
            return ""
        ; A confirmed reopen consumes the budget for this media/content revision,
        ; even though VLC assigned the replacement a different playlist id.
        fallbackKey := snapshot.mediaKey "|" AppUtil.PathKey(subtitlePath) "|" subtitleRevision
        now := A_TickCount
        if (fallbackKey = this.lastSubtitleFallbackKey
            && now - this.lastSubtitleFallbackTick < this.subtitleFallbackCooldownMs) {
            return ""
        }

        this.subtitleFallbackReservationToken += 1
        this.lastSubtitleFallbackKey := fallbackKey
        this.lastSubtitleFallbackTick := now
        return {
            key: fallbackKey,
            token: this.subtitleFallbackReservationToken
        }
    }

    static RollbackSubtitleFallback(reservation) {
        if (!IsObject(reservation)
            || !reservation.HasOwnProp("key")
            || !reservation.HasOwnProp("token")) {
            return false
        }
        if (reservation.token != this.subtitleFallbackReservationToken
            || reservation.key != this.lastSubtitleFallbackKey) {
            return false
        }

        ; Do not let an older yielding request clear a newer reservation.
        this.subtitleFallbackReservationToken += 1
        this.lastSubtitleFallbackKey := ""
        this.lastSubtitleFallbackTick := 0
        return true
    }

    static RememberSubtitleSessionTrack(snapshot, subtitlePath, trackId, subtitleRevision := "") {
        if (!IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey") || snapshot.mediaKey = ""
            || subtitlePath = "" || trackId = "" || subtitleRevision = "") {
            return false
        }

        this.subtitleSessionMediaKey := snapshot.mediaKey
        this.subtitleSessionPlaylistId := snapshot.HasOwnProp("playlistId") ? snapshot.playlistId : ""
        this.subtitleSessionPathKey := AppUtil.PathKey(subtitlePath)
        this.subtitleSessionTrackId := trackId ""
        this.subtitleSessionRevision := subtitleRevision
        return true
    }

    static ReusableSubtitleSessionTrack(snapshot, subtitlePath, subtitleRevision := "") {
        if (!IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey")
            || snapshot.mediaKey = "" || snapshot.mediaKey != this.subtitleSessionMediaKey) {
            return ""
        }
        if (AppUtil.PathKey(subtitlePath) != this.subtitleSessionPathKey)
            return ""
        if (subtitleRevision = "" || subtitleRevision != this.subtitleSessionRevision)
            return ""

        playlistId := snapshot.HasOwnProp("playlistId") ? snapshot.playlistId : ""
        if (this.subtitleSessionPlaylistId != ""
            && (playlistId = "" || playlistId != this.subtitleSessionPlaylistId)) {
            return ""
        }

        trackId := this.subtitleSessionTrackId
        if (trackId = "")
            return ""

        ; Track ids are process-local and can be recycled. Verify both the id and
        ; the content-addressed subtitle identity before reusing a cached session.
        observedTrackId := this.SubtitleTrackIdForPath(
            subtitlePath,
            this.subtitleTrackProbeTimeoutMs
        )
        return observedTrackId = trackId ? trackId : ""
    }

    static SubtitleSessionHasDifferentRevision(snapshot, subtitlePath, subtitleRevision) {
        if (!IsObject(snapshot) || !snapshot.HasOwnProp("mediaKey") || snapshot.mediaKey = ""
            || snapshot.mediaKey != this.subtitleSessionMediaKey) {
            return false
        }
        if (AppUtil.PathKey(subtitlePath) != this.subtitleSessionPathKey)
            return false

        playlistId := snapshot.HasOwnProp("playlistId") ? snapshot.playlistId : ""
        if (this.subtitleSessionPlaylistId != "" && playlistId != this.subtitleSessionPlaylistId)
            return false

        return this.subtitleSessionRevision != ""
            && subtitleRevision != ""
            && subtitleRevision != this.subtitleSessionRevision
    }

    static IsUnobservedSubtitleAttachError(err) {
        try return err.Extra = "subtitle-attach-not-observed"
        return false
    }

    static WaitForMediaFileReady(mediaPath, timeoutMs := 45000) {
        if (mediaPath = "")
            return false

        deadline := A_TickCount + Max(1000, timeoutMs)
        lastSize := -1
        stableSince := 0

        while (A_TickCount < deadline) {
            if !FileExist(mediaPath) {
                lastSize := -1
                stableSince := 0
                Sleep(250)
                continue
            }

            try size := FileGetSize(mediaPath)
            catch {
                size := -1
            }

            if (size > 0 && size = lastSize) {
                if (stableSince = 0)
                    stableSince := A_TickCount
                if (A_TickCount - stableSince >= 500)
                    return true
            } else {
                stableSince := 0
                lastSize := size
            }
            Sleep(250)
        }

        return false
    }

    static seekScheduleToken := 0
    static seekPendingToken := 0
    static seekPendingMediaKey := ""
    static seekPendingPlaylistId := ""
    static seekPendingUntil := 0
    static seekPendingTimelineToken := 0

    static CancelScheduledSeek(userOwnsTimeline := false) {
        ; Timeline ownership outranks an in-flight subtitle transaction. In-place
        ; polling stops immediately, and a destructive fallback cannot race this T.
        ; Never re-apply a queued logical timeline after a delay: that fights CapsLock
        ; play/pause and scrub by jumping VLC back ~1s later.
        timelineToken := this.seekPendingTimelineToken
        if userOwnsTimeline
            this.MarkSubtitleFallbackTimelineUserOwned()
        this.AbortSubtitleWait()
        this.seekScheduleToken += 1
        this.ClearScheduledSeekPending()
        if timelineToken
            this.EndSubtitleFallbackTimelineTransaction(timelineToken)
        return true
    }

    static ClearScheduledSeekPending(token := 0) {
        if token && token != this.seekPendingToken
            return false

        this.seekPendingToken := 0
        this.seekPendingMediaKey := ""
        this.seekPendingPlaylistId := ""
        this.seekPendingUntil := 0
        this.seekPendingTimelineToken := 0
        return true
    }

    static RetireScheduledSeek(token) {
        if (token != this.seekScheduleToken)
            return false

        timelineToken := this.seekPendingTimelineToken
        this.seekScheduleToken += 1
        this.ClearScheduledSeekPending(token)
        if timelineToken {
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if IsObject(transaction) && transaction.userOwned {
                applied := !IsObject(transaction.queuedTimeline)
                if !applied
                    try applied := this.ApplyQueuedSubtitleFallbackUserTimeline(timelineToken)
                if applied
                    this.EndSubtitleFallbackTimelineTransaction(timelineToken)
                else
                    this.ScheduleQueuedSubtitleFallbackUserTimeline(timelineToken)
            } else {
                this.EndSubtitleFallbackTimelineTransaction(timelineToken)
            }
        }
        return true
    }

    static IsScheduledSeekPendingFor(mediaPath, playlistId) {
        token := this.seekPendingToken
        if !token
            return false
        if (token != this.seekScheduleToken) {
            this.ClearScheduledSeekPending(token)
            return false
        }
        if (this.seekPendingUntil && A_TickCount >= this.seekPendingUntil) {
            this.RetireScheduledSeek(token)
            return false
        }

        mediaKey := AppUtil.PathKey(mediaPath)
        playlistId := Trim(playlistId)
        return mediaKey != ""
            && playlistId != ""
            && mediaKey = this.seekPendingMediaKey
            && playlistId = this.seekPendingPlaylistId
    }

    static SecondsFromEnd(duration, minutesText) {
        minutes := StrReplace(Trim(minutesText), ",", ".")
        if !RegExMatch(minutes, "^\d{1,7}(?:\.\d{1,4})?$")
            return ""
        offset := Round((minutes + 0) * 60)
        return offset > 0 && offset <= duration ? Floor(duration - offset) : ""
    }

    static FormatTimecode(seconds, includeStart := false) {
        try seconds := Round(seconds + 0)
        catch
            return ""
        if (seconds < (includeStart ? 0 : 2))
            return ""

        hh := Floor(seconds / 3600)
        mm := Floor(Mod(seconds, 3600) / 60)
        ss := Mod(seconds, 60)
        return Format("({:02}:{:02}:{:02})", hh, mm, ss)
    }

    static ScheduleSeekToSecond(mediaPath, seconds, keepPausedUntilSeeked := false, resumeAfterSeek := false,
        expectedPlaylistId := "", operationSession := "", expectedCurrentTimeline := "",
        timelineToken := 0) {
        try seconds := seconds + 0
        catch
            return false
        if (seconds < 0)
            return false

        targetPathKey := AppUtil.PathKey(mediaPath)
        if (targetPathKey = "")
            return false

        if !IsObject(operationSession)
            operationSession := this.CaptureProcessSession()
        if !this.ProcessSessionIsCurrent(operationSession)
            return false
        if timelineToken {
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if !IsObject(transaction)
                return false
        }

        ; Capture the exact live item and its user-visible state before allocating a
        ; new generation. A hotkey/new schedule that interrupts this HTTP boundary
        ; invalidates the guard and wins.
        scheduleGuardToken := this.seekScheduleToken
        this.InvalidateMediaCache()
        ; Recovery is allowed to probe through a short cooldown. If VLC is still
        ; unavailable after TypeMate has already force-paused a confirmed replacement
        ; item, arm exact-id retries rather than abandoning it in that state.
        baselineSession := this.GetCurrentSessionSnapshot(true)
        if (scheduleGuardToken != this.seekScheduleToken
            || !this.ProcessSessionIsCurrent(operationSession)) {
            return false
        }

        baselineMedia := baselineSession.media
        baselineStatus := baselineSession.status
        statusPlaylistId := baselineStatus.Has("currentplid") ? Trim(baselineStatus["currentplid"]) : ""
        expectedPlaylistId := Trim(expectedPlaylistId)
        exactObservedIdentity := (baselineMedia.path != ""
            && AppUtil.PathKey(baselineMedia.path) = targetPathKey
            && baselineMedia.playlistId != ""
            && statusPlaylistId != ""
            && baselineMedia.playlistId = statusPlaylistId
            && (expectedPlaylistId = "" || baselineMedia.playlistId = expectedPlaylistId))
        knownIdentityMismatch := (baselineMedia.path != ""
                && AppUtil.PathKey(baselineMedia.path) != targetPathKey)
            || (expectedPlaylistId != "" && baselineMedia.playlistId != ""
                && baselineMedia.playlistId != expectedPlaylistId)
            || (expectedPlaylistId != "" && statusPlaylistId != ""
                && statusPlaylistId != expectedPlaylistId)
            || (baselineMedia.playlistId != "" && statusPlaylistId != ""
                && baselineMedia.playlistId != statusPlaylistId)
        if knownIdentityMismatch
            return false
        if exactObservedIdentity {
            expectedPlaylistId := baselineMedia.playlistId
        } else if (!keepPausedUntilSeeked || expectedPlaylistId = "") {
            return false
        }

        baselineSecond := this.PrecisePlaybackSecond(baselineStatus)
        baselineState := baselineStatus.Has("state") ? StrLower(Trim(baselineStatus["state"])) : ""
        baselineReady := baselineSecond >= 0
            && (baselineState = "playing" || baselineState = "paused")
        if !baselineReady {
            if !keepPausedUntilSeeked
                return false
            baselineSecond := -1
            baselineState := "paused"
        }
        ; Every keep-paused caller pauses before scheduling. Observing playback here
        ; therefore means the user already resumed and owns the timeline.
        if keepPausedUntilSeeked && baselineState != "paused"
            return false
        baselineTimeline := this.PlaybackTimelineSnapshotFromSession(baselineMedia, baselineStatus)
        if (IsObject(expectedCurrentTimeline)
            && !this.PlaybackTimelineSnapshotsMatch(
                expectedCurrentTimeline,
                baselineTimeline,
                1.5,
                0.3
            )) {
            return false
        }

        ; Once exact timeline recovery is armed, any older subtitle transaction must
        ; stop before it can reserve or reopen this playlist item.
        this.AbortSubtitleWait()
        this.seekScheduleToken += 1
        token := this.seekScheduleToken
        this.seekPendingToken := token
        this.seekPendingMediaKey := targetPathKey
        this.seekPendingPlaylistId := expectedPlaylistId
        this.seekPendingUntil := A_TickCount + 22000
        this.seekPendingTimelineToken := timelineToken
        if timelineToken {
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if IsObject(transaction)
                transaction.timelineRecoveryPending := true
        }
        restorePlaybackState := keepPausedUntilSeeked
        resumeAfterSuccess := resumeAfterSeek && keepPausedUntilSeeked
        scheduledTick := A_TickCount

        for delay in [400, 1000, 2000, 3500, 5500, 8000, 12000, 18000]
            SetTimer(ObjBindMethod(this, "TryScheduledSeek", token, mediaPath, seconds, expectedPlaylistId,
                operationSession, restorePlaybackState, resumeAfterSuccess, baselineSecond,
                baselineState, baselineReady, scheduledTick), -delay)
        SetTimer(ObjBindMethod(this, "ExpireScheduledSeek", token), -22500)

        return true
    }

    static ExpireScheduledSeek(token, *) {
        if (token != this.seekScheduleToken || token != this.seekPendingToken)
            return false
        if (this.seekPendingUntil && A_TickCount < this.seekPendingUntil) {
            SetTimer(ObjBindMethod(this, "ExpireScheduledSeek", token),
                -(this.seekPendingUntil - A_TickCount + 50))
            return false
        }
        return this.RetireScheduledSeek(token)
    }

    static ScheduledSeekTimelineWasSuperseded(scheduleToken, timelineToken,
        mediaPath, expectedPlaylistId) {
        if !timelineToken
            return false
        if (scheduleToken != this.seekScheduleToken)
            return true

        probe := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        this.ObserveScopedVlcTimeline(timelineToken, probe)
        if (scheduleToken != this.seekScheduleToken)
            return true
        transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
        if !IsObject(transaction)
            return true
        if transaction.userOwned {
            this.RetireScheduledSeek(scheduleToken)
            return true
        }

        ; Re-read after the settled input probe. A native playlist selection must
        ; retire the old generation before another seek/state command can run.
        exact := this.CapturePlaybackPositionSnapshot(this.subtitleTrackProbeTimeoutMs)
        if (exact.mediaPath = ""
            || AppUtil.PathKey(exact.mediaPath) != AppUtil.PathKey(mediaPath)
            || exact.playlistId != expectedPlaylistId) {
            this.RetireScheduledSeek(scheduleToken)
            return true
        }
        this.ObserveScopedVlcTimeline(timelineToken, exact)
        transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
        if (!IsObject(transaction) || transaction.userOwned) {
            this.RetireScheduledSeek(scheduleToken)
            return true
        }
        return scheduleToken != this.seekScheduleToken
    }

    static TryScheduledSeek(token, mediaPath, targetSeconds, expectedPlaylistId, operationSession,
        restorePlaybackState, resumeAfterSuccess, baselineSecond, baselineState,
        baselineReady, scheduledTick, *) {
        if (token != this.seekScheduleToken)
            return false
        if !this.ProcessSessionIsCurrent(operationSession) {
            this.RetireScheduledSeek(token)
            return false
        }
        if !ProcessExist("vlc.exe") {
            this.RetireScheduledSeek(token)
            return false
        }
        if (expectedPlaylistId = "") {
            this.RetireScheduledSeek(token)
            return false
        }

        targetPathKey := AppUtil.PathKey(mediaPath)
        if (targetPathKey = "") {
            this.RetireScheduledSeek(token)
            return false
        }

        this.InvalidateMediaCache()
        session := this.GetCurrentSessionSnapshot()
        if (token != this.seekScheduleToken)
            return false
        if !this.ProcessSessionIsCurrent(operationSession) {
            this.RetireScheduledSeek(token)
            return false
        }
        media := session.media
        if (media.path = "")
            return false
        if (AppUtil.PathKey(media.path) != targetPathKey) {
            this.RetireScheduledSeek(token)
            return false
        }
        if (media.playlistId != expectedPlaylistId) {
            ; An empty id can be a short-lived VLC metadata gap. A different known id
            ; means the user reopened the same path, so all old seek timers must stop.
            if (media.playlistId != "")
                this.RetireScheduledSeek(token)
            return false
        }

        status := session.status
        statusPlaylistId := status.Has("currentplid") ? Trim(status["currentplid"]) : ""
        if (statusPlaylistId = "" || statusPlaylistId != expectedPlaylistId) {
            if (statusPlaylistId != "")
                this.RetireScheduledSeek(token)
            return false
        }

        currentSeconds := this.PrecisePlaybackSecond(status)
        currentState := status.Has("state") ? StrLower(Trim(status["state"])) : ""
        if (currentSeconds < 0 || (currentState != "playing" && currentState != "paused"))
            return false

        length := status.Has("length") ? status["length"] + 0 : 0
        if (length <= 0)
            return false

        timelineToken := this.seekPendingTimelineToken
        if timelineToken {
            observedTimeline := this.PlaybackTimelineSnapshotFromSession(media, status)
            this.ObserveScopedVlcTimeline(timelineToken, observedTimeline)
            transaction := this.SubtitleFallbackTimelineForToken(timelineToken)
            if IsObject(transaction) && transaction.userOwned {
                this.RetireScheduledSeek(token)
                return false
            }
            if (token != this.seekScheduleToken)
                return false
            ; ObserveScopedVlcTimeline deliberately re-samples after input settle.
            ; Refresh the values used below so no stale pre-click status can mutate.
            if timelineToken {
                session := this.GetCurrentSessionSnapshot()
                media := session.media
                status := session.status
                if (media.path = "" || AppUtil.PathKey(media.path) != targetPathKey
                    || media.playlistId != expectedPlaylistId)
                    return false
                currentSeconds := this.PrecisePlaybackSecond(status)
                currentState := status.Has("state") ? StrLower(Trim(status["state"])) : ""
                length := status.Has("length") ? status["length"] + 0 : 0
                if (currentSeconds < 0 || length <= 0
                    || (currentState != "playing" && currentState != "paused"))
                    return false
            }
        }

        targetSeconds := Min(Max(0, targetSeconds + 0), Max(0, length - 0.01))
        if Abs(currentSeconds - targetSeconds) <= this.playbackRestoreToleranceSeconds {
            if (baselineReady && currentState != baselineState) {
                ; The requested position settled, but the user changed play/pause.
                ; Keep their state and retire without another command.
                this.RetireScheduledSeek(token)
                return true
            }
            if restorePlaybackState {
                if this.ScheduledSeekTimelineWasSuperseded(
                    token,
                    timelineToken,
                    mediaPath,
                    expectedPlaylistId
                )
                    return false
                if (token != this.seekScheduleToken)
                    return false
                if !this.ProcessSessionIsCurrent(operationSession) {
                    this.RetireScheduledSeek(token)
                    return false
                }
                stateRestored := this.SetPlaybackState(resumeAfterSuccess, status)
                if (token != this.seekScheduleToken)
                    return false
                if !this.ProcessSessionIsCurrent(operationSession) {
                    this.RetireScheduledSeek(token)
                    return false
                }
                if this.ScheduledSeekTimelineWasSuperseded(
                    token,
                    timelineToken,
                    mediaPath,
                    expectedPlaylistId
                )
                    return false
                if !stateRestored {
                    return false
                }
            }
            if this.ScheduledSeekTimelineWasSuperseded(
                token,
                timelineToken,
                mediaPath,
                expectedPlaylistId
            )
                return false
            this.RetireScheduledSeek(token)
            return true
        }

        ; Exact path/currentplid cannot reveal a native seek or play/pause within the
        ; same item. Compare with the state captured when the schedule was created;
        ; any discontinuity retires this generation before its first mutation.
        elapsedSeconds := Max(0, (A_TickCount - scheduledTick) / 1000)
        if !baselineReady {
            ; A stopped/opening exact replacement naturally becomes active before
            ; the deferred restore can run. Startup or the requested target are both
            ; operation-owned; an arbitrary first active position is not.
            userChangedTimeline := currentSeconds > 0.75
                && Abs(currentSeconds - targetSeconds) > 1.5
        } else {
            userChangedTimeline := currentState != baselineState
        }
        if (baselineReady && !userChangedTimeline && baselineSecond >= 0
            && baselineState = "playing") {
            expectedSecond := baselineSecond + elapsedSeconds
            userChangedTimeline := Abs(currentSeconds - expectedSecond) > 1.5
        } else if (baselineReady && !userChangedTimeline && baselineSecond >= 0
            && baselineState = "paused") {
            userChangedTimeline := Abs(currentSeconds - baselineSecond) > 0.25
        }
        if userChangedTimeline {
            this.RetireScheduledSeek(token)
            return false
        }

        if (token != this.seekScheduleToken)
            return false
        if !this.ProcessSessionIsCurrent(operationSession) {
            this.RetireScheduledSeek(token)
            return false
        }

        if this.ScheduledSeekTimelineWasSuperseded(
            token,
            timelineToken,
            mediaPath,
            expectedPlaylistId
        )
            return false
        secondsSeeked := this.SeekAbsoluteSeconds(targetSeconds)
        if (token != this.seekScheduleToken)
            return false
        if !this.ProcessSessionIsCurrent(operationSession) {
            this.RetireScheduledSeek(token)
            return false
        }
        if this.ScheduledSeekTimelineWasSuperseded(
            token,
            timelineToken,
            mediaPath,
            expectedPlaylistId
        )
            return false
        positionSeeked := length > 0 ? this.SeekAbsolutePosition(targetSeconds / length) : false
        if (token != this.seekScheduleToken)
            return false
        if !this.ProcessSessionIsCurrent(operationSession) {
            this.RetireScheduledSeek(token)
            return false
        }
        if this.ScheduledSeekTimelineWasSuperseded(
            token,
            timelineToken,
            mediaPath,
            expectedPlaylistId
        )
            return false

        ; A timeout is ambiguous: VLC may still apply the command. Keep the exact
        ; replacement paused and let the next bound callback observe the target or
        ; retry. Resuming here would expose the wrong timeline and retire recovery.
        if (!secondsSeeked && !positionSeeked)
            return false

        stateRestored := true
        if (restorePlaybackState && resumeAfterSuccess) {
            ; Restore immediately and retire this generation. Verification timers
            ; must never overwrite a later native VLC seek/play/pause action.
            ; Bypass a cooldown set by a failed seek so the transaction still gets
            ; one immediate best-effort chance to restore the captured playing state.
            if this.ScheduledSeekTimelineWasSuperseded(
                token,
                timelineToken,
                mediaPath,
                expectedPlaylistId
            )
                return false
            stateRestored := this.SendCommand("pl_forceresume", 150, true)
            if (token != this.seekScheduleToken)
                return false
            if !this.ProcessSessionIsCurrent(operationSession) {
                this.RetireScheduledSeek(token)
                return false
            }
            if this.ScheduledSeekTimelineWasSuperseded(
                token,
                timelineToken,
                mediaPath,
                expectedPlaylistId
            )
                return false
            if !stateRestored
                return false
        }

        if this.ScheduledSeekTimelineWasSuperseded(
            token,
            timelineToken,
            mediaPath,
            expectedPlaylistId
        )
            return false
        this.RetireScheduledSeek(token)
        return (secondsSeeked || positionSeeked) && stateRestored
    }

    static SelectSubtitleTrack(trackId, verifyExists := true, operationSession := "") {
        if (trackId = "")
            return false
        if IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession)
            return false
        if verifyExists && !this.SubtitleTrackExists(trackId)
            return false
        if IsObject(operationSession) && !this.ProcessSessionIsCurrent(operationSession)
            return false

        ; One short command is enough; a second round-trip freezes hotkeys for no gain.
        return this.SendCommand("subtitle_track&val=" trackId, 120)
    }

    static SelectSubtitleTrackAndVerify(trackId, xmlTimeoutMs := 180, operationSession := "",
        expectedMedia := "", expectedSubtitlePath := "", subtitleOperationGeneration := -1) {
        if (subtitleOperationGeneration < 0)
            subtitleOperationGeneration := this.subtitleWaitGeneration
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            return false
        before := this.CaptureSubtitleTrackSnapshot(xmlTimeoutMs)
        if !before.ok
            return false
        if IsObject(expectedMedia) && !this.StatusXmlMatchesSnapshot(before.xmlText, expectedMedia)
            return false
        if (expectedSubtitlePath != "") {
            expectedKey := this.SubtitleTrackKeyForPath(expectedSubtitlePath)
            if (expectedKey = ""
                || this.SubtitleTrackIdForKeyInDocument(before.doc, expectedKey) != trackId "") {
                return false
            }
        }
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            return false
        if !this.SelectSubtitleTrack(trackId, false, operationSession)
            return false

        Sleep(35)
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            return false
        snapshot := this.CaptureSubtitleTrackSnapshot(xmlTimeoutMs)
        if !this.SubtitleOperationIsCurrent(subtitleOperationGeneration, operationSession)
            return false
        if !snapshot.ok
            return false
        if IsObject(expectedMedia) && !this.StatusXmlMatchesSnapshot(snapshot.xmlText, expectedMedia)
            return false
        if !snapshot.ids.Has(trackId "")
            return false
        if (expectedSubtitlePath != "") {
            expectedKey := this.SubtitleTrackKeyForPath(expectedSubtitlePath)
            if (expectedKey = ""
                || this.SubtitleTrackIdForKeyInDocument(snapshot.doc, expectedKey) != trackId "") {
                return false
            }
        }

        ; Stock VLC 3.0 status.xml does not expose spu-es. Some builds do; when
        ; present, require it to acknowledge the exact track we requested.
        return snapshot.selectedId = "" || snapshot.selectedId = trackId ""
    }

    static SubtitleTrackIdForPath(subtitlePath, xmlTimeoutMs := 4000) {
        key := this.SubtitleTrackKeyForPath(subtitlePath)
        if (key = "")
            return ""

        try {
            doc := this._LoadXml(this._GetVlcXml(this.statusUrl, xmlTimeoutMs))
            return this.SubtitleTrackIdForKeyInDocument(doc, key)
        }

        return ""
    }

    static SubtitleTrackIdForKeyInDocument(doc, key) {
        bestTrackId := -1
        for category in doc.selectNodes("//information/category") {
            trackId := this.TrackIdFromCategory(category)
            if (trackId = "" || !this.IsSubtitleCategory(category))
                continue

            if this.SubtitleCategoryMatchesKey(category, key) {
                trackId := trackId + 0
                if (trackId > bestTrackId)
                    bestTrackId := trackId
            }
        }

        return bestTrackId >= 0 ? bestTrackId "" : ""
    }

    static SubtitleTrackKeyForPath(subtitlePath) {
        SplitPath(subtitlePath, &fileName, , , &nameNoExt)
        if (nameNoExt = "")
            return ""

        ; Current sidecars use typemate-<content-hash>-<size>; keep accepting
        ; the former numeric-only revision while existing sessions age out.
        if RegExMatch(nameNoExt, "i)(typemate-[0-9a-f]+(?:-\d+)?)", &match)
            return StrLower(match[1])

        ; A generic stem is not a safe identity (for example, embedded tracks often
        ; expose only the media stem). Require the complete filename when no TypeMate
        ; content revision is available.
        return StrLower(fileName)
    }

    static SubtitlePathHasContentAddressedIdentity(subtitlePath) {
        SplitPath(subtitlePath, , , , &nameNoExt)
        return RegExMatch(nameNoExt, "i)\.typemate-[0-9a-f]+-\d+$") != 0
    }

    static SubtitleCategoryMatchesKey(category, key) {
        key := StrLower(Trim(key))
        if (key = "")
            return false

        for info in category.selectNodes("info") {
            if InStr(StrLower(Trim(info.text)), key)
                return true
        }

        return false
    }

    static CaptureSubtitleTrackSnapshot(xmlTimeoutMs := 180) {
        snapshot := {
            ok: false,
            ids: Map(),
            selectedId: "",
            xmlText: "",
            doc: ""
        }

        try {
            snapshot.xmlText := this._GetVlcXml(this.statusUrl, xmlTimeoutMs)
            snapshot.doc := this._LoadXml(snapshot.xmlText)
            for category in snapshot.doc.selectNodes("//information/category") {
                trackId := this.TrackIdFromCategory(category)
                if (trackId != "" && this.IsSubtitleCategory(category))
                    snapshot.ids[trackId ""] := true
            }
            snapshot.selectedId := this.SelectedSubtitleTrackIdFromDocument(snapshot.doc)
            snapshot.ok := true
        }

        return snapshot
    }

    static NewSubtitleTrackId(afterSnapshot, previousTrackIds, subtitlePath) {
        if !IsObject(afterSnapshot) || !afterSnapshot.ok || !IsObject(previousTrackIds)
            return ""

        targetKey := this.SubtitleTrackKeyForPath(subtitlePath)
        if (targetKey != "") {
            pathTrackId := this.SubtitleTrackIdForKeyInDocument(afterSnapshot.doc, targetKey)
            if (pathTrackId != "" && !previousTrackIds.Has(pathTrackId))
                return pathTrackId
        }

        newTrackIds := []
        for trackId in afterSnapshot.ids {
            if !previousTrackIds.Has(trackId)
                newTrackIds.Push(trackId)
        }

        ; A single addsubtitle command must create exactly one new candidate.
        ; Multiple candidates are ambiguous and must never collapse to "latest".
        return newTrackIds.Length = 1 ? newTrackIds[1] : ""
    }

    static SelectedSubtitleTrackIdFromDocument(doc) {
        try {
            node := doc.selectSingleNode("//spu-es | //spues | //subtitletrack")
            if node && RegExMatch(Trim(node.text), "^-?\d+$")
                return Trim(node.text)

            for info in doc.selectNodes("//*[@name]") {
                name := StrLower(Trim(info.getAttribute("name")))
                if (name = "spu-es" || name = "spues" || name = "subtitle_track")
                    && RegExMatch(Trim(info.text), "^-?\d+$") {
                    return Trim(info.text)
                }
            }
        }

        return ""
    }

    static SubtitleTrackExists(trackId, xmlTimeoutMs := 4000) {
        trackId := Trim(trackId)
        if (trackId = "")
            return false

        try {
            doc := this._LoadXml(this._GetVlcXml(this.statusUrl, xmlTimeoutMs))
            for category in doc.selectNodes("//information/category") {
                categoryTrackId := this.TrackIdFromCategory(category)
                if (categoryTrackId = trackId && this.IsSubtitleCategory(category))
                    return true
            }
        }

        return false
    }

    static PlayPauseWithBackstep(backstepSeconds := unset) {
        if !IsSet(backstepSeconds)
            backstepSeconds := this.pauseBackstepSeconds

        this.BeginUserControlSession(400)
        logical := this.SubtitleFallbackLogicalTimeline()
        if IsObject(logical) && logical.fallbackPhase != "predispatch" {
            switch logical.playbackState {
                case "playing":
                    targetSecond := Max(0, logical.playbackSecond - Max(0, backstepSeconds))
                    this.RememberPlaybackState("paused")
                    return this.QueueSubtitleFallbackUserTimeline(
                        targetSecond,
                        false,
                        logical.fallbackToken
                    )
                case "paused":
                    this.RememberPlaybackState("playing")
                    return this.QueueSubtitleFallbackUserTimeline(
                        logical.playbackSecond,
                        true,
                        logical.fallbackToken
                    )
            }
        }

        state := this.LivePlaybackStateForControl()
        if (state = "") {
            if !this.SendControlCommand("pl_pause", 40)
                throw Error("VLC HTTP недоступен.")
            this.lastKnownPlaybackState := ""
            this.lastKnownPlaybackStateTick := 0
            return
        }

        switch state {
            case "playing":
                if !this.EnsureControlPlaybackState(false)
                    throw Error("VLC HTTP недоступен.")
                if (backstepSeconds > 0) {
                    paused := this.ProbeStatusForControl(45)
                    duration := paused.Get("length", 0) + 0
                    if (duration > 0 && paused.Has("position")) {
                        position := this.Clamp(paused["position"] - backstepSeconds / duration, 0, 1)
                        this.SendControlCommand("seek&val=" this.FormatNumber(position * 100) "%25", 40)
                    } else {
                        stepSeconds := Max(1, Integer(Round(backstepSeconds)))
                        this.SendControlCommand("seek&val=-" stepSeconds, 40)
                    }
                }
            case "paused":
                if !this.EnsureControlPlaybackState(true)
                    throw Error("VLC HTTP недоступен.")
            default:
                if !this.SendControlCommand("pl_pause", 40)
                    throw Error("VLC HTTP недоступен.")
                this.lastKnownPlaybackState := ""
                this.lastKnownPlaybackStateTick := 0
        }
    }

    static ForceResume(userAction := false) {
        if userAction {
            logical := this.SubtitleFallbackLogicalTimeline()
            if IsObject(logical) && logical.fallbackPhase != "predispatch" {
                return this.QueueSubtitleFallbackUserTimeline(
                    logical.playbackSecond,
                    true,
                    logical.fallbackToken
                )
            }
        }
        return this.SendCommand("pl_forceresume", 150)
    }

    static SetPlaybackState(shouldPlay, status := unset) {
        if !IsSet(status)
            status := this.GetStatus()

        state := ""
        if IsObject(status) && status.Has("state")
            state := StrLower(Trim(status["state"]))
        desiredState := shouldPlay ? "playing" : "paused"
        if (state = desiredState)
            return true

        return shouldPlay
            ? this.ForceResume()
            : this.SendCommand("pl_forcepause", 150)
    }

    static GetSeekSnapshot() {
        this.MarkControlBusy()
        try {
            logical := this.SubtitleFallbackLogicalTimeline()
            if IsObject(logical) && logical.fallbackPhase != "predispatch" {
                length := logical.mediaLength + 0
                position := length > 0
                    ? this.Clamp(logical.playbackSecond / length, 0, 1)
                    : 0
                return {
                    length: length,
                    position: position,
                    canSeekByPosition: length > 0,
                    canUseHttp: true,
                    error: ""
                }
            }

            status := this.GetStatus()
            if (status.Count = 0)
                return {
                    length: 0,
                    position: 0,
                    canSeekByPosition: false,
                    canUseHttp: false,
                    error: "VLC HTTP недоступен."
                }

            length := status.Has("length") ? status["length"] + 0 : 0
            position := status.Has("position") ? status["position"] + 0 : 0

            return {
                length: length,
                position: position,
                canSeekByPosition: length > 0,
                canUseHttp: true,
                error: ""
            }
        } catch as err {
            return {
                length: 0,
                position: 0,
                canSeekByPosition: false,
                canUseHttp: false,
                error: err.Message
            }
        }
    }

    static JumpVeryShort(forward) {
        return this.SendStatusCommand(forward ? "key&val=jump%2Bextrashort" : "key&val=jump-extrashort", 100)
    }

    static SeekRelativeSeconds(seconds, status := unset) {
        if !IsSet(status)
            status := this.GetStatus()

        length := status.Has("length") ? status["length"] + 0 : 0
        if (length <= 0)
            return false

        position := status.Has("position") ? status["position"] + 0 : 0
        targetPosition := this.Clamp(position + (seconds / length), 0, 1)
        this.SeekAbsolutePosition(targetPosition)
        return true
    }

    static SeekAbsolutePosition(position, userAction := false) {
        position := this.Clamp(position, 0, 1)
        if userAction {
            logical := this.SubtitleFallbackLogicalTimeline()
            if IsObject(logical) && logical.fallbackPhase != "predispatch"
                return this.QueueSubtitleFallbackUserTimeline(
                    logical.mediaLength * position,
                    logical.wasPlaying,
                    logical.fallbackToken
                )
        }
        return this.SendCommand("seek&val=" . this.FormatNumber(position * 100) . "%25", 80)
    }

    static SeekAbsoluteSeconds(seconds, userAction := false) {
        try seconds := seconds + 0
        catch
            seconds := 0
        if (seconds < 0)
            seconds := 0
        ; VLC HTTP absolute seek rejects fractional values (e.g. 1108.9 → bogus time / EOF).
        seconds := Integer(Floor(seconds))
        if userAction {
            logical := this.SubtitleFallbackLogicalTimeline()
            if IsObject(logical) && logical.fallbackPhase != "predispatch"
                return this.QueueSubtitleFallbackUserTimeline(
                    seconds,
                    logical.wasPlaying,
                    logical.fallbackToken
                )
        }
        return this.SendCommand("seek&val=" seconds, 150)
    }

    static PrecisePlaybackSecond(status) {
        if !IsObject(status)
            return -1

        length := status.Has("length") ? status["length"] + 0 : 0
        position := status.Has("position") ? status["position"] + 0 : -1
        if (length > 0 && position >= 0)
            return length * this.Clamp(position, 0, 1)

        return status.Has("time") ? status["time"] + 0 : -1
    }

    static GetCurrentFileName() {
        media := this.GetCurrentMediaInfo()
        return media.name
    }

    static EmptyMediaInfo() {
        return {
            name: "",
            path: "",
            uri: "",
            fileName: "",
            playlistId: ""
        }
    }

    static GetCurrentSessionSnapshot(allowDuringCooldown := false) {
        snapshot := {
            media: this.EmptyMediaInfo(),
            status: Map()
        }
        if !allowDuringCooldown && this.IsHttpCoolingDown() {
            if IsObject(this.cachedMediaInfo)
                snapshot.media := this.cachedMediaInfo
            return snapshot
        }

        try {
            xmlText := this.TryGetVlcXml(this.statusUrl, 100)
            if (xmlText = "")
                return snapshot

            snapshot.status := this._ParseStatusFields(xmlText)
            snapshot.media := this.MediaInfoFromStatusXml(xmlText)
        } catch {
        }

        return snapshot
    }

    static GetCurrentMediaInfo() {
        if this.IsHttpCoolingDown() {
            if IsObject(this.cachedMediaInfo)
                return this.cachedMediaInfo
            return this.EmptyMediaInfo()
        }

        if this.HasRecentMediaInfo() {
            return this.cachedMediaInfo
        }

        media := this.EmptyMediaInfo()

        try {
            xmlText := this.TryGetVlcXml(this.statusUrl, 100)
            if (xmlText = "")
                return media

            media := this.MediaInfoFromStatusXml(xmlText)
        } catch {
        }

        return media
    }

    static HasRecentMediaInfo() {
        return IsObject(this.cachedMediaInfo) && this.cachedMediaInfoKey != ""
            && (A_TickCount - this.cachedMediaInfoTick) <= this.mediaInfoCacheTtlMs
    }

    static MediaInfoFromStatusXml(xmlText) {
        try {
            doc := this._LoadXml(xmlText)
            return this.MediaInfoFromStatusDocument(doc)
        } catch {
            return this.EmptyMediaInfo()
        }
    }

    static MediaInfoFromStatusDocument(doc) {
        media := this.EmptyMediaInfo()

        try {
            node := doc.selectSingleNode("//currentplid")
            if node && node.text
                media.playlistId := Trim(node.text)

            filename := this.MetaInfo(doc, "filename")
            if (filename != "") {
                media.fileName := this.FileNameFromValue(filename)
                if (media.fileName = "")
                    media.fileName := Trim(filename)
                media.name := this.MediaNameNoExt(filename)
                media.path := this.FilePathFromValue(filename)
            }

            uri := this.FirstMetaInfo(doc, ["uri", "url", "location", "filenameurl"])
            if (uri = "" && media.path = "")
                uri := this.PlaylistItemUri(media.playlistId)

            if (uri != "") {
                media.uri := uri
                uriPath := this.FilePathFromValue(uri)
                if (uriPath != "")
                    media.path := uriPath
            }

            if (media.name = "" && media.path != "")
                media.name := this.MediaNameNoExt(media.path)
            if (media.fileName = "" && media.path != "") {
                SplitPath(media.path, &fileName)
                media.fileName := fileName
            }

            this.CacheMediaInfo(media)
        } catch {
        }

        return media
    }

    static CacheMediaInfo(media) {
        if !IsObject(media)
            return false

        key := media.playlistId != "" ? media.playlistId : (media.path != "" ? media.path : media.fileName)
        this.cachedMediaInfo := media
        this.cachedMediaInfoKey := key
        this.cachedMediaInfoTick := A_TickCount
        return true
    }

    static InvalidateMediaCache() {
        this.cachedMediaInfo := ""
        this.cachedMediaInfoKey := ""
        this.cachedMediaInfoTick := 0
        this.lastScrubLength := 0.0
        this.lastScrubPosition := 0.0
        this.lastScrubTick := 0
        return true
    }

    static GetCurrentTime() {
        try {
            logical := this.SubtitleFallbackLogicalTimeline()
            if IsObject(logical) && logical.fallbackPhase != "predispatch"
                return logical.playbackSecond
            ; Hotkey insert must not trip HTTP cooldown if status.xml is slow.
            status := this.ProbeStatusForControl(45)
            return this.PrecisePlaybackSecond(status)
        } catch {
        }
        return -1
    }

    static MoveAndResize(hwnd) {
        this.MoveAndResizeForReference(hwnd, hwnd)
    }

    static FindMainWindow(preferredHwnd := 0) {
        preferredHwnd := this.RootWindow(preferredHwnd)
        bestHwnd := 0
        bestArea := 0

        try {
            seen := Map()
            for hwnd in WinGetList("ahk_exe vlc.exe") {
                hwnd := this.RootWindow(hwnd)
                if !hwnd || seen.Has(hwnd)
                    continue

                seen[hwnd] := true
                if !this.IsUsableWindow(hwnd)
                    continue

                area := this.WindowArea(hwnd)
                if (hwnd = preferredHwnd)
                    area += 1

                if (area > bestArea) {
                    bestArea := area
                    bestHwnd := hwnd
                }
            }
        }

        if bestHwnd
            return bestHwnd

        if preferredHwnd && WinExist("ahk_id " preferredHwnd)
            return preferredHwnd

        return this.RootWindow(WinExist("ahk_exe vlc.exe"))
    }

    static MoveAndResizeForReference(hwnd, referenceHwnd := 0, allowRestore := true, allowActiveMove := false) {
        hwnd := this.RootWindow(hwnd)
        referenceHwnd := this.RootWindow(referenceHwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return

        this.ApplyWindowDefaults(hwnd)

        if WinActive("ahk_id " hwnd) && !allowActiveMove
            return

        if this.IsMinimizedOrMaximized(hwnd) {
            if !allowRestore
                return

            this.RestoreNoActivate(hwnd)
        }

        if !referenceHwnd || !WinExist("ahk_id " referenceHwnd)
            referenceHwnd := hwnd

        bounds := this.TargetWindowBounds(referenceHwnd)
        flags := 0x4 | 0x10 | 0x40 ; NOZORDER | NOACTIVATE | SHOWWINDOW
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", bounds.x
            , "Int", bounds.y
            , "Int", bounds.width
            , "Int", bounds.height
            , "UInt", flags)
    }

    static FocusLayout(hwnd) {
        hwnd := this.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        this.ApplyWindowDefaults(hwnd)
        this.RestoreNoActivate(hwnd)
        try DllCall("ShowWindow", "Ptr", hwnd, "Int", 4) ; SW_SHOWNOACTIVATE

        bounds := this.TargetWindowBounds(hwnd)
        try WinSetAlwaysOnTop(1, "ahk_id " hwnd)
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", -1 ; HWND_TOPMOST
            , "Int", bounds.x
            , "Int", bounds.y
            , "Int", bounds.width
            , "Int", bounds.height
            , "UInt", 0x10 | 0x40) ; NOACTIVATE | SHOWWINDOW

        return true
    }

    static MinimizeFocusLayout(hwnd) {
        hwnd := this.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        wasTopmost := this.IsAlwaysOnTop(hwnd)
        this.ClearAlwaysOnTop(hwnd)
        try DllCall("ShowWindow", "Ptr", hwnd, "Int", 7) ; SW_SHOWMINNOACTIVE
        if AppUtil.SafeWinGetMinMax(hwnd) = -1
            return true
        if wasTopmost
            try WinSetAlwaysOnTop(1, "ahk_id " hwnd)
        return false
    }

    static OverlapsEditor(hwnd, editorHwnd) {
        if !this.IsUsableWindow(hwnd) || !this.IsAlwaysOnTop(hwnd) || AppUtil.SafeWinGetMinMax(hwnd) = -1
            return false

        try {
            WinGetPos(&vlcX, &vlcY, &vlcWidth, &vlcHeight, "ahk_id " hwnd)
            WinGetPos(&editorX, &editorY, &editorWidth, &editorHeight, "ahk_id " editorHwnd)
        } catch {
            return false
        }
        centerX := editorX + editorWidth / 2
        centerY := editorY + editorHeight / 2
        vlcBottom := vlcY + vlcHeight
        return vlcX < centerX && centerX < vlcX + vlcWidth
            && vlcY < centerY && centerY < vlcBottom && vlcBottom < editorY + editorHeight
    }

    static IsFocusLayout(hwnd) {
        hwnd := this.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try {
            if WinGetMinMax("ahk_id " hwnd) != 0
                return false
        } catch {
            return false
        }

        if !this.IsAlwaysOnTop(hwnd)
            return false

        try {
            if this.MonitorForWindow(hwnd) != WindowBounds.PrimaryMonitor()
                return false
        } catch {
            return false
        }

        return this.WindowMatchesBounds(hwnd, this.TargetWindowBounds(hwnd), 8)
    }

    static WindowMatchesBounds(hwnd, bounds, tolerance := 8) {
        try WinGetPos(&x, &y, &width, &height, "ahk_id " hwnd)
        catch
            return false

        return Abs(x - bounds.x) <= tolerance
            && Abs(y - bounds.y) <= tolerance
            && Abs(width - bounds.width) <= tolerance
            && Abs(height - bounds.height) <= tolerance
    }

    static IsAlwaysOnTop(hwnd) {
        try return (WinGetExStyle("ahk_id " hwnd) & 0x8) != 0 ; WS_EX_TOPMOST
        return false
    }

    static ClearAlwaysOnTop(hwnd) {
        hwnd := this.RootWindow(hwnd)
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try WinSetAlwaysOnTop(0, "ahk_id " hwnd)
        try DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", -2 ; HWND_NOTOPMOST
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "Int", 0
            , "UInt", 0x1 | 0x2 | 0x10) ; NOSIZE | NOMOVE | NOACTIVATE
        return true
    }

    static TargetWindowBounds(referenceHwnd := 0) {
        bounds := this.PrimaryWorkArea()
        workWidth := bounds.right - bounds.left
        workHeight := bounds.bottom - bounds.top
        windowW := Round(workWidth * VlcBehaviorSettings.LayoutWidthFraction())
        ; Leave space for the caret, preceding lines, and VS Code's status bar.
        editorSpace := Min(workHeight // 2, Round(176 * NotificationCenter.MonitorDpi(WindowBounds.PrimaryMonitor()) / 96))
        topOffset := Min(VlcBehaviorSettings.LayoutTopOffsetValue(), Max(0, workHeight - editorSpace - 1))
        windowH := Max(1, Min(Round(workHeight * VlcBehaviorSettings.LayoutHeightFraction()), workHeight - editorSpace - topOffset))

        return {
            x: bounds.left + ((workWidth - windowW) // 2),
            y: bounds.top + topOffset,
            width: windowW,
            height: windowH
        }
    }

    static PrimaryWorkArea() {
        monitor := WindowBounds.PrimaryMonitor()
        try {
            MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
        } catch {
            MonitorGet(monitor, &left, &top, &right, &bottom)
        }

        return {
            left: left,
            top: top,
            right: right,
            bottom: bottom
        }
    }

    static RestoreNoActivate(hwnd) {
        if !hwnd || !WinExist("ahk_id " hwnd)
            return

        try {
            minMax := WinGetMinMax("ahk_id " hwnd)
            if (minMax != 0)
                DllCall("ShowWindow", "Ptr", hwnd, "Int", 4) ; SW_SHOWNOACTIVATE
        }
    }

    static IsUsableWindow(hwnd) {
        if !hwnd || !WinExist("ahk_id " hwnd)
            return false

        try {
            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x10000000) = 0 ; WS_VISIBLE
                return false

            if !DllCall("IsWindowVisible", "Ptr", hwnd)
                return false

            exStyle := WinGetExStyle("ahk_id " hwnd)
            if (exStyle & 0x80) ; WS_EX_TOOLWINDOW
                return false

            return true
        } catch {
            return false
        }
    }

    static WindowArea(hwnd) {
        try {
            WinGetPos(, , &width, &height, "ahk_id " hwnd)
            if (width <= 0 || height <= 0)
                return 0

            return width * height
        }
        return 0
    }

    static IsMinimizedOrMaximized(hwnd) {
        try return WinGetMinMax("ahk_id " hwnd) != 0
        return false
    }

    static ApplyWindowDefaults(hwnd) {
        if !hwnd || !WinExist("ahk_id " hwnd)
            return

        try WinSetTransparent("Off", "ahk_id " hwnd)
        this.ApplyDarkTitleBar(hwnd)
    }

    static ApplyDarkTitleBar(hwnd) {
        dark := 1
        try {
            if (DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 20, "Int*", dark, "Int", 4, "Int") != 0)
                DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 19, "Int*", dark, "Int", 4, "Int")
        } catch {
        }
    }

    static WorkAreaForWindow(hwnd) {
        monitor := this.MonitorForWindow(hwnd)
        try {
            MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
        } catch {
            MonitorGet(monitor, &left, &top, &right, &bottom)
        }
        return {
            left: left,
            top: top,
            right: right,
            bottom: bottom
        }
    }

    static MonitorForWindow(hwnd) {
        try WinGetPos(&windowX, &windowY, &windowWidth, &windowHeight, "ahk_id " hwnd)
        catch
            return 1

        centerX := windowX + Floor(windowWidth / 2)
        centerY := windowY + Floor(windowHeight / 2)

        Loop MonitorGetCount() {
            MonitorGet(A_Index, &left, &top, &right, &bottom)
            if (centerX >= left && centerX < right && centerY >= top && centerY < bottom)
                return A_Index
        }

        return 1
    }

    static RootWindow(hwnd) {
        if !hwnd
            return 0

        try {
            root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
            return root ? root : hwnd
        }
        return hwnd
    }

    static NotifyUnavailable(message := "") {
        now := A_TickCount
        if (now - this.lastUnavailableTipTick < 5000)
            return

        this.lastUnavailableTipTick := now
        if (message = "")
            message := "VLC HTTP недоступен. Проверь, что VLC запущен и настроен TypeMate."
        NotificationCenter.Show("VLC недоступен", message, "error")
    }

    static FormatNumber(number) {
        return StrReplace(Format("{:.6f}", number), ",", ".")
    }

    static Clamp(value, min, max) {
        if (value < min)
            return min
        if (value > max)
            return max
        return value
    }

    static MetaInfo(doc, name) {
        targetName := StrLower(name)
        try {
            for info in doc.selectNodes("//information/category[@name='meta']/info") {
                if (StrLower(info.getAttribute("name")) = targetName)
                    return Trim(info.text)
            }
        }

        return ""
    }

    static FirstMetaInfo(doc, names) {
        for _, name in names {
            value := this.MetaInfo(doc, name)
            if (value != "")
                return value
        }

        return ""
    }

    static PlaylistItemUri(playlistId) {
        try {
            doc := this._LoadXml(this._GetVlcXml(this.playlistUrl))
            if (playlistId = "") {
                currentLeaf := doc.selectSingleNode("//leaf[@current='current']")
                if currentLeaf
                    return Trim(currentLeaf.getAttribute("uri"))
            }

            for leaf in doc.selectNodes("//leaf") {
                if (leaf.getAttribute("id") = playlistId
                    && StrLower(Trim(leaf.getAttribute("current"))) = "current")
                    return Trim(leaf.getAttribute("uri"))
            }
        }

        return ""
    }

    static MediaNameNoExt(value) {
        fileName := this.FileNameFromValue(value)
        if (fileName = "")
            return ""

        SplitPath(fileName, , , , &nameNoExt)
        return nameNoExt != "" ? nameNoExt : fileName
    }

    static FileNameFromValue(value) {
        path := this.FilePathFromValue(value)
        if (path != "") {
            SplitPath(path, &fileName)
            return fileName
        }

        text := StrReplace(Trim(value), "/", "\")
        SplitPath(text, &fileName)
        return fileName
    }

    static FilePathFromValue(value) {
        raw := Trim(value)
        if (raw = "")
            return ""

        uriPath := this.FilePathFromUri(raw)
        if (uriPath != "")
            return uriPath

        normalized := StrReplace(raw, "/", "\")
        if RegExMatch(normalized, "i)^[a-z]:\\")
            return normalized
        if (SubStr(normalized, 1, 2) = "\\")
            return normalized

        return ""
    }

    static FilePathFromUri(uri) {
        raw := Trim(uri)
        if (raw = "")
            return ""

        if RegExMatch(raw, "i)^file:///([a-z]:/.*)$", &match)
            return StrReplace(this.UrlDecode(match[1]), "/", "\")

        if RegExMatch(raw, "i)^file://([^/]+)/(.+)$", &match) {
            host := this.UrlDecode(match[1])
            sharePath := StrReplace(this.UrlDecode(match[2]), "/", "\")
            return "\\" host "\" sharePath
        }

        if RegExMatch(raw, "i)^file:/([a-z]:/.*)$", &match)
            return StrReplace(this.UrlDecode(match[1]), "/", "\")

        return ""
    }

    static UrlEncode(value) {
        size := StrPut(value, "UTF-8")
        if (size <= 1)
            return ""

        utf8Buffer := Buffer(size)
        length := StrPut(value, utf8Buffer, "UTF-8") - 1
        encoded := ""

        Loop length {
            byte := NumGet(utf8Buffer, A_Index - 1, "UChar")
            if ((byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || byte = 0x2D || byte = 0x2E || byte = 0x5F || byte = 0x7E) {
                encoded .= Chr(byte)
            } else {
                encoded .= "%" Format("{:02X}", byte)
            }
        }

        return encoded
    }

    static UrlDecode(value) {
        text := value
        bytes := []
        index := 1
        length := StrLen(text)

        while (index <= length) {
            char := SubStr(text, index, 1)
            if (char = "%" && index + 2 <= length) {
                hex := SubStr(text, index + 1, 2)
                if RegExMatch(hex, "i)^[0-9a-f]{2}$") {
                    bytes.Push(Integer("0x" hex))
                    index += 3
                    continue
                }
            }

            charSize := StrPut(char, "UTF-8") - 1
            charBuffer := Buffer(charSize + 1, 0)
            StrPut(char, charBuffer, "UTF-8")
            Loop charSize
                bytes.Push(NumGet(charBuffer, A_Index - 1, "UChar"))
            index += 1
        }

        if (bytes.Length = 0)
            return ""

        decodedBuffer := Buffer(bytes.Length + 1, 0)
        for byteIndex, byte in bytes
            NumPut("UChar", byte, decodedBuffer, byteIndex - 1)

        return StrGet(decodedBuffer, bytes.Length, "UTF-8")
    }

    static TrackIdFromCategory(category) {
        categoryName := category.getAttribute("name")
        if !RegExMatch(categoryName, "(\d+)$", &match)
            return ""

        return match[1]
    }

    static IsSubtitleCategory(category) {
        for info in category.selectNodes("info") {
            infoName := info.getAttribute("name")
            infoText := StrLower(Trim(info.text))
            if ((infoName = "Тип" || infoName = "Type")
                && (InStr(infoText, "субтит") || InStr(infoText, "subtitle") || InStr(infoText, "text")))
                return true

            if ((infoName = "Кодек" || infoName = "Codec")
                && (InStr(infoText, "subtitle") || InStr(infoText, "subrip") || InStr(infoText, "ass")
                    || InStr(infoText, "ssa") || InStr(infoText, "vtt") || InStr(infoText, "tx3g")))
                return true

            if ((infoName = "Language" || infoName = "Язык") && InStr(infoText, "subtitle"))
                return true
        }

        categoryName := StrLower(Trim(category.getAttribute("name")))
        if InStr(categoryName, "subtitle") || InStr(categoryName, "субтит")
            return true

        return false
    }

    static TryGetVlcXml(url, responseTimeoutMs := 120) {
        try return this._GetVlcXml(url, responseTimeoutMs)
        catch {
            this.MarkHttpFailure()
            return ""
        }
    }

    static _GetVlcXml(url, responseTimeoutMs := 120) {
        return this._SendVlcRequest(url, responseTimeoutMs, true)
    }

    static HasHttpResponse(responseTimeoutMs) {
        try this._SendVlcRequest(this.statusUrl, responseTimeoutMs, false, false)
        catch as err
            return IsNumber(err.Extra) && err.Extra >= 100 && err.Extra <= 599
        return true
    }

    static _SendVlcRequest(url, responseTimeoutMs := 120, readBody := true, markFailure := true) {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        try {
            ; User-control ticks use tighter connect/send budgets so a slow VLC HTTP
            ; cannot pin the AHK UI thread for a whole CapsLock hold.
            if markFailure
                req.SetTimeouts(40, 80, 80, responseTimeoutMs)
            else
                req.SetTimeouts(20, 40, 40, responseTimeoutMs)
            req.Open("GET", url, false)
            req.SetRequestHeader("Authorization", this.httpAuthHeader)
            req.Send()
        } catch as err {
            if markFailure
                this.MarkHttpFailure()
            throw Error("VLC HTTP недоступен: " err.Message)
        }

        if (req.Status != 200) {
            if markFailure
                this.MarkHttpFailure()
            throw Error("VLC HTTP вернул статус " req.Status ".", , req.Status)
        }

        if !readBody
            return ""

        ; VLC's XML declares UTF-8, but its HTTP Content-Type can omit charset.
        ; WinHTTP then exposes Cyrillic ResponseText as mojibake, breaking exact
        ; path matching. Decode the response bytes explicitly and keep the COM
        ; text property only as a last-resort fallback.
        stream := ""
        try {
            stream := ComObject("ADODB.Stream")
            stream.Type := 1
            stream.Open()
            stream.Write(req.ResponseBody)
            stream.Position := 0
            stream.Type := 2
            stream.Charset := "utf-8"
            text := stream.ReadText()
            stream.Close()
            return text
        } catch {
            try stream.Close()
        }

        return req.ResponseText
    }

    static _ParseStatusFields(xmlText) {
        m := Map()
        if (xmlText = "")
            return m

        if RegExMatch(xmlText, "i)<state>\s*([^<]*?)\s*</state>", &match)
            m["state"] := Trim(match[1])
        if RegExMatch(xmlText, "i)<time>\s*([^<]*?)\s*</time>", &match)
            m["time"] := Trim(match[1])
        if RegExMatch(xmlText, "i)<length>\s*([^<]*?)\s*</length>", &match)
            m["length"] := Trim(match[1])
        if RegExMatch(xmlText, "i)<position>\s*([^<]*?)\s*</position>", &match)
            m["position"] := Trim(match[1])
        if RegExMatch(xmlText, "i)<currentplid>\s*([^<]*?)\s*</currentplid>", &match)
            m["currentplid"] := Trim(match[1])
        return m
    }

    static _LoadXml(xmlText) {
        xml := ComObject("MSXML2.DOMDocument.6.0")
        xml.async := false
        if !xml.loadXML(xmlText) {
            reason := xml.parseError.reason
            throw Error("VLC вернул некорректный XML: " reason)
        }
        return xml
    }
}
