class AppLaunch {
    static mode := "open"
    static mediaPath := ""
    static mediaStartSecond := -1
    static transcribePath := ""
    static mediaToolPath := ""
    static mediaToolAction := ""
    static openDashboardOnStart := false
    static mutex := 0
    static receiver := ""
    static signalLast := ""
    static mediaSignalLast := ""
    static transcribeSignalLast := ""
    static mediaToolSignalLast := ""
    static deleteJobSignalLast := ""
    static jobActionSignalLast := ""
    static shutdownSignalLast := ""
    static editorFeedbackLastStamp := 0
    static editorFeedbackTimer := (*) => AppLaunch.ConsumeEditorFeedbackSignals()
    static participantResetPromptActive := false
    static startedTick := 0
    static setupComponents := false
    static windowsStartup := false

    static ConfigureFromArguments() {
        global TYPEMATE_STARTED_TICK

        for arg in A_Args {
            if (arg = "--setup-components")
                this.setupComponents := true
            else if (arg = "--windows-startup")
                this.windowsStartup := true
        }
        if (A_Args.Length = 2 && A_Args[1] = "--prepare-for-telegram") {
            this.mediaToolAction := "telegramMedia"
            this.mediaToolPath := A_Args[2]
        } else if (A_Args.Length > 0 && A_Args[1] = "--media-tool") {
            if (A_Args.Length != 3 || !MediaActions.IsExplorerAction(A_Args[2]))
                ExitApp(1)
            this.mediaToolAction := A_Args[2]
            this.mediaToolPath := A_Args[3]
        }
        this.transcribePath := this.mediaToolAction = "" ? this.LaunchTranscribePath() : ""
        this.mediaPath := this.transcribePath = "" && this.mediaToolAction = "" ? this.LaunchMediaPath() : ""
        this.mediaStartSecond := -1
        if this.mediaPath != "" {
            for arg in A_Args {
                if RegExMatch(arg, "^--media-start-second=([0-9]{1,6}(?:\.[0-9]{1,3})?)$", &match)
                    this.mediaStartSecond := AppController.NormalizePlaybackSecond(match[1])
            }
        }
        this.mode := this.LaunchMode()
        backgroundAction := this.mediaPath != "" || this.mediaToolAction != "" || this.transcribePath != ""
        EnvSet("TYPEMATE_LAUNCH_MODE", backgroundAction ? "background" : this.mode)
        this.openDashboardOnStart := this.mode = "open" && !backgroundAction
        this.startedTick := A_TickCount
        TYPEMATE_STARTED_TICK := this.startedTick
    }

    static AcquireInstanceOrExit() {
        global TYPEMATE_INSTANCE_MUTEX

        if (this.mode = "shutdown") {
            this.SignalExistingInstance(0, "shutdown")
            return false
        }

        this.mutex := this.AcquireMutex()
        TYPEMATE_INSTANCE_MUTEX := this.mutex
        if this.mutex {
            OnExit(ObjBindMethod(this, "ReleaseMutex"), 1)
            return true
        }

        if (this.mediaToolAction != "")
            this.SignalExistingInstance(0, "mediaTool", this.mediaToolPath, this.mediaToolAction)
        else if (this.transcribePath != "")
            this.SignalExistingInstance(0, "transcribe", this.transcribePath)
        else if (this.mediaPath != "")
            this.SignalExistingInstance(0, "media", this.mediaPath, "", this.mediaStartSecond)
        else if (this.mode = "open")
            this.SignalExistingInstance(0, "dashboard")

        return false
    }

    static StartInstanceReceiver() {
        global TYPEMATE_INSTANCE_RECEIVER

        this.receiver := this.CreateReceiver()
        TYPEMATE_INSTANCE_RECEIVER := this.receiver
        this.StartSignalWatcher()
    }

    static LaunchMode() {
        for _, arg in A_Args {
            if (arg = "--shutdown")
                return "shutdown"
            if (arg = "--background")
                return "background"
        }

        commandLine := ""
        try commandLine := DllCall("GetCommandLine", "Str")

        if commandLine != "" && RegExMatch(commandLine, "i)(^|\s)--background(\s|$)")
            return "background"

        persistedMode := EnvGet("TYPEMATE_LAUNCH_MODE")
        if RegExMatch(commandLine, "i)(^|\s)/restart(\s|$)")
            return (persistedMode = "open" || persistedMode = "background") ? persistedMode : "background"

        if (persistedMode = "background" || persistedMode = "open")
            return persistedMode

        return "open"
    }

    static LaunchMediaPath() {
        skipNext := false
        for _, arg in A_Args {
            if skipNext {
                skipNext := false
                continue
            }
            if (arg = "--transcribe") {
                skipNext := true
                continue
            }
            if RegExMatch(arg, "i)^--transcribe=")
                continue
            mediaPath := AppController.LaunchArgumentMediaPath(arg)
            if (mediaPath != "")
                return mediaPath
        }
        return ""
    }

    static LaunchTranscribePath() {
        for index, arg in A_Args {
            if (arg = "--transcribe") {
                if (index >= A_Args.Length)
                    return ""
                return AppController.LaunchArgumentMediaPath(A_Args[index + 1])
            }
            if RegExMatch(arg, "i)^--transcribe=(.+)$", &match)
                return AppController.LaunchArgumentMediaPath(match[1])
        }
        return ""
    }

