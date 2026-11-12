#Requires AutoHotkey v2.0
; probe.ahk -- measure the windows opened by apps.ahk. One JSON line per window per test on stdout.
;
;   test/vm.sh run probe.ahk <test> [kind ...]        kinds default to every registered window; "gui-*" = prefix
;
;   states   insets (rect minus frame per side) restored, maximized, restored again, minimized, Win+Left snapped
;   move     compensated WinMove to four target rectangles: error of pass 1, passes needed, final error
;   minmax   smallest and largest visible frame the window accepts
;   quant    which widths / heights the window accepts in a 21-pixel range (finds character-cell quantisation)
;   settle   how long rect and frame keep changing after WinMove, WinMaximize and WinRestore
;   lattice  which frame edge coordinates the window can land on (12 consecutive left/top/right/bottom
;            edges): DPI-virtualized windows only reach 2 of every 3 pixels at 150%
;   naive    what an uncompensated WinMove to a target leaves as gap per side (the bug being fixed)
;
; All coordinates are physical pixels (the include makes the thread Per-Monitor-V2 aware).
#Include lib\winprobe.ahk

DllCall("winmm\timeBeginPeriod", "uint", 1)      ; 1 ms Sleep granularity for the traces
test := A_Args.Length ? A_Args[1] : ""
only := []
loop A_Args.Length - 1
    only.Push(A_Args[A_Index + 1])
wins := ReadRegistry(only)
if !wins.Length {
    Say("no registered windows: run apps.ahk open first")
    ExitApp(3)
}
WA := WorkAreaOf().wa
Out({test: test, workArea: RectStr(WA), windows: wins.Length})

; shared cell edges, the way the snapper should compute them
Edge(i, n, from, size) => from + Round(i * size / n)
TARGETS := [
    {name: "left-half",    x: WA.l, y: WA.t, w: Edge(1, 2, 0, WA.w), h: WA.h},
    {name: "mid-third",    x: WA.l + Edge(1, 3, 0, WA.w), y: WA.t, w: Edge(2, 3, 0, WA.w) - Edge(1, 3, 0, WA.w), h: WA.h},
    {name: "bottom-right-sixth", x: WA.l + Edge(2, 3, 0, WA.w), y: WA.t + Edge(1, 2, 0, WA.h), w: WA.w - Edge(2, 3, 0, WA.w), h: WA.h - Edge(1, 2, 0, WA.h)},
    {name: "odd-floating", x: WA.l + 333, y: WA.t + 111, w: 517, h: 333},
]
HOME := {x: WA.l + 200, y: WA.t + 100, w: 700, h: 500}

for e in wins {
    hwnd := e.hwnd
    try {
        switch test {
            case "states": TestStates(e.kind, hwnd)
            case "move":   TestMove(e.kind, hwnd)
            case "minmax": TestMinMax(e.kind, hwnd)
            case "quant":  TestQuant(e.kind, hwnd)
            case "settle": TestSettle(e.kind, hwnd)
            case "naive":  TestNaive(e.kind, hwnd)
            case "lattice": TestLattice(e.kind, hwnd)
            default:
                Say("unknown test " test)
                ExitApp(2)
        }
    } catch as err {
        Out({kind: e.kind, test: test, error: err.Message " @" err.Line})
    }
}
ExitApp(0)

Snap(hwnd) {
    f := FrameOf(hwnd), r := RectOf(hwnd)
    return {rect: RectStr(r), frame: RectStr(f), insets: InsStr(InsetsOf(hwnd)), client: RectStr(ClientOf(hwnd))
        , minmax: WinGetMinMax(hwnd), arranged: DllCall("IsWindowArranged", "ptr", hwnd, "int")}
}

; ---------------------------------------------------------------- states
TestStates(kind, hwnd) {
    o := {kind: kind, test: "states", flags: StyleFlags(hwnd)}
    EnsureRestored(hwnd)
    m := MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    o.restored := Snap(hwnd), o.restoredMoveOk := m.ok
    before := FrameOf(hwnd)

    WinMaximize(hwnd)
    WaitSettled(hwnd, 150, 2500)
    o.maximized := Snap(hwnd)
    o.maximized.placement := PlacementOf(hwnd).normal

    WinRestore(hwnd)
    WaitSettled(hwnd, 150, 2500)
    o.restored2 := Snap(hwnd)
    o.restoreReturnsSameFrame := RectEq(before, FrameOf(hwnd))

    WinMinimize(hwnd)
    Sleep(400)
    o.minimized := Snap(hwnd)
    WinRestore(hwnd)
    WaitSettled(hwnd, 150, 2500)
    o.afterMinimize := Snap(hwnd)

    ; Windows' own snap: Win+Left on the active window
    WinActivate(hwnd)
    WinWaitActive(hwnd, , 2)
    SendEvent("#{Left}")
    Sleep(900)
    o.winLeft := Snap(hwnd)
    o.winLeft.placement := PlacementOf(hwnd).normal
    o.winLeft.active := WinActive(hwnd) ? 1 : 0
    SendEvent("{Esc}")       ; dismiss Snap Assist if it opened
    Sleep(300)
    ; can a snapped window be moved exactly, and does it stay "arranged"?
    m := MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    o.moveFromSnapped := {ok: m.ok, passes: m.passes, err: InsStr(m.err), after: Snap(hwnd)}
    Out(o)
}

