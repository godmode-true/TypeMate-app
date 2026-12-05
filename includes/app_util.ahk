class AppUtil {
    static mediaExtensionsRegex := "i)^(aac|aif|aiff|avi|flac|m2t|m2ts|m4a|m4v|mkv|mov|mp3|mp4|mpeg|mpg|mts|oga|ogg|opus|wav|webm|wma)$"
    static mediaFileFilterText := "Медиа (*.aac; *.aif; *.aiff; *.avi; *.flac; *.m2t; *.m2ts; *.m4a; *.m4v; *.mkv; *.mov; *.mp3; *.mp4; *.mpeg; *.mpg; *.mts; *.oga; *.ogg; *.opus; *.wav; *.webm; *.wma)"

    static MediaExtensionsPattern() {
        return this.mediaExtensionsRegex
    }

    static MediaFileFilter() {
        return this.mediaFileFilterText
    }

    static ImageDataUri(path, mimeType) {
        try data := FileRead(path, "RAW")
        catch
            return ""
        if (!data.Size)
            return ""

        flags := 0x40000001 ; CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF
        chars := 0
        if !DllCall("Crypt32\CryptBinaryToStringW", "Ptr", data.Ptr, "UInt", data.Size, "UInt", flags, "Ptr", 0, "UInt*", &chars, "Int")
            return ""

        output := Buffer(chars * 2, 0)
        if !DllCall("Crypt32\CryptBinaryToStringW", "Ptr", data.Ptr, "UInt", data.Size, "UInt", flags, "Ptr", output.Ptr, "UInt*", &chars, "Int")
            return ""
        return "data:" mimeType ";base64," StrGet(output, chars, "UTF-16")
    }

    static TelegramExtraExtensions() {
        return ["3gp", "amr", "caf", "flv", "m4b", "mka", "mxf", "ts", "wavpack", "wmv", "wv"]
    }

    static IsTelegramMediaExtension(ext) {
        if this.IsMediaExtension(ext)
            return true
        for extra in this.TelegramExtraExtensions() {
            if (ext = extra)
                return true
        }
        return false
    }

    static TelegramMediaFileFilter() {
        filter := RTrim(this.MediaFileFilter(), ")")
        for ext in this.TelegramExtraExtensions()
            filter .= "; *." ext
        return filter ")"
    }

    static IsMediaExtension(ext) {
        return ext != "" && RegExMatch(ext, this.mediaExtensionsRegex)
    }

    static AudioExtensionsPattern() {
        return "i)^(aac|aif|aiff|flac|m4a|mp3|oga|ogg|opus|wav|wma)$"
    }

    static VideoExtensionsPattern() {
        return "i)^(avi|m2t|m2ts|m4v|mkv|mov|mp4|mpeg|mpg|mts|webm)$"
    }

    static PlaybackConversionVideoExtensionsPattern() {
        return "i)^(m2t|m2ts|mts)$"
    }

    static AudioFileFilter() {
        return "Аудио (*.aac; *.aif; *.aiff; *.flac; *.m4a; *.mp3; *.oga; *.ogg; *.opus; *.wav; *.wma)"
    }

    static VideoFileFilter() {
        return "Видео (*.avi; *.m2t; *.m2ts; *.m4v; *.mkv; *.mov; *.mp4; *.mpeg; *.mpg; *.mts; *.webm)"
    }

    static IsAudioFile(path) {
        SplitPath(path, , , &ext)
        return ext != "" && RegExMatch(ext, this.AudioExtensionsPattern())
    }

    static IsVideoFile(path) {
        SplitPath(path, , , &ext)
        return ext != "" && RegExMatch(ext, this.VideoExtensionsPattern())
    }

    static IsPlaybackConversionVideoFile(path) {
        SplitPath(path, , , &ext)
        return ext != "" && RegExMatch(ext, this.PlaybackConversionVideoExtensionsPattern())
    }

    static IsMediaFile(path) {
        SplitPath(path, , , &ext)
        return this.IsMediaExtension(ext)
    }

    static PipelineMediaSuffixes() {
        return ["-vlc-video", "-vlc-light", "-speech-clean", "_enhanced"]
    }

    static IsPipelineGeneratedMediaFile(path) {
        SplitPath(path, , , , &nameNoExt)
        if (nameNoExt = "")
            return false

        key := StrLower(nameNoExt)
        for suffix in this.PipelineMediaSuffixes() {
            if (StrLen(key) >= StrLen(suffix)
                && SubStr(key, StrLen(key) - StrLen(suffix) + 1) = suffix)
                return true
        }

        return false
    }

    static IsWatchableMediaFile(path) {
        return this.IsMediaFile(path) && !this.IsPipelineGeneratedMediaFile(path)
    }

    static WriteTextAtomic(path, text, encoding := "UTF-8", retries := 6, durable := false) {
        SplitPath(path, , &dir)
        if (dir != "")
            DirCreate(dir)

        retries := Max(1, retries)
        Loop retries {
            temp := path ".tmp." ProcessExist() "." A_TickCount "." A_Index
            try FileDelete(temp)
            try {
                FileAppend(text, temp, encoding)
                if durable {
                    if !this.CommitDurableFile(temp, path)
                        throw OSError()
                } else {
                    FileMove(temp, path, true)
                }
                return true
            } catch {
                try FileDelete(temp)
                Sleep(Min(300, 20 * A_Index))
            }
        }

        return false
    }

    static CommitDurableFile(tempPath, path, replaceExisting := true) {
        file := FileOpen(tempPath, "rw")
        try flushed := DllCall("FlushFileBuffers", "Ptr", file.Handle, "Int")
        finally file.Close()
        flags := replaceExisting ? 0x9 : 0x8
        return flushed && DllCall("MoveFileExW", "Str", tempPath, "Str", path, "UInt", flags, "Int")
    }

    static QuoteArg(value) {
        ; Win32 CreateProcess escaping: double embedded quotes, wrap in quotes.
        ; Idempotent: FindPython() already returns a quoted exe; wrapping again
        ; yields ""C:\...\python.exe"" and CreateProcessW fails with error 87.
        value := String(value)
        if (StrLen(value) >= 2 && SubStr(value, 1, 1) = '"' && SubStr(value, -1) = '"')
            return value
        return '"' StrReplace(value, '"', '""') '"'
    }

    static CompanionTextPath(mediaPath, directory := "") {
        if (mediaPath = "")
            return ""
        SplitPath(mediaPath, , &parent, , &baseName)
        baseName := RegExReplace(baseName, "i)(?:_enhanced|_enchanced)+$")
        if (baseName = "")
            baseName := "Расшифровка"
        targetDir := directory != "" ? directory : parent
        return (targetDir = "" ? "" : targetDir "\") baseName ".txt"
    }

    static EnsureTextFile(path, initialText := "") {
        ; CREATE_NEW preserves existing text, including concurrent opens.
        access := initialText = "" ? 0x40000000 : 0x40010000 ; GENERIC_WRITE | DELETE on failed initialization
        handle := DllCall("CreateFileW", "Str", path, "UInt", access, "UInt", 0,
            "Ptr", 0, "UInt", 1, "UInt", 0x80, "Ptr", 0, "Ptr")
        if (handle = -1) {
            errorCode := A_LastError
            attributes := FileExist(path)
            return (errorCode = 80 || errorCode = 183) && attributes != "" && !InStr(attributes, "D")
        }
        try {
            if (initialText = "")
                return true
            data := Buffer(StrPut(initialText, "UTF-8"))
            StrPut(initialText, data, "UTF-8")
            length := data.Size - 1
            if DllCall("WriteFile", "Ptr", handle, "Ptr", data, "UInt", length, "UInt*", &written := 0, "Ptr", 0)
                && written = length
                return true
            DllCall("SetFileInformationByHandle", "Ptr", handle, "Int", 4, "UChar*", 1, "UInt", 1)
            return false
        } finally DllCall("CloseHandle", "Ptr", handle)
    }

    static EscapePowerShellSingleQuoted(value) {
        return StrReplace(value, "'", "''")
    }

    static PathKey(path) {
        value := Trim(path)
        if (value = "")
            return ""

        value := StrReplace(value, "/", "\")
        return StrLower(RTrim(value, "\"))
    }

    static FileName(path) {
        if (path = "")
            return ""

        SplitPath(path, &fileName)
        return fileName
    }

    static NormalizePath(path) {
        return StrLower(StrReplace(path, "/", "\"))
    }

    static FindOnPath(fileName) {
        for rawDir in StrSplit(EnvGet("PATH"), ";") {
            dir := Trim(rawDir)
            if (dir = "")
                continue
            if (SubStr(dir, 1, 1) = Chr(34) && SubStr(dir, StrLen(dir), 1) = Chr(34))
                dir := SubStr(dir, 2, StrLen(dir) - 2)

            path := RTrim(dir, "\") "\" fileName
            if FileExist(path)
                return path
        }

        return ""
    }

    static JoinText(values, separator := ", ") {
        text := ""
        for value in values
            text .= (text = "" ? "" : separator) value
        return text
    }

    static RegexEscape(value) {
        return RegExReplace(value, "([\\\^\$\.\|\?\*\+\(\)\[\]\{\}])", "\$1")
    }

    static JsonEscape(value) {
        value := StrReplace(value, "\", "\\")
        value := StrReplace(value, '"', '\"')
        value := StrReplace(value, "`b", "\b")
        value := StrReplace(value, "`f", "\f")
        value := StrReplace(value, "`t", "\t")
        value := StrReplace(value, "`r", "\r")
        value := StrReplace(value, "`n", "\n")
        return value
    }

    static JsonUnescape(value) {
        value := StrReplace(value, '\"', '"')
        value := StrReplace(value, "\\", "\")
        value := StrReplace(value, "\/", "/")
        value := StrReplace(value, "\b", "`b")
        value := StrReplace(value, "\f", "`f")
        value := StrReplace(value, "\n", "`n")
        value := StrReplace(value, "\r", "`r")
        value := StrReplace(value, "\t", "`t")
        return value
    }

    static IsWindowHandle(hwnd) {
        try return hwnd && DllCall("IsWindow", "Ptr", hwnd, "Int")
        return false
    }

    static SafeWinExist(hwndOrTitle) {
        if (hwndOrTitle = "" || hwndOrTitle = 0)
            return 0

        if hwndOrTitle is Integer
            return this.IsWindowHandle(hwndOrTitle) ? hwndOrTitle : 0

        try return WinExist(hwndOrTitle)
        return 0
    }

    static SafeWinGetPID(hwnd) {
        if !this.IsWindowHandle(hwnd)
            return 0

        try return WinGetPID("ahk_id " hwnd)
        return 0
    }

    static SafeWinGetClass(hwnd) {
        if !this.IsWindowHandle(hwnd)
            return ""

        try return WinGetClass("ahk_id " hwnd)
        return ""
    }

    static SafeWinGetMinMax(hwnd) {
        if !this.IsWindowHandle(hwnd)
            return 0

        try return WinGetMinMax("ahk_id " hwnd)
        return 0
    }

    static ObjectField(object, propertyName, defaultValue := "") {
        if !IsObject(object)
            return defaultValue

        try {
            if object.HasOwnProp(propertyName)
                return object.%propertyName%
        }

        return defaultValue
    }
}
