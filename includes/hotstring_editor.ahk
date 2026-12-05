class HotstringEditor {
    static parseFileCache := Map()

    static CategoryJson(categoryId, ok := true, message := "", rebuildStarted := false) {
        category := this.CategoryInfo(categoryId)
        editable := ok
        entries := []
        totalCount := 0

        if !HotstringSettings.HasCategory(categoryId) {
            ok := false
            editable := false
            message := "Неизвестная категория сокращений."
        } else {
            filePath := this.CategoryFile(categoryId)
            if (filePath = "" || !FileExist(filePath)) {
                ok := false
                editable := false
                message := "Файл темы не найден."
            } else {
                entries := this.ParseFile(filePath, categoryId)
                totalCount := entries.Length
            }
        }

        json := "{"
        json .= '"type":"hotstringCategory",'
        json .= '"ok":' (ok ? "true" : "false") ","
        json .= '"categoryId":"' this.JsonEscape(categoryId) '",'
        json .= '"name":"' this.JsonEscape(category.name) '",'
        json .= '"description":"' this.JsonEscape(category.description) '",'
        json .= '"editable":' (editable ? "true" : "false") ","
        json .= '"generated":false,'
        json .= '"rebuildStarted":' (rebuildStarted ? "true" : "false") ","
        json .= '"totalCount":' totalCount ","
        json .= '"message":"' this.JsonEscape(message) '",'
        json .= '"entries":' this.EntriesJson(entries)
        json .= "}"
        return json
    }

    static DashboardJson(encodedQuery := "", ok := true, message := "", source := "") {
        query := this.UrlDecode(encodedQuery)
        entries := this.AllEntries()
        searchEntries := this.SearchableEntries(entries)
        conflicts := this.ConflictGroups(entries)

        json := "{"
        json .= '"type":"hotstringDashboard",'
        if (source != "")
            json .= '"source":"' this.JsonEscape(source) '",'
        json .= '"ok":' (ok ? "true" : "false") ","
        json .= '"message":"' this.JsonEscape(message) '",'
        json .= '"featureEnabled":' (HotstringSettings.IsFeatureEnabled() ? "true" : "false") ","
        json .= '"query":"' this.JsonEscape(query) '",'
        json .= '"categories":' this.CategoriesJson() ","
        json .= '"archivedCategories":' this.ArchivedCategoriesJson() ","
        json .= '"results":[],'
        json .= '"searchEntries":' this.DashboardEntriesJson(searchEntries) ","
        json .= '"conflictTotal":' conflicts.total ","
        json .= '"conflictGroups":' this.ConflictGroupsJson(conflicts.groups)
        json .= "}"
        return json
    }

    static DashboardEntryAddedJson(categoryId, entry, entryCount, encodedQuery := "", ok := true, message := "") {
        query := this.UrlDecode(encodedQuery)
        category := this.CategoryInfo(categoryId)

        json := "{"
        json .= '"type":"hotstringDashboardEntryAdded",'
        json .= '"ok":' (ok ? "true" : "false") ","
        json .= '"message":"' this.JsonEscape(message) '",'
        json .= '"query":"' this.JsonEscape(query) '",'
        json .= '"category":' this.CategorySummaryJson(category, false, entryCount) ","
        if IsObject(entry)
            json .= '"entry":' this.DashboardEntryJson(entry)
        else
            json .= '"entry":null'
        json .= "}"
        return json
    }

    static DashboardEntriesAddedJson(categoryId, entries, entryCount, encodedQuery := "", ok := true, message := "") {
        query := this.UrlDecode(encodedQuery)
        category := this.CategoryInfo(categoryId)
        primaryEntry := entries.Length > 0 ? entries[1] : ""

        json := "{"
        json .= '"type":"hotstringDashboardEntryAdded",'
        json .= '"ok":' (ok ? "true" : "false") ","
        json .= '"message":"' this.JsonEscape(message) '",'
        json .= '"query":"' this.JsonEscape(query) '",'
        json .= '"category":' this.CategorySummaryJson(category, false, entryCount) ","
        if IsObject(primaryEntry)
            json .= '"entry":' this.DashboardEntryJson(primaryEntry) ","
        else
            json .= '"entry":null,'
        json .= '"entries":' this.DashboardEntriesJson(entries)
        json .= "}"
        return json
    }

    static BootstrapJson() {
        entries := this.BootstrapEntries()

        json := "{"
        json .= '"type":"hotstringDashboard",'
        json .= '"ok":true,'
        json .= '"message":"",'
        json .= '"featureEnabled":' (HotstringSettings.IsFeatureEnabled() ? "true" : "false") ","
        json .= '"query":"",'
        json .= '"categories":' this.CategoriesJson() ","
        json .= '"archivedCategories":' this.ArchivedCategoriesJson() ","
        json .= '"results":[],'
        json .= '"searchEntries":' this.DashboardEntriesJson(this.SearchableEntries(entries)) ","
        json .= '"categoryEntries":' this.DashboardEntriesJson(entries) ","
        json .= '"conflictTotal":0,'
        json .= '"conflictGroups":[]'
        json .= "}"
        return json
    }

    static BootstrapEntries() {
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        entries := []
        for category in HotstringSettings.categories {
            filePath := this.CategoryFile(category.id)
            if (filePath = "" || !FileExist(filePath))
                continue

            categoryEntries := this.ParseFile(filePath, category.id)

            for entry in categoryEntries {
                entry.categoryName := category.name
                entry.categoryDescription := category.description
                entry.categoryEnabled := HotstringSettings.IsEnabled(category.id)
                entries.Push(entry)
            }
        }
        return entries
    }

    static AddDashboardEntry(categoryId, encodedAbbr, encodedReplacement, encodedOptions, encodedQuery := "",
        successMessage := "Сокращение добавлено.") {
        if (categoryId = "")
            categoryId := HotstringSettings.DefaultCategoryId()
        abbrs := this.DecodeDelimitedList(encodedAbbr)
        if (abbrs.Length > 1)
            return this.AddDashboardEntries(categoryId, encodedAbbr, encodedReplacement, encodedOptions, encodedQuery,
                successMessage)

        abbr := abbrs.Length = 1 ? abbrs[1] : this.UrlDecode(encodedAbbr)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        validation := this.ValidateEntry(categoryId, abbr, replacement, options)
        if !validation.ok
            return this.DashboardJson(encodedQuery, false, validation.message)

        available := this.ValidateGlobalAbbreviationsAvailable([abbr], options)
        if !available.ok
            return this.DashboardJson(encodedQuery, false, available.message)

        filePath := ""
        addedEntry := ""
        entryCount := 0
        added := this.AddEntryToCategoryFile(
            categoryId,
            abbr,
            replacement,
            options,
            &filePath,
            &addedEntry,
            &entryCount,
            "Такое сокращение уже есть в этой категории: "
        )
        if !added.ok
            return this.DashboardJson(encodedQuery, false, added.message)

        this.AfterEntryAdded(categoryId, filePath, addedEntry)
        this.HydrateDashboardEntry(addedEntry, categoryId)
        return this.DashboardEntryAddedJson(categoryId, addedEntry, entryCount, encodedQuery, true, successMessage)
    }

    static AddDashboardEntries(categoryId, encodedAbbrs, encodedReplacement, encodedOptions, encodedQuery := "",
        successMessage := "Сокращения добавлены.") {
        if (categoryId = "")
            categoryId := HotstringSettings.DefaultCategoryId()
        abbrs := this.DecodeDelimitedList(encodedAbbrs)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        prepared := this.PrepareAbbrList(abbrs, options)
        if !prepared.ok
            return this.DashboardJson(encodedQuery, false, prepared.message)

        available := this.ValidateGlobalAbbreviationsAvailable(prepared.abbrs, options)
        if !available.ok
            return this.DashboardJson(encodedQuery, false, available.message)

        filePath := ""
        addedEntries := []
        entryCount := 0
        added := this.AddEntriesToCategoryFile(
            categoryId,
            prepared.abbrs,
            replacement,
            options,
            &filePath,
            &addedEntries,
            &entryCount,
            "Такое сокращение уже есть в этой категории: "
        )
        if !added.ok
            return this.DashboardJson(encodedQuery, false, added.message)

        for entry in addedEntries
            this.HydrateDashboardEntry(entry, categoryId)
        if (addedEntries.Length > 0)
            this.AfterEntryAdded(categoryId, filePath, addedEntries[1])
        return this.DashboardEntriesAddedJson(categoryId, addedEntries, entryCount, encodedQuery, true, successMessage)
    }

    static AddEntryToCategoryFile(categoryId, abbr, replacement, options, &filePath, &addedEntry, &entryCount,
        duplicatePrefix) {
        filePath := this.CategoryFile(categoryId)
        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)
        duplicate := this.FindDuplicate(entries, abbr, "", options)
        if IsObject(duplicate)
            return { ok: false, message: duplicatePrefix duplicate.abbr "." }

        insertAt := this.InsertLineIndex(lines)
        lines.InsertAt(insertAt, this.HotstringLine(options, abbr, replacement))
        this.WriteLines(filePath, lines)
        this.SortHotstringFile(filePath, categoryId)

        entries := this.ParseFile(filePath, categoryId)
        entryCount := entries.Length
        addedEntry := this.FindAddedEntry(entries, abbr, replacement, options)
        if !IsObject(addedEntry)
            return { ok: false, message: "Сокращение записано, но не удалось прочитать его из файла." }

        return { ok: true, message: "" }
    }

    static CreateCategoryAndAddEntry(encodedName, encodedDescription, encodedAbbr, encodedReplacement, encodedOptions,
        encodedQuery := "") {
        name := this.UrlDecode(encodedName)
        description := this.UrlDecode(encodedDescription)
        replacement := this.UrlDecode(encodedReplacement)
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))

        prepared := HotstringSettings.PrepareUserCategory(name, description)
        if !prepared.ok
            return this.DashboardJson(encodedQuery, false, prepared.message)
        replacement := this.NormalizeReplacementForCategory(prepared.category.id, replacement)

        abbrs := this.DecodeDelimitedList(encodedAbbr)
        preparedAbbrs := this.PrepareAbbrList(abbrs, options)
        if !preparedAbbrs.ok
            return this.DashboardJson(encodedQuery, false, preparedAbbrs.message)

        validation := this.ValidateEntryFields(preparedAbbrs.abbrs[1], replacement, options)
        if !validation.ok
            return this.DashboardJson(encodedQuery, false, validation.message)

        available := this.ValidateGlobalAbbreviationsAvailable(preparedAbbrs.abbrs, options)
        if !available.ok
            return this.DashboardJson(encodedQuery, false, available.message)

        category := prepared.category
        baseId := category.id
        suffix := 2
        filePath := HotstringRuntime.UserCategoryFile(category.id)
        while FileExist(filePath) {
            category.id := HotstringSettings.TrimSlug(baseId, 45) "_" suffix
            suffix += 1
            if (suffix > 999)
                return this.DashboardJson(encodedQuery, false, "Не удалось подобрать имя файла для категории.")
            filePath := HotstringRuntime.UserCategoryFile(category.id)
        }

        DirCreate(HotstringRuntime.UserCategoryDir())
        lines := ["; " category.name]
        for abbr in preparedAbbrs.abbrs
            lines.Push(this.HotstringLine(options, abbr, replacement))

        try {
            this.WriteLines(filePath, lines)
            this.SortHotstringFile(filePath, category.id)
        } catch as error {
            if FileExist(filePath)
                try FileDelete(filePath)
            return this.DashboardJson(encodedQuery, false, "Не удалось записать сокращение: " error.Message)
        }

        added := HotstringSettings.AddUserCategory(category, true)
        if !added.ok {
            if FileExist(filePath)
                try FileDelete(filePath)
            return this.DashboardJson(encodedQuery, false, added.message)
        }

        addedEntries := this.ParseFile(filePath, category.id)
        for entry in addedEntries
            this.HydrateDashboardEntry(entry, category.id)
        if (addedEntries.Length > 0)
            this.AfterEntryAdded(category.id, filePath, addedEntries[1])
        message := preparedAbbrs.abbrs.Length = 1
            ? "Категория создана, сокращение добавлено."
            : "Категория создана, сокращения добавлены."
        return this.DashboardEntriesAddedJson(category.id, addedEntries, addedEntries.Length, encodedQuery, true, message)
    }

    static AddEntry(categoryId, encodedAbbr, encodedReplacement, encodedOptions) {
        abbrs := this.DecodeDelimitedList(encodedAbbr)
        if (abbrs.Length > 1)
            return this.AddEntries(categoryId, encodedAbbr, encodedReplacement, encodedOptions)

        abbr := abbrs.Length = 1 ? abbrs[1] : this.UrlDecode(encodedAbbr)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        validation := this.ValidateEntry(categoryId, abbr, replacement, options)
        if !validation.ok
            return this.CategoryJson(categoryId, false, validation.message)

        available := this.ValidateGlobalAbbreviationsAvailable([abbr], options)
        if !available.ok
            return this.CategoryJson(categoryId, false, available.message)

        filePath := ""
        addedEntry := ""
        entryCount := 0
        added := this.AddEntryToCategoryFile(
            categoryId,
            abbr,
            replacement,
            options,
            &filePath,
            &addedEntry,
            &entryCount,
            "Такое сокращение уже есть в этой теме: "
        )
        if !added.ok
            return this.CategoryJson(categoryId, false, added.message)

        rebuildStarted := this.AfterEntryAdded(categoryId, filePath, addedEntry)
        return this.CategoryJson(categoryId, true, "Сокращение добавлено.", rebuildStarted)
    }

    static AddEntries(categoryId, encodedAbbrs, encodedReplacement, encodedOptions) {
        abbrs := this.DecodeDelimitedList(encodedAbbrs)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        prepared := this.PrepareAbbrList(abbrs, options)
        if !prepared.ok
            return this.CategoryJson(categoryId, false, prepared.message)

        available := this.ValidateGlobalAbbreviationsAvailable(prepared.abbrs, options)
        if !available.ok
            return this.CategoryJson(categoryId, false, available.message)

        filePath := ""
        addedEntries := []
        entryCount := 0
        added := this.AddEntriesToCategoryFile(
            categoryId,
            prepared.abbrs,
            replacement,
            options,
            &filePath,
            &addedEntries,
            &entryCount,
            "Такое сокращение уже есть в этой теме: "
        )
        if !added.ok
            return this.CategoryJson(categoryId, false, added.message)

        rebuildStarted := false
        if (addedEntries.Length > 0)
            rebuildStarted := this.AfterEntryAdded(categoryId, filePath, addedEntries[1])
        return this.CategoryJson(categoryId, true, "Сокращения добавлены.", rebuildStarted)
    }

    static UpdateEntry(categoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions) {
        return this.UpdateEntryResult(categoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions)
    }

    static UpdateDashboardEntry(categoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions, encodedQuery :=
        "") {
        return this.UpdateEntryResult(categoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions, true,
            encodedQuery)
    }

    static SyncDashboardGroup(categoryId, encodedEntryIds, encodedAbbrs, encodedReplacement, encodedOptions,
        encodedQuery := "") {
        return this.SyncGroupResult(categoryId, encodedEntryIds, encodedAbbrs, encodedReplacement, encodedOptions, true,
            encodedQuery)
    }

    static SyncGroup(categoryId, encodedEntryIds, encodedAbbrs, encodedReplacement, encodedOptions) {
        return this.SyncGroupResult(categoryId, encodedEntryIds, encodedAbbrs, encodedReplacement, encodedOptions)
    }

    static DeleteDashboardGroup(categoryId, encodedEntryIds, encodedQuery := "") {
        return this.DeleteGroupResult(categoryId, encodedEntryIds, true, encodedQuery)
    }

    static DeleteGroup(categoryId, encodedEntryIds) {
        return this.DeleteGroupResult(categoryId, encodedEntryIds)
    }

    static MoveDashboardGroup(sourceCategoryId, encodedEntryIds, targetCategoryId, encodedAbbrs, encodedReplacement,
        encodedOptions, encodedQuery := "") {
        entryIds := this.DecodeDelimitedList(encodedEntryIds)
        if (entryIds.Length = 0)
            return this.DashboardJson(encodedQuery, false, "Не хватает данных для переноса.")

        abbrs := this.DecodeDelimitedList(encodedAbbrs)
        replacement := this.NormalizeReplacementForCategory(targetCategoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        prepared := this.PrepareAbbrList(abbrs, options)
        if !prepared.ok
            return this.DashboardJson(encodedQuery, false, prepared.message)

        validation := this.ValidateEntry(targetCategoryId, prepared.abbrs[1], replacement, options)
        if !validation.ok
            return this.DashboardJson(encodedQuery, false, validation.message)

        available := this.ValidateGlobalAbbreviationsAvailable(prepared.abbrs, options, sourceCategoryId, entryIds)
        if !available.ok
            return this.DashboardJson(encodedQuery, false, available.message)

        removed := this.RemoveGroupEntries(sourceCategoryId, entryIds)
        if !removed.ok
            return this.DashboardJson(encodedQuery, false, removed.message)

        return this.AddDashboardEntries(targetCategoryId, encodedAbbrs, encodedReplacement, encodedOptions, encodedQuery,
            "Сокращения перенесены.")
    }

    static MoveDashboardEntry(sourceCategoryId, entryId, targetCategoryId, encodedAbbr, encodedReplacement,
        encodedOptions, encodedQuery := "") {
        if (sourceCategoryId = targetCategoryId)
            return this.UpdateDashboardEntry(sourceCategoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions,
                encodedQuery)

        abbr := this.UrlDecode(encodedAbbr)
        replacement := this.NormalizeReplacementForCategory(targetCategoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        validation := this.ValidateEntry(targetCategoryId, abbr, replacement, options)
        if !validation.ok
            return this.DashboardJson(encodedQuery, false, validation.message)

        sourceFilePath := this.CategoryFile(sourceCategoryId)
        if (sourceFilePath = "" || !FileExist(sourceFilePath))
            return this.DashboardJson(encodedQuery, false, "Исходная категория не найдена.")

        sourceLines := this.ReadLines(sourceFilePath)
        sourceEntries := this.ParseLines(sourceLines, sourceCategoryId, sourceFilePath)
        sourceEntry := this.FindEditableEntry(sourceEntries, entryId)
        if !IsObject(sourceEntry)
            return this.DashboardJson(encodedQuery, false, "Эту строку нельзя изменить.")

        available := this.ValidateGlobalAbbreviationsAvailable([abbr], options, sourceCategoryId, [entryId])
        if !available.ok
            return this.DashboardJson(encodedQuery, false, available.message)

        targetFilePath := this.CategoryFile(targetCategoryId)
        targetLines := this.ReadLines(targetFilePath)
        targetEntries := this.ParseLines(targetLines, targetCategoryId, targetFilePath)
        duplicate := this.FindDuplicate(targetEntries, abbr, "", options)
        if IsObject(duplicate)
            return this.DashboardJson(encodedQuery, false, "Такое сокращение уже есть в выбранной категории: " duplicate
                .abbr ".")

        sourceLines.RemoveAt(sourceEntry.line)
        insertAt := this.InsertLineIndex(targetLines)
        targetLines.InsertAt(insertAt, this.HotstringLine(options, abbr, replacement))

        this.WriteLines(sourceFilePath, sourceLines)
        this.WriteLines(targetFilePath, targetLines)
        this.SortHotstringFile(sourceFilePath, sourceCategoryId)
        this.SortHotstringFile(targetFilePath, targetCategoryId)
        this.AfterSourceChanged(sourceCategoryId, sourceFilePath)
        this.AfterSourceChanged(targetCategoryId, targetFilePath)
        return this.DashboardJson(encodedQuery, true, "Сокращение перенесено.")
    }

    static UpdateEntryResult(categoryId, entryId, encodedAbbr, encodedReplacement, encodedOptions, asDashboard := false,
        encodedQuery := "") {
        abbr := this.UrlDecode(encodedAbbr)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        validation := this.ValidateEntry(categoryId, abbr, replacement, options)
        if !validation.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, validation.message)

        filePath := this.CategoryFile(categoryId)
        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)
        entry := this.FindEditableEntry(entries, entryId)
        if !IsObject(entry)
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, "Эту строку нельзя изменить.")

        available := this.ValidateGlobalAbbreviationsAvailable([abbr], options, categoryId, [entryId])
        if !available.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, available.message)

        duplicate := this.FindDuplicate(entries, abbr, entryId, options)
        if IsObject(duplicate)
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false,
                "Такое сокращение уже есть в этой теме: " duplicate.abbr ".")

        lines[entry.line] := this.HotstringLine(options, abbr, replacement)
        this.WriteLines(filePath, lines)
        this.SortHotstringFile(filePath, categoryId)
        rebuildStarted := this.AfterSourceChanged(categoryId, filePath)
        return this.EntryActionJson(categoryId, asDashboard, encodedQuery, true, "Изменения сохранены.", rebuildStarted
        )
    }

    static EntryActionJson(categoryId, asDashboard, encodedQuery, ok, message, rebuildStarted := false) {
        if asDashboard
            return this.DashboardJson(encodedQuery, ok, message)

        return this.CategoryJson(categoryId, ok, message, rebuildStarted)
    }

    static DeleteEntry(categoryId, entryId) {
        return this.DeleteEntryResult(categoryId, entryId)
    }

    static DeleteDashboardEntry(categoryId, entryId, encodedQuery := "") {
        return this.DeleteEntryResult(categoryId, entryId, true, encodedQuery)
    }

    static DeleteEntryResult(categoryId, entryId, asDashboard := false, encodedQuery := "") {
        filePath := this.CategoryFile(categoryId)
        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)
        entry := this.FindEditableEntry(entries, entryId)
        if !IsObject(entry)
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, "Эту строку нельзя удалить.")

        lines.RemoveAt(entry.line)
        this.WriteLines(filePath, lines)
        this.SortHotstringFile(filePath, categoryId)
        rebuildStarted := this.AfterSourceChanged(categoryId, filePath)
        return this.EntryActionJson(categoryId, asDashboard, encodedQuery, true, "Сокращение удалено.", rebuildStarted)
    }

    static CreateCategory(encodedName, encodedDescription := "") {
        name := this.UrlDecode(encodedName)
        description := this.UrlDecode(encodedDescription)
        created := this.CreateCategoryResult(name, description)
        return this.CategoryCreatedJson(
            created.ok,
            created.message,
            created.HasOwnProp("category") ? created.category : ""
        )
    }

    static CreateCategoryResult(name, description := "") {
        prepared := HotstringSettings.PrepareUserCategory(name, description)
        if !prepared.ok
            return { ok: false, message: prepared.message }

        category := prepared.category
        baseId := category.id
        suffix := 2
        filePath := HotstringRuntime.UserCategoryFile(category.id)
        while FileExist(filePath) {
            category.id := HotstringSettings.TrimSlug(baseId, 45) "_" suffix
            suffix += 1
            if (suffix > 999)
                return { ok: false, message: "Не удалось подобрать имя файла для темы." }
            filePath := HotstringRuntime.UserCategoryFile(category.id)
        }

        DirCreate(HotstringRuntime.UserCategoryDir())
        this.WriteCategoryFile(filePath, category.id, [])

        added := HotstringSettings.AddUserCategory(category, true)
        if !added.ok
            return { ok: false, message: added.message }

        HotstringRuntime.ApplyCategoryOverride(category.id, filePath)
        HotstringGuard.LoadAbbreviations()
        return { ok: true, message: "Тема создана.", category: category }
    }

    static ArchiveCategory(categoryId, encodedQuery := "") {
        if !HotstringSettings.HasCategory(categoryId)
            return this.DashboardJson(encodedQuery, false, "Категория не найдена.")

        archived := HotstringSettings.ArchiveUserCategory(categoryId)
        if !archived.ok
            return this.DashboardJson(encodedQuery, false, archived.message)

        HotstringRuntime.DisableAppliedCategory(categoryId)
        HotstringGuard.LoadAbbreviations()
        return this.DashboardJson(encodedQuery, true, archived.message)
    }

    static RestoreCategory(categoryId, encodedQuery := "") {
        if !HotstringSettings.HasArchivedCategory(categoryId)
            return this.DashboardJson(encodedQuery, false, "Категория не найдена в архиве.")

        restored := HotstringSettings.RestoreUserCategory(categoryId)
        if !restored.ok
            return this.DashboardJson(encodedQuery, false, restored.message)

        filePath := HotstringRuntime.EnsureUserCategoryFile(categoryId)
        if (filePath != "" && FileExist(filePath))
            HotstringRuntime.ApplyCategoryOverride(categoryId, filePath)
        HotstringGuard.LoadAbbreviations()
        return this.DashboardJson(encodedQuery, true, restored.message)
    }

    static DeleteArchivedCategory(categoryId, encodedQuery := "") {
        if !HotstringSettings.HasArchivedCategory(categoryId)
            return this.DashboardJson(encodedQuery, false, "Категория не найдена в архиве.")

        deleted := HotstringSettings.DeleteArchivedUserCategory(categoryId)
        if !deleted.ok
            return this.DashboardJson(encodedQuery, false, deleted.message)

        HotstringGuard.LoadAbbreviations()
        return this.DashboardJson(encodedQuery, true, deleted.message)
    }

    static ValidateEntry(categoryId, abbr, replacement, options) {
        if !HotstringSettings.HasCategory(categoryId)
            return { ok: false, message: "Неизвестная категория сокращений." }
        filePath := this.CategoryFile(categoryId)
        if (filePath = "" || !FileExist(filePath))
            return { ok: false, message: "Файл темы не найден." }

        return this.ValidateEntryFields(abbr, replacement, options)
    }

    static ValidateEntryFields(abbr, replacement, options) {
        abbr := Trim(abbr)
        replacement := Trim(replacement)
        if (abbr = "")
            return { ok: false, message: "Введите сокращение." }
        if (replacement = "")
            return { ok: false, message: "Введите текст замены." }
        if RegExMatch(abbr, "\s")
            return { ok: false, message: "Сокращение должно быть без пробелов." }
        if InStr(abbr, ":")
            return { ok: false, message: "В сокращении нельзя использовать двоеточие." }
        if InStr(replacement, "`n") || InStr(replacement, "`r")
            return { ok: false, message: "Текст замены должен быть одной строкой." }
        if !this.IsAllowedOptions(options)
            return { ok: false, message: "Неизвестный режим хотстринга." }

        return { ok: true, message: "" }
    }

    static ParseFile(filePath, categoryId) {
        if (filePath = "" || !FileExist(filePath))
            return []

        cacheKey := StrLower(filePath "|" categoryId)
        try modified := FileGetTime(filePath, "M")
        catch
            modified := ""
        try size := FileGetSize(filePath)
        catch
            size := 0

        if this.parseFileCache.Has(cacheKey) {
            cached := this.parseFileCache[cacheKey]
            if (cached.modified = modified && cached.size = size)
                return cached.entries
        }

        entries := this.ParseLines(this.ReadLines(filePath), categoryId, filePath)
        this.parseFileCache[cacheKey] := {
            filePath: filePath,
            modified: modified,
            size: size,
            entries: entries
        }
        return entries
    }

    static ParseLines(lines, categoryId, filePath) {
        entries := []
        index := 0
        lineIndex := 1

        while (lineIndex <= lines.Length) {
            line := lines[lineIndex]
            if this.TryParseHotstringLine(line, &options, &abbr, &replacement, &disabled) {
                options := this.NormalizeOptions(options)
                startLine := lineIndex
                isBlock := false
                if (!disabled && Trim(replacement) = "" && lineIndex < lines.Length && Trim(lines[lineIndex + 1]) = "{"
                ) {
                    isBlock := true
                    lineIndex := this.BlockEndLine(lines, lineIndex + 1)
                }

                rawReplacement := replacement
                displayReplacement := isBlock
                    ? "{ код }"
                    : this.NormalizeReplacementForCategory(categoryId, replacement)
                editable := !disabled && !isBlock
                index += 1
                entries.Push({
                    id: String(startLine),
                    line: startLine,
                    index: index,
                    categoryId: categoryId,
                    file: filePath,
                    abbr: abbr,
                    replacement: displayReplacement,
                    rawReplacement: rawReplacement,
                    options: options,
                    optionsLabel: this.OptionsLabel(options),
                    disabled: disabled,
                    block: isBlock,
                    editable: editable
                })
            }
            lineIndex += 1
        }

        return entries
    }

    static AllEntries() {
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        entries := []
        for category in HotstringSettings.categories {
            filePath := this.CategoryFile(category.id)
            if (filePath = "" || !FileExist(filePath))
                continue

            for entry in this.ParseFile(filePath, category.id) {
                entry.categoryName := category.name
                entry.categoryDescription := category.description
                entry.categoryEnabled := HotstringSettings.IsEnabled(category.id)
                entries.Push(entry)
            }
        }
        return entries
    }

    static SearchEntries(entries, query, limit := 160, includeMetadata := true) {
        query := StrReplace(StrLower(Trim(query)), "ё", "е")
        if (query = "")
            return []

        results := []
        for entry in entries {
            if (entry.disabled || entry.abbr = "")
                continue

            abbr := StrReplace(StrLower(entry.abbr), "ё", "е")
            replacement := StrReplace(StrLower(entry.replacement), "ё", "е")
            score := -1

            if (abbr = query)
                score := 0
            else if (replacement = query)
                score := 1
            else if (InStr(abbr, query) = 1)
                score := 2
            else if (InStr(replacement, query) = 1)
                score := 3
            else if InStr(abbr, query)
                score := 4
            else if InStr(replacement, query)
                score := 5
            else if includeMetadata {
                if InStr(entry.categoryName, query)
                    score := 6
                else if (entry.HasOwnProp("categoryDescription") && InStr(entry.categoryDescription, query))
                    score := 7
                else if InStr(entry.optionsLabel, query)
                    score := 8
            }

            if (score < 0)
                continue

            this.InsertSearchResult(results, { score: score, entry: entry }, limit)
        }
        return results
    }

    static SearchableEntries(entries) {
        searchable := []
        for entry in entries {
            if (entry.disabled || entry.abbr = "")
                continue
            searchable.Push(entry)
        }
        return searchable
    }

    static InsertSearchResult(results, result, limit) {
        inserted := false
        for index, existing in results {
            compare := result.score - existing.score
            if (compare = 0)
                compare := StrCompare(result.entry.abbr, existing.entry.abbr, true)
            if (compare = 0)
                compare := StrCompare(result.entry.categoryName, existing.entry.categoryName, true)
            if (compare < 0) {
                results.InsertAt(index, result)
                inserted := true
                break
            }
        }

        if !inserted
            results.Push(result)
        if (results.Length > limit)
            results.RemoveAt(results.Length)
    }

    static ConflictGroups(entries, limit := 0) {
        byAbbr := Map()
        for entry in entries {
            if (entry.disabled || entry.block || entry.abbr = "" || entry.rawReplacement = "" || !entry.categoryEnabled
            )
                continue

            key := StrLower(entry.abbr)
            if !byAbbr.Has(key)
                byAbbr[key] := []
            byAbbr[key].Push(entry)
        }

        groups := []
        total := 0
        for key, items in byAbbr {
            replacements := Map()
            for entry in items
                replacements[entry.rawReplacement] := true

            if (replacements.Count <= 1)
                continue

            total += 1
            this.InsertConflictGroup(groups, { abbr: items[1].abbr, entries: items }, limit)
        }

        return { total: total, groups: groups }
    }

    static InsertConflictGroup(groups, group, limit) {
        inserted := false
        for index, existing in groups {
            if (StrCompare(group.abbr, existing.abbr, true) < 0) {
                groups.InsertAt(index, group)
                inserted := true
                break
            }
        }

        if !inserted
            groups.Push(group)
        if (limit > 0 && groups.Length > limit)
            groups.RemoveAt(groups.Length)
    }

    static SortHotstringFile(filePath, categoryId) {
        lines := this.ReadLines(filePath)
        header := []
        entries := []
        footer := []
        lineIndex := 1

        while (lineIndex <= lines.Length) {
            line := lines[lineIndex]
            if this.TryParseHotstringLine(line, &options, &abbr, &replacement, &disabled)
                break
            if (Trim(line) != "#HotIf")
                header.Push(line)
            lineIndex += 1
        }

        while (lineIndex <= lines.Length) {
            line := lines[lineIndex]
            if (Trim(line) = "#HotIf") {
                lineIndex += 1
                break
            }

            if this.TryParseHotstringLine(line, &options, &abbr, &replacement, &disabled) {
                blockLines := [line]
                startOrder := entries.Length + 1
                if (!disabled && Trim(replacement) = "" && lineIndex < lines.Length && Trim(lines[lineIndex + 1]) = "{"
                ) {
                    endLine := this.BlockEndLine(lines, lineIndex + 1)
                    loop endLine - lineIndex {
                        lineIndex += 1
                        blockLines.Push(lines[lineIndex])
                    }
                }
                entries.Push({ abbr: abbr, replacement: replacement, order: startOrder, lines: blockLines })
            }
            lineIndex += 1
        }

        while (lineIndex <= lines.Length) {
            if (Trim(lines[lineIndex]) != "")
                footer.Push(lines[lineIndex])
            lineIndex += 1
        }

        sorted := this.SortEntries(entries)
        output := []
        for line in header
            output.Push(line)
        for entry in sorted {
            for line in entry.lines
                output.Push(line)
        }
        for line in footer
            output.Push(line)

        this.WriteLines(filePath, output)
    }

    static SortEntries(entries) {
        result := []
        for entry in entries {
            inserted := false
            for index, existing in result {
                if (this.CompareHotstringEntries(entry, existing) < 0) {
                    result.InsertAt(index, entry)
                    inserted := true
                    break
                }
            }
            if !inserted
                result.Push(entry)
        }
        return result
    }

    static CompareHotstringEntries(left, right) {
        compare := StrCompare(this.HotstringSortKey(left.abbr), this.HotstringSortKey(right.abbr), "Locale")
        if (compare != 0)
            return compare

        leftReplacement := left.HasOwnProp("replacement") ? left.replacement : ""
        rightReplacement := right.HasOwnProp("replacement") ? right.replacement : ""
        compare := StrCompare(this.HotstringSortKey(leftReplacement), this.HotstringSortKey(rightReplacement), "Locale"
        )
        if (compare != 0)
            return compare

        leftOrder := left.HasOwnProp("order") ? left.order : 0
        rightOrder := right.HasOwnProp("order") ? right.order : 0
        return leftOrder - rightOrder
    }

    static HotstringSortKey(value) {
        return StrLower(Trim(value))
    }

    static FindEditableEntry(entries, entryId) {
        for entry in entries {
            if (entry.id = entryId && entry.editable)
                return entry
        }
        return ""
    }

    static FindDuplicate(entries, abbr, excludedId, options := "") {
        for entry in entries {
            if (entry.id != excludedId && !entry.disabled && this.AbbrMatches(entry.abbr, entry.options, abbr, options))
                return entry
        }
        return ""
    }

    static ValidateGlobalAbbreviationsAvailable(abbrs, options := "", excludedCategoryId := "", excludedEntryIds := "") {
        entries := this.AllEntries()
        excludedIds := Map()
        if IsObject(excludedEntryIds) {
            for entryId in excludedEntryIds
                excludedIds[String(entryId)] := true
        }

        for abbr in abbrs {
            duplicate := ""
            for entry in entries {
                if entry.disabled
                    continue
                if (excludedCategoryId != "" && entry.categoryId = excludedCategoryId && excludedIds.Has(String(entry.id)))
                    continue
                if this.AbbrMatches(entry.abbr, entry.options, abbr, options) {
                    duplicate := entry
                    break
                }
            }
            if !IsObject(duplicate)
                continue

            categoryName := duplicate.HasOwnProp("categoryName") ? duplicate.categoryName : duplicate.categoryId
            message := "Сокращение «" duplicate.abbr "» уже существует"
            if (categoryName != "")
                message .= " в категории «" categoryName "»"
            return { ok: false, message: message "." }
        }
        return { ok: true, message: "" }
    }

    static AbbrMatches(entryAbbr, entryOptions, abbr, options) {
        return this.AbbrRuntimeKey(entryAbbr) = this.AbbrRuntimeKey(abbr)
    }

    static AbbrRuntimeKey(abbr) {
        return StrReplace(StrLower(Trim(abbr)), "ё", "е")
    }

    static IsNamesCategory(categoryId) {
        return StrLower(Trim(categoryId)) = "imena"
    }

    static NormalizeReplacementForCategory(categoryId, replacement) {
        if !this.IsNamesCategory(categoryId)
            return replacement
        return Trim(RegExReplace(Trim(replacement), ":\s*$"))
    }

    static DecodeDelimitedList(encoded) {
        text := this.UrlDecode(encoded)
        items := []
        if InStr(text, Chr(0x1e)) {
            for part in StrSplit(text, Chr(0x1e)) {
                trimmed := Trim(part)
                if (trimmed != "")
                    items.Push(trimmed)
            }
        } else if (text != "")
            items.Push(text)
        return items
    }

    static AbbrListKey(abbr, options) {
        return this.AbbrRuntimeKey(abbr)
    }

    static PrepareAbbrList(abbrs, options) {
        if (abbrs.Length = 0)
            return { ok: false, message: "Введите хотя бы одно сокращение." }

        unique := []
        seen := Map()
        for abbr in abbrs {
            validation := this.ValidateEntryFields(abbr, "x", options)
            if !validation.ok
                return validation
            key := this.AbbrListKey(abbr, options)
            if seen.Has(key)
                return { ok: false, message: "Сокращения в списке не должны повторяться: " abbr "." }
            seen[key] := true
            unique.Push(abbr)
        }
        return { ok: true, abbrs: unique }
    }

    static EntryIdSet(entryIds) {
        set := Map()
        for entryId in entryIds
            set[entryId] := true
        return set
    }

    static SortIntegersDescending(values) {
        result := []
        for value in values
            result.Push(Integer(value))
        if (result.Length < 2)
            return result

        loop result.Length - 1 {
            i := A_Index
            maxIndex := i
            loop result.Length - i {
                candidate := i + A_Index
                if (result[candidate] > result[maxIndex])
                    maxIndex := candidate
            }
            if (maxIndex != i) {
                temp := result[i]
                result[i] := result[maxIndex]
                result[maxIndex] := temp
            }
        }
        return result
    }

    static FindDuplicateOutsideGroup(entries, abbr, options, excludedIds) {
        for entry in entries {
            if (excludedIds.Has(entry.id) || entry.disabled)
                continue
            if this.AbbrMatches(entry.abbr, entry.options, abbr, options)
                return entry
        }
        return ""
    }

    static AddEntriesToCategoryFile(categoryId, abbrs, replacement, options, &filePath, &addedEntries, &entryCount,
        duplicatePrefix) {
        filePath := this.CategoryFile(categoryId)
        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)

        for abbr in abbrs {
            duplicate := this.FindDuplicate(entries, abbr, "", options)
            if IsObject(duplicate)
                return { ok: false, message: duplicatePrefix duplicate.abbr "." }
        }

        insertAt := this.InsertLineIndex(lines)
        for abbr in abbrs {
            lines.InsertAt(insertAt, this.HotstringLine(options, abbr, replacement))
            insertAt += 1
        }
        this.WriteLines(filePath, lines)
        this.SortHotstringFile(filePath, categoryId)

        entries := this.ParseFile(filePath, categoryId)
        entryCount := entries.Length
        addedEntries := []
        for abbr in abbrs {
            addedEntry := this.FindAddedEntry(entries, abbr, replacement, options)
            if !IsObject(addedEntry)
                return { ok: false, message: "Сокращение записано, но не удалось прочитать его из файла." }
            addedEntries.Push(addedEntry)
        }
        return { ok: true, message: "" }
    }

    static RemoveGroupEntries(categoryId, entryIds, notify := true) {
        filePath := this.CategoryFile(categoryId)
        if (filePath = "" || !FileExist(filePath))
            return { ok: false, message: "Файл темы не найден." }

        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)
        excludedIds := this.EntryIdSet(entryIds)
        linesToRemove := []
        for entry in entries {
            if (entry.editable && excludedIds.Has(entry.id))
                linesToRemove.Push(entry.line)
        }
        if (linesToRemove.Length = 0)
            return { ok: false, message: "Эти строки нельзя удалить." }

        linesToRemove := this.SortIntegersDescending(linesToRemove)
        for lineNum in linesToRemove
            lines.RemoveAt(lineNum)

        this.WriteLines(filePath, lines)
        this.SortHotstringFile(filePath, categoryId)
        rebuildStarted := notify ? this.AfterSourceChanged(categoryId, filePath) : false
        return { ok: true, message: "Сокращения удалены.", rebuildStarted: rebuildStarted }
    }

    static SyncGroupResult(categoryId, encodedEntryIds, encodedAbbrs, encodedReplacement, encodedOptions,
        asDashboard := false, encodedQuery := "") {
        entryIds := this.DecodeDelimitedList(encodedEntryIds)
        abbrs := this.DecodeDelimitedList(encodedAbbrs)
        replacement := this.NormalizeReplacementForCategory(categoryId, this.UrlDecode(encodedReplacement))
        options := this.NormalizeOptions(this.UrlDecode(encodedOptions))
        prepared := this.PrepareAbbrList(abbrs, options)
        if !prepared.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, prepared.message)

        validation := this.ValidateEntryFields(prepared.abbrs[1], replacement, options)
        if !validation.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, validation.message)

        filePath := this.CategoryFile(categoryId)
        if (filePath = "" || !FileExist(filePath))
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, "Файл темы не найден.")

        lines := this.ReadLines(filePath)
        entries := this.ParseLines(lines, categoryId, filePath)
        excludedIds := this.EntryIdSet(entryIds)
        if (excludedIds.Count = 0)
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, "Не хватает данных для изменения.")

        available := this.ValidateGlobalAbbreviationsAvailable(prepared.abbrs, options, categoryId, entryIds)
        if !available.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, available.message)

        for abbr in prepared.abbrs {
            duplicate := this.FindDuplicateOutsideGroup(entries, abbr, options, excludedIds)
            if IsObject(duplicate)
                return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false,
                    "Такое сокращение уже есть в этой теме: " duplicate.abbr ".")
        }

        removed := this.RemoveGroupEntries(categoryId, entryIds, false)
        if !removed.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, removed.message)

        addedEntries := []
        entryCount := 0
        added := this.AddEntriesToCategoryFile(
            categoryId,
            prepared.abbrs,
            replacement,
            options,
            &filePath,
            &addedEntries,
            &entryCount,
            "Такое сокращение уже есть в этой теме: "
        )
        if !added.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, added.message)

        rebuildStarted := this.AfterSourceChanged(categoryId, filePath)
        return this.EntryActionJson(categoryId, asDashboard, encodedQuery, true, "Изменения сохранены.", rebuildStarted)
    }

    static DeleteGroupResult(categoryId, encodedEntryIds, asDashboard := false, encodedQuery := "") {
        entryIds := this.DecodeDelimitedList(encodedEntryIds)
        if (entryIds.Length = 0)
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, "Не хватает данных для удаления.")

        removed := this.RemoveGroupEntries(categoryId, entryIds)
        if !removed.ok
            return this.EntryActionJson(categoryId, asDashboard, encodedQuery, false, removed.message)

        return this.EntryActionJson(categoryId, asDashboard, encodedQuery, true, removed.message, removed.rebuildStarted)
    }

    static FindAddedEntry(entries, abbr, replacement, options) {
        for entry in entries {
            if (!entry.disabled && entry.abbr = abbr && entry.rawReplacement = replacement && entry.options = options)
                return entry
        }
        return ""
    }

    static InsertLineIndex(lines) {
        index := lines.Length + 1
        loop lines.Length {
            reverseIndex := lines.Length - A_Index + 1
            if (Trim(lines[reverseIndex]) = "#HotIf") {
                index := reverseIndex
                break
            }
        }
        return index
    }

    static BlockEndLine(lines, openLine) {
        depth := 0
        lineIndex := openLine
        while (lineIndex <= lines.Length) {
            line := lines[lineIndex]
            depth += this.CountChar(line, "{")
            depth -= this.CountChar(line, "}")
            if (depth <= 0)
                return lineIndex
            lineIndex += 1
        }
        return openLine
    }

    static CountChar(value, char) {
        count := 0
        loop StrLen(value) {
            if (SubStr(value, A_Index, 1) = char)
                count += 1
        }
        return count
    }

    static TryParseHotstringLine(line, &options, &abbr, &replacement, &disabled) {
        disabled := false
        if RegExMatch(line, "^\s*;\s*:([^:]*):([^:]*)::(.*)$", &match) {
            disabled := true
            options := match[1]
            abbr := match[2]
            replacement := match[3]
            return true
        }

        if RegExMatch(line, "^\s*:([^:]*):([^:]*)::(.*)$", &match) {
            options := match[1]
            abbr := match[2]
            replacement := match[3]
            return true
        }

        options := ""
        abbr := ""
        replacement := ""
        return false
    }

    static HotstringLine(options, abbr, replacement) {
        return ":" options ":" abbr "::" replacement
    }

    static NormalizeOptions(options) {
        options := Trim(options)
        options := StrReplace(options, " ", "")
        options := StrReplace(options, "`t", "")
        parsed := this.ParseOptions(options)
        return parsed.ok ? parsed.canonical : options
    }

    static IsAllowedOptions(options) {
        return this.ParseOptions(options).ok
    }

    static OptionsLabel(options) {
        parsed := this.ParseOptions(options)
        if !parsed.ok
            return options

        return this.ComposeOptionsLabel(parsed)
    }

    static CapitalizeLabelWord(text) {
        if (text = "")
            return text
        return StrUpper(SubStr(text, 1, 1)) SubStr(text, 2)
    }

    static ComposeOptionsLabel(parsed) {
        modifiers := []
        if parsed.flags.Has("?")
            modifiers.Push("внутри слова")
        if parsed.flags.Has("B0")
            modifiers.Push("без стирания")
        if (parsed.caseMode = "C")
            modifiers.Push("точный регистр")
        else if (parsed.caseMode = "C1")
            modifiers.Push("регистр результата")
        if parsed.flags.Has("O")
            modifiers.Push("без символа после")
        if (parsed.sendMode = "R")
            modifiers.Push("как есть")
        else if (parsed.sendMode = "T")
            modifiers.Push("обычный текст")
        if parsed.flags.Has("Z")
            modifiers.Push("сброс")

        if parsed.flags.Has("*") {
            if (modifiers.Length = 0)
                return "Мгновенный"
            result := "Мгновенный"
            for part in modifiers
                result .= " · " part
            return result
        }

        if (modifiers.Length = 0)
            return "Стандартный"
        if (modifiers.Length = 1)
            return this.CapitalizeLabelWord(modifiers[1])

        result := "Стандартный"
        for part in modifiers
            result .= " · " part
        return result
    }

    static ParseOptions(options) {
        options := StrReplace(Trim(options), " ", "")
        options := StrReplace(options, "`t", "")
        options := StrReplace(options, "с", "c")
        options := StrReplace(options, "С", "C")
        options := StrUpper(options)

        flags := Map()
        caseMode := ""
        sendMode := ""
        index := 1

        while (index <= StrLen(options)) {
            token2 := SubStr(options, index, 2)
            if (token2 = "C1") {
                if (caseMode != "")
                    return { ok: false }
                caseMode := "C1"
                index += 2
                continue
            }

            if (token2 = "B0") {
                if flags.Has("B0")
                    return { ok: false }
                flags["B0"] := true
                index += 2
                continue
            }

            token := SubStr(options, index, 1)
            switch token {
                case "":
                    break
                case "*", "?", "O", "Z":
                    if flags.Has(token)
                        return { ok: false }
                    flags[token] := true
                case "C":
                    if (caseMode != "")
                        return { ok: false }
                    caseMode := "C"
                case "R", "T":
                    if (sendMode != "")
                        return { ok: false }
                    sendMode := token
                default:
                    return { ok: false }
            }
            index += 1
        }

        canonical := caseMode
        if flags.Has("*")
            canonical .= "*"
        if flags.Has("?")
            canonical .= "?"
        if flags.Has("B0")
            canonical .= "B0"
        if flags.Has("O")
            canonical .= "O"
        canonical .= sendMode
        if flags.Has("Z")
            canonical .= "Z"

        return { ok: true, canonical: canonical, flags: flags, caseMode: caseMode, sendMode: sendMode }
    }

    static ReadLines(filePath) {
        if !FileExist(filePath)
            return []
        return StrSplit(FileRead(filePath, "UTF-8"), "`n", "`r")
    }

    static WriteLines(filePath, lines) {
        file := FileOpen(filePath, "w", "UTF-8-RAW")
        if !IsObject(file)
            throw Error("Не удалось открыть файл для записи: " filePath)

        for index, line in lines {
            if (index > 1)
                file.Write("`n")
            file.Write(line)
        }
        file.Close()
        this.InvalidateParseCache(filePath)
    }

    static InvalidateParseCache(filePath := "") {
        if (filePath = "") {
            this.parseFileCache := Map()
            return
        }

        keys := []
        for key, cached in this.parseFileCache {
            if (cached.filePath = filePath)
                keys.Push(key)
        }

        for key in keys
            this.parseFileCache.Delete(key)
    }

    static WriteCategoryFile(filePath, categoryId, entries) {
        category := this.CategoryInfo(categoryId)
        output := [
            "; " category.name
        ]

        sortable := []
        for entry in entries {
            if (entry.disabled || entry.block || entry.abbr = "" || entry.rawReplacement = "")
                continue
            replacement := this.NormalizeReplacementForCategory(categoryId, entry.rawReplacement)
            if (replacement = "")
                continue
            sortable.Push({
                abbr: entry.abbr,
                replacement: replacement,
                order: sortable.Length + 1,
                lines: [this.HotstringLine(entry.options, entry.abbr, replacement)]
            })
        }

        for entry in this.SortEntries(sortable) {
            for line in entry.lines
                output.Push(line)
        }
        this.WriteLines(filePath, output)
    }

    static AfterSourceChanged(categoryId, filePath) {
        this.RegenerateHotstringsIndex()
        overridePath := HotstringRuntime.PersistCategoryOverride(categoryId, filePath)
        if (overridePath != "")
            HotstringRuntime.ApplyCategoryOverride(categoryId, overridePath)
        else
            HotstringRuntime.ApplyCategoryOverride(categoryId, filePath)
        HotstringGuard.LoadAbbreviations()
        return false
    }

    static AfterEntryAdded(categoryId, filePath, entry) {
        overridePath := HotstringRuntime.PersistCategoryOverride(categoryId, filePath)
        if (overridePath != "")
            this.InvalidateParseCache(overridePath)

        HotstringRuntime.ApplyAddedEntry(categoryId, entry)
        return false
    }

    static RegenerateHotstringsIndex() {
        sourceRoot := this.SourceRoot()
        if (sourceRoot = "")
            return false

        hotstringsDir := sourceRoot "\includes\hotstrings"
        outputPath := sourceRoot "\resources\hotstrings.txt"
        DirCreate(sourceRoot "\resources")

        files := []
        loop files hotstringsDir "\*.ahk", "F"
            files.Push(A_LoopFileFullPath)
        files := this.SortTextArray(files)

        seen := Map()
        output := []
        for filePath in files {
            category := this.FileStem(filePath)
            for rawLine in this.ReadLines(filePath) {
                line := Trim(rawLine)
                if (line = "" || SubStr(line, 1, 1) = ";")
                    continue

                if RegExMatch(line, "^#HotIf\b")
                    continue

                if RegExMatch(line, "^:([^:]*):([^:]*)::", &match) {
                    options := match[1]
                    abbr := match[2]
                    if (abbr != "" && !InStr(options, "?")) {
                        key := category "||" abbr
                        if !seen.Has(key) {
                            seen[key] := true
                            output.Push(category "|" abbr)
                        }
                    }
                }
            }
        }

        this.WriteLines(outputPath, output)
        return true
    }

    static SortTextArray(values) {
        result := []
        for value in values {
            inserted := false
            for index, existing in result {
                if (StrCompare(value, existing, true) < 0) {
                    result.InsertAt(index, value)
                    inserted := true
                    break
                }
            }
            if !inserted
                result.Push(value)
        }
        return result
    }

    static CategoryFile(categoryId) {
        if !A_IsCompiled {
            sourceFile := this.SourceCategoryFile(categoryId)
            if (sourceFile != "" && FileExist(sourceFile))
                return sourceFile
        }

        return HotstringRuntime.EnsureUserCategoryFile(categoryId)
    }

    static SourceCategoryFile(categoryId) {
        sourceRoot := this.SourceRoot()
        return sourceRoot = "" ? "" : sourceRoot "\includes\hotstrings\" categoryId ".ahk"
    }

    static FileStem(filePath) {
        SplitPath(filePath, , , , &nameNoExt)
        return nameNoExt
    }

    static SourceRoot() {
        if !A_IsCompiled
            return A_ScriptDir

        candidate := RegExReplace(A_ScriptDir, "\\dist$")
        if (candidate != A_ScriptDir && FileExist(candidate "\TypeMate.ahk") && DirExist(candidate "\includes\hotstrings"
        ))
            return candidate

        return ""
    }

    static CategoryInfo(categoryId) {
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        for category in HotstringSettings.categories {
            if (category.id = categoryId)
                return category
        }
        return { id: categoryId, name: categoryId, description: "" }
    }

    static EntriesJson(entries) {
        json := "["
        for index, entry in entries {
            if (index > 1)
                json .= ","
            json .= this.EntryJson(entry)
        }
        return json . "]"
    }

    static EntryJson(entry) {
        json := "{"
        json .= '"id":"' this.JsonEscape(entry.id) '",'
        json .= '"abbr":"' this.JsonEscape(entry.abbr) '",'
        json .= '"replacement":"' this.JsonEscape(entry.replacement) '",'
        json .= '"options":"' this.JsonEscape(entry.options) '",'
        json .= '"optionsLabel":"' this.JsonEscape(entry.optionsLabel) '",'
        json .= '"line":' entry.line ","
        json .= '"editable":' (entry.editable ? "true" : "false") ","
        json .= '"disabled":' (entry.disabled ? "true" : "false") ","
        json .= '"block":' (entry.block ? "true" : "false")
        json .= "}"
        return json
    }

    static SearchEntriesJson(results) {
        json := "["
        for index, result in results {
            if (index > 1)
                json .= ","
            json .= this.DashboardEntryJson(result.entry)
        }
        return json . "]"
    }

    static ConflictGroupsJson(groups) {
        json := "["
        for index, group in groups {
            if (index > 1)
                json .= ","
            json .= "{"
            json .= '"abbr":"' this.JsonEscape(group.abbr) '",'
            json .= '"entries":' this.DashboardEntriesJson(group.entries)
            json .= "}"
        }
        return json . "]"
    }

    static DashboardEntriesJson(entries) {
        json := "["
        for index, entry in entries {
            if (index > 1)
                json .= ","
            json .= this.DashboardEntryJson(entry)
        }
        return json . "]"
    }

    static HydrateDashboardEntry(entry, categoryId := "") {
        if !IsObject(entry)
            return entry

        if (categoryId = "")
            categoryId := entry.categoryId

        category := this.CategoryInfo(categoryId)
        entry.categoryName := category.name
        entry.categoryDescription := category.description
        entry.categoryEnabled := HotstringSettings.IsEnabled(categoryId)
        return entry
    }

    static DashboardEntryJson(entry) {
        json := "{"
        json .= '"id":"' this.JsonEscape(entry.id) '",'
        json .= '"categoryId":"' this.JsonEscape(entry.categoryId) '",'
        json .= '"categoryName":"' this.JsonEscape(entry.categoryName) '",'
        json .= '"categoryDescription":"' this.JsonEscape(entry.HasOwnProp("categoryDescription") ? entry.categoryDescription :
            "") '",'
        json .= '"categoryEnabled":' (entry.categoryEnabled ? "true" : "false") ","
        json .= '"abbr":"' this.JsonEscape(entry.abbr) '",'
        json .= '"replacement":"' this.JsonEscape(entry.replacement) '",'
        json .= '"options":"' this.JsonEscape(entry.options) '",'
        json .= '"optionsLabel":"' this.JsonEscape(entry.optionsLabel) '",'
        json .= '"line":' (entry.HasOwnProp("line") ? entry.line : 0) ","
        json .= '"editable":' (entry.editable ? "true" : "false") ","
        json .= '"disabled":' (entry.HasOwnProp("disabled") && entry.disabled ? "true" : "false") ","
        json .= '"block":' (entry.HasOwnProp("block") && entry.block ? "true" : "false")
        json .= "}"
        return json
    }

    static CategoryCreatedJson(ok, message := "", category := "") {
        json := "{"
        json .= '"type":"hotstringCategoryCreated",'
        json .= '"ok":' (ok ? "true" : "false") ","
        json .= '"message":"' this.JsonEscape(message) '",'
        json .= '"categories":' this.CategoriesJson() ","
        if IsObject(category)
            json .= '"category":' this.CategorySummaryJson(category)
        else
            json .= '"category":null'
        json .= ',"archivedCategories":' this.ArchivedCategoriesJson()
        json .= "}"
        return json
    }

    static CategoriesJson() {
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        json := "["
        for index, category in HotstringSettings.categories {
            if (index > 1)
                json .= ","
            json .= this.CategorySummaryJson(category, false)
        }
        return json . "]"
    }

    static ArchivedCategoriesJson() {
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        json := "["
        for index, category in HotstringSettings.archivedCategories {
            if (index > 1)
                json .= ","
            json .= this.CategorySummaryJson(category, true)
        }
        return json . "]"
    }

    static CategorySummaryJson(category, archived := false, entryCount := "__auto__") {
        if (entryCount = "__auto__")
            entryCount := this.CategoryEntryCount(category.id)

        json := "{"
        json .= '"id":"' this.JsonEscape(category.id) '",'
        json .= '"name":"' this.JsonEscape(category.name) '",'
        json .= '"description":"' this.JsonEscape(category.description) '",'
        json .= '"enabled":' (!archived && HotstringSettings.IsEnabled(category.id) ? "true" : "false") ","
        json .= '"user":' (category.HasOwnProp("user") && category.user ? "true" : "false") ","
        json .= '"archived":' (archived ? "true" : "false") ","
        json .= '"entryCount":' entryCount
        if (archived) {
            if (category.HasOwnProp("archivedAt") && category.archivedAt != "")
                json .= ',"archivedAt":"' this.JsonEscape(category.archivedAt) '"'
        }
        json .= "}"
        return json
    }

    static CategoryEntryCount(categoryId) {
        if !A_IsCompiled {
            filePath := this.SourceCategoryFile(categoryId)
            if (filePath != "" && FileExist(filePath))
                return this.ParseFile(filePath, categoryId).Length
        }

        filePath := HotstringRuntime.UserCategoryFile(categoryId)
        if (filePath = "" || !FileExist(filePath))
            return HotstringRuntime.BaselineEntries(categoryId).Length

        return this.ParseFile(filePath, categoryId).Length
    }

    static ArchivedCategoryEntryCount(categoryId) {
        return this.CategoryEntryCount(categoryId)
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
        value := StrReplace(value, "+", " ")
        dataBuffer := Buffer(StrLen(value) * 4 + 4, 0)
        length := 0
        index := 1

        while (index <= StrLen(value)) {
            char := SubStr(value, index, 1)
            if (char = "%" && index + 2 <= StrLen(value)) {
                hex := SubStr(value, index + 1, 2)
                if RegExMatch(hex, "i)^[0-9a-f]{2}$") {
                    NumPut("UChar", this.HexByte(hex), dataBuffer, length)
                    length += 1
                    index += 3
                    continue
                }
            }

            charBuffer := Buffer(StrPut(char, "UTF-8"), 0)
            byteCount := StrPut(char, charBuffer, "UTF-8") - 1
            loop byteCount {
                NumPut("UChar", NumGet(charBuffer, A_Index - 1, "UChar"), dataBuffer, length)
                length += 1
            }
            index += 1
        }

        return StrGet(dataBuffer, length, "UTF-8")
    }

    static HexByte(hex) {
        digits := "0123456789ABCDEF"
        hex := StrUpper(hex)
        high := InStr(digits, SubStr(hex, 1, 1)) - 1
        low := InStr(digits, SubStr(hex, 2, 1)) - 1
        return high * 16 + low
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }
}
