class WordExport {
    static recordingEndPattern := "i)(?:\A|\r)\h*(?:\(\d{1,7}:\d{2}:\d{2}\)(?:(?:\h*\r)+\h*Конец\h+записи\.?)?"
        . "|Конец\h+записи\.?)\h*(?:\r\h*)*\z"

    static Run(textPath, snapshotPath := "") {
        try {
            mutex := DllCall("CreateMutexW", "Ptr", 0, "Int", true, "Str", "Local\TypeMate.WordExport", "Ptr")
            if !mutex
                throw OSError()
            alreadyRunning := A_LastError = 183
            try {
                if alreadyRunning
                    throw Error("Дождитесь окончания предыдущего экспорта в Word.")
                result := this.Export(textPath, snapshotPath)
                if !IsObject(result)
                    return 2

                try A_Clipboard := String(result.characters)
                catch {
                    throw Error("Документ сохранён: " result.path ". СБП: " result.characters ". Буфер обмена недоступен.")
                }
                if (snapshotPath != "")
                    FileAppend(result.characters "`n" result.path, "*", "UTF-8-RAW")
                return 0
            } finally {
                if !alreadyRunning
                    DllCall("ReleaseMutex", "Ptr", mutex)
                DllCall("CloseHandle", "Ptr", mutex)
            }
        } catch as err {
            if (snapshotPath != "")
                FileAppend(err.Message, "**", "UTF-8-RAW")
            else
                MsgBox(err.Message, "TypeMate · Экспорт в Word", "Icon! 4096")
            return 1
        }
    }

    static Export(textPath, snapshotPath) {
        SplitPath(textPath, , , &extension, &name)
        if (extension != "txt" || name = "")
            throw Error("Для экспорта выберите текстовый файл .txt.")

        text := snapshotPath != "" ? FileRead(snapshotPath, "UTF-8") : this.ReadTextFile(textPath)
        if (Trim(text, " `t`r`n") = "")
            throw Error("В файле пока нет текста для экспорта.")

        seconds := TranscriptMediaDuration.ForTranscript(textPath)
        if (seconds <= 0)
            throw Error("Не удалось определить длительность для «" name ".txt»."
                . " Проверьте, что одноимённая запись доступна рядом с текстом или в разделе «Записи» TypeMate.")
        body := this.WithRecordingEnd(text, VlcController.FormatTimecode(seconds, true))

        template := this.SelectTemplate()
        if (template = "")
            return ""

        destination := A_Desktop "\" name ".docx"
        if (AppUtil.PathKey(template) = AppUtil.PathKey(destination))
            throw Error("Имя итогового файла совпадает с именем шаблона. Переименуйте TXT.")

        attributes := FileExist(destination)
        if InStr(attributes, "D")
            throw Error("На рабочем столе уже есть папка с именем " name ".docx.")
        existing := JobManager.FileSignatureForPath(destination)
        if (attributes != "" && !IsObject(existing))
            throw Error("Не удалось проверить существующий документ. Проверьте доступ к файлу.")
        if IsObject(existing) && !ThemedDialog.Confirm("Заменить документ Word?",
            "На рабочем столе уже есть «" name ".docx».", "Заменить", "Отмена", , true)
            return ""

        settings := this.SettingsPath()
        try {
            characters := this.SaveCopy(template, destination, name, body, existing)
        } catch WordExportTemplateError as err {
            if (IniRead(settings, "Word", "template", "") = template)
                try IniDelete(settings, "Word", "template")
            throw err
        }
        try {
            DirCreate(AppPaths.PersistentUserDataDir())
            IniWrite(template, settings, "Word", "template")
        }
        return { path: destination, characters: characters }
    }

