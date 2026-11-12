#Requires AutoHotkey v2.0
#SingleInstance Off
; stopmain.ahk -- ask a running C:\ahk-gordon\main.ahk to exit the normal way (its OnExit restores the
; corners of the windows it snapped), as the tray menu's Exit would. Used by `test/vm.sh main-stop`.
DetectHiddenWindows(true)
SetTitleMatchMode(2)
n := 0
for h in WinGetList("ahk-gordon\main.ahk ahk_class AutoHotkey") {
    PostMessage(0x0111, 65307, 0, , h)        ; WM_COMMAND ID_FILE_EXIT
    n++
}
t0 := A_TickCount
while WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey") && A_TickCount - t0 < 3000
    Sleep(50)
FileAppend('{"stopped":' n '}`n', "*")
ExitApp(0)
