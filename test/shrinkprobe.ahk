#Requires AutoHotkey v2.0
#SingleInstance Off
; shrinkprobe.ahk -- where a bitmap-SHRUNK window's pixels really are (fix round 3): a window whose own
; DPI is above its monitor's (a system-aware app opened at 150% after the scale went down to 125%, or on
; a second monitor with a lower scale). Windows scales its bitmap down; this reads, over the magenta
; backdrop, the first and last painted column / row through the middle of the window and prints them
; next to the DWM frame and the rect, so the library's model of the painted extent can be checked.
;
;   test/vm.sh run shrinkprobe.ahk <kind> logical  x0-x1 w0-w1 [y h]   move in the window's own (logical)
;       coordinates over a grid of left edges and widths (the vertical axis the same with y-sweep)
;   test/vm.sh run shrinkprobe.ahk <kind> ylogical y0-y1 h0-h1 [x w]
;   test/vm.sh run shrinkprobe.ahk <kind> phys x0-x1 w0-w1 [y h]       the same in physical rect requests
;   test/vm.sh run shrinkprobe.ahk <kind> model                        compare Snap._PaintedFrame with the screen
;       over 40 random physical rects inside the work area; prints the mismatches
;   test/vm.sh run shrinkprobe.ahk <kind> cells [Name,Name...]        snap through the library (default: all 28
;       layouts) and compare the painted extent with the cell (work-area edges: only what is on screen)
;   Ranges are "120-131", or "-12..-7" for negative numbers.
;   corner=N sets DWMWA_WINDOW_CORNER_PREFERENCE (1 = square) for the run
; Output: one JSON line per position: logical rect, physical rect, frame, painted extent (`paint`) and
; paint - frame per side (`pe`, + = paint sticks out of the frame, - = desktop inside the frame).
#Include lib\winprobe.ahk
#Include ..\lib\snap.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)

kind := A_Args.Length >= 1 ? A_Args[1] : "gui-resize"
mode := A_Args.Length >= 2 ? A_Args[2] : "logical"
hwnd := 0
for e in ReadRegistry()
    if e.kind = kind
        hwnd := e.hwnd
if !hwnd {
    Say("no window of kind " kind)
    ExitApp(1)
}
for a in A_Args
    if SubStr(a, 1, 7) = "corner="
        DwmSetInt(hwnd, 33, Integer(SubStr(a, 8)))
EnsureRestored(hwnd)
EnsureBackdrop()
RaiseOverBackdrop([hwnd], true)
WCTX := DllCall("GetWindowDpiAwarenessContext", "ptr", hwnd, "ptr")
WDPI := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
MDPI := Win32.MonitorDpi(Win32.MonitorOfWindow(hwnd))
Say("kind " kind " windowDpi " WDPI " monitorDpi " MDPI)

Range(s) {                       ; "120-131" or "-12..-7"
    a := StrSplit(s, InStr(s, "..") ? ".." : "-"), out := []
    loop Integer(a[a.Length]) - Integer(a[1]) + 1
        out.Push(Integer(a[1]) + A_Index - 1)
    return out
}

; the window's own (logical) rect: GetWindowRect from a thread in the window's awareness context
LogicalRect(h) {
    old := DllCall("SetThreadDpiAwarenessContext", "ptr", WCTX, "ptr")
    r := RectOf(h)
    DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
    return r
}

LogicalMove(x, y, w, h) {
    old := DllCall("SetThreadDpiAwarenessContext", "ptr", WCTX, "ptr")
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", x, "int", y, "int", w, "int", h, "uint", 0x0014)
    DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
}

; first / last painted (not backdrop) pixel along the middle row and column of the frame, at three rows;
; a pixel outside the work area counts as backdrop (off screen, or under the taskbar)
Painted(fr) {
    static wa := WorkAreaOf().wa
    P(g, x, y) => x < wa.l || y < wa.t || x >= wa.r || y >= wa.b ? 0xFF00FF : Px(g, x, y)
    g := ScreenGrab(fr.l - 6, fr.t - 6, fr.w + 12, fr.h + 12)
    res := {l: "", r: "", t: "", b: ""}
    for f in [1, 2, 3] {
        cy := fr.t + fr.h * f // 4, cx := fr.l + fr.w * f // 4
        l := "", r := "", t := "", b := ""
        x := fr.l - 6
        while x < fr.r + 6 {
            if !IsBackdrop(P(g, x, cy)) {
                if l = ""
                    l := x
                r := x + 1
            }
            x++
        }
        y := fr.t - 6
        while y < fr.b + 6 {
            if !IsBackdrop(P(g, cx, y)) {
                if t = ""
                    t := y
                b := y + 1
            }
            y++
        }
        ; keep the innermost value over the three samples (a hole anywhere along the edge counts)
        res.l := res.l = "" ? l : Max(res.l, l), res.r := res.r = "" ? r : Min(res.r, r)
        res.t := res.t = "" ? t : Max(res.t, t), res.b := res.b = "" ? b : Min(res.b, b)
    }
    ; the pixels across the left and right frame edge at the middle row: 2 outside, 6 inside
    cy := fr.t + fr.h // 2, sl := "", sr := ""
    loop 8 {
        d := A_Index - 3
        sl .= Format("{:06X}", Px(g, fr.l + d, cy)) (d = -1 ? " | " : " ")
        sr .= Format("{:06X}", Px(g, fr.r - 1 - d, cy)) (d = -1 ? " | " : " ")
    }
    res.strip := "L " RTrim(sl) " R " RTrim(sr)
    return res
}

