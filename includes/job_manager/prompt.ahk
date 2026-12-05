    static TranscriptionPrompt(job) {
        parts := ["Русская расшифровка интервью с естественной пунктуацией."]

        topic := IsObject(job) && job.HasOwnProp("topic") ? this.NormalizePromptText(job.topic) : ""
        if (topic != "")
            parts.Push("Тема: " topic ".")

        participants := this.TranscriptionPromptParticipants(job)
        if (participants != "")
            parts.Push("Участники: " participants ".")

        terms := this.TranscriptionPromptTerms(job)
        if (terms != "")
            parts.Push("Возможные термины, имена и названия: " terms ".")

        corrections := this.TranscriptionPromptCorrections(job)
        if (corrections != "")
            parts.Push("Частые исправления написания: " corrections ".")

        return this.LimitTranscriptionPrompt(this.JoinText(parts, " "))
    }

    static TranscriptionPromptParticipants(job) {
        if (IsObject(job) && job.HasOwnProp("setupSkipped") && job.setupSkipped)
            return ""

        names := []
        seen := Map()
        count := NamesManager.CustomCount()
        loop Min(13, Max(0, count)) {
            name := NamesManager.GetName(A_Index)
            this.AddPromptTerm(names, seen, name)
        }

        return this.PromptListText(names, 16, 240)
    }

    static TranscriptionPromptTerms(job) {
        terms := []
        seen := Map()
        topic := IsObject(job) && job.HasOwnProp("topic") ? this.NormalizePromptText(job.topic) : ""
        if (topic != "")
            this.AddPromptTerm(terms, seen, topic)

        for term in this.TopicHotstringPromptTerms(topic)
            this.AddPromptTerm(terms, seen, term)

        return this.PromptListText(terms, this.transcriptionPromptMaxTerms, 850)
    }

    static TopicHotstringPromptTerms(topic) {
        categoryIds := this.PromptCategoryIdsForTopic(topic)
        if (categoryIds.Count = 0)
            return []

        terms := []
        seen := Map()
        for entry in this.TranscriptHotstringEntries() {
            if !categoryIds.Has(entry.categoryId)
                continue

            canonical := this.TranscriptCanonicalFromHotstring(entry.rawReplacement)
            if (canonical = "")
                continue
            this.AddPromptTerm(terms, seen, canonical)
            if (terms.Length >= this.transcriptionPromptTopicTerms)
                break
        }
        return terms
    }

    static PromptCategoryIdsForTopic(topic) {
        result := Map()
        topicKey := this.PromptMatchKey(topic)
        if (topicKey = "")
            return result

        try {
            if !HotstringSettings.initialized
                HotstringSettings.Init()

            for category in HotstringSettings.categories {
                if this.PromptTopicMatchesCategory(topicKey, category)
                    result[category.id] := true
            }
        }

        return result
    }

    static PromptTopicMatchesCategory(topicKey, category) {
        if !IsObject(category)
            return false

        for field in ["id", "name", "description"] {
            value := category.HasOwnProp(field) ? category.%field% : ""
            key := this.PromptMatchKey(value)
            compactKey := StrReplace(key, " ", "")
            compactTopic := StrReplace(topicKey, " ", "")
            if (key != "" && (InStr(topicKey, key) || InStr(key, topicKey)))
                return true
            if (compactKey != "" && (InStr(compactTopic, compactKey) || InStr(compactKey, compactTopic)))
                return true
        }
        return false
    }

    static TranscriptionPromptCorrections(job := "") {
        topic := IsObject(job) && job.HasOwnProp("topic") ? job.topic : ""
        entries := this.TranscriptAutocorrectEntries()
        corrections := []
        seen := Map()
        for entry in entries {
            if !this.TranscriptAutocorrectAppliesToTopic(entry, topic)
                continue
            if (entry.regex || entry.replacement = "")
                continue
            source := this.NormalizePromptText(entry.source)
            replacement := this.NormalizePromptText(entry.replacement)
            if (source = "" || replacement = "" || StrCompare(source, replacement, true) = 0)
                continue
            if (StrLen(source) > 42 || StrLen(replacement) > 42)
                continue

            value := source " -> " replacement
            this.AddPromptTerm(corrections, seen, value)
            if (corrections.Length >= this.transcriptionPromptCorrectionTerms)
                break
        }

        return this.PromptListText(corrections, this.transcriptionPromptCorrectionTerms, 340, "; ")
    }

    static PromptListText(values, maxItems, maxChars, separator := ", ") {
        text := ""
        count := 0
        for value in values {
            value := this.NormalizePromptText(value)
            if (value = "")
                continue

            candidate := text = "" ? value : text separator value
            if (count >= maxItems || StrLen(candidate) > maxChars)
                break
            text := candidate
            count += 1
        }
        return text
    }

    static AddPromptTerm(values, seen, value) {
        value := this.NormalizePromptText(value)
        if (value = "")
            return false

        key := this.PromptTermKey(value)
        if (key = "" || seen.Has(key))
            return false

        seen[key] := true
        values.Push(value)
        return true
    }

    static NormalizePromptText(value) {
        value := Trim(value)
        value := StrReplace(value, "`r", " ")
        value := StrReplace(value, "`n", " ")
        value := RegExReplace(value, "\s+", " ")
        value := RegExReplace(value, "[\x00-\x1F\x7F]+", " ")
        return Trim(value)
    }

    static PromptTermKey(value) {
        value := StrLower(this.NormalizePromptText(value))
        value := StrReplace(value, "ё", "е")
        return RegExReplace(value, "\s+", " ")
    }

    static PromptMatchKey(value) {
        value := StrLower(this.NormalizePromptText(value))
        value := StrReplace(value, "ё", "е")
        value := RegExReplace(value, "[^0-9a-zа-я]+", " ")
        value := RegExReplace(value, "\s+", " ")
        return Trim(value)
    }

    static LimitTranscriptionPrompt(prompt) {
        prompt := this.NormalizePromptText(prompt)
        if (StrLen(prompt) <= this.transcriptionPromptMaxChars)
            return prompt

        prompt := SubStr(prompt, 1, this.transcriptionPromptMaxChars)
        if RegExMatch(prompt, "^(.*)[,.;]\s+[^,.;]*$", &match)
            prompt := match[1]
        return RTrim(prompt, " ,.;") "."
    }