; ---------------------------------------------------------------- move
TestMove(kind, hwnd) {
    EnsureRestored(hwnd)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    for t in TARGETS {
        want := MkRect(t.x, t.y, t.w, t.h)
        insBefore := InsetsOf(hwnd)
        t0 := QPC()
        MoveFrameOnce(hwnd, t.x, t.y, t.w, t.h, "WinMove", insBefore)
        callMs := QPC() - t0
        f1 := FrameOf(hwnd)                       ; read immediately after the call returns
        fS := WaitSettled(hwnd, 100, 1500)        ; and after it has been quiet for 100 ms
        o := {kind: kind, test: "move", target: t.name, want: RectStr(want), insetsBefore: InsStr(insBefore)
            , callMs: Round(callMs, 1), pass1Immediate: InsStr(RectErr(f1, want)), pass1Settled: InsStr(RectErr(fS, want))
            , pass1Ok: RectEq(fS, want), insetsAfter: InsStr(InsetsOf(hwnd))}
        if !RectEq(fS, want) {
            m := MoveFrame(hwnd, t.x, t.y, t.w, t.h, 4, 100, 1500)
            o.extraPasses := m.passes, o.finalOk := m.ok, o.finalErr := InsStr(m.err), o.finalFrame := RectStr(m.frame)
        } else
            o.extraPasses := 0, o.finalOk := 1, o.finalErr := "0/0/0/0"
        Out(o)
    }
    ; the same middle-third target through SetWindowPos(NOACTIVATE|NOZORDER)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    t := TARGETS[2], want := MkRect(t.x, t.y, t.w, t.h)
    MoveFrameOnce(hwnd, t.x, t.y, t.w, t.h, "SetWindowPos")
    fS := WaitSettled(hwnd, 100, 1500)
    Out({kind: kind, test: "move", target: "mid-third via SetWindowPos", want: RectStr(want), pass1Settled: InsStr(RectErr(fS, want)), pass1Ok: RectEq(fS, want)})
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
}

; ---------------------------------------------------------------- naive
TestNaive(kind, hwnd) {
    EnsureRestored(hwnd)
    t := TARGETS[1], want := MkRect(t.x, t.y, t.w, t.h)
    WinMove(t.x, t.y, t.w, t.h, hwnd)
    f := WaitSettled(hwnd, 100, 1500)
    e := RectErr(f, want)
    ; negative error = the visible frame stops short of the target edge = a visible gap of that many pixels
    Out({kind: kind, test: "naive", target: t.name, want: RectStr(want), frame: RectStr(f)
        , gapLeft: -e.l, gapTop: -e.t, gapRight: -e.r, gapBottom: -e.b})
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
}

; ---------------------------------------------------------------- lattice
; Ask for 12 consecutive coordinates of each edge (the opposite edge fixed) and list got-minus-asked.
TestLattice(kind, hwnd) {
    EnsureRestored(hwnd)
    L := WA.l + 300, T := WA.t + 150, R := L + 600, B := T + 420
    res := {kind: kind, test: "lattice", windowDpi: DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
        , awareness: DllCall("GetAwarenessFromDpiAwarenessContext", "ptr", DllCall("GetWindowDpiAwarenessContext", "ptr", hwnd, "ptr"), "int")}
    for side in ["left", "top", "right", "bottom"] {
        s := "", miss := 0
        loop 12 {
            d := A_Index - 1
            l := L + (side = "left" ? d : 0), t := T + (side = "top" ? d : 0)
            r := R + (side = "right" ? d : 0), b := B + (side = "bottom" ? d : 0)
            MoveFrameOnce(hwnd, l, t, r - l, b - t)
            f := WaitSettled(hwnd, 90, 800)
            got := side = "left" ? f.l - l : side = "top" ? f.t - t : side = "right" ? f.r - r : f.b - b
            s .= (s = "" ? "" : " ") got, miss += got != 0
        }
        res.%side% := s, res.%side "Missed"% := miss
    }
    res.insets := InsStr(InsetsOf(hwnd))
    Out(res)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
}

