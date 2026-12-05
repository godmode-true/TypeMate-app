class HotstringRuntime {
    static userSubdir := "hotstrings"
    static catalogRevisionFile := "hotstrings-revision.txt"
    static appliedByCategory := Map()

    static ApplyUserOverrides() {
        try {
            HotstringGuard.LoadAbbreviations()
        } catch as err {
            AppErrorHandler.Report("HotstringRuntime.ApplyUserOverrides", err)
        }
    }

    static ApplyCategoryOverride(categoryId, filePath := "") {
        if (filePath = "")
            filePath := this.UserCategoryFile(categoryId)
        if !FileExist(filePath)
            return false

        this.PersistCategoryOverride(categoryId, filePath)
        this.appliedByCategory[categoryId] := true
        HotstringGuard.LoadAbbreviations()
        this.MarkStyleDataChanged()
        return true
    }

    static ApplyAddedEntry(categoryId, entry) {
        registered := this.CanRegisterEntry(entry)
        if registered {
            this.appliedByCategory[categoryId] := true
            HotstringGuard.LoadAbbreviations()
        }
        this.MarkStyleDataChanged()
        return registered
    }

    static DisableAppliedCategory(categoryId) {
        if this.appliedByCategory.Has(categoryId)
            this.appliedByCategory.Delete(categoryId)
    }

    static PersistCategoryOverride(categoryId, filePath) {
        if (filePath = "" || !FileExist(filePath))
            return ""

        target := this.UserCategoryFile(categoryId)
        DirCreate(this.UserCategoryDir())

        if (this.NormalizePath(filePath) != this.NormalizePath(target))
            FileCopy(filePath, target, true)

        return target
    }

    static EnsureUserCategoryFile(categoryId) {
        target := this.UserCategoryFile(categoryId)
        if FileExist(target)
            return target

        entries := this.BaselineEntries(categoryId)
        if (entries.Length = 0 && !HotstringSettings.IsUserCategory(categoryId) && categoryId != HotstringSettings.DefaultCategoryId())
            return ""

        DirCreate(this.UserCategoryDir())
        HotstringEditor.WriteCategoryFile(target, categoryId, entries)
        return target
    }

    static BaselineEntries(categoryId) {
        if A_IsCompiled {
            entries := this.CatalogEntries(categoryId)
            if (entries.Length > 0)
                return entries
        }

        sourceFile := HotstringEditor.SourceCategoryFile(categoryId)
        if (sourceFile != "" && FileExist(sourceFile))
            return HotstringEditor.ParseFile(sourceFile, categoryId)

        return this.CatalogEntries(categoryId)
    }

    static CatalogEntries(categoryId := "") {
        static cachedPath := "", cachedContent := "", byCategory := Map()
        path := AppPaths.HotstringsCatalogPath()
        entries := []
        if !FileExist(path)
            return entries

        content := FileRead(path, "UTF-8")
        if (path != cachedPath || content !== cachedContent) {
            cachedPath := path
            cachedContent := content
            byCategory := Map()
        }
        if byCategory.Has(categoryId)
            return byCategory[categoryId]

        index := 0
        for rawLine in StrSplit(content, "`n", "`r") {
            line := Trim(rawLine)
            if (line = "" || SubStr(line, 1, 1) = ";")
                continue

            parts := StrSplit(line, "|", , 4)
            if (parts.Length < 4)
                continue

            entryCategory := HotstringEditor.UrlDecode(parts[1])
            if (categoryId != "" && entryCategory != categoryId)
                continue

            options := HotstringEditor.NormalizeOptions(HotstringEditor.UrlDecode(parts[2]))
            abbr := HotstringEditor.UrlDecode(parts[3])
            replacement := HotstringEditor.UrlDecode(parts[4])
            if (entryCategory = "" || abbr = "" || replacement = "")
                continue

            index += 1
            entries.Push({
                id: "catalog-" index,
                line: index,
                index: index,
                categoryId: entryCategory,
                file: path,
                abbr: abbr,
                replacement: replacement,
                rawReplacement: replacement,
                options: options,
                optionsLabel: HotstringEditor.OptionsLabel(options),
                disabled: false,
                block: false,
                editable: true
            })
        }

        byCategory[categoryId] := entries
        return entries
    }

    static CanRegisterEntry(entry) {
        return IsObject(entry) && !entry.disabled && !entry.block && entry.abbr != "" && entry.rawReplacement != ""
    }

    static UserCategoryDir() {
        return AppPaths.UserDataFile(this.userSubdir)
    }

    static UserCategoryFile(categoryId) {
        return this.UserCategoryDir() "\" categoryId ".ahk"
    }

    static StyleRevision(increment := false) {
        static revision := 0
        if increment
            revision += 1
        return revision
    }

    static MarkStyleDataChanged() {
        this.StyleRevision(true)
        this.NotifyCatalogChanged()
    }

    static CatalogRevisionPath() {
        return AppPaths.UserDataFile(this.catalogRevisionFile)
    }

    static NotifyCatalogChanged() {
        static sequence := 0
        sequence += 1
        try {
            DirCreate(AppPaths.UserDataDir())
            path := this.CatalogRevisionPath()
            token := A_NowUTC "." A_TickCount "." DllCall("GetCurrentProcessId", "UInt") "." sequence
            if !AppUtil.WriteTextAtomic(path, token, "UTF-8")
                throw Error("Не удалось обновить ревизию каталога сокращений.")
            return true
        } catch as err {
            AppErrorHandler.Report("HotstringRuntime.NotifyCatalogChanged", err)
            return false
        }
    }

    static NormalizePath(path) {
        return AppUtil.NormalizePath(path)
    }
}
