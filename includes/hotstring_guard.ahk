class HotstringGuard {
    static initialized := false
    ; Leftover from the old AHK post-undo Space claim; cleared on init so a stale
    ; marker cannot affect anything if an older build wrote it.
    static postUndoHotstringSignalFile := "post-undo-hotstring.txt"

    static Init() {
        if this.initialized
            return

        this.initialized := true
        this.ClearPostUndoSignal()
    }

    static SyncForActiveWindow(*) {
    }

    static Shutdown(*) {
    }

    static Reset(*) {
        this.ClearPostUndoSignal()
        HotstringRuntime.NotifyCatalogChanged()
    }

    static LoadAbbreviations() {
        ; Hotstring expansion lives in the VS Code extension. Catalog reload hooks
        ; still call this so AHK editor/settings paths keep a stable API.
    }

    static ClearPostUndoSignal() {
        try FileDelete(AppPaths.UserDataFile(this.postUndoHotstringSignalFile))
    }
}
