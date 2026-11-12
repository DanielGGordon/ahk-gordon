#Requires AutoHotkey v2.0
#SingleInstance Off
; virtprobe.ahk -- where a DPI-virtualized (bitmap-stretched) window's pixels really are, against its
; DWM frame (fix round 2). For each cell: snap the window with the library, then read the frame, the
; rect, the window's own logical rect and client size, and the visible extent of its pixels on screen
; over the magenta backdrop (first and last non-backdrop column / row through the window's middle).
;
;   test/vm.sh run virtprobe.ahk <kind> cells [corner=N] [border=RRGGBB]
;       snap through the library to the verifier's layouts; prints the search's tries (Snap.Trace)
;   test/vm.sh run virtprobe.ahk <kind> sweep [x] [w0] [w1]      raw SetWindowPos, frame widths w0..w1 at x
;   test/vm.sh run virtprobe.ahk <kind> logical [wide | x,w0-w1,y,h0-h1] [corner=N]
;       move in the window's own logical coordinates over a grid of sizes; pipe into test/holemap.py
;   test/vm.sh run virtprobe.ahk <kind> arranged                 Windows' own Win+Left, for comparison
;   corner=N sets DWMWA_WINDOW_CORNER_PREFERENCE (1 = square) for the run; border= sets DWMWA_BORDER_COLOR
#Include lib\winprobe.ahk
#Include ..\lib\snap.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)

kind := A_Args.Length >= 1 ? A_Args[1] : "gui-unaware"
mode := A_Args.Length >= 2 ? A_Args[2] : "cells"
hwnd := 0
for e in ReadRegistry()
    if e.kind = kind
        hwnd := e.hwnd
if !hwnd {
    Say("no window of kind " kind)
    ExitApp(1)
}
Snap.Notify := "off"
CORNER := ""                    ; corner= argument: set DWMWA_WINDOW_CORNER_PREFERENCE to this before measuring
for a in A_Args
    if SubStr(a, 1, 7) = "corner="
        CORNER := Integer(SubStr(a, 8))
BORDER := ""
for a in A_Args
    if SubStr(a, 1, 7) = "border="
        BORDER := Integer("0x" SubStr(a, 8))
if BORDER != ""
    DwmSetInt(hwnd, 34, BORDER)
if CORNER != "" {
    Snap.SquareCorners := false
    DwmSetInt(hwnd, 33, CORNER)
}
EnsureBackdrop()
RaiseOverBackdrop([hwnd], true)
wa := WorkAreaOf().wa

; the window's own (logical) rect: GetWindowRect from a thread with the window's awareness
LogicalRect(h) {
    old := DllCall("SetThreadDpiAwarenessContext", "ptr", -1, "ptr")
    r := RectOf(h)
    DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
    return r
}

ClientSize(h) {
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "ptr", h, "ptr", rc)
    return NumGet(rc, 8, "int") "x" NumGet(rc, 12, "int")
}

; first / last non-backdrop pixel along the middle row and column of the frame
Visible(fr) {
    g := ScreenGrab(fr.l - 6, fr.t - 6, fr.w + 12, fr.h + 12)
    cy := fr.t + fr.h // 2, cx := fr.l + fr.w // 2
    l := "", r := "", t := "", b := ""
    x := fr.l - 6
    while x < fr.r + 6 {
        if !IsBackdrop(Px(g, x, cy)) {
            if l = ""
                l := x
            r := x + 1
        }
        x++
    }
    y := fr.t - 6
    while y < fr.b + 6 {
        if !IsBackdrop(Px(g, cx, y)) {
            if t = ""
                t := y
            b := y + 1
        }
        y++
    }
    ; the column just inside the right frame edge, colour list, for the record
    ; the pixels across each frame edge: 4 inside, then 3 outside (edge = between the 4th and 5th)
    E(side) {
        s := ""
        loop 7 {
            d := A_Index - 5
            p := side = "l" ? Px(g, fr.l + d, cy) : side = "r" ? Px(g, fr.r + d, cy) : side = "t" ? Px(g, cx, fr.t + d) : Px(g, cx, fr.b + d)
            s .= (A_Index = 5 ? "| " : "") Format("{:06X} ", p)
        }
        return RTrim(s)
    }
    return {l: l, t: t, r: r, b: b, w: r - l, h: b - t, right: "L " E("l") " R " E("r") " B " E("b")}
}

