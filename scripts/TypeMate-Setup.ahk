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

scratch := ""
exitCode := 1
progressTimer := ""
sharedProgressPath := ""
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
    exitCode := HiddenProcess.RunWait(command, scratch)
    SetTimer(progressTimer, 0)
    NotificationCenter.FinishProgress()
    if sharedProgressPath != ""
        try FileDelete(sharedProgressPath)
    if exitCode {
        report := scratch "\setup-error.txt"
        message := FileExist(report) ? FileRead(report, "UTF-8") : "Установка завершилась с ошибкой (код " exitCode ")."
        MsgBox(message, "Установка TypeMate", "Iconx")
    } else {
        NotificationCenter.Show("TypeMate установлен", "Ход загрузки моделей виден на вкладке «Компоненты».", "success")
        Sleep(2000)
    }
} catch as err {
    NotificationCenter.FinishProgress()
    MsgBox(err.Message, "Установка TypeMate", "Iconx")
} finally {
    if IsObject(progressTimer)
        SetTimer(progressTimer, 0)
    if sharedProgressPath != ""
        try FileDelete(sharedProgressPath)
    try {
        if scratch && DirExist(scratch) && !InStr(FileGetAttrib(scratch), "L")
            DirDelete(scratch, true)
    }
}
ExitApp(exitCode)

UpdateSetupProgress(path, *) {
    step := IniRead(path, "Setup", "Step", "1")
    step := IsInteger(step) ? Min(5, Max(1, Integer(step))) : 1
    message := IniRead(path, "Setup", "Message", "Распаковываем установщик")
    NotificationCenter.ShowProgress("Установка TypeMate", "Шаг " step " из 5 · " message, (step - 1) * 20)
}

CreateSetupDirectory() {
    guid := Buffer(16)
    name := Buffer(78)
    if DllCall("ole32\CoCreateGuid", "Ptr", guid, "Int") != 0
        throw Error("Не удалось создать временную папку установки.")
    if !DllCall("ole32\StringFromGUID2", "Ptr", guid, "Ptr", name, "Int", 39, "Int")
        throw Error("Не удалось создать имя временной папки установки.")
    directory := A_Temp "\TypeMate-Setup-" SubStr(StrGet(name, "UTF-16"), 2, 36)
    if !DllCall("CreateDirectoryW", "Str", directory, "Ptr", 0, "Int")
        throw OSError()
    return directory
}
