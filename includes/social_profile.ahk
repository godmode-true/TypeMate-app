; A TXT carries the readable annotation, not the URL. The separate Word export
; process can recover a platform only for the same name and account on this PC.
class SocialProfile {
    static handle := "(?=[a-zA-Z0-9_.]{1,30}(?:\]|\)|$))[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*"
    static sites := Map("instagram", "https://www.instagram.com/", "youtube", "https://www.youtube.com/@",
        "tiktok", "https://www.tiktok.com/@", "x", "https://x.com/", "telegram", "https://t.me/", "vk", "https://vk.com/")

    static Annotate(text) {
        return RegExReplace(text, "(?<!\S)\((@" this.handle ")\)(?![\p{L}\d_])", "[$1]")
    }

    static IndexPath() {
        return AppPaths.LocalAppDataDir() "\TypeMate\profile-sites.txt"
    }

    static Key(text) {
        text := StrLower(RegExReplace(Trim(text), "\h+", " "))
        digest := Buffer(32)
        size := digest.Size
        if !DllCall("Crypt32\CryptHashCertificate2", "WStr", "SHA256", "UInt", 0, "Ptr", 0,
            "Str", text, "UInt", StrLen(text) * 2, "Ptr", digest, "UInt*", &size)
            throw OSError()
        key := ""
        loop size
            key .= Format("{:02x}", NumGet(digest, A_Index - 1, "UChar"))
        return key
    }

    static ReadIndex() {
        sites := Map()
        path := this.IndexPath()
        if FileExist(path) {
            loop parse FileRead(path, "UTF-8"), Chr(10), Chr(13) {
                if RegExMatch(A_LoopField, "^([0-9a-f]{64})=([a-z]+)$", &row)
                    sites[row[1]] := row[2]
            }
        }
        return sites
    }

    static Remember(text, site) {
        if !(this.sites.Has(site) || site = "conflict") || !RegExMatch(text, "^.+ \[@" this.handle "\]$")
            return
        sites := this.ReadIndex()
        key := this.Key(text)
        if sites.Has(key) && sites[key] != site
            site := "conflict"
        data := key "=" site Chr(10)
        count := 1
        for previous, network in sites {
            if previous = key
                continue
            data .= previous "=" network Chr(10)
            if ++count >= 512
                break
        }
        if !AppUtil.WriteTextAtomic(this.IndexPath(), data, "UTF-8-RAW", 1)
            throw Error("Не удалось сохранить площадку профиля для Word.")
    }

    static Address(prefix, handle, sites) {
        if !RegExMatch(handle, "^" this.handle "$")
            return ""
        site := ""
        static aliases := Map("инстаграм", "instagram", "телеграм", "telegram", "ютуб", "youtube",
            "тикток", "tiktok", "вк", "vk", "twitter", "x", "твиттер", "x")
        if RegExMatch(prefix, "(?:^|[\s(])(\p{L}+)\h*:?\h+$", &label) {
            name := StrLower(label[1])
            site := aliases.Get(name, this.sites.Has(name) ? name : "")
        }
        ; Try whole name suffixes only, within Google's ten-word answer limit.
        if sites.Count {
            name := RegExReplace(prefix, "\h+$")
            suffix := " [@" handle "]"
            loop 10 {
                if !RegExMatch(name, "([^\s:,\[\]()]+)$", &part)
                    break
                suffix := part[1] suffix
                cached := sites.Get(this.Key(suffix), "")
                if cached != "" {
                    if site != "" && site != cached
                        return ""
                    site := cached
                }
                suffix := " " suffix
                name := RTrim(SubStr(name, 1, part.Pos(0) - 1))
            }
        }
        if !this.sites.Has(site)
            return ""
        if (site = "x" && !RegExMatch(handle, "^[a-zA-Z0-9_]{1,15}$"))
            || (site = "telegram" && InStr(handle, "."))
            return ""
        return this.sites[site] handle (site = "instagram" ? "/" : "")
    }
}