Report(tag, extra := "", short := false) {
    Sleep(short ? 120 : 250)
    fr := FrameOf(hwnd), rc := RectOf(hwnd), lg := LogicalRect(hwnd), v := Visible(fr)
    Out({tag: tag, frame: RectStr(fr), rect: RectStr(rc), logical: RectStr(lg), client: ClientSize(hwnd)
        , visible: v.l "," v.t " " v.w "x" v.h, visErr: (fr.l - v.l) "/" (fr.t - v.t) "/" (v.r - fr.r) "/" (v.b - fr.b)
        , rightPx: v.right, extra: extra " t37=" DwmGetInt(hwnd, 37) " dpi=" DllCall("GetDpiForWindow", "ptr", hwnd, "uint")})
}

if mode = "cells" {
    for name in ["LeftHalf", "LeftThird", "CenterThird", "RightThird", "TopLeftSixth", "BottomCenterSixth", "CenterHalf"
        , "LeftFourth", "RightFourth", "TopLeftQuarter", "LeftTwoThirds", "TopThird", "MiddleThird"] {
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 200, "int", 150, "int", 700, "int", 500, "uint", 0x0014)
        Sleep(80)
        Snap.Trace := []
        r := Snap.Layout(name, hwnd)
        for line in Snap.Trace
            Say("  " line)
        Report(name, r.status " " r.corners " ms " r.ms " moves " r.moves " cell " RectStr(r.cell) " err " (IsObject(r.err) ? InsStr(r.err) : ""))
    }
} else if mode = "sweep" {
    old := Win32.EnterPhysical()
    ins := Win32.InsetsOf(hwnd)
    Win32.LeavePhysical(old)
    x0 := A_Args.Length >= 3 ? Integer(A_Args[3]) : 0
    w0 := A_Args.Length >= 4 ? Integer(A_Args[4]) : 600
    w1 := A_Args.Length >= 5 ? Integer(A_Args[5]) : 660
    w := w0
    while w <= w1 {
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", x0 - ins.l, "int", 100 - ins.t, "int", w + ins.l + ins.r, "int", 500 + ins.t + ins.b, "uint", 0x0014)
        Report("req x" x0 " w" w)
        w++
    }
}
else if mode = "arranged" {
    ; Windows' own snap (Win+Left), for comparison: does its square-cornered window show the same line?
    WinActivate(hwnd), WinWaitActive(hwnd, , 2)
    SendEvent("#{Left}")
    Sleep(900)
    SendEvent("{Esc}")
    Sleep(300)
    RaiseOverBackdrop([hwnd], true)
    Report("arranged", "arranged " IsArranged(hwnd) " attr33 " DwmGetInt(hwnd, 33) " attr37 " DwmGetInt(hwnd, 37))
    EnsureRestored(hwnd)
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 300, "int", 200, "int", 1400, "int", 900, "uint", 0x0014)
    RaiseOverBackdrop([hwnd], true)
    Report("floating", "attr33 " DwmGetInt(hwnd, 33) " attr37 " DwmGetInt(hwnd, 37))
} else if mode = "logical" {
    ; move the window in its own logical coordinates (from an unaware thread): x, y in {even, odd}, w, h in {even, odd}
    xs := [418, 419], ws := [440, 441], ys := [66, 67], hs := [340, 341]
    if A_Args.Length >= 3 && A_Args[3] = "wide"
        xs := [419], ws := [440, 441, 442, 443], ys := [67], hs := [340, 341, 342, 343]
    else if A_Args.Length >= 3 && RegExMatch(A_Args[3], "^(\d+),(\d+)-(\d+),(\d+),(\d+)-(\d+)$", &mm) {
        xs := [Integer(mm[1])], ys := [Integer(mm[4])], ws := [], hs := []
        loop Integer(mm[3]) - Integer(mm[2]) + 1
            ws.Push(Integer(mm[2]) + A_Index - 1)
        loop Integer(mm[6]) - Integer(mm[5]) + 1
            hs.Push(Integer(mm[5]) + A_Index - 1)
    }
    for lx in xs
        for lw in ws
            for ly in ys
                for lh in hs {
                    old := DllCall("SetThreadDpiAwarenessContext", "ptr", -1, "ptr")
                    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", lx, "int", ly, "int", lw, "int", lh, "uint", 0x0014)
                    DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
                    Report("log x" lx " w" lw " y" ly " h" lh, , true)
                }
}
if CORNER != ""
    DwmSetInt(hwnd, 33, 0)
if BORDER != ""
    DwmSetInt(hwnd, 34, 0xFFFFFFFF)
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(0)
