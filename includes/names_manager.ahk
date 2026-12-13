class NamesManager {
    static namesPath := ""
    static namesFileSnapshot := ""
    static names := []
    static participantCount := 12
    static namesLockTimeoutMs := 1500
    static namesLockStaleSeconds := 10

    static Init() {
        DirCreate(AppPaths.PersistentUserDataDir())
        this.namesPath := AppPaths.NamesFile()
        this.names := this.LoadNames()
        legacyMigrationPending := this.LegacyMigrationPending()
        changed := this.PurgeLegacyDictionary()
        if this.SyncCustomParticipantsToCollection()
            changed := true
        if legacyMigrationPending && this.MergeLegacyNames()
            changed := true
        if changed
            this.SaveNames()
        if legacyMigrationPending
            this.MarkLegacyMigrationComplete()
    }

    static DefaultNames() {
        return [
            "Респондент 1", "Респондент 2", "Респондент 3",
            "Респондент 4", "Респондент 5", "Респондент 6",
            "Респондент 7", "Респондент 8", "Респондент 9",
            "Респондент 10", "Респондент 11", "Респондент 12"
        ]
    }

    static LegacyMigrationPending() {
        return !FileExist(AppPaths.NamesLegacyMigrationMarkerFile())
    }

    static MergeLegacyNames() {
        legacyPath := AppPaths.NamesLegacyFile()
        if (legacyPath = "" || StrLower(legacyPath) = StrLower(this.namesPath) || !FileExist(legacyPath))
            return false

        content := this.ReadStableNamesText(legacyPath)
        if !this.IsUsableNamesContent(content)
            return false

        legacyNames := this.NamesFromText(content)
        return this.AppendDictionaryNames(this.names, this.PersistentDictionaryNames(legacyNames))
    }

    static MarkLegacyMigrationComplete() {
        markerPath := AppPaths.NamesLegacyMigrationMarkerFile()
        markerText := "version=1`ncompletedAt=" FormatTime(A_NowUTC, "yyyy-MM-dd HH:mm:ss") " UTC`n"
        if !AppUtil.WriteTextAtomic(markerPath, markerText)
            throw Error("Не удалось завершить перенос старого словаря имен.")
    }

    static NamesFromText(content) {
        content := this.RepairLiteralNewlines(content)
        rawLines := StrSplit(StrReplace(content, "`r`n", "`n"), "`n", "`r")
        return this.NormalizeNamesArray(rawLines)
    }

    ; The persistent dictionary includes both explicit collection rows and
    ; custom participant slots. This makes a name durable as soon as it was
    ; assigned through Ctrl+number, even if the participant is reset later.
    static PersistentDictionaryNames(names) {
        result := []
        seen := Map()
        defaultNames := this.DefaultNames()

        if !IsObject(names)
            return result

        Loop Min(defaultNames.Length, names.Length) {
            name := this.PrepareName(names[A_Index], "")
            if (name = "" || name = defaultNames[A_Index])
                continue
            this.PushUniqueName(result, seen, name)
        }

        if (names.Length > defaultNames.Length) {
            Loop names.Length - defaultNames.Length
                this.PushUniqueName(result, seen, names[defaultNames.Length + A_Index])
        }
        return result
    }

    static AppendDictionaryNames(target, dictionaryNames, excludedKeys := "") {
        if !IsObject(target) || !IsObject(dictionaryNames)
            return false

        defaultNames := this.DefaultNames()
        while target.Length < defaultNames.Length
            target.Push(defaultNames[target.Length + 1])

        seen := Map()
        if (target.Length > defaultNames.Length) {
            Loop target.Length - defaultNames.Length {
                key := this.NameKey(target[defaultNames.Length + A_Index])
                if (key != "")
                    seen[key] := true
            }
        }

        changed := false
        for rawName in dictionaryNames {
            name := this.PrepareName(rawName, "")
            key := this.NameKey(name)
            if (key = "" || seen.Has(key) || this.IsExcludedNameKey(excludedKeys, key))
                continue
            seen[key] := true
            target.Push(name)
            changed := true
        }
        return changed
    }

    static IsExcludedNameKey(excludedKeys, key) {
        return IsObject(excludedKeys) && excludedKeys.Has(key)
    }

    static EnsureLoaded() {
        if (this.namesPath = "") {
            DirCreate(AppPaths.PersistentUserDataDir())
            this.namesPath := AppPaths.NamesFile()
        }
        if (this.names.Length = 0)
            this.names := this.LoadNames()
        if (this.namesFileSnapshot = "")
            this.namesFileSnapshot := this.NamesFileStamp()
    }

    static LoadNames() {
        DirCreate(AppPaths.PersistentUserDataDir())

        defaultNames := this.DefaultNames()

        if !FileExist(this.namesPath) {
            backupContent := this.ReadStableNamesText(this.NamesBackupPath())
            if this.IsUsableNamesContent(backupContent) {
                recoveredNames := this.NamesFromText(backupContent)
                oldNames := this.names
                this.names := recoveredNames
                this.SaveNames(false)
                this.names := oldNames
                return recoveredNames
            }

            oldNames := this.names
            this.names := defaultNames.Clone()
            this.SaveNames(false)
            this.names := oldNames
            return defaultNames
        }

        content := this.ReadStableNamesText(this.namesPath)
        recoveredFromBackup := false
        if !this.IsUsableNamesContent(content) {
            backupContent := this.ReadStableNamesText(this.NamesBackupPath())
            if this.IsUsableNamesContent(backupContent) {
                content := backupContent
                recoveredFromBackup := true
            }
        }
        content := this.RepairLiteralNewlines(content)
        rawLines := StrSplit(StrReplace(content, "`r`n", "`n"), "`n", "`r")
        expanded := rawLines.Length < defaultNames.Length
        namesArray := this.NormalizeNamesArray(rawLines)

        if expanded || recoveredFromBackup {
            oldNames := this.names
            this.names := namesArray
            ; Do not let an unusable primary overwrite the last valid backup.
            this.SaveNames(false)
            this.names := oldNames
        }

        this.namesFileSnapshot := this.NamesFileStamp()
        return namesArray
    }

    static RefreshExternalChanges(postDashboard := false) {
        this.EnsureLoaded()
        stamp := this.NamesFileStamp()
        if (stamp = "" || stamp = this.namesFileSnapshot)
            return false

        preservedDictionary := this.PersistentDictionaryNames(this.names)
        this.names := this.LoadNames()
        this.namesFileSnapshot := this.NamesFileStamp()

        changed := this.AppendDictionaryNames(this.names, preservedDictionary)
        if this.PurgeLegacyDictionary()
            changed := true
        if this.SyncCustomParticipantsToCollection()
            changed := true
        if changed
            this.SaveNames()

        if postDashboard && Dashboard.HasWindow() {
            ; Refresh the authoritative dictionary even while participant
            ; inputs contain an unsaved draft. The WebView keeps those drafts
            ; for passive snapshots and updates only their saved baseline.
            result := this.Snapshot(true, "")
            result.syncOnly := true
            result.preserveDrafts := true
            DashboardBridge.PostNamesResult(result)
        }
        return true
    }

    static GetName(index) {
        this.EnsureLoaded()

        if (index < 1 || index > this.names.Length)
            return "Респондент " index

        return this.names[index]
    }

    static ChangeName(i) {
        this.EnsureLoaded()
        targetHwnd := WinExist("A")
        assignmentFile := this.ActiveAssignmentFile(targetHwnd)
        name := Trim(NameInputDialog.Prompt(i, this.GetName(i), this.SuggestionNames()))
        if (name = "") {
            try NotificationCenter.Show("Добавление имени отменено", "Участник " i " без изменений.", "info")
            return
        }

        ; Делаем первую букву заглавной
        name := StrUpper(SubStr(name, 1, 1)) . SubStr(name, 2)
        duplicate := this.NameExistsElsewhere(name, i)
        this.names[i] := name
        if (name != this.DefaultNames()[i])
            this.EnsureInCollection(name)

        this.SaveNames(true, "", assignmentFile)
        message := "Имя участника сохранено."
        if (duplicate)
            message := "«" name "» уже есть в словаре. Участник обновлён."
        result := this.Snapshot(true, message)
        if (duplicate)
            result.duplicates := [name]
        ; Ctrl+number is an external update from the dashboard's perspective.
        ; Keep any participant draft that is currently being edited there.
        result.syncOnly := true
        result.preserveDrafts := true
        try Dashboard.PostNamesResult(result)

        message := "Участник " i " — " name
        if (duplicate)
            message .= ". Это имя уже используется."
        try NotificationCenter.Show("Участник сохранен", message, "success")
        this.MaybeInsertSavedNameAtVSCodeLineStart(targetHwnd, name)
    }

    static MaybeInsertSavedNameAtVSCodeLineStart(targetHwnd, name) {
        if !this.IsVSCodeWindow(targetHwnd)
            return false

        try WinActivate("ahk_id " targetHwnd)
        Sleep(35)

        if !WinActive("ahk_id " targetHwnd)
            return false

        return this.RequestVSCodeLineStartInsert(name ": ")
    }

    static IsVSCodeWindow(hwnd) {
        if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
            return false

        try return WinGetProcessName("ahk_id " hwnd) = "Code.exe"
        return false
    }

    static ActiveAssignmentFile(hwnd := 0) {
        editor := this.IsVSCodeWindow(hwnd) ? hwnd : WinActive("ahk_exe Code.exe")
        if editor {
            try return this.AssignmentFileFromTitle(WinGetTitle("ahk_id " editor))
            return ""
        }

        candidate := ""
        for window in WinGetList("ahk_exe Code.exe") {
            try file := this.AssignmentFileFromTitle(WinGetTitle("ahk_id " window))
            catch
                continue
            if (file = "")
                continue
            if (candidate != "")
                return ""
            candidate := file
        }
        return candidate
    }

    static AssignmentFileFromTitle(title) {
        if !RegExMatch(title, "i)^\s*(?:[●•]\s*)?(?:[0-9]+:\s*)?([^\r\n]+?\.txt)(?: - .*)?$", &match)
            return ""
        file := Trim(match[1])
        return RegExMatch(file, "i)^(?:names|typemate-participants(?:-[0-9]+)?)\.txt$") ? "" : file
    }

    static RequestVSCodeLineStartInsert(text) {
        if (Trim(text) = "")
            return false

        id := A_NowUTC "-" A_TickCount "-" Random(100000, 999999)
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' AppUtil.JsonEscape(id) '",'
        json .= '"text":"' AppUtil.JsonEscape(text) '",'
        json .= '"requestedAt":' this.UnixTimeMillis()
        json .= "}"

        return AppUtil.WriteTextAtomic(AppPaths.UserDataFile("vscode-line-start-insert-request.json"), json, "UTF-8")
    }

    static UnixTimeMillis() {
        return (DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000) + A_MSec
    }

    static GivenNamesJson() {
        static json := ""
        if (json != "")
            return json
        path := AppPaths.GivenNamesPath()
        if !FileExist(path)
            return '""'
        try json := '"' AppUtil.JsonEscape(Trim(FileRead(path, "UTF-8"))) '"'
        return json != "" ? json : '""'
    }

    static SuggestionNames() {
        this.EnsureLoaded()
        result := []
        seen := Map()
        defaultNames := this.DefaultNames()

        Loop Min(defaultNames.Length, this.names.Length) {
            name := this.names[A_Index]
            if (name = defaultNames[A_Index])
                continue
            this.PushUniqueName(result, seen, name)
        }

        for entry in this.CollectionEntries()
            this.PushUniqueName(result, seen, entry.name)

        return result
    }

    static PushUniqueName(result, seen, name) {
        name := Trim(name)
        if (name = "")
            return

        key := this.NameKey(name)
        if seen.Has(key)
            return

        seen[key] := true
        result.Push(name)
    }

    static Entries() {
        this.EnsureLoaded()
        defaultNames := this.DefaultNames()
        entries := []

        Loop defaultNames.Length {
            index := A_Index
            name := index <= this.names.Length ? this.names[index] : defaultNames[index]
            entries.Push({
                index: index,
                key: this.KeyLabel(index),
                name: name,
                defaultName: defaultNames[index],
                isCustom: name != defaultNames[index]
            })
        }

        return entries
    }

    static CollectionEntries() {
        this.EnsureLoaded()
        entries := []
        startIndex := this.DefaultNames().Length + 1
        if (this.names.Length < startIndex)
            return entries

        Loop this.names.Length - startIndex + 1 {
            name := this.names[startIndex + A_Index - 1]
            if (Trim(name) = "")
                continue
            entries.Push({
                index: A_Index,
                name: name
            })
        }
        return entries
    }

    static CustomCount() {
        count := 0
        for entry in this.Entries() {
            if entry.isCustom
                count += 1
        }
        return count
    }

    static CollectionCount() {
        return this.CollectionEntries().Length
    }

    static StatusText() {
        count := this.CustomCount()
        collectionCount := this.CollectionCount()
        participantText := count > 0 ? count " / " this.DefaultNames().Length " задано" : "Не заданы"
        if (collectionCount > 0)
            participantText .= " · словарь: " collectionCount
        return participantText
    }

    static LegendText() {
        text := ""
        for entry in this.Entries() {
            if !entry.isCustom
                continue
            text .= (text = "" ? "" : " | ") entry.key " - " entry.name
        }
        return text
    }

    static Snapshot(ok := true, message := "") {
        this.EnsureLoaded()
        return {
            ok: ok,
            message: message,
            names: this.Entries(),
            status: this.StatusText(),
            legend: this.LegendText(),
            path: this.namesPath,
            collection: this.CollectionEntries(),
            collectionCount: this.CollectionCount()
        }
    }

    static SetNamesFromText(text, assignmentFile := unset) {
        this.EnsureLoaded()
        preservedDictionary := this.PersistentDictionaryNames(this.names)
        if (SubStr(text, 1, 1) = Chr(0xFEFF))
            text := SubStr(text, 2)
        text := this.RepairLiteralNewlines(text)
        incoming := StrSplit(StrReplace(text, "`r`n", "`n"), "`n", "`r")
        this.names := this.NormalizeNamesArray(incoming)
        this.AppendDictionaryNames(this.names, preservedDictionary)
        this.SyncCustomParticipantsToCollection()
        this.SaveNames(true, "", assignmentFile?)
        return this.Snapshot(true, "Имена участников сохранены.")
    }

    static UpdateParticipant(index, name) {
        this.EnsureLoaded()
        defaultNames := this.DefaultNames()
        if (index < 1 || index > defaultNames.Length)
            return this.Snapshot(false, "Неизвестный номер участника.")

        while this.names.Length < defaultNames.Length
            this.names.Push(defaultNames[this.names.Length + 1])

        cleaned := this.CleanNameInput(name)
        if (cleaned = "" && Trim(name) != "")
            return this.Snapshot(false, "Введите имя участника.")
        name := this.PrepareName(cleaned, defaultNames[index])
        duplicate := (name != defaultNames[index]) && this.NameExistsElsewhere(name, index)
        this.names[index] := name
        if (name != defaultNames[index])
            this.EnsureInCollection(name)
        this.SaveNames()
        message := "Имя участника сохранено."
        if (duplicate)
            message := "«" name "» уже есть в словаре. Участник обновлён."
        result := this.Snapshot(true, message)
        if (duplicate)
            result.duplicates := [name]
        return result
    }

    static AddCollectionNames(text) {
        this.EnsureLoaded()
        text := this.RepairLiteralNewlines(text)
        if (SubStr(text, 1, 1) = Chr(0xFEFF))
            text := SubStr(text, 2)

        added := 0
        duplicates := []
        seenInBatch := Map()
        for raw in StrSplit(StrReplace(text, "`r`n", "`n"), "`n", "`r") {
            normalized := StrReplace(StrReplace(Trim(raw), ";", ","), "`t", ",")
            for part in StrSplit(normalized, ",") {
                name := this.PrepareName(this.CleanNameInput(part), "")
                if (name = "")
                    continue

                key := this.NameKey(name)
                if seenInBatch.Has(key) {
                    duplicates.Push(name)
                    continue
                }
                seenInBatch[key] := true

                if this.HasName(name) {
                    duplicates.Push(name)
                    continue
                }

                this.names.Push(name)
                added += 1
            }
        }

        duplicates := this.UniqueNames(duplicates)
        message := this.AddCollectionResultMessage(added, duplicates)
        result := this.Snapshot(added > 0, message)
        if (duplicates.Length > 0)
            result.duplicates := duplicates
        if (added > 0)
            this.SaveNames()
        return result
    }

    static RemoveCollectionName(name) {
        this.EnsureLoaded()
        key := this.NameKey(name)
        startIndex := this.DefaultNames().Length + 1
        removed := false

        index := startIndex
        while index <= this.names.Length {
            if (this.NameKey(this.names[index]) = key) {
                this.names.RemoveAt(index)
                removed := true
            } else {
                index += 1
            }
        }

        if !removed
            return this.Snapshot(false, "Имя не найдено в словаре.")

        excludedKeys := Map(key, true)
        this.SaveNames(true, excludedKeys)
        return this.Snapshot(true, "Имя удалено из словаря.")
    }

    static RenameCollectionName(oldName, newName) {
        this.EnsureLoaded()
        oldName := this.PrepareName(oldName, "")
        newName := this.PrepareName(this.CleanNameInput(newName), "")
        if (newName = "")
            return this.Snapshot(false, "Имя не может быть пустым.")

        oldKey := this.NameKey(oldName)
        newKey := this.NameKey(newName)
        if (oldKey = "")
            return this.Snapshot(false, "Имя не найдено.")

        if (oldKey = newKey)
            return this.Snapshot(true, "")

        hasOld := false
        for entry in this.names {
            if (this.NameKey(entry) = oldKey) {
                hasOld := true
                break
            }
        }
        if !hasOld
            return this.Snapshot(false, "Имя не найдено.")

        for entry in this.names {
            if (this.NameKey(entry) = newKey && this.NameKey(entry) != oldKey)
                return this.Snapshot(false, "Такое имя уже есть в списке.")
        }

        renamed := false
        Loop this.names.Length {
            if (this.NameKey(this.names[A_Index]) = oldKey) {
                this.names[A_Index] := newName
                renamed := true
            }
        }

        if !renamed
            return this.Snapshot(false, "Имя не найдено.")

        excludedKeys := Map(oldKey, true)
        this.SaveNames(true, excludedKeys)
        return this.Snapshot(true, "Имя обновлено.")
    }

    static PurgeLegacyDictionary() {
        this.EnsureLoaded()
        defaultNames := this.DefaultNames()
        participantNames := []
        Loop defaultNames.Length {
            value := A_Index <= this.names.Length ? this.names[A_Index] : ""
            participantNames.Push(this.PrepareName(value, defaultNames[A_Index]))
        }

        seen := Map()
        for name in participantNames
            seen[this.NameKey(name)] := true

        if (this.names.Length > defaultNames.Length) {
            Loop this.names.Length - defaultNames.Length {
                raw := this.names[defaultNames.Length + A_Index]
                name := this.PrepareName(raw, "")
                key := this.NameKey(name)
                if (key = "" || seen.Has(key))
                    continue
                seen[key] := true
                participantNames.Push(name)
            }
        }

        if this.NamesEqual(this.names, participantNames)
            return false

        this.names := participantNames
        return true
    }

    static SyncCustomParticipantsToCollection(excludedKeys := "") {
        defaultNames := this.DefaultNames()
        changed := false
        Loop Min(defaultNames.Length, this.names.Length) {
            if (this.names[A_Index] = defaultNames[A_Index])
                continue
            if this.IsExcludedNameKey(excludedKeys, this.NameKey(this.names[A_Index]))
                continue
            changed := this.EnsureInCollection(this.names[A_Index]) || changed
        }
        return changed
    }

    static IsInCollection(name) {
        return this.CollectionIndex(name) > 0
    }

    static CollectionIndex(name) {
        this.EnsureLoaded()
        key := this.NameKey(name)
        startIndex := this.DefaultNames().Length + 1
        if (this.names.Length < startIndex)
            return 0

        Loop this.names.Length - startIndex + 1 {
            index := startIndex + A_Index - 1
            if (this.NameKey(this.names[index]) = key)
                return index
        }
        return 0
    }

    static EnsureInCollection(name) {
        name := this.PrepareName(name, "")
        if (name = "" || this.IsInCollection(name))
            return false

        this.names.Push(name)
        return true
    }

    static HasName(name) {
        return this.NameExistsElsewhere(name, 0)
    }

    static NameExistsElsewhere(name, exceptIndex := 0) {
        key := this.NameKey(name)
        if (key = "")
            return false

        Loop this.names.Length {
            if (exceptIndex > 0 && A_Index = exceptIndex)
                continue
            if (this.NameKey(this.names[A_Index]) = key)
                return true
        }
        return false
    }

    static UniqueNames(names) {
        result := []
        seen := Map()
        for name in names {
            key := this.NameKey(name)
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            result.Push(name)
        }
        return result
    }

    static NamesEqual(left, right) {
        if !IsObject(left) || !IsObject(right)
            return false
        if (left.Length != right.Length)
            return false

        Loop left.Length {
            if (left[A_Index] != right[A_Index])
                return false
        }
        return true
    }

    static AddCollectionResultMessage(added, duplicates) {
        duplicateCount := duplicates.Length
        if (added <= 0 && duplicateCount <= 0)
            return "Введите одно или несколько имён."

        message := added > 0 ? "Добавлено имен: " added "." : ""
        if (duplicateCount > 0) {
            preview := this.DuplicateNamesPreview(duplicates)
            duplicateMessage := added > 0
                ? "Уже в словаре: " preview "."
                : "Такие имена уже есть в словаре: " preview "."
            message := message = "" ? duplicateMessage : message " " duplicateMessage
        }
        return message
    }

    static DuplicateNamesPreview(duplicates, maxCount := 5) {
        preview := ""
        maxCount := Max(1, maxCount)
        Loop Min(duplicates.Length, maxCount) {
            if (A_Index > 1)
                preview .= ", "
            preview .= "«" duplicates[A_Index] "»"
        }
        if (duplicates.Length > maxCount)
            preview .= " и ещё " (duplicates.Length - maxCount)
        return preview
    }

    static BootstrapJson() {
        this.EnsureLoaded()
        json := '{"collection":['
        first := true
        for entry in this.CollectionEntries() {
            json .= (first ? "" : ",") '{"name":"' AppUtil.JsonEscape(entry.name) '"}'
            first := false
        }
        json .= '],"collectionCount":' this.CollectionCount() ',"referenceNames":' this.GivenNamesJson() '}'
        return json
    }

    static RepairLiteralNewlines(text) {
        if (Type(text) != "String" || text = "")
            return text
        if InStr(text, "`n")
            return text
        if InStr(text, "\n")
            return StrReplace(text, "\n", "`n")
        return text
    }

    static ResetName(index) {
        this.EnsureLoaded()
        defaultNames := this.DefaultNames()
        if (index < 1 || index > defaultNames.Length)
            return this.Snapshot(false, "Неизвестный номер участника.")

        while this.names.Length < defaultNames.Length
            this.names.Push(defaultNames[this.names.Length + 1])

        this.names[index] := defaultNames[index]
        this.SaveNames()
        return this.Snapshot(true, "Участник " index " сброшен.")
    }

    static ResetAll() {
        result := this.SetNamesFromText(this.NamesContent(this.DefaultNames()))
        result.message := "Имена участников сброшены."
        return result
    }

    static ImportFromFile() {
        selectedPath := ""
        try {
            try Dashboard.BeginNativeDialog()
            selectedPath := FileSelect(1, , "Импорт участников из TXT", "Текст (*.txt)")
        } finally {
            try Dashboard.EndNativeDialog()
        }
        if (selectedPath = "")
            return this.Snapshot(false, "Файл не выбран.")

        try {
            if !FileExist(selectedPath)
                return this.Snapshot(false, "Файл не найден.")

            return this.ImportAssignments(FileRead(selectedPath, "UTF-8"))
        } catch as err {
            return this.Snapshot(false, "Не удалось импортировать имена: " err.Message)
        }
    }

    static ImportAssignments(content) {
        ; Older TXT files may contain the personal dictionary after the last shortcut.
        defaults := this.DefaultNames()
        rows := StrSplit(StrReplace(this.RepairLiteralNewlines(content), "`r`n", "`n"), ["`r", "`n"], , defaults.Length + 1)
        if (rows.Length > defaults.Length)
            rows.Pop()
        for index, row in rows {
            if RegExMatch(RegExReplace(Trim(row), "[:：]+$"), "[:：" Chr(0xFFFD) "]")
                return this.Snapshot(false, "Проверьте строку " index ". В каждой строке должно быть только имя участника.")
        }
        assignments := this.NormalizeNamesArray(rows)
        if (this.AssignmentText(assignments) = this.AssignmentText(defaults))
            return this.Snapshot(false, "В файле нет назначенных участников. Текущие имена сохранены.")
        result := this.SetNamesFromText(this.AssignmentText(assignments))
        result.message := "Имена участников импортированы."
        return result
    }

    static ExportToFile(versionId := "") {
        this.RefreshExternalChanges()
        names := this.names
        if (versionId != "") {
            versionContent := this.ReadStableNamesText(this.HistoryVersionPath(versionId))
            if !this.IsUsableNamesContent(versionContent)
                return this.Snapshot(false, "Эта версия недоступна.")
            names := this.NamesFromText(versionContent)
        }
        if (this.AssignmentText(names) = this.AssignmentText(this.DefaultNames()))
            return this.Snapshot(false, "Для экспорта назначьте хотя бы одно имя участника.")
        defaultPath := A_Desktop "\typemate-participants" (versionId = "" ? "" : "-" SubStr(versionId, 1, 13)) ".txt"
        selectedPath := ""
        try {
            try Dashboard.BeginNativeDialog()
            selectedPath := FileSelect("S", defaultPath, "Экспорт участников в TXT", "Текст (*.txt)")
        } finally {
            try Dashboard.EndNativeDialog()
        }
        if (selectedPath = "")
            return this.Snapshot(false, "Файл не выбран.")

        SplitPath(selectedPath, , , &ext)
        if (ext = "")
            selectedPath .= ".txt"

        return this.ExportAssignments(selectedPath, names)
    }

    static ExportAssignments(selectedPath, names) {
        try {
            if (selectedPath = this.namesPath || selectedPath = this.NamesBackupPath()
                || selectedPath = this.NamesLockPath() || selectedPath = this.namesPath ".context"
                || InStr(selectedPath, this.namesPath ".history\") = 1)
                return this.Snapshot(false, "Выберите отдельный файл для экспорта участников.")
            ; Blank rows keep each name on its shortcut, including a leading gap.
            rows := []
            for index, defaultName in this.DefaultNames() {
                name := names.Length >= index ? names[index] : ""
                rows.Push(name = defaultName ? "" : name)
            }
            content := RTrim(this.NamesContent(rows), "`r`n")
            if (content = "")
                return this.Snapshot(false, "Для экспорта назначьте хотя бы одно имя участника.")
            if !AppUtil.WriteTextAtomic(selectedPath, content "`n")
                throw Error("Не удалось записать файл с назначениями.")
            return this.Snapshot(true, "Назначенные имена сохранены в TXT.")
        } catch as err {
            return this.Snapshot(false, "Не удалось экспортировать имена: " err.Message)
        }
    }

    static AssignmentText(names) {
        assignments := []
        for index, defaultName in this.DefaultNames()
            assignments.Push(this.PrepareName(names.Length >= index ? names[index] : "", defaultName))
        return this.NamesContent(assignments)
    }

    static AssignmentPayload(names, source := "") {
        return this.AssignmentText(names) (source != "" ? "`nsource=" source : "")
    }

    static AssignmentSourceFromPayload(content) {
        lines := StrSplit(content, "`n", "`r")
        sourceIndex := this.DefaultNames().Length + 1
        if (lines.Length = sourceIndex && RegExMatch(lines[sourceIndex], "i)^source=([^\r\n]+\.txt)$", &match))
            return match[1]
        return ""
    }

    static SaveHistoryVersion(previousNames, source := "") {
        id := this.UnixTimeMillis() "-" ProcessExist() "-" Random(100000, 999999)
        if !AppUtil.WriteTextAtomic(this.HistoryVersionPath(id), this.AssignmentPayload(previousNames, source), "UTF-8-RAW", 6, true)
            throw Error("Не удалось сохранить предыдущие назначения в истории.")
    }

    static HistoryVersionPath(id) {
        return RegExMatch(id, "^[0-9]{13}-[0-9]+-[0-9]+$") ? this.namesPath ".history\" id ".txt" : ""
    }

    static HistoryEntries() {
        this.EnsureLoaded()
        ids := ""
        Loop Files this.namesPath ".history\*.txt", "F" {
            id := SubStr(A_LoopFileName, 1, -4)
            if (this.HistoryVersionPath(id) != "")
                ids .= (ids = "" ? "" : "`n") id
        }

        entries := []
        for id in StrSplit(Sort(ids, "R"), "`n") {
            content := this.ReadStableNamesText(this.HistoryVersionPath(id))
            if !this.IsUsableNamesContent(content)
                continue
            names := this.NamesFromText(content)
            labels := []
            for index, defaultName in this.DefaultNames() {
                if (names[index] != defaultName)
                    labels.Push(this.KeyLabel(index) ": " names[index])
            }
            source := this.AssignmentSourceFromPayload(content)
            SplitPath(source, &fileName)
            entries.Push({ id: id, time: Integer(SubStr(id, 1, 13)), labels: labels, fileName: fileName, source: source })
        }
        return entries
    }

    static RestoreHistoryVersion(id) {
        this.EnsureLoaded()
        content := this.ReadStableNamesText(this.HistoryVersionPath(id))
        if !this.IsUsableNamesContent(content)
            return this.Snapshot(false, "Эта версия недоступна.")
        source := this.ActiveAssignmentFile()
        if (source = "")
            source := this.AssignmentSourceFromPayload(content)
        result := this.SetNamesFromText(this.AssignmentText(this.NamesFromText(content)), source)
        result.message := "Назначения восстановлены."
        return result
    }

    static OpenNamesFile() {
        this.EnsureLoaded()
        try {
            this.SaveNames()
            content := FileRead(this.namesPath, "UTF-8")
            result := this.Snapshot(true, "Список участников открыт в дашборде.")
            result.textView := {
                title: "Список участников",
                description: "Первые 12 строк — быстрые участники. Остальные строки — словарь имен для подсказок и автокапитализации.",
                path: this.namesPath,
                content: content,
                emptyText: "Список участников пуст."
            }
            return result
        } catch as err {
            return this.Snapshot(false, "Не удалось открыть файл имен: " err.Message)
        }
    }

    static CleanNameInput(value) {
        value := RegExReplace(value, "[\p{Pd}−]", "-")
        value := RegExReplace(value, "[\s\p{Zs}]+", " ")
        value := Trim(RegExReplace(value, "[^\p{L}\p{M}\p{Nd} -]"))
        return RegExMatch(value, "[\p{L}\p{Nd}]") ? value : ""
    }

    static PrepareName(value, defaultName) {
        name := Trim(RegExReplace(Trim(value), "[:：]+$"))
        if (name = "")
            return defaultName

        return StrUpper(SubStr(name, 1, 1)) . SubStr(name, 2)
    }

    static NormalizeNamesArray(lines) {
        defaultNames := this.DefaultNames()
        names := []
        if (lines.Length > 0 && SubStr(lines[1], 1, 1) = Chr(0xFEFF))
            lines[1] := SubStr(lines[1], 2)

        Loop defaultNames.Length {
            value := A_Index <= lines.Length ? lines[A_Index] : ""
            names.Push(this.PrepareName(value, defaultNames[A_Index]))
        }

        seen := Map()
        for name in names
            seen[this.NameKey(name)] := true

        if (lines.Length > defaultNames.Length) {
            Loop lines.Length - defaultNames.Length {
                raw := lines[defaultNames.Length + A_Index]
                name := this.PrepareName(raw, "")
                if (name = "")
                    continue

                key := this.NameKey(name)
                if seen.Has(key)
                    continue

                seen[key] := true
                names.Push(name)
            }
        }

        return names
    }

    static NameKey(value) {
        return StrLower(StrReplace(Trim(value), "ё", "е"))
    }

    static KeyLabel(index) {
        keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="]
        if (index < 1 || index > keys.Length)
            return String(index)

        ; Подпись берется из реального назначения хоткея, чтобы не расходиться
        ; с переназначениями из раздела «Команды и клавиши».
        try {
            display := HotkeySettings.DisplayName(HotkeySettings.Binding("insertNamePlain" index))
            if (display != "" && display != "Не назначено")
                return display
        }
        return "Alt + " keys[index]
    }

    static SaveNames(preserveDiskDictionary := true, excludedKeys := "", assignmentFile := unset) {
        if (this.namesPath = "")
            this.namesPath := AppPaths.NamesFile()
        DirCreate(AppPaths.PersistentUserDataDir())

        lockHandle := 0
        existingContent := ""
        previousContext := ""
        contextWritten := false
        contextPath := this.namesPath ".context"
        try {
            lockHandle := this.AcquireNamesLock()
            existingContent := this.ReadStableNamesText(this.namesPath)
            diskNames := this.IsUsableNamesContent(existingContent) ? this.NamesFromText(existingContent) : []
            if preserveDiskDictionary && diskNames.Length {
                this.AppendDictionaryNames(
                    this.names,
                    this.PersistentDictionaryNames(diskNames),
                    excludedKeys
                )
            }

            this.RemoveExcludedDictionaryNames(excludedKeys)
            this.SyncCustomParticipantsToCollection(excludedKeys)
            content := this.NamesContent(this.names)

            if diskNames.Length && !(existingContent == content) {
                if !(this.AssignmentText(diskNames) == this.AssignmentText(this.names)) {
                    previousContext := this.ReadStableNamesText(contextPath)
                    previousSource := ""
                    if this.IsUsableNamesContent(previousContext)
                        && (this.AssignmentText(this.NamesFromText(previousContext)) == this.AssignmentText(diskNames))
                        previousSource := this.AssignmentSourceFromPayload(previousContext)
                    this.SaveHistoryVersion(diskNames, previousSource)
                    nextSource := this.CustomCount() ? (IsSet(assignmentFile) ? assignmentFile : this.ActiveAssignmentFile()) : ""
                    if (nextSource != "" || previousContext != "") {
                        if !AppUtil.WriteTextAtomic(contextPath, this.AssignmentPayload(this.names, nextSource), "UTF-8-RAW", 6, true)
                            throw Error("Не удалось сохранить связь имён с файлом.")
                        contextWritten := true
                    }
                }
                if !AppUtil.WriteTextAtomic(this.NamesBackupPath(), existingContent)
                    throw Error("Не удалось создать резервную копию списка участников.")
            }

            if !AppUtil.WriteTextAtomic(this.namesPath, content)
                throw Error("Не удалось записать список участников.")
            this.namesFileSnapshot := this.ContentSnapshot(content)
        } catch as err {
            if contextWritten && previousContext != ""
                try AppUtil.WriteTextAtomic(contextPath, previousContext, "UTF-8-RAW")
            latest := existingContent != "" ? existingContent : this.ReadStableNamesText(this.namesPath)
            if this.IsUsableNamesContent(latest)
                this.names := this.NamesFromText(latest)
            throw err
        } finally {
            if lockHandle
                this.ReleaseNamesLock(lockHandle)
        }
    }

    static NamesContent(names) {
        content := ""
        if !IsObject(names)
            return content

        for index, name in names {
            content .= name
            if (index < names.Length)
                content .= "`n"
        }
        return content
    }

    static RemoveExcludedDictionaryNames(excludedKeys) {
        if !IsObject(excludedKeys)
            return false

        startIndex := this.DefaultNames().Length + 1
        changed := false
        index := startIndex
        while index <= this.names.Length {
            if this.IsExcludedNameKey(excludedKeys, this.NameKey(this.names[index])) {
                this.names.RemoveAt(index)
                changed := true
            } else {
                index += 1
            }
        }
        return changed
    }

    static NamesBackupPath() {
        return this.namesPath ".bak"
    }

    static NamesLockPath() {
        return this.namesPath ".lock"
    }

    static AcquireNamesLock(timeoutMs := 0) {
        timeoutMs := timeoutMs > 0 ? timeoutMs : this.namesLockTimeoutMs
        lockPath := this.NamesLockPath()
        startedAt := A_TickCount

        Loop {
            handle := DllCall(
                "CreateFileW",
                "Str", lockPath,
                "UInt", 0x40000000,
                "UInt", 0,
                "Ptr", 0,
                "UInt", 1,
                "UInt", 0x80,
                "Ptr", 0,
                "Ptr"
            )
            if (handle != -1)
                return handle

            this.DeleteStaleNamesLock(lockPath)
            if (A_TickCount - startedAt >= timeoutMs)
                throw Error("Список участников занят другим процессом. Повторите действие.")
            Sleep(25)
        }
    }

    static DeleteStaleNamesLock(lockPath) {
        if !FileExist(lockPath)
            return false

        try {
            modifiedAt := FileGetTime(lockPath, "M")
            if (modifiedAt = "" || DateDiff(A_Now, modifiedAt, "Seconds") < this.namesLockStaleSeconds)
                return false
            FileDelete(lockPath)
            return true
        }
        return false
    }

    static ReleaseNamesLock(handle) {
        if (handle && handle != -1)
            try DllCall("CloseHandle", "Ptr", handle)

        lockPath := this.NamesLockPath()
        Loop 3 {
            try {
                if FileExist(lockPath)
                    FileDelete(lockPath)
                return
            }
            Sleep(10)
        }
    }

    static ReadStableNamesText(path, retries := 4) {
        if (path = "" || !FileExist(path))
            return ""

        lastContent := ""
        retries := Max(1, retries)
        Loop retries {
            try {
                sizeBefore := FileGetSize(path)
                content := FileRead(path, "UTF-8")
                sizeAfter := FileGetSize(path)
                lastContent := content
                if (sizeBefore = sizeAfter && sizeAfter > 0)
                    return content
            }
            Sleep(12)
        }
        return lastContent
    }

    static IsUsableNamesContent(content) {
        if (Type(content) != "String" || Trim(content, " `t`r`n" Chr(0xFEFF)) = "")
            return false

        content := this.RepairLiteralNewlines(content)
        lines := StrSplit(StrReplace(content, "`r`n", "`n"), "`n", "`r")
        return lines.Length >= this.DefaultNames().Length
    }

    static ContentSnapshot(content) {
        if (Type(content) != "String" || content = "")
            return ""
        return StrLen(content) "|" content
    }

    static NamesFileStamp() {
        if (this.namesPath = "" || !FileExist(this.namesPath))
            return ""

        try return this.ContentSnapshot(this.ReadStableNamesText(this.namesPath))
        return ""
    }
}