; ---------------------------------------------------------------- minmax
TestMinMax(kind, hwnd) {
    EnsureRestored(hwnd)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    MoveFrameOnce(hwnd, WA.l + 300, WA.t + 200, 40, 20)
    fMin := WaitSettled(hwnd, 150, 1500)
    insMin := InsetsOf(hwnd)
    MoveFrameOnce(hwnd, WA.l, WA.t, 4000, 3000)
    fMax := WaitSettled(hwnd, 150, 1500)
    insMax := InsetsOf(hwnd)
    m := MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    Out({kind: kind, test: "minmax", minFrame: fMin.w "x" fMin.h, minFramePos: fMin.l "," fMin.t, insetsAtMin: InsStr(insMin)
        , maxFrame: fMax.w "x" fMax.h, insetsAtMax: InsStr(insMax), homeOk: m.ok, homeFrame: RectStr(m.frame)})
}

; ---------------------------------------------------------------- quant
TestQuant(kind, hwnd) {
    EnsureRestored(hwnd)
    bx := WA.l + 100, by := WA.t + 100, bw := 600, bh := 400
    MoveFrame(hwnd, bx, by, bw, bh)
    ws := "", hs := "", wMiss := 0, hMiss := 0, posMiss := 0
    loop 21 {
        w := bw + A_Index - 1
        MoveFrameOnce(hwnd, bx, by, w, bh)
        f := WaitSettled(hwnd, 90, 800)
        ws .= (ws = "" ? "" : " ") (f.w - w)
        wMiss += f.w != w
        posMiss += (f.l != bx || f.t != by)
    }
    loop 21 {
        h := bh + A_Index - 1
        MoveFrameOnce(hwnd, bx, by, bw, h)
        f := WaitSettled(hwnd, 90, 800)
        hs .= (hs = "" ? "" : " ") (f.h - h)
        hMiss += f.h != h
        posMiss += (f.l != bx || f.t != by)
    }
    Out({kind: kind, test: "quant", askedW: bw ".." (bw + 20), gotMinusAskedW: ws, widthsRefused: wMiss
        , askedH: bh ".." (bh + 20), gotMinusAskedH: hs, heightsRefused: hMiss, positionMisses: posMiss})
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
}

; ---------------------------------------------------------------- settle
TestSettle(kind, hwnd) {
    EnsureRestored(hwnd)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
    Sleep(200)
    o := {kind: kind, test: "settle"}
    t := TARGETS[1]
    t0 := QPC()
    MoveFrameOnce(hwnd, t.x, t.y, t.w, t.h)
    callMs := QPC() - t0
    tr := Trace(hwnd, 1200, 2)
    o.move := {callMs: Round(callMs, 1), changesAfterReturn: tr.Length - 1, lastChangeMs: tr[tr.Length].ms, final: tr[tr.Length].frame, trace: TraceStr(tr)}

    t0 := QPC()
    WinMaximize(hwnd)
    callMs := QPC() - t0
    tr := Trace(hwnd, 1500, 2)
    o.maximize := {callMs: Round(callMs, 1), changesAfterReturn: tr.Length - 1, lastChangeMs: tr[tr.Length].ms, final: tr[tr.Length].frame, trace: TraceStr(tr)}

    t0 := QPC()
    WinRestore(hwnd)
    callMs := QPC() - t0
    tr := Trace(hwnd, 1500, 2)
    o.restore := {callMs: Round(callMs, 1), changesAfterReturn: tr.Length - 1, lastChangeMs: tr[tr.Length].ms, final: tr[tr.Length].frame, trace: TraceStr(tr)}

    ; restore immediately followed by a compensated move: does the move survive the restore animation?
    WinMaximize(hwnd)
    WaitSettled(hwnd, 200, 2500)
    WinRestore(hwnd)
    t := TARGETS[4], want := MkRect(t.x, t.y, t.w, t.h)
    MoveFrameOnce(hwnd, t.x, t.y, t.w, t.h)
    f0 := FrameOf(hwnd)
    tr := Trace(hwnd, 1500, 2)
    fEnd := FrameOf(hwnd)
    o.restoreThenMove := {immediateOk: RectEq(f0, want), endOk: RectEq(fEnd, want), endErr: InsStr(RectErr(fEnd, want))
        , changesAfterReturn: tr.Length - 1, lastChangeMs: tr[tr.Length].ms, trace: TraceStr(tr)}
    Out(o)
    MoveFrame(hwnd, HOME.x, HOME.y, HOME.w, HOME.h)
}

TraceStr(tr) {
    s := ""
    for i, x in tr {
        if i > 8 {
            s .= " ...(" tr.Length " changes)"
            break
        }
        s .= (s = "" ? "" : " | ") x.ms "ms F[" x.frame "] R[" x.rect "]"
    }
    return s
}
