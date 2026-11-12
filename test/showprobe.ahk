#Requires AutoHotkey v2.0
#SingleInstance Off
; showprobe.ahk -- diagnostic: how long a hidden, pre-drawn popup takes to appear on screen (ScreenGrab) after
; ShowWindow, by variant: round / square corners, activated or not, and a cloaked-then-uncloaked window.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
hw := 0
for e in ReadRegistry(["regedit"])
    hw := e.hwnd
g := Gui("+AlwaysOnTop -Caption +ToolWindow -SysMenu -DPIScale", "showprobe")
g.BackColor := "F3F3F3"
DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 3, "int*", 1, "uint", 4)
DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", 392, "int", 176, "int", 496, "int", 400, "uint", 0x14)
Paint(c) {
    hdc := DllCall("GetDC", "ptr", g.Hwnd, "ptr")
    rc := Buffer(16, 0), NumPut("int", 0, "int", 0, "int", 496, "int", 400, rc)
    DllCall("SetDCBrushColor", "ptr", hdc, "uint", ((c & 0xFF) << 16) | (c & 0xFF00) | (c >> 16))
    DllCall("FillRect", "ptr", hdc, "ptr", rc, "ptr", DllCall("GetStockObject", "int", 18, "ptr"))
    DllCall("ReleaseDC", "ptr", g.Hwnd, "ptr", hdc)
}
Seen(c, t0) {
    loop {
        gr := ScreenGrab(392 + 100, 176 + 100, 4, 4)
        if Px(gr, 493, 277) = c
            return Round(QPC() - t0, 1)
        if QPC() - t0 > 1000
            return -1
    }
}
for variant in ["round-act", "move-round-act-paintfirst", "round-act", "move-round-act-paintfirst"] {
    corner := InStr(variant, "round") ? 2 : 1
    DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 33, "int*", corner, "uint", 4)
    cloak := InStr(variant, "cloak"), mv := InStr(variant, "move")
    if mv {
        DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", -32000, "int", -32000, "int", 496, "int", 400, "uint", 0x14)
        DllCall("ShowWindow", "ptr", g.Hwnd, "int", 4)
    }
    if cloak {
        DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 13, "int*", 1, "uint", 4)
        DllCall("ShowWindow", "ptr", g.Hwnd, "int", 4)
    }
    res := ""
    loop 25 {
        c := Mod(A_Index, 2) ? 0x3366CC : 0xCC6633
        WinActivate(hw), WinWaitActive(hw, , 1)
        Sleep(200)
        t0 := QPC()
        if mv {
            if InStr(variant, "paintfirst")
                Paint(c)
            DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", 392, "int", 176, "int", 496, "int", 400, "uint", 0x14)
            Paint(c)
        } else if cloak {
            Paint(c)
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 13, "int*", 0, "uint", 4)
        } else {
            DllCall("ShowWindow", "ptr", g.Hwnd, "int", 4)
            Paint(c)
        }
        if InStr(variant, "-act")
            DllCall("SetForegroundWindow", "ptr", g.Hwnd)
        if !cloak && !mv
            Paint(c)
        res .= Seen(c, t0) " "
        if mv
            WinActivate(hw), DllCall("SetWindowPos", "ptr", g.Hwnd, "ptr", 0, "int", -32000, "int", -32000, "int", 496, "int", 400, "uint", 0x14)
        else if cloak
            DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 13, "int*", 1, "uint", 4)
        else
            DllCall("ShowWindow", "ptr", g.Hwnd, "int", 0)
        Sleep(150)
    }
    if mv
        DllCall("ShowWindow", "ptr", g.Hwnd, "int", 0)
    if cloak {
        DllCall("ShowWindow", "ptr", g.Hwnd, "int", 0)
        DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "uint", 13, "int*", 0, "uint", 4)
    }
    Out({variant: variant, showToSeenMs: Trim(res)})
}
ExitApp(0)
