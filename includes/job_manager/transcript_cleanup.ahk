    static BuildProtectedTranscriptTerms() {
        terms := Map()
        try {
            for entry in NamesManager.Entries()
                this.AddProtectedTranscriptTerm(terms, entry.name)
            for entry in NamesManager.CollectionEntries()
                this.AddProtectedTranscriptTerm(terms, entry.name)
        }
        for label in ["Модератор", "Интервьюер", "Респондент"] {
            this.AddProtectedTranscriptTerm(terms, label)
        }
        for entry in this.TranscriptHotstringEntries() {
            replacement := entry.HasOwnProp("rawReplacement") ? entry.rawReplacement : entry.replacement
            this.AddProtectedTranscriptTerm(terms, entry.abbr)
            this.AddProtectedTranscriptTerm(terms, replacement)
        }
        for entry in this.ManualTranscriptStyleEntries() {
            this.AddProtectedTranscriptTerm(terms, entry.variant)
            this.AddProtectedTranscriptTerm(terms, entry.canonical)
        }
        return terms
    }

    static AddProtectedTranscriptTerm(terms, value) {
        value := Trim(value)
        if (value = "")
            return
        key := this.NormalizeTranscriptStyleValue(value)
        if (StrLen(key) >= 3)
            terms[key] := value
        for word in StrSplit(value, " ") {
            word := Trim(word)
            key := this.NormalizeTranscriptStyleValue(word)
            if (StrLen(key) >= 3)
                terms[key] := word
        }
    }

    static FindProtectedTranscriptRanges(text, terms) {
        ranges := []
        if (text = "" || !IsObject(terms) || terms.Count = 0)
            return ranges

        boundary := "А-Яа-яЁёA-Za-z0-9_"
        for , value in terms {
            if (value = "")
                continue
            pattern := "i)(^|[^" boundary "])(" this.FlexibleCyrillicPattern(value) ")(?=$|[^" boundary "])"
            offset := 1
            while RegExMatch(text, pattern, &match, offset) {
                start := match.Pos + match.Len(1)
                end := start + StrLen(match[2]) - 1
                ranges.Push({ start: start, end: end })
                offset := match.Pos + match.Len(0)
            }
        }
        return ranges
    }

    static MaskProtectedTranscriptText(text, terms) {
        ranges := this.FindProtectedTranscriptRanges(text, terms)
        if (ranges.Length = 0)
            return text

        ; AHK Array has no Sort() — replace from the end so earlier offsets stay valid.
        if (ranges.Length > 1) {
            loop ranges.Length - 1 {
                i := A_Index
                maxIndex := i
                loop ranges.Length - i {
                    candidate := i + A_Index
                    if (ranges[candidate].start > ranges[maxIndex].start)
                        maxIndex := candidate
                }
                if (maxIndex != i) {
                    temp := ranges[i]
                    ranges[i] := ranges[maxIndex]
                    ranges[maxIndex] := temp
                }
            }
        }
        for range in ranges {
            segment := SubStr(text, range.start, range.end - range.start + 1)
            masked := ""
            Loop StrLen(segment)
                masked .= Chr(0xE000)
            text := SubStr(text, 1, range.start - 1) masked SubStr(text, range.end + 1)
        }
        return text
    }

    static RestoreProtectedTranscriptText(corrected, original, masked) {
        corrected := corrected ?? ""
        original := original ?? ""
        masked := masked ?? ""
        maxLen := Max(StrLen(corrected), StrLen(original), StrLen(masked))
        restored := ""
        Loop maxLen {
            index := A_Index
            if (SubStr(masked, index, 1) = Chr(0xE000) && SubStr(original, index, 1) != "")
                restored .= SubStr(original, index, 1)
            else if (SubStr(corrected, index, 1) != "")
                restored .= SubStr(corrected, index, 1)
            else if (SubStr(original, index, 1) != "")
                restored .= SubStr(original, index, 1)
        }
        return restored
    }

    static MatchWordCase(source, replacement) {
        ; Abbreviations / ALL CAPS and fixed Latin brands keep their typed spelling.
        if this.TranscriptAutocorrectIsFixedCasingReplacement(replacement)
            return replacement
        sourceLetters := RegExReplace(source, "[^А-Яа-яЁёA-Za-z]", "")
        if (sourceLetters != "" && !RegExMatch(sourceLetters, "[а-яёa-z]"))
            return StrUpper(replacement)
        if !RegExMatch(source, "^[А-ЯЁA-Z]")
            return replacement
        if !RegExMatch(replacement, "(*UCP)(.*?)(\p{L})(.*)", &parts)
            return replacement
        return parts[1] StrUpper(parts[2]) parts[3]
    }

    static IsTranscriptAutocorrectTitleCaseToken(token) {
        return RegExMatch(token, "(*UCP)^\p{Lu}\p{Ll}+(?:[-'’]\p{Lu}?\p{Ll}+)*$")
    }

    static NormalizeTranscriptAutocorrectTokenCase(token) {
        if (token = "")
            return token
        ; Keep intentional ALL CAPS / all lowercase / Title Case.
        if !RegExMatch(token, "(*UCP)\p{Ll}")
            return token
        if !RegExMatch(token, "(*UCP)\p{Lu}")
            return token
        if this.IsTranscriptAutocorrectTitleCaseToken(token)
            return token
        ; Latin CamelCase brands (MedElement, AstraZeneca) are intentional, not CapsLock noise.
        if RegExMatch(token, "[A-Za-z]") && !RegExMatch(token, "[А-Яа-яЁё]")
            return token
        ; Mixed Cyrillic junk like "еЛоЧкой" is almost always accidental CapsLock noise.
        return StrLower(token)
    }

    static NormalizeTranscriptAutocorrectLetterCase(value) {
        value := value ?? ""
        if (value = "")
            return value

        result := ""
        offset := 1
        while RegExMatch(value, "(*UCP)[\p{L}]+(?:[-'’][\p{L}]+)*", &word, offset) {
            result .= SubStr(value, offset, word.Pos(0) - offset)
            result .= this.NormalizeTranscriptAutocorrectTokenCase(word[0])
            offset := word.Pos(0) + word.Len(0)
        }
        return result SubStr(value, offset)
    }

    static NormalizeTranscriptAutocorrectReplacementQuotes(value, keepTypedCase := false) {
        value := Trim(value)
        if (value = "")
            return value

        inner := ""
        ; ASCII/"curly" wrappers around a Cyrillic phrase → Russian guillemets.
        if RegExMatch(value, '^["“”]([^"“”]+)["“”]$', &match)
            inner := Trim(match[1])
        else if RegExMatch(value, "^«([^»]+)»$", &match)
            inner := Trim(match[1])
        else
            return value

        if !RegExMatch(inner, "[А-Яа-яЁё]")
            return value

        if keepTypedCase
            return "«" inner "»"

        ; Quoted replacements are treated as names/titles: clean case, then capitalize.
        inner := this.NormalizeTranscriptAutocorrectLetterCase(inner)
        return "«" this.CapitalizeTranscriptStart(inner) "»"
    }

    static NormalizeTranscriptAutocorrectReplacementKeepTyped(value) {
        value := Trim(value ?? "")
        value := RegExReplace(value, "\s+", " ")
        value := Trim(value)
        quoted := this.NormalizeTranscriptAutocorrectReplacementQuotes(value, true)
        if (quoted != value)
            return quoted
        return value
    }

    static TranscriptAutocorrectPreserveCase(template, form) {
        raw := this.TranscriptAutocorrectStripWrappingQuotes(template)
        form := Trim(form ?? "")
        if (form = "")
            return ""
        if (raw = "")
            return StrLower(form)
        if RegExMatch(raw, "(*UCP)\p{L}") && !RegExMatch(raw, "(*UCP)\p{Ll}")
            return StrUpper(form)

        rawLetters := []
        Loop Parse raw {
            ch := A_LoopField
            if RegExMatch(ch, "(*UCP)\p{L}")
                rawLetters.Push(ch)
        }

        result := ""
        letterIndex := 1
        Loop Parse form {
            ch := A_LoopField
            if !RegExMatch(ch, "(*UCP)\p{L}") {
                result .= ch
                continue
            }
            if (letterIndex <= rawLetters.Length) {
                tmpl := rawLetters[letterIndex]
                letterIndex += 1
                result .= (tmpl = StrUpper(tmpl) && tmpl != StrLower(tmpl)) ? StrUpper(ch) : StrLower(ch)
            } else {
                result .= StrLower(ch)
            }
        }
        return result
    }

    static RemoveTranscriptFillers(text) {
        return this.RemoveTranscriptFillersWithPatterns(text, this.TranscriptFillerPatterns())
    }

    static RemoveTranscriptFillersFromList(text, phrases) {
        return this.RemoveTranscriptFillersWithPatterns(text, this.TranscriptFillerPatterns(phrases))
    }

    static RemoveTranscriptFillersWithPatterns(text, patterns) {
        ; A hyphen inside a word or a quoted mention isn't a filler boundary.
        separator := "[\s,.;:!?…()\[\]{}]+"
        text := this.CleanupTranscriptText(text)
        text := this.ExpandTranscriptParticles(text)
        text := this.RemoveContextualTranscriptDiscourseMarkers(text)
        if !IsObject(patterns) || patterns.Length = 0
            return text

        removedAtStart := false
        interjections := Map()
        for item in patterns {
            fillerPattern := ""
            useWord := true
            useCommaMid := false
            useCommaStart := false
            useCommaEnd := false
            if IsObject(item) {
                fillerPattern := item.HasOwnProp("pattern") ? item.pattern : ""
                useWord := item.HasOwnProp("word") ? !!item.word : true
                options := this.NormalizeTranscriptFillerOptions(item)
                useCommaMid := options.commaMid
                useCommaStart := options.commaStart
                useCommaEnd := options.commaEnd
            } else {
                fillerPattern := item
            }
            if (fillerPattern = "" || (!useWord && !useCommaMid && !useCommaStart && !useCommaEnd))
                continue

            key := IsObject(item) && item.HasOwnProp("key") ? item.key : ""
            if (key = "угу" || key = "ага" || key = "ну") {
                interjections[key] := options
                continue
            }
            if (key = "короче" || key = "какбы" || key = "типа" || key = "прям") {
                ; Keep comparisons, reactions and grammatical particles unless clearly parenthetical.
                if (key = "короче")
                    fillerPattern .= "(?!,\h*чем(?!\p{L}))"
                if (key = "какбы")
                    fillerPattern .= "(?!,\h*(?:например|скажем|к\h+примеру),\h*(?:не|ни|нам|мне|ему|ей|им)(?!\p{L}))"
                text := this.RemoveTranscriptPause(text, fillerPattern, useCommaMid || useWord, useCommaStart || useWord)
                if (useCommaEnd && key = "типа")
                    text := this.RemoveTranscriptFillerCommaOccurrences(text, fillerPattern, false, false, true)
                if (useCommaEnd && key = "какбы")
                    text := RegExReplace(text, "i),\h*" fillerPattern "(?=\.(?:\h|$))", "")
                continue
            }
            if useWord && (key = "э" || key = "эм" || key = "мм") {
                ; «Э, ты куда?» and «М-м, вкусно!» may be meaningful interjections.
                if (key = "э" && RegExMatch(text, "i)^э,\h") || key = "мм" && RegExMatch(text, "i)^" fillerPattern ",.*[!?]$"))
                    continue
                ; A hesitation between a preposition and its object owns both commas.
                text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(в|во|на|к|ко|по|при|для|из|от|про|без|между|через),\h*"
                    . fillerPattern ",\h+(?=[а-яё])", "$1 ")
                text := this.RemoveTranscriptPause(text, fillerPattern, true, true)
                if (key = "э")
                    fillerPattern := "(?!(?-i:Э)(?!э|\h*[-‐‑‒–—]\h*э))" fillerPattern
            }

            if useWord {
                if RegExMatch(text, "i)^\s*" fillerPattern "(?=$|" separator ")")
                    removedAtStart := true
                ; Consume a sentence-initial filler with its own comma, never a comma after an abbreviation.
                if InStr(text, ",") && RegExMatch(text, "[.!?…]\h")
                    text := RegExReplace(text, "i)([.!?…]\h+)" fillerPattern ",\h+(\p{L})", "$1$U2")
                text := RegExReplace(text, "i)(^|" separator ")" fillerPattern "(?=$|" separator ")", "$1", &replaceCount)
                if (replaceCount > 0)
                    text := this.CleanupTranscriptText(text)
                continue
            }

            beforeComma := text
            text := this.RemoveTranscriptFillerCommaOccurrences(text, fillerPattern, useCommaMid, useCommaStart, useCommaEnd)
            if (text != beforeComma) {
                if RegExMatch(Trim(beforeComma), "i)^\s*" fillerPattern "(?=$|" separator "|,)")
                    removedAtStart := true
                text := this.CleanupTranscriptText(text)
            }
        }
        if (interjections.Count && RegExMatch(text, "i)(?<!\p{L})(?:угу|ага|ну)"))
            text := this.RemoveTranscriptBackchannels(text, interjections)
        text := this.CleanupTranscriptText(text)
        if removedAtStart
            text := this.CapitalizeTranscriptStart(text)
        return text
    }

    static RemoveTranscriptPause(text, pattern, mid, start) {
        if mid {
            ; Keep the comma of an actual clause, but not between a subject and its predicate.
            subject := "(?<![\p{L}\p{N}_-])(я|ты|мы|вы|он|она|они|оно|это)"
            text := RegExReplace(text, "i)" subject ",\h*" pattern ",\h+(?!(?:но|а|что|кто|если|когда|чтобы|как)(?!\p{L}))(?=\p{L})", "$1 ")
            text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(что|чтобы|если|когда),\h*" pattern ",\h+(?=\p{L})", "$1 ")
            text := RegExReplace(text, "i),\h*" pattern ",\h+", ", ")
        }
        if start {
            onset := "(^|[.!?…]\h+|^(?:Модератор|Респондент|Интервьюер|Участник)\h*\d*:\h*)"
            text := RegExReplace(text, "i)" onset pattern ",\h+(\p{L})", "$1$U2")
        }
        return text
    }

    ; Discourse filler: mid = ", фраза,"; start = "Фраза, …"; end = "…, фраза."
    static RemoveTranscriptFillerCommaOccurrences(text, fillerPattern, removeMid := true, removeStart := true, removeEnd := true) {
        if (fillerPattern = "" || (!removeMid && !removeStart && !removeEnd))
            return text

        quoteClosers := "»”" Chr(34)
        if removeMid
            text := RegExReplace(text, "i),\s*" fillerPattern "\s*,", ",")
        if removeStart {
            text := RegExReplace(text, "i)^\s*" fillerPattern "\s*,\s*", "")
            text := RegExReplace(text, "i)([.!?…" quoteClosers "])\s+" fillerPattern "\s*,\s*", "$1 ")
        }
        if removeEnd {
            text := RegExReplace(text, "i),\s*" fillerPattern "\s*(?=[.!?…]|$)", "")
            text := RegExReplace(text, "i)([.!?…" quoteClosers "])\s+" fillerPattern "\s*[.!?…]?\s*$", "$1")
        }
        ; Whole cue is only the filler — both the start and the end of the utterance.
        if (removeStart || removeEnd)
            text := RegExReplace(text, "i)^\s*" fillerPattern "\s*[.!?…]?\s*$", "")
        return text
    }

    static ExpandTranscriptParticles(text) {
        ; Expand lowercase clitics after a grammatical host, never labels, initials or quoted letters.
        if !RegExMatch(text, "\h[жб](?=\h|[.,!?…]|$)")
            return text
        pronoun := "я|мы|ты|вы|он|она|оно|они|мне|меня|тебе|тебя|вам|нам|им|нас|вас|них|кто|что|это"
        start := "(?<![\p{L}\p{N}_-])((?i:" pronoun
        tail := "(?=\h|[.,!?…]|$)"
        text := RegExReplace(text, start "|тот|та|те|люди|так|как|где|куда|когда|почему|зачем|ведь|всё|все|опять|сразу|тут|здесь|там|надо|ну))\h+ж" tail, "$1 же")
        return RegExReplace(text, start "|если|лучше|хоть|надо|можно|хотел|хотела|хотели|был|была|были|было))\h+б" tail, "$1 бы")
    }

    static SkipQuotedTranscriptSpans() {
        q := Chr(34)
        ; A closing straight quote after a word may belong to the preceding cue.
        return "(?:«[^»]*(?:»|$)|„[^“]*(?:“|$)|(?<![\p{L}\p{N}])(?:“[^”]*(?:”|$)|" q "[^" q "]*(?:" q "|$)))(*SKIP)(*F)"
    }

    static TranscriptShortFormExpansion(word) {
        static forms := Map("че", "что", "чё", "что", "чтоб", "чтобы", "прям", "прямо")
        return forms.Get(StrLower(word), "")
    }

    static ExpandTranscriptShortForms(text, following := "") {
        if !RegExMatch(text, "i)(?:ч[её]|чтоб|прям)(?!\p{L})")
            return text

        static pattern := "i)" this.SkipQuotedTranscriptSpans()
            . "|(?<![\p{L}\p{N}_@#/\\'’=‐‑-])(?<!\p{L}\.)(ч[её]|чтоб|прям)"
            . "((?<=прям)[‐‑-]таки|(?<=ч[её])[‐‑-](?:то|нибудь|либо))?"
            . "(?![\p{L}\p{N}_@#/\\'’‐‑»”“" Chr(34) "-]|\.[\p{L}\p{N}])"
        offset := 1
        while RegExMatch(text, pattern, &word, offset) {
            offset := word.Pos + word.Len
            left := SubStr(text, 1, word.Pos - 1)
            right := SubStr(text, offset)
            if RegExMatch(left, "i)(?<!\p{L})(?:слово|словом|частица|союз|название|код)\h+$")
                continue
            expanded := this.TranscriptShortFormExpansion(word[1])
            context := right = "" && following != "" ? " " following : right
            if (expanded = "что" && !this.IsSpokenTranscriptChto(word[1], RTrim(left), context, word[2] != ""))
                continue
            if (expanded = "прямо") {
                if (word[2] = "" && this.IsTranscriptShortAdjectivePryam(RTrim(left), context))
                    continue
                ; An intensifying particle does not own pause commas. Keep clause separators.
                if RegExMatch(right, "^,\h+(?=[а-яё])", &pause)
                    && !RegExMatch(right, "i)^,\h+(?:как|если|когда|что|чтобы|а|но|или|знаете|например)(?!\p{L})") {
                    paired := RegExMatch(left, "^(.*),\h*$", &join) && this.IsTranscriptPauseJoin(join[1])
                    if paired
                        left := join[1] " "
                    if paired || RegExMatch(left, "(?:^|[.!?…:])\h*$")
                        right := " " SubStr(right, pause.Len + 1)
                }
            }
            replacement := this.MatchWordCase(word[1], expanded) word[2]
            text := left replacement right
            offset := StrLen(left) + StrLen(replacement) + 1
        }
        return text
    }

    static IsSpokenTranscriptChto(word, left, right, hasSuffix) {
        ; Preserve initials, a name or channel, a letter and contexts requiring another case.
        if (RegExMatch(word, "^ч[ЕЁ]$") || RegExMatch(right, "i)^\h+гевар")
            || RegExMatch(left, "i)(?<!\p{L})(?:эрнесто|команданте|(?:теле)?канал(?:[аеу]|ом)?|букв(?:[аыуе]|ой)|"
                . "звук|имя|прозвище|псевдоним|аббревиатура|без|для|до|от|из|из[‐‑-]за|у|с|ради|вместо|кроме|"
                . "насч[её]т|по|о|об|к|ни|не|нет|нету)$"))
            return false
        if hasSuffix
            return !RegExMatch(right, "i)^\h+не\h+хватает(?!\p{L})")
        if (word == "ЧЕ" || (word == "Че" && RegExMatch(left, "[\p{L}\p{N}]$")))
            return false

        if RegExMatch(right, "^[?!]") || RegExMatch(left, "i)(?<!\p{L})(?:если|или|кто|про|за|вот|это|знаете|знаешь|похож[еаи]?\h+на)$")
            return true
        if RegExMatch(right, "^(?:[,.;…]|$)")
            return RegExMatch(left, "i)(?<!\p{L})(?:и|а|да|ну|ты|вы|мы|он|она|они|то|ещ[её]|знаю|есть|ч[её]рти|что,)$")
                || (left = "" && RegExMatch(right, "^,[^.!?…]*\?"))

        ; Require evidence for «что». A pronoun alone is ambiguous in «чё ты молчишь?».
        if RegExMatch(right, "i)^\h+(?:там|тут|здесь|ещ[её]|за|это|такое|дальше|потом|теперь|именно|вообще|"
            . "значит|был[оаи]?|будет|происходит|произошло|случилось|изменилось|творится|получается|получилось|"
            . "угодно|попало|нибудь|либо|да\h+как|ли|бы|б|же|"
            . "хорошего|нового|интересного|плохого|не\h+так|чаще|лучше|хуже|"
            . "в\h+итоге|(?:у|с|со)\h+(?:меня|тебя|нас|вас|него|не[её]|них|мной|тобой|нами|вами|ним|ней|ними))(?!\p{L})")
            return true
        static question := "i)^\h+(?:(?:я|ты|вы|мы|он|она|они|мне|тебе|ему|ей|нам|вам|им|там|тут|ещ[её]|тоже)\h+){0,2}"
            . "(?:(?:с|по)?дела\p{L}*|сказать|скаж\p{L}*|сказал[аи]?|хоч\p{L}*|хот(?:ел|им|ите|ят)\p{L}*|дума\p{L}*|"
            . "пь[еёю]\p{L}*|заметил[аи]?|нужно|надо|можно|нравится|понравилось|выбра\p{L}*|взять|добавить|"
            . "куп[ил]\p{L}*|смотр\p{L}*|да(?:ть|ли|дут)|взял[аи]?|вид(?:ишь|ите|ел[аи]?)|вижу|име\p{L}+\h+в\h+виду)(?!\p{L})"
        return RegExMatch(right, question) || this.HasReliableChtoClause(RTrim(left, ","), LTrim(right), "что")
            || RegExMatch(left, "i)(?<!\p{L})(?:помню|помнишь|помните|важно(?:\h+уже)?),?$")
    }

    static IsTranscriptShortAdjectivePryam(left, right) {
        ; «Он прям и честен», «честен и прям», but «он прям очень добрый».
        static feature := "(?:честен|откровенен|искренен|прост|строг|смел|резок|груб|справедлив|открыт|ровен|ясен|краток)"
        if RegExMatch(right, "i)^\h+(?:и|но|да|или)\h+(?:(?:очень|даже)\h+)?" feature "(?!\p{L})")
            || RegExMatch(left, "i)(?<!\p{L})" feature "\h+(?:и|но|да|или)$")
            return true
        if !RegExMatch(right, "i)^(?:$|[.,;:!?…]|\h+(?:со?\h+(?:мной|мною|нами|ним|ней|всеми|тобой|вами|людьми)|"
            . "в\h+(?:своих\h+)?(?:суждениях|ответах|высказываниях)|как\h+(?:стрела|струна))(?!\p{L}))")
            return false
        return RegExMatch(left, "i)(?<!\p{L})(?:он|я|ты|сам|человек|мужчина|был|будет|стал|остался|оказался|"
            . "будь|путь|отрезок|угол|ствол|нос|позвоночник|взгляд|характер)(?:\h+(?:всегда|очень|вполне|совсем|слишком|столь|так|не|был)){0,3}$")
    }

    static IsTranscriptInfinitive(word) {
        ; These nouns share the apparent past stem of unrelated verbs («сеть» / «села»).
        if !this.IsRussianCommonWordForm(word)
            || RegExMatch(word, "^(?:(?:под)?сеть|плеть|поветь|тать)$") || this.IsRussianCommonWordForm(word "те")
            return false
        base := RegExReplace(word, "ся$")
        if RegExMatch(base, "^(.+[аеёиоуыя])ть$", &verb)
            past := verb[1] "ла"
        else if RegExMatch(base, "^(.*)(?:идти|йти)$", &verb)
            past := verb[1] "шла"
        else if RegExMatch(base, "^(.*)(нести|вести|везти|мочь|стичь|беречь)$", &verb) {
            static forms := Map("нести", "несла", "вести", "вела", "везти", "везла",
                "мочь", "могла", "стичь", "стигла", "беречь", "берегла")
            past := verb[1] forms[verb[2]]
        } else
            return false
        ; Checking one past form alone would also admit «мать» via «мала».
        ending := base = word ? "" : "сь"
        stem := SubStr(past, 1, -1)
        return this.IsRussianCommonWordForm(past ending) && this.IsRussianCommonWordForm(stem "о" ending)
            && this.IsRussianCommonWordForm(stem "и" ending)
    }

    static NormalizeTranscriptVerbCase(text, context, previous := "") {
        ; A decoder can start a new chunk in the middle of a verb phrase.
        ; Use the previous cue only as left context, never as an edit target.
        static candidate := this.SkipQuotedTranscriptSpans()
            . "|(?<!\S)[А-ЯЁ][а-яё]+(?:ть|ти|чь)(?:ся)?(?=$|\h|[,;!?…]|\.(?![\p{L}\p{N}_]))"
        static governor := "i)(?:^|\h)(?:могу|можешь|может|можем|можете|могут|мог(?:ла|ли|ло)?|"
            . "можно|нужно|надо|нельзя|важно|необходимо|стоит|приходится|чтобы?|"
            . "должен|должн[аыо]|буд(?:у|ешь|ет|ем|ете|ут)|хоч(?:у|ешь|ет|ется)|хот(?:им|ите|ят|ел[аио]?|елось)|"
            . "прошу|попрошу|вынужден[аыо]?|собира(?:юсь|ешься|ется|емся|етесь|ются))"
            . "(?:\h+(?:бы|же|не|был[аио]?|мне|вам|нам|вас|это|его|её|ее|здесь|уже|сейчас|просто|ещё|еще|сильно)){0,3}$"
        static coordinated := "(?:^|\h)([а-яё]+(?:ть|ти|чь)(?:ся)?)(?:\h+[а-яё]+){0,3}\h+(?:и|или|либо)$"
        ; Include the left context when skipping quoted spans split across two cues.
        prefixLength := previous = "" ? 0 : StrLen(previous) + 1
        if prefixLength
            text := previous " " text
        offset := 1
        while RegExMatch(text, candidate, &match, offset) {
            offset := match.Pos + match.Len
            if (match.Pos <= prefixLength)
                continue
            before := RTrim(SubStr(text, 1, match.Pos - 1))
            if !RegExMatch(before, governor) && !(RegExMatch(before, coordinated, &first) && this.IsTranscriptInfinitive(first[1]))
                continue
            word := StrLower(match[0])
            if (IsObject(context) && context.HasOwnProp("hotstringCanonicalSet")
                && context.hotstringCanonicalSet.Has(this.NormalizeTranscriptStyleValue(word)))
                continue
            if this.IsTranscriptInfinitive(word)
                text := SubStr(text, 1, match.Pos - 1) word SubStr(text, offset)
        }
        return SubStr(text, prefixLength + 1)
    }

    static RemoveTranscriptBackchannels(text, rules) {
        ; Skip only the quoted span. Another reaction in this same cue may still be noise.
        q := Chr(34)
        quoted := this.SkipQuotedTranscriptSpans()
        ; Treat stretched «ну-у» as one pause. Keep «ну-ка» and fixed expressions intact.
        pattern := "i)" quoted "|(?<![\p{L}\p{N}_@#/\\‐‑-])(?<!\p{L}\.)"
            . "(?:ну\h+и\h+(?:что|ну)(?=[.?!…]|$)(*SKIP)(*F)"
            . "|(угу|ага|ну)(?:[‐‑-]\1)*(?:(?<=ну)(?:[‐‑-]?у)+)?(?![\p{L}\p{N}_@#/\\‐‑»”“" q "-]|\.\p{L}))"
        offset := 1
        while RegExMatch(text, pattern, &match, offset) {
            offset := match.Pos + match.Len
            key := StrLower(match[1])
            if !rules.Has(key)
                continue
            left := RTrim(SubStr(text, 1, match.Pos - 1))
            right := SubStr(text, offset)
            ; Preserve literal mentions, proper names and ironic disagreement.
            if RegExMatch(left, "i)(?<!\p{L})(?:слово|словом|частица|междометие|сказал[аи]?|ответил[аи]?|произн[её]с(?:ла|ли)?|имя|название|код|аббревиатура)$")
                || (key != "ну" && RegExMatch(right, "i)^,\h*(?:как\h+же|так\h+и)(?!\p{L})"))
                || (key = "ну" && (RegExMatch(right, "i)^\h+(?:его|е[её]|их|тебя|вас)(?=[.!?…]|$)")
                    || (RegExMatch(left, "i)(?<!\p{L})да$") && RegExMatch(right, "^[!?]"))))
                || (key = "ага" && (RegExMatch(right, "i)^\h+хан(?!\p{L})") || RegExMatch(left, "i)(?<!\p{L})(?:жаба|группа|компания|диагноз)$")))
                continue

            label := RegExMatch(left, "i)^(?:модератор|респондент|интервьюер|участник|speaker)\h*\d*:$")
            start := left = "" || label || RegExMatch(left, "[.!?…]$")
            tail := right = "" || RegExMatch(right, "^[.!?…]")
            comma := SubStr(left, -1) = ","
            rule := rules[key]
            if !rule.word && !(start && rule.commaStart && SubStr(right, 1, 1) = ",")
                && !(comma && (tail ? rule.commaEnd : rule.commaMid && SubStr(right, 1, 1) = ","))
                continue

            if start {
                right := RegExReplace(right, "^[,;:.!?…]*\h*(?:[–—]\h+)?", "")
                if label && right = ""
                    return ""
                right := this.CapitalizeTranscriptStart(right)
            } else if !tail {
                ; A pause between a subject and predicate or a preposition and object
                ; owns both commas. In a list or between clauses keep the first one.
                if comma && this.IsTranscriptPauseJoin(SubStr(left, 1, -1))
                    && !RegExMatch(left, "i)(?:^|[.!?…:]\h+)не,$")
                    && !RegExMatch(right, "i)^,?\h*(?:но|а|что|кто|если|когда|чтобы|как|то\h+есть)(?!\p{L})")
                    left := SubStr(left, 1, -1)
                if (key = "ну" && RegExMatch(left, "i)(?<!\p{L})(?:да|нет)$") && SubStr(right, 1, 1) = ",")
                    left .= ","
                right := RegExReplace(right, "^,?\h*", "")
            } else if comma
                left := SubStr(left, 1, -1)
            text := left (left != "" && right != "" && !RegExMatch(right, "^[.!?…]") ? " " : "") right
            offset := StrLen(left) + 1
        }
        return text
    }

    static IsTranscriptPauseJoin(text) {
        return RegExMatch(text, "i)(?<![\p{L}\p{N}_-])(?:я|ты|мы|вы|он|она|они|оно|это|что|чтобы|если|когда|в|на|к|за|из|для|про|без|с|по|от|под|о|не|очень)$")
    }

    static RemoveContextualTranscriptDiscourseMarkers(text) {
        if (text = "")
            return text

        ; A pronoun and its next predicate form one clause. Both pause commas belong to the interruption.
        subject := "(?<![\p{L}\p{N}_-])(я|мы|ты|вы|он|она|они|оно)"
        ; Remove a repeated hesitation around a spoken example, keeping the time expression.
        beforeExample := "i)^" subject "\h+вот,\h+(к\h+примеру|например)"
        timeExpression := "на\h+(?:(?:этих|прошлых)\h+выходных|(?:этой|прошлой)\h+неделе)"
        text := RegExReplace(text, beforeExample "(,?\h+(?:совсем\h+)?недавно)\h+вот\h+(?=" timeExpression
            . "(?![\p{L}\p{N}_-]))", "$1, $2$3 ")
        text := RegExReplace(text, beforeExample "(?=,|\h+(?!(?:сказать|из|для|по)(?![\p{L}\p{N}_-]))\p{L})", "$1, $2")
        ; Preserve the first demonstrative and standalone reactions such as «Вот так вот».
        demonstrative := "(?:здесь|тут|там|тогда|так|это|этот|эта|эти|такой|такая|такое|такие|таких|такого)"
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(вот\h+" demonstrative ")\h+вот(?=\h+\p{L})", "$1")

        regularVerbStem := "(?:дума|счита|понима|зна|дела|работа)"
        predicate := "(?:не\h+)?(?:" regularVerbStem "(?:ю|ешь|ет|ем|ете|ют|л[аио]?)"
            . "|вижу|вид(?:ишь|ит|им|ите|ят|ел[аио]?)|говор(?:ю|ишь|ит|им|ите|ят|ил[аио]?)|сказал[аио]?"
            . "|хоч(?:у|ешь|ет)|хот(?:им|ите|ят)|могу|мож(?:ешь|ет|ем|ете)|могут|мог[л]?[аио]?"
            . "|буд(?:у|ешь|ет|ем|ете|ут)|был[аио]?)"
        text := RegExReplace(text, "i)" subject ",\h*(?:вот|э+м+|м{2,}|это\h+самое),\h*(?=" predicate "(?![\p{L}\p{N}_-]))", "$1 ")

        ; In an explanatory clause the connector keeps its comma, including when a hesitation is removed.
        reporting := "(?:думаю|думает|считаю|считает|знаю|знает|понимаю|понимает|сказал[аи]?|кажется)"
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(" reporting "),\h*вот,\h*(?=что\h+\p{L})", "$1, ")

        ; A final comma-delimited "вот" after a clause can be removed with its comma.
        text := RegExReplace(text, "i)([\p{L}\p{N}])\h*,\h*вот\h*(?=[.…]+(?:\h|$))", "$1")
        if RegExMatch(text, "i)^вот,\h*(?:э+м+|м{2,}),\h+(?=\p{L})", &onset)
            text := this.CapitalizeTranscriptStart(SubStr(text, onset.Len(0) + 1))
        return this.CleanupTranscriptText(text)
    }

    static TranscriptFillerPatterns(phrases := "") {
        revision := ""
        useStoredPhrases := !IsObject(phrases)
        if useStoredPhrases {
            phrases := this.TranscriptFillerPhrases()
            revision := this.TranscriptFillerPhrasesRevision()
            if IsObject(this.transcriptFillerPatternsCache) && this.transcriptFillerPatternsCacheRevision = revision
                return this.CopyTranscriptFillerPatterns(this.transcriptFillerPatternsCache)
        }

        patterns := []
        for value in phrases {
            entry := this.TranscriptFillerEntry(value)
            if (!entry.commaMid && !entry.commaStart && !entry.commaEnd && !entry.word)
                continue

            pattern := this.TranscriptFillerPatternFromPhrase(entry.phrase)
            if (pattern = "")
                continue

            patterns.Push({
                pattern: pattern,
                key: this.TranscriptFillerPhraseKey(entry.phrase),
                commaMid: entry.commaMid,
                commaStart: entry.commaStart,
                commaEnd: entry.commaEnd,
                word: entry.word
            })
        }

        if (revision != "") {
            this.transcriptFillerPatternsCache := this.CopyTranscriptFillerPatterns(patterns)
            this.transcriptFillerPatternsCacheRevision := revision
        }
        return this.CopyTranscriptFillerPatterns(patterns)
    }

    static CopyTranscriptFillerPatterns(patterns) {
        copy := []
        if IsObject(patterns) {
            for item in patterns {
                if IsObject(item) && item.HasOwnProp("pattern") {
                    options := this.NormalizeTranscriptFillerOptions(item)
                    copy.Push({
                        pattern: item.pattern,
                        key: item.HasOwnProp("key") ? item.key : "",
                        commaMid: options.commaMid,
                        commaStart: options.commaStart,
                        commaEnd: options.commaEnd,
                        word: options.word
                    })
                } else if (item != "") {
                    defaults := this.DefaultTranscriptFillerOptions()
                    copy.Push({
                        pattern: item,
                        commaMid: defaults.commaMid,
                        commaStart: defaults.commaStart,
                        commaEnd: defaults.commaEnd,
                        word: defaults.word
                    })
                }
            }
        }
        return copy
    }

    static TranscriptFillerPatternFromPhrase(phrase) {
        if IsObject(phrase) && phrase.HasOwnProp("phrase")
            phrase := phrase.phrase
        phrase := this.NormalizeTranscriptFillerPhrase(phrase)
        ; A single acknowledgement has its own context-aware handler. Do not allow blanket removal.
        if (phrase = "угу" || phrase = "ага")
            return StrLower(phrase)
        if (phrase = "" || RegExMatch(phrase, "i)(?<![\p{L}\p{N}_])(?:да|нет|ага|угу|вот)(?![\p{L}\p{N}_])"))
            return ""

        key := this.TranscriptFillerPhraseKey(phrase)
        if (key = "э")
            return "э+(?:\h*[-‐‑‒–—]\h*э+)*"
        if (key = "эм")
            return "э[\s\-‐‑‒–—]*м+"
        if (key = "мм")
            return "м(?:[\s\-‐‑‒–—]*м)++"

        escaped := AppUtil.RegexEscape(phrase)
        return RegExReplace(escaped, "[\s\-‐‑‒–—]+", "[\s\-‐‑‒–—]+")
    }

    static DefaultTranscriptFillerOptions() {
        return {
            commaMid: true,
            commaStart: true,
            commaEnd: true,
            word: true
        }
    }

    static NormalizeTranscriptFillerOptions(value := "") {
        defaults := this.DefaultTranscriptFillerOptions()
        if !IsObject(value)
            return {
                commaMid: defaults.commaMid,
                commaStart: defaults.commaStart,
                commaEnd: defaults.commaEnd,
                word: defaults.word
            }

        hasMid := value.HasOwnProp("commaMid")
        hasStart := value.HasOwnProp("commaStart")
        hasEnd := value.HasOwnProp("commaEnd")
        hasEdge := value.HasOwnProp("commaEdge")
        hasLegacyComma := value.HasOwnProp("comma")

        if hasMid
            commaMid := !!value.commaMid
        else if (hasStart || hasEnd || hasEdge)
            commaMid := false
        else if hasLegacyComma
            commaMid := !!value.comma
        else
            commaMid := defaults.commaMid

        if (hasStart || hasEnd) {
            commaStart := hasStart ? !!value.commaStart : false
            commaEnd := hasEnd ? !!value.commaEnd : false
        } else if hasEdge {
            commaStart := !!value.commaEdge
            commaEnd := !!value.commaEdge
        } else if hasLegacyComma {
            commaStart := !!value.comma
            commaEnd := !!value.comma
        } else if hasMid {
            commaStart := false
            commaEnd := false
        } else {
            commaStart := defaults.commaStart
            commaEnd := defaults.commaEnd
        }

        return {
            commaMid: commaMid,
            commaStart: commaStart,
            commaEnd: commaEnd,
            word: value.HasOwnProp("word") ? !!value.word : defaults.word
        }
    }

    static TranscriptFillerOptionsFromFlags(flags, explicit := false) {
        flags := StrLower(Trim(flags))
        if (flags = "" && !explicit)
            return this.DefaultTranscriptFillerOptions()

        ; Legacy: c = mid+start+end; e = start+end. New: m, s, t, w.
        legacyComma := this.TranscriptFillerHasFlag(flags, "c")
        legacyEdge := this.TranscriptFillerHasFlag(flags, "e")
        return {
            commaMid: this.TranscriptFillerHasFlag(flags, "m") || legacyComma,
            commaStart: this.TranscriptFillerHasFlag(flags, "s") || legacyEdge || legacyComma,
            commaEnd: this.TranscriptFillerHasFlag(flags, "t") || legacyEdge || legacyComma,
            word: this.TranscriptFillerHasFlag(flags, "w")
        }
    }

    static TranscriptFillerHasFlag(flags, flag) {
        for part in StrSplit(flags, ",") {
            if (Trim(part) = flag)
                return true
        }
        return false
    }

    static TranscriptFillerFlags(entry) {
        entry := this.TranscriptFillerEntry(entry)
        flags := []
        if entry.commaMid
            flags.Push("m")
        if entry.commaStart
            flags.Push("s")
        if entry.commaEnd
            flags.Push("t")
        if entry.word
            flags.Push("w")
        return this.JoinText(flags, ",")
    }

    static TranscriptFillerModeLabel(entry) {
        entry := this.TranscriptFillerEntry(entry)
        parts := []
        if entry.commaMid
            parts.Push("запятые")
        if entry.commaStart
            parts.Push("начало")
        if entry.commaEnd
            parts.Push("конец")
        if entry.word
            parts.Push("слово")
        if (parts.Length = 0)
            return "не удалять"
        if (parts.Length = 4)
            return "все варианты"
        if (entry.commaMid && entry.commaStart && entry.commaEnd && !entry.word)
            return "вводные (запятые / края)"
        if (entry.commaMid && !entry.commaStart && !entry.commaEnd && !entry.word)
            return "вводные в запятых"
        if (!entry.commaMid && entry.commaStart && entry.commaEnd && !entry.word)
            return "вводные на краях"
        if (!entry.commaMid && entry.commaStart && !entry.commaEnd && !entry.word)
            return "вводные в начале"
        if (!entry.commaMid && !entry.commaStart && entry.commaEnd && !entry.word)
            return "вводные в конце"
        if (entry.word && parts.Length = 1)
            return "чистое слово"
        return this.JoinText(parts, " + ")
    }

    static TranscriptFillerEntry(phraseOrEntry := "", options := "") {
        phrase := phraseOrEntry
        if IsObject(phraseOrEntry) {
            phrase := phraseOrEntry.HasOwnProp("phrase") ? phraseOrEntry.phrase : ""
            if (options = "")
                options := phraseOrEntry
        }

        options := this.NormalizeTranscriptFillerOptions(options)
        return {
            phrase: this.NormalizeTranscriptFillerPhrase(phrase),
            commaMid: options.commaMid,
            commaStart: options.commaStart,
            commaEnd: options.commaEnd,
            commaEdge: options.commaStart || options.commaEnd,
            comma: options.commaMid || options.commaStart || options.commaEnd,
            word: options.word
        }
    }

    static DefaultTranscriptFillerPhrases() {
        return [
            "собственно говоря",
            "условно говоря",
            "грубо говоря",
            "в общем-то",
            "скажем так",
            "так сказать",
            "как бы",
            "короче",
            this.TranscriptFillerEntry("типа", { word: false }),
            "м-м",
            "эм",
            "э",
            "ага",
            "угу",
            "ну"
        ]
    }

    static UnsafeTranscriptFillerPhrases() {
        return [
            "на самом деле",
            "в принципе",
            "то есть",
            "понимаете",
            "понимаешь",
            "слушайте",
            "слушай",
            "собственно",
            "получается",
            "соответственно",
            "допустим",
            "значит",
            "знаете",
            "знаешь",
            "просто",
            "условно",
            "там",
            "вот",
            "скажем",
            "наверное",
            "не знаю"
        ]
    }

    static TranscriptFillerPhrases(buildIfMissing := true) {
        if buildIfMissing
            this.EnsureTranscriptFillerPhrasesFile()

        path := this.TranscriptFillerPhrasesPath()
        if !FileExist(path)
            return this.CopyTranscriptFillerEntries(this.DefaultTranscriptFillerPhrases())

        revision := this.TranscriptFillerPhrasesRevision(false)
        if IsObject(this.transcriptFillerPhrasesCache) && this.transcriptFillerPhrasesCacheRevision = revision
            return this.CopyTranscriptFillerEntries(this.transcriptFillerPhrasesCache)

        entries := []
        seen := Map()
        try content := FileRead(path, "UTF-8")
        catch
            return this.CopyTranscriptFillerEntries(this.DefaultTranscriptFillerPhrases())

        for rawLine in StrSplit(content, "`n", "`r") {
            entry := this.ParseTranscriptFillerLine(rawLine)
            if !IsObject(entry)
                continue

            key := this.TranscriptFillerPhraseKey(entry)
            if (key = "" || seen.Has(key))
                continue

            seen[key] := true
            entries.Push(entry)
        }

        this.transcriptFillerPhrasesCache := this.CopyTranscriptFillerEntries(this.SortTranscriptFillerEntries(entries))
        this.transcriptFillerPhrasesCacheRevision := revision
        return this.CopyTranscriptFillerEntries(this.transcriptFillerPhrasesCache)
    }

    static ParseTranscriptFillerLine(rawLine) {
        line := StrReplace(rawLine, Chr(0xFEFF))
        trimmed := Trim(line)
        if (trimmed = "" || SubStr(trimmed, 1, 1) = ";")
            return ""

        phrasePart := line
        explicitFlags := false
        flags := ""
        if RegExMatch(line, "\t\[([A-Za-z,]*)\]\s*$", &flagMatch) {
            explicitFlags := true
            flags := flagMatch[1]
            phrasePart := SubStr(line, 1, flagMatch.Pos(0) - 1)
        }

        phrase := this.NormalizeTranscriptFillerPhrase(phrasePart)
        if (phrase = "")
            return ""

        return this.TranscriptFillerEntry(phrase, this.TranscriptFillerOptionsFromFlags(flags, explicitFlags))
    }

    static TranscriptFillerSummary(buildIfMissing := true) {
        entries := this.TranscriptFillerPhrases(buildIfMissing)
        count := entries.Length
        preview := count = 0 ? "Список пуст." : count " " this.RussianCountWord(count, "автозамена", "автозамены", "автозамен")

        return {
            count: count,
            preview: preview,
            entries: entries
        }
    }

    static AddTranscriptFillerPhrase(encodedPhrase, encodedFlags := "m,s,t,w") {
        phrase := this.NormalizeTranscriptFillerPhrase(HotstringEditor.UrlDecode(encodedPhrase))
        if (phrase = "")
            return this.TranscriptFillerResult(false, "Введите фразу для очистки.")

        flags := HotstringEditor.UrlDecode(encodedFlags)
        entry := this.TranscriptFillerEntry(phrase, this.TranscriptFillerOptionsFromFlags(flags, true))
        phrases := this.TranscriptFillerPhrases()
        key := this.TranscriptFillerPhraseKey(entry)
        for current in phrases {
            if (this.TranscriptFillerPhraseKey(current) = key)
                return this.TranscriptFillerResult(true, "Такая фраза уже есть в списке.")
        }

        phrases.Push(entry)
        return this.SaveTranscriptFillerPhrases(phrases, "Фраза добавлена.", true)
    }

    static UpdateTranscriptFillerPhrase(encodedOldPhrase, encodedNewPhrase, encodedFlags := "m,s,t,w") {
        oldKey := this.TranscriptFillerPhraseKey(HotstringEditor.UrlDecode(encodedOldPhrase))
        newPhrase := this.NormalizeTranscriptFillerPhrase(HotstringEditor.UrlDecode(encodedNewPhrase))
        if (oldKey = "")
            return this.TranscriptFillerResult(false, "Не удалось определить изменяемую фразу.")
        if (newPhrase = "")
            return this.TranscriptFillerResult(false, "Введите новое значение фразы.")

        flags := HotstringEditor.UrlDecode(encodedFlags)
        newEntry := this.TranscriptFillerEntry(newPhrase, this.TranscriptFillerOptionsFromFlags(flags, true))
        newKey := this.TranscriptFillerPhraseKey(newEntry)
        phrases := this.TranscriptFillerPhrases()
        found := false
        updated := []
        for current in phrases {
            currentKey := this.TranscriptFillerPhraseKey(current)
            if (currentKey = oldKey) {
                found := true
                updated.Push(newEntry)
                continue
            }
            if (currentKey = newKey)
                return this.TranscriptFillerResult(false, "Такая фраза уже есть в списке.")
            updated.Push(current)
        }

        if !found
            return this.TranscriptFillerResult(false, "Фраза уже удалена или изменена.")

        return this.SaveTranscriptFillerPhrases(updated, "Фраза изменена.")
    }

    static DeleteTranscriptFillerPhrase(encodedPhrase) {
        key := this.TranscriptFillerPhraseKey(HotstringEditor.UrlDecode(encodedPhrase))
        if (key = "")
            return this.TranscriptFillerResult(false, "Не удалось определить удаляемую фразу.")

        phrases := this.TranscriptFillerPhrases()
        updated := []
        removed := false
        for current in phrases {
            if (this.TranscriptFillerPhraseKey(current) = key) {
                removed := true
                continue
            }
            updated.Push(current)
        }

        if !removed
            return this.TranscriptFillerResult(false, "Фраза уже удалена.")

        return this.SaveTranscriptFillerPhrases(updated, "Фраза удалена.", false, false)
    }

    static ResetTranscriptFillerPhrases() {
        return this.SaveTranscriptFillerPhrases(this.DefaultTranscriptFillerPhrases(), "Список мусорных фраз сброшен.")
    }

    static SaveTranscriptFillerPhrases(phrases, message, clearForm := false, includeEntries := true) {
        try {
            written := this.WriteTranscriptFillerPhrases(phrases)
            count := IsObject(written) ? written.Length : 0
            result := {
                ok: true,
                message: message,
                transcriptFillerCount: count,
                transcriptFillerPreview: count = 0
                    ? "Список пуст."
                    : count " " this.RussianCountWord(count, "автозамена", "автозамены", "автозамен")
            }
            if includeEntries
                result.transcriptFillerEntries := written
            if clearForm
                result.transcriptFillerClearForm := true
            return result
        } catch as err {
            return this.TranscriptFillerResult(false, "Не удалось сохранить список: " err.Message)
        }
    }

    static TranscriptFillerResult(ok, message, includeEntries := true) {
        summary := this.TranscriptFillerSummary()
        result := {
            ok: ok,
            message: message,
            transcriptFillerCount: summary.count,
            transcriptFillerPreview: summary.preview
        }
        if includeEntries
            result.transcriptFillerEntries := summary.entries
        return result
    }

    static NormalizeTranscriptFillerPhrase(value) {
        if IsObject(value) && value.HasOwnProp("phrase")
            value := value.phrase
        value := Trim(value)
        value := RegExReplace(value, "^[\s,.;:!?…]+|[\s,.;:!?…]+$", "")
        value := RegExReplace(value, "\s+", " ")
        return Trim(value)
    }

    static TranscriptFillerPhraseKey(value) {
        value := StrLower(this.NormalizeTranscriptFillerPhrase(value))
        value := StrReplace(value, "ё", "е")
        return RegExReplace(value, "[\s\-‐‑‒–—]+", "")
    }

    static EnsureTranscriptFillerPhrasesFile() {
        DirCreate(AppPaths.UserDataDir())
        path := this.TranscriptFillerPhrasesPath()
        if !FileExist(path) {
            this.WriteTranscriptFillerPhrases(this.DefaultTranscriptFillerPhrases())
            this.MarkTranscriptFillerMigration("safe_fillers_20260729")
            this.MarkTranscriptFillerMigration("pryam_particle_v1")
            this.MarkTranscriptFillerMigration("starter_fillers_v1")
            return path
        }

        this.EnsureTranscriptFillerUnsafePhraseMigration("safe_fillers_20260729")
        this.RetireDefaultTranscriptParticle(path)
        this.UpdateDefaultTranscriptFillers()
        return path
    }

    static RetireDefaultTranscriptParticle(path) {
        migrationId := "pryam_particle_v1"
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptFillerMigration." migrationId, "0") = "1")
            return

        ; Only the former bundled line. Preserve explicit flags, comments and user phrases.
        content := FileRead(path, "UTF-8")
        updated := RegExReplace(content, "m)^прям(?:\r?\n|\z)", "", &removed)
        if removed {
            if !AppUtil.WriteTextAtomic(path, updated)
                throw Error("Не удалось обновить список мусорных фраз.")
            this.transcriptFillerPhrasesCache := ""
            this.transcriptFillerPatternsCache := ""
        }
        this.MarkTranscriptFillerMigration(migrationId)
    }

    static UpdateDefaultTranscriptFillers() {
        migrationId := "starter_fillers_v1"
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptFillerMigration." migrationId, "0") = "1")
            return

        defaults := this.DefaultTranscriptFillerPhrases()
        previousDefaults := Map()
        for value in defaults {
            entry := this.TranscriptFillerEntry(value)
            if (entry.phrase != "ага" && entry.phrase != "угу")
                previousDefaults[this.TranscriptFillerPhraseKey(entry.phrase)] := true
        }
        current := this.TranscriptFillerPhrases(false)
        if (current.Length = previousDefaults.Count) {
            flags := this.TranscriptFillerFlags(this.TranscriptFillerEntry("типа"))
            for entry in current {
                if !previousDefaults.Has(this.TranscriptFillerPhraseKey(entry.phrase)) || this.TranscriptFillerFlags(entry) != flags {
                    this.MarkTranscriptFillerMigration(migrationId)
                    return
                }
            }
            this.WriteTranscriptFillerPhrases(defaults)
        }
        this.MarkTranscriptFillerMigration(migrationId)
    }

    static EnsureTranscriptFillerUnsafePhraseMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptFillerMigration." migrationId, "0") = "1")
            return false

        unsafeKeys := Map()
        for phrase in this.UnsafeTranscriptFillerPhrases() {
            key := this.TranscriptFillerPhraseKey(phrase)
            if (key != "")
                unsafeKeys[key] := true
        }

        current := this.TranscriptFillerPhrases(false)
        kept := []
        seen := Map()
        removed := 0
        for entry in current {
            key := this.TranscriptFillerPhraseKey(entry)
            if unsafeKeys.Has(key) {
                removed += 1
                continue
            }
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            kept.Push(this.TranscriptFillerEntry(entry))
        }

        if (removed > 0 || kept.Length != current.Length)
            this.WriteTranscriptFillerPhrases(kept)

        this.MarkTranscriptFillerMigration(migrationId)
        return true
    }

    static MarkTranscriptFillerMigration(migrationId) {
        IniWrite("1", this.SettingsPath(), this.settingsSection, "transcriptFillerMigration." migrationId)
    }

    static SortTranscriptFillerEntries(entries) {
        if !IsObject(entries) || entries.Length < 2
            return IsObject(entries) ? entries : []

        n := entries.Length
        loop n - 1 {
            i := A_Index
            j := i + 1
            while (j <= n) {
                left := this.NormalizeTranscriptFillerPhrase(entries[j])
                right := this.NormalizeTranscriptFillerPhrase(entries[i])
                if (StrCompare(left, right, "Locale") < 0) {
                    temp := entries[i]
                    entries[i] := entries[j]
                    entries[j] := temp
                }
                j += 1
            }
        }
        return entries
    }

    static CopyTranscriptFillerEntries(entries) {
        copy := []
        if IsObject(entries) {
            for entry in entries
                copy.Push(this.TranscriptFillerEntry(entry))
        }
        return copy
    }

    static WriteTranscriptFillerPhrases(phrases) {
        text := ""
        normalized := []
        seen := Map()
        for value in phrases {
            entry := this.TranscriptFillerEntry(value)
            key := this.TranscriptFillerPhraseKey(entry)
            if (entry.phrase = "" || key = "" || seen.Has(key))
                continue

            seen[key] := true
            normalized.Push(entry)
        }
        normalized := this.SortTranscriptFillerEntries(normalized)
        for entry in normalized {
            flags := this.TranscriptFillerFlags(entry)
            if (entry.commaMid && entry.commaStart && entry.commaEnd && entry.word)
                text .= entry.phrase "`r`n"
            else
                text .= entry.phrase "`t[" flags "]`r`n"
        }

        if !AppUtil.WriteTextAtomic(this.TranscriptFillerPhrasesPath(), text)
            throw Error("Не удалось записать файл.")
        this.transcriptFillerPhrasesCache := this.CopyTranscriptFillerEntries(normalized)
        this.transcriptFillerPhrasesCacheRevision := this.TranscriptFillerPhrasesRevision(false)
        this.transcriptFillerPatternsCache := ""
        this.transcriptFillerPatternsCacheRevision := ""
        return normalized
    }

    static TranscriptFillerPhrasesRevision(buildIfMissing := true) {
        if buildIfMissing
            this.EnsureTranscriptFillerPhrasesFile()

        path := this.TranscriptFillerPhrasesPath()
        if !FileExist(path)
            return "missing"

        try return FileGetTime(path, "M")
        return "unreadable"
    }

    static CopyTextArray(values) {
        copy := []
        if IsObject(values) {
            for value in values
                copy.Push(value)
        }
        return copy
    }

    static TranscriptFillerPhrasesPath() {
        return AppPaths.UserDataFile("transcript_filler_phrases.txt")
    }

    static ReplaceInActiveSubtitle(find, replacement, saveAsAutocorrect := true, flags := "i,w,p", selectedForms := "", topics := unset) {
        job := this.ActiveJob()
        if !IsObject(job)
            return { ok: false, kind: "info", count: 0, message: "Нет активной расшифровки." }

        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "")
            return { ok: false, kind: "info", count: 0, message: "У активной записи пока нет готовых субтитров." }

        SplitPath(subtitlePath, , , &subtitleExt)
        if (StrLower(subtitleExt) != "srt")
            return { ok: false, kind: "error", count: 0, message: "Замена доступна только для SRT-файлов." }

        flags := Trim(flags) != "" ? flags : "i,w,p"
        pairs := this.ParseSelectedTranscriptAutocorrectForms(find, replacement, selectedForms, flags)
        if (pairs.Length = 0)
            return { ok: false, kind: "info", count: 0, message: "Введите слово или фразу для поиска." }

        rules := []
        for pair in pairs {
            entry := this.TranscriptAutocorrectEntry(
                pair.find,
                pair.replacement,
                this.TranscriptAutocorrectOptionsFromFlags(flags)
            )
            pattern := this.TranscriptAutocorrectPatternFromEntry(entry)
            if (pattern = "")
                continue
            rule := {
                source: entry.source,
                replacement: entry.replacement,
                pattern: pattern,
                matchCase: entry.matchCase,
                wholeWord: entry.wholeWord,
                regex: entry.regex,
                preserveCase: entry.preserveCase
            }
            validation := this.ValidateTranscriptAutocorrectRule(rule)
            if !validation.ok
                return { ok: false, kind: "error", count: 0, message: validation.message }
            rules.Push(rule)
        }
        if (rules.Length = 0)
            return { ok: false, kind: "info", count: 0, message: "Введите слово или фразу для поиска." }

        try {
            original := FileRead(subtitlePath, "UTF-8")
            updated := original
            replacementCount := 0
            for rule in rules {
                passCount := 0
                updated := this.ReplaceTranscriptTextPreservingLayout(updated, rule, &passCount)
                replacementCount += passCount
            }
            if (replacementCount = 0 && !saveAsAutocorrect)
                return { ok: false, kind: "info", count: 0, message: "Совпадений не найдено." }

            warnings := []
            backupPath := ""
            if (replacementCount > 0) {
                backupPath := this.UniqueBackupPath(subtitlePath, "before-replace")
                FileCopy(subtitlePath, backupPath, false)
                if !this.WriteTextAtomic(subtitlePath, updated)
                    return { ok: false, kind: "error", count: 0, message: "Не удалось сохранить изменения в SRT-файле." }

                ; Kick VS Code reload immediately so the ghost can recompute while sidecars/VLC sync.
                if !this.WriteVSCodeSubtitleReloadRequest(subtitlePath, updated)
                    warnings.Push("Не удалось сразу обновить подсказки TypeMate в VS Code.")
                else {
                    try VscodeIpc.RequestEditorCommand("typemate.processSubtitleReload")
                    catch {
                        ; Polling watcher remains as a fallback.
                    }
                }

                try this.SyncSubtitleSidecars(job, subtitlePath)
                catch
                    warnings.Push("Не удалось обновить копии субтитров.")

                this.PublishState()
                try AppController.ScheduleActiveSubtitleLoad(true)
                catch
                    warnings.Push("Не удалось обновить субтитры в VLC.")
            }

            autocorrectSaved := false
            retroactive := { files: 0, replacements: 0 }
            if saveAsAutocorrect {
                formPairs := []
                for rule in rules
                    formPairs.Push({ find: rule.source, replacement: rule.replacement })
                if IsSet(topics)
                    autocorrectResult := this.UpsertTranscriptAutocorrectFormGroup(formPairs, flags, replacement, topics)
                else
                    autocorrectResult := this.UpsertTranscriptAutocorrectFormGroup(formPairs, flags, replacement)
                if !IsObject(autocorrectResult) || !autocorrectResult.ok
                    warnings.Push(IsObject(autocorrectResult) ? autocorrectResult.message : "Не удалось сохранить автоправку.")
                else {
                    autocorrectSaved := true
                    readyEntries := []
                    readyTopics := IsSet(topics) ? this.NormalizeTranscriptAutocorrectTopics(topics) : []
                    for rule in rules {
                        readyEntry := this.TranscriptAutocorrectEntry(rule.source, rule.replacement,
                            this.TranscriptAutocorrectOptionsFromFlags(flags))
                        readyEntry.topics := this.CopyTranscriptAutocorrectTopics(readyTopics)
                        readyEntries.Push(readyEntry)
                    }
                    excludedJobId := IsObject(job) && job.HasOwnProp("id") ? job.id : ""
                    retroactive := this.ApplyTranscriptAutocorrectEntriesToReadyJobs(
                        readyEntries, excludedJobId, false)
                    try SetTimer(() => DashboardBridge.PostTranscriptAutocorrectRefresh(), -50)
                }
            }

            if (replacementCount = 0) {
                if !autocorrectSaved {
                    message := warnings.Length > 0
                        ? this.JoinText(warnings, " ")
                        : "Не удалось добавить варианты в автозамены."
                    return { ok: false, kind: "error", count: 0, message: message }
                }

                message := "Варианты добавлены в автозамены для будущих расшифровок."
                if (retroactive.files > 0)
                    message .= " В готовых записях: " retroactive.replacements " замен в " retroactive.files " файлах."
                else
                    message .= " В готовых расшифровках совпадений пока не найдено."
                if (warnings.Length > 0)
                    message .= " " this.JoinText(warnings, " ")
                return {
                    ok: true,
                    kind: warnings.Length > 0 ? "info" : "success",
                    count: 0,
                    message: message
                }
            }

            message := "Заменено: " replacementCount ". Резервная копия: " this.FileName(backupPath) "."
            if autocorrectSaved {
                message .= " Автоправка сохранена для будущих расшифровок."
                if (retroactive.files > 0)
                    message .= " В готовых записях: " retroactive.replacements " замен в " retroactive.files " файлах."
            }
            if (warnings.Length > 0)
                message .= " " this.JoinText(warnings, " ")
            return {
                ok: true,
                kind: warnings.Length > 0 ? "info" : "success",
                count: replacementCount,
                backupPath: backupPath,
                message: message
            }
        } catch as err {
            return { ok: false, kind: "error", count: 0, message: "Не удалось заменить текст: " err.Message }
        }
    }

    static ReplaceTranscriptTextPreservingLayout(text, rule, &replacementCount) {
        replacementCount := 0
        pattern := this.TranscriptAutocorrectSearchPattern(rule)
        if (pattern = "")
            return text

        result := ""
        offset := 1
        while RegExMatch(text, pattern, &match, offset) {
            targetStart := match.Pos(2)
            targetLength := match.Len(2)
            if (targetLength <= 0) {
                offset := Max(offset + 1, targetStart + 1)
                continue
            }

            matchStart := match.Pos(0)
            matchEnd := matchStart + match.Len(0)
            replacement := this.TranscriptAutocorrectReplacementForMatch(match[2], rule.replacement, rule, match)
            if (replacement = match[2] || this.TextAlreadyHasAutocorrectReplacement(text, targetStart, targetLength, replacement)) {
                result .= SubStr(text, offset, matchEnd - offset)
                offset := matchEnd
                continue
            }

            before := SubStr(text, offset, matchStart - offset)
            if (replacement = "" && this.ShouldDropBoundaryBeforeEmptyAutocorrect(before))
                before := SubStr(before, 1, StrLen(before) - 1)
            result .= before replacement
            replacementCount += 1
            offset := matchEnd
        }

        return result SubStr(text, offset)
    }

    static TextAlreadyHasAutocorrectReplacement(text, matchStart, matchLength, replacement) {
        if (replacement = "" || matchStart < 1 || matchLength < 1)
            return false
        if (SubStr(text, matchStart, matchLength) = replacement)
            return true

        replLen := StrLen(replacement)
        if (replLen <= matchLength)
            return false

        maxDelta := replLen - matchLength
        delta := 0
        while (delta <= maxDelta) {
            candStart := matchStart - delta
            if (candStart >= 1 && SubStr(text, candStart, replLen) = replacement) {
                before := candStart > 1 ? SubStr(text, candStart - 1, 1) : ""
                after := SubStr(text, candStart + replLen, 1)
                first := SubStr(replacement, 1, 1)
                last := SubStr(replacement, -1)
                if (before != "" && before = first && this.IsTranscriptQuoteChar(first))
                    return false
                if (after != "" && after = last && this.IsTranscriptQuoteChar(last))
                    return false
                return true
            }
            delta += 1
        }
        return false
    }

    static IsTranscriptQuoteChar(value) {
        static quotes := '"«»„“”‚‘’‹›'
        return value != "" && InStr(quotes, value)
    }

    static ShouldDropBoundaryBeforeEmptyAutocorrect(before) {
        if (before = "")
            return false
        return RegExMatch(SubStr(before, -1), "^[-‐‑‒–—]$")
    }

    static WriteVSCodeSubtitleReloadRequest(subtitlePath, content) {
        id := A_NowUTC "-" A_TickCount "-" Random(100000, 999999)
        requestedAt := (DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000) + A_MSec
        json := "{"
        json .= '"version":1,'
        json .= '"id":"' this.JsonEscape(id) '",'
        json .= '"path":"' this.JsonEscape(subtitlePath) '",'
        json .= '"content":"' this.JsonEscape(content) '",'
        json .= '"requestedAt":' requestedAt
        json .= "}"
        return this.WriteTextAtomic(this.VSCodeSubtitleReloadRequestPath(), json, "UTF-8")
    }

    static VSCodeSubtitleReloadRequestPath() {
        return AppPaths.UserDataFile("vscode-subtitle-reload-request.json")
    }

    static ApplyTranscriptAutocorrect(text) {
        return this.ApplyTranscriptAutocorrectRules(text, this.TranscriptAutocorrectRules())
    }

    static IndexTranscriptAutocorrectRules(rules) {
        index := { words: Map(), other: [] }
        for position, rule in rules {
            if !IsObject(rule)
                continue
            key := rule.HasOwnProp("wordKey") ? rule.wordKey : ""
            if (key = "") {
                index.other.Push(position)
                continue
            }
            if !index.words.Has(key)
                index.words[key] := []
            index.words[key].Push(position)
        }
        return index
    }

    static TranscriptAutocorrectRulePositions(text, index, after := 0) {
        positions := ""
        for position in index.other {
            if (position > after)
                positions .= position "`n"
        }
        if index.words.Count {
            seen := Map()
            normalized := StrReplace(StrLower(text), "ё", "е")
            for word in StrSplit(RegExReplace(normalized, "[^\p{L}\p{N}_]+", "`t"), "`t") {
                if seen.Has(word) || !index.words.Has(word)
                    continue
                seen[word] := true
                for position in index.words[word] {
                    if (position > after)
                        positions .= position "`n"
                }
            }
        }
        return positions = "" ? [] : StrSplit(Sort(RTrim(positions, "`n"), "N"), "`n")
    }

    static ApplyTranscriptAutocorrectRules(text, rules, searchIndex := "") {
        text := this.CleanupTranscriptText(text)
        if !IsObject(rules) || rules.Length = 0
            return text

        if !IsObject(searchIndex)
            searchIndex := this.IndexTranscriptAutocorrectRules(rules)
        positions := this.TranscriptAutocorrectRulePositions(text, searchIndex)
        next := 1
        changedAtStart := false
        while (next <= positions.Length) {
            position := Integer(positions[next++])
            rule := rules[position]
            pattern := this.TranscriptAutocorrectSearchPattern(rule)
            if (pattern = "")
                continue

            result := ""
            offset := 1
            changed := false
            try {
                while RegExMatch(text, pattern, &match, offset) {
                    targetStart := match.Pos(2)
                    targetLength := match.Len(2)
                    if (targetLength <= 0) {
                        offset := Max(offset + 1, targetStart + 1)
                        continue
                    }

                    matchStart := match.Pos(0)
                    matchEnd := matchStart + match.Len(0)
                    before := SubStr(text, offset, matchStart - offset)
                    replacement := this.TranscriptAutocorrectReplacementForMatch(match[2], rule.replacement, rule,
                        match)
                    wholeWord := !rule.HasOwnProp("wholeWord") || rule.wholeWord
                    if (replacement = "" && wholeWord && this.ShouldDropBoundaryBeforeEmptyAutocorrect(before))
                        before := SubStr(before, 1, StrLen(before) - 1)
                    result .= before replacement
                    if (targetStart = 1)
                        changedAtStart := true
                    changed := true
                    offset := matchEnd
                }
            } catch {
                continue
            }
            if changed {
                text := this.CleanupTranscriptText(result SubStr(text, offset))
                ; A substitution can make a later rule applicable to this cue.
                positions := this.TranscriptAutocorrectRulePositions(text, searchIndex, position)
                next := 1
            }
        }

        return changedAtStart ? this.CapitalizeTranscriptStart(text) : text
    }

    static TranscriptAutocorrectSearchPattern(rule) {
        if !IsObject(rule) || !rule.HasOwnProp("pattern") || rule.pattern = ""
            return ""

        ; Use Unicode lookaround boundaries. Consuming (^|[^А-Яа-я…]) groups fail to find
        ; later matches on large SRT files (PCRE stops after a couple of hits).
        options := rule.HasOwnProp("matchCase") && rule.matchCase ? "(*UCP)" : "i)(*UCP)"
        wholeWord := !rule.HasOwnProp("wholeWord") || rule.wholeWord
        if wholeWord
            return options "(?:^|(?<=[^\p{L}\p{N}_]))()(" rule.pattern ")(?![\p{L}\p{N}_])"

        return options "()(" rule.pattern ")"
    }

    static TranscriptAutocorrectReplacementForMatch(source, replacement, rule, match) {
        replacement := rule.HasOwnProp("regex") && rule.regex
            ? this.ExpandTranscriptAutocorrectRegexReplacement(replacement, match, 2)
            : replacement

        if (replacement = "")
            return ""

        preserveCase := !rule.HasOwnProp("preserveCase") || rule.preserveCase
        return preserveCase ? this.MatchWordCase(source, replacement) : replacement
    }

    static ExpandTranscriptAutocorrectRegexReplacement(replacement, match, userGroupOffset := 0) {
        result := ""
        offset := 1
        while RegExMatch(replacement, "\$(\$|[0-9]+)", &token, offset) {
            result .= SubStr(replacement, offset, token.Pos(0) - offset)
            if (token[1] = "$") {
                result .= "$"
            } else {
                groupIndex := Integer(token[1])
                try result .= groupIndex = 0 ? match[2] : match[groupIndex + userGroupOffset]
            }
            offset := token.Pos(0) + token.Len(0)
        }
        return result SubStr(replacement, offset)
    }

    static TranscriptAutocorrectRules() {
        this.EnsureTranscriptAutocorrectRulesFile()
        revision := this.TranscriptAutocorrectRulesRevision(false)
        if IsObject(this.transcriptAutocorrectRulesCache) && this.transcriptAutocorrectRulesCacheRevision = revision
            return this.CopyAutocorrectRules(this.transcriptAutocorrectRulesCache)

        rules := this.TranscriptAutocorrectRulesFromEntries(this.TranscriptAutocorrectEntries(false))
        this.transcriptAutocorrectRulesCache := this.CopyAutocorrectRules(rules)
        this.transcriptAutocorrectRulesCacheRevision := revision
        return this.CopyAutocorrectRules(rules)
    }

    static TranscriptAutocorrectRulesForTopic(topic := "") {
        return this.FilterTranscriptAutocorrectRulesForTopic(this.TranscriptAutocorrectRules(), topic)
    }

    static FilterTranscriptAutocorrectRulesForTopic(rules, topic := "") {
        filtered := []
        if !IsObject(rules)
            return filtered
        for rule in rules {
            if this.TranscriptAutocorrectAppliesToTopic(rule, topic)
                filtered.Push(rule)
        }
        return filtered
    }

    static TranscriptAutocorrectAppliesToTopic(entryOrRule, topic := "") {
        topics := IsObject(entryOrRule) && entryOrRule.HasOwnProp("topics")
            ? entryOrRule.topics
            : []
        topics := this.NormalizeTranscriptAutocorrectTopics(topics)
        if (topics.Length = 0)
            return true

        topicKey := this.PromptMatchKey(topic)
        if (topicKey = "")
            return false

        for allowed in topics {
            allowedKey := this.PromptMatchKey(allowed)
            if (allowedKey = "")
                continue
            compactAllowed := StrReplace(allowedKey, " ", "")
            compactTopic := StrReplace(topicKey, " ", "")
            if (allowedKey = topicKey || InStr(topicKey, allowedKey) || InStr(allowedKey, topicKey))
                return true
            if (compactAllowed != "" && (compactAllowed = compactTopic
                || InStr(compactTopic, compactAllowed) || InStr(compactAllowed, compactTopic)))
                return true
        }
        return false
    }

    static NormalizeTranscriptAutocorrectTopics(value) {
        topics := []
        seen := Map()
        rawItems := []
        if IsObject(value) {
            for item in value
                rawItems.Push(item)
        } else {
            text := Trim(value ?? "")
            if (text != "") {
                text := StrReplace(text, ",", "|")
                text := StrReplace(text, ";", "|")
                for part in StrSplit(text, "|")
                    rawItems.Push(part)
            }
        }
        for item in rawItems {
            name := Trim(item ?? "")
            name := RegExReplace(name, "\s+", " ")
            if (name = "")
                continue
            key := this.PromptMatchKey(name)
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            topics.Push(name)
        }
        return topics
    }

    static CopyTranscriptAutocorrectTopics(topics) {
        return this.NormalizeTranscriptAutocorrectTopics(topics)
    }

    static TranscriptAutocorrectTopicsText(topics) {
        topics := this.NormalizeTranscriptAutocorrectTopics(topics)
        text := ""
        for index, topic in topics {
            if (index > 1)
                text .= "|"
            text .= topic
        }
        return text
    }

    static TranscriptAutocorrectTopicsLabel(topics) {
        topics := this.NormalizeTranscriptAutocorrectTopics(topics)
        if (topics.Length = 0)
            return "Все темы"
        if (topics.Length = 1)
            return topics[1]
        if (topics.Length = 2)
            return topics[1] ", " topics[2]
        return topics.Length " " this.RussianCountWord(topics.Length, "тема", "темы", "тем")
    }

    static SetTranscriptAutocorrectGroupTopics(encodedGroupId, encodedTopics := "") {
        groupId := Trim(HotstringEditor.UrlDecode(encodedGroupId))
        if (groupId = "")
            return this.TranscriptAutocorrectResult(false, "Не удалось определить группу автоправок.")
        if this.TranscriptAutocorrectIsSystemGroupId(groupId)
            return this.TranscriptAutocorrectResult(false, "Системные автоправки всегда для всех тем.")

        topics := this.NormalizeTranscriptAutocorrectTopics(HotstringEditor.UrlDecode(encodedTopics))
        entries := this.TranscriptAutocorrectEntries()
        found := false
        for entry in entries {
            entryGroupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            if (entryGroupId != groupId)
                continue
            entry.topics := this.CopyTranscriptAutocorrectTopics(topics)
            found := true
        }
        if !found
            return this.TranscriptAutocorrectResult(false, "Группа автоправок не найдена.")

        return this.SaveTranscriptAutocorrectEntries(entries, "Темы автоправок обновлены.")
    }

    static SetTranscriptAutocorrectEntryTopics(encodedSource, encodedReplacement, encodedOptions := "", encodedTopics := "") {
        target := this.TranscriptAutocorrectEntry(
            HotstringEditor.UrlDecode(encodedSource),
            HotstringEditor.UrlDecode(encodedReplacement),
            this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(encodedOptions))
        )
        key := this.TranscriptAutocorrectEntryKey(target)
        if (key = "")
            return this.TranscriptAutocorrectResult(false, "Не удалось определить автоправку.")

        topics := this.NormalizeTranscriptAutocorrectTopics(HotstringEditor.UrlDecode(encodedTopics))
        entries := this.TranscriptAutocorrectEntries()
        found := false
        groupId := ""
        for entry in entries {
            if (this.TranscriptAutocorrectEntryKey(entry) != key)
                continue
            if (this.NormalizeTranscriptAutocorrectReplacement(entry.replacement) != target.replacement)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                return this.TranscriptAutocorrectResult(false, "Системные автоправки всегда для всех тем.")
            groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            found := true
            break
        }
        if !found
            return this.TranscriptAutocorrectResult(false, "Автоправка не найдена.")

        if (groupId != "")
            return this.SetTranscriptAutocorrectGroupTopics(HotstringEditor.UrlEncode(groupId), HotstringEditor.UrlEncode(this.TranscriptAutocorrectTopicsText(topics)))

        for entry in entries {
            if (this.TranscriptAutocorrectEntryKey(entry) != key)
                continue
            if (this.NormalizeTranscriptAutocorrectReplacement(entry.replacement) != target.replacement)
                continue
            entry.topics := this.CopyTranscriptAutocorrectTopics(topics)
        }
        return this.SaveTranscriptAutocorrectEntries(entries, "Темы автоправки обновлены.")
    }

    static ValidateTranscriptAutocorrectRule(rule) {
        pattern := this.TranscriptAutocorrectSearchPattern(rule)
        if (pattern = "")
            return { ok: false, message: "Пустое правило автоправки." }

        try {
            if RegExMatch("", pattern, &emptyMatch) && emptyMatch.Len(2) = 0
                return { ok: false, message: "Регулярное выражение не должно находить пустую строку." }
        } catch as err {
            return { ok: false, message: "Ошибка в регулярном выражении: " err.Message }
        }

        return { ok: true, message: "" }
    }

    static TranscriptAutocorrectPatternFromEntry(entry) {
        if !IsObject(entry) || !entry.HasOwnProp("source")
            return ""

        source := this.NormalizeTranscriptAutocorrectSource(entry.source)
        if (source = "")
            return ""

        if (entry.HasOwnProp("regex") && entry.regex)
            return source

        escaped := AppUtil.RegexEscape(source)
        if !(entry.HasOwnProp("matchCase") && entry.matchCase)
            escaped := RegExReplace(escaped, "[еёЕЁ]", "[её]")
        return RegExReplace(escaped, "\s+", "\s+")
    }

    static TranscriptAutocorrectPatternFromSource(source) {
        entry := this.TranscriptAutocorrectEntry(source, "", this.DefaultTranscriptAutocorrectOptions())
        return this.TranscriptAutocorrectPatternFromEntry(entry)
    }

    static TranscriptAutocorrectSystemGroupId() {
        return "__system__"
    }

    static TranscriptAutocorrectSystemGroupLemma() {
        return "Полезные"
    }

    static TranscriptAutocorrectIsSystemGroupId(groupId) {
        return Trim(groupId ?? "") = this.TranscriptAutocorrectSystemGroupId()
    }

    static TranscriptAutocorrectSystemRuleHelp(source) {
        source := Trim(source ?? "")
        if (source = "(\s)[-‐‑‒–](\s)")
            return "Короткое тире между пробелами заменяется на длинное тире (—)."
        if (source = "(бы)\s+(\p{L}+)\s+бы")
            return "Убирает повтор частицы «бы»: «бы сказал бы» → «бы сказал»."
        return ""
    }

    static DefaultSystemTranscriptAutocorrectEntries() {
        groupId := this.TranscriptAutocorrectSystemGroupId()
        groupLemma := this.TranscriptAutocorrectSystemGroupLemma()
        return [
            {
                source: "(\s)[-‐‑‒–](\s)",
                replacement: "$1—$2",
                wholeWord: false,
                regex: true,
                preserveCase: false,
                matchCase: false,
                groupId: groupId,
                groupLemma: groupLemma
            },
            {
                source: "(бы)\s+(\p{L}+)\s+бы",
                replacement: "$1 $2",
                wholeWord: true,
                regex: true,
                preserveCase: false,
                matchCase: false,
                groupId: groupId,
                groupLemma: groupLemma
            }
        ]
    }

    static DefaultTranscriptAutocorrectEntries() {
        entries := this.CopyAutocorrectEntries(this.DefaultSystemTranscriptAutocorrectEntries())
        entries.Push({ source: "Алма-Ата", replacement: "Алматы" })
        entries.Push({ source: "как раз-таки", replacement: "как раз таки" })
        for entry in this.BundledTranscriptAutocorrectEntries()
            entries.Push(entry)
        return this.AttachTranscriptAutocorrectSystemGroups(entries)
    }

    static BundledTranscriptAutocorrectEntries() {
        path := AppPaths.TranscriptAutocorrectDefaultsPath()
        return FileExist(path) ? this.ParseTranscriptAutocorrectEntries(FileRead(path, "UTF-8")) : []
    }

    static TranscriptAutocorrectSystemSourceKeys() {
        keys := Map()
        for entry in this.DefaultSystemTranscriptAutocorrectEntries() {
            normalized := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
            key := this.TranscriptAutocorrectEntryKey(normalized)
            if (key != "")
                keys[key] := true
        }
        return keys
    }

    static AttachTranscriptAutocorrectSystemGroups(entries) {
        if !IsObject(entries)
            return []
        systemKeys := this.TranscriptAutocorrectSystemSourceKeys()
        groupId := this.TranscriptAutocorrectSystemGroupId()
        groupLemma := this.TranscriptAutocorrectSystemGroupLemma()
        for entry in entries {
            if !IsObject(entry)
                continue
            key := this.TranscriptAutocorrectEntryKey(entry)
            if (key != "" && systemKeys.Has(key)) {
                entry.groupId := groupId
                entry.groupLemma := groupLemma
                continue
            }
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "") {
                ; Source no longer matches a factory system rule — demote to singles.
                entry.groupId := ""
                entry.groupLemma := ""
            }
        }
        return entries
    }

    static RetiredTranscriptAutocorrectSources() {
        return ["че", "нету", "прям", "ё", "чтоб"]
    }

    static TranscriptAutocorrectEntries(buildIfMissing := true) {
        if buildIfMissing
            this.EnsureTranscriptAutocorrectRulesFile()

        path := this.TranscriptAutocorrectRulesPath()
        revision := this.TranscriptAutocorrectRulesRevision(false)
        if IsObject(this.transcriptAutocorrectEntriesCache) && this.transcriptAutocorrectEntriesCacheRevision = revision
            return this.CopyAutocorrectEntries(this.transcriptAutocorrectEntriesCache)

        if !FileExist(path) {
            entries := this.SortTranscriptAutocorrectEntriesForDisplay(this.AssignTranscriptAutocorrectGroups(this.CopyAutocorrectEntries(this.DefaultTranscriptAutocorrectEntries())))
            this.CacheTranscriptAutocorrectEntries(entries, revision)
            return this.CopyAutocorrectEntries(entries)
        }

        try content := FileRead(path, "UTF-8")
        catch {
            entries := this.SortTranscriptAutocorrectEntriesForDisplay(this.AssignTranscriptAutocorrectGroups(this.CopyAutocorrectEntries(this.DefaultTranscriptAutocorrectEntries())))
            this.CacheTranscriptAutocorrectEntries(entries, revision)
            return this.CopyAutocorrectEntries(entries)
        }

        entries := this.SortTranscriptAutocorrectEntriesForDisplay(
            this.AttachTranscriptAutocorrectSystemGroups(this.AssignTranscriptAutocorrectGroups(
                this.ParseTranscriptAutocorrectEntries(content))))
        this.CacheTranscriptAutocorrectEntries(entries, revision)
        return this.CopyAutocorrectEntries(entries)
    }

    static ParseTranscriptAutocorrectEntries(content) {
        entries := []
        seen := Map()
        currentGroupId := ""
        currentGroupLemma := ""
        currentGroupTopics := []
        for rawLine in StrSplit(content, "`n", "`r") {
            line := StrReplace(rawLine, Chr(0xFEFF))
            trimmed := Trim(line)
            if RegExMatch(trimmed, "i)^;#group\s+id=(\S+)\s+lemma=(.*?)(?:\s+topics=(.*))?$", &groupMatch) {
                currentGroupId := Trim(groupMatch[1])
                currentGroupLemma := Trim(groupMatch[2])
                currentGroupTopics := this.NormalizeTranscriptAutocorrectTopics(groupMatch.Count >= 3 ? groupMatch[3] : "")
                continue
            }
            if (trimmed = ";#endgroup") {
                currentGroupId := ""
                currentGroupLemma := ""
                currentGroupTopics := []
                continue
            }

            entry := this.ParseTranscriptAutocorrectLine(rawLine)
            if !IsObject(entry)
                continue
            if (entry.source = entry.replacement)
                continue

            key := this.TranscriptAutocorrectEntryKey(entry)
            if (entry.source = "" || key = "" || seen.Has(key))
                continue

            if (currentGroupId != "") {
                entry.groupId := currentGroupId
                lemma := currentGroupLemma
                if this.TranscriptAutocorrectIsQuotedSurface(lemma)
                    lemma := this.NormalizeTranscriptAutocorrectReplacement(lemma)
                else
                    lemma := this.TranscriptAutocorrectListLemma(
                        this.TranscriptAutocorrectBareLemma(lemma) = this.TranscriptAutocorrectBareLemma(entry.replacement)
                            ? entry.replacement
                            : lemma)
                entry.groupLemma := lemma
                if (!entry.HasOwnProp("topics") || !IsObject(entry.topics) || entry.topics.Length = 0)
                    entry.topics := this.CopyTranscriptAutocorrectTopics(currentGroupTopics)
            }

            seen[key] := true
            entries.Push(entry)
        }

        return entries
    }

    static CacheTranscriptAutocorrectEntries(entries, revision := "") {
        this.transcriptAutocorrectEntriesCache := this.CopyAutocorrectEntries(IsObject(entries) ? entries : [])
        this.transcriptAutocorrectEntriesCacheRevision := revision != ""
            ? revision
            : this.TranscriptAutocorrectRulesRevision(false)
    }

    static InvalidateTranscriptAutocorrectCaches() {
        this.transcriptAutocorrectEntriesCache := ""
        this.transcriptAutocorrectEntriesCacheRevision := ""
        this.transcriptAutocorrectRulesCache := ""
        this.transcriptAutocorrectRulesCacheRevision := ""
    }

    static ParseTranscriptAutocorrectLine(rawLine) {
        line := StrReplace(rawLine, Chr(0xFEFF))
        trimmed := Trim(line)
        if (trimmed = "" || SubStr(trimmed, 1, 1) = ";")
            return ""

        delimiterPos := InStr(line, "=>")
        if (delimiterPos <= 0)
            return ""

        source := this.NormalizeTranscriptAutocorrectSource(SubStr(line, 1, delimiterPos - 1))
        replacementPart := SubStr(line, delimiterPos + 2)
        flags := ""
        topicsText := ""
        if RegExMatch(replacementPart, "\t\[([A-Za-z,]*)\](?:\ttopics=([^\t]*))?\s*$", &flagMatch) {
            flags := flagMatch[1]
            if (flagMatch.Count >= 2)
                topicsText := flagMatch[2]
            replacementPart := SubStr(replacementPart, 1, flagMatch.Pos(0) - 1)
        }

        replacement := this.NormalizeTranscriptAutocorrectReplacement(replacementPart)
        entry := this.TranscriptAutocorrectEntry(source, replacement, this.TranscriptAutocorrectOptionsFromFlags(flags))
        entry.topics := this.NormalizeTranscriptAutocorrectTopics(topicsText)
        return entry
    }

    static TranscriptAutocorrectSummary(buildIfMissing := true) {
        entries := this.TranscriptAutocorrectEntries(buildIfMissing)
        count := entries.Length
        preview := count = 0 ? "Список пуст." : count " " this.RussianCountWord(count, "автозамена", "автозамены", "автозамен")

        return {
            count: count,
            preview: preview,
            entries: entries
        }
    }

    static TranscriptAutocorrectPreview(entry) {
        replacement := entry.replacement != "" ? entry.replacement : "удалить"
        return entry.source " -> " replacement
    }

    static RussianCountWord(count, one, few, many) {
        n := Abs(Integer(count))
        mod10 := Mod(n, 10)
        mod100 := Mod(n, 100)
        if (mod10 = 1 && mod100 != 11)
            return one
        if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14))
            return few
        return many
    }

    static AddTranscriptAutocorrectRule(encodedSource, encodedReplacement, encodedOptions := "", applyToReady := true, encodedTopics := "") {
        entry := this.TranscriptAutocorrectEntry(
            HotstringEditor.UrlDecode(encodedSource),
            HotstringEditor.UrlDecode(encodedReplacement),
            this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(encodedOptions))
        )
        entry.topics := this.NormalizeTranscriptAutocorrectTopics(HotstringEditor.UrlDecode(encodedTopics))
        if (entry.source = "")
            return this.TranscriptAutocorrectResult(false, "Введите слово или фразу для автоправки.")

        validation := this.ValidateTranscriptAutocorrectEntry(entry)
        if !validation.ok
            return this.TranscriptAutocorrectResult(false, validation.message)

        entries := this.AssignTranscriptAutocorrectGroups(this.TranscriptAutocorrectEntries())
        merge := this.MergeTranscriptAutocorrectEntry(entries, entry)
        if merge.skipped
            return this.TranscriptAutocorrectResult(true, "Такая автоправка уже есть.")

        entries := merge.entries
        result := this.SaveTranscriptAutocorrectEntries(
            entries,
            merge.updated ? "Автоправка обновлена." : "Автоправка добавлена.",
            true
        )

        if !IsObject(result) || !result.ok || !applyToReady
            return result

        return this.AppendTranscriptAutocorrectApplyMessage(result, this.ApplyTranscriptAutocorrectEntryToReadyJobs(
            merge.entry))
    }

    static UpdateTranscriptAutocorrectRule(encodedOldSource, encodedOldReplacement, encodedOldOptions, encodedNewSource :=
        "", encodedNewReplacement := "", encodedNewOptions := "") {
        if (encodedNewReplacement = "" && encodedNewOptions = "") {
            oldStyleNewSource := encodedOldOptions
            oldStyleNewReplacement := encodedNewSource
            encodedOldOptions := ""
            encodedNewSource := oldStyleNewSource
            encodedNewReplacement := oldStyleNewReplacement
        }

        oldEntry := this.TranscriptAutocorrectEntry(
            HotstringEditor.UrlDecode(encodedOldSource),
            HotstringEditor.UrlDecode(encodedOldReplacement),
            this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(encodedOldOptions))
        )
        newEntry := this.TranscriptAutocorrectEntry(
            HotstringEditor.UrlDecode(encodedNewSource),
            HotstringEditor.UrlDecode(encodedNewReplacement),
            this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(encodedNewOptions))
        )
        oldKey := this.TranscriptAutocorrectEntryKey(oldEntry)
        if (oldKey = "")
            return this.TranscriptAutocorrectResult(false, "Не удалось определить изменяемую автоправку.")
        if (newEntry.source = "")
            return this.TranscriptAutocorrectResult(false, "Введите новое слово или фразу.")

        validation := this.ValidateTranscriptAutocorrectEntry(newEntry)
        if !validation.ok
            return this.TranscriptAutocorrectResult(false, validation.message)

        newKey := this.TranscriptAutocorrectEntryKey(newEntry)
        entries := this.TranscriptAutocorrectEntries()
        found := false
        updated := []
        for entry in entries {
            currentKey := this.TranscriptAutocorrectEntryKey(entry)
            currentReplacement := this.NormalizeTranscriptAutocorrectReplacement(entry.replacement)
            if (currentKey = oldKey && currentReplacement = oldEntry.replacement) {
                found := true
                if (entry.HasOwnProp("groupId") && entry.groupId != "") {
                    newEntry.groupId := entry.groupId
                    newEntry.groupLemma := entry.HasOwnProp("groupLemma") ? entry.groupLemma : ""
                }
                newEntry.topics := this.CopyTranscriptAutocorrectTopics(
                    entry.HasOwnProp("topics") ? entry.topics : [])
                updated.Push(newEntry)
                continue
            }
            if (currentKey = newKey)
                return this.TranscriptAutocorrectResult(false, "Такая автоправка уже есть.")
            updated.Push(entry)
        }

        if !found
            return this.TranscriptAutocorrectResult(false, "Автоправка уже удалена или изменена.")

        result := this.SaveTranscriptAutocorrectEntries(updated, "Автоправка изменена.")
        if !IsObject(result) || !result.ok
            return result

        applyEntries := []
        if !this.TranscriptAutocorrectEntriesMatch(oldEntry, newEntry) {
            reverseEntry := this.ReverseTranscriptAutocorrectEntry(oldEntry)
            if IsObject(reverseEntry)
                applyEntries.Push(reverseEntry)
        }
        applyEntries.Push(newEntry)
        return this.AppendTranscriptAutocorrectApplyMessage(result, this.ApplyTranscriptAutocorrectEntriesToReadyJobs(
            applyEntries))
    }

    static UpdateTranscriptAutocorrectRulesBatch(encodedPayload) {
        payload := HotstringEditor.UrlDecode(encodedPayload)
        changes := []
        for line in StrSplit(payload, "`n", "`r") {
            if (Trim(line) = "")
                continue
            fields := StrSplit(line, "`t")
            if (fields.Length < 6)
                return this.TranscriptAutocorrectResult(false, "Не удалось прочитать строку словоформ.")

            oldEntry := this.TranscriptAutocorrectEntry(
                HotstringEditor.UrlDecode(fields[1]),
                HotstringEditor.UrlDecode(fields[2]),
                this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(fields[3]))
            )
            newEntry := this.TranscriptAutocorrectEntry(
                HotstringEditor.UrlDecode(fields[4]),
                HotstringEditor.UrlDecode(fields[5]),
                this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(fields[6]))
            )
            if (this.TranscriptAutocorrectEntryKey(oldEntry) = "")
                return this.TranscriptAutocorrectResult(false, "Не удалось определить изменяемую автоправку.")
            if (newEntry.source = "")
                return this.TranscriptAutocorrectResult(false, "Укажите ошибочный вариант для каждой ячейки.")
            validation := this.ValidateTranscriptAutocorrectEntry(newEntry)
            if !validation.ok
                return this.TranscriptAutocorrectResult(false, validation.message)
            changes.Push({ oldEntry: oldEntry, newEntry: newEntry })
        }
        if (changes.Length = 0)
            return this.TranscriptAutocorrectResult(false, "Строка словоформ не изменилась.")

        matched := []
        Loop changes.Length
            matched.Push(false)
        updated := []
        for entry in this.TranscriptAutocorrectEntries() {
            currentKey := this.TranscriptAutocorrectEntryKey(entry)
            currentReplacement := this.NormalizeTranscriptAutocorrectReplacement(entry.replacement)
            matchIndex := 0
            for index, change in changes {
                if matched[index]
                    continue
                if (currentKey = this.TranscriptAutocorrectEntryKey(change.oldEntry)
                    && currentReplacement = change.oldEntry.replacement) {
                    matchIndex := index
                    break
                }
            }
            if (matchIndex = 0) {
                updated.Push(entry)
                continue
            }

            change := changes[matchIndex]
            nextEntry := this.TranscriptAutocorrectEntry(change.newEntry.source, change.newEntry.replacement,
                change.newEntry)
            if (entry.HasOwnProp("groupId") && entry.groupId != "") {
                nextEntry.groupId := entry.groupId
                nextEntry.groupLemma := entry.HasOwnProp("groupLemma") ? entry.groupLemma : ""
            }
            nextEntry.topics := this.CopyTranscriptAutocorrectTopics(entry.HasOwnProp("topics") ? entry.topics : [])
            change.currentEntry := entry
            change.savedEntry := nextEntry
            matched[matchIndex] := true
            updated.Push(nextEntry)
        }

        for index, found in matched {
            if !found
                return this.TranscriptAutocorrectResult(false, "Одна из автоправок уже удалена или изменена.")
        }

        uniqueKeys := Map()
        for entry in updated {
            key := this.TranscriptAutocorrectEntryKey(entry)
            if (key = "" || uniqueKeys.Has(key))
                return this.TranscriptAutocorrectResult(false, "Один из вариантов уже используется в другой автоправке.")
            uniqueKeys[key] := true
        }

        result := this.SaveTranscriptAutocorrectEntries(updated,
            "Строка словоформ сохранена (" changes.Length ").")
        if !IsObject(result) || !result.ok
            return result

        applyEntries := []
        for change in changes {
            if this.TranscriptAutocorrectEntriesMatch(change.currentEntry, change.savedEntry)
                continue
            reverseEntry := this.ReverseTranscriptAutocorrectEntry(change.currentEntry)
            if IsObject(reverseEntry)
                applyEntries.Push(reverseEntry)
            applyEntries.Push(change.savedEntry)
        }
        return this.AppendTranscriptAutocorrectApplyMessage(result, this.ApplyTranscriptAutocorrectEntriesToReadyJobs(
            applyEntries))
    }

    static ApplyTranscriptAutocorrectEntryToReadyJobs(entry) {
        return this.ApplyTranscriptAutocorrectEntriesToReadyJobs(IsObject(entry) ? [entry] : [])
    }

    static ApplyTranscriptAutocorrectEntriesToReadyJobs(entries, excludedJobId := "", writeReloadRequest := true, target := "") {
        files := 0
        replacements := 0
        activeReloadPath := ""
        activeReloadContent := ""
        rules := this.TranscriptAutocorrectRulesFromEntries(entries)
        if (rules.Length = 0)
            return { files: 0, replacements: 0 }

        activeJob := this.ActiveJob()
        for job in this.Jobs() {
            if (excludedJobId != "" && IsObject(job) && job.HasOwnProp("id") && job.id = excludedJobId)
                continue
            if (IsObject(target) && (!IsObject(job) || job.id != target.jobId))
                continue
            subtitlePath := this.SubtitlePathForJob(job)
            if (subtitlePath = "")
                continue
            if (IsObject(target) && AppUtil.NormalizePath(subtitlePath) != AppUtil.NormalizePath(target.subtitlePath))
                continue
            SplitPath(subtitlePath, , , &subtitleExt)
            if (StrLower(subtitleExt) != "srt" || !FileExist(subtitlePath))
                continue

            jobTopic := IsObject(job) && job.HasOwnProp("topic") ? job.topic : ""
            applicableRules := this.FilterTranscriptAutocorrectRulesForTopic(rules, jobTopic)
            if (applicableRules.Length = 0)
                continue

            try {
                original := FileRead(subtitlePath, "UTF-8")
                updated := original
                replacementCount := 0
                for rule in applicableRules {
                    ruleCount := 0
                    updated := this.ReplaceTranscriptTextPreservingLayout(updated, rule, &ruleCount)
                    replacementCount += ruleCount
                }
                if (replacementCount = 0)
                    continue

                backupPath := this.UniqueBackupPath(subtitlePath, "before-autocorrect")
                FileCopy(subtitlePath, backupPath, false)
                if !this.WriteTextAtomic(subtitlePath, updated)
                    continue

                try this.SyncSubtitleSidecars(job, subtitlePath)
                files += 1
                replacements += replacementCount
                if IsObject(activeJob) && job.id = activeJob.id {
                    activeReloadPath := subtitlePath
                    activeReloadContent := updated
                } else if (activeReloadPath = "") {
                    activeReloadPath := subtitlePath
                    activeReloadContent := updated
                }
            } catch as err {
                try AppErrorHandler.Report("JobManager.ApplyTranscriptAutocorrectEntriesToReadyJobs", err)
            }
        }

        if (files > 0) {
            this.PublishState()
            try AppController.ScheduleActiveSubtitleLoad(true)
            if (writeReloadRequest && activeReloadPath != "" && activeReloadContent != "")
                this.WriteVSCodeSubtitleReloadRequest(activeReloadPath, activeReloadContent)
        }

        return { files: files, replacements: replacements }
    }

    static TranscriptAutocorrectRulesFromEntries(entries) {
        rules := []
        if !IsObject(entries)
            return rules

        for entry in entries {
            if !IsObject(entry)
                continue
            pattern := this.TranscriptAutocorrectPatternFromEntry(entry)
            if (pattern = "")
                continue

            rule := {
                source: entry.source,
                replacement: entry.replacement,
                pattern: pattern,
                matchCase: entry.matchCase,
                wholeWord: entry.wholeWord,
                regex: entry.regex,
                preserveCase: entry.preserveCase,
                wordKey: entry.wholeWord && !entry.regex && RegExMatch(entry.source, "^[\p{L}\p{N}_]+$")
                    ? this.TranscriptAutocorrectSourceKey(entry.source) : "",
                topics: this.CopyTranscriptAutocorrectTopics(entry.HasOwnProp("topics") ? entry.topics : [])
            }
            validation := this.ValidateTranscriptAutocorrectRule(rule)
            if validation.ok
                rules.Push(rule)
        }
        return rules
    }

    static CanReverseTranscriptAutocorrectEntry(entry) {
        if !IsObject(entry)
            return false
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        if entry.regex || entry.source = "" || entry.replacement = ""
            return false
        return entry.source != entry.replacement
    }

    static ReverseTranscriptAutocorrectEntry(entry) {
        if !this.CanReverseTranscriptAutocorrectEntry(entry)
            return ""
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        return this.TranscriptAutocorrectEntry(entry.replacement, entry.source, entry)
    }

    static TranscriptAutocorrectEntriesMatch(left, right) {
        if !IsObject(left) || !IsObject(right)
            return false
        left := this.TranscriptAutocorrectEntry(left.source, left.replacement, left)
        right := this.TranscriptAutocorrectEntry(right.source, right.replacement, right)
        return this.TranscriptAutocorrectEntryKey(left) = this.TranscriptAutocorrectEntryKey(right)
            && left.replacement = right.replacement
            && this.TranscriptAutocorrectFlags(left) = this.TranscriptAutocorrectFlags(right)
    }

    static TranscriptAutocorrectEntryIdentity(entry) {
        if !IsObject(entry)
            return ""
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        key := this.TranscriptAutocorrectEntryKey(entry)
        if (key = "")
            return ""
        return key "|" entry.replacement "|" this.TranscriptAutocorrectFlags(entry)
    }

    static AppendTranscriptAutocorrectApplyMessage(result, applied) {
        if !IsObject(result) || !IsObject(applied) || applied.files <= 0
            return result
        result.message .= " Обновлено готовых SRT: " applied.files "."
        if (applied.replacements > 0)
            result.message .= " Замен: " applied.replacements "."
        return result
    }

    static DeleteTranscriptAutocorrectRule(encodedSource, encodedReplacement, encodedOptions := "") {
        deleteEntry := this.TranscriptAutocorrectEntry(
            HotstringEditor.UrlDecode(encodedSource),
            HotstringEditor.UrlDecode(encodedReplacement),
            this.TranscriptAutocorrectOptionsFromFlags(HotstringEditor.UrlDecode(encodedOptions))
        )
        sourceKey := this.TranscriptAutocorrectEntryKey(deleteEntry)
        if (sourceKey = "")
            return this.TranscriptAutocorrectResult(false, "Не удалось определить удаляемую автоправку.")

        entries := this.TranscriptAutocorrectEntries()
        updated := []
        removed := false
        removedEntry := ""
        for entry in entries {
            currentKey := this.TranscriptAutocorrectEntryKey(entry)
            currentReplacement := this.NormalizeTranscriptAutocorrectReplacement(entry.replacement)
            if (currentKey = sourceKey && currentReplacement = deleteEntry.replacement) {
                removed := true
                removedEntry := entry
                continue
            }
            updated.Push(entry)
        }

        if !removed
            return this.TranscriptAutocorrectResult(false, "Автоправка уже удалена.")

        result := this.SaveTranscriptAutocorrectEntries(updated, "Автоправка удалена.", false, false, false)
        if !IsObject(result) || !result.ok
            return result

        reverseEntry := this.ReverseTranscriptAutocorrectEntry(removedEntry)
        if IsObject(reverseEntry)
            this.ScheduleApplyTranscriptAutocorrectToReadyJobs([reverseEntry])
        return result
    }

    static DeleteTranscriptAutocorrectGroup(encodedGroupId) {
        groupId := Trim(HotstringEditor.UrlDecode(encodedGroupId))
        if (groupId = "")
            return this.TranscriptAutocorrectResult(false, "Не удалось определить группу словоформ.")
        if this.TranscriptAutocorrectIsSystemGroupId(groupId)
            return this.ResetTranscriptAutocorrectSystemRules()

        entries := this.TranscriptAutocorrectEntries()
        updated := []
        removed := []
        for entry in entries {
            entryGroupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            if (entryGroupId = groupId) {
                removed.Push(entry)
                continue
            }
            updated.Push(entry)
        }

        if (removed.Length = 0)
            return this.TranscriptAutocorrectResult(false, "Группа словоформ уже удалена.")

        result := this.SaveTranscriptAutocorrectEntries(updated, "Группа словоформ удалена (" removed.Length ").", false, false, false)
        if !IsObject(result) || !result.ok
            return result

        reverseEntries := []
        for entry in removed {
            reverseEntry := this.ReverseTranscriptAutocorrectEntry(entry)
            if IsObject(reverseEntry)
                reverseEntries.Push(reverseEntry)
        }
        this.ScheduleApplyTranscriptAutocorrectToReadyJobs(reverseEntries)
        return result
    }

    static ScheduleApplyTranscriptAutocorrectToReadyJobs(entries) {
        if !IsObject(entries) || entries.Length = 0
            return
        applyEntries := entries.Clone()
        SetTimer(() => JobManager.RunDeferredApplyTranscriptAutocorrectToReadyJobs(applyEntries), -1)
    }

    static RunDeferredApplyTranscriptAutocorrectToReadyJobs(entries) {
        try {
            this.ApplyTranscriptAutocorrectEntriesToReadyJobs(entries)
        } catch as err {
            try AppErrorHandler.Report("JobManager.RunDeferredApplyTranscriptAutocorrectToReadyJobs", err)
        }
    }

    static ResetTranscriptAutocorrectSystemRules() {
        previous := this.TranscriptAutocorrectEntries()
        systemKeys := this.TranscriptAutocorrectSystemSourceKeys()
        kept := []
        for entry in previous {
            if !IsObject(entry)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            key := this.TranscriptAutocorrectEntryKey(entry)
            if (key != "" && systemKeys.Has(key))
                continue
            kept.Push(entry)
        }
        for factory in this.CopyAutocorrectEntries(this.DefaultSystemTranscriptAutocorrectEntries())
            kept.Push(factory)

        defaults := this.AttachTranscriptAutocorrectSystemGroups(kept)
        result := this.SaveTranscriptAutocorrectEntries(defaults, "Системные автоправки восстановлены.")
        if !IsObject(result) || !result.ok
            return result

        previousIdentities := Map()
        for entry in previous {
            identity := this.TranscriptAutocorrectEntryIdentity(entry)
            if (identity != "")
                previousIdentities[identity] := entry
        }

        applyEntries := []
        defaultIds := Map()
        for entry in defaults {
            identity := this.TranscriptAutocorrectEntryIdentity(entry)
            if (identity != "")
                defaultIds[identity] := true
            if (identity = "" || previousIdentities.Has(identity))
                continue
            applyEntries.Push(entry)
        }
        for identity, entry in previousIdentities {
            if defaultIds.Has(identity)
                continue
            reverseEntry := this.ReverseTranscriptAutocorrectEntry(entry)
            if IsObject(reverseEntry)
                applyEntries.Push(reverseEntry)
        }
        return this.AppendTranscriptAutocorrectApplyMessage(result, this.ApplyTranscriptAutocorrectEntriesToReadyJobs(
            applyEntries))
    }

    static ResetTranscriptAutocorrectRules() {
        previous := this.TranscriptAutocorrectEntries()
        defaults := this.DefaultTranscriptAutocorrectEntries()
        result := this.SaveTranscriptAutocorrectEntries(defaults, "Автоправки сброшены.")
        if !IsObject(result) || !result.ok
            return result

        defaultIds := Map()
        for entry in defaults {
            identity := this.TranscriptAutocorrectEntryIdentity(entry)
            if (identity != "")
                defaultIds[identity] := true
        }

        applyEntries := []
        for entry in previous {
            identity := this.TranscriptAutocorrectEntryIdentity(entry)
            if (identity != "" && defaultIds.Has(identity))
                continue
            reverseEntry := this.ReverseTranscriptAutocorrectEntry(entry)
            if IsObject(reverseEntry)
                applyEntries.Push(reverseEntry)
        }
        for entry in defaults
            applyEntries.Push(entry)

        return this.AppendTranscriptAutocorrectApplyMessage(result, this.ApplyTranscriptAutocorrectEntriesToReadyJobs(
            applyEntries))
    }

    static SaveTranscriptAutocorrectEntries(entries, message, clearForm := false, includeEntries := true, regroup := true) {
        try {
            if regroup {
                entries := this.AttachTranscriptAutocorrectSystemGroups(
                    this.AssignTranscriptAutocorrectGroups(IsObject(entries) ? entries : []))
            } else {
                entries := this.AttachTranscriptAutocorrectSystemGroups(IsObject(entries) ? entries : [])
            }
            written := this.WriteTranscriptAutocorrectEntries(entries)
            count := written.Length
            result := {
                ok: true,
                message: message,
                transcriptAutocorrectCount: count,
                transcriptAutocorrectPreview: count = 0
                    ? "Список пуст."
                    : count " " this.RussianCountWord(count, "автозамена", "автозамены", "автозамен")
            }
            if includeEntries
                result.transcriptAutocorrectEntries := written
            else
                result.omitTranscriptTopicCategories := true
            if clearForm
                result.transcriptAutocorrectClearForm := true
            return result
        } catch as err {
            return this.TranscriptAutocorrectResult(false, "Не удалось сохранить автоправки: " err.Message)
        }
    }

    static TranscriptAutocorrectResult(ok, message, includeEntries := true) {
        summary := this.TranscriptAutocorrectSummary()
        result := {
            ok: ok,
            message: message,
            transcriptAutocorrectCount: summary.count,
            transcriptAutocorrectPreview: summary.preview
        }
        if includeEntries
            result.transcriptAutocorrectEntries := summary.entries
        return result
    }

    static ValidateTranscriptAutocorrectEntry(entry) {
        pattern := this.TranscriptAutocorrectPatternFromEntry(entry)
        if (pattern = "")
            return { ok: false, message: "Введите слово, фразу или регулярное выражение." }

        rule := {
            source: entry.source,
            replacement: entry.replacement,
            pattern: pattern,
            matchCase: entry.matchCase,
            wholeWord: entry.wholeWord,
            regex: entry.regex,
            preserveCase: entry.preserveCase
        }
        return this.ValidateTranscriptAutocorrectRule(rule)
    }

    static NormalizeTranscriptAutocorrectSource(value) {
        value := Trim(value)
        value := RegExReplace(value, "^[\s,.;:!?…]+|[\s,.;:!?…]+$", "")
        value := RegExReplace(value, "\s+", " ")
        return Trim(value)
    }

    static NormalizeTranscriptAutocorrectReplacement(value) {
        value := Trim(value)
        value := RegExReplace(value, "\s+", " ")
        value := Trim(value)
        quoted := this.NormalizeTranscriptAutocorrectReplacementQuotes(value)
        if (quoted != value)
            return quoted
        return this.NormalizeTranscriptAutocorrectLetterCase(value)
    }

    static TranscriptAutocorrectStripWrappingQuotes(value) {
        value := Trim(value ?? "")
        if RegExMatch(value, '^["“”]([^"“”]+)["“”]$', &match)
            return Trim(match[1])
        if RegExMatch(value, "^«([^»]+)»$", &match)
            return Trim(match[1])
        return value
    }

    static TranscriptAutocorrectBareLemma(value) {
        value := this.TranscriptAutocorrectStripWrappingQuotes(value)
        value := this.NormalizeTranscriptAutocorrectLetterCase(value)
        value := StrLower(StrReplace(value, "ё", "е"))
        value := RegExReplace(value, "[^а-яa-z\-]+", "")
        return value
    }

    static TranscriptAutocorrectIsSingleCyrillicWord(value) {
        bare := this.TranscriptAutocorrectBareLemma(value)
        return bare != "" && RegExMatch(bare, "^[а-я\-]+$") && !InStr(bare, " ")
    }

    static TranscriptAutocorrectIsFixedForeignReplacement(value) {
        bare := this.TranscriptAutocorrectStripWrappingQuotes(value)
        if (bare = "" || InStr(bare, " ") || this.TranscriptAutocorrectIsSingleCyrillicWord(bare))
            return false
        return RegExMatch(bare, "[A-Za-z]")
    }

    ; ALL CAPS abbreviations (FODMAP, ЖКТ) and fixed foreign tokens keep exact casing.
    static TranscriptAutocorrectIsFixedCasingReplacement(value) {
        bare := this.TranscriptAutocorrectStripWrappingQuotes(value)
        if (bare = "")
            return false
        if RegExMatch(bare, "(*UCP)\p{L}") && !RegExMatch(bare, "(*UCP)\p{Ll}")
            return true
        return this.TranscriptAutocorrectIsFixedForeignReplacement(bare)
    }

    static TranscriptAutocorrectCanProposeWordForms(find, replacement) {
        return this.TranscriptAutocorrectIsSingleCyrillicWord(find)
            && (this.TranscriptAutocorrectIsSingleCyrillicWord(replacement)
                || this.TranscriptAutocorrectIsFixedForeignReplacement(replacement))
    }

    static TranscriptAutocorrectStemKey(value) {
        word := this.TranscriptAutocorrectBareLemma(value)
        if (word = "")
            return ""

        for ending in ["ами", "ями", "ах", "ях", "ам", "ям", "ов", "ев", "ей", "ой", "ою", "ею", "ом", "ем", "а", "я", "у", "ю", "е", "ы", "и"] {
            endingLen := StrLen(ending)
            if (StrLen(word) > endingLen + 2 && SubStr(word, -endingLen) = ending)
                return SubStr(word, 1, StrLen(word) - endingLen)
        }
        return word
    }

    static TranscriptAutocorrectIsQuotedSurface(value) {
        value := Trim(value ?? "")
        return RegExMatch(value, '^["“”].*["“”]$') || RegExMatch(value, "^«.*»$")
    }

    static TranscriptAutocorrectStemsRelated(left, right) {
        leftStem := this.TranscriptAutocorrectStemKey(left)
        rightStem := this.TranscriptAutocorrectStemKey(right)
        if (leftStem = "" || rightStem = "")
            return false
        if (leftStem = rightStem)
            return true
        ; Truncated typos like гастроэнтерол → гастроэнтеролог share a prefix stem.
        shorter := leftStem
        longer := rightStem
        if (StrLen(leftStem) > StrLen(rightStem)) {
            shorter := rightStem
            longer := leftStem
        }
        return StrLen(longer) - StrLen(shorter) <= 3 && InStr(longer, shorter) = 1
    }

    static TranscriptAutocorrectWrapLike(template, bareForm, find := "", options := "") {
        bareForm := Trim(bareForm)
        if (bareForm = "")
            return ""

        options := this.NormalizeTranscriptAutocorrectOptions(options)
        template := Trim(template)
        if options.typedCase {
            mapped := this.TranscriptAutocorrectPreserveCase(template, bareForm)
            if this.TranscriptAutocorrectIsQuotedSurface(template)
                return "«" mapped "»"
            return mapped
        }
        if this.TranscriptAutocorrectIsQuotedSurface(template)
            return "«" this.CapitalizeTranscriptStart(StrLower(bareForm)) "»"
        ; Keep FODMAP / AstraZeneca / ЖКТ exactly as typed — never invent lowercase.
        if this.TranscriptAutocorrectIsFixedCasingReplacement(template)
            return this.TranscriptAutocorrectStripWrappingQuotes(template)
        if options.properCase
            return this.CapitalizeTranscriptStart(StrLower(bareForm))
        if options.matchCase && !options.preserveCase
            return this.TranscriptAutocorrectPreserveCase(template, bareForm)
        return StrLower(bareForm)
    }

    static ProposeTranscriptAutocorrectWordForms(find, replacement, options := "") {
        if !this.TranscriptAutocorrectCanProposeWordForms(find, replacement)
            return []

        options := this.NormalizeTranscriptAutocorrectOptions(options)

        ; Pass original casing/quotes into morph. Bare-lowercasing first collapses
        ; useful casing-only pairs (гликизит → Гликизит) into identities.
        morphPairs := RussianMorph.ProposeWordForms(find, replacement)
        if (morphPairs.Length = 0)
            return []

        pairs := []
        seen := Map()
        for morphPair in morphPairs {
            findForm := this.NormalizeTranscriptAutocorrectSource(morphPair.find)
            if options.matchCase
                findForm := this.TranscriptAutocorrectPreserveCase(find, findForm)
            else
                findForm := StrLower(findForm)
            replaceForm := this.TranscriptAutocorrectWrapLike(replacement, morphPair.replacement, find, options)
            key := this.TranscriptAutocorrectSourceKey(findForm)
            if (findForm = "" || key = "" || seen.Has(key))
                continue
            ; Exact left==right no-ops are useless as autocorrect rules.
            if (findForm = replaceForm)
                continue
            seen[key] := true
            pairs.Push({
                find: findForm,
                replacement: replaceForm,
                label: findForm " → " replaceForm
            })
        }
        return pairs
    }

    static ParseSelectedTranscriptAutocorrectForms(find, replacement, selectedFormsText := "", flags := "") {
        pairs := []
        seen := Map()
        selectedFormsText := Trim(selectedFormsText)
        if (selectedFormsText != "") {
            for chunk in StrSplit(selectedFormsText, "||") {
                chunk := Trim(chunk)
                if (chunk = "")
                    continue
                arrow := InStr(chunk, "=>")
                if (arrow <= 0)
                    continue
                findForm := this.NormalizeTranscriptAutocorrectSource(SubStr(chunk, 1, arrow - 1))
                replaceForm := Trim(RegExReplace(SubStr(chunk, arrow + 2), "\s+", " "))
                if (findForm = "")
                    continue
                key := this.TranscriptAutocorrectSourceKey(findForm)
                if seen.Has(key)
                    continue
                seen[key] := true
                pairs.Push({ find: findForm, replacement: replaceForm })
            }
        }

        if (pairs.Length = 0 && Trim(find) != "") {
            options := this.TranscriptAutocorrectOptionsFromFlags(flags)
            findTerms := []
            if options.regex {
                findTerms.Push(Trim(find))
            } else {
                for part in StrSplit(find, ",;") {
                    term := this.NormalizeTranscriptAutocorrectSource(part)
                    if (term = "")
                        continue
                    termKey := this.TranscriptAutocorrectSourceKey(term)
                    if (termKey = "" || seen.Has(termKey))
                        continue
                    seen[termKey] := true
                    findTerms.Push(term)
                }
            }
            replaceForm := Trim(RegExReplace(replacement ?? "", "\s+", " "))
            for term in findTerms
                pairs.Push({ find: term, replacement: replaceForm })
        }
        return pairs
    }

    static AssignTranscriptAutocorrectGroups(entries) {
        if !IsObject(entries)
            return []

        stemCounts := Map()
        for entry in entries {
            if !IsObject(entry) || (entry.HasOwnProp("regex") && entry.regex)
                continue
            if !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.source)
                continue
            foreign := this.TranscriptAutocorrectIsFixedForeignReplacement(entry.replacement)
            if !foreign && !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.replacement)
                continue
            ; Cyrillic→Cyrillic groups by replacement stem; Cyrillic→English by find stem.
            stem := foreign
                ? this.TranscriptAutocorrectStemKey(entry.source)
                : this.TranscriptAutocorrectStemKey(entry.replacement)
            if (stem = "")
                stem := this.TranscriptAutocorrectStemKey(entry.source)
            if (stem = "")
                continue
            stemCounts[stem] := stemCounts.Has(stem) ? stemCounts[stem] + 1 : 1
        }

        for entry in entries {
            if !IsObject(entry)
                continue
            if entry.HasOwnProp("groupId") && entry.groupId != ""
                continue
            if (entry.HasOwnProp("regex") && entry.regex)
                continue
            if !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.source)
                continue
            foreign := this.TranscriptAutocorrectIsFixedForeignReplacement(entry.replacement)
            if !foreign && !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.replacement)
                continue
            stem := foreign
                ? this.TranscriptAutocorrectStemKey(entry.source)
                : this.TranscriptAutocorrectStemKey(entry.replacement)
            if (stem = "")
                stem := this.TranscriptAutocorrectStemKey(entry.source)
            if (stem = "" || !stemCounts.Has(stem) || stemCounts[stem] < 2)
                continue
            entry.groupId := stem
            if foreign
                entry.groupLemma := this.TranscriptAutocorrectListLemma(entry.source)
            else
                entry.groupLemma := this.TranscriptAutocorrectListLemma(
                    entry.HasOwnProp("replacement") ? entry.replacement : "")
        }

        lemmaByGroup := Map()
        for entry in entries {
            if !IsObject(entry) || !entry.HasOwnProp("groupId") || entry.groupId = ""
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.groupId)
                continue
            foreign := this.TranscriptAutocorrectIsFixedForeignReplacement(
                entry.HasOwnProp("replacement") ? entry.replacement : "")
            bare := foreign
                ? this.TranscriptAutocorrectBareLemma(entry.HasOwnProp("source") ? entry.source : "")
                : this.TranscriptAutocorrectBareLemma(entry.HasOwnProp("replacement") ? entry.replacement : "")
            if (bare = "")
                continue
            currentLemma := lemmaByGroup.Has(entry.groupId) ? lemmaByGroup[entry.groupId] : ""
            if (currentLemma = "" || StrLen(bare) < StrLen(this.TranscriptAutocorrectBareLemma(currentLemma))) {
                if foreign {
                    lemmaByGroup[entry.groupId] := this.TranscriptAutocorrectListLemma(bare)
                } else if this.TranscriptAutocorrectIsQuotedSurface(entry.HasOwnProp("groupLemma") ? entry.groupLemma : "") {
                    lemmaByGroup[entry.groupId] := this.NormalizeTranscriptAutocorrectReplacement(entry.groupLemma)
                } else {
                    lemmaByGroup[entry.groupId] := this.TranscriptAutocorrectListLemma(entry.replacement)
                }
            }
        }
        for entry in entries {
            if IsObject(entry) && entry.HasOwnProp("groupId") && entry.groupId != "" && lemmaByGroup.Has(entry.groupId)
                entry.groupLemma := lemmaByGroup[entry.groupId]
        }

        return this.SyncTranscriptAutocorrectGroupTopicScopes(
            this.AssignTranscriptAutocorrectReplacementClusters(entries))
    }

    static SyncTranscriptAutocorrectGroupTopicScopes(entries) {
        if !IsObject(entries)
            return []

        groupState := Map()
        for entry in entries {
            if !IsObject(entry)
                continue
            groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            if (groupId = "" || this.TranscriptAutocorrectIsSystemGroupId(groupId))
                continue
            topics := this.NormalizeTranscriptAutocorrectTopics(entry.HasOwnProp("topics") ? entry.topics : [])
            if (topics.Length = 0)
                continue
            if !groupState.Has(groupId) {
                groupState[groupId] := this.CopyTranscriptAutocorrectTopics(topics)
                continue
            }
            merged := groupState[groupId]
            seen := Map()
            for topic in merged
                seen[this.PromptMatchKey(topic)] := true
            for topic in topics {
                key := this.PromptMatchKey(topic)
                if (key = "" || seen.Has(key))
                    continue
                seen[key] := true
                merged.Push(topic)
            }
        }

        for entry in entries {
            if !IsObject(entry)
                continue
            groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            if (groupId = "" || !groupState.Has(groupId))
                continue
            entry.topics := this.CopyTranscriptAutocorrectTopics(groupState[groupId])
        }
        return entries
    }

    ; Same target (FIB-4), different finds (фиб-4 / фип-4) → one multi-form spoiler.
    static TranscriptAutocorrectReplacementClusterKey(value) {
        value := Trim(value ?? "")
        if (value = "")
            return ""
        value := this.TranscriptAutocorrectStripWrappingQuotes(value)
        value := StrLower(StrReplace(value, "ё", "е"))
        return RegExReplace(value, "\s+", " ")
    }

    static TranscriptAutocorrectReplacementClusterGroupId(clusterKey) {
        clusterKey := Trim(clusterKey ?? "")
        if (clusterKey = "")
            return ""
        safe := RegExReplace(clusterKey, "(*UCP)[^\p{L}\p{N}\-]+", "_")
        safe := RegExReplace(safe, "_+", "_")
        safe := Trim(safe, "_")
        if (safe = "")
            return ""
        return "repl:" safe
    }

    static AssignTranscriptAutocorrectReplacementClusters(entries) {
        if !IsObject(entries)
            return []

        clusterMembers := Map()
        for index, entry in entries {
            if !IsObject(entry) || (entry.HasOwnProp("regex") && entry.regex)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            key := this.TranscriptAutocorrectReplacementClusterKey(entry.HasOwnProp("replacement") ? entry.replacement : "")
            if (key = "")
                continue
            if !clusterMembers.Has(key)
                clusterMembers[key] := []
            clusterMembers[key].Push(index)
        }

        for key, indexes in clusterMembers {
            if (indexes.Length < 2)
                continue

            safeIndexes := []
            for index in indexes {
                entry := entries[index]
                groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
                if (groupId = "") {
                    safeIndexes.Push(index)
                    continue
                }
                mixed := false
                for other in entries {
                    if !IsObject(other)
                        continue
                    otherGroupId := other.HasOwnProp("groupId") ? Trim(other.groupId) : ""
                    if (otherGroupId != groupId)
                        continue
                    otherKey := this.TranscriptAutocorrectReplacementClusterKey(
                        other.HasOwnProp("replacement") ? other.replacement : "")
                    if (otherKey != "" && otherKey != key) {
                        mixed := true
                        break
                    }
                }
                if !mixed
                    safeIndexes.Push(index)
            }
            if (safeIndexes.Length < 2)
                continue

            groupId := ""
            lemma := ""
            for index in safeIndexes {
                entry := entries[index]
                currentId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
                if (currentId != "" && groupId = "")
                    groupId := currentId
                replacement := Trim(entry.HasOwnProp("replacement") ? entry.replacement : "")
                if (replacement = "")
                    continue
                if (lemma = "") {
                    lemma := replacement
                    continue
                }
                if this.TranscriptAutocorrectIsFixedCasingReplacement(replacement)
                    lemma := replacement
            }
            if (groupId = "")
                groupId := this.TranscriptAutocorrectReplacementClusterGroupId(key)
            if (groupId = "")
                continue
            if (lemma = "")
                lemma := key

            for index in safeIndexes {
                entries[index].groupId := groupId
                entries[index].groupLemma := lemma
            }
        }
        return entries
    }

    static SortLocaleStrings(values) {
        if !IsObject(values) || values.Length < 2
            return IsObject(values) ? values : []

        n := values.Length
        loop n - 1 {
            i := A_Index
            j := i + 1
            while (j <= n) {
                if (StrCompare(values[j], values[i], "Locale") < 0) {
                    temp := values[i]
                    values[i] := values[j]
                    values[j] := temp
                }
                j += 1
            }
        }
        return values
    }

    static CompareTranscriptAutocorrectEntriesLocale(left, right) {
        leftSource := IsObject(left) && left.HasOwnProp("source") ? left.source : ""
        rightSource := IsObject(right) && right.HasOwnProp("source") ? right.source : ""
        cmp := StrCompare(this.TranscriptAutocorrectDisplaySortKey(leftSource), this.TranscriptAutocorrectDisplaySortKey(rightSource), "Locale")
        if (cmp != 0)
            return cmp
        leftReplacement := IsObject(left) && left.HasOwnProp("replacement") ? left.replacement : ""
        rightReplacement := IsObject(right) && right.HasOwnProp("replacement") ? right.replacement : ""
        return StrCompare(this.TranscriptAutocorrectDisplaySortKey(leftReplacement), this.TranscriptAutocorrectDisplaySortKey(rightReplacement), "Locale")
    }

    static SortTranscriptAutocorrectEntriesLocale(entries) {
        if !IsObject(entries) || entries.Length < 2
            return IsObject(entries) ? entries : []

        n := entries.Length
        loop n - 1 {
            i := A_Index
            j := i + 1
            while (j <= n) {
                if (this.CompareTranscriptAutocorrectEntriesLocale(entries[j], entries[i]) < 0) {
                    temp := entries[i]
                    entries[i] := entries[j]
                    entries[j] := temp
                }
                j += 1
            }
        }
        return entries
    }

    static TranscriptAutocorrectGroupSortKey(entry) {
        if !IsObject(entry)
            return ""
        if entry.HasOwnProp("groupLemma") && entry.groupLemma != ""
            return entry.groupLemma
        if entry.HasOwnProp("replacement") && entry.replacement != ""
            return entry.replacement
        return entry.HasOwnProp("source") ? entry.source : ""
    }

    static SortTranscriptAutocorrectGroupIds(groupIds, grouped) {
        if !IsObject(groupIds) || groupIds.Length < 2 || !IsObject(grouped)
            return groupIds

        n := groupIds.Length
        loop n - 1 {
            i := A_Index
            j := i + 1
            while (j <= n) {
                leftKey := grouped.Has(groupIds[i]) && grouped[groupIds[i]].Length
                    ? this.TranscriptAutocorrectGroupSortKey(grouped[groupIds[i]][1])
                    : groupIds[i]
                rightKey := grouped.Has(groupIds[j]) && grouped[groupIds[j]].Length
                    ? this.TranscriptAutocorrectGroupSortKey(grouped[groupIds[j]][1])
                    : groupIds[j]
                if (StrCompare(rightKey, leftKey, "Locale") < 0) {
                    temp := groupIds[i]
                    groupIds[i] := groupIds[j]
                    groupIds[j] := temp
                }
                j += 1
            }
        }
        return groupIds
    }

    static TranscriptAutocorrectDisplaySortKey(value) {
        ; Keep leading punctuation/quotes so system-like locale order puts «..." before letters.
        value := Trim(value ?? "")
        value := StrLower(StrReplace(value, "ё", "е"))
        return value
    }

    static TranscriptAutocorrectEntryDisplaySortKey(entry) {
        if !IsObject(entry)
            return ""
        if entry.HasOwnProp("groupId") && entry.groupId != ""
            return this.TranscriptAutocorrectDisplaySortKey(this.TranscriptAutocorrectGroupSortKey(entry))
        source := entry.HasOwnProp("source") ? entry.source : ""
        return this.TranscriptAutocorrectDisplaySortKey(source)
    }

    static SortTranscriptAutocorrectEntriesForDisplay(entries) {
        if !IsObject(entries) || entries.Length = 0
            return IsObject(entries) ? entries : []

        grouped := Map()
        groupOrder := []
        ungrouped := []
        for entry in entries {
            if !IsObject(entry)
                continue
            groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
            if (groupId = "") {
                ungrouped.Push(entry)
                continue
            }
            if !grouped.Has(groupId) {
                grouped[groupId] := []
                groupOrder.Push(groupId)
            }
            grouped[groupId].Push(entry)
        }

        for groupId, groupEntries in grouped
            this.SortTranscriptAutocorrectEntriesLocale(groupEntries)
        this.SortTranscriptAutocorrectEntriesLocale(ungrouped)

        blocks := []
        for groupId in groupOrder {
            groupEntries := grouped[groupId]
            blocks.Push({
                sortKey: this.TranscriptAutocorrectDisplaySortKey(this.TranscriptAutocorrectGroupSortKey(groupEntries[1])),
                entries: groupEntries
            })
        }
        for entry in ungrouped {
            blocks.Push({
                sortKey: this.TranscriptAutocorrectEntryDisplaySortKey(entry),
                entries: [entry]
            })
        }

        n := blocks.Length
        loop n - 1 {
            i := A_Index
            j := i + 1
            while (j <= n) {
                if (StrCompare(blocks[j].sortKey, blocks[i].sortKey, "Locale") < 0) {
                    temp := blocks[i]
                    blocks[i] := blocks[j]
                    blocks[j] := temp
                }
                j += 1
            }
        }

        sorted := []
        for block in blocks {
            for entry in block.entries
                sorted.Push(entry)
        }
        return sorted
    }

    static UpsertTranscriptAutocorrectFormGroup(pairs, flags := "i,w,p", groupLemma := "", topics := unset) {
        if !IsObject(pairs) || pairs.Length = 0
            return this.TranscriptAutocorrectResult(false, "Нет словоформ для сохранения.")

        options := this.TranscriptAutocorrectOptionsFromFlags(flags)
        typedLemma := Trim(groupLemma)
        foreignGroup := this.TranscriptAutocorrectIsFixedForeignReplacement(typedLemma)
        if !foreignGroup && pairs.Length > 0
            foreignGroup := this.TranscriptAutocorrectIsFixedForeignReplacement(
                pairs[1].HasOwnProp("replacement") ? pairs[1].replacement : "")

        if this.TranscriptAutocorrectIsQuotedSurface(typedLemma) {
            groupLemma := this.NormalizeTranscriptAutocorrectReplacementQuotes(typedLemma, options.typedCase)
        } else if foreignGroup {
            bareTyped := this.TranscriptAutocorrectStripWrappingQuotes(typedLemma)
            ; Abbreviations / digit brands (FIB-4, FODMAP, ЖКТ) title the spoiler themselves.
            ; Title-case Latin brands (MedElement) still use the Russian find base as the card title.
            if this.TranscriptAutocorrectIsFixedCasingReplacement(bareTyped)
                && (!RegExMatch(bareTyped, "(*UCP)\p{Ll}") || RegExMatch(bareTyped, "\d")) {
                groupLemma := bareTyped
            } else {
                ; Spoiler title = Title-Case Russian find base ("Медэлемент"), not the Latin brand.
                baseFind := ""
                for pair in pairs {
                    candidate := this.NormalizeTranscriptAutocorrectSource(pair.HasOwnProp("find") ? pair.find : "")
                    if (candidate = "")
                        continue
                    bare := this.TranscriptAutocorrectBareLemma(candidate)
                    if (bare = "")
                        continue
                    if (baseFind = "" || StrLen(bare) < StrLen(this.TranscriptAutocorrectBareLemma(baseFind)))
                        baseFind := bare
                }
                if (baseFind = "")
                    baseFind := this.TranscriptAutocorrectBareLemma(typedLemma)
                groupLemma := this.TranscriptAutocorrectListLemma(baseFind)
            }
        } else if options.typedCase {
            baseLemma := typedLemma != "" ? typedLemma : pairs[1].replacement
            groupLemma := this.NormalizeTranscriptAutocorrectReplacementKeepTyped(baseLemma)
        } else {
            baseLemma := typedLemma != "" ? typedLemma : pairs[1].replacement
            for pair in pairs {
                candidate := Trim(pair.HasOwnProp("replacement") ? pair.replacement : "")
                if (candidate = "")
                    continue
                if (this.TranscriptAutocorrectBareLemma(candidate) = "")
                    continue
                if (this.TranscriptAutocorrectBareLemma(baseLemma) = ""
                    || StrLen(this.TranscriptAutocorrectBareLemma(candidate))
                    < StrLen(this.TranscriptAutocorrectBareLemma(baseLemma)))
                    baseLemma := candidate
            }
            groupLemma := this.TranscriptAutocorrectListLemma(baseLemma)
        }
        groupId := this.TranscriptAutocorrectStemKey(groupLemma)
        if (groupId = "")
            groupId := this.TranscriptAutocorrectBareLemma(groupLemma)
        groupTopics := []
        explicitTopics := IsSet(topics)
        if explicitTopics {
            groupTopics := this.NormalizeTranscriptAutocorrectTopics(topics)
        }
        clusterKey := this.TranscriptAutocorrectReplacementClusterKey(
            typedLemma != "" ? typedLemma : groupLemma)
        if (clusterKey != "") {
            for entry in this.TranscriptAutocorrectEntries() {
                if !IsObject(entry) || (entry.HasOwnProp("regex") && entry.regex)
                    continue
                if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                    continue
                if (this.TranscriptAutocorrectReplacementClusterKey(entry.replacement) != clusterKey)
                    continue
                existingGroupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
                if (existingGroupId != "") {
                    groupId := existingGroupId
                    if (entry.HasOwnProp("groupLemma") && entry.groupLemma != "")
                        groupLemma := entry.groupLemma
                    if !explicitTopics {
                        existingTopics := this.NormalizeTranscriptAutocorrectTopics(
                            entry.HasOwnProp("topics") ? entry.topics : [])
                        if (existingTopics.Length > 0)
                            groupTopics := existingTopics
                    }
                    break
                }
            }
            if (groupId = "")
                groupId := this.TranscriptAutocorrectReplacementClusterGroupId(clusterKey)
        }

        entries := this.TranscriptAutocorrectEntries()
        byKey := Map()
        byGroupReplacement := Map()
        for index, entry in entries {
            key := this.TranscriptAutocorrectEntryKey(entry)
            if (key != "")
                byKey[key] := index
            groupReplacementKey := this.TranscriptAutocorrectGroupReplacementKey(entry)
            if (groupReplacementKey != "")
                byGroupReplacement[groupReplacementKey] := index
        }

        added := 0
        updated := 0
        skipped := 0
        for pair in pairs {
            entry := this.TranscriptAutocorrectEntry(pair.find, pair.replacement, options)
            if (entry.source = "" || entry.source = entry.replacement)
                continue
            ; Acronyms and fixed Latin brands always insert as typed (never "Fodmap").
            if this.TranscriptAutocorrectIsFixedCasingReplacement(entry.replacement)
                entry.preserveCase := false
            validation := this.ValidateTranscriptAutocorrectEntry(entry)
            if !validation.ok
                continue
            entry.groupId := groupId
            entry.groupLemma := groupLemma
            if explicitTopics || groupTopics.Length > 0
                entry.topics := this.CopyTranscriptAutocorrectTopics(groupTopics)
            key := this.TranscriptAutocorrectEntryKey(entry)
            groupReplacementKey := this.TranscriptAutocorrectGroupReplacementKey(entry)

            if byKey.Has(key) {
                entries[byKey[key]] := entry
                if (groupReplacementKey != "")
                    byGroupReplacement[groupReplacementKey] := byKey[key]
                updated += 1
                continue
            }

            if (groupReplacementKey != "" && byGroupReplacement.Has(groupReplacementKey)) {
                existingIndex := byGroupReplacement[groupReplacementKey]
                existing := entries[existingIndex]
                if (this.TranscriptAutocorrectEntryPreferenceScore(entry)
                    > this.TranscriptAutocorrectEntryPreferenceScore(existing)) {
                    oldKey := this.TranscriptAutocorrectEntryKey(existing)
                    entries[existingIndex] := entry
                    if (oldKey != "" && byKey.Has(oldKey))
                        byKey.Delete(oldKey)
                    byKey[key] := existingIndex
                    byGroupReplacement[groupReplacementKey] := existingIndex
                    updated += 1
                } else {
                    skipped += 1
                }
                continue
            }

            entries.Push(entry)
            byKey[key] := entries.Length
            if (groupReplacementKey != "")
                byGroupReplacement[groupReplacementKey] := entries.Length
            added += 1
        }

        ; Pull any older loose forms of the same stem / same target into the spoiler.
        for entry in entries {
            if !IsObject(entry)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            foreign := this.TranscriptAutocorrectIsFixedForeignReplacement(
                entry.HasOwnProp("replacement") ? entry.replacement : "")
            stem := foreign
                ? this.TranscriptAutocorrectStemKey(entry.source)
                : this.TranscriptAutocorrectStemKey(entry.replacement)
            if (stem = "")
                stem := this.TranscriptAutocorrectStemKey(entry.source)
            sameCluster := clusterKey != ""
                && this.TranscriptAutocorrectReplacementClusterKey(entry.replacement) = clusterKey
            if (stem = groupId || sameCluster) {
                entry.groupId := groupId
                entry.groupLemma := groupLemma
                if explicitTopics || groupTopics.Length > 0
                    entry.topics := this.CopyTranscriptAutocorrectTopics(groupTopics)
            }
        }

        entries := this.DeduplicateTranscriptAutocorrectEntries(entries)

        message := "Автоправки сохранены."
        if (added || updated || skipped)
            message := "Словоформы: +" added ", обновлено: " updated
                . (skipped ? ", пропущено (уже есть): " skipped : "") "."
        return this.SaveTranscriptAutocorrectEntries(entries, message, true)
    }

    static DefaultTranscriptAutocorrectOptions() {
        return {
            matchCase: false,
            wholeWord: true,
            regex: false,
            preserveCase: true,
            properCase: false,
            typedCase: false
        }
    }

    static TranscriptAutocorrectEntry(source, replacement, options := "") {
        groupId := IsObject(options) && options.HasOwnProp("groupId") ? options.groupId : ""
        groupLemma := IsObject(options) && options.HasOwnProp("groupLemma") ? options.groupLemma : ""
        topics := IsObject(options) && options.HasOwnProp("topics")
            ? this.CopyTranscriptAutocorrectTopics(options.topics)
            : []
        options := this.NormalizeTranscriptAutocorrectOptions(options)
        source := this.NormalizeTranscriptAutocorrectSource(source)
        if !options.regex {
            source := this.NormalizeTranscriptAutocorrectLetterCase(source)
            if !options.matchCase
                source := StrLower(source)
        }
        if options.typedCase {
            replacement := this.NormalizeTranscriptAutocorrectReplacementKeepTyped(replacement)
            options.properCase := false
        } else {
            replacement := this.NormalizeTranscriptAutocorrectReplacement(replacement)
            if options.properCase {
                replacement := this.TranscriptAutocorrectProperCaseReplacement(replacement)
                options.preserveCase := false
            } else if !options.regex && !options.matchCase {
                replacement := this.TranscriptAutocorrectCanonicalReplacement(source, replacement)
            }
        }
        entry := {
            source: source,
            replacement: replacement,
            matchCase: options.matchCase,
            wholeWord: options.wholeWord,
            regex: options.regex,
            preserveCase: options.preserveCase,
            properCase: options.properCase,
            typedCase: options.typedCase,
            topics: topics
        }
        if (groupId != "") {
            entry.groupId := groupId
            entry.groupLemma := groupLemma
        }
        return entry
    }

    ; Name/city toggle: keep Title Case in the right column (Алматы, not алматы).
    static TranscriptAutocorrectProperCaseReplacement(replacement) {
        replacement := Trim(replacement ?? "")
        if (replacement = "")
            return replacement
        if this.TranscriptAutocorrectIsQuotedSurface(replacement)
            return this.NormalizeTranscriptAutocorrectReplacementQuotes(replacement)
        if this.TranscriptAutocorrectIsFixedCasingReplacement(replacement)
            return this.TranscriptAutocorrectStripWrappingQuotes(replacement)
        bare := this.TranscriptAutocorrectStripWrappingQuotes(replacement)
        bare := this.NormalizeTranscriptAutocorrectLetterCase(bare)
        return this.CapitalizeTranscriptStart(StrLower(bare))
    }

    static TranscriptAutocorrectCanonicalReplacement(source, replacement) {
        replacement := Trim(replacement ?? "")
        if (replacement = "")
            return replacement
        if this.TranscriptAutocorrectIsQuotedSurface(replacement)
            return this.NormalizeTranscriptAutocorrectReplacementQuotes(replacement)
        ; Keep ALL CAPS and non-Cyrillic surfaces (Raffaello, etc.).
        if !RegExMatch(replacement, "(*UCP)\p{Ll}") || !RegExMatch(replacement, "[А-Яа-яЁё]")
            return replacement
        return StrLower(this.NormalizeTranscriptAutocorrectLetterCase(replacement))
    }

    ; Main-list group titles: Title Case when unquoted, «Title» when quoted.
    ; Form rows themselves stay lowercase unless quoted (see WrapLike / CanonicalReplacement).
    static TranscriptAutocorrectListLemma(value) {
        value := Trim(value ?? "")
        if (value = "")
            return value
        if this.TranscriptAutocorrectIsQuotedSurface(value)
            return this.NormalizeTranscriptAutocorrectReplacementQuotes(value)
        if !RegExMatch(value, "(*UCP)\p{Ll}") || !RegExMatch(value, "[А-Яа-яЁё]")
            return value
        return this.CapitalizeTranscriptStart(StrLower(this.NormalizeTranscriptAutocorrectLetterCase(value)))
    }

    static NormalizeTranscriptAutocorrectOptions(options := "") {
        defaults := this.DefaultTranscriptAutocorrectOptions()
        if !IsObject(options)
            return defaults

        properCase := options.HasOwnProp("properCase") ? !!options.properCase : defaults.properCase
        typedCase := options.HasOwnProp("typedCase") ? !!options.typedCase : defaults.typedCase
        preserveCase := options.HasOwnProp("preserveCase") ? !!options.preserveCase : defaults.preserveCase
        if properCase {
            preserveCase := false
            typedCase := false
        }
        if typedCase
            properCase := false

        return {
            matchCase: options.HasOwnProp("matchCase") ? !!options.matchCase : defaults.matchCase,
            wholeWord: options.HasOwnProp("wholeWord") ? !!options.wholeWord : defaults.wholeWord,
            regex: options.HasOwnProp("regex") ? !!options.regex : defaults.regex,
            preserveCase: preserveCase,
            properCase: properCase,
            typedCase: typedCase
        }
    }

    static TranscriptAutocorrectOptionsFromFlags(flags) {
        flags := StrLower(Trim(flags))
        if (flags = "")
            return this.DefaultTranscriptAutocorrectOptions()

        properCase := this.TranscriptAutocorrectHasFlag(flags, "n")
        typedCase := this.TranscriptAutocorrectHasFlag(flags, "t")
        preserveCase := this.TranscriptAutocorrectHasFlag(flags, "p")
        if properCase {
            preserveCase := false
            typedCase := false
        }
        if typedCase
            properCase := false

        return {
            matchCase: this.TranscriptAutocorrectHasFlag(flags, "c"),
            wholeWord: this.TranscriptAutocorrectHasFlag(flags, "w"),
            regex: this.TranscriptAutocorrectHasFlag(flags, "r"),
            preserveCase: preserveCase,
            properCase: properCase,
            typedCase: typedCase
        }
    }

    static TranscriptAutocorrectHasFlag(flags, flag) {
        for part in StrSplit(flags, ",") {
            if (Trim(part) = flag)
                return true
        }
        return false
    }

    static TranscriptAutocorrectFlags(entry) {
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        flags := [entry.matchCase ? "c" : "i"]
        if entry.wholeWord
            flags.Push("w")
        if entry.regex
            flags.Push("r")
        if entry.preserveCase
            flags.Push("p")
        if entry.HasOwnProp("properCase") && entry.properCase
            flags.Push("n")
        if entry.HasOwnProp("typedCase") && entry.typedCase
            flags.Push("t")
        return this.JoinText(flags, ",")
    }

    static TranscriptAutocorrectModeLabel(entry) {
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        labels := [entry.matchCase ? "учитывать регистр" : "любой регистр"]
        labels.Push(entry.wholeWord ? "слово целиком" : "любой фрагмент")
        if entry.regex
            labels.Push("regex")
        if entry.preserveCase && !entry.matchCase
            labels.Push("сохранить регистр")
        return this.JoinText(labels, ", ")
    }

    static TranscriptAutocorrectEntryKey(entry) {
        if !IsObject(entry) || !entry.HasOwnProp("source")
            return ""

        entry := this.TranscriptAutocorrectEntry(entry.source, entry.HasOwnProp("replacement") ? entry.replacement : "",
        entry)
        source := entry.source
        if (source = "")
            return ""

        if !entry.matchCase {
            source := StrLower(source)
            source := StrReplace(source, "ё", "е")
        }
        return (entry.regex ? "r" : "l") "|" (entry.matchCase ? "c" : "i") "|" (entry.wholeWord ? "w" : "a") "|" source
    }

    static TranscriptAutocorrectSourceKey(value) {
        value := StrLower(this.NormalizeTranscriptAutocorrectSource(value))
        value := StrReplace(value, "ё", "е")
        return RegExReplace(value, "\s+", " ")
    }

    static TranscriptAutocorrectGroupReplacementKey(entry) {
        if !IsObject(entry)
            return ""
        groupId := entry.HasOwnProp("groupId") ? Trim(entry.groupId) : ""
        if (groupId = "")
            return ""
        sourceKey := this.TranscriptAutocorrectSourceKey(entry.HasOwnProp("source") ? entry.source : "")
        if (sourceKey = "")
            return ""
        replacementKey := this.TranscriptAutocorrectBareLemma(entry.HasOwnProp("replacement") ? entry.replacement : "")
        if (replacementKey = "")
            return ""
        flags := this.TranscriptAutocorrectFlags(entry)
        ; Include source so Cyrillic→fixed-Latin paradigms (медэлемент/медэлементами → MedElement)
        ; keep every find form instead of collapsing to one row.
        return groupId "|" flags "|" sourceKey "|" replacementKey
    }

    ; Prefer typo→lemma rules over identity wraps (глюконил→«Глюконил») when both map to the same form.
    static TranscriptAutocorrectEntryPreferenceScore(entry) {
        if !IsObject(entry)
            return 0
        sourceKey := this.TranscriptAutocorrectBareLemma(entry.HasOwnProp("source") ? entry.source : "")
        replacementKey := this.TranscriptAutocorrectBareLemma(entry.HasOwnProp("replacement") ? entry.replacement : "")
        if (sourceKey = "" || replacementKey = "")
            return 0
        if (sourceKey = replacementKey)
            return 1
        return 10 + StrLen(sourceKey)
    }

    static DeduplicateTranscriptAutocorrectEntries(entries) {
        if !IsObject(entries)
            return []

        entries := this.AssignTranscriptAutocorrectGroups(entries)
        normalized := []
        bySource := Map()
        byGroupReplacement := Map()

        for entry in entries {
            if !IsObject(entry) || !entry.HasOwnProp("source")
                continue

            groupId := entry.HasOwnProp("groupId") ? entry.groupId : ""
            groupLemma := entry.HasOwnProp("groupLemma") ? entry.groupLemma : ""
            entry := this.TranscriptAutocorrectEntry(entry.source, entry.HasOwnProp("replacement") ? entry.replacement :
                "", entry)
            if (groupId != "") {
                entry.groupId := groupId
                entry.groupLemma := groupLemma != "" ? groupLemma : entry.replacement
            }

            sourceKey := this.TranscriptAutocorrectEntryKey(entry)
            if (entry.source = "" || sourceKey = "")
                continue

            validation := this.ValidateTranscriptAutocorrectEntry(entry)
            if !validation.ok
                continue

            groupReplacementKey := this.TranscriptAutocorrectGroupReplacementKey(entry)
            if bySource.Has(sourceKey) {
                existingIndex := bySource[sourceKey]
                if (this.TranscriptAutocorrectEntryPreferenceScore(entry)
                    >= this.TranscriptAutocorrectEntryPreferenceScore(normalized[existingIndex])) {
                    oldGroupKey := this.TranscriptAutocorrectGroupReplacementKey(normalized[existingIndex])
                    normalized[existingIndex] := entry
                    if (oldGroupKey != "" && byGroupReplacement.Has(oldGroupKey)
                        && byGroupReplacement[oldGroupKey] = existingIndex)
                        byGroupReplacement.Delete(oldGroupKey)
                    if (groupReplacementKey != "")
                        byGroupReplacement[groupReplacementKey] := existingIndex
                }
                continue
            }

            if (groupReplacementKey != "" && byGroupReplacement.Has(groupReplacementKey)) {
                existingIndex := byGroupReplacement[groupReplacementKey]
                if (this.TranscriptAutocorrectEntryPreferenceScore(entry)
                    > this.TranscriptAutocorrectEntryPreferenceScore(normalized[existingIndex])) {
                    oldSourceKey := this.TranscriptAutocorrectEntryKey(normalized[existingIndex])
                    normalized[existingIndex] := entry
                    if (oldSourceKey != "" && bySource.Has(oldSourceKey))
                        bySource.Delete(oldSourceKey)
                    bySource[sourceKey] := existingIndex
                    byGroupReplacement[groupReplacementKey] := existingIndex
                }
                continue
            }

            normalized.Push(entry)
            bySource[sourceKey] := normalized.Length
            if (groupReplacementKey != "")
                byGroupReplacement[groupReplacementKey] := normalized.Length
        }

        return normalized
    }

    static MergeTranscriptAutocorrectEntry(entries, entry) {
        entries := this.AssignTranscriptAutocorrectGroups(IsObject(entries) ? entries : [])
        entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
        if entry.HasOwnProp("groupId") && entry.groupId != "" {
            ; keep provided group
        } else {
            for existing in entries {
                if !IsObject(existing)
                    continue
                if !(existing.HasOwnProp("groupId") && existing.groupId != "")
                    continue
                stem := this.TranscriptAutocorrectStemKey(entry.replacement)
                if (stem = "")
                    stem := this.TranscriptAutocorrectStemKey(entry.source)
                if (stem != "" && stem = existing.groupId) {
                    entry.groupId := existing.groupId
                    entry.groupLemma := existing.HasOwnProp("groupLemma") && existing.groupLemma != ""
                        ? existing.groupLemma
                        : existing.replacement
                    break
                }
            }
        }

        if !(entry.HasOwnProp("groupId") && entry.groupId != "") {
            clusterKey := this.TranscriptAutocorrectReplacementClusterKey(entry.replacement)
            if (clusterKey != "") {
                matchIndexes := []
                sharedGroupId := ""
                sharedLemma := ""
                for index, existing in entries {
                    if !IsObject(existing) || (existing.HasOwnProp("regex") && existing.regex)
                        continue
                    if this.TranscriptAutocorrectIsSystemGroupId(existing.HasOwnProp("groupId") ? existing.groupId : "")
                        continue
                    if (this.TranscriptAutocorrectReplacementClusterKey(existing.replacement) != clusterKey)
                        continue
                    matchIndexes.Push(index)
                    existingGroupId := existing.HasOwnProp("groupId") ? Trim(existing.groupId) : ""
                    if (existingGroupId != "" && sharedGroupId = "")
                        sharedGroupId := existingGroupId
                    if (sharedLemma = "")
                        sharedLemma := Trim(existing.replacement)
                    if this.TranscriptAutocorrectIsFixedCasingReplacement(existing.replacement)
                        sharedLemma := existing.replacement
                }
                if (matchIndexes.Length > 0) {
                    if (sharedGroupId = "")
                        sharedGroupId := this.TranscriptAutocorrectReplacementClusterGroupId(clusterKey)
                    if (sharedLemma = "")
                        sharedLemma := entry.replacement
                    if this.TranscriptAutocorrectIsFixedCasingReplacement(entry.replacement)
                        sharedLemma := entry.replacement
                    if (sharedGroupId != "") {
                        entry.groupId := sharedGroupId
                        entry.groupLemma := sharedLemma
                        for index in matchIndexes {
                            entries[index].groupId := sharedGroupId
                            entries[index].groupLemma := sharedLemma
                        }
                    }
                }
            }
        }

        key := this.TranscriptAutocorrectEntryKey(entry)
        groupReplacementKey := this.TranscriptAutocorrectGroupReplacementKey(entry)

        for index, existing in entries {
            existingKey := this.TranscriptAutocorrectEntryKey(existing)
            if (existingKey = key) {
                if (existing.HasOwnProp("groupId") && existing.groupId != "") {
                    entry.groupId := existing.groupId
                    entry.groupLemma := existing.HasOwnProp("groupLemma") ? existing.groupLemma : ""
                }
                entries[index] := entry
                return { entries: entries, entry: entry, updated: true, skipped: false }
            }
        }

        if (groupReplacementKey != "") {
            for index, existing in entries {
                if (this.TranscriptAutocorrectGroupReplacementKey(existing) != groupReplacementKey)
                    continue
                if (this.TranscriptAutocorrectEntryPreferenceScore(entry)
                    > this.TranscriptAutocorrectEntryPreferenceScore(existing)) {
                    if (existing.HasOwnProp("groupId") && existing.groupId != "") {
                        entry.groupId := existing.groupId
                        entry.groupLemma := existing.HasOwnProp("groupLemma") ? existing.groupLemma : ""
                    }
                    entries[index] := entry
                    return { entries: entries, entry: entry, updated: true, skipped: false }
                }
                return { entries: entries, entry: existing, updated: false, skipped: true }
            }
        }

        entries.Push(entry)
        entries := this.AssignTranscriptAutocorrectGroups(entries)
        return { entries: entries, entry: entry, updated: false, skipped: false }
    }

    static EnsureTranscriptAutocorrectRulesFile() {
        DirCreate(AppPaths.UserDataDir())
        path := this.TranscriptAutocorrectRulesPath()
        bundledMigrationId := "starter_rules_v1"
        if !FileExist(path) {
            defaults := this.DefaultTranscriptAutocorrectEntries()
            this.WriteTranscriptAutocorrectEntries(defaults)
            if FileExist(AppPaths.TranscriptAutocorrectDefaultsPath())
                this.MarkTranscriptAutocorrectMigration(bundledMigrationId)
            this.MarkTranscriptAutocorrectMigration("official_toponyms_20260603")
            this.MarkTranscriptAutocorrectMigration("conditional_double_by_20260804")
            this.MarkTranscriptAutocorrectMigration("literal_hygiene_20260729")
            this.MarkTranscriptAutocorrectMigration("unique_forms_20260803")
            this.MarkTranscriptAutocorrectMigration("display_case_20260804")
            this.MarkTranscriptAutocorrectMigration("display_case_20260804b")
            this.MarkTranscriptAutocorrectMigration("display_case_title_20260804")
            this.MarkTranscriptAutocorrectMigration("display_case_lower_20260804")
            this.MarkTranscriptAutocorrectMigration("display_case_list_title_20260804")
            this.MarkTranscriptAutocorrectMigration("system_group_20260804")
            this.MarkTranscriptAutocorrectMigration("foreign_form_groups_20260804")
            this.MarkTranscriptAutocorrectMigration("replacement_clusters_20260805")
            this.MarkTranscriptAutocorrectMigration("system_lemma_useful_20260805")
            return path
        }

        this.EnsureTranscriptAutocorrectMigration(
            "official_toponyms_20260603",
            [{ source: "Алма-Ата", replacement: "Алматы" }]
        )
        this.EnsureTranscriptAutocorrectMigration(
            "conditional_double_by_20260804",
            [{ source: "(бы)\s+(\p{L}+)\s+бы", replacement: "$1 $2", wholeWord: true, regex: true, preserveCase: false }]
        )
        this.EnsureTranscriptAutocorrectRetirementMigration("literal_hygiene_20260729")
        this.EnsureTranscriptAutocorrectUniquenessMigration("unique_forms_20260803")
        this.EnsureTranscriptAutocorrectDisplayCaseMigration("display_case_20260804")
        this.EnsureTranscriptAutocorrectDisplayCaseMigration("display_case_20260804b")
        this.EnsureTranscriptAutocorrectDisplayCaseMigration("display_case_title_20260804")
        this.EnsureTranscriptAutocorrectDisplayCaseMigration("display_case_lower_20260804")
        this.EnsureTranscriptAutocorrectDisplayCaseMigration("display_case_list_title_20260804")
        this.EnsureTranscriptAutocorrectSystemGroupMigration("system_group_20260804")
        this.EnsureTranscriptAutocorrectForeignFormGroupsMigration("foreign_form_groups_20260804")
        this.EnsureTranscriptAutocorrectReplacementClustersMigration("replacement_clusters_20260805")
        this.EnsureTranscriptAutocorrectSystemLemmaMigration("system_lemma_useful_20260805")
        this.MergeBundledTranscriptAutocorrectEntries(path, bundledMigrationId)
        return path
    }

    static MergeBundledTranscriptAutocorrectEntries(path, migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") = "1")
            return

        bundled := this.BundledTranscriptAutocorrectEntries()
        if !bundled.Length
            return

        current := this.ParseTranscriptAutocorrectEntries(FileRead(path, "UTF-8"))
        sourceKeys := Map()
        for entry in current {
            if !entry.regex
                sourceKeys[this.TranscriptAutocorrectSourceKey(entry.source)] := true
        }
        previousCount := current.Length
        for entry in bundled {
            key := this.TranscriptAutocorrectSourceKey(entry.source)
            if sourceKeys.Has(key)
                continue
            sourceKeys[key] := true
            current.Push(entry)
        }
        if (current.Length > previousCount)
            this.WriteTranscriptAutocorrectEntries(current)
        this.MarkTranscriptAutocorrectMigration(migrationId)
    }

    static EnsureTranscriptAutocorrectReplacementClustersMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        this.MarkTranscriptAutocorrectMigration(migrationId)
        entries := this.TranscriptAutocorrectEntries(false)
        clustered := this.AssignTranscriptAutocorrectGroups(entries)
        this.WriteTranscriptAutocorrectEntries(clustered)
        return true
    }

    static EnsureTranscriptAutocorrectSystemLemmaMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        this.MarkTranscriptAutocorrectMigration(migrationId)
        entries := this.TranscriptAutocorrectEntries(false)
        lemma := this.TranscriptAutocorrectSystemGroupLemma()
        changed := false
        for entry in entries {
            if !IsObject(entry)
                continue
            if !this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            if (entry.HasOwnProp("groupLemma") && entry.groupLemma = lemma)
                continue
            entry.groupLemma := lemma
            changed := true
        }
        if changed
            this.WriteTranscriptAutocorrectEntries(entries)
        return changed
    }

    static EnsureTranscriptAutocorrectSystemGroupMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        entries := this.TranscriptAutocorrectEntries(false)
        tagged := this.AttachTranscriptAutocorrectSystemGroups(entries)
        this.WriteTranscriptAutocorrectEntries(tagged)
        this.MarkTranscriptAutocorrectMigration(migrationId)
        return true
    }

    static EnsureTranscriptAutocorrectForeignFormGroupsMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        ; Mark first so nested Ensure/Upsert reads cannot re-enter this migration.
        this.MarkTranscriptAutocorrectMigration(migrationId)

        entries := this.TranscriptAutocorrectEntries(false)
        stemCounts := Map()
        for entry in entries {
            if !IsObject(entry) || (entry.HasOwnProp("regex") && entry.regex)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            if !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.source)
                continue
            if !this.TranscriptAutocorrectIsFixedForeignReplacement(entry.replacement)
                continue
            stem := this.TranscriptAutocorrectStemKey(entry.source)
            if (stem = "")
                continue
            stemCounts[stem] := stemCounts.Has(stem) ? stemCounts[stem] + 1 : 1
        }

        expandedAny := false
        for entry in entries {
            if !IsObject(entry) || (entry.HasOwnProp("regex") && entry.regex)
                continue
            if this.TranscriptAutocorrectIsSystemGroupId(entry.HasOwnProp("groupId") ? entry.groupId : "")
                continue
            if !this.TranscriptAutocorrectIsSingleCyrillicWord(entry.source)
                continue
            if !this.TranscriptAutocorrectIsFixedForeignReplacement(entry.replacement)
                continue
            stem := this.TranscriptAutocorrectStemKey(entry.source)
            if (stem = "" || (stemCounts.Has(stem) && stemCounts[stem] >= 2))
                continue

            pairs := this.ProposeTranscriptAutocorrectWordForms(entry.source, entry.replacement)
            if !IsObject(pairs) || pairs.Length < 2
                continue

            flags := this.TranscriptAutocorrectFlags(entry)
            result := this.UpsertTranscriptAutocorrectFormGroup(pairs, flags, entry.replacement)
            if IsObject(result) && result.ok
                expandedAny := true
        }

        return expandedAny
    }

    static EnsureTranscriptAutocorrectDisplayCaseMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        ; Parse the file directly so rows filtered on normal load are still rewritten.
        path := this.TranscriptAutocorrectRulesPath()
        rawEntries := []
        currentGroupId := ""
        currentGroupLemma := ""
        try content := FileRead(path, "UTF-8")
        catch
            content := ""
        for rawLine in StrSplit(content, "`n", "`r") {
            line := StrReplace(rawLine, Chr(0xFEFF))
            trimmed := Trim(line)
            if RegExMatch(trimmed, "i)^;#group\s+id=(\S+)\s+lemma=(.*)$", &groupMatch) {
                currentGroupId := Trim(groupMatch[1])
                currentGroupLemma := Trim(groupMatch[2])
                continue
            }
            if (trimmed = ";#endgroup") {
                currentGroupId := ""
                currentGroupLemma := ""
                continue
            }
            entry := this.ParseTranscriptAutocorrectLine(rawLine)
            if !IsObject(entry)
                continue
            if (currentGroupId != "") {
                entry.groupId := currentGroupId
                entry.groupLemma := currentGroupLemma
            }
            rawEntries.Push(entry)
        }

        rewritten := []
        for entry in rawEntries {
            if !IsObject(entry)
                continue
            next := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
            if (next.source = "" || next.replacement = "" || next.source = next.replacement)
                continue
            if (entry.HasOwnProp("groupId") && entry.groupId != "") {
                next.groupId := entry.groupId
                lemma := entry.HasOwnProp("groupLemma") ? entry.groupLemma : ""
                if this.TranscriptAutocorrectIsQuotedSurface(lemma)
                    next.groupLemma := this.NormalizeTranscriptAutocorrectReplacement(lemma)
                else
                    next.groupLemma := this.TranscriptAutocorrectListLemma(
                        lemma != "" ? lemma : next.replacement)
            }
            rewritten.Push(next)
        }

        rewritten := this.AssignTranscriptAutocorrectGroups(rewritten)
        this.WriteTranscriptAutocorrectEntries(rewritten)
        this.MarkTranscriptAutocorrectMigration(migrationId)
        return true
    }

    static EnsureTranscriptAutocorrectUniquenessMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        current := this.TranscriptAutocorrectEntries(false)
        beforeCount := current.Length
        deduped := this.DeduplicateTranscriptAutocorrectEntries(current)
        this.WriteTranscriptAutocorrectEntries(deduped)
        this.MarkTranscriptAutocorrectMigration(migrationId)
        return deduped.Length != beforeCount
    }

    static EnsureTranscriptAutocorrectRetirementMigration(migrationId) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        retiredKeys := Map()
        for source in this.RetiredTranscriptAutocorrectSources() {
            key := this.TranscriptAutocorrectSourceKey(source)
            if (key != "")
                retiredKeys[key] := true
        }

        current := this.TranscriptAutocorrectEntries(false)
        kept := []
        removed := 0
        for entry in current {
            sourceKey := this.TranscriptAutocorrectSourceKey(entry.source)
            if retiredKeys.Has(sourceKey) {
                removed += 1
                continue
            }
            kept.Push(entry)
        }

        if (removed > 0)
            this.WriteTranscriptAutocorrectEntries(kept)

        this.MarkTranscriptAutocorrectMigration(migrationId)
        return removed > 0
    }

    static EnsureTranscriptAutocorrectMigration(migrationId, entries) {
        if (IniRead(this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId, "0") =
        "1")
            return false

        current := this.TranscriptAutocorrectEntries(false)
        currentKeys := Map()
        for entry in current
            currentKeys[this.TranscriptAutocorrectEntryKey(entry)] := true

        lines := ""
        added := 0
        for entry in entries {
            entry := this.TranscriptAutocorrectEntry(entry.source, entry.replacement, entry)
            key := this.TranscriptAutocorrectEntryKey(entry)
            if (key = "" || currentKeys.Has(key))
                continue

            validation := this.ValidateTranscriptAutocorrectEntry(entry)
            if !validation.ok
                continue

            currentKeys[key] := true
            lines .= entry.source " => " entry.replacement "`t[" this.TranscriptAutocorrectFlags(entry) "]`r`n"
            added += 1
        }

        if (lines != "") {
            path := this.TranscriptAutocorrectRulesPath()
            try content := FileRead(path, "UTF-8")
            catch
                content := ""
            prefix := content != "" && !RegExMatch(content, "(\r\n|\n|\r)$") ? "`r`n" : ""
            FileAppend(prefix lines, path, "UTF-8")
            this.InvalidateTranscriptAutocorrectCaches()
        }

        this.MarkTranscriptAutocorrectMigration(migrationId)
        return added > 0
    }

    static MarkTranscriptAutocorrectMigration(migrationId) {
        IniWrite("1", this.SettingsPath(), this.settingsSection, "transcriptAutocorrectMigration." migrationId)
    }

    static WriteTranscriptAutocorrectEntries(entries) {
        text := ""
        normalized := this.SortTranscriptAutocorrectEntriesForDisplay(
            this.DeduplicateTranscriptAutocorrectEntries(IsObject(entries) ? entries : []))
        currentGroupId := ""
        for entry in normalized {
            groupId := entry.HasOwnProp("groupId") ? entry.groupId : ""
            if (groupId != currentGroupId) {
                if (currentGroupId != "")
                    text .= ";#endgroup`r`n"
                currentGroupId := groupId
                if (groupId != "") {
                    lemma := entry.HasOwnProp("groupLemma") && entry.groupLemma != ""
                        ? entry.groupLemma
                        : entry.replacement
                    topicsText := this.TranscriptAutocorrectTopicsText(
                        entry.HasOwnProp("topics") ? entry.topics : [])
                    text .= ";#group id=" groupId " lemma=" lemma
                    if (topicsText != "")
                        text .= " topics=" topicsText
                    text .= "`r`n"
                }
            }
            line := entry.source " => " entry.replacement "`t[" this.TranscriptAutocorrectFlags(entry) "]"
            if (groupId = "") {
                topicsText := this.TranscriptAutocorrectTopicsText(
                    entry.HasOwnProp("topics") ? entry.topics : [])
                if (topicsText != "")
                    line .= "`ttopics=" topicsText
            }
            text .= line "`r`n"
        }
        if (currentGroupId != "")
            text .= ";#endgroup`r`n"

        if !AppUtil.WriteTextAtomic(this.TranscriptAutocorrectRulesPath(), text)
            throw Error("Не удалось записать файл.")
        this.transcriptAutocorrectRulesCache := ""
        this.transcriptAutocorrectRulesCacheRevision := ""
        this.CacheTranscriptAutocorrectEntries(normalized)
        return normalized
    }

    static TranscriptAutocorrectRulesRevision(buildIfMissing := true) {
        if buildIfMissing
            this.EnsureTranscriptAutocorrectRulesFile()

        path := this.TranscriptAutocorrectRulesPath()
        if !FileExist(path)
            return "missing"

        try return FileGetTime(path, "M")
        return "unreadable"
    }

    static CopyAutocorrectEntries(entries) {
        copy := []
        if IsObject(entries) {
            for entry in entries {
                if IsObject(entry) && entry.HasOwnProp("source") {
                    groupId := entry.HasOwnProp("groupId") ? entry.groupId : ""
                    groupLemma := entry.HasOwnProp("groupLemma") ? entry.groupLemma : ""
                    topics := this.CopyTranscriptAutocorrectTopics(entry.HasOwnProp("topics") ? entry.topics : [])
                    entry := this.TranscriptAutocorrectEntry(entry.source, entry.HasOwnProp("replacement") ? entry.replacement :
                        "", entry)
                    if (groupId != "") {
                        entry.groupId := groupId
                        entry.groupLemma := groupLemma
                    }
                    entry.topics := topics
                    copy.Push(entry)
                }
            }
        }
        return copy
    }

    static CopyAutocorrectRules(rules) {
        copy := []
        if IsObject(rules) {
            for rule in rules {
                if IsObject(rule) && rule.HasOwnProp("source") && rule.HasOwnProp("pattern") {
                    options := this.NormalizeTranscriptAutocorrectOptions(rule)
                    copy.Push({
                        source: rule.source,
                        replacement: rule.HasOwnProp("replacement") ? rule.replacement : "",
                        pattern: rule.pattern,
                        matchCase: options.matchCase,
                        wholeWord: options.wholeWord,
                        regex: options.regex,
                        preserveCase: options.preserveCase,
                        wordKey: rule.HasOwnProp("wordKey") ? rule.wordKey : "",
                        topics: this.CopyTranscriptAutocorrectTopics(rule.HasOwnProp("topics") ? rule.topics : [])
                    })
                }
            }
        }
        return copy
    }

    static TranscriptAutocorrectRulesPath() {
        return AppPaths.UserDataFile("transcript_autocorrect_rules.txt")
    }

    static BuiltInPunctuationCommaRules() {
        rules := []
        for item in [
            { connector: "но", title: "Перед «но»", description: "Союз противопоставления: встречаются, но редко." },
            { connector: "а", title: "Перед «а»", description: "Союз противопоставления: не большой, а маленький." },
            { connector: "однако", title: "Перед «однако»", description: "Вводный/противительный союз в середине фразы." },
            { connector: "зато", title: "Перед «зато»", description: "Противительный союз: устал, зато доволен." }
        ]
            rules.Push(this.PunctuationCommaRule(item.connector, "coordinate", item.title, item.description, "Союзы"))

        for item in [
            { connector: "что", title: "Перед «что»", description: "Придаточное изъяснительное: знаю, что это так." },
            { connector: "чтобы", title: "Перед «чтобы»", description: "Придаточное цели: сказал, чтобы пришли." },
            { connector: "если", title: "Перед «если»", description: "Условное придаточное: скажи, если будет время." },
            { connector: "когда", title: "Перед «когда»", description: "Временное придаточное: помню, когда это было." },
            { connector: "пока", title: "Перед «пока»", description: "Временное придаточное: подожди, пока закончу." },
            { connector: "хотя", title: "Перед «хотя»", description: "Уступительное: пойду, хотя устал." },
            { connector: "будто", title: "Перед «будто»", description: "Сравнительное/изъяснительное: кажется, будто шутит." },
            { connector: "словно", title: "Перед «словно»", description: "Сравнительное: звучит, словно шёпот." },
            { connector: "потому что", title: "Перед «потому что»", description: "Причина: ушёл, потому что устал." },
            { connector: "так как", title: "Перед «так как»", description: "Причина: остановились, так как было поздно." },
            { connector: "поскольку", title: "Перед «поскольку»", description: "Причина: отказались, поскольку не успели." },
            { connector: "как будто", title: "Перед «как будто»", description: "Сравнение: выглядит, как будто новый." },
            { connector: "прежде чем", title: "Перед «прежде чем»", description: "Время: подумай, прежде чем ответить." },
            { connector: "перед тем как", title: "Перед «перед тем как»", description: "Время: позвони, перед тем как уехать." },
            { connector: "после того как", title: "Перед «после того как»", description: "Время: уехал, после того как закончил." },
            { connector: "с тех пор как", title: "Перед «с тех пор как»", description: "Время: не видел, с тех пор как уехал." },
            { connector: "по мере того как", title: "Перед «по мере того как»", description: "Время/мера: менялся, по мере того как рос." },
            { connector: "в то время как", title: "Перед «в то время как»", description: "Сопоставление: работал, в то время как остальные ждали." },
            { connector: "тогда как", title: "Перед «тогда как»", description: "Сопоставление: согласился, тогда как другие отказались." },
            { connector: "несмотря на то что", title: "Перед «несмотря на то что»", description: "Уступка: пришёл, несмотря на то что болел." },
            { connector: "для того чтобы", title: "Перед «для того чтобы»", description: "Цель: остался, для того чтобы помочь." },
            { connector: "тем более что", title: "Перед «тем более что»", description: "Усиление причины: удобно, тем более что рядом." }
        ]
            rules.Push(this.PunctuationCommaRule(item.connector, "subordinate", item.title, item.description, "Придаточные"))

        for item in [
            { connector: "который", title: "Перед «который»" },
            { connector: "которая", title: "Перед «которая»" },
            { connector: "которое", title: "Перед «которое»" },
            { connector: "которые", title: "Перед «которые»" },
            { connector: "которого", title: "Перед «которого»" },
            { connector: "которой", title: "Перед «которой»" },
            { connector: "которому", title: "Перед «которому»" },
            { connector: "которым", title: "Перед «которым»" },
            { connector: "которыми", title: "Перед «которыми»" },
            { connector: "котором", title: "Перед «котором»" },
            { connector: "которых", title: "Перед «которых»" },
            { connector: "где", title: "Перед «где»", description: "Относительное: дом, где я живу." },
            { connector: "куда", title: "Перед «куда»", description: "Относительное: место, куда мы едем." },
            { connector: "откуда", title: "Перед «откуда»", description: "Относительное: город, откуда он приехал." }
        ] {
            description := item.HasOwnProp("description")
                ? item.description
                : "Определительное придаточное с относительным словом."
            rules.Push(this.PunctuationCommaRule(item.connector, "relative", item.title, description, "Относительные"))
        }

        rules.Push(this.PunctuationCommaRule("кто", "correlative", "После «тот / те» перед «кто»",
            "Определительное придаточное: те, кто участвовал.", "Относительные"))
        for connector in ["как", "сколько", "почему", "зачем"]
            rules.Push(this.PunctuationCommaRule(connector, "indirect_question", "Косвенный вопрос с «" connector "»",
                "Ставит запятую после глагола вопроса, памяти или понимания, когда дальше есть придаточное.", "Придаточные"))
        for connector in ["что ли", "не правда ли", "не так ли"]
            rules.Push(this.PunctuationCommaRule(connector, "question_tag", "Перед «" connector "» в конце вопроса",
                "Отделяет короткое уточнение в конце вопроса.", "Частицы и вводные слова"))
        for connector in ["во-первых", "во-вторых", "в-третьих", "в-четвёртых", "в-пятых"]
            rules.Push(this.PunctuationCommaRule(connector, "enumeration_intro", "После «" connector "»",
                "Отделяет вводное слово перед пунктом перечисления.", "Частицы и вводные слова"))
        rules.Push(this.PunctuationCommaRule("по-видимому", "sentence_intro", "После «по-видимому» в начале реплики",
            "Отделяет вводное слово перед обычным продолжением предложения.", "Частицы и вводные слова"))
        rules.Push(this.PunctuationCommaRule("по-моему", "recalled_opinion_intro", "«Помните, по-моему, говорили»",
            "Закрывает вводное «по-моему» после «помните / помнишь» перед глаголом обсуждения.", "Частицы и вводные слова"))
        for connector in ["к примеру", "например"]
            rules.Push(this.PunctuationCommaRule(connector, "example_intro", "Вводное «" connector "»",
                "Выделяет вводное сочетание в ясном контексте: я, " connector ", недавно ездил.", "Частицы и вводные слова"))
        rules.Push(this.PunctuationCommaRule("наоборот", "contrast_intro", "Вводное «наоборот»",
            "Ставит запятые в оценках вроде «мне, наоборот, нравится». Сохраняет «надеть наоборот».", "Частицы и вводные слова"))
        rules.Push(this.PunctuationCommaRule("пожалуйста", "polite_request", "«Пожалуйста» в просьбе",
            "Выделяет «пожалуйста» после глагола просьбы: подскажите, пожалуйста, где вход.", "Частицы и вводные слова"))
        return rules
    }

    static PunctuationCommaRule(connector, kind, title, description, category := "") {
        return {
            ruleId: "comma_before_" this.PunctuationRuleToken(connector) "_" kind "_clause",
            operation: "insert_comma_before_subordinate_connector",
            connector: connector,
            kind: kind,
            title: title,
            description: description,
            category: category,
            requiresSyntax: true
        }
    }

    static PunctuationCommaSettingId(ruleId) {
        return "punctuationComma__" ruleId
    }

    static PunctuationCommaRuleIdFromSettingId(settingId) {
        prefix := "punctuationComma__"
        if (InStr(settingId, prefix) != 1)
            return ""
        return SubStr(settingId, StrLen(prefix) + 1)
    }

    static PunctuationCommaDisabledPath() {
        return AppPaths.UserDataFile("punctuation_comma_disabled.txt")
    }

    static DisabledPunctuationCommaRuleIds() {
        path := this.PunctuationCommaDisabledPath()
        disabled := Map()
        if !FileExist(path)
            return disabled

        for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            ruleId := Trim(line)
            if (ruleId = "" || SubStr(ruleId, 1, 1) = "#")
                continue
            disabled[ruleId] := true
        }
        return disabled
    }

    static WriteDisabledPunctuationCommaRuleIds(disabled) {
        DirCreate(AppPaths.UserDataDir())
        lines := []
        if IsObject(disabled) {
            for ruleId, _ in disabled {
                ruleId := Trim(ruleId)
                if (ruleId != "")
                    lines.Push(ruleId)
            }
        }
        content := lines.Length ? this.JoinText(lines, "`r`n") "`r`n" : ""
        AppUtil.WriteTextAtomic(this.PunctuationCommaDisabledPath(), content)
    }

    static IsPunctuationCommaRuleEnabled(ruleId) {
        ruleId := Trim(ruleId)
        if (ruleId = "")
            return false
        return !this.DisabledPunctuationCommaRuleIds().Has(ruleId)
    }

    static SetPunctuationCommaRuleEnabled(ruleId, enabled) {
        ruleId := Trim(ruleId)
        if (ruleId = "")
            return this.PunctuationCommaResult(false, "Не удалось определить правило.")

        known := false
        for rule in this.BuiltInPunctuationCommaRules() {
            if (rule.ruleId = ruleId) {
                known := true
                break
            }
        }
        if !known
            return this.PunctuationCommaResult(false, "Неизвестное правило запятых.")

        disabled := this.DisabledPunctuationCommaRuleIds()
        if enabled {
            if disabled.Has(ruleId)
                disabled.Delete(ruleId)
        } else {
            disabled[ruleId] := true
        }
        try {
            this.WriteDisabledPunctuationCommaRuleIds(disabled)
            return this.PunctuationCommaResult(true, enabled ? "Правило включено." : "Правило отключено.")
        } catch as err {
            return this.PunctuationCommaResult(false, "Не удалось сохранить правило: " err.Message)
        }
    }

    static ResetPunctuationCommaRules() {
        try {
            this.WriteDisabledPunctuationCommaRuleIds(Map())
            return this.PunctuationCommaResult(true, "Правила запятых снова включены.")
        } catch as err {
            return this.PunctuationCommaResult(false, "Не удалось сбросить правила: " err.Message)
        }
    }

    static EnabledPunctuationCommaRules() {
        disabled := this.DisabledPunctuationCommaRuleIds()
        rules := []
        for rule in this.BuiltInPunctuationCommaRules() {
            if disabled.Has(rule.ruleId)
                continue
            rules.Push(rule)
        }
        return this.SortPunctuationCommaRulesByConnectorLength(rules)
    }

    static SortPunctuationCommaRulesByConnectorLength(rules) {
        if !IsObject(rules) || rules.Length < 2
            return rules
        sorted := []
        for rule in rules
            sorted.Push(rule)
        loop sorted.Length - 1 {
            i := A_Index
            loop sorted.Length - i {
                j := A_Index
                leftLen := StrLen(sorted[j].HasOwnProp("connector") ? sorted[j].connector : "")
                rightLen := StrLen(sorted[j + 1].HasOwnProp("connector") ? sorted[j + 1].connector : "")
                if (leftLen < rightLen) {
                    tmp := sorted[j]
                    sorted[j] := sorted[j + 1]
                    sorted[j + 1] := tmp
                }
            }
        }
        return sorted
    }

    static PunctuationCommaSummary() {
        rules := this.BuiltInPunctuationCommaRules()
        enabledCount := 0
        entries := []
        for rule in rules {
            enabled := this.IsPunctuationCommaRuleEnabled(rule.ruleId)
            if enabled
                enabledCount += 1
            entries.Push({
                ruleId: rule.ruleId,
                settingId: this.PunctuationCommaSettingId(rule.ruleId),
                connector: rule.connector,
                kind: rule.kind,
                title: rule.title,
                description: rule.description,
                category: rule.HasOwnProp("category") ? rule.category : "",
                enabled: enabled
            })
        }
        total := rules.Length
        if (total = 0)
            preview := "Список пуст."
        else if (enabledCount = total)
            preview := total " " this.RussianCountWord(total, "правило", "правила", "правил")
        else
            preview := enabledCount " из " total " включено"
        return {
            count: total,
            enabledCount: enabledCount,
            preview: preview,
            entries: entries
        }
    }

    static PunctuationCommaResult(ok, message) {
        summary := this.PunctuationCommaSummary()
        return {
            ok: ok,
            message: message,
            punctuationCommaCount: summary.count,
            punctuationCommaEnabledCount: summary.enabledCount,
            punctuationCommaPreview: summary.preview,
            punctuationCommaEntries: summary.entries
        }
    }

    static ApplyBuiltInPunctuationCommaRules(text, polishContext := "") {
        rules := IsObject(polishContext) && polishContext.HasOwnProp("punctuationCommaRules")
            ? polishContext.punctuationCommaRules
            : this.EnabledPunctuationCommaRules()
        if !IsObject(rules) || rules.Length = 0
            return text

        text := this.CleanupTranscriptText(text)
        rules := this.SortPunctuationCommaRulesByConnectorLength(rules)
        for rule in rules {
            if !IsObject(rule)
                continue
            if !rule.HasOwnProp("connector") || rule.connector = ""
                continue
            kind := rule.HasOwnProp("kind") ? rule.kind : "subordinate"
            switch kind {
                case "enumeration_intro":
                    pattern := "i)(^|[.!?…]\h+)(" this.PunctuationConnectorPattern(rule.connector) ")(?=\h+\p{L})"
                    text := RegExReplace(text, pattern, "$1$2,")
                case "sentence_intro":
                    if InStr(text, Chr(34)) || RegExMatch(text, "[«»„“”]")
                        continue
                    ; Avoid quoted mentions, list numbers and conjunctions: their syntax needs context.
                    start := "(^|[.!?…]\h+|^(?:Модератор|Интервьюер|Респондент):\h+)"
                    continuation := "(?=\h+(?!(?:и|а|но|или|либо|да)(?![\p{L}\p{N}_-]))\p{L})"
                    pattern := "i)" start "(" this.PunctuationConnectorPattern(rule.connector) ")" continuation
                    text := RegExReplace(text, pattern, "$1$2,")
                case "recalled_opinion_intro":
                    if InStr(text, Chr(34)) || RegExMatch(text, "[«»„“”]")
                        continue
                    ; «По-моему» can mean «как я хочу». Require both a recall prompt and a reporting verb.
                    start := "(^|[.!?…]\h+|^(?:Модератор|Интервьюер|Респондент):\h+)"
                    reporting := "(?:говорили|говорил|говорила|говорят|говорите|говоришь|обсуждали|обсуждал|обсуждала)"
                    pattern := "i)" start "((?:помните|помнишь),\h+" this.PunctuationConnectorPattern(rule.connector)
                        . ")(?=\h+" reporting "(?![\p{L}\p{N}_-]))"
                    text := RegExReplace(text, pattern, "$1$2,")
                case "example_intro":
                    if InStr(text, Chr(34)) || RegExMatch(text, "[«»„“”]")
                        continue
                    start := "(^|[.!?…]\h+|^(?:Модератор|Интервьюер|Респондент):\h+)"
                    subject := "(?:(?:а|но)\h+)?(?:я|мы|ты|вы|он|она|они|оно)"
                    example := this.PunctuationConnectorPattern(rule.connector)
                    ; An opening comma after a subject or «вот» already marks the example as an aside.
                    continuation := "(?=\h+(?!(?:сказать|из|для|по)(?![\p{L}\p{N}_-]))\p{L})"
                    text := RegExReplace(text, "i)" start "(" subject "|вот),\h*(" example ")" continuation, "$1$2, $3,")
                    ; With no opening comma, require an adverb that introduces the rest of the clause.
                    adverb := "(?:недавно|вчера|позавчера|сегодня|раньше|уже|часто|обычно|иногда)"
                    pattern := "i)" start "(" subject ")\h+(" example "),?(?=\h+" adverb "(?![\p{L}\p{N}_-]))"
                    text := RegExReplace(text, pattern, "$1$2, $3,")
                case "contrast_intro":
                    ; Require an explicit subject or experiencer and a clear evaluation.
                    ; «Надеть наоборот» describes the action itself. See Грамота.ру № 299818.
                    if !InStr(text, rule.connector)
                        continue
                    ; «Это» can also be the object in «читать это наоборот проще».
                    pronoun := "(?:я|ты|он|она|оно|мы|вы|они|мне|тебе|ему|ей|нам|вам|им)"
                    subject := "(?:" pronoun "|(?:у|для)\h+(?:меня|тебя|него|не[её]|нас|вас|них)"
                        . "|(?:^|(?<=[,.;:!?…])\h+|(?:что|если|но|а|и|же|ведь|да|нет|то|вот|зато|него|них|не[её]|меня|нас|вас|тебя|" pronoun ")\h+)это)"
                    evaluation := "(?:в\h+(?:плюсе|минусе|выигрыше|проигрыше)|к\h+(?:лучшему|худшему)|на\h+(?:пользу|руку)"
                        . "|(?:очень\h+|даже\h+|ещ[её]\h+)?(?:хорошо|плохо|лучше|хуже|легче|сложнее|проще|труднее"
                        . "|(?:не)?(?:удобно|выгодно|интересно|приятно|важно|полезно))"
                        . "|(?:не\h+)?(?:нравится|нравятся|понравилось|понравились|помогает|мешает|активен|активна|активны))"
                    pattern := "i)" this.SkipQuotedTranscriptSpans() "|(?<![\p{L}\p{N}_‐‑-])(" subject ")"
                        . "(?:,\h*|\h+)(" this.PunctuationConnectorPattern(rule.connector) "),?(?=\h+" evaluation "(?![\p{L}\p{N}_‐‑-]))"
                    text := RegExReplace(text, pattern, "$1, $2,")
                case "polite_request":
                    verb := "(?:скажите|подскажите|подскажи|уточните|покажите|покажи|объясните|объясни|повторите|повтори|напомните|подождите|подожди|посмотрите|посмотри|извините|простите|проверьте|проверь|поднимите)"
                    request := "i)(?<![\p{L}\p{N}_-])(" verb ")(?:\h*,\h*|\h+)(пожалуйста)(?![\p{L}\p{N}_-])"
                    text := RegExReplace(text, request "(?=\h+\p{L})", "$1, $2,")
                    text := RegExReplace(text, request, "$1, $2")
                default:
                    text := this.ApplyCommaBeforeSubordinateConnector(text, rule.connector, kind)
            }
        }
        return this.CleanupTranscriptText(text)
    }

    static ApplyCommaBeforeSubordinateConnector(text, connector, kind := "subordinate") {
        text := this.CleanupTranscriptText(text)
        connectorPattern := this.PunctuationConnectorPattern(connector)
        if (text = "" || connectorPattern = "")
            return text

        boundary := "А-Яа-яЁёA-Za-z0-9_‐‑‒–—-"
        pattern := "i)(^|[^" boundary "])(" connectorPattern ")(?=$|[^" boundary "])"
        offset := 1
        while RegExMatch(text, pattern, &match, offset) {
            connectorStart := match.Pos(2)
            connectorEnd := connectorStart + match.Len(2)
            if (connectorStart <= 1) {
                offset := connectorEnd
                continue
            }

            previousChar := this.LastNonSpaceCharBefore(text, connectorStart)
            if (previousChar = "," || previousChar = ";" || previousChar = ":" || previousChar = "—" || previousChar =
                "–" || previousChar = "-") {
                offset := connectorEnd
                continue
            }

            if !this.ShouldInsertCommaBeforeSubordinateConnector(text, connectorStart, connectorEnd, connector, kind) {
                offset := connectorEnd
                continue
            }

            text := SubStr(text, 1, connectorStart - 1) ", " SubStr(text, connectorStart)
            offset := connectorEnd + 2
        }
        return this.CleanupTranscriptText(text)
    }

    static ShouldInsertCommaBeforeSubordinateConnector(text, connectorStart, connectorEnd, connector, kind := "subordinate") {
        left := this.PunctuationClauseBefore(text, connectorStart)
        if (kind = "question_tag")
            return this.PunctuationClauseHasLexicalContent(left)
                && RegExMatch(SubStr(text, 1, connectorStart - 1), "[\p{L}\p{N}»”\])]\h+$")
                && RegExMatch(SubStr(text, connectorEnd), "^\h*[!…]*\?[!?…]*[»”'’\])]*(?=\s|$)")
        right := this.PunctuationClauseAfter(text, connectorEnd)
        if (left = "" || right = "")
            return false

        nextChar := this.FirstNonSpaceChar(right)
        if (nextChar = "" || InStr(",.;:!?…)]}»”", nextChar))
            return false
        if (nextChar = "-" || nextChar = "‐" || nextChar = "‑" || nextChar = "‒" || nextChar = "–" || nextChar = "—")
            return false

        connectorKey := StrLower(StrReplace(Trim(connector), "ё", "е"))
        ; Keep a particle, a preposition or the first half of a double
        ; conjunction attached to the words it governs. Never delete an existing mark.
        if (connectorKey = "если" && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])что$")
            && !this.IsCompoundConjunctionPrefixBefore(left, StrLen(left) - 2)
            && RegExMatch(right, "i)^[^.!?…]*,\h+то(?=\h|$)"))
            return false
        if (RegExMatch(connectorKey, "^(?:если|когда|чтобы)$")
            && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])(?:особенно|именно|как\h+раз)$"))
            return false
        if (RegExMatch(connectorKey, "^(?:где|куда|откуда|когда)$")
            && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])(?:смотря|именно)$"))
            return false
        if (RegExMatch(connectorKey, "^(?:где|куда|откуда)$")
            && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])(?:много|мало)$"))
            return false
        if (RegExMatch(connectorKey, "^котор") && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])после$"))
            return false

        ; A separate rule handles the whole conjunction «как будто».
        if (connectorKey = "будто" && RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])как$"))
            return false
        if (connectorKey = "чтобы" && this.MatchesPurposeClauseRule("excluded", left))
            return false
        if ((connectorKey = "что" || connectorKey = "чтобы") && this.IsCompoundConjunctionPrefixBefore(text, connectorStart)
            && !(connectorKey = "чтобы" && this.HasExplicitPurposeTak(left)))
            return false

        if (connectorKey = "что" && RegExMatch(StrLower(StrReplace(right, "ё", "е")), "^(ли|же|бы|за)(?=$|[^а-яе])"))
            return false

        kindKey := StrLower(Trim(kind))
        if (connectorKey = "а" && kindKey = "coordinate") {
            if (SubStr(text, connectorStart, 1) == "А")
                return false
            if RegExMatch(left, "i)(?:^|\h)(?:букв\p{L}*|литер\p{L}*|звук\p{L}*|символ\p{L}*|сорт\p{L}*|пункт\p{L}*|план\p{L}*|групп\p{L}*|категори\p{L}*|вариант\p{L}*|класс\p{L}*|витамин\p{L}*|до|от|и|или)$")
                return false
        }
        if (kindKey != "coordinate" && this.HasCommaBlockingWordBeforeConnector(text, connectorStart))
            return false
        if (kindKey = "correlative")
            return RegExMatch(left, "i)(?:^|[^А-ЯЁа-яё])(?:тот|те|тех|тому|тем|того)$")
                && this.PunctuationClauseHasLexicalContent(right)
        if (kindKey = "indirect_question")
            return this.HasReliableIndirectQuestion(left, right, connectorKey)
        if (connectorKey = "что" || connectorKey = "чтобы")
            return this.HasReliableChtoClause(left, right, connectorKey)
        if (kindKey = "coordinate" || kindKey = "relative")
            return this.PunctuationClauseHasLexicalContent(left) && this.PunctuationClauseHasLexicalContent(right)
        return this.PunctuationClauseHasPredicate(left) && this.PunctuationClauseHasPredicate(right)
    }

    static HasReliableIndirectQuestion(left, right, connector) {
        reporting := "(?:помню|помнишь|помните|помнил[аи]?|вспомнил[аи]?|вспомните"
            . "|знаю|знаешь|знаете|знаем|понимаю|понимаешь|понимаете|понял[аи]?"
            . "|подскажи(?:те)?|скажи(?:те)?|спросил[аи]?|спроси(?:те)?|объясни(?:те)?|уточни(?:те)?)"
        if !RegExMatch(left, "i)(?:^|[^\p{L}\p{N}_-])" reporting "$")
            return false

        clause := Trim(RegExReplace(right, "[,;:].*$", ""))
        if (connector = "как" && RegExMatch(clause, "i)^(?:будто|словно|раз|никогда|всегда|обычно|раньше|прежде|и)(?=$|\h)"))
            return false
        return RegExMatch(clause, "\h") && this.PunctuationClauseHasPredicate(clause)
    }

    static HasReliableChtoClause(left, right, connector) {
        boundary := "(?:^|[^А-ЯЁа-яё0-9_‐‑–—-])"
        if (connector = "что") {
            if RegExMatch(right, "i)^(?:угодно|попало|нибудь|либо|то|ни)(?=$|[^А-ЯЁа-яё])")
                || RegExMatch(left, "i)" boundary "(?:не|пока|так)\s+то$")
                return false
            reporting := "дум(?:аю|аешь|ает|аем|аете|ают|ал[аи]?)|счит(?:аю|аешь|ает|аем|аете|ают|ал[аи]?)"
                . "|поним(?:аю|аешь|ает|аем|аете|ают|ал[аи]?)|зна(?:ю|ешь|ет|ем|ете|ют|л[аи]?)"
                . "|понял[аи]?|увидел[аи]?|вижу|видишь|видит|заметил[аи]?|надеюсь|надеетесь"
                . "|сказал[аи]?|говор(?:ю|ит|ишь|им|ите|ят|ил[аи]?)|объяснил[аи]?|подтвердил[аи]?"
                . "|оказывается|оказалось|кажется|показалось|уверен[аы]?|верю|слышал[аи]?"
                . "|ясно|известно|видно|понятно|обидно|приятно|жаль|то|вс[её]|о\s+том"
                . "|(?:дело|проблема|суть|причина|разница|вопрос)\s+в\s+том"
            return RegExMatch(left, "i)" boundary "(?:" reporting ")$") && this.PunctuationClauseHasLexicalContent(right)
        }

        if RegExMatch(right, "i)^(?:во\s+что\s+бы\s+то\s+ни|то\s+ни)(?=$|[^\p{L}])")
            return false
        if this.HasExplicitPurposeTak(left) || this.MatchesPurposeClauseRule("partialAction", left)
            return this.PunctuationClauseHasLexicalContent(right)
        return (this.MatchesPurposeClauseRule("intent", left) || this.MatchesPurposeClauseRule("action", left))
            && (this.PunctuationClauseHasPredicate(right) || this.MatchesPurposeClauseRule("infinitive", right)
                || this.MatchesPurposeClauseRule("predicate", right))
    }

    static HasExplicitPurposeTak(left) {
        return this.MatchesPurposeClauseRule("explicitTak", left)
    }

    static MatchesPurposeClauseRule(name, text) {
        pattern := this.PurposeClauseRules().Get(name, "")
        return pattern != "" && RegExMatch(text, "i)" pattern)
    }

    static PurposeClauseRules() {
        static rules := ""
        if IsObject(rules)
            return rules

        parsed := Map()
        try source := FileRead(AppPaths.PurposeClauseRulesPath(), "UTF-8")
        catch
            return parsed
        for line in StrSplit(source, Chr(10), Chr(13)) {
            parts := StrSplit(line, Chr(9), , 2)
            if (parts.Length = 2)
                parsed[parts[1]] := parts[2]
        }
        rules := parsed
        return rules
    }

    static HasCommaBlockingWordBeforeConnector(text, connectorStart) {
        before := SubStr(text, 1, connectorStart - 1)
        before := RegExReplace(before, "\s+$", "")
        if (before = "")
            return false

        wordPattern := "[А-Яа-яЁёA-Za-z]+(?:[-‐‑‒–—][А-Яа-яЁёA-Za-z]+)?"
        if !RegExMatch(before, "i)(" wordPattern ")$", &match)
            return false

        word := StrLower(StrReplace(match[1], "ё", "е"))
        for dash in ["‐", "‑", "‒", "–", "—"]
            word := StrReplace(word, dash, "-")

        ; Do not split a subordinate/relative connector from a directly bound
        ; conjunction, particle, preposition or personal pronoun. Correlative
        ; pronouns such as «то»/«тот» stay outside this list because
        ; «то, что» and «тот, который» require the comma.
        static blockedWords := Map(
            "а", true, "и", true, "но", true, "да", true, "или", true, "либо", true,
            "ну", true, "вот", true, "ведь", true, "же", true, "бы", true, "ли", true,
            "пусть", true, "пускай", true, "зато", true, "однако", true,
            "также", true, "тоже", true, "только", true, "лишь", true, "даже", true,
            "еще", true, "уже", true, "просто", true,
            "там", true, "тут", true, "здесь", true, "сейчас", true,
            "без", true, "в", true, "во", true, "вне", true, "для", true, "до", true,
            "за", true, "из", true, "из-за", true, "к", true, "ко", true, "между", true,
            "на", true, "над", true, "о", true, "об", true, "обо", true, "от", true,
            "перед", true, "по", true, "под", true, "при", true, "про", true, "ради", true,
            "с", true, "со", true, "у", true, "через", true,
            "посредством", true, "благодаря", true, "согласно", true, "вопреки", true,
            "около", true, "вокруг", true, "из-под", true, "относительно", true, "внутри", true,
            "я", true, "меня", true, "мне", true, "мной", true, "мною", true,
            "ты", true, "тебя", true, "тебе", true, "тобой", true, "тобою", true,
            "он", true, "его", true, "ему", true, "им", true,
            "она", true, "ее", true, "ей", true, "ею", true,
            "оно", true, "мы", true, "нас", true, "нам", true, "нами", true,
            "вы", true, "вас", true, "вам", true, "вами", true,
            "они", true, "их", true, "ими", true,
            "себя", true, "себе", true, "собой", true, "собою", true
        )
        return blockedWords.Has(word)
    }

    static PunctuationClauseHasLexicalContent(text) {
        text := StrLower(Trim(text))
        text := StrReplace(text, "ё", "е")
        return RegExMatch(text, "[а-яa-z]{2,}") > 0
    }

    static IsCompoundConjunctionPrefixBefore(text, connectorStart) {
        before := SubStr(text, 1, connectorStart - 1)
        before := RegExReplace(before, "\s+$", "")
        if (before = "")
            return false

        beforeKey := StrLower(StrReplace(before, "ё", "е"))
        boundary := "А-Яа-яЁёA-Za-z0-9_"
        compoundPrefixes := [
            "потому",
            "затем",
            "так",
            "мало",
            "лишь",
            "только",
            "тем более",
            "несмотря на то",
            "невзирая на то",
            "для того",
            "с тем",
            "из-за того",
            "оттого",
            "ввиду того",
            "в силу того"
        ]
        for prefix in compoundPrefixes {
            prefixPattern := this.PunctuationConnectorPattern(prefix)
            if (prefixPattern = "")
                continue
            if RegExMatch(beforeKey, "i)(^|[^" boundary "])" prefixPattern "$")
                return true
        }
        return false
    }

    static PunctuationClauseBefore(text, connectorStart) {
        before := SubStr(text, 1, connectorStart - 1)
        return this.PunctuationTrimClauseTail(before)
    }

    static PunctuationClauseAfter(text, connectorEnd) {
        after := SubStr(text, connectorEnd)
        after := this.PunctuationTrimClauseHead(after)
        endPos := 0
        loop StrLen(after) {
            char := SubStr(after, A_Index, 1)
            if InStr(".!?…`r`n", char) {
                endPos := A_Index
                break
            }
        }
        if (endPos > 0)
            after := SubStr(after, 1, endPos - 1)
        return Trim(after)
    }

    static PunctuationTrimClauseTail(text) {
        boundaryPos := 0
        loop StrLen(text) {
            index := StrLen(text) - A_Index + 1
            char := SubStr(text, index, 1)
            if InStr(".!?…`r`n", char) {
                boundaryPos := index
                break
            }
        }
        if (boundaryPos > 0)
            text := SubStr(text, boundaryPos + 1)
        return Trim(text)
    }

    static PunctuationTrimClauseHead(text) {
        text := Trim(text)
        return RegExReplace(text, "^[,;:]\s*", "")
    }

    static PunctuationClauseHasPredicate(text) {
        text := StrLower(Trim(text))
        text := StrReplace(text, "ё", "е")
        if (text = "")
            return false

        predicateWords :=
            "знаю|знаешь|знает|знаем|знаете|знают|думаю|думаешь|думает|считаю|считает|понимаю|понимает|вижу|видит|говорю|говорит|говорил|говорила|сказал|сказала|кажется|можно|нужно|важно|понятно|известно|видно|ясно|возможно|вероятно|хочу|хочет|хочешь|хотим|хотите|хотят|могу|можешь|может|можем|можете|могут|будет|было|был|была|были|есть"
        if RegExMatch(text, "(^|[^а-яе])(?:" predicateWords ")(?=$|[^а-яе])")
            return true

        verbEndingPattern :=
            "[а-яе]{3,}(?:ю|ешь|ет|ем|ете|ют|у|ишь|ит|им|ите|ат|ят|ал|ала|ало|али|ил|ила|ило|или|лся|лась|лось|лись|ется|ются|ится|атся|ятся|ешься|емся|етесь)"
        return RegExMatch(text, "(^|[^а-яе])" verbEndingPattern "(?=$|[^а-яе])")
    }

    static LastNonSpaceCharBefore(text, pos) {
        index := pos - 1
        while (index >= 1) {
            char := SubStr(text, index, 1)
            if (char != " " && char != "`t" && char != "`r" && char != "`n")
                return char
            index -= 1
        }
        return ""
    }

    static FirstNonSpaceChar(text) {
        loop StrLen(text) {
            char := SubStr(text, A_Index, 1)
            if (char != " " && char != "`t" && char != "`r" && char != "`n")
                return char
        }
        return ""
    }

    static PunctuationConnectorPattern(connector) {
        pattern := ""
        for part in StrSplit(Trim(connector), " ") {
            part := Trim(part)
            if (part = "")
                continue
            pattern .= (pattern = "" ? "" : "\s+") AppUtil.RegexEscape(part)
        }
        return pattern
    }

    static PunctuationRuleToken(value) {
        value := this.PromptMatchKey(value)
        value := StrReplace(value, " ", "_")
        return RegExReplace(value, "[^0-9a-zа-я_]+", "")
    }

    static ApplyTranscriptDirectSpeechQuotes(text) {
        text := this.CleanupTranscriptText(text)
        if (text = "" || !InStr(text, ":"))
            return text

        offset := 1
        while (offset <= StrLen(text)) {
            colonPos := InStr(text, ":", false, offset)
            if (colonPos <= 0)
                break

            if !this.HasTranscriptDirectSpeechAuthorBeforeColon(text, colonPos) {
                offset := colonPos + 1
                continue
            }

            afterColon := SubStr(text, colonPos + 1)
            if !RegExMatch(afterColon, "^(\s+)(.*)$", &afterMatch) {
                offset := colonPos + 1
                continue
            }

            afterText := afterMatch[2]
            if !this.ShouldQuoteTranscriptDirectSpeechStart(afterText) {
                offset := colonPos + 1
                continue
            }

            this.SplitTranscriptDirectSpeechFragment(afterText, &fragment, &rest)
            fragment := this.CleanupTranscriptText(fragment)
            if (fragment = "") {
                offset := colonPos + 1
                continue
            }

            quote := this.FormatTranscriptDirectSpeechQuote(fragment)
            text := SubStr(text, 1, colonPos) " " quote rest
            offset := colonPos + StrLen(" " quote) + 1
        }

        return this.CleanupTranscriptText(text)
    }

    static HasTranscriptDirectSpeechAuthorBeforeColon(text, colonPos) {
        before := SubStr(text, 1, colonPos - 1)
        before := RegExReplace(before, "^.*[.!?…]\s+", "")
        before := Trim(before)
        if (before = "" || StrLen(before) > 120)
            return false

        boundaryChars := "А-Яа-яЁёA-Za-z0-9_"
        return RegExMatch(before, "i)(^|[^" boundaryChars "])(?:" this.TranscriptDirectSpeechVerbPattern() ")$")
    }

    static TranscriptDirectSpeechVerbPattern() {
        return "говорит|говорят|говорю|говоришь|говорим|говорите|говорил|говорила|говорили|сказал|сказала|сказали|сказало|скажу|скажешь|скажет|скажем|скажете|скажут|спрашивает|спрашивают|спросил|спросила|спросили|спросило|отвечает|отвечают|ответил|ответила|ответили|ответило|переспрашивает|переспросил|переспросила|переспросили"
    }

    static ShouldQuoteTranscriptDirectSpeechStart(text) {
        text := Trim(text)
        if (text = "")
            return false
        if RegExMatch(text, "^[«„" Chr(34) Chr(39) "\-‐‑‒–—]")
            return false
        if RegExMatch(text,
            "i)^(что\s+|чтобы(?=$|[\s,.;:!?…])|о\s+том(?=$|[\s,.;:!?…])|об\s+этом(?=$|[\s,.;:!?…])|про\s+|по\s+поводу\s+|насч[её]т\s+)"
        )
            return false
        return RegExMatch(text, "^[А-Яа-яЁёA-Za-z0-9]")
    }

    static SplitTranscriptDirectSpeechFragment(text, &fragment, &rest) {
        fragment := text
        rest := ""
        if RegExMatch(text, "^[^.!?…]*[.!?…]", &match) {
            fragment := match[0]
            rest := SubStr(text, match.Len(0) + 1)
        }
    }

    static FormatTranscriptDirectSpeechQuote(fragment) {
        fragment := this.CapitalizeTranscriptStart(this.CleanupTranscriptText(fragment))
        if (fragment = "")
            return ""

        last := SubStr(fragment, -1)
        if (last = ".")
            return "«" RTrim(SubStr(fragment, 1, StrLen(fragment) - 1)) "»."
        if (last = "?" || last = "!" || last = "…")
            return "«" fragment "»"
        return "«" fragment "»"
    }

    static CleanupTranscriptText(text) {
        text := RegExReplace(text, "\s+", " ")
        text := RegExReplace(text, "\s+([,.;:!?…])", "$1")
        text := RegExReplace(text, "([([{«„])\s+", "$1")
        text := RegExReplace(text, "\s+([)\]}»“])", "$1")
        text := RegExReplace(text, "([,;:])\s*([,;:])+", "$1")
        text := RegExReplace(text, "([,;:])\s*([.!?…])", "$2")
        text := RegExReplace(text, "(?<![.\d])\.{3}(?![.\d])", "…")
        text := RegExReplace(text, "((?>\?!|!\?|[.!?…]))(?:\s*[.!?…])+", "$1")
        text := RegExReplace(text, "\s+([,.;:!?…])", "$1")
        text := RegExReplace(text, "^\s*[,.;:!?…]\s*", "")
        text := RegExReplace(text, "\s*[,;:]\s*$", "")
        text := RegExReplace(text, "\s+[-‐‑‒–—]\s*$", "")
        return Trim(text)
    }

    static CapitalizeTranscriptStart(text) {
        text := Trim(text)
        first := SubStr(text, 1, 1)
        if RegExMatch(first, "^[а-яё]$")
            return StrUpper(first) SubStr(text, 2)
        return text
    }

    static RemoveTranscriptSpeakerBulletDashes(text) {
        text := this.CleanupTranscriptText(text)
        dash := "[-‐‑‒–—]"
        letter := "[А-Яа-яЁёA-Za-z]"
        closers := "[" Chr(34) Chr(39) "\]\)}»”]*"

        text := RegExReplace(text, "^\s*(?:" dash "\s+)+(?=" letter ")", "")
        text := RegExReplace(text, "([.!?…]" closers ")\s+(?:" dash "\s+)+(?=" letter ")", "$1 ")
        text := RegExReplace(text, "([.!?…]" closers ")\s+(?:" dash "\s*)+$", "$1")
        return this.CleanupTranscriptText(text)
    }

    static RemoveTranscriptDuplicateRepeats(text) {
        text := this.CleanupTranscriptText(text)
        ; Two clipped consonants before the same beginning, or a restarted first-person clause.
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])([бвгджзклмнпрстфхцчшщ])[-‐‑]\1[-‐‑]\1(?=[а-яё]{2,}(?![\p{L}\p{N}_-]))", "$1")
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(я|мы)\h+([а-яё]{3,})…\h+\1\h+(?=\2[а-яё])", "$1 ")
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(мы|вы|я|ты|они)(?:\h+\1)+(?=\h+[а-яё])", "$1")
        loop 4 {
            previous := text
            text := this.RemoveTranscriptDuplicatePhrases(text)
            text := this.RemoveTranscriptDuplicateWords(text)
            text := this.CleanupTranscriptText(text)
            if (text = previous)
                break
        }
        return text
    }

    static RemoveTranscriptDuplicatePhrases(text) {
        word := this.TranscriptWordPattern()
        boundaryChars := "А-Яа-яЁёA-Za-z0-9_"
        ; Punctuation can mark an intentional repetition in spoken dialogue.
        repeatSeparator := "\s+"
        ; Quantities and identifiers can also occur inside the repeated fragment.
        word := "(?!" this.TranscriptNumberWordPattern() "(?![" boundaryChars "]))(?![\p{L}'’-]*\d)" word

        loop 5 {
            wordCount := 7 - A_Index
            phrase := word
            loop wordCount - 1
                phrase .= "\s+" word

            pattern := "i)(^|[^" boundaryChars "])(" phrase ")(" repeatSeparator ")\2(?=$|[^" boundaryChars "])"
            text := RegExReplace(text, pattern, "$1$2")
        }

        return text
    }

    static RemoveTranscriptDuplicateWords(text) {
        word := this.TranscriptWordPattern()
        boundaryChars := "А-Яа-яЁёA-Za-z0-9_"
        pattern := "i)(^|[^" boundaryChars "])(" word ")(\s+)\2(?=$|[^" boundaryChars "])"
        result := ""
        offset := 1

        while RegExMatch(text, pattern, &match, offset) {
            matchStart := match.Pos(0)
            matchEnd := matchStart + match.Len(0)
            result .= SubStr(text, offset, matchStart - offset)

            if this.ShouldCollapseDuplicateWord(match[2]) {
                result .= match[1] match[2]
            } else {
                result .= match[0]
            }

            offset := matchEnd
        }

        return result SubStr(text, offset)
    }

    static ShouldCollapseDuplicateWord(word) {
        normalized := StrLower(StrReplace(Trim(word), "ё", "е"))
        if (StrLen(normalized) < 5 || RegExMatch(normalized, "\d|^" this.TranscriptNumberWordPattern() "$"))
            return false

        static keepRepeats := Map(
            "минус", true,
            "очень", true,
            "совсем", true,
            "прямо", true,
            "точно", true,
            "сильно", true,
            "быстро", true,
            "много", true,
            "мало", true,
            "еле", true,
            "чуть", true
        )
        return !keepRepeats.Has(normalized)
    }

    static TranscriptWordPattern() {
        return "[А-Яа-яЁёA-Za-z0-9][А-Яа-яЁёA-Za-z0-9'’``-]*"
    }

    static TranscriptNumberWordPattern() {
        return "(?:\d+(?:[.,]\d+)?|ноль|нуль|один|одна|одно|два|две|три|четыре|пять|шесть|семь|восемь|девять"
            . "|десять|[а-я]+надцать|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто"
            . "|сто|двести|триста|четыреста|пятьсот|шестьсот|семьсот|восемьсот|девятьсот"
            . "|тысяч[аиу]?|миллион(?:а|ов)?|миллиард(?:а|ов)?)"
    }

    static ApplyRussianHyphenatedWords(text, polishContext := "") {
        rules := IsObject(polishContext) && polishContext.HasOwnProp("russianHyphenatedRules")
            ? polishContext.russianHyphenatedRules
            : this.RussianHyphenatedWordRules()

        for rule in rules
            text := RegExReplace(text, rule.pattern, rule.replacement)
        return text
    }

    static RussianHyphenatedWordRules() {
        static cache := ""
        if IsObject(cache)
            return cache

        boundaryChars := "А-Яа-яЁёA-Za-z0-9_"
        cache := []
        for group in this.RussianHyphenatedWordGroups() {
            affix := group.affix
            escapedAffix := this.RegexEscape(affix)
            ; A separated «то» can be a pronoun, as in «Потому что то письмо потерялось».
            separator := affix = "то" ? "(?:[ \t]*[-‐‑‒–][ \t]*)?" : "[\s\-‐‑‒–—]*"
            forms := []
            for form in group.forms
                forms.Push(this.RegexEscape(form))
            pattern := "i)(^|[^" boundaryChars "])(" this.JoinText(forms, "|") ")" separator escapedAffix "(?=$|[^" boundaryChars "])"
            cache.Push({ pattern: pattern, replacement: "$1$2-" affix })
        }
        return cache
    }

    static RussianHyphenatedWordGroups() {
        commonForms := [
            "докуда", "откуда", "отчего", "почему",
            "сколькими", "скольких", "скольким", "сколько",
            "которыми", "которого", "которому", "которым", "котором", "которая", "которой", "которую", "которое",
            "которые", "которых", "который",
            "какого", "какому", "какими", "какой", "каким", "каком", "какая", "какую", "какое", "какие", "каких",
            "когда", "зачем", "куда", "кому", "кого", "кем", "ком", "кто",
            "чьего", "чьему", "чьими", "чьих", "чьей", "чьим", "чей", "чья", "чью", "чье", "чьи",
            "чего", "чему", "чем", "что",
            "где", "как"
        ]
        return [{ affix: "нибудь", forms: commonForms }, { affix: "либо", forms: commonForms }, { affix: "то", forms: commonForms }, { affix: "таки",
            forms: ["наконец", "довольно", "опять", "прямо", "все"] }]
    }

    static ApplyTranscriptStyle(text, polishContext := "") {
        hotstringRules := IsObject(polishContext) && polishContext.HasOwnProp("hotstringStyleRules")
            ? polishContext.hotstringStyleRules
            : this.TranscriptHotstringStyleRules()
        styleRules := IsObject(polishContext) && polishContext.HasOwnProp("transcriptStyleRules")
            ? polishContext.transcriptStyleRules
            : this.TranscriptStyleRules()
        canonicalSet := IsObject(polishContext) && polishContext.HasOwnProp("hotstringCanonicalSet")
            ? polishContext.hotstringCanonicalSet
            : this.TranscriptHotstringCanonicalSet()

        ; Match the original only. Even a correctly spelled multiword name must
        ; reserve its full span so a shorter alias cannot rewrite a part of it.
        matches := Map()
        for group, rules in [hotstringRules, styleRules] {
            for rule in rules {
                if (group = 2 && !canonicalSet.Has(rule.canonicalKey))
                    continue
                pattern := "(?<![\p{L}\p{N}_])" rule.variant "(?![\p{L}\p{N}_])"
                offset := 1
                while RegExMatch(text, pattern, &hit, offset) {
                    pos := hit.Pos(0)
                    length := hit.Len(0)
                    manual := rule.HasOwnProp("manual") && rule.manual
                    if (length > 0 && (!matches.Has(pos) || length > matches[pos].length
                        || (length = matches[pos].length && manual && !matches[pos].manual))) {
                        matches[pos] := { length: length, value: rule.canonical, manual: manual }
                    } else if (length > 0 && length = matches[pos].length && !matches[pos].manual
                        && rule.canonical != matches[pos].value) {
                        ; Competing readings (e.g. Wolt and Volt) require context.
                        matches[pos].value := hit[0]
                    }
                    offset := pos + Max(1, length)
                }
            }
        }
        if !matches.Count
            return text

        result := ""
        cursor := 1
        loop StrLen(text) {
            if (A_Index < cursor || !matches.Has(A_Index))
                continue
            chosen := matches[A_Index]
            result .= SubStr(text, cursor, A_Index - cursor) chosen.value
            cursor := A_Index + chosen.length
        }
        return result SubStr(text, cursor)
    }

    static TranscriptStyleRules() {
        static cache := ""
        static cacheRevision := -1
        revision := HotstringRuntime.StyleRevision()
        if IsObject(cache) && cacheRevision = revision
            return cache

        cache := []
        disabled := this.DisabledTranscriptStyleVariants()
        for canonical in this.BuiltInTranscriptStyleCanonicals() {
            forms := this.FilterEnabledTranscriptStyleForms(
                this.BuiltInTranscriptStyleForms(canonical), canonical, disabled)
            pattern := this.PatternFromCyrillicForms(forms)
            if (pattern != "")
                cache.Push(this.TranscriptStyleRule(canonical, pattern))
        }
        cacheRevision := revision
        return cache
    }

    static TranscriptHotstringStyleRules() {
        static cache := ""
        static cacheRevision := -1
        revision := HotstringRuntime.StyleRevision()
        if IsObject(cache) && cacheRevision = revision
            return cache

        cache := []
        seen := Map()
        disabled := this.DisabledTranscriptStyleVariants()
        this.AddManualTranscriptStyleRules(cache, seen)
        for entry in this.RegionalTranscriptStyleEntries() {
            forms := this.FilterEnabledTranscriptStyleForms(entry.forms, entry.canonical, disabled)
            this.AddTranscriptStyleRule(cache, seen, entry.canonical, this.PatternFromCyrillicForms(forms))
            if !this.IsTranscriptStyleAutomaticVariantDisabled(disabled, entry.canonical, entry.canonical)
                this.AddTranscriptStyleRule(cache, seen, entry.canonical, this.TranscriptLatinPattern(entry.canonical))
        }
        this.AddTranscriptStyleRulesFromEntries(cache, seen, this.TranscriptHotstringEntries(), disabled)

        cacheRevision := revision
        return cache
    }

    static AddTranscriptStyleRulesFromEntries(rules, seen, entries, disabled := "") {
        for entry in entries {
            canonical := this.TranscriptCanonicalFromHotstring(entry.rawReplacement)
            if (canonical = "")
                continue

            for variant in this.TranscriptVariantsFromHotstring(entry.abbr, canonical, disabled) {
                this.AddTranscriptStyleRule(rules, seen, canonical, variant)
            }
        }
    }

    static AddManualTranscriptStyleRules(rules, seen) {
        for entry in this.ManualTranscriptStyleEntries() {
            canonical := this.TranscriptCanonicalFromHotstring(entry.canonical)
            if (canonical = "")
                continue

            variant := this.TranscriptVariantFromManual(entry.variant)
            this.AddTranscriptStyleRule(rules, seen, canonical, variant, true)
        }
    }

    static AddTranscriptStyleRule(rules, seen, canonical, variant, manual := false) {
        if (canonical = "" || variant = "")
            return

        key := StrLower(canonical "|" variant)
        if seen.Has(key)
            return

        seen[key] := true
        rule := this.TranscriptStyleRule(canonical, variant)
        rule.manual := manual
        rules.Push(rule)
    }

    static TranscriptStyleRule(canonical, variant) {
        return {
            canonical: canonical,
            canonicalKey: this.NormalizeTranscriptStyleValue(canonical),
            variant: variant
        }
    }