    static InstanceMessage() {
        static message := DllCall("RegisterWindowMessage", "Str", "TypeMate.Instance.OpenDashboard.v1", "UInt")
        return message
    }

    static ReceiverTitle() {
        return "TypeMate.Instance.Receiver.v1"
    }

    static MutexName() {
        return "Local\TypeMate.Instance.Mutex.v1"
    }

    static AcquireMutex() {
        handle := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", this.MutexName(), "Ptr")
        lastError := A_LastError

        if (handle && lastError = 183) {
            try DllCall("CloseHandle", "Ptr", handle)
            return 0
        }

        if !handle {
            if (lastError = 5 || lastError = 183)
                return 0
            throw Error("Could not create TypeMate instance mutex. Windows error " lastError ".")
        }

        return handle
    }

    static ReleaseMutex(*) {
        global TYPEMATE_INSTANCE_MUTEX

        handle := TYPEMATE_INSTANCE_MUTEX
        TYPEMATE_INSTANCE_MUTEX := 0
        this.mutex := 0
        if handle
            try DllCall("CloseHandle", "Ptr", handle)
    }

    static WaitForRestartParent() {
        if (A_Args.Length != 1 || !RegExMatch(A_Args[1], "^--restart-after=(\d+)$", &parent))
            return true

        ; SYNCHRONIZE only. The old process must finish releasing its hooks.
        process := DllCall("OpenProcess", "UInt", 0x00100000, "Int", 0, "UInt", parent[1], "Ptr")
        if !process
            return A_LastError = 87 ; The predecessor has already exited.
        try return DllCall("WaitForSingleObject", "Ptr", process, "UInt", 15000, "UInt") = 0
        finally DllCall("CloseHandle", "Ptr", process)
    }

    static CreateReceiver() {
        receiver := Gui("+ToolWindow -Caption", this.ReceiverTitle())
        receiver.Show("Hide x-32000 y-32000 w1 h1")
        return receiver
    }

    static FindReceiver(timeoutMs := 1800) {
        previousDetectHiddenWindows := DetectHiddenWindows(true)
        try {
            deadline := A_TickCount + timeoutMs
            loop {
                for hwnd in WinGetList(this.ReceiverTitle() " ahk_class AutoHotkeyGUI") {
                    try {
                        if (WinGetPID("ahk_id " hwnd) != DllCall("GetCurrentProcessId", "UInt"))
                            return hwnd
                    }
                }

                if (A_TickCount >= deadline)
                    break
                Sleep(30)
            }
        } finally {
            DetectHiddenWindows(previousDetectHiddenWindows)
        }

        return 0
    }

    static SignalExistingInstance(hwnd := 0, action := "dashboard", mediaPath := "", mediaToolAction := "", mediaStartSecond := -1) {
        isMedia := action = "media" && mediaPath != ""
        isTranscribe := action = "transcribe" && mediaPath != ""
        isMediaTool := action = "mediaTool" && mediaPath != "" && MediaActions.IsExplorerAction(mediaToolAction)
        if (action = "mediaTool" && !isMediaTool)
            return
        isShutdown := action = "shutdown"
        signalPath := isTranscribe ? this.TranscribeSignalPath()
            : isMedia ? this.MediaSignalPath()
            : isMediaTool ? this.MediaToolSignalPath()
            : isShutdown ? this.ShutdownSignalPath()
            : this.DashboardSignalPath()
        try DirCreate(AppPaths.UserDataDir())
        token := A_NowUTC "." A_TickCount "." DllCall("GetCurrentProcessId", "UInt")
        text := isMediaTool ? token "`n" mediaToolAction "`n" mediaPath
            : (isMedia || isTranscribe) ? token "`n" mediaPath : token
        if isMedia && mediaStartSecond >= 0
            text .= "`n" mediaStartSecond
        if isMediaTool || isMedia {
            if !AppUtil.WriteTextAtomic(signalPath, text, "UTF-8")
                return
        } else {
            try FileDelete(signalPath)
            try FileAppend(text, signalPath, "UTF-8")
        }

        if !hwnd
            hwnd := this.FindReceiver(2000)
        if hwnd {
            wParam := isTranscribe ? 4 : isMedia ? 2 : isShutdown ? 3 : isMediaTool ? 7 : 1
            try PostMessage(this.InstanceMessage(), wParam, 0, , "ahk_id " hwnd)
        }
    }