    static ReadTextFile(path) {
        bytes := FileRead(path, "RAW")
        if (bytes.Size = 0)
            return ""
        if (bytes.Size >= 2) {
            bom := NumGet(bytes, 0, "UShort")
            if (bom = 0xFEFF || bom = 0xFFFE) {
                length := (bytes.Size - 2) // 2
                if (length = 0)
                    return ""
                if (bom = 0xFEFF) {
                    loop length {
                        offset := A_Index * 2
                        high := NumGet(bytes, offset, "UChar")
                        low := NumGet(bytes, offset + 1, "UChar")
                        NumPut("UShort", high * 256 + low, bytes, offset)
                    }
                }
                return StrGet(bytes.Ptr + 2, length, "UTF-16")
            }
        }
        bomLength := bytes.Size >= 3 && NumGet(bytes, 0, "UShort") = 0xBBEF && NumGet(bytes, 2, "UChar") = 0xBF ? 3 : 0
        if (bomLength = bytes.Size)
            return ""
        start := bytes.Ptr + bomLength
        length := bytes.Size - bomLength
        validUtf8 := DllCall("MultiByteToWideChar", "UInt", 65001, "UInt", 8, "Ptr", start,
            "Int", length, "Ptr", 0, "Int", 0, "Int")
        return StrGet(start, length, validUtf8 ? "UTF-8" : "CP1251")
    }

    static SettingsPath() {
        return AppPaths.PersistentUserDataDir() "\word-export.ini"
    }

