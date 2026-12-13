; Keep the native button for accessibility, keyboard dispatch and high contrast.
; Only the fill and label of ordinary action buttons need custom paint.
class NotificationSurface {
    static StyleAction(control) {
        contrast := Buffer(8 + A_PtrSize, 0)
        NumPut("UInt", contrast.Size, contrast)
        if !DllCall("SystemParametersInfoW", "UInt", 0x42, "UInt", contrast.Size, "Ptr", contrast, "UInt", 0)
            || (NumGet(contrast, 4, "UInt") & 1)
            return false

        static handler := ObjBindMethod(NotificationSurface, "Draw")
        static registered := false
        if !registered {
            OnMessage(0x2B, handler) ; WM_DRAWITEM
            registered := true
        }
        control.toastHover := false
        ; AHK normalizes BS_OWNERDRAW during AddButton.
        style := (WinGetStyle(control.Hwnd) & ~15) | 0xB
        return !!DllCall("SetWindowLongW", "Ptr", control.Hwnd, "Int", -16, "UInt", style)
    }

    static Draw(id, item, *) {
        if !item || !id || NumGet(item, "UInt") != 4 ; ODT_BUTTON
            return
        base := A_PtrSize = 8 ? 24 : 20
        control := GuiCtrlFromHwnd(NumGet(item, base, "Ptr"))
        if !control || !control.HasOwnProp("toastHover")
            return
        dc := NumGet(item, base + A_PtrSize, "Ptr")
        rect := item + base + 2 * A_PtrSize
        state := NumGet(item, 16, "UInt")
        saved := DllCall("SaveDC", "Ptr", dc)
        try {
            ; COLORREF is BGR. Paint the entire clipped region with an opaque fill.
            fill := (state & 0x05) ? 0xADD598 : control.toastHover ? 0xE1FFCF : 0xCAF1B0
            DllCall("SetDCBrushColor", "Ptr", dc, "UInt", fill)
            DllCall("FillRect", "Ptr", dc, "Ptr", rect, "Ptr", DllCall("GetStockObject", "Int", 18, "Ptr"))
            font := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
            DllCall("SelectObject", "Ptr", dc, "Ptr", font)
            DllCall("SetTextColor", "Ptr", dc, "UInt", 0x1C290B)
            DllCall("SetBkMode", "Ptr", dc, "Int", 1)
            DllCall("DrawTextW", "Ptr", dc, "Str", control.Text, "Int", -1, "Ptr", rect, "UInt", 0x825)
            if (state & 0x10) && !(state & 0x200)
                DllCall("DrawFocusRect", "Ptr", dc, "Ptr", rect)
        } finally {
            DllCall("RestoreDC", "Ptr", dc, "Int", saved)
        }
        return 1
    }
}
