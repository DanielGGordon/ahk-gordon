#Requires AutoHotkey v2.0
#SingleInstance Force
; main.ahk -- the entry script. Start this one; every feature is one #Include below.

; A script that is not elevated cannot move the windows of elevated programs (Task Manager, an admin
; terminal). true = restart under AutoHotkey's UI Access executable, which can. Untested on the VM.
UseUiAccess := false
if UseUiAccess && !InStr(A_AhkPath, "_UIA") && !A_Args.Length {
    try {
        Run('*UIAccess "' A_ScriptFullPath '"')
        ExitApp()
    }
}

; update.ahk first: its top-level code arms the restart guard of an update (rolls the update back if a later line
; of this start throws), so no other line may run before it.
#Include lib\update.ahk
#Include lib\snap.ahk
#Include scripts\windows\snap-picker.ahk
#Include lib\snap-split.ahk
#Include scripts\windows\snap-save.ahk
#Include scripts\shortcuts\snap-keyboard.ahk
#Include scripts\shortcuts\shortcut-editor.ahk
#Include scripts\shortcuts\script-keyboard.ahk
#Include lib\clipboard-history.ahk
#Include hotkeys.ahk
#Include keyboard-keys.ahk
#Include script-keys.ahk
#Include scripts\capture\start.ahk
