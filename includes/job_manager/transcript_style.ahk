    static TranscriptHotstringEntries() {
        static cache := ""
        static cacheRevision := -1
        revision := HotstringRuntime.StyleRevision()
        if IsObject(cache) && cacheRevision = revision
            return cache

        entryMap := Map()
        try this.AddTranscriptEntries(entryMap, HotstringRuntime.CatalogEntries())
        catch {
        }

        try {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            for category in HotstringSettings.categories {
                sourceFile := HotstringEditor.SourceCategoryFile(category.id)
                if (sourceFile != "" && FileExist(sourceFile))
                    this.AddTranscriptEntries(entryMap, HotstringEditor.ParseFile(sourceFile, category.id))

                userFile := HotstringRuntime.UserCategoryFile(category.id)
                if FileExist(userFile)
                    this.AddTranscriptEntries(entryMap, HotstringEditor.ParseFile(userFile, category.id))
            }
        } catch {
        }

        userDir := HotstringRuntime.UserCategoryDir()
        if DirExist(userDir) {
            loop files userDir "\*.ahk", "F" {
                categoryId := HotstringEditor.FileStem(A_LoopFileFullPath)
                try this.AddTranscriptEntries(entryMap, HotstringEditor.ParseFile(A_LoopFileFullPath, categoryId))
            }
        }

        cache := []
        for _, entry in entryMap
            cache.Push(entry)

        cacheRevision := revision
        return cache
    }

    static AddTranscriptEntries(entryMap, entries) {
        for entry in entries {
            if !HotstringRuntime.CanRegisterEntry(entry)
                continue

            key := entry.categoryId "|" entry.abbr
            entryMap[key] := entry
        }
    }

    static TranscriptCanonicalFromHotstring(value) {
        value := Trim(value)
        if (value = "" || InStr(value, "`n") || InStr(value, "`r"))
            return ""
        if (SubStr(value, 1, 1) = '"' && SubStr(value, -1) = '"')
            value := SubStr(value, 2, StrLen(value) - 2)

        if !RegExMatch(value, "[A-Za-z]")
            return ""
        if RegExMatch(value, "[А-Яа-яЁё{}]")
            return ""
        if !RegExMatch(value, "^[A-Za-z0-9][A-Za-z0-9 .&+/#'’``-]{1,60}$")
            return ""

        return value
    }

    static TranscriptVariantsFromHotstring(abbr, canonical, disabled := "") {
        variants := []
        seen := Map()
        abbrForms := this.FilterEnabledTranscriptStyleForms(
            this.TranscriptFormsFromHotstringAbbr(abbr, canonical), canonical, disabled)
        canonicalForms := this.FilterEnabledTranscriptStyleForms(
            this.TranscriptFormsFromCanonical(canonical), canonical, disabled)
        this.AddTranscriptVariant(variants, seen, this.PatternFromCyrillicForms(abbrForms))
        this.AddTranscriptVariant(variants, seen, this.PatternFromCyrillicForms(canonicalForms))

        latinForms := this.TranscriptFormsFromCanonicalLatin(canonical)
        if (latinForms.Length > 0
            && !this.IsTranscriptStyleAutomaticVariantDisabled(disabled, latinForms[1], canonical))
            this.AddTranscriptVariant(variants, seen, this.TranscriptVariantFromCanonicalLatin(canonical))
        return variants
    }

    static FilterEnabledTranscriptStyleForms(forms, canonical, disabled := "") {
        if !IsObject(forms)
            return []
        if !IsObject(disabled)
            disabled := this.DisabledTranscriptStyleVariants()

        enabled := []
        for form in forms {
            if !this.IsTranscriptStyleAutomaticVariantDisabled(disabled, form, canonical)
                enabled.Push(form)
        }
        return enabled
    }

    static AddTranscriptVariant(variants, seen, variant) {
        if (variant = "")
            return

        key := StrLower(variant)
        if seen.Has(key)
            return

        seen[key] := true
        variants.Push(variant)
    }

    static TranscriptVariantFromManual(value) {
        if RegExMatch(value, "[A-Za-z]") && !RegExMatch(value, "[А-Яа-яЁё]")
            return this.TranscriptLatinPattern(value)
        if this.IsUnsafeTranscriptStyleVariant(value)
            return ""

        forms := this.InflectedCyrillicForms(value)
        return this.PatternFromCyrillicForms(forms)
    }

    static TranscriptVariantFromHotstringAbbr(abbr, canonical := "") {
        forms := this.TranscriptFormsFromHotstringAbbr(abbr, canonical)
        return this.PatternFromCyrillicForms(forms)
    }

    static TranscriptVariantFromCanonical(canonical) {
        forms := this.TranscriptFormsFromCanonical(canonical)
        return this.PatternFromCyrillicForms(forms)
    }

    static TranscriptVariantFromCanonicalLatin(canonical) {
        return this.TranscriptLatinPattern(canonical)
    }

    static TranscriptLatinPattern(canonical) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        if (canonical = "")
            return ""

        pattern := ""
        pos := 1
        while (pos <= StrLen(canonical)) {
            char := SubStr(canonical, pos, 1)
            if RegExMatch(char, "[A-Za-z]") {
                lower := StrLower(char)
                upper := StrUpper(char)
                pattern .= "[" this.RegexEscape(lower) this.RegexEscape(upper) "]"
            } else if RegExMatch(char, "[\s\-‐‑‒–—]") {
                pattern .= "[\s\-‐‑‒–—]*"
                while (pos <= StrLen(canonical) && RegExMatch(SubStr(canonical, pos, 1), "[\s\-‐‑‒–—]"))
                    pos += 1
                continue
            } else if RegExMatch(char, "['’``]") {
                pattern .= "['’``]?"
            } else {
                pattern .= this.RegexEscape(char)
            }
            pos += 1
        }
        return pattern
    }

    static CyrillicPronunciationFromLatin(value) {
        forms := this.CyrillicPronunciationFormsFromLatin(value)
        return forms.Length > 0 ? forms[1] : ""
    }

    static CyrillicPronunciationFormsFromLatin(value) {
        value := Trim(value)
        value := RegExReplace(value, "[’'``]", "")
        value := RegExReplace(value, "[&+/#.]+", " ")
        value := RegExReplace(value, "[^A-Za-z0-9\s\-‑–—]+", " ")
        value := RegExReplace(value, "\s+", " ")

        tokenForms := []
        pos := 1
        while (pos <= StrLen(value)) {
            char := SubStr(value, pos, 1)
            if RegExMatch(char, "[A-Za-z]") {
                token := ""
                while (pos <= StrLen(value)) {
                    char := SubStr(value, pos, 1)
                    if !RegExMatch(char, "[A-Za-z]")
                        break
                    token .= char
                    pos += 1
                }
                splitTokens := this.SplitLatinWordAcronymToken(token)
                if (splitTokens.Length > 1 && !IsObject(this.LatinTokenPronunciationOverride(token))) {
                    for splitToken in splitTokens {
                        forms := this.LatinTokenPronunciationForms(splitToken)
                        if (forms.Length > 0)
                            tokenForms.Push(forms)
                    }
                } else {
                    forms := this.LatinTokenPronunciationForms(token)
                    if (forms.Length > 0)
                        tokenForms.Push(forms)
                }
                continue
            }

            if RegExMatch(char, "\d") {
                digits := ""
                while (pos <= StrLen(value)) {
                    char := SubStr(value, pos, 1)
                    if !RegExMatch(char, "\d")
                        break
                    digits .= char
                    pos += 1
                }
                tokenForms.Push([digits])
                continue
            }
            pos += 1
        }

        return this.CombineLatinTokenPronunciationForms(tokenForms)
    }

    static SplitLatinWordAcronymToken(token) {
        token := Trim(token)
        if !RegExMatch(token, "^([A-Za-z]*[a-z])([A-Z0-9]{2,6})$", &match)
            return []

        acronym := match[2]
        if !this.LooksLikeLatinAcronym(acronym)
            return []

        return [match[1], acronym]
    }

    static CombineLatinTokenPronunciationForms(tokenForms) {
        if !IsObject(tokenForms) || tokenForms.Length = 0
            return []

        results := [""]
        seen := Map()
        for forms in tokenForms {
            nextResults := []
            nextSeen := Map()
            for prefix in results {
                for form in forms {
                    candidate := Trim(prefix = "" ? form : prefix " " form)
                    this.AddTextVariant(nextResults, nextSeen, candidate)
                }
            }
            results := nextResults
            if (results.Length = 0)
                return []
        }

        final := []
        for value in results
            this.AddTextVariant(final, seen, value)
        return final
    }

    static LatinTokenPronunciationForms(token) {
        rawToken := Trim(token)
        token := StrLower(rawToken)
        if (rawToken = "")
            return []

        overrides := this.LatinTokenPronunciationOverrides()
        if overrides.Has(token)
            return overrides[token]

        phraseOverrides := this.LatinPhraseTokenPronunciationOverrides()
        if phraseOverrides.Has(token)
            return phraseOverrides[token]

        forms := []
        seen := Map()
        generic := this.TransliterateLatinToken(token)
        if (generic != "")
            this.AddTextVariant(forms, seen, generic)

        if this.LooksLikeLatinAcronym(rawToken) {
            for form in this.LatinAcronymPronunciationForms(rawToken)
                this.AddTextVariant(forms, seen, form)
        }

        return forms
    }

    static LatinTokenPronunciationOverride(token) {
        token := StrLower(Trim(token))
        overrides := this.LatinTokenPronunciationOverrides()
        return overrides.Has(token) ? overrides[token] : ""
    }

    static LatinTokenPronunciationOverrides() {
        static overrides := ""
        if IsObject(overrides)
            return overrides

        overrides := Map(
            "adrenaline", ["адреналин", "адреналайн"],
            "amg", ["амг", "аэмгэ", "а эм гэ", "эй эм джи"],
            "android", ["андроид"],
            "apple", ["эпл", "эппл"],
            "albeni", ["албени", "альбени"],
            "audi", ["ауди"],
            "bavaria", ["бавария"],
            "bentley", ["бентли"],
            "bmw", ["бмв", "бээмвэ", "бэ эм вэ"],
            "bremen", ["бремен"],
            "bud", ["бад"],
            "byd", ["бивайди", "би вай ди"],
            "chatgpt", ["чат джипити", "чат джи пи ти", "чат гпт"],
            "chevrolet", ["шевроле"],
            "citroen", ["ситроен"],
            "corolla", ["королла", "корола"],
            "daewoo", ["дэу", "деу"],
            "exeed", ["эксид"],
            "facebook", ["фейсбук"],
            "forte", ["форте"],
            "fuse", ["фьюс", "фьюз"],
            "fiat", ["фиат"],
            "gle", ["гле", "джиэли", "джи эл и"],
            "gls", ["глс", "джиэлэс", "джи эл эс"],
            "gmc", ["гмс", "джиэмси", "джи эм си"],
            "google", ["гугл"],
            "granta", ["гранта"],
            "grizzly", ["гриззли"],
            "gpt", ["джипити", "джи пи ти", "гпт"],
            "guinness", ["гиннесс", "гиннес"],
            "headhunter", ["хедхантер", "хэдхантер"],
            "heineken", ["хайнекен"],
            "honda", ["хонда"],
            "hyundai", ["хундай", "хендай"],
            "instagram", ["инстаграм", "инстаграмм"],
            "ios", ["айос", "ай о эс"],
            "iphone", ["айфон"],
            "ipad", ["айпад"],
            "jac", ["жак", "джак"],
            "kia", ["киа"],
            "kfc", ["кфс", "кейэфси", "кей эф си"],
            "lada", ["лада"],
            "lynk", ["линк"],
            "macbook", ["макбук"],
            "mercedes", ["мерседес"],
            "mitsubishi", ["митсубиси"],
            "netflix", ["нетфликс"],
            "nrg", ["нрг", "энерджи", "эн эр джи"],
            "olx", ["олх", "оликс"],
            "oppo", ["оппо"],
            "peugeot", ["пежо"],
            "porsche", ["порше"],
            "qr", ["кьюар", "кью ар"],
            "rav", ["рав"],
            "renault", ["рено"],
            "redmi", ["редми"],
            "samsung", ["самсунг"],
            "skoda", ["шкода"],
            "temu", ["тэму"],
            "tiktok", ["тикток", "тик ток"],
            "telegram", ["телеграм", "телеграмм"],
            "toyota", ["тойота"],
            "volkswagen", ["фольксваген", "фолксваген"],
            "whatsapp", ["ватсап", "вотсап", "уатсап"],
            "xiaomi", ["сяоми", "ксяоми", "ксиаоми"],
            "yeti", ["ети"],
            "youtube", ["ютуб"]
        )
        return overrides
    }

    static LatinPhraseTokenPronunciationOverrides() {
        static overrides := ""
        if IsObject(overrides)
            return overrides

        overrides := Map(
            "american", ["американ"],
            "aqua", ["аква"],
            "bank", ["банк"],
            "base", ["бейс"],
            "big", ["биг"],
            "black", ["блэк", "блек"],
            "blue", ["блю"],
            "bon", ["бон"],
            "brew", ["брю"],
            "british", ["бритиш"],
            "bull", ["булл", "бул"],
            "captain", ["кэптан", "кептан", "кэпитан"],
            "cash", ["кэш", "кеш"],
            "chat", ["чат"],
            "carry", ["кэрри", "кери"],
            "credit", ["кредит"],
            "energy", ["энерджи"],
            "finance", ["финанс"],
            "flash", ["флэш", "флеш"],
            "fresh", ["фреш"],
            "gold", ["голд"],
            "home", ["хоум", "хом"],
            "jack", ["джек"],
            "king", ["кинг"],
            "label", ["лейбл"],
            "land", ["ленд", "лэнд"],
            "line", ["лайн"],
            "martin", ["мартин"],
            "morris", ["моррис"],
            "motors", ["моторс"],
            "philip", ["филип"],
            "pie", ["пай"],
            "play", ["плей"],
            "platinum", ["платинум"],
            "range", ["рейндж", "рендж"],
            "red", ["ред"],
            "rover", ["ровер"],
            "rush", ["раш"],
            "size", ["сайз"],
            "sport", ["спорт"],
            "star", ["стар"],
            "stars", ["старс"],
            "state", ["стейт"],
            "station", ["стейшн"],
            "strike", ["страйк"],
            "tea", ["ти"],
            "up", ["ап"]
        )
        return overrides
    }

    static LooksLikeLatinAcronym(token) {
        token := Trim(token)
        if !RegExMatch(token, "^[A-Z0-9]{2,6}$")
            return false
        if RegExMatch(token, "\d")
            return true
        return !this.LooksLikePronounceableLatinToken(token)
    }

    static LooksLikePronounceableLatinToken(token) {
        token := StrLower(token)
        if !RegExMatch(token, "^[a-z]{3,8}$")
            return false

        vowelCount := 0
        for char in StrSplit(token) {
            if InStr("aeiou", char)
                vowelCount += 1
        }
        if (vowelCount >= 2)
            return true

        return RegExMatch(token, "^[bcdfghjklmnpqrstvwxyz]{1,2}[aeiou][bcdfghjklmnpqrstvwxyz]{1,3}$")
    }

    static LatinAcronymPronunciationForms(token) {
        joined := ""
        spaced := ""
        for char in StrSplit(StrUpper(token)) {
            name := this.LatinLetterPronunciation(char)
            if (name = "")
                continue

            joined .= name
            spaced .= (spaced = "" ? "" : " ") name
        }

        result := []
        seen := Map()
        this.AddTextVariant(result, seen, joined)
        this.AddTextVariant(result, seen, spaced)
        return result
    }

    static LatinLetterPronunciation(char) {
        static names := Map(
            "A", "эй",
            "B", "би",
            "C", "си",
            "D", "ди",
            "E", "и",
            "F", "эф",
            "G", "джи",
            "H", "эйч",
            "I", "ай",
            "J", "джей",
            "K", "кей",
            "L", "эл",
            "M", "эм",
            "N", "эн",
            "O", "о",
            "P", "пи",
            "Q", "кью",
            "R", "ар",
            "S", "эс",
            "T", "ти",
            "U", "ю",
            "V", "ви",
            "W", "дабл ю",
            "X", "икс",
            "Y", "вай",
            "Z", "зет"
        )
        return names.Has(char) ? names[char] : ""
    }

    static TransliterateLatinToken(token) {
        result := ""
        index := 1
        while (index <= StrLen(token)) {
            rest := SubStr(token, index)
            if (SubStr(rest, 1, 3) = "ley" && index + 2 = StrLen(token)) {
                result .= "ли"
                index += 3
                continue
            }
            if (SubStr(rest, 1, 3) = "dge") {
                result .= "дж"
                index += 3
                continue
            }
            if (SubStr(rest, 1, 3) = "sch") {
                result .= "ш"
                index += 3
                continue
            }
            if (SubStr(rest, 1, 2) = "ge" && index + 1 = StrLen(token)) {
                result .= "дж"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ey" && index + 1 = StrLen(token)) {
                result .= "ей"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "sh") {
                result .= "ш"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ch") {
                result .= "ч"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ph") {
                result .= "ф"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "th") {
                result .= "т"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ck") {
                result .= "к"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "qu") {
                result .= "кв"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ee") {
                result .= "и"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "oo") {
                result .= "у"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ai") {
                result .= "ай"
                index += 2
                continue
            }
            if (SubStr(rest, 1, 2) = "ay") {
                result .= "ей"
                index += 2
                continue
            }

            char := SubStr(token, index, 1)
            next := index < StrLen(token) ? SubStr(token, index + 1, 1) : ""
            if (char = "c") {
                result .= (next != "" && InStr("eiy", next)) ? "с" : "к"
            } else if (char = "g") {
                result .= (next != "" && InStr("eiy", next)) ? "дж" : "г"
            } else if (char = "j") {
                result .= "дж"
            } else if (char = "x") {
                result .= "кс"
            } else if (char = "w") {
                result .= "в"
            } else if (char = "y") {
                result .= index = 1 ? "й" : "и"
            } else if (char = "a") {
                result .= "а"
            } else if (char = "b") {
                result .= "б"
            } else if (char = "d") {
                result .= "д"
            } else if (char = "e") {
                result .= "е"
            } else if (char = "f") {
                result .= "ф"
            } else if (char = "h") {
                result .= "х"
            } else if (char = "i") {
                result .= "и"
            } else if (char = "k") {
                result .= "к"
            } else if (char = "l") {
                result .= "л"
            } else if (char = "m") {
                result .= "м"
            } else if (char = "n") {
                result .= "н"
            } else if (char = "o") {
                result .= "о"
            } else if (char = "p") {
                result .= "п"
            } else if (char = "q") {
                result .= "к"
            } else if (char = "r") {
                result .= "р"
            } else if (char = "s") {
                result .= "с"
            } else if (char = "t") {
                result .= "т"
            } else if (char = "u") {
                result .= "у"
            } else if (char = "v") {
                result .= "в"
            } else if (char = "z") {
                result .= "з"
            }
            index += 1
        }

        return result
    }

    static InflectedCyrillicTranscriptVariant(value) {
        return this.PatternFromCyrillicForms(this.InflectedCyrillicForms(value))
    }

    static PatternFromCyrillicBases(values) {
        forms := []
        seen := Map()
        for value in values {
            for form in this.InflectedCyrillicForms(value) {
                key := StrLower(form)
                if seen.Has(key)
                    continue
                seen[key] := true
                forms.Push(form)
            }
        }
        return this.PatternFromCyrillicForms(forms)
    }

    static PatternFromHeadInflectedCyrillicPhrase(head, tails) {
        return this.PatternFromCyrillicForms(this.HeadInflectedCyrillicPhraseForms(head, tails))
    }

    static PatternFromCyrillicForms(forms) {
        patterns := []
        seen := Map()
        for form in forms {
            form := this.TranscriptDisplayVariant(form)
            if (form = "")
                continue

            key := StrLower(form)
            if seen.Has(key)
                continue

            seen[key] := true
            patterns.Push(this.TranscriptCyrillicPattern(form))
        }

        if (patterns.Length = 0)
            return ""
        return "(?:" this.JoinText(patterns, "|") ")"
    }

    static TranscriptCyrillicPattern(value) {
        value := this.TranscriptDisplayVariant(value)
        if (value = "")
            return ""

        pattern := ""
        pos := 1
        while (pos <= StrLen(value)) {
            char := SubStr(value, pos, 1)
            if RegExMatch(char, "[\s\-‑–—]") {
                pattern .= "[\s\-‑–—]*"
                while (pos <= StrLen(value) && RegExMatch(SubStr(value, pos, 1), "[\s\-‑–—]"))
                    pos += 1
                continue
            }

            if RegExMatch(char, "[А-Яа-яЕе]") {
                lower := StrLower(char)
                upper := StrUpper(char)
                pattern .= "[" this.RegexEscape(lower) this.RegexEscape(upper) "]"
            } else {
                pattern .= this.RegexEscape(char)
            }
            pos += 1
        }
        return pattern
    }

    static InflectedCyrillicForms(value) {
        info := this.CyrillicInflectionInfo(value)
        if (info.stem = "")
            return []

        forms := []
        seen := Map()
        for ending in info.endings
            this.AddTextVariant(forms, seen, info.stem ending)
        return forms
    }

    static CyrillicInflectionInfo(value) {
        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return { stem: "", endings: [], kind: "" }

        adj := this.CyrillicAdjectiveInflectionInfo(value)
        if IsObject(adj)
            return adj

        last := SubStr(value, -1)
        if (last = "а") {
            stem := SubStr(value, 1, StrLen(value) - 1)
            return { stem: stem, endings: ["а", "ы", "е", "у", "ой", "ою", "ам", "ами", "ах"], kind: "noun-a" }
        }
        if (last = "я") {
            stem := SubStr(value, 1, StrLen(value) - 1)
            return { stem: stem, endings: ["я", "и", "е", "ю", "ей", "ею", "ям", "ями", "ях"], kind: "noun-ya" }
        }
        if (last = "й") {
            stem := SubStr(value, 1, StrLen(value) - 1)
            return { stem: stem, endings: ["й", "я", "ю", "е", "ем", "и", "ев", "ям", "ями", "ях"], kind: "noun-y" }
        }
        if (last = "ь") {
            stem := SubStr(value, 1, StrLen(value) - 1)
            return { stem: stem, endings: ["ь", "я", "ю", "е", "ем", "и", "ей", "ям", "ями", "ях"], kind: "noun-soft" }
        }
        if InStr("оеиыую", last)
            return { stem: value, endings: [""], kind: "indeclinable" }

        pluralEnding := InStr("гкхжчшщ", last) ? "и" : "ы"
        return {
            stem: value,
            endings: ["", "а", "у", "е", "ом", pluralEnding, "ов", "ам", "ами", "ах"],
            kind: "noun-consonant"
        }
    }

    static CyrillicAdjectiveInflectionInfo(value) {
        value := this.NormalizeCyrillicVariant(value)
        if (StrLen(value) < 4)
            return ""

        suffix2 := SubStr(value, -2)
        stem2 := SubStr(value, 1, StrLen(value) - 2)
        if (StrLen(stem2) < 2)
            return ""

        hardEndings := ["ый", "ого", "ому", "ым", "ом", "ая", "ой", "ую", "ое", "ые", "ых", "ыми"]
        softEndings := ["ий", "его", "ему", "им", "ем", "яя", "ей", "юю", "ее", "ие", "их", "ими"]
        spellingEndings := ["ий", "ого", "ому", "им", "ом", "ая", "ой", "ую", "ое", "ие", "их", "ими"]
        hushingEndings := ["ий", "его", "ему", "им", "ем", "ая", "ей", "ую", "ее", "ие", "их", "ими"]

        if (suffix2 = "ый" || suffix2 = "ой")
            return { stem: stem2, endings: hardEndings, kind: "adj-hard" }

        if (suffix2 = "ая")
            return { stem: stem2, endings: hardEndings, kind: "adj-hard" }
        if (suffix2 = "ое" || suffix2 = "ые")
            return { stem: stem2, endings: hardEndings, kind: "adj-hard" }

        if (suffix2 = "яя" || suffix2 = "ее" || suffix2 = "юю")
            return { stem: stem2, endings: softEndings, kind: "adj-soft" }

        if (suffix2 = "ий") {
            stemLast := SubStr(stem2, -1)
            if InStr("гкх", stemLast)
                return { stem: stem2, endings: spellingEndings, kind: "adj-spelling" }
            if InStr("жчшщ", stemLast)
                return { stem: stem2, endings: hushingEndings, kind: "adj-hushing" }
            if (stemLast = "н")
                return { stem: stem2, endings: softEndings, kind: "adj-soft" }
            ; Nouns like "сценарий", "критерий" — not adjectives.
            return ""
        }

        if (suffix2 = "ие") {
            stemLast := SubStr(stem2, -1)
            if InStr("гкх", stemLast)
                return { stem: stem2, endings: spellingEndings, kind: "adj-spelling" }
            if InStr("жчшщ", stemLast)
                return { stem: stem2, endings: hushingEndings, kind: "adj-hushing" }
            if (stemLast = "н")
                return { stem: stem2, endings: softEndings, kind: "adj-soft" }
            return ""
        }

        if (suffix2 = "их" || suffix2 = "ых" || suffix2 = "им" || suffix2 = "ым") {
            ; Oblique plural/instr — recover stem only for clear adjectival stems.
            stemLast := SubStr(stem2, -1)
            if (suffix2 = "ых" || suffix2 = "ым")
                return { stem: stem2, endings: hardEndings, kind: "adj-hard" }
            if InStr("гкх", stemLast)
                return { stem: stem2, endings: spellingEndings, kind: "adj-spelling" }
            if InStr("жчшщ", stemLast)
                return { stem: stem2, endings: hushingEndings, kind: "adj-hushing" }
            if (stemLast = "н")
                return { stem: stem2, endings: softEndings, kind: "adj-soft" }
            return ""
        }

        return ""
    }

    static HeadInflectedCyrillicPhraseForms(head, tails) {
        forms := []
        seen := Map()
        for headForm in this.SingularInflectedCyrillicForms(head) {
            for tail in tails {
                tail := this.NormalizeCyrillicVariant(tail)
                if (tail = "")
                    this.AddTextVariant(forms, seen, headForm)
                else
                    this.AddTextVariant(forms, seen, headForm " " tail)
            }
        }
        return forms
    }

    static SingularInflectedCyrillicForms(value) {
        info := this.CyrillicInflectionInfo(value)
        if (info.stem = "")
            return []

        endings := info.endings
        if (info.kind = "adj-hard")
            endings := ["ый", "ого", "ому", "ым", "ом", "ая", "ую", "ое"]
        else if (info.kind = "adj-spelling")
            endings := ["ий", "ого", "ому", "им", "ом", "ая", "ую", "ое"]
        else if (info.kind = "adj-hushing")
            endings := ["ий", "его", "ему", "им", "ем", "ая", "ую", "ее"]
        else if (info.kind = "adj-soft")
            endings := ["ий", "его", "ему", "им", "ем", "яя", "юю", "ее"]
        else if (info.kind = "noun-a")
            endings := ["а", "ы", "е", "у", "ой", "ою"]
        else if (info.kind = "noun-ya")
            endings := ["я", "и", "е", "ю", "ей", "ею"]
        else if (info.kind = "noun-y")
            endings := ["й", "я", "ю", "е", "ем"]
        else if (info.kind = "noun-soft")
            endings := ["ь", "я", "ю", "е", "ем"]
        else if (info.kind = "noun-consonant")
            endings := ["", "а", "у", "е", "ом"]

        forms := []
        seen := Map()
        for ending in endings
            this.AddTextVariant(forms, seen, info.stem ending)
        return forms
    }

    static AddTextVariant(values, seen, value) {
        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return

        key := StrLower(value)
        if seen.Has(key)
            return

        seen[key] := true
        values.Push(value)
    }

    static NormalizeCyrillicVariant(value) {
        value := StrLower(Trim(value))
        value := StrReplace(value, "ё", "е")
        value := RegExReplace(value, "[`"«»“”„]", "")
        value := RegExReplace(value, "[,.;:!?…]+$", "")
        value := RegExReplace(value, "^[,.;:!?…]+", "")
        value := RegExReplace(value, "[^а-яе0-9\s\-‑–—]+", " ")
        value := RegExReplace(value, "[\s\-‑–—]+", " ")
        return Trim(value)
    }

    static FlexibleCyrillicPattern(value) {
        pattern := this.RegexEscape(value)
        return RegExReplace(pattern, "[\s\-‑–—]+", "[\s\-‑–—]*")
    }

    static HasHotstringCanonical(canonical) {
        key := this.NormalizeTranscriptStyleValue(canonical)
        return this.TranscriptHotstringCanonicalSet().Has(key)
    }

    static TranscriptHotstringCanonicalSet() {
        static cache := ""
        static cacheRevision := -1
        revision := HotstringRuntime.StyleRevision()
        if IsObject(cache) && cacheRevision = revision
            return cache

        cache := Map()
        for entry in this.TranscriptHotstringEntries() {
            replacement := entry.HasOwnProp("rawReplacement") ? entry.rawReplacement : entry.replacement
            canonical := this.TranscriptCanonicalFromHotstring(replacement)
            if (canonical != "")
                cache[this.NormalizeTranscriptStyleValue(canonical)] := true
        }

        cacheRevision := revision
        return cache
    }

    static RegionalTranscriptStyleEntries() {
        entries := []
        path := AppPaths.RegionalTermsPath()
        if !FileExist(path)
            return entries
        for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            if (line = "" || SubStr(line, 1, 1) = "#")
                continue
            forms := StrSplit(line, "|", " ")
            canonical := this.TranscriptCanonicalFromHotstring(forms.RemoveAt(1))
            if (canonical != "" && forms.Length)
                entries.Push({ canonical: canonical, forms: forms })
        }
        return entries
    }

    static RegionalNameBoundaries() {
        pairs := Map()
        disabled := this.DisabledTranscriptStyleVariants()
        for entry in this.RegionalTranscriptStyleEntries() {
            parts := StrSplit(entry.canonical, " ")
            if (parts.Length != 2 || this.IsTranscriptStyleAutomaticVariantDisabled(disabled, entry.canonical, entry.canonical))
                continue
            for form in this.FilterEnabledTranscriptStyleForms(entry.forms, entry.canonical, disabled) {
                words := StrSplit(form, " ")
                if (words.Length != 2)
                    continue
                ; Either half may already have been normalized within its own cue.
                for head in [words[1], parts[1]] {
                    for tail in [words[2], parts[2]] {
                        key := StrLower(head " " tail)
                        if (pairs.Has(key) && pairs[key] != entry.canonical)
                            pairs[key] := ""
                        else
                            pairs[key] := entry.canonical
                    }
                }
            }
        }
        return pairs
    }

    static RestoreNamesAcrossCues(records, pairs) {
        if !pairs.Count
            return
        loop records.Length - 1 {
            left := records[A_Index]
            right := records[A_Index + 1]
            if (!left.HasOwnProp("text") || !right.HasOwnProp("text")
                || (right.HasOwnProp("boundary") && right.boundary.startsSpeakerTurn)
                || !RegExMatch(left.text, "(?<![\p{L}\p{N}_-])[\p{L}]+$", &head)
                || !RegExMatch(right.text, "^[\p{L}]+(?![\p{L}\p{N}_-])", &tail))
                continue
            name := pairs.Get(StrLower(head[0] " " tail[0]), "")
            if (name = "" || name == head[0] " " tail[0])
                continue
            gap := this.SubtitleRecordStartSecond(right) - this.SubtitleRecordEndSecond(left)
            if (gap < 0 || gap > 1.5 || this.SubtitleRecordEndSecond(left) <= 0)
                continue
            parts := StrSplit(name, " ")
            left.text := SubStr(left.text, 1, head.Pos(0) - 1) parts[1]
            right.text := parts[2] SubStr(right.text, tail.Len(0) + 1)
            left.changed := true
            right.changed := true
        }
    }

    static ManualTranscriptStyleEntries() {
        path := this.TranscriptStyleOverridesPath()
        if !FileExist(path)
            return []

        entries := []
        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            entry := this.TranscriptStyleManualEntryFromLine(rawLine)
            if IsObject(entry)
                entries.Push(entry)
        }

        return entries
    }

    static DisabledTranscriptStyleVariants() {
        disabled := Map()
        path := this.TranscriptStyleDisabledPath()
        if !FileExist(path)
            return disabled

        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            entry := this.TranscriptStyleManualEntryFromLine(rawLine)
            if !IsObject(entry)
                continue
            key := this.TranscriptStyleAutomaticVariantKey(entry.variant, entry.canonical)
            if (key != "")
                disabled[key] := { variant: entry.variant, canonical: entry.canonical }
        }
        return disabled
    }

    static WriteDisabledTranscriptStyleVariants(disabled) {
        linesByKey := Map()
        keys := []
        if IsObject(disabled) {
            for _, entry in disabled {
                if !IsObject(entry)
                    continue
                variant := this.TranscriptStyleDisplayVariant(entry.variant)
                canonical := this.TranscriptCanonicalFromHotstring(entry.canonical)
                key := this.TranscriptStyleAutomaticVariantKey(variant, canonical)
                if (key = "" || linesByKey.Has(key))
                    continue
                linesByKey[key] := variant " = " canonical
                keys.Push(key)
            }
        }

        lines := []
        for key in HotstringEditor.SortTextArray(keys)
            lines.Push(linesByKey[key])
        content := lines.Length > 0 ? this.JoinText(lines, "`n") "`n" : ""
        DirCreate(AppPaths.UserDataDir())
        this.WriteTextAtomic(this.TranscriptStyleDisabledPath(), content)
    }

    static NormalizeTranscriptStyleAutomaticVariant(value) {
        value := Trim(value)
        value := StrReplace(value, Chr(0xFEFF))
        value := StrReplace(value, '"', "")
        value := StrReplace(value, "«", "")
        value := StrReplace(value, "»", "")
        value := StrReplace(value, "“", "")
        value := StrReplace(value, "”", "")
        value := StrReplace(value, "„", "")
        value := StrLower(StrReplace(value, "ё", "е"))
        value := RegExReplace(value, "[,;:!?…]+$", "")
        value := RegExReplace(value, "^[,;:!?…]+", "")
        value := RegExReplace(value, "[\s\-‐‑‒–—]+", " ")
        return Trim(value)
    }

    static TranscriptStyleAutomaticVariantKey(variant, canonical) {
        variantKey := this.NormalizeTranscriptStyleAutomaticVariant(variant)
        canonicalKey := this.NormalizeTranscriptStyleValue(canonical)
        return variantKey = "" || canonicalKey = "" ? "" : canonicalKey "|" variantKey
    }

    static IsTranscriptStyleAutomaticVariantDisabled(disabled, variant, canonical) {
        if !IsObject(disabled)
            return false
        key := this.TranscriptStyleAutomaticVariantKey(variant, canonical)
        return key != "" && disabled.Has(key)
    }

    static TranscriptStyleAutomaticVariantExists(variant, canonical) {
        variantKey := this.TranscriptStyleAutomaticVariantKey(variant, canonical)
        if (variantKey = "")
            return false

        for record in this.TranscriptStyleDisplayRecords() {
            if (this.NormalizeTranscriptStyleValue(record.canonical) != this.NormalizeTranscriptStyleValue(canonical))
                continue
            for automaticVariant in StrSplit(record.automaticVariants, ",") {
                if (this.TranscriptStyleAutomaticVariantKey(automaticVariant, record.canonical) = variantKey)
                    return true
            }
        }
        return false
    }

    static IsKnownTranscriptStyleAutomaticVariantValue(variant) {
        variantKey := this.NormalizeTranscriptStyleAutomaticVariant(variant)
        if (variantKey = "")
            return false
        for record in this.TranscriptStyleDisplayRecords() {
            for automaticVariant in StrSplit(record.automaticVariants, ",") {
                if (this.NormalizeTranscriptStyleAutomaticVariant(automaticVariant) = variantKey)
                    return true
            }
        }
        return false
    }

    static SetTranscriptStyleAutomaticVariantEnabled(encodedVariant, encodedCanonical, enabled) {
        variant := this.TranscriptStyleDisplayVariant(Trim(HotstringEditor.UrlDecode(encodedVariant)))
        canonical := this.TranscriptCanonicalFromHotstring(Trim(HotstringEditor.UrlDecode(encodedCanonical)))
        key := this.TranscriptStyleAutomaticVariantKey(variant, canonical)
        if (key = "")
            return this.TranscriptStyleResult(false, "Не удалось определить автоматический вариант.")
        if !this.TranscriptStyleAutomaticVariantExists(variant, canonical)
            return this.TranscriptStyleResult(false, "Автоматический вариант уже отсутствует.")

        disabled := this.DisabledTranscriptStyleVariants()
        changed := false
        if enabled {
            if disabled.Has(key) {
                disabled.Delete(key)
                changed := true
            }
        } else if !disabled.Has(key) {
            disabled[key] := { variant: variant, canonical: canonical }
            changed := true
        }

        if changed {
            try this.WriteDisabledTranscriptStyleVariants(disabled)
            catch as err
                return this.TranscriptStyleResult(false, "Не удалось сохранить состояние варианта: " err.Message)
            HotstringRuntime.MarkStyleDataChanged()
        }

        result := this.TranscriptStyleResult(true, enabled ? "Автоматический вариант включён." : "Автоматический вариант отключён.")
        result.transcriptStyleEntries := this.TranscriptStyleDisplayRecords(false)
        return result
    }

    static TranscriptStyleManualEntryFromLine(rawLine) {
        line := Trim(StrReplace(rawLine, Chr(0xFEFF)))
        if (line = "" || SubStr(line, 1, 1) = ";")
            return ""

        separator := InStr(line, "=")
        if (!separator)
            separator := InStr(line, "|")
        if (!separator)
            return ""

        variant := Trim(SubStr(line, 1, separator - 1))
        canonical := Trim(SubStr(line, separator + 1))
        if (variant = "" || canonical = "")
            return ""

        return { variant: variant, canonical: canonical }
    }

    static PrepareTranscriptStyleManualEntry(encodedVariant, encodedCanonical) {
        rawVariant := Trim(HotstringEditor.UrlDecode(encodedVariant))
        canonical := Trim(HotstringEditor.UrlDecode(encodedCanonical))
        variant := this.NormalizeCyrillicVariant(rawVariant)
        isKnownLatin := false
        if (variant = "" && RegExMatch(rawVariant, "[A-Za-z]") && !RegExMatch(rawVariant, "[А-Яа-яЁё]")) {
            variant := this.TranscriptDisplayLatinVariant(rawVariant)
            isKnownLatin := variant != "" && this.IsKnownTranscriptStyleAutomaticVariantValue(variant)
            if !isKnownLatin
                variant := ""
        }
        canonical := this.TranscriptCanonicalFromHotstring(canonical)

        if (variant = "")
            return { ok: false, message: "Введите русское написание или скопируйте латинский вариант из автоматических правил." }
        if (canonical = "")
            return { ok: false, message: "Выберите название из хотстрингов или введите английское написание." }
        if (!isKnownLatin && this.IsUnsafeTranscriptStyleVariant(variant)) {
            return {
                ok: false,
                message: "Это обычное русское слово, его нельзя безопасно заменять на английское название."
            }
        }

        return {
            ok: true,
            variant: variant,
            canonical: canonical,
            variantKey: this.NormalizeTranscriptStyleAutomaticVariant(variant),
            canonicalKey: this.NormalizeTranscriptStyleValue(canonical)
        }
    }

    static TranscriptStyleManualEntryMatches(entry, variantKey, canonicalKey) {
        if !IsObject(entry)
            return false
        return this.NormalizeTranscriptStyleAutomaticVariant(entry.variant) = variantKey
            && this.NormalizeTranscriptStyleValue(entry.canonical) = canonicalKey
    }

    static WriteTranscriptStyleManualLines(path, lines) {
        content := RTrim(this.JoinText(lines, "`n"), "`r`n")
        if (content != "")
            content .= "`n"
        this.WriteTextAtomic(path, content)
    }

    static AddTranscriptStyleVariant(encodedVariant, encodedCanonical) {
        prepared := this.PrepareTranscriptStyleManualEntry(encodedVariant, encodedCanonical)
        if !prepared.ok
            return this.TranscriptStyleResult(false, prepared.message)

        path := this.EnsureTranscriptStyleOverridesFile()
        existing := this.ManualTranscriptStyleEntries()
        for entry in existing {
            existingVariantKey := this.NormalizeTranscriptStyleAutomaticVariant(entry.variant)
            existingCanonicalKey := this.NormalizeTranscriptStyleValue(entry.canonical)
            if (existingVariantKey = prepared.variantKey && existingCanonicalKey = prepared.canonicalKey)
                return this.TranscriptStyleResult(true, "Такое правило уже есть.")
            if (existingVariantKey = prepared.variantKey && existingCanonicalKey != prepared.canonicalKey)
                return this.TranscriptStyleResult(false, "Такой вариант уже привязан к " entry.canonical ".")
        }

        content := FileRead(path, "UTF-8")
        prefix := content != "" && !RegExMatch(content, "(\r\n|\n|\r)$") ? "`n" : ""
        FileAppend(prefix prepared.variant " = " prepared.canonical "`n", path, "UTF-8")
        HotstringRuntime.MarkStyleDataChanged()
        result := this.TranscriptStyleResult(true, "Вариант добавлен в словарь названий.")
        result.transcriptStyleClearForm := true
        result.transcriptStyleEntries := this.TranscriptStyleDisplayRecords(false)
        return result
    }

    static UpdateTranscriptStyleVariant(encodedOriginalVariant, encodedOriginalCanonical, encodedVariant,
    encodedCanonical) {
        originalVariant := this.NormalizeTranscriptStyleAutomaticVariant(
            Trim(HotstringEditor.UrlDecode(encodedOriginalVariant)))
        originalCanonical := this.TranscriptCanonicalFromHotstring(
            Trim(HotstringEditor.UrlDecode(encodedOriginalCanonical)))
        originalCanonicalKey := this.NormalizeTranscriptStyleValue(originalCanonical)
        if (originalVariant = "" || originalCanonicalKey = "")
            return this.TranscriptStyleResult(false, "Не удалось определить исходное правило.")

        prepared := this.PrepareTranscriptStyleManualEntry(encodedVariant, encodedCanonical)
        if !prepared.ok
            return this.TranscriptStyleResult(false, prepared.message)

        existing := this.ManualTranscriptStyleEntries()
        found := false
        for entry in existing {
            isOriginal := this.TranscriptStyleManualEntryMatches(entry, originalVariant, originalCanonicalKey)
            if isOriginal {
                found := true
                continue
            }
            if (this.NormalizeTranscriptStyleAutomaticVariant(entry.variant) = prepared.variantKey) {
                if (this.NormalizeTranscriptStyleValue(entry.canonical) = prepared.canonicalKey)
                    return this.TranscriptStyleResult(false, "Такое правило уже есть.")
                return this.TranscriptStyleResult(false, "Такой вариант уже привязан к " entry.canonical ".")
            }
        }
        if !found
            return this.TranscriptStyleResult(false, "Исходное правило уже отсутствует.")

        path := this.EnsureTranscriptStyleOverridesFile()
        output := []
        replaced := false
        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            entry := this.TranscriptStyleManualEntryFromLine(rawLine)
            if this.TranscriptStyleManualEntryMatches(entry, originalVariant, originalCanonicalKey) {
                if !replaced {
                    output.Push(prepared.variant " = " prepared.canonical)
                    replaced := true
                }
                continue
            }
            output.Push(rawLine)
        }
        if !replaced
            return this.TranscriptStyleResult(false, "Исходное правило уже отсутствует.")

        this.WriteTranscriptStyleManualLines(path, output)
        HotstringRuntime.MarkStyleDataChanged()
        result := this.TranscriptStyleResult(true, "Ручной вариант сохранён.")
        result.transcriptStyleEntries := this.TranscriptStyleDisplayRecords(false)
        return result
    }

    static DeleteTranscriptStyleVariant(encodedVariant, encodedCanonical) {
        variant := this.NormalizeTranscriptStyleAutomaticVariant(Trim(HotstringEditor.UrlDecode(encodedVariant)))
        canonical := this.TranscriptCanonicalFromHotstring(Trim(HotstringEditor.UrlDecode(encodedCanonical)))
        canonicalKey := this.NormalizeTranscriptStyleValue(canonical)
        if (variant = "" || canonicalKey = "")
            return this.TranscriptStyleResult(false, "Не удалось определить правило для удаления.")

        path := this.EnsureTranscriptStyleOverridesFile()
        output := []
        removed := 0
        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            entry := this.TranscriptStyleManualEntryFromLine(rawLine)
            if this.TranscriptStyleManualEntryMatches(entry, variant, canonicalKey) {
                removed += 1
                continue
            }
            output.Push(rawLine)
        }
        if (removed = 0)
            return this.TranscriptStyleResult(false, "Правило уже отсутствует.")

        this.WriteTranscriptStyleManualLines(path, output)
        HotstringRuntime.MarkStyleDataChanged()
        result := this.TranscriptStyleResult(true, "Ручной вариант удалён.")
        result.transcriptStyleEntries := this.TranscriptStyleDisplayRecords(false)
        return result
    }

    static DeleteTranscriptStyleCanonicalVariants(encodedCanonical) {
        canonical := this.TranscriptCanonicalFromHotstring(Trim(HotstringEditor.UrlDecode(encodedCanonical)))
        canonicalKey := this.NormalizeTranscriptStyleValue(canonical)
        if (canonicalKey = "")
            return this.TranscriptStyleResult(false, "Не удалось определить название.")

        path := this.EnsureTranscriptStyleOverridesFile()
        output := []
        removed := 0
        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            entry := this.TranscriptStyleManualEntryFromLine(rawLine)
            if (IsObject(entry) && this.NormalizeTranscriptStyleValue(entry.canonical) = canonicalKey) {
                removed += 1
                continue
            }
            output.Push(rawLine)
        }
        if (removed = 0)
            return this.TranscriptStyleResult(false, "Ручных вариантов для этого названия уже нет.")

        this.WriteTranscriptStyleManualLines(path, output)
        HotstringRuntime.MarkStyleDataChanged()
        result := this.TranscriptStyleResult(true, "Ручные варианты удалены: " removed ".")
        result.transcriptStyleEntries := this.TranscriptStyleDisplayRecords(false)
        return result
    }

    static OpenTranscriptStyleDictionary() {
        try {
            display := this.TranscriptStyleDisplayRecords()
            content := this.TranscriptStyleDictionaryContent(display)
            path := this.TranscriptStyleDictionaryPath()
            this.WriteTextAtomic(path, content)
            result := this.TranscriptStyleResult(true, "Словарь названий открыт в дашборде.")
            result.textView := {
                title: "Словарь названий",
                description: "Проверенные варианты названий для безопасного исправления текста.",
                path: path,
                content: content,
                table: this.TranscriptStyleDictionaryTable(display),
                emptyText: "Словарь пока пуст."
            }
            return result
        } catch as err {
            return this.TranscriptStyleResult(false, "Не удалось открыть словарь названий: " err.Message)
        }
    }

    static OpenTranscriptStyleOverrides() {
        try {
            path := this.EnsureTranscriptStyleOverridesFile()
            content := FileRead(path, "UTF-8")
            result := this.TranscriptStyleResult(true, "Ручные варианты открыты в дашборде.")
            result.textView := {
                title: "Ручные варианты названий",
                description: "Явные соответствия для названий, которые нужно исправлять вручную.",
                path: path,
                content: content,
                emptyText: "Ручных вариантов пока нет."
            }
            return result
        } catch as err {
            return this.TranscriptStyleResult(false, "Не удалось открыть ручные варианты: " err.Message)
        }
    }

    static TranscriptStyleResult(ok, message) {
        summary := this.TranscriptStyleSummary()
        return {
            ok: ok,
            message: message,
            transcriptStyleCount: summary.count,
            transcriptStylePreview: summary.preview
        }
    }

    static TranscriptStyleSummary(buildIfMissing := true) {
        display := this.TranscriptStyleDisplayRecords(buildIfMissing)
        if !IsObject(display) {
            return {
                count: -1,
                preview: ""
            }
        }

        preview := ""
        limit := Min(display.Length, 8)
        loop limit
            preview .= (preview = "" ? "" : ", ") display[A_Index].canonical

        return {
            count: display.Length,
            preview: preview
        }
    }

    static TranscriptStyleDictionaryContent(display := "") {
        if !IsObject(display)
            display := this.TranscriptStyleDisplayRecords()

        content := "Словарь названий TypeMate`n"
        content .= "Формат: проверенные русские и латинские написания без учета регистра -> английское название.`n"
        content .= "Ручные дополнения лежат в: " this.TranscriptStyleOverridesPath() "`n"
        content .= "Отключённые автоматические варианты лежат в: " this.TranscriptStyleDisabledPath() "`n`n"

        if (display.Length = 0)
            return content "Пока нет названий."

        for record in display {
            content .= record.canonical "`n"
            content .= "  Категории: " record.categories "`n"
            content .= "  Варианты: " record.variants "`n"
            if (record.HasOwnProp("disabledAutomaticVariants") && record.disabledAutomaticVariants != "")
                content .= "  Отключено: " record.disabledAutomaticVariants "`n"
            content .= "`n"
        }
        return RTrim(content)
    }

    static TranscriptStyleDictionaryTable(display := "") {
        if !IsObject(display)
            display := this.TranscriptStyleDisplayRecords()

        groups := Map()
        groupOrder := []
        for record in display {
            for category in StrSplit(record.categories, ", ") {
                category := Trim(category)
                if (category = "")
                    continue
                if !groups.Has(category) {
                    groups[category] := []
                    groupOrder.Push(category)
                }
                groups[category].Push([record.variants, record.canonical])
            }
        }

        resultGroups := []
        for category in HotstringEditor.SortTextArray(groupOrder)
            resultGroups.Push({ title: category, rows: groups[category] })

        return {
            columns: ["Исправляем", "Исправляется на"],
            groups: resultGroups
        }
    }

    static TranscriptStyleDisplayRecords(buildIfMissing := true) {
        static cache := ""
        static cacheRevision := -1
        revision := HotstringRuntime.StyleRevision()
        if IsObject(cache) && cacheRevision = revision
            return cache
        if !buildIfMissing
            return ""

        cache := this.BuildTranscriptStyleDisplayRecords()
        cacheRevision := revision
        return cache
    }

    static BuildTranscriptStyleDisplayRecords() {
        records := Map()
        order := []
        disabled := this.DisabledTranscriptStyleVariants()

        for entry in this.ManualTranscriptStyleEntries() {
            canonical := this.TranscriptCanonicalFromHotstring(entry.canonical)
            forms := this.TranscriptFormsFromManual(entry.variant)
            this.AddTranscriptStyleDisplayRecord(records, order, canonical, forms, "ручные правила", "Ручные варианты",
                true)
            this.AddTranscriptStyleManualDisplayEntry(records, canonical, entry)
        }

        for entry in this.TranscriptHotstringEntries() {
            canonical := this.TranscriptCanonicalFromHotstring(entry.rawReplacement)
            if (canonical = "")
                continue

            forms := this.TranscriptDisplayFormsFromHotstring(entry.abbr, canonical)
            category := HotstringEditor.CategoryInfo(entry.categoryId)
            this.AddTranscriptStyleDisplayRecord(records, order, canonical, forms, "сокращения", category.name)
        }

        for entry in this.RegionalTranscriptStyleEntries() {
            forms := entry.forms.Clone()
            forms.Push(entry.canonical)
            this.AddTranscriptStyleDisplayRecord(records, order, entry.canonical, forms, "общий словарь",
                "Казахстан")
        }

        for canonical in this.BuiltInTranscriptStyleCanonicals() {
            if !this.HasHotstringCanonical(canonical)
                continue

            forms := this.BuiltInTranscriptStyleForms(canonical)
            this.AddTranscriptStyleDisplayRecord(records, order, canonical, forms, "встроенное правило",
                "Безопасные правила")
        }

        sorted := HotstringEditor.SortTextArray(order)
        result := []
        for canonical in sorted {
            key := this.NormalizeTranscriptStyleValue(canonical)
            record := records[key]
            primaryCategory := this.TranscriptStylePrimaryCategory(record.categories)
            disabledAutomaticVariants := []
            for variant in record.automaticVariantOrder {
                if this.IsTranscriptStyleAutomaticVariantDisabled(disabled, variant, record.canonical)
                    disabledAutomaticVariants.Push(variant)
            }
            result.Push({
                canonical: record.canonical,
                categories: this.MapKeysText(record.categories),
                sources: this.MapKeysText(record.sources),
                variants: this.JoinText(record.variantOrder, ", "),
                variantCount: record.variantOrder.Length,
                automaticVariants: this.JoinText(record.automaticVariantOrder, ", "),
                automaticVariantCount: record.automaticVariantOrder.Length,
                activeAutomaticVariantCount: record.automaticVariantOrder.Length - disabledAutomaticVariants.Length,
                disabledAutomaticVariants: this.JoinText(disabledAutomaticVariants, ", "),
                disabledAutomaticVariantCount: disabledAutomaticVariants.Length,
                primaryCategory: primaryCategory,
                categoryDescription: this.TranscriptStyleCategoryDescription(primaryCategory),
                manualEntries: record.manualEntries
            })
        }
        return result
    }

    static AddTranscriptStyleDisplayRecord(records, order, canonical, forms, source, category := "", isManual := false) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        if (canonical = "" || forms.Length = 0)
            return

        category := Trim(category)
        if (category = "")
            category := source

        key := this.NormalizeTranscriptStyleValue(canonical)
        if !records.Has(key) {
            records[key] := {
                canonical: canonical,
                variants: Map(),
                variantOrder: [],
                automaticVariants: Map(),
                automaticVariantOrder: [],
                manualEntries: [],
                sources: Map(),
                categories: Map()
            }
            order.Push(canonical)
        }

        record := records[key]
        record.sources[source] := true
        record.categories[category] := true
        for form in forms {
            for displayForm in this.TranscriptDisplayVariants(form) {
                if (displayForm != "" && !record.variants.Has(displayForm)) {
                    record.variants[displayForm] := true
                    record.variantOrder.Push(displayForm)
                }
                if (!isManual && displayForm != "" && !record.automaticVariants.Has(displayForm)) {
                    record.automaticVariants[displayForm] := true
                    record.automaticVariantOrder.Push(displayForm)
                }
            }
        }
    }

    static AddTranscriptStyleManualDisplayEntry(records, canonical, entry) {
        key := this.NormalizeTranscriptStyleValue(canonical)
        if !records.Has(key) || !IsObject(entry)
            return

        record := records[key]
        variantKey := this.NormalizeTranscriptStyleAutomaticVariant(entry.variant)
        canonicalKey := this.NormalizeTranscriptStyleValue(entry.canonical)
        for existing in record.manualEntries {
            if (this.NormalizeTranscriptStyleAutomaticVariant(existing.variant) = variantKey
                && this.NormalizeTranscriptStyleValue(existing.canonical) = canonicalKey)
                return
        }
        record.manualEntries.Push({ variant: entry.variant, canonical: entry.canonical })
    }

    static TranscriptStylePrimaryCategory(categories) {
        if !IsObject(categories)
            return "Без категории"
        if !HotstringSettings.initialized
            HotstringSettings.Init()

        for category in HotstringSettings.categories {
            if categories.Has(category.name)
                return category.name
        }
        for preferred in ["Ручные варианты", "Безопасные правила"] {
            if categories.Has(preferred)
                return preferred
        }
        for category, _ in categories
            return category
        return "Без категории"
    }

    static TranscriptStyleCategoryDescription(categoryName) {
        if !HotstringSettings.initialized
            HotstringSettings.Init()
        for category in HotstringSettings.categories {
            if (category.name = categoryName)
                return category.description
        }
        switch categoryName {
            case "Ручные варианты":
                return "Названия, добавленные непосредственно в словарь расшифровок."
            case "Безопасные правила":
                return "Проверенные встроенные написания названий."
            case "Казахстан":
                return "Названия заведений, брендов и сервисов из общего словаря."
            default:
                return ""
        }
    }

    static TranscriptDisplayFormsFromHotstring(abbr, canonical) {
        forms := []
        seen := Map()
        this.AddTranscriptDisplayForms(forms, seen, this.TranscriptFormsFromHotstringAbbr(abbr, canonical))
        this.AddTranscriptDisplayForms(forms, seen, this.TranscriptFormsFromCanonical(canonical))
        this.AddTranscriptDisplayForms(forms, seen, this.TranscriptFormsFromCanonicalLatin(canonical))
        return forms
    }

    static AddTranscriptDisplayForms(target, seen, forms) {
        for form in forms {
            for displayForm in this.TranscriptDisplayVariants(form) {
                if (displayForm = "")
                    continue

                key := displayForm
                if seen.Has(key)
                    continue

                seen[key] := true
                target.Push(displayForm)
            }
        }
    }

    static TranscriptFormsFromCanonical(canonical) {
        override := this.TranscriptPronunciationOverride(canonical)
        if IsObject(override)
            return this.TranscriptFormsFromPronunciationBases(override.bases, override.inflect, false)

        return this.TranscriptFormsFromAutomaticCanonical(canonical)
    }

    static TranscriptFormsFromAutomaticCanonical(canonical) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        if RegExMatch(canonical, "^[A-Za-z]+$") {
            tokenOverride := this.LatinTokenPronunciationOverride(canonical)
            if IsObject(tokenOverride)
                return this.TranscriptFormsFromPronunciationBases(tokenOverride, true, false)
        }

        bases := this.CyrillicPronunciationFormsFromLatin(canonical)
        bases := this.FilterWeakAutomaticTranscriptPronunciationBases(canonical, bases)
        bases := this.SafeTranscriptPronunciationBases(bases)
        return this.TranscriptFormsFromPronunciationBases(bases, this.ShouldInflectAutomaticCanonical(canonical, bases))
    }

    static FilterWeakAutomaticTranscriptPronunciationBases(canonical, bases) {
        safeBases := []
        seen := Map()
        for base in bases {
            if this.IsWeakAutomaticTranscriptPronunciation(canonical, base)
                continue
            this.AddTextVariant(safeBases, seen, base)
        }
        return safeBases
    }

    static IsWeakAutomaticTranscriptPronunciation(canonical, base) {
        canonical := StrLower(this.TranscriptCanonicalFromHotstring(canonical))
        base := this.NormalizeCyrillicVariant(base)
        if (canonical = "" || base = "")
            return true

        if RegExMatch(base, "(^|\s)[а-яе]*дже($|\s)")
            return true
        if RegExMatch(base, "(^|\s)[а-яе]*(еигн|ейгн)($|\s)")
            return true
        if RegExMatch(base, "(^|\s)[а-яе]*еи[а-яе]*($|\s)")
            return true
        if RegExMatch(base, "(^|\s)[а-яе]*чандж($|\s)")
            return true

        if RegExMatch(canonical, "(eign|eigh|ough|augh|eau)")
            return true
        if RegExMatch(canonical, "change")
            return true

        return false
    }

    static ShouldInflectAutomaticCanonical(canonical, bases) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        if RegExMatch(canonical, "[\s&+/\\]")
            return false

        for base in bases {
            if RegExMatch(base, "[\s\-‑–—]")
                return false
        }

        return true
    }

    static SafeTranscriptPronunciationBases(bases) {
        safeBases := []
        seen := Map()
        for base in bases {
            if this.IsUnsafeTranscriptStyleVariant(base)
                continue
            this.AddTextVariant(safeBases, seen, base)
        }
        return safeBases
    }

    static TranscriptFormsFromCanonicalLatin(canonical) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        return canonical = "" ? [] : [StrLower(canonical)]
    }

    static TranscriptFormsFromHotstringAbbr(abbr, canonical := "") {
        if this.HasTranscriptPronunciationOverride(canonical)
            return []

        abbr := this.NormalizeCyrillicVariant(abbr)
        if (abbr = "" || !RegExMatch(abbr, "^[а-яе][а-яе\s\-‑–—]+$"))
            return []

        compact := this.CompactCyrillicVariant(abbr)
        if (StrLen(compact) < 3)
            return []
        if this.IsUnsafeTranscriptStyleVariant(abbr)
            return []
        if this.LooksLikeTranscriptAbbreviation(abbr, canonical)
            return []

        return this.FilterUnsafeTranscriptForms(this.InflectedCyrillicForms(abbr))
    }

    static TranscriptFormsFromPronunciationBases(values, inflect := true, filterCommonWords := true) {
        forms := []
        seen := Map()
        for value in values {
            sourceForms := this.TranscriptPronunciationSourceForms(value, inflect)
            for form in sourceForms {
                if (filterCommonWords && this.IsUnsafeTranscriptStyleVariant(form))
                    continue
                this.AddTextVariant(forms, seen, form)
            }
        }
        return forms
    }

    static TranscriptPronunciationSourceForms(value, inflect := true) {
        if !inflect
            return [value]

        structured := this.StructuredHeadInflectionPhrase(value)
        if IsObject(structured)
            return this.HeadInflectedCyrillicPhraseForms(structured.head, structured.tails)

        return this.InflectedCyrillicForms(value)
    }

    static StructuredHeadInflectionPhrase(value) {
        value := this.NormalizeCyrillicVariant(value)
        if !RegExMatch(value, "^([а-яе]+)\s+(.+)$", &match)
            return ""

        head := match[1]
        tail := Trim(match[2])
        if !this.LooksLikeStableTranscriptTail(tail)
            return ""

        return { head: head, tails: [tail] }
    }

    static LooksLikeStableTranscriptTail(value) {
        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return false

        compact := this.CompactCyrillicVariant(value)
        static stableSingleTokenTails := Map(
            "джипити", true
        )
        if stableSingleTokenTails.Has(compact)
            return true

        if RegExMatch(compact, "^[а-яе]{2,5}$") && this.ShouldUppercaseTranscriptVariant(compact)
            return true

        tokenCount := 0
        for token in StrSplit(value, " ") {
            token := Trim(token)
            if (token = "")
                continue
            tokenCount += 1
        }
        return tokenCount >= 2 && tokenCount <= 4
    }

    static TranscriptFormsFromManual(value) {
        if RegExMatch(value, "[A-Za-z]") && !RegExMatch(value, "[А-Яа-яЁё]") {
            latin := this.TranscriptDisplayLatinVariant(value)
            return latin = "" ? [] : [latin]
        }
        if this.IsUnsafeTranscriptStyleVariant(value)
            return []

        return this.FilterUnsafeTranscriptForms(this.InflectedCyrillicForms(value))
    }

    static FilterUnsafeTranscriptForms(forms) {
        safeForms := []
        seen := Map()
        for form in forms {
            if this.IsUnsafeTranscriptStyleVariant(form)
                continue
            this.AddTextVariant(safeForms, seen, form)
        }
        return safeForms
    }

    static LooksLikeTranscriptAbbreviation(abbr, canonical) {
        canonical := this.TranscriptCanonicalFromHotstring(canonical)
        if (canonical = "")
            return false

        if this.LooksLikeTranscriptBankShortcut(abbr, canonical)
            return true

        abbrCompact := this.CompactCyrillicVariant(abbr)
        canonicalCompact := this.CompactCyrillicVariant(this.CyrillicPronunciationFromLatin(canonical))
        if (abbrCompact = "" || canonicalCompact = "")
            return false

        abbrLength := StrLen(abbrCompact)
        canonicalLength := StrLen(canonicalCompact)
        if (abbrLength <= 3)
            return true

        if (canonicalLength <= abbrLength + 1)
            return false

        if (SubStr(canonicalCompact, 1, abbrLength) = abbrCompact)
            return true

        squashedAbbr := this.SquashRepeatedCyrillicLetters(abbrCompact)
        squashedCanonical := this.SquashRepeatedCyrillicLetters(canonicalCompact)
        if (squashedAbbr != "" && StrLen(squashedCanonical) > StrLen(squashedAbbr) + 2
        && SubStr(squashedCanonical, 1, StrLen(squashedAbbr)) = squashedAbbr)
            return true

        if (RegExMatch(canonical, "[\s\-‐‑‒–—]")
        && !RegExMatch(abbr, "[\s\-‐‑‒–—]")
        && abbrLength <= 4
        && canonicalLength >= abbrLength + 3) {
            return true
        }

        return abbrLength <= 3
    }

    static LooksLikeTranscriptBankShortcut(abbr, canonical) {
        canonicalKey := this.NormalizeTranscriptStyleValue(canonical)
        if !RegExMatch(canonicalKey, "i)bank$")
            return false

        compact := this.CompactCyrillicVariant(abbr)
        return RegExMatch(compact, "^[а-яе]{1,3}банк$")
    }

    static SquashRepeatedCyrillicLetters(value) {
        return RegExReplace(value, "([а-яе0-9])\1+", "$1")
    }

    static CompactCyrillicVariant(value) {
        return RegExReplace(this.NormalizeCyrillicVariant(value), "[\s\-‑–—]+", "")
    }

    static TranscriptDisplayVariant(value) {
        if RegExMatch(value, "[A-Za-z]") && !RegExMatch(value, "[А-Яа-яЁё]")
            return this.TranscriptDisplayLatinVariant(value)

        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return ""
        if this.ShouldUppercaseTranscriptVariant(value)
            return StrUpper(value)

        return this.TitleCaseCyrillicVariant(value)
    }

    static TranscriptDisplayVariants(value) {
        if RegExMatch(value, "[A-Za-z]") && !RegExMatch(value, "[А-Яа-яЁё]") {
            latin := this.TranscriptDisplayLatinVariant(value)
            return latin = "" ? [] : [latin]
        }

        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return []

        variants := []
        seen := Map()
        this.AddDisplayVariant(variants, seen, value)
        if this.ShouldUppercaseTranscriptVariant(value) {
            this.AddDisplayVariant(variants, seen, StrUpper(value))
            return variants
        }

        if RegExMatch(value, "[\s\-‑–—]")
            this.AddDisplayVariant(variants, seen, this.FirstWordTitleCyrillicVariant(value))
        this.AddDisplayVariant(variants, seen, this.TitleCaseCyrillicVariant(value))
        return variants
    }

    static AddDisplayVariant(values, seen, value) {
        value := Trim(value)
        if (value = "")
            return

        key := value
        if seen.Has(key)
            return

        seen[key] := true
        values.Push(value)
    }

    static TitleCaseCyrillicVariant(value) {
        result := ""
        uppercaseNext := true
        pos := 1
        while (pos <= StrLen(value)) {
            char := SubStr(value, pos, 1)
            if RegExMatch(char, "[А-Яа-яЕе]") {
                result .= uppercaseNext ? StrUpper(char) : char
                uppercaseNext := false
            } else {
                result .= char
                if RegExMatch(char, "[\s\-‑–—]")
                    uppercaseNext := true
            }
            pos += 1
        }
        return result
    }

    static FirstWordTitleCyrillicVariant(value) {
        result := ""
        raised := false
        pos := 1
        while (pos <= StrLen(value)) {
            char := SubStr(value, pos, 1)
            if !raised && RegExMatch(char, "[А-Яа-яЕе]") {
                result .= StrUpper(char)
                raised := true
            } else {
                result .= char
            }
            pos += 1
        }
        return result
    }

    static TranscriptDisplayLatinVariant(value) {
        value := Trim(value)
        value := StrReplace(value, '"', "")
        value := StrReplace(value, "«", "")
        value := StrReplace(value, "»", "")
        value := StrReplace(value, "“", "")
        value := StrReplace(value, "”", "")
        value := RegExReplace(value, "\s+", " ")
        value := RegExReplace(value, "[,.;:!?…]+$", "")
        value := RegExReplace(value, "^[,.;:!?…]+", "")
        if !RegExMatch(value, "^[A-Za-z0-9][A-Za-z0-9 .&+/#'’``-]{1,60}$")
            return ""
        return StrLower(value)
    }

    static ShouldUppercaseTranscriptVariant(value) {
        static values := Map(
            "амг", true,
            "бмв", true,
            "гпт", true,
            "кфс", true,
            "олх", true
        )
        return values.Has(this.CompactCyrillicVariant(value))
    }

    static HasTranscriptPronunciationOverride(canonical) {
        return IsObject(this.TranscriptPronunciationOverride(canonical))
    }

    static TranscriptPronunciationOverride(canonical) {
        key := this.NormalizeTranscriptStyleValue(canonical)
        overrides := this.TranscriptPronunciationOverrides()
        return overrides.Has(key) ? overrides[key] : ""
    }

    static TranscriptPronunciationOverrides() {
        static overrides := ""
        if IsObject(overrides)
            return overrides

        overrides := Map(
            "adrenaline", { bases: ["адреналайн"], inflect: true },
            "adrenaline rush", { bases: ["адреналин раш", "адреналайн раш"], inflect: true },
            "alpen gold", { bases: ["альпен гольд"], inflect: true },
            "amg", { bases: ["амг", "аэмгэ", "а эм гэ", "эй эм джи"], inflect: false },
            "aqua", { bases: ["аква"], inflect: false },
            "astana motors", { bases: ["астана моторс"], inflect: false },
            "aston martin", { bases: ["астон мартин"], inflect: true },
            "audi", { bases: ["ауди"], inflect: false },
            "bavaria", { bases: ["бавария"], inflect: false },
            "bentley", { bases: ["бентли"], inflect: false },
            "black", { bases: ["блэк", "блек"], inflect: false },
            "blue", { bases: ["блю"], inflect: false },
            "bmw", { bases: ["бмв", "бээмвэ", "бэ эм вэ"], inflect: false },
            "brawl stars", { bases: ["бравл старс"], inflect: false },
            "bremen", { bases: ["бремен"], inflect: false },
            "bubble gum", { bases: ["бабл гам"], inflect: false },
            "bud", { bases: ["бад"], inflect: true },
            "burger king", { bases: ["бургер кинг"], inflect: true },
            "burn", { bases: ["берн"], inflect: true },
            "captain black", { bases: ["кэптан блэк", "кэптан блек", "кептан блэк", "кептан блек", "кэпитан блэк",
                "кэпитан блек"], inflect: false },
            "chatgpt", { bases: ["чат джипити", "чат джи пи ти", "чат гпт"], inflect: true },
            "choco pie", { bases: ["чокопай"], inflect: true },
            "chupa chups", { bases: ["чупа чупс"], inflect: true },
            "corolla", { bases: ["королла", "корола"], inflect: true },
            "daewoo", { bases: ["дэу", "деу"], inflect: false },
            "dove", { bases: ["дав", "даф"], inflect: false },
            "ferrero rocher", { bases: ["ферреро роше"], inflect: false },
            "forte", { bases: ["форте"], inflect: false },
            "fortebank", { bases: ["форте банк", "форте банка", "форте банку", "форте банке", "форте банком",
                "форте банки", "форте банков", "форте банкам", "форте банками", "форте банках", "фортебанк",
                "фортебанка", "фортебанку", "фортебанке", "фортебанком", "фортебанки", "фортебанков", "фортебанкам",
                "фортебанками", "фортебанках"], inflect: false },
            "fortnite", { bases: ["фортнайт"], inflect: true },
            "fuse tea", { bases: ["фьюз ти", "фьюзти"], inflect: false },
            "garage", { bases: [], inflect: false },
            "granta", { bases: ["гранта"], inflect: true },
            "guinness", { bases: ["гиннесс", "гиннес"], inflect: true },
            "heineken", { bases: ["хайнекен"], inflect: true },
            "honda", { bases: ["хонда"], inflect: true },
            "iqos", { bases: ["айкос"], inflect: false },
            "jac", { bases: ["жак", "джак"], inflect: true },
            "kitkat", { bases: ["киткат", "кит кат"], inflect: true },
            "kfc", { bases: ["кфс", "кейэфси", "кей эф си"], inflect: false },
            "kinder", { bases: ["киндер"], inflect: true },
            "lada", { bases: ["лада"], inflect: true },
            "land cruiser", { bases: ["ленд крузер", "лэнд крузер"], inflect: true },
            "land rover", { bases: ["ленд ровер", "лэнд ровер"], inflect: true },
            "lego", { bases: ["лего"], inflect: false },
            "lynk", { bases: ["линк"], inflect: true },
            "m&m's", { bases: ["эм эм дэмс", "эм энд эмс", "эм энд эм"], inflect: false },
            "i'm", { bases: ["айэм", "ай эм"], inflect: false },
            "mcdonalds", { bases: ["макдональдс"], inflect: true },
            "mcdonald's", { bases: ["макдональдс"], inflect: true },
            "minecraft", { bases: ["майнкрафт"], inflect: true },
            "playstation", { bases: ["плейстейшн", "плей стейшн"], inflect: false },
            "rav4", { bases: ["рав 4", "рав четыре"], inflect: false },
            "range rover", { bases: ["рейндж ровер", "рендж ровер"], inflect: true },
            "rapid", { bases: ["рапид"], inflect: true },
            "red bull", { bases: ["ред булл", "рэд булл", "ред бул", "рэд бул"], inflect: true },
            "ritter sport", { bases: ["риттер спорт"], inflect: true },
            "rolls-royce", { bases: ["роллс ройс", "ролс ройс", "рольс ройс"], inflect: true },
            "santa fe", { bases: ["санта фе", "сантафе"], inflect: false },
            "sprite", { bases: ["спрайт"], inflect: true },
            "temu", { bases: ["тэму"], inflect: false },
            "tic tac", { bases: ["тик так", "тиктак"], inflect: true },
            "yeti", { bases: ["ети"], inflect: false }
        )
        return overrides
    }

    static TranscriptStyleCanonicalOptions() {
        groups := Map()
        order := []
        for entry in this.TranscriptHotstringEntries() {
            canonical := this.TranscriptCanonicalFromHotstring(entry.rawReplacement)
            if (canonical = "")
                continue

            key := this.NormalizeTranscriptStyleValue(canonical)
            if !groups.Has(key) {
                groups[key] := {
                    value: canonical,
                    firstLabel: "",
                    labelCount: 0,
                    seenLabels: Map()
                }
                order.Push(key)
            }

            group := groups[key]
            category := HotstringEditor.CategoryInfo(entry.categoryId)
            label := category.name ": " entry.abbr
            if group.seenLabels.Has(label)
                continue

            group.seenLabels[label] := true
            group.labelCount += 1
            if (group.firstLabel = "")
                group.firstLabel := label
        }

        result := []
        for key in order {
            group := groups[key]
            label := group.firstLabel
            if (group.labelCount > 1)
                label .= " +" (group.labelCount - 1)

            item := { value: group.value, label: label }
            inserted := false
            for index, existing in result {
                if (StrCompare(item.value, existing.value, true) < 0) {
                    result.InsertAt(index, item)
                    inserted := true
                    break
                }
            }
            if !inserted
                result.Push(item)
        }
        return result
    }

    static IsUnsafeTranscriptStyleHotstringEntry(entry) {
        return IsObject(entry) && entry.HasOwnProp("abbr") && this.IsUnsafeTranscriptStyleVariant(entry.abbr)
    }

    static IsUnsafeTranscriptStyleVariant(value) {
        value := this.NormalizeCyrillicVariant(value)
        if (value = "")
            return true

        compact := this.CompactCyrillicVariant(value)
        if (StrLen(compact) <= 2)
            return true
        if this.IsBlockedTranscriptStyleFunctionWord(compact)
            return true
        return this.IsRussianCommonWordForm(value)
    }

    static IsBlockedTranscriptStyleFunctionWord(value) {
        static blocked := ""
        if !IsObject(blocked) {
            blocked := Map()
            for word in [
                "им", "их", "ей", "ею", "ем", "ему", "его", "ее", "её", "он", "она", "оно", "они", "мы", "вы", "ты",
                "я", "мне", "меня", "мной", "мною", "нас", "нам", "нами", "вас", "вам", "вами", "тебе", "тебя", "тобой",
                "тобою", "то", "те", "та", "ту", "той", "тем", "тех", "того", "тому", "той", "ну", "да", "нет", "не",
                "ни", "бы", "ли", "же", "уж", "уж", "вот", "там", "тут", "как", "что", "это", "эта", "эти", "этот",
                "эту", "этой", "этом", "этим", "этих", "или", "для", "при", "под", "над", "без", "про", "из", "от",
                "до", "по", "со", "ко", "об", "обо", "за", "на", "во", "всё", "все", "еще", "ещё", "уже", "только",
                "даже", "ведь", "мол", "якобы", "типа", "короче"
            ] {
                key := this.CompactCyrillicVariant(word)
                if (key != "")
                    blocked[key] := true
            }
        }
        return blocked.Has(value)
    }

    static IsRussianCommonWordForm(value) {
        value := this.NormalizeCyrillicVariant(value)
        if (StrLen(value) < 4)
            return false
        if !RegExMatch(value, "^[а-яе]+$")
            return false

        buckets := this.RussianWordFormBuckets()
        prefix := SubStr(value, 1, 3)
        if !buckets.Has(prefix)
            return false

        suffix := SubStr(value, 4)
        return InStr(buckets[prefix], "|" suffix "|", true) > 0
    }

    static RussianWordFormBuckets() {
        static buckets := ""
        if IsObject(buckets)
            return buckets

        buckets := Map()
        path := AppPaths.RussianWordFormsPath()
        if !FileExist(path)
            return buckets

        for rawLine in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            line := Trim(rawLine)
            if (line = "" || SubStr(line, 1, 1) = "#")
                continue

            separator := InStr(line, "`t")
            if (!separator)
                continue

            prefix := SubStr(line, 1, separator - 1)
            suffixes := SubStr(line, separator + 1)
            if (StrLen(prefix) = 3 && suffixes != "")
                buckets[prefix] := suffixes
        }
        return buckets
    }

    static BuiltInTranscriptStyleCanonicals() {
        return [
            "Coca-Cola", "Telegram", "WhatsApp", "Instagram", "YouTube", "TikTok", "Facebook", "Twitter",
            "Google", "ChatGPT", "Discord", "Spotify", "Netflix", "Skype", "Threads", "Perplexity", "Gemini",
            "Grok", "OLX", "HeadHunter"
        ]
    }

    static BuiltInTranscriptStyleForms(canonical) {
        switch canonical {
            case "Coca-Cola":
                return this.FormsFromCyrillicBases(["кока кола", "кока-кола"])
            case "Telegram":
                return this.FormsFromCyrillicBases(["телеграм", "телеграмм"])
            case "WhatsApp":
                return this.FormsFromCyrillicBases(["ватсап", "вотсап", "уатсап"])
            case "Instagram":
                return this.FormsFromCyrillicBases(["инстаграм", "инстаграмм"])
            case "YouTube":
                return this.FormsFromCyrillicBases(["ютуб"])
            case "TikTok":
                return this.FormsFromCyrillicBases(["тикток", "тик ток"])
            case "Facebook":
                return this.FormsFromCyrillicBases(["фейсбук"])
            case "Twitter":
                return this.FormsFromCyrillicBases(["твиттер"])
            case "Google":
                return this.FormsFromCyrillicBases(["гугл"])
            case "ChatGPT":
                return this.FormsFromHeadInflectedCyrillicPhrase("чат", ["джипити", "джи пи ти", "гпт"])
            case "Discord":
                return this.FormsFromCyrillicBases(["дискорд"])
            case "Spotify":
                return this.FormsFromCyrillicBases(["спотифай"])
            case "Netflix":
                return this.FormsFromCyrillicBases(["нетфликс"])
            case "Skype":
                return this.FormsFromCyrillicBases(["скайп"])
            case "Threads":
                return this.FormsFromCyrillicBases(["тредс"])
            case "Perplexity":
                return this.FormsFromCyrillicBases(["перплексити"])
            case "Gemini":
                return this.FormsFromCyrillicBases(["джемини"])
            case "Grok":
                return this.FormsFromCyrillicBases(["грок"])
            case "OLX":
                return this.FormsFromCyrillicBases(["олх", "оликс"])
            case "HeadHunter":
                return this.FormsFromCyrillicBases(["хедхантер", "хэдхантер"])
        }
        return []
    }

    static FormsFromCyrillicBases(values) {
        forms := []
        seen := Map()
        for value in values
            this.AddTranscriptDisplayForms(forms, seen, this.InflectedCyrillicForms(value))
        return forms
    }

    static FormsFromHeadInflectedCyrillicPhrase(head, tails) {
        forms := []
        seen := Map()
        this.AddTranscriptDisplayForms(forms, seen, this.HeadInflectedCyrillicPhraseForms(head, tails))
        return forms
    }

    static MapKeysText(map) {
        keys := []
        for key, _ in map
            keys.Push(key)
        return this.JoinText(HotstringEditor.SortTextArray(keys), ", ")
    }

    static TranscriptVariantKeysText(map) {
        keys := []
        for key, _ in map
            keys.Push(key)
        return this.JoinText(keys, ", ")
    }

    static EnsureTranscriptStyleOverridesFile() {
        path := this.TranscriptStyleOverridesPath()
        DirCreate(AppPaths.UserDataDir())
        if !FileExist(path) {
            content := "; Ручные варианты названий для чистки расшифровок.`n"
            content .= "; Формат: распознанное написание = правильное название`n"
            content .= "; Латинские варианты добавляются через автоматические правила в дашборде.`n"
            content .= "; Пример: майнкрафт = Minecraft`n"
            FileAppend(content, path, "UTF-8")
        }
        return path
    }

    static TranscriptStyleOverridesPath() {
        return AppPaths.UserDataFile("transcript_style_variants.txt")
    }

    static TranscriptStyleDisabledPath() {
        return AppPaths.UserDataFile("transcript_style_disabled.txt")
    }

    static TranscriptStyleDictionaryPath() {
        return AppPaths.UserDataFile("transcript_style_dictionary.txt")
    }

    static NormalizeTranscriptStyleValue(value) {
        value := Trim(value)
        value := StrReplace(value, '"', "")
        value := StrReplace(value, "«", "")
        value := StrReplace(value, "»", "")
        value := StrReplace(value, "“", "")
        value := StrReplace(value, "”", "")
        return StrLower(StrReplace(value, "ё", "е"))
    }

    static RegexEscape(value) {
        return AppUtil.RegexEscape(value)
    }

    static JoinText(values, separator := ", ") {
        return AppUtil.JoinText(values, separator)
    }

