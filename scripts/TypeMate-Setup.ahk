#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
;@Ahk2Exe-SetName TypeMate Setup
;@Ahk2Exe-SetDescription TypeMate Windows Setup
;@Ahk2Exe-SetOrigFilename TypeMate-Setup-win64.exe
;@Ahk2Exe-SetVersion __SETUP_VERSION__

scratch := ""
exitCode := 1
try {
    scratch := CreateSetupDirectory()
    FileInstall("setup-payload.zip", scratch "\setup-payload.zip")
    FileInstall("extract-release.ps1", scratch "\extract-release.ps1")
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := '"' powershell '" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "' scratch
        . '\extract-release.ps1" -ArchiveSha256 __KIT_SHA256__'
    exitCode := RunWait(command, scratch)
    if exitCode {
        report := scratch "\setup-error.txt"
        message := FileExist(report) ? FileRead(report, "UTF-8") : "Установка завершилась с ошибкой (код " exitCode ")."
        MsgBox(message, "Установка TypeMate", "Iconx")
    }
} catch as err {
    MsgBox(err.Message, "Установка TypeMate", "Iconx")
} finally {
    try {
        if scratch && DirExist(scratch) && !InStr(FileGetAttrib(scratch), "L")
            DirDelete(scratch, true)
    }
}
ExitApp(exitCode)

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
