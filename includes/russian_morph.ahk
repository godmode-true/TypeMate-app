; Russian morphology helper (pymorphy3) for word-form proposals.
class RussianMorph {
    static ensureAttempted := false
    static readyCache := ""

    static CliPath() {
        SageSetup.EnsureRuntimeScripts()
        path := SageSetup.RuntimeScriptsDir() "\russian-morph-cli.py"
        if FileExist(path)
            return path
        for candidate in [
            A_ScriptDir "\scripts\russian-morph-cli.py",
            A_ScriptDir "\..\scripts\russian-morph-cli.py",
        ] {
            if FileExist(candidate)
                return candidate
        }
        return ""
    }

    static LibDir() {
        cli := this.CliPath()
        return cli != "" ? RegExReplace(cli, "[\\/][^\\/]+$", "") : ""
    }

    static QuoteArg(value) {
        return AppUtil.QuoteArg(value)
    }

    static EnsureReady(installDependencies := true) {
        if (this.readyCache = true)
            return true
        if (this.readyCache = false && this.ensureAttempted)
            return false

        python := SageSetup.FindPython()
        cli := this.CliPath()
        if (python = "" || cli = "") {
            this.readyCache := false
            return false
        }

        if this.RunReadyCheck(python, cli) {
            this.readyCache := true
            return true
        }

        if (installDependencies && !this.ensureAttempted) {
            this.ensureAttempted := true
            this.InstallDeps(python)
            if this.RunReadyCheck(python, cli) {
                this.readyCache := true
                return true
            }
        }

        this.readyCache := false
        return false
    }

    static InstallDeps(python := "") {
        if (python = "")
            python := SageSetup.FindPython()
        if (python = "")
            return false

        tempDir := AppPaths.UserDataDir() "\morph-temp"
        DirCreate(tempDir)
        outPath := tempDir "\pip-morph.out"
        errPath := tempDir "\pip-morph.err"
        command := python " -m pip install --upgrade pymorphy3 pymorphy3-dicts-ru"
        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, tempDir, outPath, errPath, 180000)
            return exitCode = 0
        } catch {
            return false
        }
    }

    static RunReadyCheck(python, cli) {
        tempDir := AppPaths.UserDataDir() "\morph-temp"
        DirCreate(tempDir)
        outPath := tempDir "\ready.out"
        errPath := tempDir "\ready.err"
        command := python " " this.QuoteArg(cli) " ready"
        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, this.LibDir(), outPath, errPath, 30000)
            if (exitCode != 0 || !FileExist(outPath))
                return false
            text := Trim(FileRead(outPath, "UTF-8"))
            return InStr(text, '"ok": true') > 0 || InStr(text, '"ok":true') > 0
        } catch {
            return false
        }
    }

    static ProposeWordForms(find, replacement) {
        find := Trim(find)
        replacement := Trim(replacement)
        if (find = "" || replacement = "")
            return []

        if !this.EnsureReady()
            return []

        python := SageSetup.FindPython()
        cli := this.CliPath()
        if (python = "" || cli = "")
            return []

        tempDir := AppPaths.UserDataDir() "\morph-temp"
        DirCreate(tempDir)
        outPath := tempDir "\propose.out"
        errPath := tempDir "\propose.err"
        command := python " " this.QuoteArg(cli) " propose " this.QuoteArg(find) " " this.QuoteArg(replacement)
        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, this.LibDir(), outPath, errPath, 30000)
        } catch {
            return []
        }
        if (exitCode != 0 || !FileExist(outPath))
            return []

        return this.ParseProposePairs(FileRead(outPath, "UTF-8"))
    }

    static ProposeSimilarWords(findTerms, documentPath, limit := 5) {
        if !IsObject(findTerms) || findTerms.Length = 0 || documentPath = "" || !FileExist(documentPath)
            return []

        python := SageSetup.FindPython()
        cli := this.CliPath()
        if (python = "" || cli = "")
            return []

        findBlob := ""
        for findTerm in findTerms {
            findTerm := Trim(findTerm)
            if (findTerm = "")
                continue
            findBlob .= (findBlob = "" ? "" : "||") findTerm
        }
        if (findBlob = "")
            return []

        tempDir := AppPaths.UserDataDir() "\morph-temp"
        DirCreate(tempDir)
        outPath := tempDir "\similar.out"
        errPath := tempDir "\similar.err"
        command := python " " this.QuoteArg(cli) " similar " this.QuoteArg(findBlob)
            . " " this.QuoteArg(documentPath) " " Max(1, Min(Integer(limit), 10))
        try {
            exitCode := HiddenProcess.RunWithOutputWait(command, this.LibDir(), outPath, errPath, 30000)
        } catch {
            return []
        }
        if (exitCode != 0 || !FileExist(outPath))
            return []

        return this.ParseSimilarCandidates(FileRead(outPath, "UTF-8"))
    }

    static ParseProposePairs(jsonText) {
        pairs := []
        seen := Map()
        pos := 1
        while RegExMatch(jsonText, '"find"\s*:\s*"((?:\\.|[^"\\])*)"\s*,\s*"replacement"\s*:\s*"((?:\\.|[^"\\])*)"', &match, pos) {
            findForm := this.JsonUnescape(match[1])
            replaceForm := this.JsonUnescape(match[2])
            key := StrLower(StrReplace(findForm, "ё", "е"))
            if (findForm != "" && !seen.Has(key)) {
                seen[key] := true
                pairs.Push({
                    find: findForm,
                    replacement: replaceForm,
                    label: findForm " → " replaceForm
                })
            }
            pos := match.Pos + match.Len
        }
        return pairs
    }

    static ParseSimilarCandidates(jsonText) {
        candidates := []
        pos := 1
        while RegExMatch(jsonText,
            '"word"\s*:\s*"((?:\\.|[^"\\])*)"\s*,\s*"count"\s*:\s*(\d+)\s*,\s*"score"\s*:\s*([0-9.]+)',
            &match, pos) {
            word := Trim(this.JsonUnescape(match[1]))
            count := Integer(match[2])
            score := match[3] + 0
            if (word != "" && count > 0)
                candidates.Push({ word: word, count: count, score: score })
            pos := match.Pos + match.Len
        }
        return candidates
    }

    static JsonUnescape(value) {
        value := StrReplace(value, '\\"', '"')
        value := StrReplace(value, '\\n', "`n")
        value := StrReplace(value, '\\r', "`r")
        value := StrReplace(value, '\\t', "`t")
        value := StrReplace(value, '\\\\', '\')
        return value
    }

    static PairsToJson(pairs) {
        json := "["
        for index, pair in pairs {
            if (index > 1)
                json .= ","
            json .= '{"find":"' AppUtil.JsonEscape(pair.find)
                . '","replacement":"' AppUtil.JsonEscape(pair.replacement)
                . '","label":"' AppUtil.JsonEscape(pair.HasOwnProp("label") ? pair.label : pair.find " → " pair.replacement)
                . '"'
            if pair.HasOwnProp("sourceTerm")
                json .= ',"sourceTerm":"' AppUtil.JsonEscape(pair.sourceTerm) '"'
            json .= '}'
        }
        return json "]"
    }

    static SimilarCandidatesToJson(candidates) {
        json := "["
        for index, candidate in candidates {
            if (index > 1)
                json .= ","
            json .= '{"word":"' AppUtil.JsonEscape(candidate.word)
                . '","count":' Integer(candidate.count)
                . ',"score":' candidate.score "}"
        }
        return json "]"
    }
}
