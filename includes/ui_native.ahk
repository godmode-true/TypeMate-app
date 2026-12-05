; Native Win32 GUI colors aligned with UiWebView design tokens.
class UiNative {
    static Bg := "111318"
    static SurfaceModal := "151922"
    static Panel := "181B22"
    static Panel2 := "20242D"
    static Text := "EEF2F7"
    static Muted := "9AA4B2"
    static Accent := "72E06A"
    static Line := "2A303A"
    static LineStrong := "303844"
    static Danger := "FF6B6B"
    static Warning := "FFD166"
    static Info := "8DC7FF"
    static DialogPadding := 20

    static KindColor(kind) {
        switch StrLower(kind) {
            case "success":
                return this.Accent
            case "error":
                return this.Danger
            case "warning":
                return this.Warning
            default:
                return this.Info
        }
    }

    static SingleLineWidth(control) {
        hwnd := control.Hwnd
        dc := DllCall("GetDC", "Ptr", hwnd, "Ptr")
        if !dc
            return 0
        font := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
        previousFont := font ? DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr") : 0
        try {
            size := Buffer(8, 0)
            text := control.Text
            if DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", text, "Int", StrLen(text), "Ptr", size)
                return NumGet(size, 0, "Int")
            return 0
        } finally {
            if previousFont
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previousFont)
            DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", dc)
        }
    }
}
