#Requires AutoHotkey v2.0
#SingleInstance Off
; dwmfloor.ahk -- calibration of the on-screen timing method on this machine: how long after a window's pixels
; change (GDI, in this process) does ScreenGrab first see them, and how long is one grab. Prints the floor
; that any "on screen" time measured with ScreenGrab includes (DWM composition + the grab's own wait).
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale", "dwmfloor")
g.BackColor := "000000"
g.Show("x100 y100 w200 h200 NoActivate")
Sleep(500)
idle := []
t := QPC()
loop 20 {
    ScreenGrab(150, 150, 4, 4)
    idle.Push(Round(QPC() - t, 1)), t := QPC()
}
seen := []
colors := [0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00]
loop 20 {
    c := colors[Mod(A_Index, 4) + 1]
    Sleep(Random(5, 40))
    hdc := DllCall("GetDC", "ptr", g.Hwnd, "ptr")
    rc := Buffer(16, 0), NumPut("int", 0, "int", 0, "int", 200, "int", 200, rc)
    DllCall("SetDCBrushColor", "ptr", hdc, "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16))
    t0 := QPC()
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", DllCall("GetStockObject", "int", 18, "ptr"))
    DllCall("ReleaseDC", "ptr", g.Hwnd, "ptr", hdc)
    loop {
        gr := ScreenGrab(150, 150, 4, 4)
        if Px(gr, 151, 151) = c
            break
        if QPC() - t0 > 1000
            break
    }
    seen.Push(Round(QPC() - t0, 1))
}
s1 := "", s2 := ""
for v in idle
    s1 .= v " "
for v in seen
    s2 .= v " "
Out({grabIntervalMs: Trim(s1), drawToSeenMs: Trim(s2)})
ExitApp(0)
