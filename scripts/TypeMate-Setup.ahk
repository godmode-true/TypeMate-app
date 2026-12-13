#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn VarUnset, Off
;@Ahk2Exe-SetName TypeMate Setup
;@Ahk2Exe-SetDescription TypeMate Windows Setup
;@Ahk2Exe-SetOrigFilename TypeMate-Setup-win64.exe
;@Ahk2Exe-SetVersion __SETUP_VERSION__

#Include includes\app_paths.ahk
#Include includes\hidden_process.ahk
#Include includes\notification_center.ahk
#Include includes\ui_native.ahk
#Include includes\window_bounds.ahk
#Include setup-diagnostics.ahk

diagnostics := SetupDiagnostics("__SETUP_VERSION__", "__REPORT_DEPLOYMENT__", AppPaths.LocalAppDataDir() "\TypeMate\Setup")
if (A_Args.Length && A_Args[1] = "--diagnostics") || GetKeyState("Shift", "P") {
    try diagnostics.Choose()
    catch
        MsgBox("Не удалось сохранить выбор.", "Установка TypeMate", "Iconx")
    ExitApp()
}
try diagnostics.Clean()

scratch := ""
exitCode := 1
progressTimer := ""
sharedProgressPath := ""
stage := "bootstrap"
failure := ""
message := ""
try {
    scratch := CreateSetupDirectory()
    progressPath := scratch "\setup-progress.ini"
    try {
        progressDir := AppPaths.UserDataFile("installer-progress")
        DirCreate(progressDir)
        progressFile := progressDir "\setup-" DllCall("GetCurrentProcessId", "UInt") ".ini"
        FileAppend("[Setup]`r`nStep=1`r`n", progressFile, "UTF-16")
        sharedProgressPath := progressFile
        progressPath := progressFile
    }
    stage := "unpack"
    UpdateSetupProgress(progressPath)
    FileInstall("setup-payload.zip", scratch "\setup-payload.zip")
    FileInstall("extract-release.ps1", scratch "\extract-release.ps1")
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := '"' powershell '" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' scratch
        . '\extract-release.ps1" -ArchiveSha256 __KIT_SHA256__'
    if sharedProgressPath != ""
        command .= ' -ProgressPath "' sharedProgressPath '"'
    progressTimer := UpdateSetupProgress.Bind(progressPath)
    SetTimer(progressTimer, 250)
    stage := "powershell"
    consoleLog := scratch "\bootstrap.log"
    exitCode := HiddenProcess.RunWithOutputWait(command, scratch, consoleLog, consoleLog)
    SetTimer(progressTimer, 0)
    NotificationCenter.FinishProgress()
    if sharedProgressPath != ""
        try FileDelete(sharedProgressPath)
    if !exitCode && !FileExist(scratch "\setup-complete") {
        exitCode := 1
        message := "Windows PowerShell не подтвердил завершение установки TypeMate."
    }
    if exitCode {
        report := scratch "\setup-error.txt"
        if message = ""
            message := "Установка завершилась с ошибкой (код " exitCode ")."
        if FileExist(report)
            try message := FileRead(report, "UTF-8")
    } else {
        NotificationCenter.Show("TypeMate установлен", "Ход загрузки моделей виден на вкладке «Компоненты».", "success")
        Sleep(2000)
    }
} catch as err {
    try NotificationCenter.FinishProgress()
    message := err.Message
    failure := err
} finally {
    if IsObject(progressTimer)
        SetTimer(progressTimer, 0)
    if sharedProgressPath != ""
        try FileDelete(sharedProgressPath)
    if exitCode {
        try diagnostics.Failure(scratch, stage, exitCode, message, failure)
        catch
            NotificationCenter.Show("Ошибка установки TypeMate", SubStr(message, 1, 220), "error")
    } else {
        try diagnostics.Retry()
    }
    try {
        if scratch && DirExist(scratch) && !InStr(FileGetAttrib(scratch), "L")
            DirDelete(scratch, true)
    }
}
if exitCode {
    ; Keep the non-activating notification alive after releasing the installation files.
    deadline := A_TickCount + 60000
    while (NotificationCenter.visible.Length || NotificationCenter.queue.Length) && A_TickCount < deadline
        Sleep(100)
}
ExitApp(exitCode)

UpdateSetupProgress(path, *) {
    step := IniRead(path, "Setup", "Step", "1")
    step := IsInteger(step) ? Min(5, Max(1, Integer(step))) : 1
    message := IniRead(path, "Setup", "Message", "Распаковываем установщик")
    NotificationCenter.ShowProgress("Установка TypeMate", "Шаг " step " из 5 · " message, (step - 1) * 20)
}

CreateSetupDirectory() {
    directory := A_Temp "\TypeMate-Setup-" SetupDiagnostics.NewId()
    if !DllCall("CreateDirectoryW", "Str", directory, "Ptr", 0, "Int")
        throw OSError()
    return directory
}
