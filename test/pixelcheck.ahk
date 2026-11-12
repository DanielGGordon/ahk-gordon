#Requires AutoHotkey v2.0
; pixelcheck.ahk -- check the DWM frame against the pixels really on screen, and test the DWM
; attributes that could square the corners or remove the border of another process's window.
;
;   test/vm.sh run pixelcheck.ahk [arranged] [kind ...]
;
; "arranged" first snaps each window with Win+Left, so it is measured in the state Windows' own snap
; leaves behind (IsWindowArranged = 1: square corners, opaque border). Default is the floating state.
;
; Per window: put it alone over the magenta backdrop at a known frame, grab the screen, and scan each
; side from outside inwards for the first pixel that is not backdrop. edgeOffset 0 on every side means
; the first window pixel sits exactly on the DWM frame edge (left/top) and the last one exactly on
; frame.right-1 / frame.bottom-1. Positive = window paints outside the frame, negative = frame edge is empty.
; A PNG of each window goes to C:\ahk-gordon\out\px-<kind>.png (pull with test/vm.sh pull).
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)

only := [], wantArranged := false
for a in A_Args {
    if a = "arranged"
        wantArranged := true
    else
        only.Push(a)
}
wins := ReadRegistry(only)
WA := WorkAreaOf().wa
DirCreate("C:\ahk-gordon\out")
bd := EnsureBackdrop()
PAD := 30
T := {x: WA.l + 300, y: WA.t + 120, w: 640, h: 420}

for e in wins {
    hwnd := e.hwnd
    try {
        EnsureRestored(hwnd)
        if wantArranged {
            WinActivate(hwnd)
            WinWaitActive(hwnd, , 2)
            SendEvent("#{Left}")
            Sleep(900)
            SendEvent("{Esc}")
            Sleep(300)
        }
        m := MoveFrame(hwnd, T.x, T.y, T.w, T.h)
        RaiseOverBackdrop([hwnd], true)
        Sleep(500)
        f := FrameOf(hwnd)
        o := {kind: e.kind, test: "pixels", arranged: IsArranged(hwnd), frame: RectStr(f), moveOk: m.ok, insets: InsStr(InsetsOf(hwnd))}
        o.cornerTL := CornerMap(ScreenGrab(f.l, f.t, 10, 10), f)

        g := Grab(f)
        o.activeEdge := EdgeOffsets(g, f)
        o.activeCornerHoles := CornerHoles(g, f)
        o.strips := Strips(g, f)
        SaveScreenPng("C:\ahk-gordon\out\px-" e.kind ".png", f.l - PAD, f.t - PAD, f.w + 2 * PAD, f.h + 2 * PAD)

        ; inactive: activate the backdrop's owner instead (the backdrop itself never takes focus)
        WinActivate("ahk_class Shell_TrayWnd")
        Sleep(400)
        g := Grab(f)
        o.inactiveEdge := EdgeOffsets(g, f)
        o.inactiveCornerHoles := CornerHoles(g, f)
        o.inactiveStrips := Strips(g, f)

        ; DWMWA_WINDOW_CORNER_PREFERENCE (33) = DWMWCP_DONOTROUND (1) on this (usually foreign) window
        o.cornerGetBefore := DwmGetInt(hwnd, 33)
        o.cornerSetHr := DwmSetInt(hwnd, 33, 1)
        Sleep(350)
        g := Grab(f)
        o.squaredCornerHoles := CornerHoles(g, f)
        o.squaredEdge := EdgeOffsets(g, f)
        o.squaredFrame := RectStr(FrameOf(hwnd)), o.squaredInsets := InsStr(InsetsOf(hwnd))
        SaveScreenPng("C:\ahk-gordon\out\px-" e.kind "-square.png", f.l - PAD, f.t - PAD, f.w + 2 * PAD, f.h + 2 * PAD)
        o.cornerGet := DwmGetInt(hwnd, 33)

        ; DWMWA_BORDER_COLOR (34) = DWMWA_COLOR_NONE: does the 1 px border go away?
        o.borderNoneHr := DwmSetInt(hwnd, 34, 0xFFFFFFFE)
        Sleep(350)
        g := Grab(f)
        o.noBorderStrips := Strips(g, f)
        o.noBorderEdge := EdgeOffsets(g, f)
        o.borderDefaultHr := DwmSetInt(hwnd, 34, 0xFFFFFFFF)    ; DWMWA_COLOR_DEFAULT

        ; back to the default corner
        o.cornerResetHr := DwmSetInt(hwnd, 33, 0)
        Sleep(350)
        g := Grab(f)
        o.resetCornerHoles := CornerHoles(g, f)
        o.cornerGetAfterReset := DwmGetInt(hwnd, 33)
        Out(o)
    } catch as err {
        Out({kind: e.kind, test: "pixels", error: err.Message " @" err.Line})
    }
}
ExitApp(0)

