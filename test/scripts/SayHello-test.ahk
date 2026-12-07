#Requires AutoHotkey v2.0
#Include ..\lib\script-test.ahk
; SayHello: the chord shows a tooltip saying "hello" for about three seconds. The tooltip is a visible
; tooltips_class32 window of main.ahk's process; the test reads its text from the tooltip control (TipText,
; below), checks that it is exactly "hello", then checks that the tooltip goes away again.
ScriptTestBegin("SayHello")
DetectHiddenWindows(false)

; the process ids of the running main.ahk (its command line contains ahk-gordon\main.ahk)
MainPids() {
    pids := Map()
    for p in ComObjGet("winmgmts:").ExecQuery("SELECT ProcessId, CommandLine FROM Win32_Process")
        try if InStr(String(p.CommandLine), "ahk-gordon\main.ahk")
            pids[p.ProcessId] := true
    return pids
}

; the visible tooltips of main.ahk: hwnd -> text
MainTips(pids) {
    tips := Map()
    for hwnd in WinGetList("ahk_class tooltips_class32")
        try if pids.Has(pid := WinGetPID("ahk_id " hwnd))
            tips[hwnd] := TipText(hwnd, pid)
    return tips
}

; The text of a tooltip control of another process. Its window text is empty, so ask the control itself:
; TTM_ENUMTOOLSW (tool 0) then TTM_GETTEXTW, with the TOOLINFOW and the text buffer in that process's memory
; (the test is elevated, as main.ahk is). TOOLINFOW on x64: cbSize 0, uFlags 4, hwnd 8, uId 16, rect 24,
; hinst 40, lpszText 48, lParam 56, lpReserved 64; 72 bytes.
TipText(hwnd, pid) {
    hProc := DllCall("OpenProcess", "UInt", 0x38, "Int", 0, "UInt", pid, "Ptr")   ; VM_OPERATION|VM_READ|VM_WRITE
    if !hProc
        return "<OpenProcess failed>"
    text := "<no text>"
    remote := DllCall("VirtualAllocEx", "Ptr", hProc, "Ptr", 0, "UPtr", 4096, "UInt", 0x3000, "UInt", 4, "Ptr")
    if remote {
        ti := Buffer(72, 0)
        NumPut("UInt", 72, ti, 0)
        NumPut("Ptr", remote + 512, ti, 48)
        DllCall("WriteProcessMemory", "Ptr", hProc, "Ptr", remote, "Ptr", ti, "UPtr", 72, "Ptr", 0)
        if SendMessage(0x43A, 0, remote, , "ahk_id " hwnd) {                     ; TTM_ENUMTOOLSW: hwnd, uId of tool 0
            DllCall("ReadProcessMemory", "Ptr", hProc, "Ptr", remote, "Ptr", ti, "UPtr", 72, "Ptr", 0)
            NumPut("UInt", 72, ti, 0)
            NumPut("Ptr", remote + 512, ti, 48)
            zero := Buffer(1024, 0)
            DllCall("WriteProcessMemory", "Ptr", hProc, "Ptr", remote + 512, "Ptr", zero, "UPtr", 1024, "Ptr", 0)
            DllCall("WriteProcessMemory", "Ptr", hProc, "Ptr", remote, "Ptr", ti, "UPtr", 72, "Ptr", 0)
            SendMessage(0x438, 511, remote, , "ahk_id " hwnd)                     ; TTM_GETTEXTW (wParam: chars)
            buf := Buffer(1024, 0)
            DllCall("ReadProcessMemory", "Ptr", hProc, "Ptr", remote + 512, "Ptr", buf, "UPtr", 1022, "Ptr", 0)
            text := StrGet(buf, "UTF-16")
        }
        DllCall("VirtualFreeEx", "Ptr", hProc, "Ptr", remote, "UPtr", 0, "UInt", 0x8000)
    }
    DllCall("CloseHandle", "Ptr", hProc)
    return text
}

HelloTip(tips) {
    for hwnd, text in tips
        if text == "hello"
            return hwnd
    return 0
}

TipsText(tips) {
    s := ""
    for hwnd, text in tips
        s .= (s = "" ? "" : ", ") Format("0x{:X}", hwnd) " '" text "'"
    return s = "" ? "no visible tooltip of main.ahk" : s
}

pids := MainPids()
Check("main.ahk is running", pids.Count > 0, pids.Count " process(es)")
before := MainTips(pids)
Check("no hello tooltip shows before the chord", !HelloTip(before), TipsText(before))

ScriptTestSend("^+#F13")
ScriptTestRanOk("SayHello")

t0 := A_TickCount, tips := Map(), hwnd := 0
while !(hwnd := HelloTip(tips := MainTips(pids))) && A_TickCount - t0 < 3000
    Sleep(50)
shownAt := A_TickCount
Check("main.ahk shows a visible tooltip whose text is 'hello'", hwnd != 0, TipsText(tips))

if hwnd {
    while WinExist("ahk_id " hwnd) && A_TickCount - shownAt < 8000
        Sleep(100)
    gone := !WinExist("ahk_id " hwnd)
    Check("the hello tooltip goes away again within 8 s", gone, "after " (A_TickCount - shownAt) " ms")
    if !gone
        PostMessage(0x0010, 0, 0, , "ahk_id " hwnd)   ; WM_CLOSE, so it does not stay on the shared desktop
}
ScriptTestEnd()
