#Requires AutoHotkey v2.0
#SingleInstance Off
; insetprobe.ahk -- how a window's invisible borders change when it leaves maximized (docs/design.md section 19,
; fix round 1). For every registered test app: maximize it, read its rect, DWM frame and the work area, restore it
; onto a cell with the maximized insets (as step 8 of the library does), read rect and frame again. One JSON line
; per app: the maximized insets, the restored ones, and how far the maximized frame hangs over the work area.
;
;   test/vm.sh run insetprobe.ahk [kind,kind,...]
#Include lib\winprobe.ahk
DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
only := A_Args.Length ? "," A_Args[1] "," : ""
wa := WorkAreaOf().wa
for e in ReadRegistry() {
    if only != "" && !InStr(only, "," e.kind ",")
        continue
    h := e.hwnd
    if !(WinGetStyle(h) & 0x40000)
        continue
    EnsureRestored(h)
    WinMaximize(h), Sleep(600)
    rm := RectOf(h), fm := FrameOf(h)
    insM := {l: fm.l - rm.l, t: fm.t - rm.t, r: rm.r - fm.r, b: rm.b - fm.b}
    over := {l: wa.l - fm.l, t: wa.t - fm.t, r: fm.r - wa.r, b: fm.b - wa.b}
    cell := MkRect(wa.l + wa.w // 3, wa.t, wa.w // 3, wa.h // 2)
    wp := Buffer(44, 0), NumPut("uint", 44, wp), DllCall("GetWindowPlacement", "ptr", h, "ptr", wp)
    NumPut("uint", 0, wp, 4), NumPut("uint", 4, wp, 8)
    NumPut("int", cell.l - insM.l, "int", cell.t, "int", cell.r + insM.r, "int", cell.b + insM.b, wp, 28)
    DllCall("SetWindowPlacement", "ptr", h, "ptr", wp)
    Sleep(600)
    rn := RectOf(h), fn := FrameOf(h)
    insN := {l: fn.l - rn.l, t: fn.t - rn.t, r: rn.r - fn.r, b: rn.b - fn.b}
    Out({kind: e.kind, dpi: DllCall("GetDpiForWindow", "ptr", h, "uint"), maxRect: RectStr(rm), maxFrame: RectStr(fm), insMax: InsStr(insM)
        , overhang: InsStr(over), restRect: RectStr(rn), restFrame: RectStr(fn), insNormal: InsStr(insN)
        , diff: (insM.l - insN.l) "/" (insM.t - insN.t) "/" (insM.r - insN.r) "/" (insM.b - insN.b)})
}
