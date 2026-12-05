class HiddenProcess {
    static Run(command, workingDir := "", &pid := 0) {
        return this.Create(command, workingDir, false, &pid)
    }

    static RunWait(command, workingDir := "", timeoutMs := 0) {
        pid := 0
        return this.Create(command, workingDir, true, &pid, "", "", timeoutMs)
    }

    static RunWithOutput(command, workingDir, stdoutPath, stderrPath, &pid := 0) {
        return this.Create(command, workingDir, false, &pid, stdoutPath, stderrPath)
    }

    static RunWithOutputWait(command, workingDir, stdoutPath, stderrPath, timeoutMs := 0) {
        pid := 0
        return this.Create(command, workingDir, true, &pid, stdoutPath, stderrPath, timeoutMs)
    }

    static Create(command, workingDir, waitForExit, &pid, stdoutPath := "", stderrPath := "", timeoutMs := 0) {
        command := Trim(command)
        if (command = "")
            throw Error("Empty process command.")

        pid := 0
        redirectOutput := stdoutPath != "" || stderrPath != ""
        hStdOut := 0
        hStdErr := 0
        activeHwnd := WinExist("A")
        commandBuffer := Buffer((StrLen(command) + 1) * 2, 0)
        StrPut(command, commandBuffer, "UTF-16")

        if redirectOutput {
            try {
                hStdOut := this.CreateOutputFile(stdoutPath)
                hStdErr := stderrPath != stdoutPath ? this.CreateOutputFile(stderrPath) : hStdOut
            } catch as err {
                this.CloseHandleIfOpen(hStdOut)
                if (hStdErr != hStdOut)
                    this.CloseHandleIfOpen(hStdErr)
                throw err
            }
        }

        startupInfo := this.StartupInfo(hStdOut, hStdErr)
        processInfo := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        creationFlags := 0x08000000 ; CREATE_NO_WINDOW
        if redirectOutput
            creationFlags |= 0x00000008 ; DETACHED_PROCESS

        success := DllCall(
            "CreateProcessW",
            "Ptr", 0,
            "Ptr", commandBuffer.Ptr,
            "Ptr", 0,
            "Ptr", 0,
            "Int", redirectOutput ? 1 : 0,
            "UInt", creationFlags,
            "Ptr", 0,
            "Ptr", workingDir != "" ? StrPtr(workingDir) : 0,
            "Ptr", startupInfo.Ptr,
            "Ptr", processInfo.Ptr,
            "Int"
        )

        if !success {
            this.CloseHandleIfOpen(hStdOut)
            if (hStdErr != hStdOut)
                this.CloseHandleIfOpen(hStdErr)
            throw OSError(A_LastError, "CreateProcessW")
        }

        hProcess := NumGet(processInfo, 0, "Ptr")
        hThread := NumGet(processInfo, A_PtrSize, "Ptr")
        pidOffset := A_PtrSize = 8 ? 16 : 8
        pid := NumGet(processInfo, pidOffset, "UInt")
        this.SetBelowNormalPriority(hProcess, pid)

        try DllCall("CloseHandle", "Ptr", hThread)
        this.CloseHandleIfOpen(hStdOut)
        if (hStdErr != hStdOut)
            this.CloseHandleIfOpen(hStdErr)
        this.ScheduleFocusRestore(activeHwnd, pid)

        if waitForExit {
            ; Slice the wait so AHK can still service hotkeys/timers while Sage/ffmpeg/etc run.
            ; A single infinite WaitForSingleObject freezes every TypeMate hotkey for the whole job.
            deadlineTick := timeoutMs > 0 ? A_TickCount + timeoutMs : 0
            loop {
                waitResult := DllCall("WaitForSingleObject", "Ptr", hProcess, "UInt", 50, "UInt")
                if (waitResult != 258) ; WAIT_TIMEOUT
                    break
                if (deadlineTick && A_TickCount >= deadlineTick) {
                    try DllCall("TerminateProcess", "Ptr", hProcess, "UInt", 1)
                    DllCall("CloseHandle", "Ptr", hProcess)
                    throw Error("Process timed out after " timeoutMs " ms: " command)
                }
                Sleep(10)
            }
            exitCode := 0
            DllCall("GetExitCodeProcess", "Ptr", hProcess, "UIntP", &exitCode)
            DllCall("CloseHandle", "Ptr", hProcess)
            return exitCode
        }

        DllCall("CloseHandle", "Ptr", hProcess)
        return true
    }

    static SetBelowNormalPriority(hProcess := 0, pid := 0) {
        ; BELOW_NORMAL_PRIORITY_CLASS keeps pipeline workers from starving editor typing.
        if hProcess {
            try {
                if DllCall("SetPriorityClass", "Ptr", hProcess, "UInt", 0x00004000, "Int")
                    return true
            }
        }
        if (pid > 0) {
            try {
                ProcessSetPriority("BelowNormal", pid)
                return true
            }
        }
        return false
    }

    static StartupInfo(hStdOut := 0, hStdErr := 0) {
        size := A_PtrSize = 8 ? 104 : 68
        flagsOffset := A_PtrSize = 8 ? 60 : 44
        showWindowOffset := A_PtrSize = 8 ? 64 : 48
        stdInputOffset := A_PtrSize = 8 ? 80 : 56
        stdOutputOffset := A_PtrSize = 8 ? 88 : 60
        stdErrorOffset := A_PtrSize = 8 ? 96 : 64
        startupInfo := Buffer(size, 0)
        NumPut("UInt", size, startupInfo, 0)
        flags := 0x1 ; STARTF_USESHOWWINDOW
        if hStdOut || hStdErr {
            flags |= 0x100 ; STARTF_USESTDHANDLES
            hStdIn := DllCall("GetStdHandle", "Int", -10, "Ptr")
            NumPut("Ptr", hStdIn, startupInfo, stdInputOffset)
            NumPut("Ptr", hStdOut, startupInfo, stdOutputOffset)
            NumPut("Ptr", hStdErr, startupInfo, stdErrorOffset)
        }

        NumPut("UInt", flags, startupInfo, flagsOffset)
        NumPut("UShort", 0, startupInfo, showWindowOffset) ; SW_HIDE
        return startupInfo
    }

    static CreateOutputFile(path) {
        if (path = "")
            return 0

        SplitPath(path, , &dir)
        if (dir != "")
            DirCreate(dir)

        securityAttributes := Buffer(A_PtrSize = 8 ? 24 : 12, 0)
        NumPut("UInt", securityAttributes.Size, securityAttributes, 0)
        NumPut("Ptr", 0, securityAttributes, A_PtrSize = 8 ? 8 : 4)
        NumPut("Int", 1, securityAttributes, A_PtrSize = 8 ? 16 : 8)

        hFile := DllCall(
            "CreateFileW",
            "Str", path,
            "UInt", 0x40000000, ; GENERIC_WRITE
            "UInt", 0x3, ; FILE_SHARE_READ | FILE_SHARE_WRITE
            "Ptr", securityAttributes.Ptr,
            "UInt", 2, ; CREATE_ALWAYS
            "UInt", 0x80, ; FILE_ATTRIBUTE_NORMAL
            "Ptr", 0,
            "Ptr"
        )

        if (hFile = -1)
            throw OSError(A_LastError, "CreateFileW")

        return hFile
    }

    static CloseHandleIfOpen(handle) {
        if handle && handle != -1
            try DllCall("CloseHandle", "Ptr", handle)
    }

    static ScheduleFocusRestore(activeHwnd, pid) {
        if !activeHwnd
            return

        for delay in [60, 250, 750, 1500, 3000, 6000, 10000]
            SetTimer(ObjBindMethod(this, "RestoreFocusIfStolen", activeHwnd, pid), -delay)
    }

    static RestoreFocusIfStolen(activeHwnd, pid, *) {
        if !activeHwnd || !WinExist("ahk_id " activeHwnd)
            return

        currentHwnd := WinExist("A")
        if !currentHwnd || currentHwnd = activeHwnd
            return

        try currentPid := WinGetPID("ahk_id " currentHwnd)
        catch
            return

        if (pid && currentPid = pid) || this.IsBackgroundProcess(currentHwnd)
            try WinActivate("ahk_id " activeHwnd)
    }

    static IsBackgroundProcess(hwnd) {
        try processName := StrLower(WinGetProcessName("ahk_id " hwnd))
        catch
            return false

        switch processName {
            case "cmd.exe", "conhost.exe", "openconsole.exe", "powershell.exe", "pwsh.exe", "wt.exe", "windowsterminal.exe", "winget.exe", "vibe.exe", "sona.exe", "ffmpeg.exe", "tar.exe", "python.exe", "py.exe":
                return true
            default:
                return false
        }
    }
}
