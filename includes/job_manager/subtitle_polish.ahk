    static ImportSonaOutput(job) {
        rawPath := this.SonaRawPath(job)
        if !FileExist(rawPath)
            return false

        try raw := FileRead(rawPath, "UTF-8")
        catch
            return false

        ; The ensemble has already run the topic-specific polish, VAD and Tab layout.
        ; A second cleanup here could remove words and reintroduce cues in long silences.
        if InStr(raw, "#TypeMate-ensemble-") = 1 {
            if !RegExMatch(raw, "^#TypeMate-ensemble-v1 ([1-9]\d{0,8})\r?\n", &header)
                return false
            srt := StrReplace(SubStr(raw, StrLen(header[0]) + 1), "`r`n", "`n")
            blocks := this.SplitSrtBlocks(srt)
            if blocks.Length != Integer(header[1])
                return false
            lastEnd := 0
            for index, block in blocks {
                if block.Length < 3 || block[1] != String(index)
                    return false
                if !RegExMatch(block[2], "^\d\d:[0-5]\d:[0-5]\d,\d{3} --> \d\d:[0-5]\d:[0-5]\d,\d{3}$")
                    return false
                record := {timeLine: block[2]}
                start := this.SubtitleRecordStartSecond(record)
                end := this.SubtitleRecordEndSecond(record)
                if (start < lastEnd || end <= start)
                    return false
                lastEnd := end
            }
            if !this.PublishRecognizedSubtitle(job, StrReplace(srt, "`n", "`r`n"))
                return false
            try IniWrite("1", this.JobInfoPath(job.id), "Job", "preparedSubtitlesV1")
            return true
        }

        records := []
        polishContext := ""
        for line in StrSplit(raw, "`n", "`r") {
            if !RegExMatch(line, "^\[(\d\d:\d\d:\d\d\.\d{3}) --> (\d\d:\d\d:\d\d\.\d{3})\]\s*(.*)$", &match)
                continue

            if !IsObject(polishContext)
                polishContext := this.TranscriptPolishContext(job)
            boundary := ""
            text := this.CleanSonaText(match[3], polishContext, &boundary)
            if (text = "")
                continue
            if this.ShouldSkipSonaText(text)
                continue

            records.Push({
                timeLine: this.SrtTime(match[1]) " --> " this.SrtTime(match[2]),
                text: text,
                changed: false,
                boundary: boundary
            })
        }

        if (records.Length = 0)
            return false

        records := this.FilterHallucinatedSubtitleRecords(records, &removedHallucinations)
        if (records.Length = 0)
            return false

        records := this.PrepareSubtitleRecordsForPlayback(records, polishContext)
        if (records.Length = 0)
            return false

        return this.PublishRecognizedSubtitle(job, this.SubtitleRecordsToSrt(records))
    }

    static PublishRecognizedSubtitle(job, srt) {
        outputPath := job.dir "\" job.mediaBaseName ".srt"
        written := this.WriteTextAtomic(outputPath, srt)
        if (written) {
            ; Sage polish is manual from the dashboard — do not start an auto polish phase.
            this.WriteProgress(job, "ready", 100, "Текст распознан.", "complete")
        }
        return written
    }

    static SchedulePreparedSubtitleRefresh() {
        if (IniRead(this.SettingsPath(), this.settingsSection, "preparedSubtitlesV1", "0") != "1")
            SetTimer(ObjBindMethod(this, "StartPreparedSubtitleRefresh"), -50)
    }

    static StartPreparedSubtitleRefresh(*) {
        jobs := this.Jobs()
        for index, job in jobs {
            if (job.id = this.activeJobId) {
                jobs.InsertAt(1, jobs.RemoveAt(index))
                break
            }
        }
        this.RefreshNextPreparedSubtitle({ jobs: jobs, index: 1, retry: false })
    }

    static RefreshNextPreparedSubtitle(batch, *) {
        if (batch.index > batch.jobs.Length) {
            if batch.retry
                SetTimer(ObjBindMethod(this, "StartPreparedSubtitleRefresh"), -60000)
            else
                IniWrite("1", this.SettingsPath(), this.settingsSection, "preparedSubtitlesV1")
            return
        }

        job := this.JobById(batch.jobs[batch.index++].id)
        try {
            if IsObject(job) && !this.RefreshPreparedSubtitle(job)
                batch.retry := true
        } catch as err {
            batch.retry := true
            AppErrorHandler.Report("JobManager.RefreshPreparedSubtitle", err)
        } finally {
            SetTimer(ObjBindMethod(this, "RefreshNextPreparedSubtitle", batch), -25)
        }
    }

    static RefreshPreparedSubtitle(job) {
        infoPath := this.JobInfoPath(job.id)
        if (IniRead(infoPath, "Job", "preparedSubtitlesV1", "0") = "1")
            return true
        if !FileExist(this.SonaRawPath(job))
            return true

        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "")
            return true
        SplitPath(subtitlePath, , &parent)
        if (this.PathKey(parent) != this.PathKey(job.dir)
            || (DllCall("GetFileAttributesW", "Str", job.dir, "UInt") & 0x400)
            || (DllCall("GetFileAttributesW", "Str", subtitlePath, "UInt") & 0x400))
            return true
        if this.IsJobRunning(job.id) || this.IsJobPolishRunning(job) || this.HasPolishCheckpoint(job)
            return false

        original := FileRead(subtitlePath, "UTF-8")
        prepared := this.PrepareExistingSubtitleCues(original, this.TranscriptTextRulesContext(job))
        if (prepared != "" && prepared !== original) {
            if !this.CommitPreparedSubtitle(job, subtitlePath, original, prepared)
                return false
            this.PublishState()
            this.WriteVSCodeSubtitleReloadRequest(subtitlePath, prepared)
            try this.SyncSubtitleSidecars(job, subtitlePath)
            if (job.id = this.activeJobId)
                try AppController.ScheduleActiveSubtitleLoad()
        }
        IniWrite("1", infoPath, "Job", "preparedSubtitlesV1")
        return true
    }

    static CommitPreparedSubtitle(job, path, original, prepared) {
        previousCritical := A_IsCritical
        Critical("On")
        try {
            if this.IsJobRunning(job.id) || this.IsJobPolishRunning(job) || this.HasPolishCheckpoint(job)
                || FileRead(path, "UTF-8") !== original
                return false
            backup := this.UniqueBackupPath(path, "before-preparation-update")
            FileCopy(path, backup, false)
            if (FileRead(backup, "UTF-8") !== original || FileRead(path, "UTF-8") !== original)
                return false
            return this.WriteTextAtomic(path, prepared)
        } finally Critical(previousCritical)
    }

    static PrepareExistingSubtitleCues(content, polishContext) {
        ; Match only cue text and use its original span. Leave headers, cue IDs,
        ; timestamp offsets, untouched cue lines and blank separators as stored.
        visibleLine := "[^\r\n]*[^ \t\r\n][^\r\n]*"
        cuePattern := "m)^([ \t]*\d\d:\d\d:\d\d[,.]\d{3}[ \t]+-->[ \t]+\d\d:\d\d:\d\d[,.]\d{3}[^\r\n]*)\R("
            . visibleLine "(?:\R" visibleLine ")*)"
        records := []
        offset := 1
        hasSpeech := false
        while RegExMatch(content, cuePattern, &match, offset) {
            offset := match.Pos(0) + match.Len(0)
            text := this.CleanupTranscriptText(match[2])
            if this.IsSubtitleGapPlaceholderText(text) {
                records.Push({ raw: true })
                continue
            }
            if RegExMatch(text, "<[^<>]+>") {
                records.Push({ raw: true })
                hasSpeech := true
                continue
            }
            prepared := this.ApplyTranscriptTextRules(text, polishContext)
            if (prepared != "")
                hasSpeech := true
            records.Push({ timeLine: Trim(match[1]), text: prepared != "" ? prepared : this.subtitleGapPlaceholderText,
                original: text, start: match.Pos(2), length: match.Len(2), boundary: this.SubtitleCueBoundary(match[2], prepared) })
        }
        if !hasSpeech
            return content

        this.ApplyReliableSubtitleBoundaryCommas(records, polishContext)
        result := ""
        offset := 1
        for record in records {
            if !record.HasOwnProp("text") || record.text == record.original
                || (record.boundary.separator != "" && record.text == record.original record.boundary.separator)
                continue
            result .= SubStr(content, offset, record.start - offset) record.text
            offset := record.start + record.length
        }
        return result SubStr(content, offset)
    }

    static SplitSrtBlocks(content) {
        normalized := StrReplace(content, "`r`n", "`n")
        normalized := StrReplace(normalized, "`r", "`n")
        lines := StrSplit(normalized, "`n")
        blocks := []
        current := []

        for line in lines {
            if (Trim(line) = "") {
                if (current.Length > 0) {
                    blocks.Push(current)
                    current := []
                }
                continue
            }
            current.Push(line)
        }
        if (current.Length > 0)
            blocks.Push(current)
        return blocks
    }

    static PolishSrtContent(content, &changedBlocks := 0, &removedBlocks := 0, applyGrammar := true, job := "", &reviewGroups := unset, &paused := unset) {
        changedBlocks := 0
        removedBlocks := 0
        ruleChanges := []
        sageChanges := []
        if IsSet(paused)
            paused := false
        blocks := this.SplitSrtBlocks(content)

        records := []
        polishContext := this.TranscriptPolishContext(job)
        ; One continuous bar: Sage sentence X/X only. Local autocorrect/fillers/style already ran in ImportSonaOutput;
        ; re-apply here is fast and must not reset the card progress before Sage starts.
        for blockIndex, block in blocks {
            ruleBefore := ""
            ruleAfter := ""
            processed := this.PolishSrtBlock(block, &changed, &removed, polishContext, &ruleBefore, &ruleAfter)
            if (removed) {
                removedBlocks += 1
                continue
            }

            if !IsObject(processed) {
                records.Push({
                    raw: this.JoinText(block, "`r`n"),
                    changed: false
                })
                continue
            }

            if changed && ruleBefore != "" && ruleAfter != ""
                ruleChanges.Push(this.PolishReviewChange(processed.timeLine, ruleBefore, ruleAfter))

            processed.changed := changed
            records.Push(processed)
        }

        records := this.FilterHallucinatedSubtitleRecords(records, &removedHallucinations)
        removedBlocks += removedHallucinations

        sageSuggestChanges := []
        if applyGrammar {
            resumeCheckpoint := IsObject(job) ? this.LoadPolishCheckpoint(job) : ""
            if IsObject(job) {
                prepared := this.SubtitleRecordsToSrt(records)
                if !this.IsPolishCheckpointCompatible(job, resumeCheckpoint, prepared) {
                    this.ClearPolishCheckpoint(job)
                    resumeCheckpoint := ""
                    if !this.WritePolishWorkingSrt(job, prepared)
                        throw Error("Не удалось сохранить текст для продолжения ИИ-проверки.")
                }
            }
            this.ApplyRussianGrammarToSubtitleRecords(records, &sageChanges, &sageSuggestChanges, true, job, &paused, resumeCheckpoint)
            if IsSet(paused) && paused {
                if IsSet(reviewGroups)
                    reviewGroups := []
                return this.SubtitleRecordsToSrt(records)
            }
        }

        records := this.PrepareSubtitleRecordsForPlayback(records, polishContext)

        for record in records
            if record.HasOwnProp("changed") && record.changed
                changedBlocks += 1

        if IsSet(reviewGroups) {
            ; Dashboard «Правки Sage» is Sage-only. Rule cleanup is intentionally omitted.
            reviewGroups := []
            if (sageChanges.Length > 0)
                reviewGroups.Push({ title: "Sage: автозамены модели", rows: sageChanges })
            if (sageSuggestChanges.Length > 0)
                reviewGroups.Push({ title: "Sage: предложения модели (не применены)", rows: sageSuggestChanges })
        }

        return this.SubtitleRecordsToSrt(records)
    }

    static SubtitlePreviewRecords(content) {
        records := Map()
        occurrences := Map()
        for block in this.SplitSrtBlocks(content) {
            for lineIndex, line in block {
                if !RegExMatch(line, "^\s*(\d\d:\d\d:\d\d[,.]\d{3})\s+-->\s+(\d\d:\d\d:\d\d[,.]\d{3})", &timing)
                    continue
                start := StrReplace(timing[1], ".", ",")
                count := occurrences.Has(start) ? occurrences[start] + 1 : 1
                occurrences[start] := count
                lines := []
                loop block.Length - lineIndex
                    lines.Push(Trim(block[lineIndex + A_Index]))
                records[start "#" count] := {
                    start: start,
                    end: StrReplace(timing[2], ".", ","),
                    text: this.JoinText(lines, " ")
                }
                break
            }
        }
        return records
    }

    static SubtitlePreparationPreviewGroups(original, prepared) {
        before := this.SubtitlePreviewRecords(original)
        after := this.SubtitlePreviewRecords(prepared)
        changed := []
        removed := []
        added := []
        for key, cue in before {
            if !after.Has(key) {
                removed.Push([cue.start " – " cue.end, cue.text, ""])
                continue
            }
            result := after[key]
            after.Delete(key)
            if (cue.text == result.text && cue.end = result.end)
                continue
            time := cue.start " – " cue.end
            if (cue.end != result.end)
                time .= " → " result.end
            changed.Push([time, cue.text, result.text])
        }
        for key, cue in after
            added.Push([cue.start " – " cue.end, "", cue.text])
        groups := []
        if (changed.Length > 0)
            groups.Push({ title: "Изменится", rows: changed })
        if (removed.Length > 0)
            groups.Push({ title: "Будет удалено", rows: removed })
        if (added.Length > 0)
            groups.Push({ title: "Будет добавлено", rows: added })
        return groups
    }

    static ShowSubtitlePreparationPreview(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Запись не найдена." }
        subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return { ok: false, message: "Для этой записи ещё нет субтитров SRT." }
        try {
            original := FileRead(subtitlePath, "UTF-8")
            prepared := this.PolishSrtContent(original, , , false, job)
            groups := this.SubtitlePreparationPreviewGroups(original, prepared)
        } catch as err {
            return { ok: false, message: "Не удалось показать изменения в SRT. " err.Message }
        }
        view := {
            title: "Предварительный просмотр изменений в SRT",
            description: job.name " · результат применения правил пунктуации, очистки и словаря",
            path: subtitlePath,
            content: "",
            emptyText: "Текущие правила не меняют этот SRT.",
            jobId: job.id,
            hideJobActions: true,
            variant: "review"
        }
        if (groups.Length > 0)
            view.table := { variant: "diff", columns: ["Таймкод", "В файле", "После подготовки"], groups: groups }
        return { ok: true, textView: view }
    }

    static PolishReviewChange(timeLine, before, after) {
        fragments := this.PolishReviewFragments(before, after)
        return {
            time: this.PolishReviewTimeLabel(timeLine),
            before: fragments.before,
            after: fragments.after
        }
    }

    static PolishReviewTimeLabel(timeLine) {
        timeLine := Trim(timeLine)
        if RegExMatch(timeLine, "^(\d\d:\d\d:\d\d)", &match)
            return match[1]
        return timeLine
    }

    static PolishReviewFragments(before, after) {
        before := Trim(before)
        after := Trim(after)
        maxChars := 180
        if (StrLen(before) <= maxChars && StrLen(after) <= maxChars)
            return { before: before, after: after }

        prefix := 0
        maxPrefix := Min(StrLen(before), StrLen(after))
        while (prefix < maxPrefix && SubStr(before, prefix + 1, 1) = SubStr(after, prefix + 1, 1))
            prefix += 1

        suffix := 0
        maxSuffix := Min(StrLen(before) - prefix, StrLen(after) - prefix)
        while (suffix < maxSuffix
            && SubStr(before, StrLen(before) - suffix, 1) = SubStr(after, StrLen(after) - suffix, 1))
            suffix += 1

        window := 56
        beforeStart := Max(1, prefix - window + 1)
        afterStart := Max(1, prefix - window + 1)
        beforeEnd := Min(StrLen(before), StrLen(before) - suffix + window)
        afterEnd := Min(StrLen(after), StrLen(after) - suffix + window)
        if (beforeEnd < beforeStart)
            beforeEnd := StrLen(before)
        if (afterEnd < afterStart)
            afterEnd := StrLen(after)

        beforeFragment := SubStr(before, beforeStart, beforeEnd - beforeStart + 1)
        afterFragment := SubStr(after, afterStart, afterEnd - afterStart + 1)
        if (beforeStart > 1)
            beforeFragment := "…" beforeFragment
        if (beforeEnd < StrLen(before))
            beforeFragment .= "…"
        if (afterStart > 1)
            afterFragment := "…" afterFragment
        if (afterEnd < StrLen(after))
            afterFragment .= "…"
        return { before: beforeFragment, after: afterFragment }
    }

    static PolishReviewPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\polish-review.json"
    }

    static HasPolishReview(job) {
        path := this.PolishReviewPath(job)
        return path != "" && FileExist(path)
    }

    static PolishReviewHasRows(job) {
        path := this.PolishReviewPath(job)
        if (path = "" || !FileExist(path))
            return false
        try groups := this.FilterSagePolishReviewGroups(this.ParsePolishReviewGroups(FileRead(path, "UTF-8")))
        catch
            return false
        return IsObject(groups) && groups.Length > 0
    }

    static SavePolishReview(job, reviewGroups) {
        path := this.PolishReviewPath(job)
        if (path = "")
            return false

        groups := IsObject(reviewGroups) ? reviewGroups : []
        json := "{"
        json .= '"updatedAt":"' this.JsonEscape(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss")) '",'
        json .= '"groups":['
        for groupIndex, group in groups {
            if (groupIndex > 1)
                json .= ","
            title := IsObject(group) && group.HasOwnProp("title") ? group.title : ""
            rows := IsObject(group) && group.HasOwnProp("rows") ? group.rows : []
            json .= "{"
            json .= '"title":"' this.JsonEscape(title) '",'
            json .= '"rows":['
            for rowIndex, row in rows {
                if (rowIndex > 1)
                    json .= ","
                json .= "["
                json .= '"' this.JsonEscape(IsObject(row) ? row.time : "") '",'
                json .= '"' this.JsonEscape(IsObject(row) ? row.before : "") '",'
                json .= '"' this.JsonEscape(IsObject(row) ? row.after : "") '"'
                json .= "]"
            }
            json .= "]}"
        }
        json .= "]}"
        return this.WriteTextAtomic(path, json)
    }

    static ShowPolishReview(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }

        ; Viewer only for Sage rows saved during polish. Never show rule cleanup here.
        review := this.LoadPolishReviewView(job)
        if !IsObject(review) {
            path := this.PolishReviewPath(job)
            return {
                ok: true,
                message: "Sage не сохранила правок для этого файла.",
                textView: this.EmptyPolishReviewTextView(job, path)
            }
        }

        return {
            ok: true,
            message: review.message,
            textView: review.textView
        }
    }

    static IsSagePolishReviewGroup(group) {
        if !IsObject(group) || !group.HasOwnProp("title")
            return false
        title := Trim(group.title)
        ; Reject legacy bak-diff groups titled "Sage: изменения текста" (fillers/rules).
        return InStr(title, "Sage:", false) = 1
            && (InStr(title, "автозамены", false) || InStr(title, "предложения", false))
    }

    static FilterSagePolishReviewGroups(groups) {
        sageGroups := []
        if !IsObject(groups)
            return sageGroups
        for group in groups {
            if !this.IsSagePolishReviewGroup(group)
                continue
            rows := IsObject(group) && group.HasOwnProp("rows") ? group.rows : []
            if (rows.Length > 0)
                sageGroups.Push({ title: group.title, rows: rows })
        }
        return sageGroups
    }

    static EmptyPolishReviewTextView(job, path := "") {
        if (path = "")
            path := this.PolishReviewPath(job)
        return {
            title: "Правки ИИ",
            description: "",
            path: "",
            content: this.IsSageCheckDone(job)
                ? "Проверка уже выполнена.`r`n`r`nМодель Sage не предложила отдельных замен «было → стало». Локальные правила TypeMate могли почистить текст отдельно.`r`n`r`nЧтобы прогнать Sage ещё раз, нажмите «ИИ-проверка снова»."
                : "Пока нет правок Sage.`r`n`r`nПосле ИИ-проверки здесь появятся замены модели «было → стало».",
            emptyText: "Правок Sage пока нет.",
            jobId: IsObject(job) ? job.id : "",
            polishRunning: this.IsJobPolishRunning(job),
            hasSageCorrections: false,
            sageCheckDone: this.IsSageCheckDone(job),
            needsAiCheck: !this.IsSageCheckDone(job),
            hidePath: true,
            hideJobActions: false,
            variant: "review"
        }
    }

    static LoadPolishReviewView(job) {
        path := this.PolishReviewPath(job)
        if (path = "" || !FileExist(path))
            return ""

        groups := []
        try groups := this.FilterSagePolishReviewGroups(this.ParsePolishReviewGroups(FileRead(path, "UTF-8")))
        catch
            return ""

        return this.PolishReviewViewFromGroups(job, groups, path)
    }

    static PolishReviewViewFromGroups(job, groups, path := "") {
        if !IsObject(groups) || groups.Length = 0
            return ""

        total := 0
        autoCount := 0
        suggestCount := 0
        tableGroups := []
        for group in groups {
            if !this.IsSagePolishReviewGroup(group)
                continue
            rows := []
            for row in group.rows {
                rows.Push([row.time, row.before, row.after])
                total += 1
            }
            if (rows.Length = 0)
                continue
            title := Trim(group.title)
            if InStr(title, "не применены", false)
                title := "Не записаны в SRT"
            else if InStr(title, "автозамены", false)
                title := "Автозамены Sage"
            tableGroups.Push({ title: title, rows: rows })
            if InStr(Trim(group.title), "не применены", false)
                suggestCount += rows.Length
            else
                autoCount += rows.Length
        }
        if (total = 0)
            return ""

        if (path = "")
            path := this.PolishReviewPath(job)

        message := "Правки ИИ: " total
        if (autoCount > 0 && suggestCount > 0)
            message .= " (в файле " autoCount ", предложений " suggestCount ")"
        else if (suggestCount > 0 && autoCount = 0)
            message .= " — только предложения, в SRT не записаны"
        message .= "."

        return {
            message: message,
            textView: {
                title: "Правки ИИ",
                description: "",
                path: "",
                content: "",
                emptyText: "Правок Sage нет.",
                jobId: IsObject(job) ? job.id : "",
                polishRunning: this.IsJobPolishRunning(job),
                hasSageCorrections: true,
                sageCheckDone: true,
                needsAiCheck: false,
                hidePath: true,
                hideJobActions: true,
                variant: "review",
                table: {
                    variant: "diff",
                    columns: ["Время", "Было", "Стало"],
                    rows: [],
                    groups: tableGroups
                }
            }
        }
    }

    static ParsePolishReviewGroups(raw) {
        groups := []
        if (raw = "")
            return groups

        ; FileAppend UTF-8 may write a BOM; strip it so the first group still parses.
        if (SubStr(raw, 1, 1) = Chr(0xFEFF))
            raw := SubStr(raw, 2)

        ; Lightweight parser for our own compact polish-review.json shape.
        offset := 1
        while RegExMatch(raw, '"title"\s*:\s*"((?:\\.|[^"\\])*)"\s*,\s*"rows"\s*:\s*\[', &groupMatch, offset) {
            title := this.JsonUnescape(groupMatch[1])
            rowsStart := groupMatch.Pos(0) + groupMatch.Len(0)
            rowsEnd := this.FindMatchingJsonBracket(raw, rowsStart - 1)
            if (rowsEnd <= 0)
                break
            rowsText := SubStr(raw, rowsStart, rowsEnd - rowsStart)
            rows := []
            rowOffset := 1
            while RegExMatch(rowsText, '\[\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*\]', &rowMatch, rowOffset) {
                rows.Push({
                    time: this.JsonUnescape(rowMatch[1]),
                    before: this.JsonUnescape(rowMatch[2]),
                    after: this.JsonUnescape(rowMatch[3])
                })
                rowOffset := rowMatch.Pos(0) + rowMatch.Len(0)
            }
            groups.Push({ title: title, rows: rows })
            offset := rowsEnd + 1
        }
        return groups
    }

    static FindMatchingJsonBracket(text, openIndex) {
        if (openIndex < 1 || openIndex > StrLen(text) || SubStr(text, openIndex, 1) != "[")
            return 0
        depth := 0
        inString := false
        escape := false
        loop StrLen(text) - openIndex + 1 {
            ch := SubStr(text, openIndex + A_Index - 1, 1)
            if inString {
                if escape {
                    escape := false
                    continue
                }
                if (ch = "\") {
                    escape := true
                    continue
                }
                if (ch = '"')
                    inString := false
                continue
            }
            if (ch = '"') {
                inString := true
                continue
            }
            if (ch = "[")
                depth += 1
            else if (ch = "]") {
                depth -= 1
                if (depth = 0)
                    return openIndex + A_Index - 1
            }
        }
        return 0
    }

    static LatestBeforePolishBackup(subtitlePath) {
        SplitPath(subtitlePath, &fileName, &dir)
        pattern := dir "\" fileName ".before-polish.*.bak*"
        latestPath := ""
        latestTime := ""
        loop files pattern, "F" {
            itemTime := A_LoopFileTimeModified
            if (latestPath = "" || itemTime > latestTime) {
                latestPath := A_LoopFileFullPath
                latestTime := itemTime
            }
        }
        return latestPath
    }

    static DiffSubtitleTextsForReview(originalContent, polishedContent) {
        originalRecords := this.ParseSubtitleTextRecords(originalContent)
        polishedRecords := this.ParseSubtitleTextRecords(polishedContent)
        polishedByTime := Map()
        for record in polishedRecords
            polishedByTime[record.timeLine] := record.text

        changes := []
        for record in originalRecords {
            if !polishedByTime.Has(record.timeLine)
                continue
            after := polishedByTime[record.timeLine]
            if (StrCompare(record.text, after, true) = 0)
                continue
            changes.Push(this.PolishReviewChange(record.timeLine, record.text, after))
        }
        return changes
    }

    static ParseSubtitleTextRecords(content) {
        records := []
        normalized := StrReplace(content, "`r`n", "`n")
        normalized := StrReplace(normalized, "`r", "`n")
        current := []
        for line in StrSplit(normalized, "`n") {
            if (Trim(line) = "") {
                if (current.Length > 0) {
                    record := this.SubtitleBlockToReviewRecord(current)
                    if IsObject(record)
                        records.Push(record)
                    current := []
                }
                continue
            }
            current.Push(line)
        }
        if (current.Length > 0) {
            record := this.SubtitleBlockToReviewRecord(current)
            if IsObject(record)
                records.Push(record)
        }
        return records
    }

    static SubtitleBlockToReviewRecord(block) {
        timeLineIndex := 0
        for index, line in block {
            if InStr(line, " --> ") {
                timeLineIndex := index
                break
            }
        }
        if (timeLineIndex = 0 || timeLineIndex >= block.Length)
            return ""

        textLines := []
        loop block.Length - timeLineIndex
            textLines.Push(block[timeLineIndex + A_Index])
        text := this.CleanupTranscriptText(this.JoinText(textLines, " "))
        if (text = "" || this.IsSubtitleGapPlaceholderText(text))
            return ""
        return {
            timeLine: Trim(block[timeLineIndex]),
            text: text
        }
    }

    static TranscriptTextRulesContext(job := "") {
        topic := IsObject(job) && job.HasOwnProp("topic") ? job.topic : ""
        rules := this.TranscriptAutocorrectRulesForTopic(topic)
        return {
            fillerPatterns: this.TranscriptFillerPatterns(),
            autocorrectRules: rules,
            autocorrectIndex: this.IndexTranscriptAutocorrectRules(rules),
            punctuationCommaRules: this.EnabledPunctuationCommaRules(),
            russianHyphenatedRules: this.RussianHyphenatedWordRules()
        }
    }

    static TranscriptPolishContext(job := "") {
        context := this.TranscriptTextRulesContext(job)
        context.hotstringStyleRules := this.TranscriptHotstringStyleRules()
        context.transcriptStyleRules := this.TranscriptStyleRules()
        context.hotstringCanonicalSet := this.TranscriptHotstringCanonicalSet()
        context.regionalNameBoundaries := this.RegionalNameBoundaries()
        return context
    }

    static SubtitleRecordsToSrt(records) {
        output := ""
        index := 1
        for record in records {
            if record.HasOwnProp("raw") {
                output .= record.raw "`r`n`r`n"
                continue
            }

            output .= index "`r`n" record.timeLine "`r`n" record.text "`r`n`r`n"
            index += 1
        }

        return RTrim(output, "`r`n") "`r`n"
    }

    static FilterHallucinatedSubtitleRecords(records, &removedBlocks := 0) {
        removedBlocks := 0
        if !IsObject(records) || records.Length = 0
            return records

        filtered := []
        index := 1
        while (index <= records.Length) {
            record := records[index]
            if record.HasOwnProp("raw") || !record.HasOwnProp("text") {
                filtered.Push(record)
                index += 1
                continue
            }

            key := this.SubtitleRepeatKey(record.text)
            if this.HasInternalSubtitleRepeatGarbage(record.text) {
                removedBlocks += 1
                index += 1
                continue
            }

            run := [record]
            runEnd := index + 1
            while (runEnd <= records.Length) {
                nextRecord := records[runEnd]
                if nextRecord.HasOwnProp("raw") || !nextRecord.HasOwnProp("text")
                    break
                if (this.SubtitleRepeatKey(nextRecord.text) != key)
                    break

                run.Push(nextRecord)
                runEnd += 1
            }

            if this.ShouldRemoveSubtitleRun(run, key) {
                removedBlocks += run.Length
            } else {
                for item in run
                    filtered.Push(item)
            }

            index := runEnd
        }

        return filtered
    }

    static ApplyReliableSubtitleBoundaryCommas(records, polishContext) {
        if (records.Length < 2)
            return
        enabled := Map()
        context := { punctuationCommaRules: [] }
        for rule in polishContext.punctuationCommaRules {
            if (rule.connector = "что" || rule.connector = "чтобы" || rule.connector = "а"
                || rule.connector = "но" || rule.connector = "потому что" || rule.kind = "question_tag")
                enabled[rule.connector] := rule.kind
            if (rule.kind = "example_intro" || rule.kind = "indirect_question" || rule.kind = "polite_request"
                || rule.kind = "recalled_opinion_intro" || rule.kind = "contrast_intro")
                context.punctuationCommaRules.Push(rule)
        }

        loop records.Length - 1 {
            previous := records[A_Index]
            current := records[A_Index + 1]
            if !previous.HasOwnProp("text") || !current.HasOwnProp("text")
                continue
            if ((current.HasOwnProp("boundary") && current.boundary.startsSpeakerTurn)
                || this.IsSubtitleGapPlaceholderText(current.text))
                continue
            left := RTrim(previous.text, " `t`r`n")
            right := LTrim(current.text, " `t`r`n")
            previousEnd := this.SubtitleRecordEndSecond(previous)
            gap := this.SubtitleRecordStartSecond(current) - previousEnd
            if (previousEnd <= 0 || gap < 0 || gap > 0.65)
                continue

            ; Undo only the capital introduced by dropping a lowercase hesitation
            ; at a cut inside a sentence. Preserve original capitals and new turns.
            normalized := right
            if (current.HasOwnProp("boundary") && current.boundary.HasOwnProp("afterPause")
                && RegExMatch(left, "[\p{L}\p{N},]$") && (!previous.HasOwnProp("boundary") || previous.boundary.separator != ":")
                && RegExMatch(right, "^([А-ЯЁ][а-яё]*)(?!\p{L})", &lead)
                && ((lower := StrLower(lead[1])) == current.boundary.afterPause
                    || lower == this.TranscriptShortFormExpansion(current.boundary.afterPause))
                && !(polishContext.HasOwnProp("hotstringCanonicalSet") && polishContext.hotstringCanonicalSet.Has(lower)))
                normalized := lower SubStr(right, lead.Len + 1)
            else if (!previous.HasOwnProp("boundary") || previous.boundary.separator = "")
                && RegExMatch(right, "^[А-ЯЁ]")
                normalized := this.NormalizeTranscriptVerbCase(right, polishContext, left)
            if (normalized !== right) {
                current.text := SubStr(current.text, 1, StrLen(current.text) - StrLen(right)) normalized
                current.changed := true
                right := normalized
            }

            ; Use the next cue only as context for «я прям / услышал» or «че / за бренд».
            if (!previous.HasOwnProp("boundary") || previous.boundary.separator = "")
                && RegExMatch(left, "i)(?<!\p{L})(?:прям|ч[её])$") && RegExMatch(right, "^[а-яё]") {
                normalized := this.ExpandTranscriptShortForms(left, right)
                if (normalized !== left) {
                    previous.text := normalized SubStr(previous.text, StrLen(left) + 1)
                    previous.changed := true
                    left := normalized
                }
            }

            ; A recognition boundary may fall between the ordinal and «века».
            ; Leave both cue time ranges and the position of the noun intact.
            if (!previous.HasOwnProp("boundary") || previous.boundary.separator = "")
                && RegExMatch(right, "^(?:век(?:а|е|у|ом|ах|ов)?|столети(?:е|я|ю|ем|ях|й))(?![\p{L}\p{N}_‐‑-])", &noun) {
                joined := this.NormalizeTranscriptCenturies(left " " noun[0])
                normalized := SubStr(joined, 1, -1 - noun.Len)
                if (normalized !== left) {
                    previous.text := normalized SubStr(previous.text, StrLen(left) + 1)
                    previous.changed := true
                    continue
                }
            }

            if previous.HasOwnProp("boundary") && (mark := previous.boundary.separator) != ""
                && StrCompare(this.SubtitleCueBoundary(left mark).tail, previous.boundary.tail, false) = 0
                && (RegExMatch(right, "^(?:[а-яёa-z«„“" Chr(34) "\d]|(?i:но|а|потому\h+что|чтобы)\h)")
                    || (mark = ":" && RegExMatch(right, "^\p{L}"))) {
                previous.text := left mark SubStr(previous.text, StrLen(left) + 1)
                previous.changed := true
                left .= mark
            }
            ; A comma already present at the cut can be just one side of an aside.
            if !RegExMatch(left, "[А-ЯЁа-яё],?$")
                continue
            leftClause := RegExReplace(left, "\s+", " ")
            rightClause := RegExReplace(right, "\s+", " ")
            if (gap <= 0.45 && context.punctuationCommaRules.Length && RegExMatch(rightClause, "^[а-яё]")
                && this.ApplySubtitleCommasWithContext(previous, current, leftClause, rightClause, context))
                continue
            if SubStr(left, -1) = ","
                continue
            if !RegExMatch(rightClause, "i)^(не правда ли|не так ли|потому\h+что|что ли|чтобы|что|но|а)(?=\h+\S|[?!…])", &match)
                continue
            connector := StrLower(match[1])
            if !enabled.Has(connector) || (connector = "что" && SubStr(rightClause, 1, 1) == "Ч" && SubStr(rightClause, -1) = "?")
                continue
            if ((connector = "но" || connector = "потому что") && RegExMatch(rightClause, "^[НП]"))
                continue
            if (connector = "а" && !RegExMatch(rightClause, "^а\h+(?:не|также|то|потом|теперь|там|тут|здесь|вот|я|ты|он|она|оно|мы|вы|они|мне|тебе|вам|нам|им|у)(?=\h|$)|^а\h+[А-Яа-яЁё-]{2,}\h+(?:тот|та|то|те|такой|такая|совсем|другой|другая|остал\p{L}*|стан\p{L}*|стал\p{L}*|буд\p{L}*|был\p{L}*|[а-яё]{3,}(?:йте|ется|ются|ли|лся|лась))(?=$|[^\p{L}])"))
                continue
            connectorStart := StrLen(leftClause) + 2
            connectorEnd := connectorStart + StrLen(connector)
            if (connector = "потому что" && RegExMatch(leftClause, "i)(?:^|\h)(?:только|лишь|именно|исключительно|не)$"))
                continue
            reliableReason := connector = "потому что"
                && this.PunctuationClauseHasLexicalContent(leftClause)
                && this.PunctuationClauseHasLexicalContent(SubStr(rightClause, StrLen(connector) + 1))
            if reliableReason || this.ShouldInsertCommaBeforeSubordinateConnector(
                leftClause " " rightClause, connectorStart, connectorEnd, connector, enabled[connector]) {
                previous.text := left "," SubStr(previous.text, StrLen(left) + 1)
                previous.changed := true
            }
        }
    }

    static ApplySubtitleCommasWithContext(previous, current, left, right, context) {
        if RegExMatch(left " " right, "[«»„“”<>" Chr(34) "]")
            return
        original := left " " right
        corrected := this.ApplyBuiltInPunctuationCommaRules(original, context)
        if (corrected == original)
            return

        before := StrSplit(original, " ")
        after := StrSplit(corrected, " ")
        if (before.Length != after.Length)
            return
        boundary := StrSplit(left, " ").Length
        leftCommas := Map()
        rightCommas := Map()
        for index, word in before {
            if (after[index] == word)
                continue
            ; A neighboring cue can justify a comma at the split, with every word left in its original cue.
            if (after[index] !== word "," || index < boundary - 1 || index > boundary + 2)
                return
            if (index <= boundary)
                leftCommas[index] := true
            else
                rightCommas[index - boundary] := true
        }
        if (leftCommas.Count) {
            previous.text := this.InsertSubtitleCommas(previous.text, leftCommas)
            previous.changed := true
        }
        if (rightCommas.Count) {
            current.text := this.InsertSubtitleCommas(current.text, rightCommas)
            current.changed := true
        }
        return leftCommas.Count || rightCommas.Count
    }

    static InsertSubtitleCommas(text, wordIndexes) {
        result := ""
        offset := 1
        copied := 1
        index := 0
        while RegExMatch(text, "\S+", &word, offset) {
            offset := word.Pos(0) + word.Len(0)
            index += 1
            if wordIndexes.Has(index) {
                result .= SubStr(text, copied, offset - copied) ","
                copied := offset
            }
        }
        return result SubStr(text, copied)
    }

    static PrepareSubtitleRecordsForPlayback(records, polishContext, wrapLines := true) {
        records := this.CompactSubtitleRecordsForVlc(records)
        if (records.Length > 1 && IsObject(polishContext) && polishContext.HasOwnProp("regionalNameBoundaries"))
            this.RestoreNamesAcrossCues(records, polishContext.regionalNameBoundaries)
        this.ApplyReliableSubtitleBoundaryCommas(records, polishContext)
        if wrapLines {
            for record in records {
                if record.HasOwnProp("text")
                    record.text := this.WrapSubtitleCueText(record.text)
            }
        }
        return this.AddSubtitleGapPlaceholders(records)
    }

    static CompactSubtitleRecordsForVlc(records) {
        compacted := []
        if !IsObject(records) || records.Length = 0
            return compacted

        for recordIndex, record in records {
            if record.HasOwnProp("raw") || !record.HasOwnProp("text") {
                compacted.Push(record)
                continue
            }

            if this.IsSubtitleGapPlaceholderText(record.text) {
                compacted.Push({
                    timeLine: record.timeLine,
                    text: this.subtitleGapPlaceholderText,
                    changed: record.HasOwnProp("changed") ? record.changed : false
                })
                continue
            }

            startSecond := this.SubtitleRecordStartSecond(record)
            endSecond := this.SubtitleRecordEndSecond(record)
            if (startSecond >= 0 && endSecond = startSecond) {
                next := recordIndex < records.Length ? records[recordIndex + 1] : ""
                if (IsObject(next) && next.HasOwnProp("text") && !this.IsSubtitleGapPlaceholderText(next.text)
                    && (!next.HasOwnProp("boundary") || !next.boundary.startsSpeakerTurn)
                    && this.SubtitleRecordStartSecond(next) = startSecond) {
                    ; Whisper can put the beginning of a phrase at the same timestamp as its timed continuation.
                    if (record.text !== next.text) {
                        prefix := record.text
                        if record.HasOwnProp("boundary") && (mark := record.boundary.separator) != ""
                            && this.SubtitleCueBoundary(prefix mark).tail = record.boundary.tail
                            prefix .= mark
                        next.text := prefix " " next.text
                    }
                    if (record.HasOwnProp("boundary") && record.boundary.startsSpeakerTurn && next.HasOwnProp("boundary"))
                        next.boundary.startsSpeakerTurn := true
                    next.changed := true
                    continue
                }
                nextStart := IsObject(next) ? this.SubtitleRecordStartSecond(next) : -1
                endSecond := nextStart > startSecond ? Min(nextStart, startSecond + 0.5) : startSecond + 0.5
            }

            text := this.CleanupTranscriptText(StrReplace(StrReplace(record.text, "`r", " "), "`n", " "))
            if (text = "" || this.HasInternalSubtitleRepeatGarbage(text))
                continue

            segments := this.SplitSubtitleTextForVlc(text)
            if (segments.Length = 0)
                continue

            duration := endSecond > startSecond ? endSecond - startSecond : 0
            totalWeight := 0
            for segment in segments
                totalWeight += Max(1, StrLen(segment))

            cursor := startSecond
            usedWeight := 0
            for segmentIndex, segment in segments {
                usedWeight += Max(1, StrLen(segment))
                if (duration > 0) {
                    segmentStart := cursor
                    if (segmentIndex = segments.Length)
                        segmentEnd := endSecond
                    else
                        segmentEnd := startSecond + (duration * usedWeight / totalWeight)
                    if (segmentEnd <= segmentStart)
                        segmentEnd := segmentStart + 0.1
                    cursor := segmentEnd
                    timeLine := this.FormatSrtSeconds(segmentStart) " --> " this.FormatSrtSeconds(segmentEnd)
                } else {
                    timeLine := record.timeLine
                }

                boundary := { startsSpeakerTurn: false, separator: "", tail: "" }
                if record.HasOwnProp("boundary") {
                    boundary.startsSpeakerTurn := segmentIndex = 1 && record.boundary.startsSpeakerTurn
                    if (segmentIndex = 1 && record.boundary.HasOwnProp("afterPause"))
                        boundary.afterPause := record.boundary.afterPause
                    if (segmentIndex = segments.Length) {
                        boundary.separator := record.boundary.separator
                        boundary.tail := record.boundary.tail
                    }
                }
                compacted.Push({
                    timeLine: timeLine,
                    text: segment,
                    changed: record.HasOwnProp("changed") ? record.changed : false,
                    boundary: boundary
                })
            }
        }

        return compacted
    }

    static AddSubtitleGapPlaceholders(records) {
        filled := []
        if !IsObject(records) || records.Length = 0
            return filled

        previousEnd := -1
        for record in records {
            if record.HasOwnProp("raw") || !record.HasOwnProp("timeLine") {
                filled.Push(record)
                continue
            }

            startSecond := this.SubtitleRecordStartSecond(record)
            isPlaceholder := record.HasOwnProp("text") && this.IsSubtitleGapPlaceholderText(record.text)
            if (!isPlaceholder && previousEnd >= 0 && startSecond - previousEnd >= this.subtitleGapPlaceholderMinSeconds
            ) {
                filled.Push({
                    timeLine: this.FormatSrtSeconds(previousEnd) " --> " this.FormatSrtSeconds(startSecond),
                    text: this.subtitleGapPlaceholderText,
                    changed: false
                })
            }

            filled.Push(record)
            endSecond := this.SubtitleRecordEndSecond(record)
            if (endSecond > previousEnd)
                previousEnd := endSecond
        }

        return filled
    }

    static SplitSubtitleTextForVlc(text) {
        segments := []
        text := this.CleanupTranscriptText(text)
        if (text = "")
            return segments

        maxChars := this.subtitleMaxCharsPerCue
        current := ""
        for word in StrSplit(text, " ") {
            word := Trim(word)
            if (word = "")
                continue

            candidate := current = "" ? word : current " " word
            if (current != "" && StrLen(candidate) > maxChars) {
                segments.Push(current)
                current := word
            } else {
                current := candidate
            }
        }
        if (current != "")
            segments.Push(current)

        return segments
    }

    static WrapSubtitleCueText(text) {
        maxLine := this.subtitleMaxCharsPerLine
        maxLines := this.subtitleMaxLines
        separator := this.SubtitleCueBoundary(text).separator
        text := this.CleanupTranscriptText(text)
        if (StrLen(text) + StrLen(separator) <= maxLine)
            return text separator

        if (maxLines = 2) {
            split := this.FindSubtitleLineBreak(text, maxLine, StrLen(separator))
            if (split > 0)
                return SubStr(text, 1, split - 1) "`r`n" SubStr(text, split + 1) separator
        }

        lines := []
        current := ""

        for word in StrSplit(text, " ") {
            word := Trim(word)
            if (word = "")
                continue

            candidate := current = "" ? word : current " " word
            if (current != "" && StrLen(candidate) > maxLine && lines.Length < maxLines - 1) {
                lines.Push(current)
                current := word
            } else {
                current := candidate
            }
        }

        if (current != "")
            lines.Push(current)

        if (lines.Length = 0)
            return ""

        while (lines.Length > maxLines) {
            overflow := lines.Pop()
            lines[lines.Length] .= " " overflow
        }

        return this.JoinText(lines, "`r`n") separator
    }

    static FindSubtitleLineBreak(text, maxLine, trailingChars) {
        best := 0
        bestScore := 2 * maxLine
        split := 0
        while (split := InStr(text, " ", , split + 1)) {
            leftLength := split - 1
            rightLength := StrLen(text) - split + trailingChars
            if (leftLength > maxLine)
                break
            if (rightLength > maxLine)
                continue

            left := SubStr(text, 1, leftLength)
            right := SubStr(text, split + 1)
            score := Abs(leftLength - rightLength)
            if RegExMatch(left, "[,;:.!?…][»”\])]*$")
                score -= 10
            if (RegExMatch(left, "i)(?:^|\h)(?:а|без|в|во|для|до|за|и|из|из-за|из-под|или|к|ко|на|над|не|ни|но|о|об|от|по|под|при|про|с|со|у|через)$")
                || (RegExMatch(left, "i)(?:^|\h)(?:потому|так)$") && RegExMatch(right, "i)^(?:что|как)(?=[^\p{L}]|$)"))
                || (RegExMatch(left, "i)(?:^|\h)(?:минус|плюс)$") && RegExMatch(right, "^\d"))
                || (RegExMatch(left, "(?:^|\h)[+−-]?\d+(?:[,.]\d+)?$") && RegExMatch(right,
                    "i)^(?:[%₸₽]|(?:тыс\.?|млн|млрд|тенге|руб\p{L}*|кг|мг|г|мл|мм|см|км(?:/ч)?|диоптри\p{L}*)(?=[\h,.;:!?…]|$))")))
                score += maxLine
            if (score <= bestScore) {
                best := split
                bestScore := score
            }
        }
        return best
    }

    static HasInternalSubtitleRepeatGarbage(text) {
        words := this.SubtitleRepeatWords(text)
        if (words.Length < 16)
            return false

        unique := Map()
        for word in words
            unique[word] := true

        if (unique.Count <= Max(3, Floor(words.Length * 0.25)))
            return true

        return this.HasDominantRepeatedWordGram(words, 2)
        || this.HasDominantRepeatedWordGram(words, 3)
        || this.HasDominantRepeatedWordGram(words, 4)
        || this.HasDominantRepeatedWordGram(words, 5)
    }

    static HasDominantRepeatedWordGram(words, gramSize) {
        if !IsObject(words) || words.Length < gramSize * 4
            return false

        matches := Map()
        threshold := Floor(words.Length * 0.55)
        limit := words.Length - gramSize + 1
        loop limit {
            start := A_Index
            gram := ""
            loop gramSize
                gram .= (A_Index = 1 ? "" : "|") words[start + A_Index - 1]

            ; Overlapping matches share words. Count each covered position once per phrase.
            if !matches.Has(gram)
                matches[gram] := { count: 0, covered: 0, lastEnd: 0 }
            hit := matches[gram]
            hit.count += 1
            hit.covered += gramSize - Max(0, hit.lastEnd - start + 1)
            hit.lastEnd := start + gramSize - 1
            if (hit.count >= 4 && hit.covered >= threshold)
                return true
        }

        return false
    }

    static SubtitleRepeatWords(text) {
        normalized := StrLower(text)
        normalized := StrReplace(normalized, "ё", "е")
        normalized := this.RemoveSonaMarkers(normalized)
        normalized := RegExReplace(normalized, "[^а-яa-z0-9]+", " ")
        words := []
        for word in StrSplit(Trim(normalized), " ") {
            if (word != "")
                words.Push(word)
        }
        return words
    }

    static ShouldRemoveSubtitleRun(run, key) {
        if !IsObject(run) || run.Length = 0
            return false

        text := run[1].HasOwnProp("text") ? run[1].text : ""
        if this.IsKnownSubtitleBoilerplate(text)
            return true

        if this.IsSuspiciousShortRepeatedSubtitleText(text, key) {
            duration := this.SubtitleRunDurationSeconds(run)
            return run.Length >= this.subtitleStutterMinRun || duration >= this.subtitleStutterMinDurationSeconds
        }
        if (key = "понятно" || key = "хорошо")
            return run.Length >= this.subtitleStutterMinRun && this.SubtitleRunDurationSeconds(run) >= this.subtitleStutterMinDurationSeconds

        if (run.Length < 3 || !this.IsSuspiciousRepeatedSubtitleText(text, key))
            return false

        duration := this.SubtitleRunDurationSeconds(run)
        return run.Length >= 5 || duration >= 20
    }

    static IsSuspiciousShortRepeatedSubtitleText(text, key := "") {
        if (key = "")
            key := this.SubtitleRepeatKey(text)

        switch key {
            case "мгм", "мм", "эм", "ээ", "хм":
                return true
        }

        return false
    }

    static IsSuspiciousRepeatedSubtitleText(text, key := "") {
        if (key = "")
            key := this.SubtitleRepeatKey(text)

        if (StrLen(key) < 12)
            return false

        words := 0
        for _, part in StrSplit(Trim(text), " ") {
            if (Trim(part) != "")
                words += 1
        }
        return words >= 2
    }

    static SubtitleRunDurationSeconds(run) {
        if !IsObject(run) || run.Length = 0
            return 0

        startSecond := this.SubtitleRecordStartSecond(run[1])
        endSecond := this.SubtitleRecordEndSecond(run[run.Length])
        return endSecond > startSecond ? endSecond - startSecond : 0
    }

    static SubtitleRecordStartSecond(record) {
        if !IsObject(record) || !record.HasOwnProp("timeLine")
            return 0
        if RegExMatch(record.timeLine, "^(\d\d):(\d\d):(\d\d),(\d{3})\s+-->", &match)
            return Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Integer(match[3]) + (Integer(match[4]) / 1000)
        return 0
    }

    static SubtitleRecordEndSecond(record) {
        if !IsObject(record) || !record.HasOwnProp("timeLine")
            return 0
        if RegExMatch(record.timeLine, "-->\s+(\d\d):(\d\d):(\d\d),(\d{3})", &match)
            return Integer(match[1]) * 3600 + Integer(match[2]) * 60 + Integer(match[3]) + (Integer(match[4]) / 1000)
        return 0
    }

    static PolishSrtBlock(block, &changed := false, &removed := false, polishContext := "", &ruleBefore := "", &ruleAfter := "") {
        changed := false
        removed := false
        ruleBefore := ""
        ruleAfter := ""
        timeLineIndex := 0

        for index, line in block {
            if InStr(line, " --> ") {
                timeLineIndex := index
                break
            }
        }
        if (timeLineIndex = 0 || timeLineIndex >= block.Length)
            return ""

        textLines := []
        loop block.Length - timeLineIndex
            textLines.Push(block[timeLineIndex + A_Index])

        sourceText := this.JoinText(textLines, " ")
        originalText := this.CleanupTranscriptText(sourceText)
        if this.IsSubtitleGapPlaceholderText(originalText) {
            return {
                timeLine: Trim(block[timeLineIndex]),
                text: this.subtitleGapPlaceholderText
            }
        }

        boundary := ""
        cleanedText := this.CleanSonaText(sourceText, polishContext, &boundary)
        if (cleanedText = "") {
            removed := true
            changed := true
            return ""
        }

        changed := StrCompare(cleanedText, originalText, true) != 0
        if changed {
            ruleBefore := originalText
            ruleAfter := cleanedText
        }
        return {
            timeLine: Trim(block[timeLineIndex]),
            text: cleanedText,
            boundary: boundary
        }
    }

    static SubtitleCueBoundary(text, cleaned := "") {
        startsSpeakerTurn := !!RegExMatch(text, "i)^\s*(?:[-‐‑‒–—]\h*\p{L}|(?:модератор|интервьюер|"
            . "респондент|участник|speaker)\h*\d*\h*:)")
        ; A final «..., угу,» can be inside an enumeration split over two cues.
        ; Attribute its separator to the retained word only when the pause was removed.
        if (cleaned != "" && RegExMatch(text, "i)(?:,\s*(?:угу|ага|ну))+,?\s*$", &pause)
            && !RegExMatch(cleaned, "i)(?<!\p{L})(?:угу|ага|ну)$") && !this.IsTranscriptPauseJoin(cleaned))
            text := SubStr(text, 1, pause.Pos - 1) ","
        if RegExMatch(text, "([\p{L}\p{N}]+(?:['’‐‑-][\p{L}\p{N}]+)*[»”" Chr(34) "\])]*)([,;:])\s*$", &match) {
            tail := match[1]
            if (cleaned != "" && (expanded := this.TranscriptShortFormExpansion(tail)) != ""
                && RegExMatch(cleaned, "i)(?<!\p{L})" expanded "$", &retained))
                tail := retained[0]
            return { startsSpeakerTurn: startsSpeakerTurn, tail: tail, separator: match[2] }
        }
        return { startsSpeakerTurn: startsSpeakerTurn, tail: "", separator: "" }
    }

    static CleanSonaText(text, polishContext := "", &boundary := unset) {
        text := this.SanitizeSonaRunawayText(text)
        text := this.RemoveUnicodeReplacementCharacters(text)
        text := this.RemoveSonaMarkers(text)
        source := text
        text := this.CleanupTranscriptText(text)
        text := this.RemoveTranscriptSpeakerBulletDashes(text)
        text := this.ApplyTranscriptTextRules(text, polishContext)
        text := this.ApplyTranscriptStyle(text, polishContext)
        text := this.ApplyTranscriptDirectSpeechQuotes(text)
        text := this.RemoveTranscriptDuplicateRepeats(text)
        text := this.RemoveTranscriptSpeakerBulletDashes(text)
        text := this.CleanupTranscriptText(text)
        if IsSet(boundary) {
            boundary := this.SubtitleCueBoundary(source, text)
            if RegExMatch(source, "^\s*(?:(?:ну+|угу|ага),?\s+)+([а-яё]+)(?!\p{L})", &pause)
                && RegExMatch(text, "^[А-ЯЁ]")
                boundary.afterPause := pause[1]
        }
        return text
    }

    static ApplyTranscriptTextRules(text, polishContext) {
        fillerPatterns := IsObject(polishContext) && polishContext.HasOwnProp("fillerPatterns")
            ? polishContext.fillerPatterns
            : this.TranscriptFillerPatterns()
        text := this.RemoveTranscriptFillersWithPatterns(text, fillerPatterns)
        text := this.NormalizeTranscriptVerbCase(text, polishContext)
        autocorrectRules := IsObject(polishContext) && polishContext.HasOwnProp("autocorrectRules")
            ? polishContext.autocorrectRules
            : this.TranscriptAutocorrectRules()
        searchIndex := IsObject(polishContext) && polishContext.HasOwnProp("autocorrectIndex") ? polishContext.autocorrectIndex : ""
        text := this.ApplyTranscriptAutocorrectRules(text, autocorrectRules, searchIndex)
        text := this.ExpandTranscriptShortForms(text)
        text := this.NormalizeTranscriptNumbers(text)
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(что|едва|вряд)[‐‑-](ли)(?![\p{L}\p{N}_-])", "$1 $2")
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(как)[‐‑-](будто)(?![\p{L}\p{N}_-])", "$1 $2")
        text := RegExReplace(text, "i)(?<![\p{L}\p{N}_-])(потому)[‐‑-](что)(?![\p{L}\p{N}_-])", "$1 $2")
        text := this.ApplyBuiltInPunctuationCommaRules(text, polishContext)
        return this.ApplyRussianHyphenatedWords(text, polishContext)
    }

    static IsSubtitleGapPlaceholderText(text) {
        return Trim(text) = this.subtitleGapPlaceholderText
    }

    static SanitizeSonaRunawayText(text) {
        if !this.IsSonaRunawayText(text)
            return text

        duplicate := this.FindSonaDuplicateFragment(text)
        if (duplicate != "")
            return duplicate

        firstPhrase := this.FirstSonaPhrase(text)
        if (firstPhrase != "")
            return firstPhrase

        markerPos := this.FirstSonaMarkerPosition(text)
        if (markerPos > 1)
            return SubStr(text, 1, markerPos - 1)

        return text
    }

    static IsSonaRunawayText(text) {
        if (StrLen(text) < this.sonaRunawayTextChars)
            return false

        begMarkers := this.RegexMatchCount(text, "\[_BEG_\]")
        timeMarkers := this.RegexMatchCount(text, "\[_TT_[^\]]*\]")
        return begMarkers >= this.sonaRunawayBegMarkers || timeMarkers >= this.sonaRunawayTimeMarkers
    }

    static FindSonaDuplicateFragment(text) {
        markerPos := this.FirstSonaMarkerPosition(text)
        if (markerPos <= 1)
            return ""

        leadingText := SubStr(text, 1, markerPos - 1)
        leadingText := this.CleanupTranscriptText(this.RemoveSonaMarkers(this.RemoveUnicodeReplacementCharacters(
            leadingText)))
        prefix := this.SonaDuplicateSearchPrefix(leadingText)
        if (prefix = "")
            return ""

        cleanedText := this.CleanupTranscriptText(this.RemoveSonaMarkers(this.RemoveUnicodeReplacementCharacters(text)))
        lowerText := StrLower(cleanedText)
        lowerPrefix := StrLower(prefix)
        firstPos := InStr(lowerText, lowerPrefix)
        if (firstPos <= 0)
            return ""

        secondPos := InStr(lowerText, lowerPrefix, false, firstPos + StrLen(lowerPrefix))
        if (secondPos <= 0)
            return ""

        return this.TrimSubtitleFragment(SubStr(cleanedText, secondPos))
    }

    static SonaDuplicateSearchPrefix(text) {
        words := []
        normalized := RegExReplace(text, "[^А-Яа-яЁёA-Za-z0-9]+", " ")
        for word in StrSplit(Trim(normalized), " ") {
            word := Trim(word)
            if (word != "")
                words.Push(word)
        }
        if (words.Length < 4)
            return ""

        count := Min(6, words.Length)
        prefixWords := []
        loop count
            prefixWords.Push(words[A_Index])
        return this.JoinText(prefixWords, " ")
    }

    static FirstSonaPhrase(text) {
        candidate := RegExReplace(text, "^\s*(?:\[_BEG_\]\s*)+", "")
        markerPos := this.FirstSonaMarkerPosition(candidate)
        if (markerPos > 1)
            candidate := SubStr(candidate, 1, markerPos - 1)

        candidate := this.CleanupTranscriptText(this.RemoveSonaMarkers(this.RemoveUnicodeReplacementCharacters(
            candidate)))
        return this.TrimSubtitleFragment(candidate)
    }

    static TrimSubtitleFragment(text) {
        text := this.CleanupTranscriptText(text)
        if (text = "")
            return ""

        if RegExMatch(text, "^(.{8,180}?[.!?…])(?:\s|$)", &match)
            return match[1]

        segments := this.SplitSubtitleTextForVlc(text)
        return segments.Length > 0 ? segments[1] : text
    }

    static FirstSonaMarkerPosition(text) {
        begPos := RegExMatch(text, "\[_BEG_\]?", &begMatch)
        timePos := RegExMatch(text, "\[_TT_[^\]\r\n]*\]?", &timeMatch)
        truncPos := RegExMatch(text, "\[_T(?![A-Za-z0-9_])", &truncMatch)

        minPos := 0
        for pos in [begPos, timePos, truncPos] {
            if (pos > 0 && (minPos = 0 || pos < minPos))
                minPos := pos
        }
        return minPos
    }

    static RemoveSonaMarkers(text) {
        ; Complete Sona control markers from the ASR stream.
        text := RegExReplace(text, "\[_BEG_\]", " ")
        text := RegExReplace(text, "\[_TT_[^\]]*\]", " ")
        ; Truncated leftovers when a marker was cut mid-token: [_T, [_TT_, [_BEG_, [_TT_01:19
        text := RegExReplace(text, "\[_BEG_?", " ")
        text := RegExReplace(text, "\[_TT_[^\]\r\n]*", " ")
        text := RegExReplace(text, "\[_T(?![A-Za-z0-9_])", " ")
        return text
    }

    static RemoveUnicodeReplacementCharacters(text) {
        return StrReplace(text, Chr(0xFFFD), "")
    }

    static RegexMatchCount(text, pattern) {
        count := 0
        offset := 1
        while RegExMatch(text, pattern, &match, offset) {
            count += 1
            offset := match.Pos(0) + Max(1, match.Len(0))
        }
        return count
    }

    static polishCheckpointInterval := 10

    static CollectSageCheckUnits(records) {
        units := []
        if !IsObject(records)
            return units

        for index, record in records {
            if record.HasOwnProp("raw") || !record.HasOwnProp("text")
                continue

            text := record.text
            flat := Trim(StrReplace(StrReplace(StrReplace(text, "`r`n", " "), "`r", " "), "`n", " "))
            if (flat = "" || this.IsSubtitleGapPlaceholderText(flat) || !RegExMatch(flat, "[А-Яа-яЁё]"))
                continue

            ; One SRT cue = one Sage target (same idea as VS Code paragraph scope).
            ; Splitting/packing short sentences hid context and inflated empty X/X ticks.
            if (StrLen(flat) < 3)
                continue
            units.Push({
                recordIndex: index,
                offset: 1,
                length: StrLen(flat),
                text: flat
            })
        }
        return units
    }

    static ApplyRussianGrammarToSubtitleRecords(records, &reviewChanges := unset, &suggestChanges := unset, mutateRecords := true, job := "", &paused := unset, resumeCheckpoint := "") {
        if IsSet(reviewChanges)
            reviewChanges := []
        if IsSet(suggestChanges)
            suggestChanges := []
        if IsSet(paused)
            paused := false
        if !IsObject(records) || records.Length = 0
            return 0

        units := this.CollectSageCheckUnits(records)
        if (units.Length = 0)
            return 0

        texts := []
        for unit in units
            texts.Push(unit.text)

        polishToken := 0
        sourceRevision := ""
        if IsObject(job) {
            polishToken := this.polishActiveToken
            sourceRevision := this.PolishSourceRevision(job)
        }

        startIndex := 1
        corrected := []
        sageReviewRows := []
        if IsObject(resumeCheckpoint)
            && Integer(resumeCheckpoint.total) = texts.Length
            && resumeCheckpoint.sourceRevision = sourceRevision {
            startIndex := Max(1, Integer(resumeCheckpoint.done) + 1)
            if IsObject(resumeCheckpoint.corrected) {
                for value in resumeCheckpoint.corrected
                    corrected.Push(value)
            }
            if IsObject(resumeCheckpoint.reviewRows) {
                for row in resumeCheckpoint.reviewRows
                    sageReviewRows.Push(row)
            }
        }

        while (corrected.Length > startIndex - 1)
            corrected.Pop()
        while (corrected.Length < startIndex - 1)
            corrected.Push(texts[corrected.Length + 1])

        total := texts.Length
        if IsObject(job)
            this.WritePolishSentenceProgress(job, startIndex - 1, total, true)

        batchSize := VSCodeExtensionSettings.ReadNumber(VSCodeExtensionSettings.NumberSetting("sageBatchSize"))
        appliedCount := 0
        index := startIndex
        while (index <= total) {
            if IsObject(job) && this.ShouldAbortPolishRun(job, polishToken) {
                if this.IsPolishPauseRequested(job) {
                    this.SavePolishCheckpoint(job, sourceRevision, index - 1, total, corrected, sageReviewRows, true)
                    this.WritePolishPausedProgress(job, index - 1, total)
                    if IsSet(paused)
                        paused := true
                    return appliedCount
                }
                this.ClearPolishCheckpoint(job)
                return 0
            }

            ; Stop at the next checkpoint, including when resuming an older partial run.
            untilCheckpoint := this.polishCheckpointInterval - Mod(index - 1, this.polishCheckpointInterval)
            batch := []
            loop Min(batchSize, total - index + 1, untilCheckpoint)
                batch.Push(texts[index + A_Index - 1])
            batchApplied := 0
            batchRows := []
            chunk := TypeMateSageApplyToTexts(batch, &batchApplied, &batchRows, "", "", false)
            if !(chunk is Array) || chunk.Length != batch.Length
                throw Error("Sage вернул неполную группу субтитров.")
            corrected.Push(chunk*)
            sageReviewRows.Push(batchRows*)
            appliedCount += batchApplied
            index += batch.Length - 1
            if IsObject(job) {
                this.WritePolishSentenceProgress(job, index, total)
                this.SavePolishCheckpoint(job, sourceRevision, index, total, corrected, sageReviewRows)
            }
            index += 1
        }

        if IsObject(job) && this.ShouldAbortPolishRun(job, polishToken) {
            if this.IsPolishPauseRequested(job) {
                this.SavePolishCheckpoint(job, sourceRevision, total, total, corrected, sageReviewRows, true)
                this.WritePolishPausedProgress(job, total, total)
                if IsSet(paused)
                    paused := true
                return appliedCount
            }
            this.ClearPolishCheckpoint(job)
            return 0
        }

        if !IsObject(corrected) || corrected.Length != texts.Length
            return 0

        if IsObject(sageReviewRows) {
            for row in sageReviewRows {
                if !IsObject(row)
                    continue
                kind := row.HasOwnProp("kind") ? row.kind : "auto"
                before := row.HasOwnProp("before") ? row.before : ""
                after := row.HasOwnProp("after") ? row.after : ""
                if (before = "" || after = "" || StrCompare(before, after, true) = 0)
                    continue
                timeLine := ""
                for itemIndex, unit in units {
                    if (StrCompare(unit.text, before, true) = 0) {
                        record := records[unit.recordIndex]
                        timeLine := record.HasOwnProp("timeLine") ? record.timeLine : ""
                        break
                    }
                }
                change := this.PolishReviewChange(timeLine, before, after)
                if (kind = "suggest") {
                    if IsSet(suggestChanges)
                        suggestChanges.Push(change)
                } else if IsSet(reviewChanges) {
                    reviewChanges.Push(change)
                }
            }
        }

        if !mutateRecords
            return appliedCount

        ; Patch cues from the end so earlier offsets stay valid.
        loop units.Length {
            itemIndex := units.Length - A_Index + 1
            unit := units[itemIndex]
            value := this.CleanupTranscriptText(corrected[itemIndex])
            if (value = "" || StrCompare(value, unit.text, true) = 0)
                continue

            record := records[unit.recordIndex]
            cueText := StrReplace(StrReplace(StrReplace(record.text, "`r`n", " "), "`r", " "), "`n", " ")
            start := unit.offset
            end := start + unit.length - 1
            if (start < 1 || end > StrLen(cueText))
                continue
            if (StrCompare(SubStr(cueText, start, unit.length), unit.text, true) != 0)
                continue

            record.text := SubStr(cueText, 1, start - 1) value SubStr(cueText, end + 1)
            record.changed := true
        }

        changed := 0
        for record in records {
            if record.HasOwnProp("changed") && record.changed
                changed += 1
        }
        return changed
    }

    static WritePolishSentenceProgress(job, done, total, forcePost := false) {
        if !IsObject(job)
            return false
        total := Max(0, Integer(total))
        done := Max(0, Min(total, Integer(done)))
        ; Prefer Ceil so early units (e.g. 4/2092) move the bar past a dead 1% floor.
        percent := 1
        if (total > 0) {
            if (done >= total)
                percent := 99
            else if (done > 0)
                percent := Min(99, Max(1, Ceil((done * 100) / total)))
        }
        this.WriteProgress(job, "ready", percent, done "/" total, "polish_text")
        this.PublishState()
        ; Full JobSummariesJson is expensive — post at most ~2x/sec so Toggle stays responsive.
        now := A_TickCount
        if !forcePost && this.polishProgressLastPostTick && (now - this.polishProgressLastPostTick) < 750
            && done > 0 && done < total
            return true
        this.polishProgressLastPostTick := now
        try TypeMateDashboardPostJobSummary()
        return true
    }

    static WritePolishPausedProgress(job, done, total) {
        if !IsObject(job)
            return false
        total := Max(0, Integer(total))
        done := Max(0, Min(total, Integer(done)))
        percent := 1
        if (total > 0) {
            if (done >= total)
                percent := 99
            else if (done > 0)
                percent := Min(99, Max(1, Ceil((done * 100) / total)))
        }
        this.WriteProgress(job, "ready", percent, done "/" total, "polish_paused")
        this.PublishState()
        try TypeMateDashboardPostJobSummary()
        return true
    }

    static PolishLockPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\polish.lock"
    }

    static PolishWorkingSrtPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        ; An input named polish.work.mp4 owns polish.work.srt.
        if (this.EnhancedOutputBaseName(job) = "polish.work" || (job.HasOwnProp("name") && job.name = "polish.work"))
            return jobDir "\polish.work.srt.tmp"
        return jobDir "\polish.work.srt"
    }

    static PolishCheckpointMetaPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\polish.checkpoint.ini"
    }

    static PolishCheckpointCorrectionsPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\polish.corrections.jsonl"
    }

    static PolishCheckpointReviewsPath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\polish.reviews.jsonl"
    }

    static PolishSourceRevision(job) {
        path := this.SubtitlePathForJob(job)
        return this.SubtitleFileRevisionLite(path)
    }

    static WritePolishWorkingSrt(job, content) {
        path := this.PolishWorkingSrtPath(job)
        if (path = "")
            return false
        return this.WriteTextAtomic(path, content)
    }

    static ReadPolishWorkingSrt(job) {
        path := this.PolishWorkingSrtPath(job)
        if (path = "" || !FileExist(path))
            return ""
        try return FileRead(path, "UTF-8")
        catch
            return ""
    }

    static HasPolishCheckpoint(job) {
        metaPath := this.PolishCheckpointMetaPath(job)
        workPath := this.PolishWorkingSrtPath(job)
        return metaPath != "" && FileExist(metaPath) && workPath != "" && FileExist(workPath)
    }

    static ClearPolishCheckpoint(job) {
        if !IsObject(job)
            return false
        for path in [
            this.PolishCheckpointMetaPath(job),
            this.PolishCheckpointCorrectionsPath(job),
            this.PolishCheckpointReviewsPath(job),
            this.PolishWorkingSrtPath(job)
        ] {
            if (path != "")
                try FileDelete(path)
        }
        return true
    }

    static SavePolishCheckpoint(job, sourceRevision, done, total, corrected, reviewRows, force := false) {
        if !IsObject(job)
            return false
        metaPath := this.PolishCheckpointMetaPath(job)
        correctionsPath := this.PolishCheckpointCorrectionsPath(job)
        reviewsPath := this.PolishCheckpointReviewsPath(job)
        if (metaPath = "" || correctionsPath = "" || reviewsPath = "")
            return false

        done := Max(0, Integer(done))
        total := Max(0, Integer(total))
        ; Full rewrite of thousands of escaped lines every sentence was O(n²) and could
        ; stall the run long enough for soft-timeout hard-abort to wipe progress.
        if !force && done > 0 && done < total && Mod(done, this.polishCheckpointInterval) != 0
            return true

        lines := ""
        if IsObject(corrected) {
            limit := Min(done, corrected.Length)
            index := 1
            while (index <= limit) {
                lines .= '"' this.JsonEscape(corrected[index]) '"`n'
                index += 1
            }
        }
        if !this.WriteTextAtomic(correctionsPath, lines)
            return false

        reviewLines := ""
        reviewCount := 0
        if IsObject(reviewRows) {
            for row in reviewRows {
                if !IsObject(row)
                    continue
                before := row.HasOwnProp("before") ? row.before : ""
                after := row.HasOwnProp("after") ? row.after : ""
                kind := row.HasOwnProp("kind") ? row.kind : "auto"
                if (before = "" || after = "")
                    continue
                reviewLines .= '"' this.JsonEscape(before) '","' this.JsonEscape(after) '","' this.JsonEscape(kind) '"`n'
                reviewCount += 1
            }
        }
        if !this.WriteTextAtomic(reviewsPath, reviewLines)
            return false

        metadata := "[Checkpoint]`nsourceRevision=" sourceRevision "`ndone=" done "`ntotal=" total "`nreviewCount=" reviewCount "`n"
        return this.WriteTextAtomic(metaPath, metadata)
    }

    static LoadPolishCheckpoint(job) {
        if !this.HasPolishCheckpoint(job)
            return ""
        metaPath := this.PolishCheckpointMetaPath(job)
        correctionsPath := this.PolishCheckpointCorrectionsPath(job)
        reviewsPath := this.PolishCheckpointReviewsPath(job)
        sourceRevision := IniRead(metaPath, "Checkpoint", "sourceRevision", "")
        done := Integer(IniRead(metaPath, "Checkpoint", "done", "0"))
        total := Integer(IniRead(metaPath, "Checkpoint", "total", "0"))
        if (total <= 0 || done < 0 || done > total)
            return ""

        corrected := []
        try raw := FileRead(correctionsPath, "UTF-8")
        catch
            raw := ""
        if (SubStr(raw, 1, 1) = Chr(0xFEFF))
            raw := SubStr(raw, 2)
        for line in StrSplit(raw, "`n", "`r") {
            line := Trim(line)
            if (line = "")
                continue
            if RegExMatch(line, '^"((?:\\.|[^"\\])*)"\s*$', &match)
                corrected.Push(this.JsonUnescape(match[1]))
        }
        if (corrected.Length < done)
            return ""
        while (corrected.Length > done)
            corrected.Pop()

        reviewCount := Integer(IniRead(metaPath, "Checkpoint", "reviewCount", "-1"))
        reviewRows := []
        try reviewRaw := FileRead(reviewsPath, "UTF-8")
        catch
            reviewRaw := ""
        if (SubStr(reviewRaw, 1, 1) = Chr(0xFEFF))
            reviewRaw := SubStr(reviewRaw, 2)
        for line in StrSplit(reviewRaw, "`n", "`r") {
            line := Trim(line)
            if (line = "")
                continue
            if RegExMatch(line, '^"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*,\s*"((?:\\.|[^"\\])*)"\s*$', &match) {
                reviewRows.Push({
                    before: this.JsonUnescape(match[1]),
                    after: this.JsonUnescape(match[2]),
                    kind: this.JsonUnescape(match[3])
                })
            }
        }

        if (reviewCount >= 0) {
            while (reviewRows.Length > reviewCount)
                reviewRows.Pop()
        }

        return {
            sourceRevision: sourceRevision,
            done: done,
            total: total,
            corrected: corrected,
            reviewRows: reviewRows
        }
    }

    static IsPolishCheckpointCompatible(job, checkpoint, content) {
        if !IsObject(job) || !IsObject(checkpoint)
            return false
        if (checkpoint.total <= 0)
            return false
        currentRevision := this.PolishSourceRevision(job)
        if (currentRevision = "" || checkpoint.sourceRevision = "" || checkpoint.sourceRevision != currentRevision)
            return false
        ; Rules may change the prepared text without changing the source SRT.
        return content != "" && this.ReadPolishWorkingSrt(job) == content
    }

    static SageCheckDonePath(job) {
        if !IsObject(job)
            return ""
        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return jobDir "\sage-check.done"
    }

    static MarkSageCheckDone(job) {
        path := this.SageCheckDonePath(job)
        if (path = "")
            return false
        try FileDelete(path)
        try FileAppend(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), path, "UTF-8")
        catch
            return false
        this.ClearPolishCheckpoint(job)
        return true
    }

    static IsSageCheckDone(job) {
        path := this.SageCheckDonePath(job)
        return path != "" && FileExist(path)
    }

    static BeginPolishLock(job) {
        if !IsObject(job)
            return false
        this.ClearPolishCancel(job.id)
        this.ClearPolishPause(job.id)
        this.polishActiveToken += 1
        this.polishRunningJobId := job.id
        path := this.PolishLockPath(job)
        if (path = "")
            return false
        try FileDelete(path)
        try FileAppend(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss"), path, "UTF-8")
        catch
            return false
        return true
    }

    static RequestPolishCancel(jobId) {
        if (jobId = "")
            return false
        this.ClearPolishPause(jobId)
        this.polishCancelJobId := jobId
        return true
    }

    static RequestPolishPause(jobId) {
        if (jobId = "")
            return false
        this.ClearPolishCancel(jobId)
        this.polishPauseJobId := jobId
        return true
    }

    static PausePolishJob(jobId) {
        job := this.JobById(jobId)
        if !IsObject(job)
            return { ok: false, message: "Файл не выбран.", refreshJobs: true }
        if this.IsJobPolishPaused(job)
            return { ok: true, message: "ИИ-проверка уже на паузе. Нажмите «Продолжить».", refreshJobs: true }
        if !this.IsJobPolishRunning(job)
            return { ok: false, message: "ИИ-проверка сейчас не выполняется.", refreshJobs: true }
        this.RequestPolishPause(jobId)
        return { ok: true, message: "Ставлю ИИ-проверку на паузу…", refreshJobs: true }
    }

    static ClearPolishCancel(jobId := "") {
        if (jobId = "" || this.polishCancelJobId = jobId)
            this.polishCancelJobId := ""
        return true
    }

    static ClearPolishPause(jobId := "") {
        if (jobId = "" || this.polishPauseJobId = jobId)
            this.polishPauseJobId := ""
        return true
    }

    static IsPolishCancelRequested(job) {
        return IsObject(job) && this.polishCancelJobId != "" && this.polishCancelJobId = job.id
    }

    static IsPolishPauseRequested(job) {
        return IsObject(job) && this.polishPauseJobId != "" && this.polishPauseJobId = job.id
    }

    static ShouldAbortPolishRun(job, polishToken) {
        if !IsObject(job)
            return true
        if this.IsPolishCancelRequested(job) || this.IsPolishPauseRequested(job)
            return true
        return polishToken != 0 && this.polishActiveToken != polishToken
    }

    static EndPolishLock(job, clearStuckProgress := false) {
        if IsObject(job) && this.polishRunningJobId = job.id
            this.polishRunningJobId := ""
        path := this.PolishLockPath(job)
        if (path = "")
            return
        try FileDelete(path)
        if !clearStuckProgress || !IsObject(job)
            return
        ; Keep pause checkpoints so «Продолжить» survives a reclaim.
        if this.HasPolishCheckpoint(job) {
            checkpoint := this.LoadPolishCheckpoint(job)
            if IsObject(checkpoint)
                this.WritePolishPausedProgress(job, checkpoint.done, checkpoint.total)
            return
        }
        this.ClearPolishCheckpoint(job)
        ; Clear orphaned polish_text progress so the card shows «ИИ-проверка» again.
        progress := this.ReadProgress(job)
        if (progress.phase = "polish_text" || progress.phase = "polish_paused")
            this.WriteProgress(job, "ready", 0, "", "complete")
    }

    static IsJobPolishRunning(job) {
        if !IsObject(job)
            return false
        ; In-memory owner is authoritative for the current TypeMate process.
        if (this.polishRunningJobId != "" && this.polishRunningJobId = job.id)
            return true
        ; Leftover lock from a crashed/aborted run — reclaim so the button returns.
        path := this.PolishLockPath(job)
        if (path != "" && FileExist(path))
            this.EndPolishLock(job, true)
        return false
    }

    static IsJobPolishPaused(job) {
        if !IsObject(job) || this.IsJobPolishRunning(job)
            return false
        return this.HasPolishCheckpoint(job)
    }

    static ReclaimStalePolishLocks() {
        for job in this.Jobs() {
            if !IsObject(job)
                continue
            if (this.polishRunningJobId != "" && this.polishRunningJobId = job.id)
                continue
            path := this.PolishLockPath(job)
            if (path != "" && FileExist(path))
                this.EndPolishLock(job, true)
            else if this.HasPolishCheckpoint(job) {
                ; Lock gone but checkpoint remains (hard abort / crash) — show «Продолжить».
                checkpoint := this.LoadPolishCheckpoint(job)
                if IsObject(checkpoint)
                    this.WritePolishPausedProgress(job, checkpoint.done, checkpoint.total)
            } else {
                ; Orphan polish.work.srt without meta would block nothing but confuses resume.
                workPath := this.PolishWorkingSrtPath(job)
                if (workPath != "" && FileExist(workPath))
                    this.ClearPolishCheckpoint(job)
            }
        }
    }
