#Requires AutoHotkey v2.0
#SingleInstance Off
; snap-test.ahk -- the test harness of lib\snap.ahk: numbered scenarios of docs/design.md section 11.
;
;   test/vm.sh run snap-test.ahk <ids> [display=D1] [noshots]
;       ids: one scenario (8), a list (4,5,7,8,29), "all" (every scenario this display runs, see
;       PLAN below) or "tiling" (4 5 6 7 8 9 10 29). Prints one JSON line per snap, one per measured
;       layout (gap / overlap per shared edge and per work-area edge) and one summary per scenario.
;       Exit code 1 when any criterion failed.
;   test/vm.sh bg  snap-test.ahk <id> show[=<step>] [backdrop[=green]]
;       run one tiling scenario up to layout step <step> (default 1), then KEEP the windows there,
;       snapped, and keep this process alive (the windows stay square-cornered while it lives) so a
;       tester can take screenshots (test/vm.sh shot <name>). Without `backdrop` the real desktop is
;       behind them; with it the loud magenta (or green) backdrop.
;       border=RRGGBB also gives the snapped windows that opaque border colour (Snap.BorderColor), so
;       the 2 px seam between two windows is not tinted by what is behind them.
;   kinds=a+b+c   (scenarios 14 only) restrict the window kinds, for debugging
;   test/vm.sh run snap-test.ahk stop      end a `show` run the normal way (corners restored)
;
; Windows come from apps.ahk (C:\ahk-gordon\run\windows.tsv); missing kinds are opened on demand.
; Screenshots of every measured layout: C:\ahk-gordon\out\<display>-s<id>-<step>.png and -green.png.
#Include lib\winprobe.ahk
#Include ..\lib\snap.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
CoordMode("Mouse", "Screen")
SetKeyDelay(-1, -1)

OUTDIR := "C:\ahk-gordon\out"
RUNDIR := "C:\ahk-gordon\run"
DirCreate(OUTDIR), DirCreate(RUNDIR)

; which scenarios "all" runs on which display (docs/design.md section 11; 29 = the centre-half layout,
; 30 = opaque seams, 31 = oversized windows in centre cells, 33 = a bitmap-stretched window tiled with
; others, measured on screen). 21 / 21b (un-snap, restore on exit) and
; 22 / 32 (virtualized windows) each need a process of their own or a prepared display: test/run-all.sh
; runs them separately.
PLAN := Map(
    "D1", [1, 2, 4, 5, 6, 7, 8, 9, 10, 29, 30, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 24, 25, 31],
    "D2", [4, 5, 6, 7, 8, 9, 10, 29, 31],
    "D3", [4, 5, 7, 8, 29, 23, 31, 33],
    "D4", [4, 5, 7, 8, 9, 29, 13, 14, 23, 25, 31, 33, "33c"],
    "D5", [4, 5, 6, 7, 8, 9, 10, 29, 14, 31]
)
TILING := [4, 5, 6, 7, 8, 9, 10, 29]

; app mixes, in cell order
M1 := ["notepad", "explorer", "conhost", "vscode", "win32", "regedit"]
M2 := ["edge", "terminal", "calc", "notepad", "explorer", "regedit"]
M3 := ["regedit", "gui-resize", "gui-nocaption-resize", "gui-pmv2", "conhost", "notepad"]
M4 := ["edge", "terminal", "vscode", "explorer"]          ; Chromium, Terminal, Electron, Explorer: fit halves and quarters

; ---------------------------------------------------------------- arguments
ONLY_KINDS := ""
DISPLAY := "D1", SHOW_STEP := 0, SHOW_BORDER := "", SHOW_BACKDROP := "", SHOTS := true, ids := []
for a in A_Args {
    if a = "stop" {
        StopShow()
        ExitApp(0)
    } else if SubStr(a, 1, 8) = "display="
        DISPLAY := SubStr(a, 9)
    else if a = "show"
        SHOW_STEP := 1
    else if SubStr(a, 1, 5) = "show="
        SHOW_STEP := Integer(SubStr(a, 6))
    else if a = "backdrop"
        SHOW_BACKDROP := BACKDROP_MAGENTA
    else if a = "backdrop=green"
        SHOW_BACKDROP := BACKDROP_GREEN
    else if SubStr(a, 1, 7) = "border="
        SHOW_BORDER := Integer("0x" SubStr(a, 8))
    else if SubStr(a, 1, 6) = "kinds="
        ONLY_KINDS := StrSplit(SubStr(a, 7), "+")
    else if a = "noshots"
        SHOTS := false
    else if a = "all"
        ids := PLAN.Has(DISPLAY) ? PLAN[DISPLAY] : []
    else if a = "tiling"
        ids := TILING
    else
        for x in StrSplit(a, ",")
            ids.Push(x)
}
; "all" before "display=" on the command line
for a in A_Args
    if a = "all"
        ids := PLAN.Has(DISPLAY) ? PLAN[DISPLAY] : []
if !ids.Length {
    Say("usage: snap-test.ahk <id[,id...]|all|tiling> [display=D1..D5] [noshots] | <id> show[=step] [backdrop] | stop")
    ExitApp(2)
}
if SHOW_STEP
    StopShow()

; ---------------------------------------------------------------- run
Snap.Notify := "off"
Snap.LogFile := OUTDIR "\snaplog-" DISPLAY ".jsonl"
KIND_MS := Map()            ; kind -> [ms...] of every snap in this run
FAILED := []
FAILS := []                 ; failures of the scenario being run
SC := "", HELD := false

for id in ids {
    SC := String(id), FAILS := []
    ResetSettings()
    fn := "Sc" StrReplace(SC, "b", "B")
    t0 := A_TickCount
    try {
        %fn%()
    } catch as e {
        Fail("error: " e.Message " at " e.What " line " e.Line)
    }
    if SHOW_STEP && !HELD
        Hold()
    Out({scenario: SC, display: DISPLAY, pass: FAILS.Length = 0, fails: FAILS.Length, firstFails: FirstFails(), seconds: Round((A_TickCount - t0) / 1000, 1)})
    if FAILS.Length
        FAILED.Push(SC)
}
for kind, list in KIND_MS
    Out({timing: kind, display: DISPLAY, snaps: list.Length, medianMs: Median(list), worstMs: Max(list*)})
Out({summary: "snap-test", display: DISPLAY, scenarios: ids.Length, pass: FAILED.Length = 0, failed: JoinA(FAILED)})
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(FAILED.Length ? 1 : 0)

; ================================================================ framework

ResetSettings() {
    Snap.UnsnapAll()
    Snap.SquareCorners := true, Snap.BorderColor := SHOW_BORDER, Snap.Animate := false, Snap.ForceSize := false
    Snap.Notify := "off"
}

Fail(msg) {
    FAILS.Push(msg)
    Out({scenario: SC, FAIL: msg})
}

Check(cond, msg) {
    if !cond
        Fail(msg)
    return cond
}

FirstFails() {
    s := ""
    for i, f in FAILS
        if i <= 3
            s .= (s = "" ? "" : " || ") f
    return s
}

