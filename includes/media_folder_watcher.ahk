class MediaFolderWatcher {
    static section := "MediaWatcher"
    static initialized := false
    static enabled := false
    static watchFolder := ""
    static activeWatchFolder := ""
    static pendingCallback := ""
    static watchMask := 0x59 ; file name + size + last write + creation
    static stableDelayMs := 800
    static retryDelayMs := 120
    static scanIntervalMs := 3000
    static maxPendingAgeMs := 3600000
    static maxPipelineAttempts := 5
    static pipelineRetryBaseMs := 5000
    static pipelineRetryMaxMs := 300000
    static pending := Map()
    static queueOrder := []
    static startupSnapshot := Map()
    static completed := Map()
    static liveSignatures := Map()
    static pipelineActive := false
    static logPath := ""
    static supportedFormatsRevision := "mts-video-v1"
    static scanNewlySupportedExisting := false
    static intentEntryMigrationKey := "intentEntryMigration"

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.logPath := AppPaths.UserDataFile("media-watcher.log")
        this.MigrateToIntentEntry()
        this.enabled := this.ReadBool("enabled", false)
        this.watchFolder := this.NormalizeWatchFolder(this.ReadFolder("folder", this.DefaultWatchFolder()))
        previousFormatsRevision := IniRead(this.SettingsPath(), this.section, "supportedFormatsRevision", "")
        this.scanNewlySupportedExisting := previousFormatsRevision != this.supportedFormatsRevision
        this.pendingCallback := ObjBindMethod(this, "ProcessPending")
        this.initialized := true
        this.RefreshStartupSnapshot()
        IniWrite(this.supportedFormatsRevision, this.SettingsPath(), this.section, "supportedFormatsRevision")
        this.scanNewlySupportedExisting := false
        this.ApplyWatcher()
        this.Log("Init watchFolder=" this.watchFolder " enabled=" this.enabled " recursive=0")
    }

    static MigrateToIntentEntry() {
        if (IniRead(this.SettingsPath(), this.section, this.intentEntryMigrationKey, "") = "1")
            return

        IniWrite("0", this.SettingsPath(), this.section, "enabled")
        IniWrite("1", this.SettingsPath(), this.section, this.intentEntryMigrationKey)
        this.Log("Migrated autoscan default to off; use Explorer context menu or Add media")
    }

    static IsEnabled() {
        if !this.initialized
            this.Init()

        return this.enabled
    }

    static Folder() {
        if !this.initialized
            this.Init()

        return this.watchFolder
    }

    static SetEnabled(enabled) {
        if !this.initialized
            this.Init()

        this.enabled := !!enabled
        IniWrite(this.enabled ? "1" : "0", this.SettingsPath(), this.section, "enabled")
        if this.enabled
            this.RefreshStartupSnapshot()
        this.ApplyWatcher()
        this.Log("SetEnabled=" this.enabled)
        return this.enabled
    }

    static SetFolder(folderPath) {
        if !this.initialized
            this.Init()

        this.watchFolder := this.NormalizeWatchFolder(folderPath)
        IniWrite(this.watchFolder, this.SettingsPath(), this.section, "folder")
        this.RefreshStartupSnapshot()
        this.ApplyWatcher()
        this.Log("SetFolder=" this.watchFolder)
        return this.watchFolder
    }

    static ChooseFolder() {
        if !this.initialized
            this.Init()

        selectedPath := ""
        try {
            try Dashboard.BeginNativeDialog()
            selectedPath := DirSelect(this.watchFolder, 0, "Выберите папку для автосканирования медиафайлов")
        } finally {
            try Dashboard.EndNativeDialog()
        }
        if (selectedPath = "")
            return { ok: false, message: "Папка не выбрана.", watchFolder: this.watchFolder }

        this.SetFolder(selectedPath)
        return { ok: true, message: "Папка автосканирования выбрана.", watchFolder: this.watchFolder }
    }

    static OpenFolder() {
        if !this.initialized
            this.Init()

        if !DirExist(this.watchFolder)
            return { ok: false, message: "Папка автосканирования не найдена.", watchFolder: this.watchFolder }

        try {
            Run('"' this.watchFolder '"')
            return { ok: true, message: "Папка автосканирования открыта.", watchFolder: this.watchFolder }
        } catch as err {
            return { ok: false, message: "Не удалось открыть папку: " err.Message, watchFolder: this.watchFolder }
        }
    }

    static ResetToDefaults() {
        if !this.initialized
            this.Init()

        this.enabled := false
        this.watchFolder := this.NormalizeWatchFolder(this.DefaultWatchFolder())
        IniWrite("0", this.SettingsPath(), this.section, "enabled")
        IniWrite(this.watchFolder, this.SettingsPath(), this.section, "folder")
        IniWrite("1", this.SettingsPath(), this.section, this.intentEntryMigrationKey)
        this.RefreshStartupSnapshot()
        this.ApplyWatcher()
        this.Log("ResetToDefaults watchFolder=" this.watchFolder)
        return true
    }

    static ApplyWatcher() {
        this.StopWatcher()

        if !this.enabled || !DirExist(this.watchFolder)
            return false

        watched := WatchFolder(this.watchFolder, MediaFolderWatcher_OnFolderChange, false, this.watchMask)
        if watched
            this.activeWatchFolder := this.watchFolder

        this.Log("ApplyWatcher watchFolder=" this.watchFolder " watchFolderActive=" watched)
        if !watched
            this.Log("WatchFolder unavailable; periodic scan remains active as fallback.")
        this.SchedulePeriodicScan()
        SetTimer(MediaFolderWatcher_OnInitialScan, -250)
        return watched
    }

    static StopWatcher() {
        if (this.activeWatchFolder != "") {
            try WatchFolder(this.activeWatchFolder, "**DEL")
            this.activeWatchFolder := ""
        }

        if IsObject(this.pendingCallback)
            SetTimer(this.pendingCallback, 0)
        SetTimer(MediaFolderWatcher_OnScan, 0)
        SetTimer(MediaFolderWatcher_OnInitialScan, 0)
    }

    static SchedulePeriodicScan() {
        if this.enabled
            SetTimer(MediaFolderWatcher_OnScan, this.scanIntervalMs)
        else
            SetTimer(MediaFolderWatcher_OnScan, 0)
    }

    static Scan(*) {
        if !this.enabled
            return

        if !DirExist(this.watchFolder) {
            this.Log("Scan skipped; watch folder missing: " this.watchFolder)
            return
        }

        present := Map()
        discovered := 0
        Loop Files this.watchFolder "\*.*", "F" {
            if !this.IsMediaFile(A_LoopFileFullPath)
                continue

            key := this.PathKey(A_LoopFileFullPath)
            if (key = "")
                continue

            signature := this.FileSignature(A_LoopFileFullPath)
            if !IsObject(signature)
                continue

            present[key] := true
            previousSignature := this.liveSignatures.Has(key) ? this.liveSignatures[key] : ""
            this.liveSignatures[key] := signature

            if !IsObject(previousSignature) || !this.SameSignature(previousSignature, signature) {
                this.QueueCandidate(A_LoopFileFullPath)
                discovered += 1
            } else if this.pending.Has(key) && !this.completed.Has(key) {
                this.SchedulePending()
            }
        }

        this.PruneMissingPaths(present)
        if (discovered > 0)
            this.Log("Scan discovered=" discovered " pending=" this.pending.Count " queue=" this.queueOrder.Length)
    }

    static OnFolderChange(folder, changes) {
        if !this.initialized
            this.Init()

        if !this.enabled || !this.IsPathInWatchFolder(folder)
            return

        for _, change in changes {
            if change.IsDir
                continue

            if (change.OldName != "")
                this.ForgetPath(change.OldName)

            if (change.Name = "")
                continue

            if (change.Action = 2) {
                this.ForgetPath(change.Name)
                continue
            }

            if !this.IsPathInWatchFolder(change.Name)
                continue

            this.Log("WatchFolder event path=" change.Name)
            this.QueueCandidate(change.Name)
        }
    }

    static NewCandidate(path, now) {
        return {
            path: path,
            firstSeen: now,
            updatedAt: now,
            stableSince: 0,
            signature: "",
            failures: 0,
            nextRetryAt: 0,
            lastError: ""
        }
    }

    static QueueCandidate(path) {
        if !this.IsMediaFile(path)
            return

        if !this.IsPathInWatchFolder(path)
            return

        key := this.PathKey(path)
        if (key = "")
            return

        now := A_TickCount
        if this.pending.Has(key) {
            candidate := this.pending[key]
            candidate.path := path
            candidate.updatedAt := now
        } else {
            this.pending[key] := this.NewCandidate(path, now)
            this.EnqueueKey(key)
        }

        this.SchedulePending(0)
    }

    static EnqueueKey(key) {
        if (key = "")
            return

        for _, existingKey in this.queueOrder {
            if (existingKey = key)
                return
        }

        this.queueOrder.Push(key)
    }

    static DequeueKey(key) {
        if (key = "")
            return

        updated := []
        for _, existingKey in this.queueOrder {
            if (existingKey != key)
                updated.Push(existingKey)
        }
        this.queueOrder := updated
    }

    static QueueHeadKey() {
        for _, key in this.queueOrder {
            if this.pending.Has(key)
                return key
        }
        return ""
    }

    static SchedulePending(delayMs := "") {
        if !IsObject(this.pendingCallback)
            this.pendingCallback := ObjBindMethod(this, "ProcessPending")

        if (delayMs = 0)
            SetTimer(this.pendingCallback, -1)
        else if (delayMs = "")
            SetTimer(this.pendingCallback, -this.retryDelayMs)
        else
            SetTimer(this.pendingCallback, -Max(1, delayMs))
    }

    static ProcessPending(*) {
        if !this.enabled {
            this.pending := Map()
            this.queueOrder := []
            return
        }

        if this.pipelineActive {
            this.SchedulePending(250)
            return
        }

        now := A_TickCount
        retry := false
        removeKeys := []

        for key, candidate in this.pending {
            result := this.EvaluateCandidate(key, candidate, now, false)
            if (result = "remove")
                removeKeys.Push(key)
        }

        for _, key in removeKeys
            this.RemovePendingKey(key)

        headKey := this.QueueHeadKey()
        if (headKey != "") {
            candidate := this.pending[headKey]
            result := this.EvaluateCandidate(headKey, candidate, now, true)
            if (result = "start") {
                outcome := this.StartPipelineForFile(candidate.path, candidate.signature)
                if (outcome.done) {
                    this.RemovePendingKey(headKey)
                } else if (outcome.exhausted) {
                    this.completed[headKey] := candidate.signature
                    this.RemovePendingKey(headKey)
                } else {
                    this.SchedulePipelineRetry(candidate, outcome.message, now)
                    retry := true
                }
            } else if (result = "retry") {
                retry := true
            }
        }

        if (retry && this.pending.Count) {
            delayMs := this.retryDelayMs
            for _, candidate in this.pending {
                if (candidate.nextRetryAt > now)
                    delayMs := Max(delayMs, candidate.nextRetryAt - now)
            }
            this.SchedulePending(Min(delayMs, this.pipelineRetryMaxMs))
        }
    }

    static RemovePendingKey(key) {
        if this.pending.Has(key)
            this.pending.Delete(key)
        this.DequeueKey(key)
    }

    static EvaluateCandidate(key, candidate, now, allowStart) {
        path := candidate.path
        if (now - candidate.firstSeen > this.maxPendingAgeMs)
            return "remove"

        if (candidate.nextRetryAt > 0 && now < candidate.nextRetryAt)
            return "retry"

        if !FileExist(path) {
            this.ForgetPath(path)
            return "remove"
        }

        signature := this.FileSignature(path)
        if !IsObject(signature)
            return "retry"

        if this.completed.Has(key) && this.SameSignature(this.completed[key], signature)
            return "remove"

        if this.startupSnapshot.Has(key) {
            if this.SameSignature(this.startupSnapshot[key], signature)
                return "remove"
            this.startupSnapshot.Delete(key)
        }

        if !IsObject(candidate.signature) || !this.SameSignature(candidate.signature, signature) {
            candidate.signature := signature
            candidate.stableSince := now
            candidate.failures := 0
            candidate.nextRetryAt := 0
            candidate.lastError := ""
            return "retry"
        }

        if (now - candidate.stableSince < this.stableDelayMs)
            return "retry"

        if !this.IsAvailable(path)
            return "retry"

        return allowStart ? "start" : "retry"
    }

    static SchedulePipelineRetry(candidate, message, now) {
        candidate.failures += 1
        candidate.lastError := message != "" ? message : "Не удалось добавить медиа."
        exponent := Min(candidate.failures - 1, 6)
        delayMs := Min(this.pipelineRetryMaxMs, this.pipelineRetryBaseMs * (2 ** exponent))
        candidate.nextRetryAt := now + delayMs
        this.Log("Pipeline retry scheduled path=" candidate.path " attempt=" candidate.failures "/" this.maxPipelineAttempts
            " delayMs=" delayMs " message=" candidate.lastError)
    }

    static StartPipelineForFile(path, signature) {
        if this.pipelineActive
            return { done: false, exhausted: false, message: "Pipeline already active." }

        this.pipelineActive := true
        key := this.PathKey(path)
        try {
            SplitPath(path, &fileName)
            this.Log("StartPipelineForFile path=" path " queueRemaining=" Max(0, this.queueOrder.Length - 1))
            result := JobManager.CreateFromPath(path, false, "Найден автоматически")
            if (IsObject(result) && result.HasOwnProp("cancelled") && result.cancelled) {
                this.completed[key] := signature
                this.Log("Pipeline cancelled path=" path)
                return { done: true, exhausted: false, message: result.message }
            }

            if (IsObject(result) && result.ok) {
                this.completed[key] := signature
                sourceLabel := this.IsDesktopFolder(this.watchFolder) ? "Рабочий стол" : "Папка автосканирования"
                try NotificationCenter.Show("Расшифровка запущена",
                    fileName " · " sourceLabel, "success")
                try Dashboard.PostJobSummary()
                this.Log("Pipeline started path=" path " message=" result.message)
                return { done: true, exhausted: false, message: result.message }
            }

            message := IsObject(result) && result.HasOwnProp("message") ? result.message : "Не удалось добавить медиа."
            candidate := this.pending.Has(key) ? this.pending[key] : ""
            attempts := IsObject(candidate) ? candidate.failures + 1 : 1
            if (attempts >= this.maxPipelineAttempts) {
                this.Log("Pipeline abandoned path=" path " message=" message)
                try NotificationCenter.Show("Автозапуск остановлен",
                    fileName ": " message " Файл пропущен после " this.maxPipelineAttempts " попыток.", "error", 7200)
                return { done: false, exhausted: true, message: message }
            }

            this.Log("Pipeline failed path=" path " attempt=" attempts "/" this.maxPipelineAttempts " message=" message)
            if (attempts = 1)
                try NotificationCenter.Show("Не удалось добавить медиа", message " · повтор позже.", "error")
            return { done: false, exhausted: false, message: message }
        } catch as err {
            message := err.Message
            candidate := this.pending.Has(key) ? this.pending[key] : ""
            attempts := IsObject(candidate) ? candidate.failures + 1 : 1
            this.Log("Pipeline exception path=" path " attempt=" attempts "/" this.maxPipelineAttempts " error=" message)
            if (attempts >= this.maxPipelineAttempts) {
                try NotificationCenter.Show("Автозапуск остановлен",
                    fileName ": " message " Файл пропущен после " this.maxPipelineAttempts " попыток.", "error", 7200)
                return { done: false, exhausted: true, message: message }
            }

            if (attempts = 1)
                try NotificationCenter.Show("Не удалось добавить медиа", message " · повтор позже.", "error")
            return { done: false, exhausted: false, message: message }
        } finally {
            this.pipelineActive := false
        }
    }

    static ForgetPath(path) {
        key := this.PathKey(path)
        if (key = "")
            return

        this.RemovePendingKey(key)
        if this.startupSnapshot.Has(key)
            this.startupSnapshot.Delete(key)
        if this.completed.Has(key)
            this.completed.Delete(key)
        if this.liveSignatures.Has(key)
            this.liveSignatures.Delete(key)
    }

    static IgnoreExistingPath(path) {
        if !this.initialized
            this.Init()

        if (path = "" || !FileExist(path))
            return false

        if !this.IsPathInWatchFolder(path)
            return false

        signature := this.FileSignature(path)
        if !IsObject(signature)
            return false

        key := this.PathKey(path)
        if (key = "")
            return false

        this.RemovePendingKey(key)
        this.completed[key] := signature
        return true
    }

    static PruneMissingPaths(present) {
        missing := []
        for key, _ in this.liveSignatures {
            if !present.Has(key)
                missing.Push(key)
        }

        for key in missing {
            pathHint := key
            this.liveSignatures.Delete(key)
            this.RemovePendingKey(key)
            if this.startupSnapshot.Has(key)
                this.startupSnapshot.Delete(key)
            if this.completed.Has(key)
                this.completed.Delete(key)
            this.Log("File removed from watch folder key=" pathHint)
        }
    }

    static RefreshStartupSnapshot() {
        this.pending := Map()
        this.queueOrder := []
        this.startupSnapshot := Map()
        this.completed := Map()
        this.liveSignatures := Map()

        if !DirExist(this.watchFolder)
            return

        Loop Files this.watchFolder "\*.*", "F" {
            if !this.IsMediaFile(A_LoopFileFullPath)
                continue

            if this.ShouldQueueExistingAfterFormatUpdate(A_LoopFileFullPath) {
                this.Log("Newly supported existing media will be queued path=" A_LoopFileFullPath)
                continue
            }

            signature := this.FileSignature(A_LoopFileFullPath)
            if !IsObject(signature)
                continue

            key := this.PathKey(A_LoopFileFullPath)
            if (key = "")
                continue

            this.startupSnapshot[key] := signature
            this.liveSignatures[key] := signature
        }

        this.Log("RefreshStartupSnapshot count=" this.startupSnapshot.Count)
    }

    static DefaultWatchFolder() {
        return this.NormalizeWatchFolder(A_Desktop)
    }

    static NormalizeWatchFolder(folderPath) {
        folderPath := Trim(folderPath)
        if (folderPath = "")
            folderPath := A_Desktop

        try folderPath := this.NormalizeExistingPath(folderPath)
        catch {
            folderPath := A_Desktop
            try folderPath := this.NormalizeExistingPath(folderPath)
        }

        return folderPath
    }

    static NormalizeExistingPath(path) {
        attributes := ""
        try attributes := FileGetAttrib(path)
        if !InStr(attributes, "D")
            throw Error("Watch folder is not a directory.")

        capacity := DllCall("GetLongPathNameW", "Str", path, "Ptr", 0, "UInt", 0, "UInt")
        if capacity {
            pathBuffer := Buffer(capacity * 2)
            written := DllCall("GetLongPathNameW", "Str", path, "Ptr", pathBuffer, "UInt", capacity, "UInt")
            if (written > 0 && written < capacity)
                path := StrGet(pathBuffer, written, "UTF-16")
        }

        return RTrim(path, "\")
    }

    static IsDesktopFolder(folderPath) {
        return this.PathKey(folderPath) = this.PathKey(this.DefaultWatchFolder())
    }

    static IsPathInWatchFolder(path) {
        watchKey := this.PathKey(this.watchFolder)
        pathKey := this.PathKey(path)
        if (watchKey = "" || pathKey = "")
            return false
        if (pathKey = watchKey)
            return true

        parentDir := ""
        try SplitPath(path, , &parentDir)
        if (parentDir = "")
            return false
        return this.PathKey(parentDir) = watchKey
    }

    static IsMediaFile(path) {
        return AppUtil.IsWatchableMediaFile(path)
    }

    static ShouldQueueExistingAfterFormatUpdate(path) {
        return this.scanNewlySupportedExisting && AppUtil.IsPlaybackConversionVideoFile(path)
    }

    static IsAvailable(path) {
        try {
            handle := DllCall("CreateFile"
                , "Str", path
                , "UInt", 0x80000000 ; GENERIC_READ
                , "UInt", 0x1 ; FILE_SHARE_READ only — reject writers still holding the file
                , "Ptr", 0
                , "UInt", 3 ; OPEN_EXISTING
                , "UInt", 0x80 ; FILE_ATTRIBUTE_NORMAL
                , "Ptr", 0
                , "Ptr")

            if (handle = -1)
                return false

            DllCall("CloseHandle", "Ptr", handle)
            return true
        }
        return false
    }

    static FileSignature(path) {
        try {
            return {
                size: FileGetSize(path),
                modified: FileGetTime(path, "M")
            }
        }
        return ""
    }

    static SameSignature(left, right) {
        return IsObject(left) && IsObject(right)
            && left.size = right.size
            && left.modified = right.modified
    }

    static ReadBool(key, defaultValue) {
        value := IniRead(this.SettingsPath(), this.section, key, defaultValue ? "1" : "0")
        enabled := value = "1"
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, key)
        return enabled
    }

    static ReadFolder(key, defaultValue) {
        value := Trim(IniRead(this.SettingsPath(), this.section, key, defaultValue))
        if (value = "")
            value := defaultValue

        IniWrite(value, this.SettingsPath(), this.section, key)
        return value
    }

    static PathKey(path) {
        return AppUtil.PathKey(path)
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static Log(message) {
        if (this.logPath = "")
            return

        line := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") " " message "`n"
        try FileAppend(line, this.logPath, "UTF-8")
    }
}

MediaFolderWatcher_OnFolderChange(folder, changes) {
    return MediaFolderWatcher.OnFolderChange(folder, changes)
}

MediaFolderWatcher_OnScan(*) {
    return MediaFolderWatcher.Scan()
}

MediaFolderWatcher_OnInitialScan(*) {
    return MediaFolderWatcher.Scan()
}
