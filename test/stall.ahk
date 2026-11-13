#Requires AutoHotkey v2.0
#SingleInstance Off
; stall.ahk -- a test window whose thread stops answering messages for 9 s, one second after it
; registers itself as kind "stall". C:\ahk-gordon\run\stall.started holds the QPC time (ms) at which
; the stall began. Started by snap-test.ahk scenario 19 and split-keys.ahk part refused; exits by itself
; after the stall (argument linger=ms: that much later).
PROBE_DPI_CONTEXT := 0
#Include lib\winprobe.ahk
DirCreate("C:\ahk-gordon\run")
try FileDelete("C:\ahk-gordon\run\stall.started")
g := Gui("+Resize", "ahkg-stall")
g.BackColor := "5D4037"
g.SetFont("s11 cWhite", "Segoe UI")
g.AddText("x10 y10", "stall.ahk: stops answering for 9 s")
g.Show("x260 y160 w480 h300 NoActivate")
FileAppend("stall`t" g.Hwnd "`t" ProcessExist() "`n", RegistryPath(), "UTF-8-RAW")
Sleep(1000)
FileAppend(QPC() "`n", "C:\ahk-gordon\run\stall.started")
DllCall("kernel32\Sleep", "uint", 9000)          ; blocks the thread: no message is processed
Sleep(500)
for a in A_Args                                    ; linger=ms: stay open (answering) that long after the stall
    if SubStr(a, 1, 7) = "linger="
        Sleep(Integer(SubStr(a, 8)))
ExitApp(0)