Median(list) {
    if !list.Length
        return 0
    a := list.Clone()
    SortNum(a)
    n := a.Length
    return Round(Mod(n, 2) ? a[(n + 1) // 2] : (a[n // 2] + a[n // 2 + 1]) / 2, 2)
}

SortNum(a) {
    loop a.Length - 1 {
        i := A_Index + 1, v := a[i], k := i - 1
        while k >= 1 && a[k] > v
            a[k + 1] := a[k], k--
        a[k + 1] := v
    }
}

JoinA(arr, sep := ",") {
    s := ""
    for v in arr
        s .= (A_Index = 1 ? "" : sep) v
    return s
}

RegMap() {
    m := Map()
    for e in ReadRegistry()
        m[e.kind] := e.hwnd
    return m
}

; open the kinds that are not open yet; returns kind -> hwnd for all registered windows
NeedKinds(kinds) {
    have := RegMap(), miss := ""
    for k in kinds
        if !have.Has(k) && !InStr(miss " ", " " k " ")
            miss .= " " k
    if miss != "" {
        log := RUNDIR "\apps-open.log"
        try FileDelete(log)
        RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open' miss ' > "' log '" 2>&1"', , "Hide")
        have := RegMap()
        for k in kinds
            if !have.Has(k)
                Fail("could not open kind " k ": " (FileExist(log) ? StrReplace(FileRead(log), "`n", " ") : ""))
    }
    return have
}

WorkArea() => WorkAreaOf().wa

; the expected cell, computed here independently of the library: edge i of n = start + floor(i * len / n)
ExpectCell(wa, cols, rows, col, row, cs := 1, rs := 1) {
    X(i) => wa.l + Floor(i * wa.w / cols)
    Y(i) => wa.t + Floor(i * wa.h / rows)
    return MkRect(X(col - 1), Y(row - 1), X(col - 1 + cs) - X(col - 1), Y(row - 1 + rs) - Y(row - 1))
}

LayoutCell(wa, name) {
    L := Snap.LayoutIndex[name]
    return ExpectCell(wa, L.cols, L.rows, L.col, L.row, L.colSpan, L.rowSpan)
}

; a plain floating window somewhere that is not its cell (test code: WinRestore is fine here)
PutFloating(hwnd, i := 0) {
    if WinGetMinMax(hwnd) != 0 || IsArranged(hwnd)
        EnsureRestored(hwnd)
    wa := WorkArea()
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", wa.l + 90 + 37 * i, "int", wa.t + 50 + 29 * i, "int", 760, "int", 520, "uint", 0x0014)
}

; Snap one window through the library; `what` = layout name, or [cols, rows, col, row, cs, rs].
; Records the time, prints the line, checks the time budget. Returns the result with .callMs and .want.
DoSnap(step, kind, hwnd, what, viaHelper := false) {
    t0 := QPC()
    if what is String
        r := viaHelper ? %"Snap" what%(hwnd) : Snap.Layout(what, hwnd)
    else
        r := Snap.ToCell(what[1], what[2], what[3], what[4], what[5], what[6], hwnd)
    callMs := Round(QPC() - t0, 2)
    r.callMs := callMs
    r.dwm := FrameOf(hwnd)               ; the DWM frame right after the call, for the late-change check
    if !KIND_MS.Has(kind)
        KIND_MS[kind] := []
    KIND_MS[kind].Push(callMs)
    Out({sc: SC, step: step, kind: kind, layout: what is String ? what : JoinA(what), status: r.status, reason: r.reason
        , cell: RectStr(r.cell), frame: RectStr(r.frame), err: IsObject(r.err) ? InsStr(r.err) : "", ms: r.ms, callMs: callMs
        , moves: r.moves, forced: r.forced, corners: r.corners})
    Check(callMs < Snap.BudgetMs && r.ms < Snap.BudgetMs, kind " " (what is String ? what : JoinA(what)) " took " callMs " ms")
    return r
}

; ---------------------------------------------------------------- tiling: snap, measure, report

; One layout step: every [kind, layout] in `rows` snapped from floating, then measured.
; expect = status every window must end with ("exact" by default).
TileStep(step, rows, expect := "exact") {
    kinds := []
    for row in rows
        kinds.Push(row[1])
    reg := NeedKinds(kinds)
    wa := WorkArea()
    placed := []
    for i, row in rows {
        if !reg.Has(row[1])
            continue
        PutFloating(reg[row[1]], i)
    }
    Sleep(200)
    for i, row in rows {
        if !reg.Has(row[1])
            continue
        hwnd := reg[row[1]]
        r := DoSnap(step, row[1], hwnd, row[2])
        want := row[2] is String ? LayoutCell(wa, row[2]) : ExpectCell(wa, row[2]*)
        Check(RectEq(r.cell, want), row[1] " library cell " RectStr(r.cell) " != expected " RectStr(want))
        if expect = "exact" {
            Check(r.status = "exact" && r.ok, row[1] " status " r.status " " r.reason " err " (IsObject(r.err) ? InsStr(r.err) : ""))
            Check(RectEq(FrameOf(hwnd), want), row[1] " frame " RectStr(FrameOf(hwnd)) " != cell " RectStr(want))
        }
        placed.Push({kind: row[1], hwnd: hwnd, cell: want, res: r})
    }
    m := MeasureLayout(step, placed, wa)
    if expect = "exact" {
        Check(m.gap = 0, "step " step ": " m.gap " gap pixels")
        Check(!Snap.SquareCorners || m.corner = 0, "step " step ": " m.corner " corner pixels")
        Check(m.overlap = 0, "step " step ": " m.overlap " overlap pixels")
        Check(m.badEdges = 0, "step " step ": " m.badEdges " edges not at 0 px")
        Check(m.late = "", "step " step ": frames changed after the snap: " m.late)
    }
    if SHOW_STEP && SHOW_STEP = step
        Hold(placed)
    return {placed: placed, m: m}
}

; Raise the windows over the loud backdrop, grab the screen over magenta and green, count desktop
; pixels (gap / corner), and compute per shared edge and per work-area edge the distance between the
; visible frames from the DWM. Prints one JSON line and returns the numbers.
MeasureLayout(step, placed, wa) {
    for e in ReadRegistry(["gui-ontop"])
        WinMinimize(e.hwnd)
    hw := []
    for p in placed
        hw.Push(p.hwnd)
    RaiseOverBackdrop(hw, true)
    Sleep(450)
    late := ""
    for p in placed {
        p.frame := FrameOf(p.hwnd)
        ; against the DWM frame read right after the snap (the library's own frame is the visible one, which
        ; for a bitmap-shrunk window is not the DWM frame)
        was := p.res.HasOwnProp("dwm") ? p.res.dwm : p.res.frame
        if IsObject(was) && !RectEq(p.frame, was)
            late .= p.kind " " RectStr(was) " -> " RectStr(p.frame) "; "
    }
    edges := LayoutEdges(placed, wa)
    both := GrabBothBackdrops(wa.l, wa.t, wa.w, wa.h, 300)
    tag := DISPLAY "-s" SC "-" step
    if SHOTS {
        Sleep(300)                       ; GrabBothBackdrops switched back to magenta: let DWM present it
        SaveScreenPng(OUTDIR "\" tag ".png")
        EnsureBackdrop(BACKDROP_GREEN)
        Sleep(300)
        SaveScreenPng(OUTDIR "\" tag "-green.png")
        EnsureBackdrop(BACKDROP_MAGENTA)
    }
    gap := 0, corner := 0, y := wa.t, off := 0, bufM := both.m.buf, bufG := both.g.buf, gapBox := ""
    corners := []
    for p in placed
        for cx in [p.cell.l, p.cell.r]
            for cy in [p.cell.t, p.cell.b]
                corners.Push([cx, cy])
    while y < wa.b {
        x := wa.l
        while x < wa.r {
            v := NumGet(bufM, off, "uint")
            if (v & 0xFF00) <= 0x1400 && IsDesktop(v & 0xFFFFFF, NumGet(bufG, off, "uint") & 0xFFFFFF) {
                near := false
                for c in corners
                    if Abs(x - c[1]) <= 10 && Abs(y - c[2]) <= 10 {
                        near := true
                        break
                    }
                if near
                    corner++
                else {
                    gap++
                    AttributePixel(edges, x, y)
                    gapBox := gapBox = "" ? {l: x, t: y, r: x, b: y} : {l: Min(gapBox.l, x), t: Min(gapBox.t, y), r: Max(gapBox.r, x), b: Max(gapBox.b, y)}
                }
            }
            x++, off += 4
        }
        y++
    }
    overlap := 0
    for ia, pa in placed
        for ib, pb in placed
            if ib > ia && pa.frame && pb.frame {
                w := Min(pa.frame.r, pb.frame.r) - Max(pa.frame.l, pb.frame.l), h := Min(pa.frame.b, pb.frame.b) - Max(pa.frame.t, pb.frame.t)
                if w > 0 && h > 0
                    overlap += w * h
            }
    ; the pixels across each shared seam at its midpoint, over magenta then green: 2 px each side.
    ; Window pixels read the same in both; the translucent 1 px frame border is tinted by the backdrop;
    ; a gap would read FF00FF / 00FF00 (or a shadowed shade of it).
    seams := ""
    for e in edges {
        if InStr(e.name, "@")
            continue
        mid := (e.lo + e.hi) // 2, sm := "", sg := ""
        loop 4 {
            d := A_Index - 3
            px1 := e.axis = "x" ? Px(both.m, e.pos + d, mid) : Px(both.m, mid, e.pos + d)
            px2 := e.axis = "x" ? Px(both.g, e.pos + d, mid) : Px(both.g, mid, e.pos + d)
            sm .= Format("{:06X}", px1) (A_Index = 2 ? "|" : " "), sg .= Format("{:06X}", px2) (A_Index = 2 ? "|" : " ")
        }
        seams .= e.name " m " RTrim(sm) " g " RTrim(sg) "; "
    }
    bad := 0, es := ""
    for e in edges {
        if e.dist != 0 || e.px != 0
            bad++
        es .= e.name " " (e.dist > 0 ? "gap " e.dist : e.dist < 0 ? "overlap " (-e.dist) : "0") "px" (e.px ? " (" e.px " desktop px)" : "") "; "
    }
    Out({sc: SC, step: step, display: DISPLAY, workArea: RectStr(wa), windows: placed.Length, gapPixels: gap, cornerPixels: corner
        , overlapPixels: overlap, edgesNotZero: bad, gapBox: gapBox = "" ? "" : gapBox.l "," gapBox.t " to " gapBox.r "," gapBox.b
        , lateChanges: late, png: SHOTS ? tag ".png" : "", edges: es, seams: seams})
    return {gap: gap, corner: corner, overlap: overlap, badEdges: bad, late: late, edges: edges, both: both
        , gapBox: gapBox = "" ? "" : gapBox.l "," gapBox.t " to " gapBox.r "," gapBox.b}
}

; Shared edges between neighbouring cells and the work-area edges of every cell, each with the
; distance between the frames there: > 0 gap, < 0 overlap (or spill past the work area).
LayoutEdges(placed, wa) {
    edges := []
    for a in placed {
        fa := a.frame
        if !fa
            continue
        for b in placed {
            if a = b || !b.frame
                continue
            fb := b.frame
            if a.cell.r = b.cell.l && Min(a.cell.b, b.cell.b) > Max(a.cell.t, b.cell.t)
                edges.Push({name: a.kind "|" b.kind, axis: "x", pos: a.cell.r, lo: Max(a.cell.t, b.cell.t), hi: Min(a.cell.b, b.cell.b), dist: fb.l - fa.r, px: 0})
            if a.cell.b = b.cell.t && Min(a.cell.r, b.cell.r) > Max(a.cell.l, b.cell.l)
                edges.Push({name: a.kind "/" b.kind, axis: "y", pos: a.cell.b, lo: Max(a.cell.l, b.cell.l), hi: Min(a.cell.r, b.cell.r), dist: fb.t - fa.b, px: 0})
        }
        if a.cell.l = wa.l
            edges.Push({name: a.kind "@left", axis: "x", pos: wa.l, lo: a.cell.t, hi: a.cell.b, dist: fa.l - wa.l, px: 0})
        if a.cell.t = wa.t
            edges.Push({name: a.kind "@top", axis: "y", pos: wa.t, lo: a.cell.l, hi: a.cell.r, dist: fa.t - wa.t, px: 0})
        if a.cell.r = wa.r
            edges.Push({name: a.kind "@right", axis: "x", pos: wa.r, lo: a.cell.t, hi: a.cell.b, dist: wa.r - fa.r, px: 0})
        if a.cell.b = wa.b
            edges.Push({name: a.kind "@bottom", axis: "y", pos: wa.b, lo: a.cell.l, hi: a.cell.r, dist: wa.b - fa.b, px: 0})
    }
    return edges
}

AttributePixel(edges, x, y) {
    best := 0, bd := 1e9
    for e in edges {
        if e.axis = "x" && y >= e.lo && y < e.hi
            d := Min(Abs(x - e.pos), Abs(x - (e.pos - 1)))
        else if e.axis = "y" && x >= e.lo && x < e.hi
            d := Min(Abs(y - e.pos), Abs(y - (e.pos - 1)))
        else
            continue
        if d < bd
            bd := d, best := e
    }
    if best
        best.px++
}

; ---------------------------------------------------------------- show mode

; Keep the layout on screen, snapped, until `snap-test.ahk stop` (or 60 minutes).
Hold(placed := "") {
    global HELD := true
    try FileDelete(RUNDIR "\show.stop")
    FileAppend(ProcessExist() "`n", RUNDIR "\show.pid")
    if SHOW_BACKDROP != "" {
        EnsureBackdrop(SHOW_BACKDROP)
        if IsObject(placed) {
            hw := []
            for p in placed
                hw.Push(p.hwnd)
            RaiseOverBackdrop(hw, true)
        }
    } else {
        DetectHiddenWindows(true)
        for h in WinGetList(BACKDROP_TITLE " ahk_pid " ProcessExist())
            WinHide(h)
        DetectHiddenWindows(false)
    }
    Out({sc: SC, holding: "layout on screen; end with: test/vm.sh run snap-test.ahk stop", pid: ProcessExist()})
    t0 := A_TickCount
    while !FileExist(RUNDIR "\show.stop") && A_TickCount - t0 < 3600000
        Sleep(200)
    try FileDelete(RUNDIR "\show.stop")
    ExitApp(0)
}

StopShow() {
    if !FileExist(RUNDIR "\show.pid")
        return
    FileAppend("stop", RUNDIR "\show.stop")
    for pid in StrSplit(FileRead(RUNDIR "\show.pid"), "`n", "`r") {
        if pid = "" || pid = ProcessExist()
            continue
        t0 := A_TickCount
        while ProcessExist(pid) && A_TickCount - t0 < 5000
            Sleep(100)
    }
    try FileDelete(RUNDIR "\show.pid")
    try FileDelete(RUNDIR "\show.stop")
}

; ================================================================ scenarios

; 1. cell arithmetic, no windows
Sc1() {
    areas := [[1280, 752], [1360, 720], [1219, 711], [1920, 1008], [2560, 1392], [3440, 1400], [1001, 999]]
    origins := [[0, 0], [61, 41], [-1920, 0]]
    grids := Map()
    for L in Snap.Layouts
        grids[L.cols "x" L.rows] := [L.cols, L.rows]
    checked := 0
    for a in areas
        for o in origins {
            wa := {l: o[1], t: o[2], r: o[1] + a[1], b: o[2] + a[2], w: a[1], h: a[2]}
            for key, g in grids {
                cols := g[1], rows := g[2]
                xs := [], ys := []
                loop cols + 1
                    xs.Push(Snap.EdgeAt(wa.l, wa.w, cols, A_Index - 1))
                loop rows + 1
                    ys.Push(Snap.EdgeAt(wa.t, wa.h, rows, A_Index - 1))
                Check(xs[1] = wa.l && xs[cols + 1] = wa.r && ys[1] = wa.t && ys[rows + 1] = wa.b, key " ends " RectStr(wa))
                mn := 1e9, mx := -1e9
                loop cols {
                    w := xs[A_Index + 1] - xs[A_Index]
                    Check(w > 0, key " columns not increasing"), mn := Min(mn, w), mx := Max(mx, w)
                }
                Check(mx - mn <= 1, key " column widths differ by " (mx - mn) " at " RectStr(wa))
                mn := 1e9, mx := -1e9
                loop rows {
                    h := ys[A_Index + 1] - ys[A_Index]
                    Check(h > 0, key " rows not increasing"), mn := Min(mn, h), mx := Max(mx, h)
                }
                Check(mx - mn <= 1, key " row heights differ by " (mx - mn))
                ; every cell of the grid: library rect = independent rect, neighbours share edges
                loop rows {
                    r := A_Index
                    loop cols {
                        c := A_Index
                        cell := Snap.CellRect(wa, cols, rows, c, r)
                        Check(RectEq(cell, ExpectCell(wa, cols, rows, c, r)), key " cell " c "," r " differs from independent formula")
                        if c < cols
                            Check(cell.r = Snap.CellRect(wa, cols, rows, c + 1, r).l, key " shared x edge")
                        if r < rows
                            Check(cell.b = Snap.CellRect(wa, cols, rows, c, r + 1).t, key " shared y edge")
                        checked++
                    }
                }
            }
            ; grids agree where they should
            Check(Snap.CellRect(wa, 2, 1, 1, 1).r = Snap.CellRect(wa, 2, 2, 1, 1).r, "half edge = quarter edge")
            Check(Snap.CellRect(wa, 1, 2, 1, 1).b = Snap.CellRect(wa, 2, 2, 1, 1).b, "top half edge = quarter edge")
            loop 2 {
                i := A_Index
                Check(Snap.CellRect(wa, 3, 1, i, 1).r = Snap.CellRect(wa, 3, 2, i, 1).r, "third edge = sixth column edge")
            }
            Check(Snap.CellRect(wa, 3, 2, 1, 1).b = Snap.CellRect(wa, 2, 2, 1, 1).b, "sixth row edge = quarter row edge")
            two := Snap.CellRect(wa, 3, 1, 1, 1, 2), a1 := Snap.CellRect(wa, 3, 1, 1, 1), a2 := Snap.CellRect(wa, 3, 1, 2, 1)
            Check(two.l = a1.l && two.r = a2.r, "left two-thirds = union of two thirds")
            two := Snap.CellRect(wa, 1, 3, 1, 2, 1, 2), a1 := Snap.CellRect(wa, 1, 3, 1, 2), a2 := Snap.CellRect(wa, 1, 3, 1, 3)
            Check(two.t = a1.t && two.b = a2.b, "bottom two-thirds = union of two row thirds")
            ; centre half: its edges are the 4-column grid's, the outer fourths are flush, quarter edge = half edge
            ch := Snap.CellRect(wa, 4, 1, 2, 1, 2), lf := Snap.CellRect(wa, 4, 1, 1, 1), rf := Snap.CellRect(wa, 4, 1, 4, 1)
            Check(lf.l = wa.l && lf.r = ch.l && ch.r = rf.l && rf.r = wa.r, "fourth | centre half | fourth share edges")
            Check(Snap.EdgeAt(wa.l, wa.w, 4, 2) = Snap.EdgeAt(wa.l, wa.w, 2, 1), "4-grid middle edge = half edge")
        }
    ; invalid grid arguments throw ValueError
    bad := 0
    for args in [[2, 1, 3, 1, 1, 1], [3, 1, 2, 1, 3, 1], [0, 1, 1, 1, 1, 1], [2, 2, 1, 2, 1, 2]]
        try {
            Snap.ToCell(args*)
        } catch ValueError {
            bad++
        }
    Check(bad = 4, "invalid grids threw " bad " of 4 ValueErrors")
    Out({sc: 1, cellsChecked: checked, layouts: Snap.Layouts.Length})
}

; 2. every named helper on regedit, called directly through its global Snap<name> function
Sc2() {
    reg := NeedKinds(["regedit"])
    hwnd := reg["regedit"], wa := WorkArea(), n := 0
    PutFloating(hwnd)
    for i, L in Snap.Layouts {
        r := DoSnap(i, "regedit", hwnd, L.name, true)
        want := LayoutCell(wa, L.name)
        if Check(r.status = "exact" && RectEq(FrameOf(hwnd), want), "Snap" L.name ": " r.status " frame " RectStr(FrameOf(hwnd)) " cell " RectStr(want))
            n++
        Sleep(120)              ; let the deferred re-check pass
    }
    Out({sc: 2, exact: n, of: Snap.Layouts.Length})
}

; 4. left half + right half
Sc4() {
    step := 0
    for pair in [[M1[1], M1[2]], [M4[1], M4[2]], ["vscode", "calc"], [M3[1], M3[3]]]
        TileStep(++step, [[pair[1], "LeftHalf"], [pair[2], "RightHalf"]])
}

; 5. three column thirds
Sc5() {
    step := 0
    for t in [[M1[1], M1[2], M1[3]], [M1[4], M1[5], M1[6]], [M3[1], M3[2], M3[3]], [M3[4], "calc", M3[6]]]
        TileStep(++step, [[t[1], "LeftThird"], [t[2], "CenterThird"], [t[3], "RightThird"]])
}

; 6. two-thirds + third, both ways
Sc6() {
    TileStep(1, [[M1[1], "LeftTwoThirds"], [M1[2], "RightThird"]])
    TileStep(2, [[M1[3], "LeftThird"], [M1[4], "RightTwoThirds"]])
    TileStep(3, [["edge", "LeftTwoThirds"], ["win32", "RightThird"]])
    TileStep(4, [["regedit", "LeftThird"], ["terminal", "RightTwoThirds"]])
}

; 7. four quarters
Sc7() {
    Q := ["TopLeftQuarter", "TopRightQuarter", "BottomLeftQuarter", "BottomRightQuarter"]
    step := 0
    for mix in [M1, M3, M4] {
        rows := []
        loop 4
            rows.Push([mix[A_Index], Q[A_Index]])
        TileStep(++step, rows)
    }
}

; 8. six sixths
Sc8() {
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    step := 0
    for mix in [M1, M3] {
        rows := []
        loop 6
            rows.Push([mix[A_Index], S[A_Index]])
        TileStep(++step, rows)
    }
}

; 9. three row thirds; then top two-thirds + bottom third
Sc9() {
    TileStep(1, [["regedit", "TopThird"], ["conhost", "MiddleThird"], ["notepad", "BottomThird"]])
    TileStep(2, [["regedit", "TopTwoThirds"], ["conhost", "BottomThird"]])
    TileStep(3, [["notepad", "TopThird"], ["regedit", "BottomTwoThirds"]])
    TileStep(4, [["edge", "TopThird"], ["terminal", "MiddleThird"], ["gui-resize", "BottomThird"]])
}

; 10. mixed grids
Sc10() {
    TileStep(1, [["explorer", "LeftHalf"], ["notepad", "TopRightQuarter"], ["regedit", "BottomRightQuarter"]])
    TileStep(2, [["explorer", "LeftThird"], ["notepad", "CenterThird"], ["regedit", "TopRightSixth"], ["conhost", "BottomRightSixth"]])
}

; 29. three columns 25% | 50% | 25% (left fourth, centre half, right fourth)
Sc29() {
    step := 0
    for t in [["regedit", "edge", "explorer"], ["conhost", "vscode", "gui-resize"], ["gui-nocaption-resize", "notepad", "gui-pmv2"]
        , ["explorer", "terminal", "regedit"]]
        TileStep(++step, [[t[1], "LeftFourth"], [t[2], "CenterHalf"], [t[3], "RightFourth"]])
}

; 30. sixths with Snap.BorderColor := 0x757575: the seam pixels are opaque window pixels (identical
;     over magenta and green), which shows the tinted seam of the default is the windows' own border
Sc30() {
    Snap.BorderColor := 0x757575
    reg := NeedKinds(M1), pre := Map()
    for k in M1
        pre[k] := DwmGetInt(reg[k], 33)
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    rows := []
    loop 6
        rows.Push([M1[A_Index], S[A_Index]])
    t := TileStep(1, rows)
    diff := 0, n := 0
    for e in t.m.edges {
        if InStr(e.name, "@")
            continue
        mid := (e.lo + e.hi) // 2
        loop 2 {
            q := e.pos - 2 + A_Index          ; the two seam pixels: last of one window, first of the next
            a1 := e.axis = "x" ? Px(t.m.both.m, q, mid) : Px(t.m.both.m, mid, q)
            a2 := e.axis = "x" ? Px(t.m.both.g, q, mid) : Px(t.m.both.g, mid, q)
            n++
            if a1 != a2
                diff++
        }
    }
    Check(diff = 0, diff " of " n " seam pixels still change with the backdrop although the border is opaque")
    Snap.UnsnapAll()
    hw := ""
    for p in t.placed
        if DwmGetInt(p.hwnd, 33) != pre[p.kind]
            hw .= p.kind "=" DwmGetInt(p.hwnd, 33) "(was " pre[p.kind] ") "
    Check(hw = "", "corner preference not restored by UnsnapAll: " hw)
}

; 11. control: the sixths of scenario 8 with plain WinMove to the cell must show gaps
Sc11() {
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    reg := NeedKinds(M1), wa := WorkArea(), placed := []
    for i, k in M1 {
        hwnd := reg[k]
        PutFloating(hwnd, i)
        DwmSetInt(hwnd, 33, 1)
        c := LayoutCell(wa, S[i])
        WinMove(c.l, c.t, c.w, c.h, hwnd)
        placed.Push({kind: k, hwnd: hwnd, cell: c, res: {frame: ""}})
    }
    m := MeasureLayout(1, placed, wa)
    for p in placed
        DwmSetInt(p.hwnd, 33, 0)
    Check(m.gap > 10000, "naive WinMove showed only " m.gap " gap pixels: the gap test is broken")
}

; 12. sixths with SquareCorners off: still exact, but the rounded corners show the desktop
Sc12() {
    Snap.SquareCorners := false
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    rows := []
    loop 6
        rows.Push([M1[A_Index], S[A_Index]])
    t := TileStep(1, rows)
    Check(t.m.corner > 0, "SquareCorners off but 0 corner pixels")
}

; 13. every kind, floating, to left half, right two-thirds and bottom-right quarter: status per policy
Sc13() {
    kinds := ["win32", "regedit", "charmap", "notepad", "explorer", "conhost", "terminal", "edge", "vscode", "calc", "settings", "paint"
        , "taskmgr", "gui-resize", "gui-fixed", "gui-tool", "gui-tool-resize", "gui-borderless", "gui-nocaption-resize"
        , "gui-nocaption-border", "gui-minmax", "gui-ontop", "gui-pmv2", "gui-unaware", "ahk-main"]
    ; design table at D1 (1280x752 work area)
    D1X := Map("calc|BottomRightQuarter", "size-limit 0/126/0/0", "paint|LeftHalf", "size-limit 0/0/50/0", "paint|BottomRightQuarter", "size-limit 50/117/0/0"
        , "gui-minmax|LeftHalf", "size-limit 0/0/0/-120", "gui-minmax|RightTwoThirds", "size-limit 0/0/0/-120")
    reg := NeedKinds(kinds), wa := WorkArea()
    for k in kinds {
        if !reg.Has(k)
            continue
        hwnd := reg[k]
        for cellName in ["LeftHalf", "RightTwoThirds", "BottomRightQuarter"] {
            PutFloating(hwnd)
            Sleep(60)
            before := FrameOf(hwnd)
            r := DoSnap(cellName, k, hwnd, cellName)
            want := LayoutCell(wa, cellName)
            Sleep(500)
            fr := FrameOf(hwnd)
            if k = "gui-borderless" || k = "gui-nocaption-border" {
                Check(r.status = "refused" && r.reason = "no-frame", k " " cellName " expected refused/no-frame, got " r.status "/" r.reason)
                Check(RectEq(fr, before), k " moved although refused")
                continue
            }
            Check(RectEq(fr, r.frame), k " " cellName " frame changed within 500 ms: " RectStr(r.frame) " -> " RectStr(fr))
            if DISPLAY = "D1" {
                exp := D1X.Has(k "|" cellName) ? D1X[k "|" cellName] : (k = "charmap" || k = "gui-fixed" || k = "gui-tool") ? "fixed-size" : "exact"
                got := r.status (r.status = "size-limit" ? " " InsStr(r.err) : "")
                Check(got = exp, k " " cellName " expected " exp ", got " got)
            }
            CheckGuarantee(k " " cellName, r, want, wa, before)
        }
        PutFloating(hwnd)
    }
}

; the guarantee of section 5 for whatever status a snap ended with
CheckGuarantee(what, r, cell, wa, before := "") {
    fr := r.frame
    switch r.status {
        case "exact":
            Check(RectEq(fr, cell), what " exact but frame " RectStr(fr))
        case "fixed-size", "size-limit":
            if r.status = "fixed-size" && IsObject(before)
                Check(fr.w = before.w && fr.h = before.h, what " fixed-size window changed size " before.w "x" before.h " -> " fr.w "x" fr.h)
            ; the anchor rule of docs/design.md section 5, written out here from the text, not from the library:
            ; keep the left / top edge, or the right / bottom one in a cell that touches only that work-area
            ; edge; then pull the window back inside the far work-area edge; the left / top edge wins last
            ax := (cell.r = wa.r && cell.l != wa.l) ? cell.r - fr.w : cell.l
            ay := (cell.b = wa.b && cell.t != wa.t) ? cell.b - fr.h : cell.t
            ax := Max(Min(ax, wa.r - fr.w), wa.l), ay := Max(Min(ay, wa.b - fr.h), wa.t)
            Check(fr.l = ax, what " " r.status " not anchored horizontally " RectStr(fr) " in " RectStr(cell) ", expected x " ax)
            Check(fr.t = ay, what " " r.status " not anchored vertically " RectStr(fr) " in " RectStr(cell) ", expected y " ay)
            ; independent of the rule: a window that fits the work area is inside it on all four sides
            Check(fr.l >= wa.l && fr.t >= wa.t, what " title bar pushed off the work area " RectStr(fr))
            Check(fr.w > wa.w || fr.r <= wa.r, what " " r.status " spills past the right work-area edge by " (fr.r - wa.r) " px " RectStr(fr))
            Check(fr.h > wa.h || fr.b <= wa.b, what " " r.status " spills past the bottom work-area edge by " (fr.b - wa.b) " px " RectStr(fr))
            if r.status = "size-limit"
                Check(fr.w != cell.w || fr.h != cell.h, what " size-limit although the size fits")
        case "approx":
            CheckApprox(what, fr, cell, wa, r.hwnd)
        default:
            Fail(what " unexpected status " r.status " " r.reason)
    }
}

; the promise of `approx` (docs/design.md section 5): never a gap on an inner edge and at most 2 px over
; it, never past a work-area edge and at most 1 px short of it. err per side: + = the frame sticks out.
; A bitmap-shrunk window (its DPI above the monitor's, fix round 3): a work-area edge never short, and past
; it by 1 or 2 px only where the edge is the monitor's edge with no monitor beyond (off screen).
ApproxHolds(fr, cell, wa, hwnd := 0) {
    e := RectErr(fr, cell)
    shrunk := hwnd && IsShrunk(hwnd)
    for side in ["l", "t", "r", "b"] {
        v := e.%side%
        if cell.%side% != wa.%side%
            bad := !(v >= 0 && v <= 2)
        else if shrunk
            bad := !(v = 0 || (v >= 1 && v <= 2 && OffScreenBeyond(side, cell)))
        else
            bad := !(v = 0 || v = -1)
        if bad
            return false
    }
    return true
}

CheckApprox(what, fr, cell, wa, hwnd := 0) => Check(ApproxHolds(fr, cell, wa, hwnd), what " approx breaks its promise: err " InsStr(RectErr(fr, cell)))

; window DPI above its monitor's: Windows shrinks its bitmap (fix round 3)
IsShrunk(hwnd) {
    wdpi := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
    hmon := DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 2, "ptr")
    DllCall("shcore\GetDpiForMonitor", "ptr", hmon, "int", 0, "uint*", &mdpi := 0, "uint*", &dy := 0)
    return wdpi > mdpi
}

; is the screen beyond this work-area edge of the cell empty: the edge is the monitor's, and no monitor is
; there (written out here, not taken from the library)
OffScreenBeyond(side, cell) {
    wa := WorkAreaOf()
    if wa.wa.%side% != wa.mon.%side%
        return false
    x := side = "l" ? cell.l - 1 : side = "r" ? cell.r : (cell.l + cell.r) // 2
    y := side = "t" ? cell.t - 1 : side = "b" ? cell.b : (cell.t + cell.b) // 2
    return !DllCall("MonitorFromPoint", "int64", (y << 32) | (x & 0xFFFFFFFF), "uint", 0, "ptr")
}

; 14. from maximized, minimized, minimized-from-maximized, arranged: API check on halves and an
;     on-screen check (backdrop outside all four edges) to a centre cell
Sc14() {
    kinds := ["notepad", "explorer", "edge", "terminal", "vscode", "calc", "regedit", "gui-resize", "gui-tool-resize"]
    if ONLY_KINDS
        kinds := ONLY_KINDS
    reg := NeedKinds(kinds), wa := WorkArea()
    EnsureBackdrop()
    for e in ReadRegistry(["gui-ontop"])
        WinMinimize(e.hwnd)
    centre := [8, 8, 2, 2, 6, 6]
    for k in kinds {
        hwnd := reg[k]
        for si, state in ["maximized", "minimized", "min-from-max", "arranged"] {
            half := Mod(si, 2) ? "LeftHalf" : "RightHalf"
            PrepState(hwnd, state)
            r := DoSnap(state, k, hwnd, half)
            Check(r.status = "exact" && RectEq(FrameOf(hwnd), LayoutCell(wa, half)), k " from " state " to " half ": " r.status " " InsStr(r.err))
            Check(!WinGetMinMax(hwnd) && !IsArranged(hwnd), k " from " state ": still minmax " WinGetMinMax(hwnd) " arranged " IsArranged(hwnd))
            ; on screen: the same state again, to the centre cell, sampled
            RaiseOverBackdrop([hwnd], true)
            PrepState(hwnd, state)
            if !InStr(state, "min")
                RaiseOverBackdrop([hwnd], true)
            else
                ToTop(EnsureBackdrop())       ; minimizing activated another window, which rose above the backdrop
            Sleep(300)
            want := ExpectCell(wa, centre*)
            t0 := QPC()
            r := DoSnap(state "-screen", k, hwnd, centre)
            firstOk := -1, seq := "", prev := "", g0 := QPC() - t0, g1 := -1
            loop {
                st := EdgesOnScreen(want)
                if g1 < 0
                    g1 := QPC() - t0
                ms := QPC() - t0
                if st = "LRTB" {
                    if firstOk < 0
                        firstOk := ms
                } else
                    firstOk := -1
                if st != prev
                    seq .= Round(ms) ":" st " ", prev := st
                if ms > 900
                    break
            }
            Out({sc: 14, kind: k, state: state, onScreenMs: firstOk < 0 ? "never" : Round(firstOk, 1), apiMs: r.ms, seq: seq
                , firstGrab: Round(g0) "-" Round(g1) "ms"
                , active: WinExist("A") = hwnd, aboveBackdrop: AboveBackdrop(hwnd)})
            if firstOk < 0
                SaveScreenPng(OUTDIR "\" DISPLAY "-s14-" k "-" state "-offscreen.png")
            Check(r.status = "exact", k " " state " to centre: " r.status " " InsStr(r.err))
            Check(firstOk >= 0 && firstOk < Snap.BudgetMs, k " " state ": pixels on the cell after " (firstOk < 0 ? "never" : Round(firstOk) " ms"))
        }
        PutFloating(hwnd)
    }
    for e in ReadRegistry(["gui-ontop"])
        WinRestore(e.hwnd)
}

; is hwnd above the backdrop in the z-order?
AboveBackdrop(hwnd) {
    bd := EnsureBackdrop()
    for h in WinGetList()
        if h = hwnd
            return true
        else if h = bd
            return false
    return false
}

PrepState(hwnd, state) {
    EnsureRestored(hwnd)
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 170, "int", 90, "int", 720, "int", 520, "uint", 0x0014)
    Sleep(80)
    switch state {
        case "maximized":
            WinMaximize(hwnd), WaitSettled(hwnd, 150, 2000)
        case "minimized":
            WinMinimize(hwnd), WaitSettled(hwnd, 150, 2000)
        case "min-from-max":
            WinMaximize(hwnd), WaitSettled(hwnd, 150, 2000)
            WinMinimize(hwnd), WaitSettled(hwnd, 150, 2000)
        case "arranged":
            WinActivate(hwnd)
            WinWaitActive(hwnd, , 2)
            SendEvent("#{Left}")
            Sleep(900)
            SendEvent("{Esc}")
            Sleep(300)
            if !IsArranged(hwnd)
                Out({sc: SC, note: "Win+Left did not leave the window arranged", hwnd: hwnd})
    }
    Sleep(150)
}

; all four edges of tgt on screen: 12 backdrop pixels outside each edge, a window pixel on it
EdgesOnScreen(tgt) {
    cx := (tgt.l + tgt.r) // 2, cy := (tgt.t + tgt.b) // 2
    grab := ScreenGrab(tgt.l - 12, tgt.t - 12, tgt.w + 24, tgt.h + 24)
    okL := !IsBackdrop(Px(grab, tgt.l, cy)), okR := !IsBackdrop(Px(grab, tgt.r - 1, cy))
    okT := !IsBackdrop(Px(grab, cx, tgt.t)), okB := !IsBackdrop(Px(grab, cx, tgt.b - 1))
    loop 12 {
        okL := okL && IsBackdrop(Px(grab, tgt.l - A_Index, cy))
        okR := okR && IsBackdrop(Px(grab, tgt.r - 1 + A_Index, cy))
        okT := okT && IsBackdrop(Px(grab, cx, tgt.t - A_Index))
        okB := okB && IsBackdrop(Px(grab, cx, tgt.b - 1 + A_Index))
    }
    return (okL ? "L" : "-") (okR ? "R" : "-") (okT ? "T" : "-") (okB ? "B" : "-")
}

; 15. minimum sizes: six sixths with M2
Sc15() {
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    rows := []
    loop 6
        rows.Push([M2[A_Index], S[A_Index]])
    t := TileStep(1, rows, "policy")
    wa := WorkArea()
    for p in t.placed {
        r := p.res
        if p.kind = "edge" || p.kind = "terminal" || p.kind = "calc"
            Check(r.status = "size-limit", p.kind " expected size-limit, got " r.status)
        else
            Check(r.status = "exact", p.kind " expected exact, got " r.status)
        CheckGuarantee(p.kind, r, p.cell, wa)
        Check(p.frame.l >= wa.l && p.frame.t >= wa.t && p.frame.r <= wa.r && p.frame.b <= wa.b, p.kind " crosses the work-area edge " RectStr(p.frame))
    }
    Check(t.m.gap = 0, t.m.gap " gap pixels")
    Out({sc: 15, note: "size-limit windows overlap inward by design", overlapPixels: t.m.overlap})
}

; 31. windows larger than a cell that touches neither work-area edge of an axis (middle row third, centre
;     column third, the centre of 3 x 3, centre half, the centre sixths): the frame must stay inside the
;     work area (round-1 defect: Calculator in the middle third ran under the taskbar). Every snap from
;     floating, through the helper and the API; then the failing layout tiled and measured on screen.
Sc31() {
    kinds := ["calc", "paint", "edge", "terminal", "taskmgr", "gui-minmax", "charmap", "gui-fixed"]
    cells := ["MiddleThird", "CenterThird", "CenterHalf", "TopCenterSixth", "BottomCenterSixth", [3, 3, 2, 2, 1, 1], [1, 3, 1, 2, 1, 1]
        , [4, 4, 2, 2, 2, 2]]
    reg := NeedKinds(kinds), wa := WorkArea(), n := 0, moved := 0
    for k in kinds {
        if !reg.Has(k)
            continue
        hwnd := reg[k]
        for c in cells {
            PutFloating(hwnd)
            Sleep(60)
            before := FrameOf(hwnd)
            r := DoSnap("oversize", k, hwnd, c, c is String)
            want := c is String ? LayoutCell(wa, c) : ExpectCell(wa, c*)
            Sleep(150)
            fr := FrameOf(hwnd)
            what := k " " (c is String ? c : JoinA(c))
            Check(RectEq(fr, r.frame), what " frame changed after the snap: " RectStr(r.frame) " -> " RectStr(fr))
            CheckGuarantee(what, r, want, wa, before)
            n++
            if r.status != "exact" && (fr.t != want.t || fr.l != want.l)
                moved++
        }
        PutFloating(hwnd)
    }
    Out({sc: 31, snaps: n, pulledBackInside: moved})
    ; the scenario the verifier failed, on screen: Calculator and Paint in the middle row third
    t := TileStep(1, [["regedit", "TopThird"], ["calc", "MiddleThird"], ["notepad", "BottomThird"]], "policy")
    t2 := TileStep(2, [["regedit", "TopThird"], ["paint", "MiddleThird"], ["notepad", "BottomThird"]], "policy")
    for tt in [t, t2] {
        Check(tt.m.gap = 0, tt.m.gap " gap pixels")
        for p in tt.placed {
            CheckGuarantee(p.kind " tiled", p.res, p.cell, wa)
            Check(p.frame.l >= wa.l && p.frame.t >= wa.t && p.frame.r <= wa.r && p.frame.b <= wa.b, p.kind " crosses the work-area edge " RectStr(p.frame) " work " RectStr(wa))
        }
    }
    for k in ["calc", "paint"]
        PutFloating(reg[k])
}

; 32. the `approx` promise is checked, not assumed (round-1 review): a DPI-virtualized window snapped with
;     the clock already past the 250 ms search limit gets one try only; whatever frame it ends on, the
;     status must say `exact` (on the cell), `approx` (within the promise) or `inexact` (anything else).
;     Run at 150% with the windows opened at 100%, like 22.
Sc32() {
    kinds := ["gui-resize", "gui-unaware", "win32", "gui-nocaption-resize"]
    reg := RegMap(), cnt := Map("exact", 0, "approx", 0, "inexact", 0, "other", 0)
    for k in kinds {
        if !Check(reg.Has(k), k " not open (open it at 100% before switching to 150%)")
            continue
        hwnd := reg[k]
        for name in ["LeftHalf", "CenterThird", "BottomRightSixth", "TopLeftQuarter", "RightThird", "BottomHalf", "MiddleThird", "CenterHalf"] {
            PutFloating(hwnd)
            Sleep(60)
            old := Win32.EnterPhysical()
            m := Win32.MonitorInfo(Win32.MonitorOfWindow(hwnd))
            L := Snap.LayoutIndex[name]
            cell := Snap.CellRect(m.work, L.cols, L.rows, L.col, L.row, L.colSpan, L.rowSpan)
            res := {ok: false, status: "", reason: "", hwnd: hwnd, cell: cell, frame: "", err: "", ms: 0, moves: 0
                , forced: false, late: false, miss: false, grid: name, t0: Win32.QPC() - 300}
            ctx := {hwnd: hwnd, cell: cell, work: m.work, mon: m.mon, hmon: m.hmon, sizable: true}
            Snap._Fit(res, ctx)
            fr := FrameOf(hwnd)
            Win32.LeavePhysical(old)
            wa := m.work
            expect := RectEq(fr, cell) ? "exact" : ApproxHolds(fr, cell, wa) ? "approx" : "inexact"
            Out({sc: 32, kind: k, cell: name, status: res.status, expect: expect, err: InsStr(RectErr(fr, cell)), moves: res.moves})
            if res.status = "size-limit"
                continue                      ; more than 2 px off: not the virtualized path
            cnt[cnt.Has(res.status) ? res.status : "other"] += 1
            Check(res.status = expect, k " " name " status " res.status " but the frame is " expect " (err " InsStr(RectErr(fr, cell)) ")")
        }
        PutFloating(hwnd)
    }
    Out({sc: 32, exact: cnt["exact"], approx: cnt["approx"], inexact: cnt["inexact"], other: cnt["other"]})
}

; 16. scenario 15 with ForceSize
Sc16() {
    Snap.ForceSize := true
    S := ["TopLeftSixth", "TopCenterSixth", "TopRightSixth", "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]
    rows := []
    loop 6
        rows.Push([M2[A_Index], S[A_Index]])
    t := TileStep(1, rows)
    for p in t.placed
        if p.kind = "edge" || p.kind = "terminal" || p.kind = "calc"
            Check(p.res.forced, p.kind " not forced")
    ; give the squeezed apps their size back
    for p in t.placed
        PutFloating(p.hwnd)
}

; 17. fixed-size windows
Sc17() {
    reg := NeedKinds(["charmap", "gui-fixed"]), wa := WorkArea()
    for k in ["charmap", "gui-fixed"] {
        hwnd := reg[k]
        for cellName in ["RightHalf", "BottomRightQuarter", "CenterThird"] {
            PutFloating(hwnd)
            Sleep(60)
            before := FrameOf(hwnd)
            r := DoSnap(cellName, k, hwnd, cellName)
            c := LayoutCell(wa, cellName), fr := FrameOf(hwnd), e := RectErr(fr, c)
            Check(r.status = "fixed-size", k " " cellName " status " r.status)
            Check(fr.w = before.w && fr.h = before.h, k " size changed")
            switch cellName {
                case "RightHalf": Check(e.r = 0 && e.t = 0, k " right half: right/top error " InsStr(e))
                case "BottomRightQuarter": Check(e.r = 0 && e.b = 0, k " bottom-right: right/bottom error " InsStr(e))
                case "CenterThird": Check(e.l = 0 && e.t = 0, k " centre third: left/top error " InsStr(e))
            }
        }
        PutFloating(hwnd)
    }
}

; 18. refusals
Sc18() {
    frames := TopFrames()
    try WinActivate("ahk_class Progman")
    Sleep(400)
    RunCase(["desktop active", "A", "shell"])
    try WinActivate("ahk_class Shell_TrayWnd")
    Sleep(400)
    RunCase(["taskbar active", "A", "shell"])
    SendEvent("{LWin}")
    Sleep(1500)
    RunCase(["Start menu open", "A", "no-frame"])
    SendEvent("{Esc}")
    Sleep(600)
    SendEvent("#{Tab}")
    Sleep(1500)
    RunCase(["Task View open", "A", "no-frame"])
    SendEvent("{Esc}")
    Sleep(800)
    reg := NeedKinds(["gui-borderless"])
    RunCase(["gui-borderless", reg["gui-borderless"], "no-frame"])
    hid := Gui("+Resize", "ahkg-hidden")
    hid.Show("x100 y100 w300 h200 Hide")
    RunCase(["hidden window", hid.Hwnd, "hidden"])
    gone := Gui("+Resize", "ahkg-gone")
    gone.Show("x100 y100 w300 h200 NoActivate")
    h := gone.Hwnd
    gone.Destroy()
    RunCase(["closed handle", h, "no-window"])
    hid.Destroy()
    after := TopFrames(), changed := ""
    for hwnd, f in frames
        if after.Has(hwnd) && after[hwnd] != f
            changed .= Format("0x{:X}", hwnd) " "
    Check(changed = "", "frames changed: " changed)
}

RunCase(c) {
    t0 := QPC()
    r := Snap.ToCell(2, 1, 1, 1, 1, 1, c[2])
    ms := QPC() - t0
    cls := r.hwnd ? Win32.ClassName(r.hwnd) : ""
    Out({sc: 18, case: c[1], status: r.status, reason: r.reason, class: cls, ms: Round(ms, 2)})
    Check(r.status = "refused" && r.reason = c[3], c[1] ": expected refused/" c[3] ", got " r.status "/" r.reason " (class " cls ")")
    Check(ms < 50, c[1] ": " Round(ms) " ms")
}

TopFrames() {
    m := Map()
    for hwnd in WinGetList()
        m[hwnd] := RectStr(FrameOf(hwnd))
    return m
}

; 19. a stalled window is refused as busy within 300 ms and does not move
Sc19() {
    try FileDelete(RUNDIR "\stall.started")
    Run('"' A_AhkPath '" "' A_ScriptDir '\stall.ahk"')
    t0 := A_TickCount
    while !FileExist(RUNDIR "\stall.started") && A_TickCount - t0 < 8000
        Sleep(50)
    if !Check(FileExist(RUNDIR "\stall.started"), "stall.ahk did not start")
        return
    started := Float(Trim(FileRead(RUNDIR "\stall.started"), " `r`n"))
    hwnd := RegMap()["stall"]
    while QPC() - started < 2000
        Sleep(10)
    before := FrameOf(hwnd)
    t1 := QPC()
    r := Snap.ToCell(2, 1, 1, 1, 1, 1, hwnd)
    ms := QPC() - t1
    Out({sc: 19, status: r.status, reason: r.reason, ms: Round(ms, 1), intoStallMs: Round(t1 - started)})
    Check(r.status = "refused" && r.reason = "busy", "stalled window: " r.status "/" r.reason)
    Check(ms < 300, "stalled window: call took " Round(ms) " ms")
    Check(RectEq(FrameOf(hwnd), before), "stalled window moved")
    pid := WinGetPID(hwnd)
    ProcessClose(pid)
}

; 20. a window that widens itself 60 ms after the snap: the deferred re-check corrects it
Sc20() {
    try FileDelete(RUNDIR "\late.log")
    Run('"' A_AhkPath '" "' A_ScriptDir '\late.ahk"')
    t0 := A_TickCount, hwnd := 0
    while A_TickCount - t0 < 8000 {
        m := RegMap()
        if m.Has("late") {
            hwnd := m["late"]
            break
        }
        Sleep(50)
    }
    if !hwnd {
        w := WinExist("ahkg-late ahk_class AutoHotkeyGUI")
        Fail("late.ahk did not register within 8 s; its window " (w ? "exists (" Format("0x{:X}", w) ")" : "does not exist"))
        if w
            ProcessClose(WinGetPID(w))
        return
    }
    wa := WorkArea(), cell := LayoutCell(wa, "LeftHalf")
    t1 := QPC()
    r := Snap.Layout("LeftHalf", hwnd)
    sawWide := false, trace := ""
    while QPC() - t1 < 300 {
        f := FrameOf(hwnd)
        if f.w = cell.w + 10
            sawWide := true
        s := RectStr(f)
        if !InStr(trace, s)
            trace .= Round(QPC() - t1) "ms " s "; "
        Sleep(2)
    }
    fr := FrameOf(hwnd)
    Out({sc: 20, firstStatus: r.status, trace: trace, sawWide: sawWide, finalErr: InsStr(RectErr(fr, cell)), late: r.late, ms: r.ms, miss: r.miss
        , lateLog: FileExist(RUNDIR "\late.log") ? Trim(FileRead(RUNDIR "\late.log"), "`r`n") : ""})
    Check(sawWide, "the test window never widened: the re-check was not exercised")
    Check(RectEq(fr, cell), "300 ms after the snap the frame is " RectStr(fr) ", cell " RectStr(cell))
    Check(r.late, "Snap.Last.late is false")
    Check(r.ms < Snap.BudgetMs, "late correction finished after " r.ms " ms")
    ProcessClose(WinGetPID(hwnd))
}

; 21. un-snap: a dragged window gets its corner preference back; 21b reads it after this script exits
Sc21() {
    kinds := ["notepad", "vscode", "regedit"]
    reg := NeedKinds(kinds), wa := WorkArea()
    pre := Map()
    for k in kinds {
        PutFloating(reg[k])
        pre[k] := DwmGetInt(reg[k], 33)
    }
    for k in kinds {
        hwnd := reg[k]
        DoSnap("snap", k, hwnd, "LeftHalf")
        Check(DwmGetInt(hwnd, 33) = 1, k " attribute 33 after snap: " DwmGetInt(hwnd, 33))
        WinActivate(hwnd), WinWaitActive(hwnd, , 2)
        Sleep(300)
        fr := FrameOf(hwnd)
        ; grab the title bar where it is empty: 260 px left of the right edge works for classic windows
        ; and Notepad; VS Code has buttons there, so try two more spots of its title bar
        for gx in [fr.r - 260, fr.l + 70, fr.l + 305] {
            SendEvent("{Click " gx " " (fr.t + 14) " Down}")
            Sleep(80)
            MouseMove(gx + 60, fr.t + 60, 8)
            MouseMove(gx + 100, fr.t + 100, 8)
            Sleep(80)
            SendEvent("{Click Up}")
            Sleep(500)
            moved := !RectEq(FrameOf(hwnd), fr)
            if moved
                break
            SendEvent("{Esc}")
            Sleep(200)
        }
        how := moved ? "mouse" : ""
        if !moved {
            ; the keyboard move of the window menu (Alt+Space, Move): the same modal move loop
            PostMessage(0x0112, 0xF010, 0, , hwnd)          ; WM_SYSCOMMAND SC_MOVE
            Sleep(300)
            SendEvent("{Right 10}{Down 5}")
            Sleep(100)
            SendEvent("{Enter}")
            Sleep(500)
            moved := !RectEq(FrameOf(hwnd), fr), how := moved ? "keyboard" : "none"
        }
        v := DwmGetInt(hwnd, 33)
        Out({sc: 21, kind: k, preSnap: pre[k], afterDrag: v, moved: moved, movedBy: how, tracked: Snap.Tracked.Has(hwnd)})
        Check(moved, k " drag did not move the window")
        Check(v = pre[k], k " after drag attribute 33 = " v ", pre-snap " pre[k])
    }
    ; snap all three again and exit: OnExit must restore them (checked by 21b)
    lines := ""
    for k in kinds {
        DoSnap("again", k, reg[k], "RightHalf")
        lines .= k "`t" pre[k] "`n"
    }
    try FileDelete(RUNDIR "\sc21.tsv")
    FileAppend(lines, RUNDIR "\sc21.tsv")
}

Sc21B() {
    if !Check(FileExist(RUNDIR "\sc21.tsv"), "run scenario 21 first")
        return
    reg := RegMap()
    for line in StrSplit(Trim(FileRead(RUNDIR "\sc21.tsv"), "`n"), "`n") {
        p := StrSplit(line, "`t")
        v := DwmGetInt(reg[p[1]], 33)
        Out({sc: "21b", kind: p[1], preSnap: p[2], afterExit: v})
        Check(v = Integer(p[2]), p[1] " after the script exited attribute 33 = " v ", pre-snap " p[2])
    }
}

; 22. DPI-virtualized windows (run at 150% with the windows opened at 100%; the runner arranges that)
Sc22() {
    kinds := ["gui-resize", "gui-unaware", "win32", "gui-nocaption-resize", "ahk-main"]
    reg := RegMap(), wa := WorkArea()
    for k in kinds {
        if !Check(reg.Has(k), k " not open (open it at 100% before switching to 150%)")
            continue
        hwnd := reg[k]
        for name in ["LeftHalf", "CenterThird", "BottomRightSixth", "TopLeftQuarter", "RightThird", "BottomHalf"] {
            PutFloating(hwnd)
            Sleep(60)
            r := DoSnap(name, k, hwnd, name)
            c := LayoutCell(wa, name)
            fr := FrameOf(hwnd)
            e := RectErr(fr, c)
            holes := EdgeHoles(hwnd, fr)
            Out({sc: 22, kind: k, winDpi: DllCall("GetDpiForWindow", "ptr", hwnd, "uint"), cell: name, status: r.status, err: InsStr(e)
                , moves: r.moves, corners: r.corners, holes: holes})
            Check(r.status = "exact" || r.status = "approx", k " " name " status " r.status)
            Check(r.moves <= 16, k " " name " " r.moves " moves")
            Check(holes = "", k " " name " desktop shows through inside the frame (corners " r.corners "): " holes)
            for side in ["l", "t", "r", "b"] {
                v := e.%side%, outer := c.%side% = wa.%side%
                Check(outer ? (v = 0 || v = -1) : (v >= 0 && v <= 2), k " " name " edge " side " error " v)
            }
        }
    }
}

; Desktop pixels inside a window's frame, next to its edges (fix round 2: a bitmap-stretched window with
; square corners showed a 1 px transparent column just inside its right border). The window is raised over
; the backdrop and the 5 pixels inside each edge are read over magenta and green, along the middle row /
; column and at a quarter and three quarters of the edge. Returns "" or the list of holes found.
EdgeHoles(hwnd, fr) {
    RaiseOverBackdrop([hwnd], true)
    both := GrabBothBackdrops(fr.l, fr.t, fr.w, fr.h, 250)
    out := ""
    for f in [1, 2, 3] {
        y := fr.t + fr.h * f // 4, x := fr.l + fr.w * f // 4
        loop 5 {
            d := A_Index - 1
            for p in [["l", fr.l + d, y], ["r", fr.r - 1 - d, y], ["t", x, fr.t + d], ["b", x, fr.b - 1 - d]]
                if IsDesktop(Px(both.m, p[2], p[3]), Px(both.g, p[2], p[3]))
                    out .= p[1] "@" p[2] "," p[3] " "
        }
    }
    return RTrim(out)
}

; 33. A bitmap-stretched (DPI-unaware) window tiled with other apps, on screen (fix round 2): the verifier's
;     layouts. With square corners such a window showed a 1 px desktop column inside its right border at
;     150% (left / centre / right third, two sixths, centre half). Gap pixels must be 0 everywhere; corner
;     pixels only next to a window whose corners the library kept round (corners "round:line").
Sc33() {
    steps := [
        [["gui-unaware", "LeftThird"], ["explorer", "CenterThird"], ["win32", "RightThird"]],
        [["regedit", "LeftThird"], ["gui-unaware", "CenterThird"], ["explorer", "RightThird"]],
        [["explorer", "LeftThird"], ["regedit", "CenterThird"], ["gui-unaware", "RightThird"]],
        [["gui-unaware", "TopLeftSixth"], ["notepad", "TopCenterSixth"], ["regedit", "TopRightSixth"]
            , ["explorer", "BottomLeftSixth"], ["conhost", "BottomCenterSixth"], ["win32", "BottomRightSixth"]],
        [["notepad", "TopLeftSixth"], ["regedit", "TopCenterSixth"], ["explorer", "TopRightSixth"]
            , ["conhost", "BottomLeftSixth"], ["gui-unaware", "BottomCenterSixth"], ["win32", "BottomRightSixth"]],
        [["regedit", "LeftFourth"], ["gui-unaware", "CenterHalf"], ["explorer", "RightFourth"]],
        [["gui-unaware", "LeftFourth"], ["regedit", "CenterHalf"], ["explorer", "RightFourth"]],
        [["explorer", "LeftFourth"], ["regedit", "CenterHalf"], ["gui-unaware", "RightFourth"]],
        [["gui-unaware", "LeftHalf"], ["explorer", "RightHalf"]],
        [["explorer", "LeftHalf"], ["gui-unaware", "RightHalf"]],
        [["gui-unaware", "TopLeftQuarter"], ["regedit", "TopRightQuarter"], ["notepad", "BottomLeftQuarter"], ["explorer", "BottomRightQuarter"]],
        [["gui-unaware", "TopThird"], ["regedit", "MiddleThird"], ["notepad", "BottomThird"]],
        [["gui-unaware", "LeftTwoThirds"], ["explorer", "RightThird"]],
    ]
    wa := WorkArea()
    for i, rows in steps {
        t := TileStep(i, rows, "policy")
        nRound := 0
        for p in t.placed {
            CheckGuarantee(p.kind " step " i, p.res, p.cell, wa)
            if p.res.corners = "round:line"
                nRound++
        }
        Check(t.m.gap = 0, "step " i ": " t.m.gap " gap pixels (" t.m.gapBox ")")
        Check(nRound > 0 || t.m.corner = 0, "step " i ": " t.m.corner " corner pixels, although every window has square corners")
        Check(t.m.late = "", "step " i ": frames changed after the snap: " t.m.late)
        Out({sc: 33, step: i, roundCorners: nRound, gapPixels: t.m.gap, cornerPixels: t.m.corner, overlapPixels: t.m.overlap})
    }
}

; 33c. Control for 33: the library's line rule switched off (square corners always, no search for a
;      size without the line), which is the code before fix round 2. At 150% the gap test must see the
;      verifier's 1 px column, or it is blind to it.
Sc33C() {
    names := ["_LineClasses", "_SquareLeavesLine"], saved := Map()
    for n in names {
        saved[n] := Snap.GetOwnPropDesc(n)
        Snap.DefineProp(n, {call: (*) => false})
    }
    total := 0
    try {
        for i, rows in [[["gui-unaware", "LeftThird"], ["explorer", "CenterThird"], ["win32", "RightThird"]]
            , [["regedit", "LeftThird"], ["gui-unaware", "CenterThird"], ["explorer", "RightThird"]]
            , [["explorer", "LeftThird"], ["regedit", "CenterThird"], ["gui-unaware", "RightThird"]]] {
            t := TileStep(i, rows, "policy")
            total += t.m.gap
            Out({sc: "33c", step: i, gapPixels: t.m.gap, gapBox: t.m.gapBox})
        }
    } finally {
        for n in names
            Snap.DefineProp(n, saved[n])
    }
    Check(total > 0, "line rule off but 0 gap pixels: the gap test does not see the stretched window's line")
}

; 35. Bitmap-SHRUNK windows tiled with other apps (fix round 3): Font Viewer and AutoHotkey Guis opened at
;     a higher scale than the current one (the runner opens them at 150% then switches to 125% at 1920 x 1080,
;     and at 125% then 100% at 1360 x 768). Their DWM frame sits up to 1 px outside what Windows paints, so
;     the round-3 verifier saw 1 px desktop lines along their edges while every frame was on its cell. The
;     verifier's layouts plus row thirds, a centre half and the caption-less Gui at the left monitor edge.
;     Gap pixels must be 0 (two backdrops, the whole work area, monitor edges included), corner pixels 0,
;     no desktop in the 5 px inside each shrunk window's visible frame, every status within section 5.
ShrunkSteps() => [
    [["gui-resize", "TopLeftSixth"], ["notepad", "TopCenterSixth"], ["win32", "TopRightSixth"]
        , ["gui-nocaption-resize", "BottomLeftSixth"], ["regedit", "BottomCenterSixth"], ["gui-tool-resize", "BottomRightSixth"]],
    [["win32", "LeftThird"], ["explorer", "CenterThird"], ["gui-resize", "RightThird"]],
    [["gui-resize", "LeftHalf"], ["win32", "RightHalf"]],
    [["win32", "TopLeftQuarter"], ["regedit", "TopRightQuarter"], ["gui-resize", "BottomLeftQuarter"], ["explorer", "BottomRightQuarter"]],
    [["gui-nocaption-resize", "LeftHalf"], ["explorer", "RightHalf"]],
    [["regedit", "LeftThird"], ["gui-nocaption-resize", "CenterThird"], ["gui-tool-resize", "RightThird"]],
    [["gui-resize", "TopThird"], ["win32", "MiddleThird"], ["gui-tool-resize", "BottomThird"]],
    [["gui-nocaption-resize", "LeftFourth"], ["gui-resize", "CenterHalf"], ["win32", "RightFourth"]],
]
ShrunkKinds() => ["gui-resize", "win32", "gui-nocaption-resize", "gui-tool-resize"]

Sc35() {
    reg := RegMap(), wa := WorkArea()
    for k in ShrunkKinds()
        if Check(reg.Has(k), k " not open (open it at the higher scale before switching down)")
            Check(IsShrunk(reg[k]), k " is not bitmap-shrunk (window DPI " DllCall("GetDpiForWindow", "ptr", reg[k], "uint") ")")
    for i, rows in ShrunkSteps() {
        t := TileStep(i, rows, "policy")
        for p in t.placed {
            CheckGuarantee(p.kind " step " i, p.res, p.cell, wa)
            Check(p.res.status = "exact" || p.res.status = "approx", p.kind " step " i " status " p.res.status " " InsStr(p.res.err))
            if IsShrunk(p.hwnd) {
                holes := EdgeHoles(p.hwnd, p.res.frame)
                Check(holes = "", p.kind " step " i ": desktop inside the visible frame " RectStr(p.res.frame) ": " holes)
            }
        }
        Check(t.m.gap = 0, "step " i ": " t.m.gap " gap pixels (" t.m.gapBox ")")
        Check(t.m.corner = 0, "step " i ": " t.m.corner " corner pixels")
        Check(t.m.late = "", "step " i ": frames changed after the snap: " t.m.late)
        Out({sc: 35, step: i, gapPixels: t.m.gap, cornerPixels: t.m.corner})
    }
    ; the same windows from the states step 8 of the library leaves in one call
    for k in ["gui-resize", "win32"] {
        if !reg.Has(k)
            continue
        hwnd := reg[k]
        for st in [["maximized", "LeftHalf"], ["minimized", "RightThird"], ["min-from-max", "TopLeftQuarter"], ["arranged", "BottomRightSixth"]] {
            PrepState(hwnd, st[1])
            r := DoSnap("state-" st[1], k, hwnd, st[2])
            c := LayoutCell(wa, st[2])
            CheckGuarantee(k " from " st[1], r, c, wa)
            Check(r.status = "exact" || r.status = "approx", k " from " st[1] " status " r.status " " InsStr(r.err))
            Check(!WinGetMinMax(hwnd) && !IsArranged(hwnd), k " from " st[1] " still maximized, minimized or arranged")
            holes := EdgeHoles(hwnd, r.frame)
            Check(holes = "", k " from " st[1] ": desktop inside the visible frame " RectStr(r.frame) ": " holes)
        }
        PutFloating(hwnd)
    }
}

; 35c. Control for 35: the library's shrunk-window model switched off (the visible frame is the DWM frame,
;      no shrunk search), which is the code before fix round 3. The gap test must see the verifier's lines.
Sc35C() {
    names := ["_PaintedFrame", "_IsShrunk"], saved := Map()
    for n in names
        saved[n] := Snap.GetOwnPropDesc(n)
    Snap.DefineProp("_PaintedFrame", {call: (this, hwnd, fr, rc) => fr})
    Snap.DefineProp("_IsShrunk", {call: (*) => false})
    total := 0
    try {
        for i in [1, 2] {
            t := TileStep(i, ShrunkSteps()[i], "policy")
            total += t.m.gap
            Out({sc: "35c", step: i, gapPixels: t.m.gap, gapBox: t.m.gapBox})
        }
    } finally {
        for n in names
            Snap.DefineProp(n, saved[n])
    }
    Check(total > 0, "shrunk model off but 0 gap pixels: the gap test does not see the shrunk windows' lines")
}

; 23. 2 x 2 with a virtualized window
Sc23() {
    t := TileStep(1, [["gui-unaware", "TopLeftQuarter"], ["regedit", "TopRightQuarter"], ["notepad", "BottomLeftQuarter"], ["gui-resize", "BottomRightQuarter"]], "policy")
    Check(t.m.gap = 0, t.m.gap " gap pixels")
    wa := WorkArea()
    for p in t.placed {
        Check(p.res.status = "exact" || p.res.status = "approx", p.kind " status " p.res.status)
        e := RectErr(p.frame, p.cell)
        for side in ["l", "t", "r", "b"] {
            v := e.%side%, outer := p.cell.%side% = wa.%side%
            Check(outer ? (v = 0 || v = -1) : (v >= 0 && v <= 2), p.kind " edge " side " error " v)
        }
    }
}

; 24. work area shifted by a docked bar, from every start state
Sc24() {
    kinds := ["notepad", "explorer", "gui-resize", "gui-tool-resize"]
    reg := NeedKinds(kinds), n := 0, ok := 0
    for edge in ["top", "left"] {
        Run('"' A_AhkPath '" "' A_ScriptDir '\appbar.ahk" ' edge " " (edge = "top" ? 40 : 60))
        Sleep(2500)
        wa := WorkArea()
        Out({sc: 24, bar: edge, workArea: RectStr(wa)})
        Check(edge = "top" ? wa.t > 0 : wa.l > 0, "the app bar did not shift the work area")
        for k in kinds {
            hwnd := reg[k]
            for st in [["floating", "LeftHalf"], ["maximized", "TopLeftQuarter"], ["arranged", "RightThird"], ["minimized", "BottomRightQuarter"]] {
                PrepState(hwnd, st[1])
                r := DoSnap(edge "-" st[1], k, hwnd, st[2])
                n++
                if Check(r.status = "exact" && RectEq(FrameOf(hwnd), LayoutCell(wa, st[2])), k " " st[1] " with bar " edge ": " r.status " " InsStr(r.err))
                    ok++
            }
            PutFloating(hwnd)
        }
        RunWait('"' A_AhkPath '" "' A_ScriptDir '\appbar.ahk" off')
    }
    Out({sc: 24, exact: ok, of: n})
}

; 25. timing sweep: every kind, 30 snaps each, cycling through the helpers
Sc25() {
    kinds := ["win32", "regedit", "charmap", "notepad", "explorer", "conhost", "terminal", "edge", "vscode", "calc", "settings", "paint"
        , "taskmgr", "gui-resize", "gui-fixed", "gui-tool", "gui-tool-resize", "gui-nocaption-resize", "gui-minmax", "gui-pmv2"
        , "gui-unaware", "ahk-main"]
    reg := NeedKinds(kinds), i := 0
    for k in kinds {
        if !reg.Has(k)
            continue
        PutFloating(reg[k])
        loop 30 {
            L := Snap.Layouts[Mod(i++, Snap.Layouts.Length) + 1]
            r := DoSnap("sweep", k, reg[k], L.name)
            Check(r.status != "refused", k " " L.name " refused: " r.reason)
            Sleep(110)
        }
        PutFloating(reg[k])
    }
}
