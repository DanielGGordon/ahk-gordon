#Requires AutoHotkey v2.0
#Include ..\lib\script-test.ahk
; SayHello: the chord shows a tooltip saying "Hello" for three seconds. The tooltip belongs to main.ahk, and a
; tooltip does not answer WM_GETTEXT, so the test finds main.ahk's visible tooltips_class32 windows and reads
; each one's text with TTM_ENUMTOOLSW through a buffer in main.ahk's memory (the test runs elevated). It checks
; that a tooltip saying exactly "Hello" appears after the chord and goes away again by itself.
ScriptTestBegin("SayHello")
DetectHiddenWindows(false)

MainPid() {
    for p in ComObjGet("winmgmts:").ExecQuery("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name LIKE 'AutoHotkey%'") {
        cmd := ""
        try cmd := String(p.CommandLine)
        if InStr(cmd, "ahk-gordon\main.ahk")
            return p.ProcessId
    }
    return 0
}

; the text of tool 0 of the tooltip window hwnd of process pid (TTM_ENUMTOOLSW into that process's memory)
TipText(hwnd, pid) {
    static infoSize := 64, chars := 1024   ; TTTOOLINFOW_V2_SIZE on 64-bit; lpszText at offset 48
    h := DllCall("OpenProcess", "uint", 0x38, "int", 0, "uint", pid, "ptr")
    if !h
        return ""
    remote := DllCall("VirtualAllocEx", "ptr", h, "ptr", 0, "uptr", infoSize + chars * 2, "uint", 0x3000, "uint", 4, "ptr")
    text := Buffer(chars * 2, 0)
    try {
        if !remote
            return ""
        info := Buffer(infoSize, 0)
        NumPut("uint", infoSize, info, 0)
        NumPut("ptr", remote + infoSize, info, 48)
        DllCall("WriteProcessMemory", "ptr", h, "ptr", remote, "ptr", info, "uptr", infoSize, "ptr", 0)
        DllCall("WriteProcessMemory", "ptr", h, "ptr", remote + infoSize, "ptr", text, "uptr", chars * 2, "ptr", 0)
        if !SendMessage(0x43A, 0, remote, , "ahk_id " hwnd)   ; TTM_ENUMTOOLSW, tool 0
            return ""
        DllCall("ReadProcessMemory", "ptr", h, "ptr", remote + infoSize, "ptr", text, "uptr", chars * 2, "ptr", 0)
        return StrGet(text, chars, "UTF-16")
    } finally {
        if remote
            DllCall("VirtualFreeEx", "ptr", h, "ptr", remote, "uptr", 0, "uint", 0x8000)
        DllCall("CloseHandle", "ptr", h)
    }
}

; the texts of main.ahk's visible tooltips, and how many say "Hello"
MainTips(pid, &hello) {
    texts := "", hello := 0
    for hwnd in WinGetList("ahk_class tooltips_class32 ahk_pid " pid) {
        txt := ""
        try txt := TipText(hwnd, pid)
        texts .= (texts = "" ? "" : ", ") "'" txt "'"
        if txt == "Hello"
            hello++
    }
    return texts
}

pid := MainPid()
Check("main.ahk is running", pid != 0, "pid " pid)
texts := MainTips(pid, &hello)
Check("no Hello tooltip is showing before the chord", hello == 0, "main.ahk's tooltips: [" texts "]")

ScriptTestSend("^+#F13")

t0 := A_TickCount, hello := 0
while A_TickCount - t0 < 2500 && !hello {
    texts := MainTips(pid, &hello)
    if !hello
        Sleep(30)
}
elapsed := A_TickCount - t0, all := ""
if !hello
    for hwnd in WinGetList("ahk_class tooltips_class32")
        try all .= " " hwnd "/pid " WinGetPID("ahk_id " hwnd)
Check("main.ahk shows a tooltip saying Hello", hello == 1
    , "after " elapsed " ms main.ahk's tooltips: [" texts "]" (hello ? "" : "; every visible tooltip:" all))
ScriptTestRanOk("SayHello")

t0 := A_TickCount
while A_TickCount - t0 < 8000 {
    texts := MainTips(pid, &hello)
    if !hello
        break
    Sleep(100)
}
Check("the Hello tooltip goes away by itself", hello == 0
    , "after " (A_TickCount - t0) " ms main.ahk's tooltips: [" texts "]")

ScriptTestEnd()
