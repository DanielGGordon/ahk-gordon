; script-keys.ahk -- the keys of the scripts in scripts\ (one file per script; scripts\README.md).
; Keymap Studio and its AHK forge read this file as text: keep the format exactly (one #Include line and
; one table row per script, four-space row indent, rows appended before the closing bracket).
#Include %A_LineFile%\..\scripts\Update.ahk
#Include %A_LineFile%\..\scripts\PauseChrome.ahk
#Include %A_LineFile%\..\scripts\UnzipLatestDownload.ahk
ScriptKeys := [
    ["^+F24", Script_Update],
    ["^+#F13", Script_PauseChrome],
    ["^+#F14", Script_UnzipLatestDownload],
]
ScriptKeysBind(ScriptKeys)
