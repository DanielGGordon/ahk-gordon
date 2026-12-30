#Requires AutoHotkey v2.0
; Keep the capture overlay's DPI context and clipboard ownership separate from Win+V.
; The child checks our process handle, including if this instance crashes.
StartScreenSnappy() {
    path := A_ScriptDir "\scripts\capture\ScreenSnappy.ahk"
    Run('"' A_AhkPath '" "' path '" --managed ' ProcessExist(), A_ScriptDir)
}

StartScreenSnappy()
