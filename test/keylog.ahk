#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
; keylog.ahk -- fix round 3: a resident low-level keyboard hook that records every key event Windows
; delivers (vk, scan code, up / down, injected, time) until C:\ahk-gordon\run\keylog.stop appears, then
; writes them to C:\ahk-gordon\out\keylog-<tag>.txt. Start it AFTER main.ahk, so its hook runs first and
; also sees the keys main.ahk's hook suppresses. Used to compare a Ctrl+Win+Alt hotkey that left Notepad
; showing its key tips with one that did not.
;
;   test/vm.sh bg keylog.ahk <tag>     ...   then   winvm ssh 'Set-Content C:\ahk-gordon\run\keylog.stop 1'
tag := A_Args.Length ? A_Args[1] : "x"
STOP := "C:\ahk-gordon\run\keylog.stop"
try FileDelete(STOP)
EVENTS := []
DllCall("QueryPerformanceFrequency", "int64*", &QF := 0)
DllCall("QueryPerformanceCounter", "int64*", &Q0 := 0)

LLProc(nCode, wParam, lParam) {
    if nCode = 0 {
        vk := NumGet(lParam, 0, "uint"), sc := NumGet(lParam, 4, "uint"), fl := NumGet(lParam, 8, "uint")
        ex := NumGet(lParam, 16, "uptr")
        DllCall("QueryPerformanceCounter", "int64*", &q := 0)
        EVENTS.Push(Format("{:9.2f} {:-4} vk{:02X} sc{:03X}{} {}{}", (q - Q0) * 1000 / QF, fl & 0x80 ? "up" : "down", vk, sc
            , fl & 1 ? "e" : " ", fl & 0x10 ? "injected" : "physical", ex ? Format(" extra=0x{:X}", ex) : ""))
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "uptr", wParam, "ptr", lParam, "ptr")
}

cb := CallbackCreate(LLProc, "F", 3)
hook := DllCall("SetWindowsHookExW", "int", 13, "ptr", cb, "ptr", DllCall("GetModuleHandleW", "ptr", 0, "ptr"), "uint", 0, "ptr")
FileAppend("hook " hook "`n", "C:\ahk-gordon\run\keylog-" tag ".ready")
while !FileExist(STOP)
    Sleep(50)
DllCall("UnhookWindowsHookEx", "ptr", hook)
out := ""
for e in EVENTS
    out .= e "`n"
try FileDelete("C:\ahk-gordon\out\keylog-" tag ".txt")
FileAppend(out, "C:\ahk-gordon\out\keylog-" tag ".txt", "UTF-8-RAW")
try FileDelete(STOP)
try FileDelete("C:\ahk-gordon\run\keylog-" tag ".ready")
ExitApp(0)