Grab(f) => ScreenGrab(f.l - PAD, f.t - PAD, f.w + 2 * PAD, f.h + 2 * PAD)

; For each side, at 5 sample lines, the offset of the first non-backdrop pixel relative to the frame edge.
; Returns "l/t/r/b" when all sample lines agree, else lists them.
EdgeOffsets(g, f) {
    res := ""
    for side in ["l", "t", "r", "b"] {
        vals := Map(), list := ""
        for frac in [0.2, 0.35, 0.5, 0.65, 0.8] {
            off := "none"
            if side = "l" || side = "r" {
                y := f.t + Round(f.h * frac)
                loop 2 * PAD {
                    x := side = "l" ? f.l - PAD + A_Index - 1 : f.r - 1 + PAD - (A_Index - 1)
                    if !IsBackdrop(Px(g, x, y)) {
                        off := side = "l" ? f.l - x : x - (f.r - 1)
                        break
                    }
                }
            } else {
                x := f.l + Round(f.w * frac)
                loop 2 * PAD {
                    y := side = "t" ? f.t - PAD + A_Index - 1 : f.b - 1 + PAD - (A_Index - 1)
                    if !IsBackdrop(Px(g, x, y)) {
                        off := side = "t" ? f.t - y : y - (f.b - 1)
                        break
                    }
                }
            }
            vals[off] := 1, list .= (list = "" ? "" : ",") off
        }
        res .= (res = "" ? "" : "/") (vals.Count = 1 ? StrSplit(list, ",")[1] : "[" list "]")
    }
    return res
}

; Backdrop pixels inside the frame, counted in a 16x16 box at each corner: "tl/tr/bl/br".
CornerHoles(g, f) {
    out := ""
    for c in [[f.l, f.t], [f.r - 16, f.t], [f.l, f.b - 16], [f.r - 16, f.b - 16]] {
        n := 0
        loop 16 {
            y := c[2] + A_Index - 1
            loop 16
                n += IsBackdrop(Px(g, c[1] + A_Index - 1, y))
        }
        out .= (out = "" ? "" : "/") n
    }
    return out
}

; The 10x10 block at the top-left corner of the frame as text: # window, . backdrop.
CornerMap(g, f) {
    s := ""
    loop 10 {
        y := f.t + A_Index - 1
        loop 10
            s .= IsBackdrop(Px(g, f.l + A_Index - 1, y)) ? "." : "#"
        s .= " "
    }
    return RTrim(s)
}

; Raw pixels across each edge at the side's midpoint: 5 outside ... | ... 3 inside.
Strips(g, f) {
    o := {}
    ym := f.t + f.h // 2, xm := f.l + f.w // 2
    s := ""
    loop 8
        s .= Hex(Px(g, f.l - 5 + A_Index - 1, ym)) (A_Index = 5 ? " | " : " ")
    o.left := s, s := ""
    loop 8
        s .= Hex(Px(g, f.r + 4 - (A_Index - 1), ym)) (A_Index = 5 ? " | " : " ")
    o.right := s, s := ""
    loop 8
        s .= Hex(Px(g, xm, f.t - 5 + A_Index - 1)) (A_Index = 5 ? " | " : " ")
    o.top := s, s := ""
    loop 8
        s .= Hex(Px(g, xm, f.b + 4 - (A_Index - 1))) (A_Index = 5 ? " | " : " ")
    o.bottom := s
    return o
}
Hex(v) => Format("{:06X}", v)
