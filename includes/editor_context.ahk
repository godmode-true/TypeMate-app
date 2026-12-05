class EditorContext {
    ; TypeMate typing hotkeys target VS Code only. Cursor is intentionally excluded
    ; so its process does not arm transcript hotkeys or IPC while the user is in Cursor.
    static processNames := ["Code.exe"]

    static IsTypingTargetActive() {
        return this.IsEditorForeground()
    }

    static IsEditorForeground(hwnd := 0) {
        if !hwnd
            hwnd := DllCall("GetForegroundWindow", "Ptr")
        if !hwnd
            return false

        try processName := WinGetProcessName("ahk_id " hwnd)
        catch
            return false

        processKey := StrLower(processName)
        for name in this.processNames {
            if (processKey = StrLower(name))
                return true
        }
        return false
    }

}
