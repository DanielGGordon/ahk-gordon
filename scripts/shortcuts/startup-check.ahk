#Requires AutoHotkey v2.0
#NoTrayIcon
#Include %A_LineFile%\..\..\..\Install.ahk
; A reload can leave the previous helper finishing a request for its old parent.
#SingleInstance Off

; The installed main script owns the notification. This process must be silent
; even when the network, Windows download tools or installation are unavailable.
SetWorkingDir(A_Temp)
dest := EnvGet("LOCALAPPDATA") "\ahk-gordon\shortcuts"
try {
    if A_ScriptDir = dest "\scripts\shortcuts" && ZipUpdate.Available(dest)
        ExitApp(42)
}
ExitApp(0)
