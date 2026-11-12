#Requires AutoHotkey v2.0
#SingleInstance Off
; dpimetrics.ahk -- fix round 3: the non-client metrics behind a window's insets, at its own DPI and at its
; monitor's, for the windows in the registry (or the kinds named). Used to model where a bitmap-shrunk
; window paints its border (docs/design.md section 5).
#Include lib\winprobe.ahk
#Include ..\lib\snap.ahk
want := A_Args
for e in ReadRegistry() {
    if want.Length {
        hit := false
        for k in want
            if k = e.kind
                hit := true
        if !hit
            continue
    }
    h := e.hwnd
    wdpi := DllCall("GetDpiForWindow", "ptr", h, "uint")
    mdpi := Win32.MonitorDpi(Win32.MonitorOfWindow(h))
    style := WinGetStyle(h), ex := WinGetExStyle(h)
    A(dpi) {
        rc := Buffer(16, 0)
        DllCall("AdjustWindowRectExForDpi", "ptr", rc, "uint", style, "int", 0, "uint", ex, "uint", dpi)
        return (0 - NumGet(rc, 0, "int")) "/" (0 - NumGet(rc, 4, "int")) "/" NumGet(rc, 8, "int") "/" NumGet(rc, 12, "int")
    }
    M(i, dpi) => DllCall("GetSystemMetricsForDpi", "int", i, "uint", dpi, "int")
    rc := RectOf(h), fr := FrameOf(h)
    pt := Buffer(8)
    NumPut("int", rc.l, "int", rc.t, pt)
    DllCall("PhysicalToLogicalPointForPerMonitorDPI", "ptr", h, "ptr", pt)
    lt := NumGet(pt, 0, "int") "," NumGet(pt, 4, "int")
    NumPut("int", rc.r, "int", rc.b, pt)
    DllCall("PhysicalToLogicalPointForPerMonitorDPI", "ptr", h, "ptr", pt)
    rb := NumGet(pt, 0, "int") "," NumGet(pt, 4, "int")
    Out({kind: e.kind, wdpi: wdpi, mdpi: mdpi, rect: RectStr(rc), frame: RectStr(fr), ins: InsStr(InsetsOf(h))
        , adjW: A(wdpi), adjM: A(mdpi), sizeframeW: M(32, wdpi), paddedW: M(92, wdpi), sizeframeM: M(32, mdpi), paddedM: M(92, mdpi)
        , attr37: DwmGetInt(h, 37), logicalTL: lt, logicalBR: rb})
}
ExitApp(0)
