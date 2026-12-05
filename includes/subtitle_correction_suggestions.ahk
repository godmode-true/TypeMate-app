class SubtitleCorrectionSuggestions {
    static Directory() {
        return AppPaths.PersistentUserDataDir() "\subtitle-correction-suggestions"
    }

    static Read(documentKey := "") {
        if (documentKey != "" && !RegExMatch(documentKey, "^[0-9a-f]{64}$"))
            return []

        counts := Map()
        pattern := this.Directory() "\" (documentKey = "" ? "*" : documentKey "-*") ".tsv"
        Loop Files, pattern, "F" {
            if (A_LoopFileSize > 8192 || !RegExMatch(A_LoopFileName, "^([a-f0-9]{64})-[a-f0-9]{64}\.tsv$", &name))
                continue
            try fields := StrSplit(FileRead(A_LoopFileFullPath, "UTF-8"), "`t")
            catch
                continue
            if (fields.Length != 5)
                continue
            source := fields[1]
            replacement := fields[2]
            if (!RegExMatch(source, "^\p{L}{4,32}$") || !RegExMatch(replacement, "^\p{L}{4,32}$") || source = replacement)
                continue

            key := name[1] "|" source "|" replacement
            if !counts.Has(key) {
                counts[key] := {
                    documentKey: name[1], documentName: fields[3], source: source, replacement: replacement,
                    jobId: fields[4], subtitlePath: fields[5], count: 0
                }
            }
            counts[key].count += 1
        }

        proposals := []
        existing := ""
        for , proposal in counts {
            if (proposal.count < 2)
                continue
            if !IsObject(existing) {
                existing := Map()
                for entry in JobManager.TranscriptAutocorrectEntries() {
                    if !entry.regex
                        existing[JobManager.TranscriptAutocorrectSourceKey(entry.source)] := true
                }
            }
            if !existing.Has(JobManager.TranscriptAutocorrectSourceKey(proposal.source))
                proposals.Push(proposal)
        }
        return proposals
    }

    static Approve(documentKey, encodedSource, encodedReplacement) {
        source := HotstringEditor.UrlDecode(encodedSource)
        replacement := HotstringEditor.UrlDecode(encodedReplacement)
        if (documentKey = "")
            return { ok: false, message: "Предложение устарело. Обновите список." }
        for proposal in this.Read(documentKey) {
            if (proposal.source != source || proposal.replacement != replacement)
                continue

            result := JobManager.AddTranscriptAutocorrectRule(encodedSource, encodedReplacement, "", false)
            if !result.ok
                return result
            if result.HasOwnProp("transcriptAutocorrectClearForm")
                result.DeleteProp("transcriptAutocorrectClearForm")
            if (proposal.jobId != "" && proposal.subtitlePath != "") {
                entry := JobManager.TranscriptAutocorrectEntry(source, replacement)
                target := { jobId: proposal.jobId, subtitlePath: proposal.subtitlePath }
                applied := JobManager.ApplyTranscriptAutocorrectEntriesToReadyJobs([entry], "", true, target)
                result := JobManager.AppendTranscriptAutocorrectApplyMessage(result, applied)
                if (applied.files = 0)
                    result.message .= " В связанных субтитрах замен не сделано."
            }
            return result
        }
        return { ok: false, message: "Предложение устарело или автозамена для этого слова уже есть." }
    }
}
