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

    static Reset(*) {
        this.ClearPostUndoSignal()
        HotstringRuntime.NotifyCatalogChanged()
    }

    static ClearPostUndoSignal() {
        try FileDelete(AppPaths.UserDataFile(this.postUndoHotstringSignalFile))
    }
}
