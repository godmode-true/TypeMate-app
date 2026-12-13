    ; Keep this pass common to newly recognized and reprocessed subtitles.
    static NormalizeTranscriptNumbers(text) {
        if RegExMatch(text, "i)(?<!\p{L})(?:век|столети)")
            text := this.NormalizeTranscriptCenturies(text)
        if !RegExMatch(text, "\d")
            return text

        ; Calendar quarters only. A numbered city block is not a reporting period.
        if InStr(text, "квартал") {
            for index, numeral in ["I", "II", "III", "IV"]
                text := RegExReplace(text, "i)(?<![\p{L}\p{N}_/‐‑-])(?<!\d[.,:])" index
                    . "(?:[-‐‑](?:й|го|м|му|ый|ой|ом))?(?=\h+квартал(?:а|е|у|ом)?\h+(?:[12]\d{3}(?!\d)|(?:этого|прошлого|следующего|текущего)\h+года(?!\p{L})))", numeral)
        }
        start := "i)(?<![\p{L}\p{N}_/№#‐‑-])(?<!\d[.,:])"
        end := "(?![\p{L}\p{N}_‐‑-])"
        if InStr(text, "лети")
            text := RegExReplace(text, start "([1-9]\d{0,2})(?:[-‐‑](?:ти|ух|[её]х|х)[-‐‑]?\h*|\h+)(лети(?:е|я|ю|ем|и|й|ям|ями|ях))" end, "$1-$2")
        if !RegExMatch(text, "\d[-‐‑]")
            return text

        ; Keep the ending in «в 2008-м» and in «5-го числа» when the date head is absent.
        text := RegExReplace(text, start "([12]\d{3})[-‐‑](?:й|ый|ой|го|ого|му|ому|м|ом|ым)(?=\h+год(?:а|у|ом)?" end ")", "$1")
        month := "января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря"
        text := RegExReplace(text, start "(0?[1-9]|[12]\d|3[01])[-‐‑](?:го|ого|е|ое|му|ому)(?=\h+(?:" month ")" end ")", "$1")
        decade := "((?:[12]\d{2}|[1-9])0)"
        text := RegExReplace(text, start decade "[-‐‑]ы?х(?=\h+год(?:ах|ов)" end ")", "$1-х")
        text := RegExReplace(text, start decade "[-‐‑]ы?е(?=\h+годы" end ")", "$1-е")
        text := RegExReplace(text, start decade "(?:[-‐‑]ы?[ех])?\h*[-–—]\h*" decade "(?=-[ех]\h+год(?:ах|ов|ы)" end ")", "$1–$2")

        ; Cardinal quantities and compound adjectives, not ordinal decades or grades.
        count := "([1-9]\d{0,2})[-‐‑](?:ти|ух|[её]х|х)"
        text := RegExReplace(text, start count "(?=\h+(?:лет|дней|недель|месяцев|часов|минут|секунд|процентов|человек|рублей|килограммов|метров)" end ")", "$1")
        return RegExReplace(text, start count "[-‐‑]?\h*((?:летн|градусн|процентн|минутн|часов|дневн|месячн|километров|метров)"
            . "(?:ий|яя|ее|ие|его|ему|им|их|ем|ей|юю|ими|ый|ой|ая|ое|ые|ого|ому|ым|ых|ом|ую|ыми))" end, "$1-$2")
    }

    static TranscriptPeriodNumeral(value) {
        static tens := ["", "X", "XX", "XXX", "XL", "L", "LX", "LXX", "LXXX", "XC"]
        static units := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX"]
        static ordinal := Map("перв",1, "втор",2, "трет",3, "четверт",4, "пят",5, "шест",6, "седьм",7, "восьм",8, "девят",9,
            "десят",10, "одиннадцат",11, "двенадцат",12, "тринадцат",13, "четырнадцат",14, "пятнадцат",15,
            "шестнадцат",16, "семнадцат",17, "восемнадцат",18, "девятнадцат",19, "двадцат",20, "тридцат",30)
        if RegExMatch(value, "^[IVXLCХІ]+$") {
            value := StrReplace(StrReplace(value, "Х", "X"), "І", "I")
            return RegExMatch(value, "^(?:XC|XL|L?X{0,3})(?:IX|IV|V?I{0,3})$") ? value : ""
        }
        if IsInteger(value)
            number := Integer(value)
        else {
            stem := StrReplace(StrLower(value), "ё", "е")
            compound := InStr(stem, "двадцать ") = 1
            stem := RegExReplace(stem, "^двадцать\h+", "")
            stem := RegExReplace(stem, "(?:ый|ой|ий|ого|ьего|ому|ьему|ым|ьим|ом|ьем|ое|ье)$", "")
            if !ordinal.Has(stem) || (compound && ordinal[stem] >= 10)
                return ""
            number := (compound ? 20 : 0) + ordinal[stem]
        }
        return tens[number // 10 + 1] units[Mod(number, 10) + 1]
    }

    static NormalizeTranscriptCenturies(text) {
        ; Match the complete range before converting either endpoint. Arabic «2 века»
        ; can be a duration, unlike «2-го века» or «во втором веке».
        token := "([1-9]\d?|[IVXLCХІ]+|(?i:(?:двадцать\h+)?[а-яё]+))"
        ending := "([-‐‑](?i:й|го|м|му|ый|ой|ого|ому|ом|ым|е|ое|х|ые|ых))?"
        connector := "(\h*[-‐‑–—]\h*|\h+(?:и|по)\h+|\h+[–—]\h+начал[ае]\h+)"
        pattern := "(?<![\p{L}\p{N}_/№#‐‑–—-])(?<!\d[.,:])" token ending
            . "(?:" connector token ending ")?(?=\h+((?i:век(?:а|е|у|ом|ах|ов)?|столети(?:е|я|ю|ем|ях|й)))(?![\p{L}\p{N}_‐‑-]))"
        offset := 1
        while RegExMatch(text, pattern, &m, offset) {
            ; In «поэт — 19 века» the dash may be a pause, not a range.
            first := this.TranscriptPeriodNumeral(m[1])
            if (first = "") {
                offset := m.Pos + m.Len(1)
                continue
            }
            offset := m.Pos + m.Len
            range := m[3] != ""
            head := StrLower(m[6])
            if (!range && RegExMatch(head, "(?:ах|ях|ов|ий)$"))
                continue
            before := RTrim(SubStr(text, 1, m.Pos - 1))
            if RegExMatch(before, "i)(?<!\p{L})(?:через|спустя|прошло|прош[её]л|прошли|целых|почти|более|менее|сорок|тридцать|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто)$")
                || RegExMatch(before, "[\d/№#]$|[0-9]\h*[–—-]$")
                continue
            if (head = "век" || head = "столетие") && (RegExMatch(before, "i)(?<!\p{L})(не|уже|вот)$") && !IsInteger(m[1])
                || RegExMatch(SubStr(text, offset), "i)^\h+\p{L}+\h+(подряд|кряду|назад)(?!\p{L})"))
                continue
            if (IsInteger(m[1]) && m[2] = "" && m[5] = ""
                && ((m[1] <= 4 && (head = "века" || head = "столетия")) || head = "веков" || head = "столетий"
                    || (m[1] = 1 && (head = "век" || head = "столетие")))
                && !RegExMatch(before, "i)(?<!\p{L})(?:начал[аое]|конц[ае]|конец|середин[ае]|половин[ае]|рубеж[ае]?)$"))
                continue
            last := range ? this.TranscriptPeriodNumeral(m[4]) : ""
            if (range && last = "")
                continue
            separator := RegExMatch(m[3], "\p{L}") ? m[3] : "–"
            replacement := first (range ? separator last : "")
            text := SubStr(text, 1, m.Pos - 1) replacement SubStr(text, offset)
            offset := m.Pos + StrLen(replacement)
        }
        return text
    }
