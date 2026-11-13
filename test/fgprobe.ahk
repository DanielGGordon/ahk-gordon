#Requires AutoHotkey v2.0
#SingleInstance Off
; fgprobe.ahk -- which activations reach a script (docs/design.md section 19, fix round 1). Resident: logs every
; EVENT_SYSTEM_FOREGROUND (WinEvent hook) and every HSHELL_WINDOWACTIVATED / HSHELL_RUDEAPPACTIVATED (shell hook)
; with the window's class, one JSON line each, to C:\ahk-gordon\out\fgprobe.jsonl, until killed.
;
;   test/vm.sh bg fgprobe.ahk        then activate windows from another process and read the log
Persistent
LOGFILE := "C:\ahk-gordon\out\fgprobe.jsonl"
cb := CallbackCreate(OnFg, "F", 7)
DllCall("SetWinEventHook", "uint", 3, "uint", 3, "ptr", 0, "ptr", cb, "uint", 0, "uint", 0, "uint", 0, "ptr")
DllCall("RegisterShellHookWindow", "ptr", A_ScriptHwnd)
OnMessage(DllCall("RegisterWindowMessageW", "str", "SHELLHOOK", "uint"), OnShell)

OnFg(hHook, event, hwnd, idObject, idChild, thread, time) {
    LogEv("winevent", hwnd)
}
OnShell(wParam, lParam, *) {
    if wParam = 4 || wParam = 0x8004
        LogEv("shell" (wParam = 4 ? "" : "-rude"), lParam)
}
LogEv(src, hwnd) {
    cls := ""
    try cls := WinGetClass("ahk_id " hwnd)
    FileAppend('{"src":"' src '","hwnd":"' Format("0x{:X}", hwnd) '","class":"' cls '","tick":' A_TickCount '}' "`n", LOGFILE, "UTF-8-RAW")
}
