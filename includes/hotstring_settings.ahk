class HotstringSettings {
    static section := "Hotstrings"
    static featureEnabledKey := "__enabled"
    static userCategorySection := "HotstringCategories"
    static userCategorySectionPrefix := "HotstringCategory."
    static initialized := false
    static featureEnabled := true
    static enabled := Map()
    static builtinCategories := [{ id: "base", name: "Основные", description: "Частые фразы, связки, сокращения." }, { id: "food_drinks",
        name: "Еда и напитки", description: "Напитки, снеки, сладости, фастфуд." }, { id: "beer", name: "Пиво",
            description: "Пивные бренды, названия." }, { id: "shopping", name: "Покупки и доставка", description: "Маркетплейсы, магазины, доставка." }, { id: "banks",
                name: "Банки", description: "Банки, финсервисы." }, { id: "tobacco", name: "Табак", description: "Сигареты, стики, устройства, бренды." }, { id: "internet",
                    name: "Интернет", description: "Соцсети, мессенджеры, поисковики." }, { id: "gadgets", name: "Гаджеты",
                        description: "Устройства, платформы, бренды." }, { id: "kazahstan", name: "Казахстан",
                            description: "Термины, бренды, фразы о Казахстане." }, { id: "kids", name: "Игры и дети",
                                description: "Игры, приставки, игрушки, детские бренды." }, { id: "cars", name: "Авто",
                                    description: "Марки авто, модели, дилеры." }
    ]
    static categories := []
    static archivedCategories := []
    static fallbackCategoryId := ""

    static Init() {
        if this.initialized
            return

        this.categories := []
        this.archivedCategories := []
        this.enabled := Map()
        DirCreate(AppPaths.UserDataDir())
        this.featureEnabled := this.ReadFeatureEnabled()
        for category in this.builtinCategories {
            archived := this.IsCategoryArchivedInSettings(category.id)
            builtinCategory := { id: category.id, name: category.name, description: category.description, user: false,
                archived: archived }
            if (archived) {
                archivedAt := IniRead(this.SettingsPath(), this.userCategorySectionPrefix category.id, "ArchivedAt", ""
                )
                if (archivedAt != "")
                    builtinCategory.archivedAt := archivedAt
                this.archivedCategories.Push(builtinCategory)
            } else {
                this.categories.Push(builtinCategory)
            }
        }
        this.LoadUserCategories()
        this.RecoverOrphanUserCategoryFiles()
        this.fallbackCategoryId := this.EnsureDefaultCategory()
        this.SortCategoriesByName()
        this.SortArchivedCategoriesByName()

        for category in this.categories {
            value := IniRead(this.SettingsPath(), this.section, category.id, "__missing__")
            if (category.id = "food_drinks") {
                legacySweets := IniRead(this.SettingsPath(), this.section, "sweets", "__missing__")
                legacyFastfood := IniRead(this.SettingsPath(), this.section, "fastfood", "__missing__")
                if (value != "1" && (legacySweets = "1" || legacyFastfood = "1")) {
                    value := "1"
                    IniWrite(value, this.SettingsPath(), this.section, category.id)
                }
            }
            if (value = "__missing__")
                value := "1"
            this.enabled[category.id] := value != "0"
        }
        this.initialized := true
    }

    static EnsureDefaultCategory() {
        name := "Прочее"
        for category in this.categories {
            if (this.CategorySortKey(category) = "прочее")
                return category.id
        }
        for index, category in this.archivedCategories {
            if (this.CategorySortKey(category) != "прочее")
                continue
            this.archivedCategories.RemoveAt(index)
            category.archived := false
            this.categories.Push(category)
            section := this.userCategorySectionPrefix category.id
            enabled := IniRead(this.SettingsPath(), section, "WasEnabled", "1") != "0"
            IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, category.id)
            this.PersistCategoryArchiveState(category, false, enabled)
            return category.id
        }
        id := this.UniqueCategoryId("typemate_misc")
        category := { id: id, name: name, description: "Сокращения без отдельной категории.", user: false, archived: false }
        this.categories.Push(category)
        if (id != "typemate_misc") {
            category.user := true
            this.PersistUserCategory(category)
        }
        return id
    }

    static DefaultCategoryId() {
        if !this.initialized
            this.Init()
        return this.fallbackCategoryId
    }

    static IsFeatureEnabled() {
        if !this.initialized
            this.Init()

        return this.featureEnabled
    }

    static SetFeatureEnabled(enabled) {
        if !this.initialized
            this.Init()

        enabled := !!enabled
        this.featureEnabled := enabled
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, this.featureEnabledKey)
        HotstringGuard.Reset()
        if HotstringGuard.initialized
            HotstringGuard.SyncForActiveWindow()
        return enabled
    }

    static IsEnabled(id) {
        if !this.initialized
            this.Init()

        return this.enabled.Has(id) && this.enabled[id]
    }

    static SetEnabled(id, enabled) {
        if !this.initialized
            this.Init()

        if !this.HasCategory(id)
            return false

        enabled := !!enabled
        this.enabled[id] := enabled
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, id)
        HotstringGuard.Reset()
        return enabled
    }

    static ResetEnabledToDefaults() {
        if !this.initialized
            this.Init()

        this.featureEnabled := true
        IniWrite("1", this.SettingsPath(), this.section, this.featureEnabledKey)
        for category in this.categories {
            this.enabled[category.id] := true
            IniWrite("1", this.SettingsPath(), this.section, category.id)
        }

        HotstringGuard.Reset()
        if HotstringGuard.initialized
            HotstringGuard.SyncForActiveWindow()
        return true
    }

    static ReadFeatureEnabled() {
        value := IniRead(this.SettingsPath(), this.section, this.featureEnabledKey, "__missing__")
        if (value = "__missing__")
            value := "1"
        enabled := value != "0"
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, this.featureEnabledKey)
        return enabled
    }

    static CategoriesJson() {
        if !this.initialized
            this.Init()

        json := "["
        for index, category in this.categories {
            if (index > 1)
                json .= ","

            json .= "{"
            json .= '"id":"' this.JsonEscape(category.id) '",'
            json .= '"name":"' this.JsonEscape(category.name) '",'
            json .= '"description":"' this.JsonEscape(category.description) '",'
            json .= '"enabled":' (this.IsEnabled(category.id) ? "true" : "false") ","
            json .= '"user":' (category.HasOwnProp("user") && category.user ? "true" : "false") ","
            json .= '"archived":false'
            json .= "}"
        }
        return json . "]"
    }

    static ArchivedCategoriesJson() {
        if !this.initialized
            this.Init()

        json := "["
        for index, category in this.archivedCategories {
            if (index > 1)
                json .= ","

            json .= "{"
            json .= '"id":"' this.JsonEscape(category.id) '",'
            json .= '"name":"' this.JsonEscape(category.name) '",'
            json .= '"description":"' this.JsonEscape(category.description) '",'
            json .= '"enabled":false,'
            json .= '"user":' (category.HasOwnProp("user") && category.user ? "true" : "false") ","
            json .= '"archived":true'
            if (category.HasOwnProp("archivedAt") && category.archivedAt != "")
                json .= ',"archivedAt":"' this.JsonEscape(category.archivedAt) '"'
            json .= "}"
        }
        return json . "]"
    }

    static HasCategory(id) {
        if !this.initialized
            this.Init()

        for category in this.categories {
            if (category.id = id)
                return true
        }
        return false
    }

    static IsUserCategory(id) {
        if !this.initialized
            this.Init()

        category := this.FindCategory(id)
        return IsObject(category) && category.HasOwnProp("user") && category.user
    }

    static HasArchivedCategory(id) {
        if !this.initialized
            this.Init()

        return this.FindArchivedCategoryIndex(id) > 0
    }

    static PrepareUserCategory(name, description := "") {
        if !this.initialized
            this.Init()

        name := this.NormalizeCategoryText(name)
        description := this.NormalizeCategoryText(description)
        if (name = "")
            return { ok: false, message: "Введите название категории." }
        if (StrLen(name) > 48)
            return { ok: false, message: "Название категории должно быть не длиннее 48 символов." }
        if (StrLen(description) > 120)
            return { ok: false, message: "Описание должно быть не длиннее 120 символов." }
        if this.HasCategoryName(name)
            return { ok: false, message: "Категория с таким названием уже есть." }
        if this.HasArchivedCategoryName(name)
            return { ok: false, message: "Категория с таким названием находится в архиве. Восстановите её в разделе «Архив»." }

        if (description = "")
            description := "Пользовательская категория сокращений."

        id := this.UniqueCategoryId(this.Slugify(name))
        return {
            ok: true,
            message: "",
            category: { id: id, name: name, description: description, user: true }
        }
    }

    static AddUserCategory(category, enabled := true) {
        if !this.initialized
            this.Init()

        if !IsObject(category)
            return { ok: false, message: "Не хватает данных для создания категории." }
        if !this.IsValidCategoryId(category.id)
            return { ok: false, message: "Не удалось подготовить безопасный идентификатор категории." }
        if (this.FindAnyCategoryIndex(category.id) > 0)
            return { ok: false, message: "Категория с таким идентификатором уже есть." }
        if this.HasCategoryName(category.name)
            return { ok: false, message: "Категория с таким названием уже есть." }
        if this.HasArchivedCategoryName(category.name)
            return { ok: false, message: "Категория с таким названием находится в архиве. Восстановите её в разделе «Архив»." }

        DirCreate(AppPaths.UserDataDir())
        this.categories.Push({ id: category.id, name: category.name, description: category.description, user: true,
            archived: false })
        this.PersistUserCategory(category)
        this.SortCategoriesByName()

        enabled := !!enabled
        this.enabled[category.id] := enabled
        IniWrite(enabled ? "1" : "0", this.SettingsPath(), this.section, category.id)
        HotstringGuard.Reset()
        return { ok: true, message: "", category: category }
    }

    static ArchiveUserCategory(id) {
        if !this.initialized
            this.Init()

        if (id = this.fallbackCategoryId)
            return { ok: false, message: "«Прочее» используется для сокращений без выбранной категории." }
        index := this.FindCategoryIndex(id)
        if (index <= 0)
            return { ok: false, message: "Категория не найдена." }

        category := this.categories[index]
        wasEnabled := this.IsEnabled(id)
        this.categories.RemoveAt(index)
        archivedCategory := {
            id: category.id,
            name: category.name,
            description: category.description,
            user: category.HasOwnProp("user") && category.user,
            archived: true,
            archivedAt: A_Now,
            wasEnabled: wasEnabled
        }
        this.archivedCategories.Push(archivedCategory)
        this.SortCategoriesByName()
        this.SortArchivedCategoriesByName()
        this.enabled[id] := false

        IniWrite("0", this.SettingsPath(), this.section, id)
        this.PersistCategoryArchiveState(archivedCategory, true, wasEnabled)
        HotstringGuard.Reset()
        return { ok: true, message: "Категория отправлена в архив.", category: archivedCategory }
    }

    static RestoreUserCategory(id) {
        if !this.initialized
            this.Init()

        index := this.FindArchivedCategoryIndex(id)
        if (index <= 0)
            return { ok: false, message: "Категория не найдена в архиве." }

        category := this.archivedCategories[index]
        if this.HasCategoryName(category.name)
            return { ok: false, message: "Активная категория с таким названием уже есть." }

        this.archivedCategories.RemoveAt(index)
        activeCategory := {
            id: category.id,
            name: category.name,
            description: category.description,
            user: category.HasOwnProp("user") && category.user,
            archived: false
        }
        this.categories.Push(activeCategory)
        this.SortCategoriesByName()
        this.SortArchivedCategoriesByName()

        section := this.userCategorySectionPrefix id
        wasEnabled := IniRead(this.SettingsPath(), section, "WasEnabled", "1") != "0"
        this.enabled[id] := wasEnabled
        IniWrite(wasEnabled ? "1" : "0", this.SettingsPath(), this.section, id)
        this.PersistCategoryArchiveState(activeCategory, false, wasEnabled)
        HotstringGuard.Reset()
        return { ok: true, message: "Категория восстановлена.", category: activeCategory }
    }

    static DeleteArchivedUserCategory(id) {
        if !this.initialized
            this.Init()

        index := this.FindArchivedCategoryIndex(id)
        if (index <= 0)
            return { ok: false, message: "Категория не найдена в архиве." }

        category := this.archivedCategories[index]
        if !(category.HasOwnProp("user") && category.user)
            return { ok: false, message: "Встроенную категорию нельзя удалить навсегда." }

        this.archivedCategories.RemoveAt(index)
        this.RemoveUserCategoryId(id)
        if this.enabled.Has(id)
            this.enabled.Delete(id)

        section := this.userCategorySectionPrefix id
        try IniDelete(this.SettingsPath(), section)

        filePath := HotstringRuntime.UserCategoryFile(id)
        if (filePath != "" && FileExist(filePath))
            try FileDelete(filePath)

        HotstringGuard.Reset()
        return { ok: true, message: "Категория удалена навсегда." }
    }

    static LoadUserCategories() {
        order := IniRead(this.SettingsPath(), this.userCategorySection, "Order", "")
        for rawId in StrSplit(order, "|") {
            id := Trim(rawId)
            if !this.IsValidCategoryId(id)
                continue
            if (this.FindAnyCategoryIndex(id) > 0)
                continue

            section := this.userCategorySectionPrefix id
            name := this.NormalizeCategoryText(IniRead(this.SettingsPath(), section, "Name", ""))
            if (name = "" || this.LooksCorruptedText(name))
                continue

            description := this.NormalizeCategoryText(IniRead(this.SettingsPath(), section, "Description", ""))
            if this.LooksCorruptedText(description)
                description := ""
            if (description = "")
                description := "Пользовательская категория сокращений."
            archived := IniRead(this.SettingsPath(), section, "Archived", "0") = "1"
            archivedAt := IniRead(this.SettingsPath(), section, "ArchivedAt", "")
            category := { id: id, name: name, description: description, user: true, archived: archived }
            if (archived)
                category.archivedAt := archivedAt
            if (archived)
                this.archivedCategories.Push(category)
            else
                this.categories.Push(category)
        }
    }

    static RecoverOrphanUserCategoryFiles() {
        ; User topic files can remain after HotstringCategories Order is wiped.
        ; Re-attach them so topic autocomplete / dropdown keep working.
        dir := HotstringRuntime.UserCategoryDir()
        if !DirExist(dir)
            return

        topicBySlug := this.KnownTopicNamesBySlug()
        recovered := false
        loop files dir "\*.ahk", "F" {
            SplitPath(A_LoopFileName, , , , &stem)
            id := Trim(stem)
            if !this.IsValidCategoryId(id)
                continue
            if (this.FindAnyCategoryIndex(id) > 0)
                continue

            section := this.userCategorySectionPrefix id
            name := this.NormalizeCategoryText(IniRead(this.SettingsPath(), section, "Name", ""))
            if (name = "" || this.LooksCorruptedText(name))
                name := topicBySlug.Has(id) ? topicBySlug[id] : ""
            if (name = "" || this.LooksCorruptedText(name))
                continue
            if this.HasCategoryName(name) || this.HasArchivedCategoryName(name)
                continue

            description := this.NormalizeCategoryText(IniRead(this.SettingsPath(), section, "Description", ""))
            if (description = "" || this.LooksCorruptedText(description))
                description := "Пользовательская категория сокращений."

            category := { id: id, name: name, description: description, user: true, archived: false }
            this.categories.Push(category)
            this.PersistUserCategory(category)
            if !this.enabled.Has(id)
                this.enabled[id] := true
            recovered := true
        }

        if recovered
            this.SortCategoriesByName()
    }

    static KnownTopicNamesBySlug() {
        topics := Map()
        try {
            for job in JobManager.Jobs() {
                if !IsObject(job)
                    continue
                topic := this.NormalizeCategoryText(job.HasOwnProp("topic") ? job.topic : "")
                if (topic = "")
                    continue
                slug := this.Slugify(topic)
                if (slug != "" && !topics.Has(slug))
                    topics[slug] := topic
            }
        }
        return topics
    }

    static PersistUserCategory(category, settingsPath := "") {
        if (settingsPath = "")
            settingsPath := this.SettingsPath()
        ids := this.UserCategoryIds(settingsPath)
        found := false
        for id in ids {
            if (id = category.id) {
                found := true
                break
            }
        }
        if !found
            ids.Push(category.id)

        IniWrite(this.JoinIds(ids), settingsPath, this.userCategorySection, "Order")
        section := this.userCategorySectionPrefix category.id
        IniWrite(category.name, settingsPath, section, "Name")
        IniWrite(category.description, settingsPath, section, "Description")
        IniWrite(category.HasOwnProp("archived") && category.archived ? "1" : "0", settingsPath, section,
        "Archived")
        if !(category.HasOwnProp("archived") && category.archived)
            IniWrite("", settingsPath, section, "ArchivedAt")
    }

    static PersistCategoryArchiveState(category, archived, wasEnabled := true) {
        if (category.HasOwnProp("user") && category.user)
            this.PersistUserCategory(category)
        section := this.userCategorySectionPrefix category.id
        IniWrite(archived ? "1" : "0", this.SettingsPath(), section, "Archived")
        IniWrite(archived && category.HasOwnProp("archivedAt") ? category.archivedAt : "", this.SettingsPath(), section,
        "ArchivedAt")
        IniWrite(wasEnabled ? "1" : "0", this.SettingsPath(), section, "WasEnabled")
    }

    static UserCategoryIds(settingsPath := "") {
        ids := []
        order := IniRead(settingsPath = "" ? this.SettingsPath() : settingsPath, this.userCategorySection, "Order", "")
        for rawId in StrSplit(order, "|") {
            id := Trim(rawId)
            if (this.IsValidCategoryId(id) && !this.ArrayHas(ids, id))
                ids.Push(id)
        }
        return ids
    }

    static RemoveUserCategoryId(idToRemove) {
        ids := []
        for id in this.UserCategoryIds() {
            if (id != idToRemove)
                ids.Push(id)
        }
        IniWrite(this.JoinIds(ids), this.SettingsPath(), this.userCategorySection, "Order")
    }

    static JoinIds(ids) {
        value := ""
        for index, id in ids {
            if (index > 1)
                value .= "|"
            value .= id
        }
        return value
    }

    static ArrayHas(values, needle) {
        for value in values {
            if (value = needle)
                return true
        }
        return false
    }

    static SortCategoriesByName() {
        sorted := []
        for category in this.categories {
            inserted := false
            categoryKey := this.CategorySortKey(category)
            for index, existing in sorted {
                compare := StrCompare(categoryKey, this.CategorySortKey(existing), true)
                if (compare = 0)
                    compare := StrCompare(category.id, existing.id, true)
                if (compare < 0) {
                    sorted.InsertAt(index, category)
                    inserted := true
                    break
                }
            }
            if !inserted
                sorted.Push(category)
        }
        this.categories := sorted
    }

    static SortArchivedCategoriesByName() {
        sorted := []
        for category in this.archivedCategories {
            inserted := false
            categoryKey := this.CategorySortKey(category)
            for index, existing in sorted {
                compare := StrCompare(categoryKey, this.CategorySortKey(existing), true)
                if (compare = 0)
                    compare := StrCompare(category.id, existing.id, true)
                if (compare < 0) {
                    sorted.InsertAt(index, category)
                    inserted := true
                    break
                }
            }
            if !inserted
                sorted.Push(category)
        }
        this.archivedCategories := sorted
    }

    static CategorySortKey(category) {
        return StrReplace(StrLower(this.NormalizeCategoryText(category.name)), "ё", "е")
    }

    static FindCategoryIndex(id) {
        for index, category in this.categories {
            if (category.id = id)
                return index
        }
        return 0
    }

    static FindCategory(id) {
        for category in this.categories {
            if (category.id = id)
                return category
        }
        return ""
    }

    static FindArchivedCategoryIndex(id) {
        for index, category in this.archivedCategories {
            if (category.id = id)
                return index
        }
        return 0
    }

    static FindAnyCategoryIndex(id) {
        index := this.FindCategoryIndex(id)
        if (index > 0)
            return index
        archivedIndex := this.FindArchivedCategoryIndex(id)
        return archivedIndex > 0 ? archivedIndex : 0
    }

    static HasCategoryName(name) {
        normalized := StrLower(this.NormalizeCategoryText(name))
        for category in this.categories {
            if (StrLower(this.NormalizeCategoryText(category.name)) = normalized)
                return true
        }
        return false
    }

    static HasAnyCategoryName(name) {
        normalized := StrLower(this.NormalizeCategoryText(name))
        for category in this.categories {
            if (StrLower(this.NormalizeCategoryText(category.name)) = normalized)
                return true
        }
        for category in this.archivedCategories {
            if (StrLower(this.NormalizeCategoryText(category.name)) = normalized)
                return true
        }
        return false
    }

    static HasArchivedCategoryName(name) {
        normalized := StrLower(this.NormalizeCategoryText(name))
        for category in this.archivedCategories {
            if (StrLower(this.NormalizeCategoryText(category.name)) = normalized)
                return true
        }
        return false
    }

    static IsCategoryArchivedInSettings(id) {
        return IniRead(this.SettingsPath(), this.userCategorySectionPrefix id, "Archived", "0") = "1"
    }

    static NormalizeCategoryText(value) {
        value := RegExReplace(Trim(value), "[`r`n`t]+", " ")
        return RegExReplace(value, "\s+", " ")
    }

    static LooksCorruptedText(value) {
        value := Trim(value)
        if (value = "")
            return false

        markers := [
            Chr(0xFFFD),
            Chr(0x043F) Chr(0x0457) Chr(0x0405),
            Chr(0x0420) Chr(0x040F),
            Chr(0x0420) Chr(0x0409),
            Chr(0x0420) Chr(0x00B0),
            Chr(0x0420) Chr(0x00B5),
            Chr(0x0420) Chr(0x0451),
            Chr(0x0421) Chr(0x0403),
            Chr(0x0421) Chr(0x201A),
            Chr(0x00D0),
            Chr(0x00D1)
        ]

        for marker in markers {
            if InStr(value, marker)
                return true
        }

        return false
    }

    static UniqueCategoryId(baseId) {
        baseId := this.TrimSlug(baseId)
        if (baseId = "")
            baseId := "custom"

        id := baseId
        suffix := 2
        while (this.FindAnyCategoryIndex(id) > 0) {
            id := this.TrimSlug(baseId, 45) "_" suffix
            suffix += 1
        }
        return id
    }

    static TrimSlug(value, maxLength := 48) {
        value := Trim(value, "_")
        if (StrLen(value) <= maxLength)
            return value

        value := SubStr(value, 1, maxLength)
        return Trim(value, "_")
    }

    static Slugify(value) {
        translit := Map(
            "а", "a", "б", "b", "в", "v", "г", "g", "д", "d", "е", "e", "ё", "e",
            "ж", "zh", "з", "z", "и", "i", "й", "i", "к", "k", "л", "l", "м", "m",
            "н", "n", "о", "o", "п", "p", "р", "r", "с", "s", "т", "t", "у", "u",
            "ф", "f", "х", "h", "ц", "c", "ч", "ch", "ш", "sh", "щ", "sch", "ъ", "",
            "ы", "y", "ь", "", "э", "e", "ю", "yu", "я", "ya"
        )

        slug := ""
        value := StrLower(value)
        loop parse value {
            char := A_LoopField
            if RegExMatch(char, "^[a-z0-9]$") {
                slug .= char
            } else if translit.Has(char) {
                slug .= translit[char]
            } else {
                slug .= "_"
            }
        }

        slug := RegExReplace(slug, "_+", "_")
        return this.TrimSlug(slug)
    }

    static IsValidCategoryId(id) {
        return RegExMatch(id, "^[a-z0-9_]{1,64}$")
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }
}