Report(tag) {
    Sleep(110)
    fr := FrameOf(hwnd), rc := RectOf(hwnd), lg := LogicalRect(hwnd), p := Painted(fr)
    old := Win32.EnterPhysical()
    model := Snap._PaintedFrame(hwnd, fr, rc)
    Win32.LeavePhysical(old)
    Out({tag: tag, logical: lg.l "," lg.t "," lg.r "," lg.b, rect: rc.l "," rc.t "," rc.r "," rc.b
        , frame: fr.l "," fr.t "," fr.r "," fr.b, paint: p.l "," p.t "," p.r "," p.b
        , pe: (fr.l - p.l) "/" (fr.t - p.t) "/" (p.r - fr.r) "/" (p.b - fr.b)
        , model: model.l "," model.t "," model.r "," model.b
        , strip: p.strip, modelOk: model.l = p.l && model.t = p.t && model.r = p.r && model.b = p.b})
    return {fr: fr, p: p, model: model}
}

if mode = "logical" || mode = "ylogical" || mode = "phys" {
    r1 := Range(A_Args.Length >= 3 ? A_Args[3] : "120-131")
    r2 := Range(A_Args.Length >= 4 ? A_Args[4] : "600-611")
    fixA := A_Args.Length >= 5 && IsInteger(A_Args[5]) ? Integer(A_Args[5]) : 120
    fixB := A_Args.Length >= 6 && IsInteger(A_Args[6]) ? Integer(A_Args[6]) : 500
    for a in r1
        for b in r2 {
            if mode = "logical"
                LogicalMove(a, fixA, b, fixB)
            else if mode = "ylogical"
                LogicalMove(fixA, a, fixB, b)
            else {
                old := Win32.EnterPhysical()
                DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", a, "int", fixA, "int", b, "int", fixB, "uint", 0x0014)
                Win32.LeavePhysical(old)
            }
            Report(mode " " a " " b)
        }
} else if mode = "cells" {
    ; snap through the library to every layout of the table from a floating start; paint against the cell
    names := A_Args.Length >= 3 && !InStr(A_Args[3], "=") ? StrSplit(A_Args[3], ",") : []
    if !names.Length
        for L in Snap.Layouts
            names.Push(L.name)
    for name in names {
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 200, "int", 150, "int", 760, "int", 520, "uint", 0x0014)
        Sleep(80)
        r := Snap.Layout(name, hwnd)
        RaiseOverBackdrop([hwnd], true)
        x := Report("cell " name)
        c := r.cell, p := x.p
        Out({cell: name, status: r.status, err: IsObject(r.err) ? r.err.l "/" r.err.t "/" r.err.r "/" r.err.b : ""
            , paintErr: (c.l - p.l) "/" (c.t - p.t) "/" (p.r - c.r) "/" (p.b - c.b), ms: r.ms, moves: r.moves, corners: r.corners})
    }
} else if mode = "model" {
    bad := 0, n := 0
    loop 40 {
        ; inside the work area with a margin: the paint scan treats anything outside it as backdrop
        wa := WorkAreaOf().wa
        x := Random(wa.l + 40, wa.l + 300), y := Random(wa.t + 40, wa.t + 150)
        w := Random(300, wa.r - 40 - x), h := Random(250, wa.b - 40 - y)
        old := Win32.EnterPhysical()
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", x, "int", y, "int", w, "int", h, "uint", 0x0014)
        Win32.LeavePhysical(old)
        r := Report("model " x "," y " " w "x" h)
        n++
        if !(r.model.l = r.p.l && r.model.t = r.p.t && r.model.r = r.p.r && r.model.b = r.p.b)
            bad++
    }
    Out({modelChecked: n, mismatches: bad})
}
for a in A_Args
    if SubStr(a, 1, 7) = "corner="
        DwmSetInt(hwnd, 33, 0)
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(0)
