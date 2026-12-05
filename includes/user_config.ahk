class UserConfig {
    static header := "TypeMateConfig`t1"
    static maxBytes := 4 * 1024 * 1024
    static maxRecords := 10000

    static ExportToFile() {
        try {
            path := this.SelectFile(true)
            if (path = "")
                return { ok: false, canceled: true, message: "Файл не выбран." }
            SplitPath(path, , , &extension)
            if (extension = "")
                path .= ".typemate-config"
            else if (extension != "typemate-config")
                throw Error("Для экспорта выберите файл с расширением .typemate-config.")
            if !AppUtil.WriteTextAtomic(path, this.ExportText(), "UTF-8-RAW", 6, true)
                throw Error("Не удалось записать файл настроек.")
            return { ok: true, message: "Настройки TypeMate экспортированы." }
        } catch as err {
            return { ok: false, message: err.Message }
        }
    }

    static ImportFromFile() {
        try {
            path := this.SelectFile(false)
            if (path = "")
                return { ok: false, canceled: true, message: "Файл не выбран." }
            plan := this.PlanImport(this.Parse(this.ReadPortableFile(path)))
            message := this.Summary(plan)
            if !plan.changes.Length
                return { ok: true, message: "Новых настроек нет.`n" message }
            if !ThemedDialog.Confirm("Импорт настроек TypeMate", message, "Импортировать", "Отмена", , true)
                return { ok: false, canceled: true, message: "Импорт отменён." }
            this.Apply(plan)
            return { ok: true, message: "Настройки TypeMate импортированы.`n" message }
        } catch as err {
            return { ok: false, message: err.Message }
        }
    }

    static SelectFile(save) {
        try {
            Dashboard.BeginNativeDialog()
            return FileSelect(save ? "S16" : 1, save ? A_Desktop "\TypeMate.typemate-config" : "",
                save ? "Экспорт настроек TypeMate" : "Импорт настроек TypeMate", "Настройки TypeMate (*.typemate-config)")
        } finally Dashboard.EndNativeDialog()
    }

    static ReadPortableFile(path) {
        file := FileOpen(path, "r")
        try {
            size := file.Length
            if (size < 1 || size > this.maxBytes)
                throw Error("Файл настроек пуст или больше 4 МБ.")
            bytes := Buffer(size)
            file.Pos := 0
            if (file.RawRead(bytes) != size || file.Length != size)
                throw Error("Файл настроек изменился во время чтения.")
        } finally file.Close()
        bom := size >= 3 && NumGet(bytes, 0, "UChar") = 0xEF && NumGet(bytes, 1, "UChar") = 0xBB
            && NumGet(bytes, 2, "UChar") = 0xBF ? 3 : 0
        text := size > bom ? StrGet(bytes.Ptr + bom, size - bom, "UTF-8") : ""
        if (StrLen(text) != size - bom)
            throw Error("Ожидался файл настроек TypeMate в UTF-8.")
        return text
    }

    static Parse(text) {
        if (StrLen(text) > this.maxBytes || RegExMatch(text, "[^\x09\x0A\x0D\x20-\x7E]|\r(?!\n)"))
            throw Error("Файл настроек TypeMate содержит недопустимые символы.")
        lines := StrSplit(RTrim(text, "`r`n"), "`n", "`r", this.maxRecords + 2)
        if (!lines.Length || lines[1] !== this.header)
            throw Error("Неподдерживаемый формат файла настроек TypeMate.")
        if (lines.Length > this.maxRecords + 1)
            throw Error("В файле настроек больше 10 000 записей.")

        categories := Map()
        titles := Map()
        shortcuts := []
        spelling := []
        for number, line in lines {
            if (number = 1)
                continue
            fields := StrSplit(line, "`t")
            try {
                switch fields[1] {
                    case "category":
                        if (fields.Length != 5 || !RegExMatch(fields[2], "^[A-Za-z0-9_-]{1,64}$") || categories.Has(fields[2]))
                            throw Error("Неверная или повторная категория.")
                        name := HotstringSettings.NormalizeCategoryText(this.Decode(fields[3], 48))
                        description := HotstringSettings.NormalizeCategoryText(this.Decode(fields[4], 120))
                        if (name = "" || HotstringSettings.LooksCorruptedText(name) || HotstringSettings.LooksCorruptedText(description)
                            || titles.Has(StrLower(name)))
                            throw Error("Неверное или повторное название категории.")
                        titles[StrLower(name)] := true
                        categories[fields[2]] := { name: name, description: description, enabled: this.ReadEnabled(fields[5]) }
                    case "shortcut":
                        if (fields.Length != 6)
                            throw Error("Неверная запись сокращения.")
                        options := this.Decode(fields[3], 32)
                        abbr := this.Decode(fields[4], 256)
                        replacement := this.Decode(fields[5], 4096)
                        validation := HotstringEditor.ValidateEntryFields(abbr, replacement, options)
                        if !validation.ok || abbr != Trim(abbr)
                            throw Error(validation.ok ? "Уберите пробелы вокруг сокращения." : validation.message)
                        shortcuts.Push({ categoryKey: fields[2], options: HotstringEditor.NormalizeOptions(options), abbr: abbr,
                            rawReplacement: replacement, disabled: !this.ReadEnabled(fields[6]), line: number })
                    case "spelling":
                        if (fields.Length != 3)
                            throw Error("Неверная запись автозамены.")
                        original := SpellingReplacementManager.Word(this.Decode(fields[2], 32))
                        replacement := SpellingReplacementManager.Word(this.Decode(fields[3], 32))
                        if (original = "" || replacement = "" || original = replacement)
                            throw Error("Ожидались два разных слова для автозамены.")
                        spelling.Push({ original: original, replacement: replacement })
                    default:
                        throw Error("Неизвестный тип записи.")
                }
            } catch as err {
                throw Error("Строка " number ". " err.Message)
            }
        }
        for shortcut in shortcuts {
            if !categories.Has(shortcut.categoryKey)
                throw Error("Строка " shortcut.line ". Категория сокращения отсутствует.")
        }
        return { categories: categories, shortcuts: shortcuts, spelling: spelling }
    }

    static Decode(value, maxLength) {
        if (StrLen(value) > maxLength * 12 || !RegExMatch(value, "i)^(?:[a-z0-9_.~-]|%[a-f0-9]{2})*$"))
            throw Error("Некорректное поле файла настроек.")
        decoded := HotstringEditor.UrlDecode(value)
        if (StrLen(decoded) > maxLength || RegExMatch(decoded, "[\x00-\x1F\x7F]")
            || HotstringEditor.UrlEncode(decoded) != value)
            throw Error("Некорректная кодировка или длина поля.")
        return decoded
    }

    static ReadEnabled(value) {
        if (value !== "0" && value !== "1")
            throw Error("Ожидалось значение 0 или 1.")
        return value = "1"
    }

    static ExportText() {
        localData := this.ReadLocalCategories()
        text := this.header "`n"
        for id, state in localData.states {
            category := state.category
            if (category.archived || (!category.user && !state.personal.Length))
                continue
            text .= "category`t" id "`t" HotstringEditor.UrlEncode(category.name) "`t"
                . HotstringEditor.UrlEncode(category.description) "`t" (state.enabled ? 1 : 0) "`n"
            for entry in state.personal {
                if (entry.block || entry.rawReplacement = ""
                    || entry.abbr != Trim(entry.abbr) || RegExMatch(entry.abbr entry.rawReplacement, "[\x00-\x1F\x7F]")
                    || StrLen(entry.abbr) > 256 || StrLen(entry.rawReplacement) > 4096
                    || !HotstringEditor.ValidateEntryFields(entry.abbr, entry.rawReplacement, entry.options).ok)
                    continue
                text .= "shortcut`t" id "`t" HotstringEditor.UrlEncode(entry.options) "`t"
                    . HotstringEditor.UrlEncode(entry.abbr) "`t" HotstringEditor.UrlEncode(entry.rawReplacement) "`t"
                    . (entry.disabled ? 0 : 1) "`n"
            }
        }
        for rule in SpellingReplacementManager.List() {
            text .= "spelling`t" HotstringEditor.UrlEncode(rule.original) "`t"
                . HotstringEditor.UrlEncode(rule.replacement) "`n"
        }
        this.Parse(text)
        return text
    }

    static ReadLocalCategories() {
        HotstringSettings.Init()
        all := HotstringSettings.categories.Clone()
        for category in HotstringSettings.archivedCategories
            all.Push(category)
        data := { states: Map(), names: Map(), personal: Map(), stock: Map() }
        for category in all {
            state := this.ReadCategory(category)
            data.states[category.id] := state
            data.names[StrLower(category.name)] := state
            for entry in state.personal {
                key := HotstringEditor.AbbrRuntimeKey(entry.abbr)
                if (key != "" && !data.personal.Has(key))
                    data.personal[key] := entry
            }
            for entry in state.stock {
                if (entry.disabled || entry.block)
                    continue
                key := HotstringEditor.AbbrRuntimeKey(entry.abbr)
                if !data.stock.Has(key)
                    data.stock[key] := []
                data.stock[key].Push({ state: state, entry: entry })
            }
        }
        return data
    }

    static ReadCategory(category, enabled := unset) {
        path := HotstringRuntime.UserCategoryFile(category.id)
        original := this.ReadTarget(path)
        baseline := category.user ? [] : HotstringRuntime.BaselineEntries(category.id)
        stockSignatures := Map()
        for entry in baseline
            stockSignatures[this.ShortcutSignature(entry)] := true

        if IsObject(original) {
            lines := HotstringEditor.ReadLines(path)
        } else {
            lines := ["; " category.name]
            for entry in baseline {
                if (!entry.block && entry.rawReplacement != "")
                    lines.Push((entry.disabled ? "; " : "") HotstringEditor.HotstringLine(entry.options, entry.abbr, entry.rawReplacement))
            }
        }
        state := { category: category, path: path, original: original, lines: lines, personal: [], stock: [], dirty: false, added: false,
            enabled: IsSet(enabled) ? enabled : !category.archived && HotstringSettings.IsEnabled(category.id) }
        for entry in HotstringEditor.ParseLines(lines, category.id, path) {
            if stockSignatures.Has(this.ShortcutSignature(entry))
                state.stock.Push(entry)
            else
                state.personal.Push(entry)
        }
        return state
    }

    static ShortcutSignature(entry) {
        return entry.options "`t" entry.abbr "`t" (entry.disabled ? 0 : 1) "`t" entry.rawReplacement
    }

    static PlanImport(input) {
        localData := this.ReadLocalCategories()
        settingsPath := HotstringSettings.SettingsPath()
        plan := { changes: [], categories: [], shortcuts: 0, spelling: 0, conflicts: [], settingsPath: settingsPath,
            settingsOriginal: this.ReadTarget(settingsPath) }
        targets := Map()
        for key, incoming in input.categories {
            nameKey := StrLower(incoming.name)
            if localData.names.Has(nameKey) {
                state := localData.names[nameKey]
                if state.category.archived {
                    plan.conflicts.Push("Категория «" incoming.name "» находится в архиве.")
                    continue
                }
                targets[key] := state
                continue
            }
            id := this.MakeCategoryId(incoming.name, localData.states)
            category := { id: id, name: incoming.name,
                description: incoming.description != "" ? incoming.description : "Пользовательская категория сокращений.",
                user: true, archived: false, enabled: incoming.enabled }
            plan.categories.Push(category)
            state := this.ReadCategory(category, incoming.enabled)
            localData.states[id] := state
            targets[key] := state
        }

        for incoming in input.shortcuts {
            if !targets.Has(incoming.categoryKey)
                continue
            entry := incoming.Clone()
            state := targets[entry.categoryKey]
            entry.categoryId := state.category.id
            key := HotstringEditor.AbbrRuntimeKey(entry.abbr)
            if localData.personal.Has(key) {
                previous := localData.personal[key]
                if (previous.categoryId != entry.categoryId || this.ShortcutSignature(previous) !== this.ShortcutSignature(entry))
                    plan.conflicts.Push("Сокращение «" entry.abbr "» уже есть.")
                continue
            }
            if (state.enabled && localData.stock.Has(key)) {
                for stock in localData.stock[key] {
                    if (entry.disabled && stock.state.category.id != entry.categoryId)
                        continue
                    ; Preserve other defaults in the existing category override.
                    stock.state.lines[stock.entry.line] := "; Заменено личным сокращением " stock.state.lines[stock.entry.line]
                    stock.state.dirty := true
                }
            }
            state.lines.Push((entry.disabled ? "; " : "") HotstringEditor.HotstringLine(entry.options, entry.abbr, entry.rawReplacement))
            state.dirty := true
            state.added := true
            localData.personal[key] := entry
            plan.shortcuts += 1
        }

        suppressions := []
        for id, state in localData.states {
            if !state.dirty
                continue
            changes := state.added ? plan.changes : suppressions
            changes.Push({ path: state.path, original: state.original, text: this.JoinLines(state.lines) })
        }
        spelling := Map()
        for rule in input.spelling {
            path := SpellingReplacementManager.Directory() "\" rule.original ".txt"
            original := this.ReadTarget(path)
            previous := spelling.Has(rule.original) ? spelling[rule.original]
                : IsObject(original) ? SpellingReplacementManager.Word(FileRead(path, "UTF-8")) : ""
            if (IsObject(original) || spelling.Has(rule.original)) {
                if (previous != rule.replacement)
                    plan.conflicts.Push("Автозамена «" rule.original "» уже есть.")
                continue
            }
            spelling[rule.original] := rule.replacement
            plan.changes.Push({ path: path, original: original, text: rule.replacement "`n" })
            plan.spelling += 1
        }
        if plan.categories.Length
            plan.changes.Push({ path: settingsPath, original: plan.settingsOriginal, categories: plan.categories })
        for change in suppressions
            plan.changes.Push(change)
        return plan
    }

    static MakeCategoryId(name, states) {
        base := HotstringSettings.Slugify(name)
        if (base = "" || RegExMatch(base, "i)^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])$"))
            base := "category_" base
        id := base
        suffix := 2
        while states.Has(id) || FileExist(HotstringRuntime.UserCategoryFile(id)) {
            id := HotstringSettings.TrimSlug(base, 45) "_" suffix
            suffix += 1
        }
        return id
    }

    static Summary(plan) {
        message := "Новые категории: " plan.categories.Length "`nНовые сокращения: " plan.shortcuts
            . "`nНовые автозамены: " plan.spelling
        if plan.conflicts.Length {
            message .= "`nМестные правила сохранены при конфликтах: " plan.conflicts.Length "."
            Loop Min(3, plan.conflicts.Length)
                message .= "`n" plan.conflicts[A_Index]
        }
        return message
    }

    static Apply(plan) {
        previousCritical := A_IsCritical
        Critical("On")
        staged := []
        stamp := ".import-" ProcessExist() "-" A_TickCount
        try {
            if !this.BytesMatch(this.ReadTarget(plan.settingsPath), plan.settingsOriginal)
                throw Error("Настройки изменились после просмотра. Откройте файл импорта снова.")
            for index, change in plan.changes {
                SplitPath(change.path, , &parent)
                DirCreate(parent)
                change.stage := change.path stamp "-" index ".tmp"
                change.backup := change.stage ".bak"
                change.applied := false
                change.keepBackup := false
                staged.Push(change)
                if IsObject(change.original)
                    this.WriteBytes(change.backup, change.original)
                if change.HasOwnProp("categories") {
                    if IsObject(change.original)
                        this.WriteBytes(change.stage, change.original)
                    for category in change.categories {
                        HotstringSettings.PersistUserCategory(category, change.stage)
                        IniWrite(category.enabled ? "1" : "0", change.stage, HotstringSettings.section, category.id)
                    }
                } else if !AppUtil.WriteTextAtomic(change.stage, change.text, "UTF-8-RAW") {
                    throw Error("Не удалось подготовить файлы настроек.")
                }
                change.planned := this.ReadTarget(change.stage)
            }

            for change in staged {
                if !this.BytesMatch(this.ReadTarget(change.path), change.original)
                    throw Error("Настройки изменились после просмотра. Откройте файл импорта снова.")
                if !AppUtil.CommitDurableFile(change.stage, change.path, IsObject(change.original))
                    throw Error("Не удалось применить настройки. Проверьте доступ к файлам.")
                change.applied := true
            }
        } catch as err {
            errors := this.Rollback(staged)
            if errors
                throw Error("Не удалось полностью восстановить файлы настроек. Резервные копии сохранены рядом с ними.")
            throw err
        } finally {
            for change in staged {
                try FileDelete(change.stage)
                if !change.keepBackup
                    try FileDelete(change.backup)
            }
            Critical(previousCritical)
        }
        if plan.categories.Length {
            HotstringSettings.initialized := false
            HotstringSettings.Init()
        }
        HotstringEditor.InvalidateParseCache()
        HotstringGuard.LoadAbbreviations()
        HotstringRuntime.MarkStyleDataChanged()
    }

    static Rollback(staged) {
        errors := false
        Loop staged.Length {
            change := staged[staged.Length - A_Index + 1]
            if !change.applied
                continue
            try {
                if !this.BytesMatch(this.ReadTarget(change.path), change.planned)
                    throw Error("Файл изменился во время импорта.")
                if IsObject(change.original) {
                    if !AppUtil.CommitDurableFile(change.backup, change.path)
                        throw OSError()
                } else {
                    FileDelete(change.path)
                }
            } catch {
                errors := true
                change.keepBackup := true
            }
        }
        return errors
    }

    static ReadTarget(path) {
        attributes := DllCall("GetFileAttributesW", "Str", path, "UInt")
        if (attributes = 0xFFFFFFFF) {
            if (A_LastError = 2 || A_LastError = 3)
                return false
            throw OSError()
        }
        if (attributes & 0x410)
            throw Error("Путь настроек указывает на папку или ссылку.")
        return FileRead(path, "RAW")
    }

    static BytesMatch(left, right) {
        if !IsObject(left) || !IsObject(right)
            return !IsObject(left) && !IsObject(right)
        return left.Size = right.Size && (left.Size = 0
            || !DllCall("msvcrt\memcmp", "Ptr", left.Ptr, "Ptr", right.Ptr, "UPtr", left.Size, "CDecl Int"))
    }

    static WriteBytes(path, bytes) {
        file := FileOpen(path, "w", "UTF-8-RAW")
        try {
            if file.RawWrite(bytes) != bytes.Size
                throw Error("Не удалось записать резервную копию настроек.")
        } finally file.Close()
    }

    static JoinLines(lines) {
        text := ""
        for index, line in lines
            text .= (index > 1 ? "`n" : "") line
        return RTrim(text, "`n") "`n"
    }
}
