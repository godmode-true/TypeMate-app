class AcceptedWordsManager {
    static FilePath() {
        return AppPaths.UserDataFile("accepted_words.txt")
    }

    static EnsureFile() {
        DirCreate(AppPaths.UserDataDir())
        path := this.FilePath()
        if !FileExist(path)
            AppUtil.WriteTextAtomic(path, "", "UTF-8")
        return path
    }

    static ReadContent() {
        path := this.EnsureFile()
        try return FileRead(path, "UTF-8")
        return ""
    }

    static CountWords(content := "") {
        if (content = "")
            content := this.ReadContent()
        count := 0
        seen := Map()
        for raw in StrSplit(StrReplace(content, "`r`n", "`n"), "`n", "`r") {
            word := Trim(raw)
            if (word = "" || SubStr(word, 1, 1) = ";")
                continue
            key := StrLower(StrReplace(word, "ё", "е"))
            if seen.Has(key)
                continue
            seen[key] := true
            count += 1
        }
        return count
    }

    static OpenFile() {
        try {
            path := this.EnsureFile()
            content := FileRead(path, "UTF-8")
            count := this.CountWords(content)
            return {
                ok: true,
                message: "Словарь слов открыт в дашборде.",
                textView: {
                    title: "Словарь слов",
                    description: "Одна строка — одно слово или локальный термин, который TypeMate не должен подчёркивать как ошибку. Quick fix «Добавить в словарь» пишет сюда же.",
                    path: path,
                    content: content,
                    emptyText: "Словарь слов пуст. Добавляйте слова через quick fix или вручную, по одному на строку."
                },
                acceptedWordsCount: count
            }
        } catch as err {
            return { ok: false, message: "Не удалось открыть словарь слов: " err.Message }
        }
    }
}
