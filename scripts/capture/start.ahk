#Requires AutoHotkey v2.0
; Keep the capture overlay's DPI context and clipboard ownership separate from Win+V.
; The child checks our process handle, including if this instance crashes.
StartScreenSnappy() {
    path := A_ScriptDir "\scripts\capture\ScreenSnappy.ahk"
    mode := A_Args.Length && A_Args[1] = "--verify-start" ? "--verify-managed" : "--managed"
    Run('"' A_AhkPath '" "' path '" ' mode ' ' ProcessExist(), A_ScriptDir)
}

StartScreenSnappy()
