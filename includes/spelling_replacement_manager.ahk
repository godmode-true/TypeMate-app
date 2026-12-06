class SpellingReplacementManager {
    static Directory() => AppPaths.PersistentUserDataDir() "\spelling-replacements"

    static SeedDefaults() {
        settingsPath := AppPaths.PersistentUserDataDir() "\settings.ini"
        if (IniRead(settingsPath, "SpellingReplacements", "initialDefaults", "0") = "1")
            return

        directory := this.Directory()
        DirCreate(directory)
        defaults := Map("дадвайте", "давайте", "когад", "когда", "нарвится", "нравится", "потоум", "потому",
            "слэнг", "сленг", "тоеж", "тоже", "эут", "эту")
        for original, replacement in defaults {
            if !AppUtil.EnsureTextFile(directory "\" original ".txt", replacement "`n")
                throw Error("Не удалось записать стандартную автозамену «" original "».")
        }
        IniWrite("1", settingsPath, "SpellingReplacements", "initialDefaults")
    }

    static Word(value) {
        word := StrLower(Trim(value, " `t`r`n"))
        return StrLen(word) <= 32 && RegExMatch(word, "^[а-яё]{2,32}(?:-[а-яё]{1,32})*$") ? word : ""
    }

    static List() {
        rules := []
        loop files this.Directory() "\*.txt", "F" {
            original := this.Word(SubStr(A_LoopFileName, 1, -4))
            if (original = "")
                continue
            try {
                replacement := this.Word(FileRead(A_LoopFileFullPath, "UTF-8"))
                if (replacement != "" && replacement != original)
                    rules.Push({ original: original, replacement: replacement })
            }
        }
        return rules
    }

    static Change(action, enteredOriginal, enteredReplacement, previous := "") {
        original := this.Word(enteredOriginal)
        replacement := this.Word(enteredReplacement)
        if (original = "" || (action != "delete" && (replacement = "" || replacement = original)))
            return { ok: false, message: "Введите два разных слова русскими буквами. Допустим дефис." }

        path := this.Directory() "\" original ".txt"
        current := FileExist(path) ? this.Word(FileRead(path, "UTF-8")) : ""
        if (current != previous)
            return { ok: false, message: "Правило уже изменилось. Открыт актуальный список." }
        if (action = "delete") {
            if (current = "")
                return { ok: false, message: "Правило уже удалено." }
            FileDelete(path)
            return { ok: true, message: "Автозамена удалена." }
        }

        DirCreate(this.Directory())
        if !AppUtil.WriteTextAtomic(path, replacement "`n", "UTF-8-RAW", 6, true)
            return { ok: false, message: "Не удалось сохранить автозамену. Повторите попытку." }
        return { ok: true, message: "Автозамена сохранена." }
    }
}
