#Requires AutoHotkey v2.0
; Keep the original #Include path working.
#Include %A_LineFile%\..\..\scripts\shortcuts\shortcut-editor.ahk

if A_LineFile = A_ScriptFullPath
    ShortcutEditorLaunch()
