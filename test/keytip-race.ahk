#Requires AutoHotkey v2.0
#SingleInstance Off
; keytip-race.ahk <delayMs> -- fix round 3 experiment: a stand-in for main.ahk whose Ctrl+Win+Alt+Left / Right
; wait <delayMs> before calling the library, so the library's Ctrl key event pair (docs/design.md section 9)
; reaches Windows after a fast synthetic sender has already released Alt. Used with keytip-first.ahk to test
; whether losing that race is what shows Notepad's key tips. Ends when C:\ahk-gordon\run\race.stop appears.
#Include ..\lib\snap.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
D := A_Args.Length ? Integer(A_Args[1]) : 0
Snap.Notify := "off"
^#!Left:: (D && DllCall("Sleep", "uint", D), SnapLeftHalf())
^#!Right:: (D && DllCall("Sleep", "uint", D), SnapRightHalf())
try FileDelete("C:\ahk-gordon\run\race.stop")
loop {
    Sleep(100)
    if FileExist("C:\ahk-gordon\run\race.stop") {
        FileDelete("C:\ahk-gordon\run\race.stop")
        ExitApp(0)
    }
}