    static StartSignalWatcher() {
        SetTimer(ObjBindMethod(this, "ConsumeDashboardSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeMediaSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeTranscribeSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeMediaToolSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeDeleteJobSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeJobActionSignal"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeTranscriptRewardSignals"), 400)
        SetTimer(this.editorFeedbackTimer, 100)
        SetTimer(ObjBindMethod(this, "ConsumeParticipantResetPrompts"), 400)
        SetTimer(ObjBindMethod(this, "ConsumeShutdownSignal"), 400)
    }

    static HandleInstanceMessage(wParam, lParam, msg, hwnd) {
        if (wParam = 1)
            AppBootstrap.ScheduleDashboardOpen()
        else if (wParam = 2)
            this.ConsumeMediaSignal()
        else if (wParam = 3) {
            if !this.ConsumeShutdownSignal()
                this.RequestShutdown()
        } else if (wParam = 4)
            this.ConsumeTranscribeSignal()
        else if (wParam = 5)
            this.ConsumeDeleteJobSignal()
        else if (wParam = 6)
            this.ConsumeJobActionSignal()
        else if (wParam = 7)
            this.ConsumeMediaToolSignal()
        return 1
    }

    static DashboardSignalPath() {
        return AppPaths.UserDataFile("open-dashboard.signal")
    }

    static MediaSignalPath() {
        return AppPaths.UserDataFile("open-media.signal")
    }

    static TranscribeSignalPath() {
        return AppPaths.UserDataFile("transcribe-media.signal")
    }

    static MediaToolSignalPath() {
        return AppPaths.UserDataFile("telegram-video.signal")
    }

    static DeleteJobSignalPath() {
        return AppPaths.UserDataFile("delete-job.signal")
    }

    static JobActionSignalPath() {
        return AppPaths.UserDataFile("job-action.signal")
    }

    static ShutdownSignalPath() {
        return AppPaths.UserDataFile("shutdown.signal")
    }

    static IsAllowedJobActionSignal(action) {
        switch action {
            case "pausePolishJob", "polishJobSubtitle", "stopJob", "resumeJob":
                return true
            default:
                return false
        }
    }

    static ConsumeDashboardSignal(*) {
        global TYPEMATE_READY

        signalPath := this.DashboardSignalPath()
        if !FileExist(signalPath)
            return

        try signal := Trim(FileRead(signalPath, "UTF-8"))
        catch
            return

        if (signal = "" || signal = this.signalLast) {
            try FileDelete(signalPath)
            return
        }

        if this.SignalIsStale(signal) {
            try FileDelete(signalPath)
            return
        }

        if !TYPEMATE_READY
            return

        this.signalLast := signal
        try FileDelete(signalPath)
        AppBootstrap.ScheduleDashboardOpen()
    }

    static ConsumeMediaSignal(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY
            return

        signalPath := this.MediaSignalPath()
        if !FileExist(signalPath)
            return

        receipt := signalPath ".reading"
        try FileMove(signalPath, receipt, true)
        catch
            return

        try fields := StrSplit(Trim(FileRead(receipt, "UTF-8"), Chr(0xFEFF) "`r`n"), "`n", "`r", 3)
        catch
            return
        finally try FileDelete(receipt)
        if (fields.Length < 2 || fields[1] = "" || fields[1] = this.mediaSignalLast || this.SignalIsStale(fields[1]))
            return
        this.mediaSignalLast := fields[1]
        mediaPath := fields[2]
        startSecond := fields.Length = 3 ? AppController.NormalizePlaybackSecond(fields[3]) : -1
        AppBootstrap.ScheduleMediaLaunch(mediaPath, startSecond)
    }

    static ConsumeTranscribeSignal(*) {
        global TYPEMATE_READY

        signalPath := this.TranscribeSignalPath()
        if !FileExist(signalPath)
            return

        try signal := FileRead(signalPath, "UTF-8")
        catch
            return

        signal := Trim(signal, "`r`n`t ")
        if (SubStr(signal, 1, 1) = Chr(0xFEFF))
            signal := SubStr(signal, 2)
        signal := Trim(signal, "`r`n`t ")
        if (signal = "") {
            try FileDelete(signalPath)
            return
        }

        newlinePos := InStr(signal, "`n")
        token := newlinePos ? Trim(SubStr(signal, 1, newlinePos - 1), "`r`t ") : signal
        mediaPath := newlinePos ? Trim(SubStr(signal, newlinePos + 1), "`r`n`t ") : ""
        if (SubStr(token, 1, 1) = Chr(0xFEFF))
            token := SubStr(token, 2)

        if (token = "" || token = this.transcribeSignalLast) {
            try FileDelete(signalPath)
            return
        }

        if this.SignalIsStale(token) {
            try FileDelete(signalPath)
            return
        }

        if !TYPEMATE_READY
            return

        this.transcribeSignalLast := token
        try FileDelete(signalPath)
        AppBootstrap.ScheduleTranscribeLaunch(mediaPath)
    }

    static ConsumeMediaToolSignal(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY
            return

        path := this.MediaToolSignalPath()
        if !FileExist(path)
            return
        receipt := path ".reading"
        try FileMove(path, receipt, true)
        catch
            return

        try parts := StrSplit(Trim(FileRead(receipt, "UTF-8"), Chr(0xFEFF) "`r`n"), "`n", "`r", 3)
        catch
            return
        finally try FileDelete(receipt)
        if (parts.Length < 2 || parts[1] = this.mediaToolSignalLast || this.SignalIsStale(parts[1]))
            return
        action := parts.Length = 3 ? parts[2] : "telegramMedia"
        if !MediaActions.IsExplorerAction(action)
            return
        this.mediaToolSignalLast := parts[1]
        AppBootstrap.StartMediaTool(action, parts[parts.Length])
    }

    static ConsumeDeleteJobSignal(*) {
        global TYPEMATE_READY

        signalPath := this.DeleteJobSignalPath()
        if !FileExist(signalPath)
            return

        try signal := FileRead(signalPath, "UTF-8")
        catch
            return

        signal := Trim(signal, "`r`n`t ")
        if (signal = "") {
            try FileDelete(signalPath)
            return
        }

        if this.SignalFileIsExpired(signalPath) {
            try FileDelete(signalPath)
            return
        }

        newlinePos := InStr(signal, "`n")
        token := newlinePos ? Trim(SubStr(signal, 1, newlinePos - 1), "`r`t ") : signal
        jobId := newlinePos ? Trim(SubStr(signal, newlinePos + 1), "`r`n`t ") : ""

        if (token = "" || token = this.deleteJobSignalLast) {
            try FileDelete(signalPath)
            return
        }

        if this.SignalIsStale(token) {
            try FileDelete(signalPath)
            return
        }

        if !TYPEMATE_READY
            return

        this.deleteJobSignalLast := token
        try FileDelete(signalPath)
        AppBootstrap.ScheduleDeleteJob(jobId)
    }

    static ConsumeJobActionSignal(*) {
        global TYPEMATE_READY

        signalPath := this.JobActionSignalPath()
        if !FileExist(signalPath)
            return

        try signal := FileRead(signalPath, "UTF-8")
        catch
            return

        signal := Trim(signal, "`r`n`t ")
        if (signal = "") {
            try FileDelete(signalPath)
            return
        }

        if this.SignalFileIsExpired(signalPath) {
            try FileDelete(signalPath)
            return
        }

        lines := StrSplit(signal, "`n", "`r")
        token := lines.Length >= 1 ? Trim(lines[1], "`t ") : ""
        action := lines.Length >= 2 ? Trim(lines[2], "`t ") : ""
        jobId := lines.Length >= 3 ? Trim(lines[3], "`t ") : ""

        if (token = "" || token = this.jobActionSignalLast) {
            try FileDelete(signalPath)
            return
        }

        if this.SignalIsStale(token) {
            try FileDelete(signalPath)
            return
        }

        if !this.IsAllowedJobActionSignal(action) || jobId = "" {
            try FileDelete(signalPath)
            return
        }

        if !TYPEMATE_READY
            return

        this.jobActionSignalLast := token
        try FileDelete(signalPath)
        AppBootstrap.ScheduleJobAction(action, jobId)
    }

    static ConsumeParticipantResetPrompts(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY || this.participantResetPromptActive || IsObject(ThemedDialog.activeState)
            return

        editor := WinActive("ahk_exe Code.exe")
        if !editor
            return

        Loop Files, AppPaths.PersistentUserDataDir() "\participant-reset-prompts\*.signal", "F" {
            request := A_LoopFileFullPath
            if !RegExMatch(A_LoopFileName, "i)^[a-f0-9-]{36}\.signal$")
                continue
            reply := request ".result"
            if this.SignalFileIsExpired(request, 15) {
                try FileDelete(request)
                try FileDelete(reply)
                continue
            }
            if FileExist(reply) || A_LoopFileSize > 1024
                continue

            fileName := NamesManager.ReadStableNamesText(request, 1)
            if !RegExMatch(fileName, "i)^[^\\/:*?<>|\r\n]+\.txt$")
                continue
            try title := WinGetTitle("ahk_id " editor)
            catch
                return
            if !InStr(title, fileName) || !WinActive("ahk_id " editor)
                continue

            this.participantResetPromptActive := true
            try {
                NamesManager.RefreshExternalChanges(false)
                if !NamesManager.CustomCount() || Dashboard.HasUnsavedNames() {
                    AppUtil.WriteTextAtomic(reply, "keep", "UTF-8-RAW")
                    return
                }
                if !WinActive("ahk_id " editor) || !FileExist(request)
                    return
                if !AppUtil.WriteTextAtomic(reply, "shown", "UTF-8-RAW")
                    return
                choice := ThemedDialog.Confirm("Новая расшифровка",
                    "Вернуть стандартные имена участников для «" fileName "»?`nТекущие назначения сохранятся в истории.",
                    "Сбросить назначения", "Оставить назначения", "", true, editor)
                if FileExist(request)
                    AppUtil.WriteTextAtomic(reply, choice ? "reset" : "keep", "UTF-8-RAW")
            } catch as err {
                AppErrorHandler.Report("AppLaunch.ConsumeParticipantResetPrompts", err)
                if FileExist(request)
                    try AppUtil.WriteTextAtomic(reply, "keep", "UTF-8-RAW")
            } finally {
                this.participantResetPromptActive := false
            }
            return
        }
    }

    static ConsumeTranscriptRewardSignals(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY
            return

        Loop Files, AppPaths.PersistentUserDataDir() "\transcript-reward-events\*.signal", "F" {
            signalPath := A_LoopFileFullPath
            payload := ""
            if (A_LoopFileSize <= 64 && !this.SignalFileIsExpired(signalPath, 15))
                try payload := FileRead(signalPath, "UTF-8")
            try FileDelete(signalPath)
            catch
                continue

            reward := this.ParseTranscriptReward(payload)
            if IsObject(reward)
                NotificationCenter.Show("+" NotificationCenter.FormatTenge(reward.earnedTiyn),
                    NotificationCenter.FormatTenge(reward.documentTiyn), "reward", 2700, reward.bar)
        }
    }

    static ParseTranscriptReward(payload) {
        if RegExMatch(payload, "^v2\r?\n([1-9][0-9]{0,8})\r?\n([1-9][0-9]{0,6})\r?\n([1-9][0-9]{0,14})(?:\r?\n([1-9][0-9]{2,3})\r?\n(22|26|28))?$", &amounts) {
            ; Rate in tiyn, newly crossed thresholds and the rounded document amount.
            rate := Integer(amounts[1])
            earned := rate * Integer(amounts[2])
            document := Integer(amounts[3])
            if (rate > 100000000 || document < earned)
                return false
        } else {
            ; Original format: full tenge for milestones, tenths for the document.
            if !RegExMatch(payload, "^([1-9][0-9]{0,8})\r?\n([1-9][0-9]{0,8})(?:\r?\n([1-9][0-9]{0,9})(?:\r?\n([1-9][0-9]{2,3})\r?\n(22|26|28))?)?$", &amounts)
                return false
            earned := Integer(amounts[1]) * 100
            total := Integer(amounts[2]) * 100
            if (earned > total || Mod(earned, 30000) || Mod(total, 30000))
                return false
            document := amounts[3] != "" ? Integer(amounts[3]) * 10 : total
            if (document < total || document >= total + 30000)
                document := total
        }
        bar := amounts[4] != "" ? { zoom: Integer(amounts[4]), height: Integer(amounts[5]) } : ""
        return { earnedTiyn: earned, documentTiyn: document, bar: bar }
    }

    static ConsumeShutdownSignal(*) {
        signalPath := this.ShutdownSignalPath()
        if !FileExist(signalPath)
            return false

        try signal := Trim(FileRead(signalPath, "UTF-8"))
        catch
            return false

        if (signal = "" || signal = this.shutdownSignalLast) {
            try FileDelete(signalPath)
            return false
        }

        if this.SignalIsStale(signal) {
            try FileDelete(signalPath)
            return false
        }

        this.shutdownSignalLast := signal
        try FileDelete(signalPath)
        return this.RequestShutdown()
    }

    static ConsumeEditorFeedbackSignals(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY
            return
        hwnd := 0
        title := ""
        ; Stay responsive to the first key after a pause without scanning
        ; the mailbox at keyboard rate while the editor sits idle.
        static fast := false, lastScan := 0, prepared := false
        card := NotificationCenter.editorFeedback
        blocked := IsObject(card) && card.item.kind = "speaker-block"
        interactive := blocked || VscodeIpc.editorInForeground
        if fast != interactive {
            fast := interactive
            SetTimer(this.editorFeedbackTimer, fast ? 10 : 100)
        }
        ; Windows can take a while to open the audio endpoint for the first time.
        ; Warm it once during an idle spell, or as soon as a block is visible.
        if !prepared && fast && (blocked || A_TimeIdle > 1500) && NotificationSettings.TaskSoundsEnabled() {
            prepared := true
            SpeakerBlockSound.Prepare(AppPaths.TaskSoundPath("speaker-blocked"))
        }
        if fast && !blocked && A_TimeIdle > 1000 && A_TickCount - lastScan < 90
            return
        lastScan := A_TickCount
        latestFix := 0
        latest := this.editorFeedbackLastStamp
        latestPriority := 0
        latestPath := ""
        Loop Files, AppPaths.PersistentUserDataDir() "\editor-feedback-events\*.signal", "F" {
            if !hwnd {
                hwnd := DllCall("GetForegroundWindow", "Ptr")
                if EditorContext.IsEditorForeground(hwnd)
                    try title := WinGetTitle("ahk_id " hwnd)
            }
            signalPath := A_LoopFileFullPath
            payload := ""
            if (title != "" && A_LoopFileSize <= 2048 && !this.SignalFileIsExpired(signalPath, 1))
                try payload := FileRead(signalPath, "UTF-8")
            fields := StrSplit(payload, "`n", "`r")
            if (fields.Length = 3 && (fields[3] = "manual-fix" || fields[3] = "speaker-blocked")) {
                try FileDelete(signalPath)
                catch
                    continue
                if (RegExMatch(fields[1], "^[1-9][0-9]{12}$") && fields[2] != "" && InStr(title, fields[2])) {
                    if fields[3] = "manual-fix"
                        latestFix := Max(latestFix, Integer(fields[1]))
                    else if DllCall("GetForegroundWindow", "Ptr") = hwnd
                        TaskNotificationSound.TryPlaySpeakerBlock(Integer(fields[1]), VscodeIpc.UnixTimeMillis())
                }
                continue
            }
            if (fields.Length != 7 || !RegExMatch(fields[1], "^[1-9][0-9]{12}$")
                || !RegExMatch(fields[2], "^[1-9][0-9]{2,3}$") || !RegExMatch(fields[3], "^(22|26|28)$")
                || fields[4] = "" || !InStr(title, fields[4]) || !RegExMatch(fields[5], "^(hotstring-preview|correction|speaker-block|count-copy)$")
                || fields[6] = "" || fields[7] = "" || Integer(fields[1]) <= this.editorFeedbackLastStamp) {
                try FileDelete(signalPath)
                continue
            }
            ; Keep pending warnings and previews ahead of copy confirmations, regardless of directory order.
            priority := fields[5] = "count-copy" ? 0 : 1
            if priority < latestPriority || (priority = latestPriority && Integer(fields[1]) <= latest) {
                try FileDelete(signalPath)
                continue
            }
            latestPriority := priority
            if latestPath != ""
                try FileDelete(latestPath)
            latestPath := signalPath
            latest := Integer(fields[1])
            feedback := fields
        }
        if (latestFix && DllCall("GetForegroundWindow", "Ptr") = hwnd)
            TaskNotificationSound.TryPlayManualFix(latestFix, VscodeIpc.UnixTimeMillis())
        if latestPath = ""
            return
        zoom := Integer(feedback[2])
        height := Integer(feedback[3])
        if (feedback[5] = "speaker-block" || feedback[5] = "hotstring-preview") {
            kind := feedback[5] = "speaker-block" ? "speaker-block" : "hotstring"
            if NotificationCenter.ShowEditorFeedback(hwnd, zoom, height, kind, feedback[6], feedback[7], latestPath)
                this.editorFeedbackLastStamp := latest
        } else {
            try FileDelete(latestPath)
            catch
                return
            this.editorFeedbackLastStamp := latest
            NotificationCenter.ShowEditorFeedback(hwnd, zoom, height, feedback[5], feedback[6], feedback[7])
        }
    }

    static RequestShutdown() {
        try AppController.HideTrayIcon()
        try AppController.FlushVlcPlaybackPosition()
        SetTimer(() => ExitApp(0), -1)
        return true
    }

    static SignalIsStale(signal) {
        parts := StrSplit(signal, ".", , 3)
        if (parts.Length >= 3) {
            signalTick := 0
            try signalTick := Integer(parts[2])
            return !signalTick || signalTick < this.startedTick
        }

        ; Legacy extension tokens used Date.now().pid. Wall-clock freshness is enforced via signal file age.
        if (parts.Length = 2) {
            wallMs := 0
            try wallMs := Integer(parts[1])
            return wallMs < 1000000000000
        }

        return true
    }

    static SignalFileIsExpired(signalPath, maxAgeSeconds := 300) {
        if (signalPath = "" || !FileExist(signalPath))
            return true
        try {
            modified := FileGetTime(signalPath, "M")
            return DateDiff(A_Now, modified, "Seconds") > maxAgeSeconds
        } catch {
            return false
        }
    }

    static SignalTick(signal) {
        parts := StrSplit(signal, ".", , 3)
        if (parts.Length < 2)
            return 0

        try return Integer(parts[2])
        return 0
    }
}

class AppBootstrap {
    static deferredInitScheduled := false

    static InitCore() {
        if AppUpdate.bootNonce != "" {
            AppAssets.InstallCompiledAssets()
            if !FileExist(AppPaths.WebView2LoaderDll()) || !FileExist(AppPaths.HotstringsIndexPath())
                || !FileExist(AppPaths.HyphenInstantWordsPath()) || !FileExist(AppPaths.TranscriptAutocorrectDefaultsPath())
                throw Error("The updated TypeMate runtime is incomplete.")
        } else {
            SafeCall("AppAssets.InstallCompiledAssets", (*) => AppAssets.InstallCompiledAssets())
        }
        SafeCall("DashboardTaskbarHost.Init", (*) => DashboardTaskbarHost.Init())
        SafeCall("DashboardWindowSettings.Init", (*) => DashboardWindowSettings.Init())
        SafeCall("NotificationSettings.Init", (*) => NotificationSettings.Init())
        SafeCall("NamesManager.Init", (*) => NamesManager.Init())
        SafeCall("StartupSettings.Init", (*) => StartupSettings.Init())
        if AppUpdate.bootNonce = ""
            SafeCall("ShellContextMenu.Init", (*) => ShellContextMenu.Init(AppLaunch.setupComponents))
        SafeCall("VlcBehaviorSettings.Init", (*) => VlcBehaviorSettings.Init())
        if VlcSetup.FindInstallation().found
            SafeCall("VlcSetup.ApplyConfig", (*) => VlcSetup.ApplyConfig(true))
        SafeCall("AppController.ConfigureTrayIcon", (*) => AppController.ConfigureTrayIcon())
    }

    static InitApplication() {
        SafeCall("JobManager.Init", (*) => JobManager.Init())
        SafeCall("MediaActions.Init", (*) => MediaActions.Init())
        SafeCall("MediaFolderWatcher.Init", (*) => MediaFolderWatcher.Init())
        SafeCall("AppController.Init", (*) => AppController.Init())
        SafeCall("HotstringSettings.Init", (*) => HotstringSettings.Init())
        SafeCall("HotkeySettings.Init", (*) => HotkeySettings.Init())
        SetTimer(ObjBindMethod(VscodeIpc, "PublishKeyboardLayout"), 50)
        SafeCall("WorkflowTips.Start", (*) => WorkflowTips.Start())
        SetTimer(() => SafeCall("HotkeySettings.Refresh", (*) => HotkeySettings.Refresh()), -250)
    }

    static OpenDashboardIfNeeded() {
        if AppLaunch.setupComponents && !WebView2Runtime.IsInstalled() {
            WebView2Runtime.installPromptShown := true
            SafeCall("WebView2Runtime.Install", (*) => WebView2Runtime.Install(!AppLaunch.openDashboardOnStart))
        }
        if AppLaunch.openDashboardOnStart
            SafeCall("Dashboard.OpenOnStartup", (*) => Dashboard.OpenOnStartup())
    }

    static ScheduleDeferredInit() {
        if this.deferredInitScheduled
            return

        this.deferredInitScheduled := true
        SetTimer(() => this.RunDeferredInit(), -3000)
    }

    static RunDeferredInit() {
        SafeCall("VibeSetup.Init", (*) => VibeSetup.Init())
        SafeCall("PipelineSettings.Init", (*) => PipelineSettings.Init())
        SafeCall("DeepFilterSetup.Init", (*) => DeepFilterSetup.Init())
        SafeCall("SageSetup.Init", (*) => SageSetup.Init())
        SafeCall("VSCodeExtensionSetup.Init", (*) => VSCodeExtensionSetup.Init())
        if AppLaunch.setupComponents {
            SafeCall("VibeSetup.EnsureReady", (*) => VibeSetup.EnsureReady())
            SafeCall("DeepFilterSetup.StartDownload", (*) => DeepFilterSetup.EnsureReady())
            SafeCall("SageSetup.StartSetup", (*) => SageSetup.StartSetup())
            if !VlcSetup.FindInstallation().found {
                VlcSetup.installPromptShownThisRun := true
                SafeCall("VlcSetup.Install", (*) => VlcSetup.Install(!AppLaunch.openDashboardOnStart))
            }
            if AppLaunch.openDashboardOnStart
                try Dashboard.OpenWorkflowPanel("dependenciesPanel")
        }
        SafeCall("VlcSetup.Init", (*) => VlcSetup.Init(!AppLaunch.openDashboardOnStart))
        ; Audio/device defaults must apply even while an old VLC is still running;
        ; they take effect on the next VLC process start.
        SafeCall("VlcSetup.ApplyConfig", (*) => VlcSetup.ApplyConfig(true))
        if (AppLaunch.windowsStartup && AppLaunch.mode = "background" && AppLaunch.mediaPath = ""
            && AppLaunch.transcribePath = "" && AppLaunch.mediaToolAction = "") {
            SafeCall("AppController.RestoreVlcAfterWindowsStartup", (*) => AppController.RestoreVlcAfterWindowsStartup())
        }
        ; Refresh the startup path after the app is ready, including after it moves.
        SafeCall("StartupSettings.Apply", (*) => StartupSettings.Apply())
        SetTimer(() => SafeCall("AppBootstrap.NotifyFirstRunReadiness", (*) => AppBootstrap.NotifyFirstRunReadiness()), -2500)
    }

    static NotifyFirstRunReadiness() {
        missing := []
        try {
            if !WebView2Runtime.IsInstalled()
                missing.Push("WebView2")
        } catch {
        }
        try {
            if !VlcSetup.FindInstallation().found
                missing.Push("VLC")
        } catch {
        }
        try {
            if !VibeSetup.FindInstallation().found
                missing.Push("распознавание")
        } catch {
        }
        try {
            if !SageSetup.IsFullyReady()
                missing.Push("Sage")
        } catch {
        }

        if (missing.Length = 0)
            return

        detail := ""
        for index, name in missing {
            if (index > 1)
                detail .= ", "
            detail .= name
        }
        NotificationCenter.Show(
            "Первая настройка",
            "Ещё нужно: " detail ". Откройте «Компоненты» в рабочей панели — установка идёт через интернет.",
            "info",
            8000
        )
    }

    static InitHotstrings() {
        SafeCall("HotstringGuard.Init", (*) => HotstringGuard.Init())
    }

    static MarkReady() {
        global TYPEMATE_READY
        TYPEMATE_READY := true
        ; Drain signals that arrived while startup was still bringing modules up.
        try this.DrainPendingInstanceSignals()
    }

    static DrainPendingInstanceSignals() {
        try AppLaunch.ConsumeTranscribeSignal()
        try AppLaunch.ConsumeMediaSignal()
        try AppLaunch.ConsumeMediaToolSignal()
        try AppLaunch.ConsumeDashboardSignal()
        try AppLaunch.ConsumeDeleteJobSignal()
        try AppLaunch.ConsumeJobActionSignal()
    }

    static CompleteStartupActions() {
        SafeCall("AppPaths.PublishRuntimeSelection", (*) => AppPaths.PublishRuntimeSelection())
        SafeCall("SpellingReplacementManager.SeedDefaults", (*) => SpellingReplacementManager.SeedDefaults())
        if A_IsCompiled
            SafeCall("JobManager.SchedulePreparedSubtitleRefresh", (*) => JobManager.SchedulePreparedSubtitleRefresh())
        this.ScheduleDeferredInit()
        if AppLaunch.mediaToolAction != "" {
            SetTimer(ObjBindMethod(this, "StartMediaTool", AppLaunch.mediaToolAction, AppLaunch.mediaToolPath), -1)
            return
        }
        if AppLaunch.transcribePath != "" {
            SetTimer(ObjBindMethod(AppBootstrap, "ScheduleTranscribeLaunch", AppLaunch.transcribePath), -1)
            return
        }

        if AppLaunch.mediaPath != "" {
            SetTimer(ObjBindMethod(AppController, "HandleMediaLaunch", AppLaunch.mediaPath, AppLaunch.mediaStartSecond), -1)
            return
        }

        if !AppLaunch.openDashboardOnStart
            SetTimer(() => AppBootstrap.PreloadWebView("Dashboard.Preload", (*) => Dashboard.Preload()), -12000)

        ; User-facing dialogs stay uncreated until the corresponding action is invoked.
        ; Prewarming top-level WebViews makes them appear as stray Windows taskbar windows.
        googlePreloadDelay := AppLaunch.mode = "background" ? 22000 : 900
        SetTimer(() => AppBootstrap.PreloadWebView("GoogleWindow.Preload", (*) => GoogleWindow.Preload()), -googlePreloadDelay)
    }

    static PreloadWebView(component, preload) {
        memory := Buffer(64, 0) ; MEMORYSTATUSEX
        NumPut("UInt", memory.Size, memory)
        if !DllCall("GlobalMemoryStatusEx", "Ptr", memory, "Int")
            return
        if this.HasWebViewPreloadCapacity(NumGet(memory, 8, "UInt64"), NumGet(memory, 16, "UInt64"))
            SafeCall(component, preload)
    }

    static HasWebViewPreloadCapacity(totalBytes, availableBytes) {
        gibibyte := 1024 ** 3
        return totalBytes >= 12 * gibibyte && availableBytes >= 3 * gibibyte
    }

    static StartMediaTool(action, candidate) {
        path := AppController.LaunchArgumentMediaPath(candidate, action = "telegramMedia")
        try result := MediaActions.Start(action, path, true)
        catch as err {
            AppErrorHandler.Report("AppBootstrap.StartMediaTool", err)
            return
        }
        NotificationCenter.Show(MediaActions.ActionConfig(action).label, result.message, result.ok ? "info" : "error", 5200)
    }

    static ScheduleDashboardOpen(*) {
        global TYPEMATE_READY
        if !TYPEMATE_READY {
            SetTimer(ObjBindMethod(this, "ScheduleDashboardOpen"), -150)
            return
        }

        SafeCall("Dashboard.Open", (*) => Dashboard.Open())
    }

    static ScheduleMediaLaunch(mediaPath, startSecond := -1, *) {
        global TYPEMATE_READY
        if !TYPEMATE_READY {
            SetTimer(() => this.ScheduleMediaLaunch(mediaPath, startSecond), -150)
            return
        }

        SafeCall("AppController.HandleMediaLaunch", ObjBindMethod(AppController, "HandleMediaLaunch", mediaPath, startSecond))
    }

    static ScheduleTranscribeLaunch(mediaPath, *) {
        global TYPEMATE_READY
        if !TYPEMATE_READY {
            SetTimer(() => this.ScheduleTranscribeLaunch(mediaPath), -150)
            return
        }

        mediaPath := Trim(mediaPath)
        if (mediaPath = "" || !FileExist(mediaPath)) {
            try NotificationCenter.Show("Авторасшифровка", "Не удалось прочитать выбранный файл.", "error", 4500)
            return
        }

        result := ""
        try result := JobManager.CreateFromPath(mediaPath, true)
        catch as err {
            AppErrorHandler.Report("AppBootstrap.ScheduleTranscribeLaunch", err)
            try NotificationCenter.Show("Авторасшифровка", "Не удалось начать: " err.Message, "error", 5500)
            return
        }

        try Dashboard.PostJobSummary()
        if !IsObject(result) {
            try NotificationCenter.Show("Авторасшифровка", "Не удалось добавить файл.", "error", 4500)
            return
        }
        if result.HasOwnProp("cancelled") && result.cancelled
            return
        if !result.ok {
            try NotificationCenter.Show("Авторасшифровка", result.message, "error", 5500)
            return
        }
        if result.HasOwnProp("message") && Trim(result.message) != ""
            try NotificationCenter.Show("Авторасшифровка", result.message, "success", 3600)
    }

    static ScheduleDeleteJob(jobId, *) {
        global TYPEMATE_READY
        if !TYPEMATE_READY {
            SetTimer(() => this.ScheduleDeleteJob(jobId), -150)
            return
        }

        if (jobId = "" || !JobManager.IsValidJobId(jobId))
            return

        result := SafeCall("JobManager.DeleteJob", (*) => JobManager.DeleteJob(jobId))
        try Dashboard.PostJobSummary()
        if IsObject(result) && result.ok {
            try NotificationCenter.Show("Запись удалена", "По запросу из VS Code после Sage.", "success")
        } else if IsObject(result) {
            try NotificationCenter.Show("Не удалось удалить", result.message, "error")
        }
    }

    static ScheduleJobAction(action, jobId, *) {
        global TYPEMATE_READY
        if !TYPEMATE_READY {
            SetTimer(() => this.ScheduleJobAction(action, jobId), -150)
            return
        }

        if !AppLaunch.IsAllowedJobActionSignal(action)
            return
        if (jobId = "" || !JobManager.IsValidJobId(jobId))
            return

        ; Same path as dashboard buttons (pause can pierce an in-flight polish).
        try DashboardBridge.HandleActionMessage(action, jobId)
        catch as err
            AppErrorHandler.Report("AppBootstrap.ScheduleJobAction", err)
    }
}
