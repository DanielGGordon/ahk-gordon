#Requires AutoHotkey v2.0
#SingleInstance Off
; late.ahk -- a test window that moves late: 60 ms after the first resize it receives (from anyone),
; it widens itself by 10 px, once per launch. Exercises the snap library's deferred re-check.
;
;   started by snap-test.ahk scenario 20; registers itself as kind "late" in C:\ahk-gordon\run\windows.tsv
PROBE_DPI_CONTEXT := 0
#Include lib\winprobe.ahk
Persistent(true)
DirCreate("C:\ahk-gordon\run")
FileAppend(ProcessExist() "`n", "C:\ahk-gordon\run\guis.pid")
ARMED := false, DONE := false
g := Gui("+Resize", "ahkg-late")
g.BackColor := "8E24AA"
g.SetFont("s11 cWhite", "Segoe UI")
g.AddText("x10 y10", "late.ahk: widens itself by 10 px`n60 ms after its first resize")
g.OnEvent("Size", OnSize)
g.Show("x200 y120 w520 h340 NoActivate")
Sleep(300)
ARMED := true
; the registry may be open for reading in the harness at this moment: retry instead of dying
loop 20 {
    try {
        FileAppend("late`t" g.Hwnd "`t" ProcessExist() "`n", RegistryPath(), "UTF-8-RAW")
        break
    } catch
        Sleep(25)
}

OnSize(gui, minmax, w, h) {
    global DONE
    if !ARMED || DONE
        return
    DONE := true
    SetTimer(Widen, -60)
}

Widen() {
    rc := Buffer(16, 0)
    DllCall("GetWindowRect", "ptr", g.Hwnd, "ptr", rc)
    l := NumGet(rc, 0, "int"), t := NumGet(rc, 4, "int"), r := NumGet(rc, 8, "int"), b := NumGet(rc, 12, "int")
    DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", l, "int", t, "int", r - l + 10, "int", b - t, "uint", 0x0014)
    FileAppend("widened " (r - l) " -> " (r - l + 10) "`n", "C:\ahk-gordon\run\late.log")
}
