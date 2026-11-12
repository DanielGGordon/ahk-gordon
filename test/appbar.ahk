#Requires AutoHotkey v2.0
#SingleInstance Off
; appbar.ahk -- resident docked bars that shrink the work area, for odd or shifted work areas.
;
;   test/vm.sh bg  appbar.ahk left 61 top 41    dock a 61 px bar on the left and a 41 px bar on top
;                                                (work area 1219x711 at 61,41 on 1280x800: display D5)
;   test/vm.sh run appbar.ahk off               remove every bar the normal way (ABM_REMOVE) and exit
;
; Edges: left, top, right, bottom, each followed by its thickness in physical pixels. The bars stay
; until `off`; `apps.ahk close` also stops the process (its pid goes to C:\ahk-gordon\run\guis.pid),
; but only `off` unregisters them cleanly.
#Include lib\winprobe.ahk

if A_Args.Length && A_Args[1] = "off" {
    DetectHiddenWindows(true)
    n := 0
    for h in WinGetList("ahkg-appbar-host ahk_class AutoHotkey") {
        PostMessage(0x0111, 65307, 0, , h)            ; WM_COMMAND ID_FILE_EXIT: OnExit removes the bars
        n++
    }
    t0 := A_TickCount
    while WinExist("ahkg-appbar-host ahk_class AutoHotkey") && A_TickCount - t0 < 4000
        Sleep(50)
    Sleep(800)
    try Out({appbarHostsStopped: n, workArea: RectStr(WorkAreaOf().wa)})
    ExitApp(0)
}

Persistent(true)
DetectHiddenWindows(true)
WinSetTitle("ahkg-appbar-host", A_ScriptHwnd)
DetectHiddenWindows(false)
DirCreate("C:\ahk-gordon\run")
FileAppend(ProcessExist() "`n", "C:\ahk-gordon\run\guis.pid")
BARS := []
OnExit(RemoveBars)
i := 1
while i < A_Args.Length {
    edge := Map("left", 0, "top", 1, "right", 2, "bottom", 3)[A_Args[i]]
    BARS.Push(Dock(edge, Integer(A_Args[i + 1])))
    Sleep(500)
    i += 2
}
Sleep(500)
try Out({workArea: RectStr(WorkAreaOf().wa)})

Dock(edge, thick) {
    bar := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale", "ahkg-appbar")
    bar.BackColor := "303030"
    bar.Show("x0 y0 w100 h100 NoActivate")
    abd := Buffer(48, 0)
    NumPut("uint", 48, abd, 0), NumPut("ptr", bar.Hwnd, abd, 8), NumPut("uint", 0x8001, abd, 16)
    DllCall("shell32\SHAppBarMessage", "uint", 0, "ptr", abd, "uptr")             ; ABM_NEW
    mon := WorkAreaOf().mon
    NumPut("uint", edge, abd, 20)
    switch edge {
        case 0: NumPut("int", mon.l, "int", mon.t, "int", mon.l + thick, "int", mon.b, abd, 24)
        case 1: NumPut("int", mon.l, "int", mon.t, "int", mon.r, "int", mon.t + thick, abd, 24)
        case 2: NumPut("int", mon.r - thick, "int", mon.t, "int", mon.r, "int", mon.b, abd, 24)
        case 3: NumPut("int", mon.l, "int", mon.b - thick, "int", mon.r, "int", mon.b, abd, 24)
    }
    DllCall("shell32\SHAppBarMessage", "uint", 2, "ptr", abd, "uptr")             ; ABM_QUERYPOS
    switch edge {
        case 0: NumPut("int", NumGet(abd, 24, "int") + thick, abd, 32)
        case 1: NumPut("int", NumGet(abd, 28, "int") + thick, abd, 36)
        case 2: NumPut("int", NumGet(abd, 32, "int") - thick, abd, 24)
        case 3: NumPut("int", NumGet(abd, 36, "int") - thick, abd, 28)
    }
    DllCall("shell32\SHAppBarMessage", "uint", 3, "ptr", abd, "uptr")             ; ABM_SETPOS
    l := NumGet(abd, 24, "int"), t := NumGet(abd, 28, "int")
    DllCall("SetWindowPos", "ptr", bar.Hwnd, "ptr", 0, "int", l, "int", t, "int", NumGet(abd, 32, "int") - l
        , "int", NumGet(abd, 36, "int") - t, "uint", 0x0014)
    return {gui: bar, abd: abd}
}

RemoveBars(*) {
    for b in BARS
        DllCall("shell32\SHAppBarMessage", "uint", 1, "ptr", b.abd, "uptr")       ; ABM_REMOVE
}
