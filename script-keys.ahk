; script-keys.ahk -- the keys of the scripts in scripts\ (one file per script; scripts\README.md).
; Keymap Studio and its AHK forge read this file as text: keep the format exactly (one #Include line and
; one table row per script, four-space row indent, rows appended before the closing bracket).
#Include %A_LineFile%\..\scripts\Update.ahk
ScriptKeys := [
    ["^+F24", Script_Update],
]
ScriptKeysBind(ScriptKeys)