    static SelectTemplate() {
        template := IniRead(this.SettingsPath(), "Word", "template", "")
        if RegExMatch(template, "i)\.docx$") && FileExist(template) && !InStr(FileExist(template), "D")
            return template
        return FileSelect(1, A_Desktop "\", "Выберите шаблон для экспорта в Word", "Шаблон Word (*.docx)")
    }

    static WithRecordingEnd(text, duration) {
        text := RegExReplace(text, "\r\n|\n", "`r")
        text := RegExReplace(text, this.recordingEndPattern)
        text := RegExReplace(text, "(?:\r[ \t]*)+$")
        if (Trim(text, " `t`r") = "")
            throw Error("Добавьте текст расшифровки перед экспортом.")
        return text "`r`r" duration "`rКонец записи."
    }

    static SaveCopy(template, destination, name, body, existing := "") {
        if !RegExMatch(template, "i)\.docx$")
            throw WordExportTemplateError("Выберите шаблон в формате .docx.")

        SplitPath(destination, , &parent)
        workDir := parent "\.TypeMate-Word-" ProcessExist() "-" A_TickCount
        staged := workDir "\transcript.docx"
        DirCreate(workDir)
        try {
            try FileSetAttrib("+H", workDir)
            FileCopy(template, staged)
            FileSetAttrib("-R", staged)
            count := this.FormatCopy(staged, name, body)
            current := JobManager.FileSignatureForPath(destination)
            if IsObject(existing) && (!IsObject(current) || existing.size != current.size || existing.modified != current.modified)
                throw Error("Документ на рабочем столе изменился. Запустите экспорт ещё раз.")
            if !AppUtil.CommitDurableFile(staged, destination, IsObject(existing))
                throw Error("Не удалось сохранить «" name ".docx». Проверьте, доступен ли файл на рабочем столе.")
            return count
        } finally {
            try FileDelete(staged)
            try DirDelete(workDir)
        }
    }

    static FormatCopy(path, name, text) {
        try word := ComObject("Word.Application")
        catch {
            throw Error("Для экспорта и подсчёта СБП установите настольный Microsoft Word.")
        }
        document := ""
        try {
            word.DisplayAlerts := 0
            word.AutomationSecurity := 3  ; msoAutomationSecurityForceDisable
            word.ScreenUpdating := false
            document := word.Documents.Open(path, false, false, false)
            if document.ReadOnly || document.ProtectionType != -1 || document.Sections.Count != 1
                throw WordExportTemplateError("Выберите редактируемый шаблон Word с одним разделом.")

            document.TrackRevisions := false
            this.FillHeaders(document, name, FormatTime(A_Now, "dd.MM.yyyy"))
            content := document.Content
            document.Range(content.Start, content.End - 1).Text := SocialProfile.Annotate(text)
            this.FormatTranscript(document)
            document.Repaginate()
            this.UpdatePageNumbers(document)
            document.Save()
            return Integer(document.ComputeStatistics(3, true))  ; wdStatisticCharacters
        } finally {
            if IsObject(document)
                try document.Close(0)
            try word.Quit(0)
        }
    }

    static FillHeaders(document, name, date) {
        labels := Map("Название файла:", name, "Расшифровка выполнена:", date)
        updated := Map()
        section := document.Sections.Item(1)
        for index in this.HeaderFooterIndices(section) {
            header := section.Headers.Item(index)
            if !header.Exists
                continue
            paragraphs := header.Range.Paragraphs
            loop paragraphs.Count {
                range := paragraphs.Item(A_Index).Range
                if !RegExMatch(range.Text, "^[ \t]*(Название файла:|Расшифровка выполнена:)", &match)
                    continue
                label := match[1]
                range.End -= 1  ; Keep the paragraph mark and header layout.
                range.Text := label " " labels[label]
                range.Font.Size := 9
                range.Font.Color := 0x595959
                updated[label] := true
            }
        }
        if (updated.Count != labels.Count)
            throw WordExportTemplateError("В верхнем колонтитуле шаблона нужны строки «Название файла:» и «Расшифровка выполнена:».")
    }

    static FormatTranscript(document) {
        content := document.Content
        font := content.Font
        font.Reset()
        font.Name := "Calibri"
        font.Size := 12
        format := content.ParagraphFormat
        format.Alignment := 3  ; wdAlignParagraphJustify
        format.LeftIndent := 0
        format.RightIndent := 0
        format.FirstLineIndent := 0
        format.CharacterUnitFirstLineIndent := 0
        format.MirrorIndents := false
        format.SpaceBeforeAuto := false
        format.SpaceAfterAuto := false
        format.SpaceBefore := 0
        format.SpaceAfter := 6
        format.LineSpacingRule := 0  ; wdLineSpaceSingle

        text := content.Text
        this.StyleMatches(document, text, "(*ANYCRLF)(?im)^(?:Модератор|Интервьюер):[^\r\n]*", "bold")
        this.StyleMatches(document, text, "(*ANYCRLF)(?m)^[A-ZА-ЯЁ][^:\r\n]*:", "bold")
        this.StyleMatches(document, text, "\[[^\[\]\r\n]*\]", "italic")
        this.StyleMatches(document, text, "i)\(НРЗБ[ \t\x{00A0}]+\d{2,}:[0-5]\d:[0-5]\d\)", "unclear")
        if InStr(text, "[@")
            this.LinkProfiles(document, text)
    }

    static LinkProfiles(document, text) {
        links := []
        sites := Map()
        try sites := SocialProfile.ReadIndex()
        catch as err
            AppErrorHandler.Report("WordExport.ReadProfileSites", err)
        position := 1
        while RegExMatch(text, "(?<!\[)\[@(" SocialProfile.handle ")\](?![\](])", &match, position) {
            position := match.Pos(0) + match.Len(0)
            start := match.Pos(0)  ; zero-based Word offset of @, just after [
            from := Max(1, start - 160)
            prefix := SubStr(text, from, start - from)
            address := SocialProfile.Address(prefix, match[1], sites)
            if address != ""
                links.Push({ start: start, label: "@" match[1], address: address })
        }
        ; Hyperlink field codes shift all subsequent Word ranges. Link only
        ; the handle, after other formatting and working from right to left.
        loop links.Length {
            item := links.Pop()
            anchor := document.Range(item.start, item.start + StrLen(item.label))
            if !(anchor.Text == item.label)
                continue
            link := document.Hyperlinks.Add(anchor, item.address)
            link.Range.Font.Italic := true
        }
    }

    static StyleMatches(document, text, pattern, style) {
        position := 1
        while RegExMatch(text, pattern, &match, position) {
            start := match.Pos(0) - 1
            position := match.Pos(0) + match.Len(0)
            font := document.Range(start, position - 1).Font
            if (style = "italic") {
                font.Italic := true
            } else {
                font.Bold := true
                if (style = "unclear")
                    font.Color := 255  ; wdColorRed
            }
        }
    }

    static UpdatePageNumbers(document) {
        section := document.Sections.Item(1)
        for index in this.HeaderFooterIndices(section) {
            footer := section.Footers.Item(index)
            if !footer.Exists
                continue
            fields := footer.Range.Fields
            loop fields.Count {
                field := fields.Item(A_Index)
                if (field.Type = 33 || field.Type = 26)  ; PAGE, NUMPAGES
                    field.Update()
            }
        }
    }

    static HeaderFooterIndices(section) {
        indices := [1]  ; wdHeaderFooterPrimary
        setup := section.PageSetup
        if setup.DifferentFirstPageHeaderFooter
            indices.Push(2)
        if setup.OddAndEvenPagesHeaderFooter
            indices.Push(3)
        return indices
    }
}

class WordExportTemplateError extends Error {
}
