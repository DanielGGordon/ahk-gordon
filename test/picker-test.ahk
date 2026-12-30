#Requires AutoHotkey v2.0
#SingleInstance Off
; picker-test.ahk -- in-process tests of the layout picker (scripts\windows\snap-picker.ahk, docs/picker-design.md
; section 9). Includes the library; compares with test\lib\pickgeo.ahk, which writes the design's geometry,
; order and palette out again on its own.
;
;   test/vm.sh run picker-test.ahk model                 P1 model, P2 the table drives it, P3 geometry at 96..192 DPI
;   test/vm.sh run picker-test.ahk pixels [tag=D1]        P4/P5/P14/P16: every screen and item state, light and dark, against
;                                                        the expected picture pixel for pixel (opens regedit if needed)
;   test/vm.sh run picker-test.ahk checkA                 section 11 check A: does DWM round and border the panel?
;   test/vm.sh run picker-test.ahk gone                   P20: target closed while the panel is open, then a pick
;   test/vm.sh run picker-test.ahk gdi                    P28: the process's GDI object count does not grow over 40 DPI changes
;                                                        (fonts are deleted only after the DC's own font is selected back)
;   test/vm.sh bg  picker-test.ahk show=<what> [theme=dark] [backdrop]     show mode, for screenshots, until
;   test/vm.sh run picker-test.ahk stop                   ... this ends it
;
; show=<what>: first | hover:<LayoutName> | pressed:<LayoutName> | keys:<LayoutName> | gridtile:<Group> (hovered)
;   | gridtilekeys:<Group> | grid:<Group> | grid:<Group>:c,r (that cell current by mouse) | gridkeys:<Group>:c,r
;   | extra:<Group>:<LayoutName> | back:<Group> (Back hovered)
; The panel opens on the regedit test window with StayOpen, so it stays while screenshots are taken.
; Exit code 1 on any failure. One JSON line per check on stdout.
#Include lib\winprobe.ahk
#Include lib\pickgeo.ahk
#Include ..\scripts\windows\snap-picker.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
CoordMode("Mouse", "Screen")
SetKeyDelay(-1, -1)

OUT_DIR := "C:\ahk-gordon\out"
STOP_FILE := "C:\ahk-gordon\run\picker-show.stop"
DirCreate(OUT_DIR)
ARGS := Map()
for a in A_Args {
    if RegExMatch(a, "^([^=]+)=(.*)$", &m)
        ARGS[m[1]] := m[2]
    else
        ARGS[a] := ""
}
FAILS := 0
Check(name, ok, extra := "") {
    global FAILS
    o := {check: name, pass: ok ? 1 : 0}
    if IsObject(extra)
        for k, v in extra.OwnProps()
            o.%k% := v
    Out(o)
    if !ok
        FAILS++
    return ok
}

; the key table of hotkeys.ahk, so the footer has its hints (same actions, not bound here)
TEST_KEYS := [["Left", SnapLeftHalf], ["Right", SnapRightHalf], ["Up", SnapTopHalf], ["Down", SnapBottomHalf]
    , ["u", SnapTopLeftQuarter], ["i", SnapTopRightQuarter], ["j", SnapBottomLeftQuarter], ["k", SnapBottomRightQuarter]
    , ["d", SnapLeftThird], ["f", SnapCenterThird], ["g", SnapRightThird], ["e", SnapLeftTwoThirds], ["t", SnapRightTwoThirds]
    , ["c", SnapLeftFourth], ["v", SnapCenterHalf], ["b", SnapRightFourth], ["y", SnapTopThird], ["h", SnapMiddleThird]
    , ["n", SnapBottomThird], ["o", SnapTopTwoThirds], ["l", SnapBottomTwoThirds], ["7", SnapTopLeftSixth]
    , ["8", SnapTopCenterSixth], ["9", SnapTopRightSixth], ["m", SnapBottomLeftSixth], [",", SnapBottomCenterSixth]
    , [".", SnapBottomRightSixth], ["Enter", SnapFull]]
SnapPicker.BuildHints("^#!", TEST_KEYS)

if ARGS.Has("stop") {
    FileAppend("", STOP_FILE)
    Sleep(1500)
    try FileDelete(STOP_FILE)
    ExitApp(0)
}
if ARGS.Has("model") {
    TestModel()
    Out({summary: "picker-test model", fails: FAILS, pass: FAILS = 0})
    ExitApp(FAILS ? 1 : 0)
}
if ARGS.Has("checkA") {
    CheckA()
    ExitApp(0)
}
if ARGS.Has("pixels") {
    TestPixels(ARGS.Has("tag") ? ARGS["tag"] : "x")
    Out({summary: "picker-test pixels", fails: FAILS, pass: FAILS = 0})
    ExitApp(FAILS ? 1 : 0)
}
if ARGS.Has("gone") {
    TestGone()
    Out({summary: "picker-test gone", fails: FAILS, pass: FAILS = 0})
    ExitApp(FAILS ? 1 : 0)
}
if ARGS.Has("gdi") {
    TestGdi()
    Out({summary: "picker-test gdi", fails: FAILS, pass: FAILS = 0})
    ExitApp(FAILS ? 1 : 0)
}
if ARGS.Has("show") {
    ShowMode(ARGS["show"])
    ExitApp(0)
}
Say("usage: picker-test.ahk model | pixels [tag=D1] | checkA | gone | gdi | show=<what> [theme=dark] [backdrop] | stop")
ExitApp(2)

; ================================================================ P1, P2, P3
TestModel() {
    diffs := []
    Cmp(what, a, b) {
        if !RectEq(a, b)
            diffs.Push(what " " RectStr(a) " want " RectStr(b))
    }
    m := SnapPicker.Model()
    names := ""
    for L in m.tiles
        names .= (names = "" ? "" : ",") L.name
    want := ""
    for n in PG_TILES
        want .= (want = "" ? "" : ",") n
    Check("P1 layout tiles in order", names = want, {got: names})
    gs := ""
    for gr in m.grids
        gs .= (gs = "" ? "" : ",") gr.id " " gr.cols "x" gr.rows
    Check("P1 grid tiles in order", gs = "grid:Quarters 2x2,grid:Sixths 3x2,grid:Row thirds 1x3", {got: gs})
    ex := ""
    for L in m.grids[3].extras
        ex .= (ex = "" ? "" : ",") L.name
    Check("P1 row-thirds extras", ex = "TopTwoThirds,BottomTwoThirds", {got: ex})
    ; every layout reachable exactly once: a tile, a labelled cell of a grid, or an extra tile
    seen := Map()
    seen.CaseSense := false
    for L in m.tiles
        seen[L.name] := (seen.Has(L.name) ? seen[L.name] : 0) + 1
    for gr in m.grids {
        for k, L in gr.cells
            seen[L.name] := (seen.Has(L.name) ? seen[L.name] : 0) + 1
        for L in gr.extras
            seen[L.name] := (seen.Has(L.name) ? seen[L.name] : 0) + 1
    }
    bad := ""
    for name, lay in PG_LAYOUTS
        if !seen.Has(name) || seen[name] != 1
            bad .= " " name "=" (seen.Has(name) ? seen[name] : 0)
    Check("P1 each of the 28 layouts reachable exactly once", bad = "" && seen.Count = 28, {bad: bad, count: seen.Count})

    ; P3: geometry against pickgeo at 96, 120, 144; invariants at 168 and 192 too
    for dpi in [96, 120, 144, 168, 192] {
        g := SnapPicker.Geometry(dpi), e := PG_Geometry(dpi)
        diffs := []
        if g.w != e.w || g.h != e.h
            diffs.Push("panel " g.w "x" g.h " want " e.w "x" e.h)
        Cmp("header", g.header, e.header), Cmp("footText", g.footText, e.footText), Cmp("footDiv", g.footDiv, e.footDiv)
        Cmp("divider", g.first.divider, e.divider), Cmp("secLabel", g.first.secLabel, e.secLabel)
        all := []
        for t in e.tiles
            all.Push(t)
        for t in e.gridTiles
            all.Push(t)
        for i, t in all {
            it := g.first.items[i]
            if it.id != t.id
                diffs.Push("item " i " is " it.id " want " t.id)
            Cmp(t.id " rect", it.rect, t.rect), Cmp(t.id " thumb", it.thumb, t.thumb), Cmp(t.id " interior", it.interior, t.I)
            if InStr(t.id, "layout:") = 1
                Cmp(t.id " fill", it.fill, t.fill)
        }
        for gr in PG_GRIDS {
            sc := g.grids[gr.id], es := e.grids[gr.id]
            Cmp(gr.id " box", sc.box, es.box), Cmp(gr.id " back", sc.items[1].rect, es.back)
            k := 1
            for c in es.cells {
                k++
                it := sc.items[k]
                if it.id != c.id
                    diffs.Push(gr.id " item " k " is " it.id " want " c.id)
                Cmp(gr.id " " c.id, it.rect, c.rect), Cmp(gr.id " " c.id " vis", it.fill, c.vis)
                if it.label != c.label
                    diffs.Push(gr.id " " c.id " label " it.label " want " c.label)
            }
            for t in es.extras {
                k++
                it := sc.items[k]
                Cmp(gr.id " " t.id, it.rect, t.rect), Cmp(gr.id " " t.id " fill", it.fill, t.fill)
            }
        }
        ; invariants: same tile sizes, same gaps, no overlap, inside the panel
        sizes := Map(), inv := ""
        for it in g.first.items
            sizes[it.rect.w "x" it.rect.h] := 1
        if sizes.Count != 1
            inv .= " tile sizes differ;"
        rects := []
        for it in g.first.items
            rects.Push(it.rect)
        for gr in PG_GRIDS
            for it in g.grids[gr.id].items
                rects.Push(it.rect)
        for it in g.first.items
            if it.rect.l < 0 || it.rect.t < 0 || it.rect.r > g.w || it.rect.b > g.h
                inv .= " " it.id " outside;"
        for i, a in g.first.items
            for j2, b in g.first.items
                if j2 > i && a.rect.l < b.rect.r && b.rect.l < a.rect.r && a.rect.t < b.rect.b && b.rect.t < a.rect.b
                    inv .= " " a.id " overlaps " b.id ";"
        gaps := Map()
        for i, a in g.first.items
            if i > 1 && g.first.items[i - 1].rect.t = a.rect.t
                gaps[a.rect.l - g.first.items[i - 1].rect.r] := 1
        if gaps.Count != 1
            inv .= " horizontal gaps differ;"
        ; every thumbnail cell is Snap.CellRect of its interior
        for it in g.first.items
            if it.kind = "layout" && !RectEq(it.fill, Snap.CellRect(it.interior, it.cols, it.rows, it.col, it.row, it.colSpan, it.rowSpan))
                inv .= " " it.id " fill is not CellRect;"
        detail := ""
        for d in diffs
            if A_Index <= 6
                detail .= d "; "
        Check("P3 geometry at " dpi " DPI", (dpi > 144 || diffs.Length = 0) && inv = ""
            , {panel: g.w "x" g.h, mismatches: dpi > 144 ? "n/a" : diffs.Length, first: detail, invariants: inv})
    }

    ; P3: the literal numbers of the table in section 2.3
    spec := Map(96, [496, 400, 16, 52, 16, 287, 12, 10, 64, 40, 254, 265, 359, 368, 20, "16,52 464x290", "72,52 352x220", "157,287"]
        , 120, [622, 502, 20, 65, 20, 361, 15, 12, 80, 50, 319, 333, 451, 462, 25, "21,65 580x363", "91,65 440x275", "197,359"]
        , 144, [744, 601, 24, 78, 24, 431, 18, 15, 96, 60, 381, 398, 539, 553, 30, "24,78 696x435", "108,78 528x330", "235,431"])
    for dpi, v in spec {
        g := SnapPicker.Geometry(dpi)
        t1 := g.first.items[1], gt := g.first.items[14]
        got := [g.w, g.h, t1.rect.l, t1.rect.t, gt.rect.l, gt.rect.t, t1.thumb.l - t1.rect.l, t1.thumb.t - t1.rect.t, t1.thumb.w
            , t1.thumb.h, g.first.divider.t, g.first.secLabel.t, g.footDiv.t, g.footText.t, g.footText.h
            , RectStr(g.grids["grid:Sixths"].box), RectStr(g.grids["grid:Row thirds"].box)
            , g.grids["grid:Row thirds"].items[5].rect.l "," g.grids["grid:Row thirds"].items[5].rect.t]
        bad := ""
        for i, x in v
            if got[i] != x
                bad .= " [" i "] " got[i] " want " x
        Check("P3 section 2.3 table at " dpi " DPI", bad = "", {bad: bad})
    }

    ; P2: two rows added at run time; the model and the layout follow
    rows := [["TestNinth", "Centre ninth", "Ninths", 3, 3, 2, 2, 1, 1], ["TestWide", "Top half, left three quarters", "Halves", 4, 2, 1, 1, 3, 1]]
    added := []
    for r in rows {
        L := {name: r[1], label: r[2], group: r[3], cols: r[4], rows: r[5], col: r[6], row: r[7], colSpan: r[8], rowSpan: r[9]}
        Snap.Layouts.Push(L), Snap.LayoutIndex[L.name] := L, added.Push(L)
    }
    ; TestWide belongs to Halves, whose rows come first in the table: put it after BottomHalf as a table row would be
    Snap.Layouts.RemoveAt(Snap.Layouts.Length)
    Snap.Layouts.InsertAt(5, added[2])
    m2 := SnapPicker.Model()
    names := ""
    for L in m2.tiles
        names .= (names = "" ? "" : ",") L.name
    Check("P2 TestWide is the fifth layout tile", m2.tiles.Length = 14 && m2.tiles[5].name = "TestWide" && m2.tiles[6].name = "Full", {got: names})
    gr := m2.grids[m2.grids.Length]
    labels := ""
    loop 3 {
        r := A_Index
        loop 3
            labels .= (gr.cells.Has(A_Index "," r) ? gr.cells[A_Index "," r].label : "Column " A_Index ", row " r) "|"
    }
    g2 := SnapPicker.Geometry(96)
    sc := g2.grids.Has("grid:Ninths") ? g2.grids["grid:Ninths"] : ""
    cellIds := ""
    if IsObject(sc)
        for it in sc.items
            if it.kind = "cell"
                cellIds .= it.label "|"
    ; the section 2.3 sum for 14 layout tiles (3 rows) and 4 grid tiles (1 row) at 96 DPI is unchanged: 400
    Check("P2 a fourth grid tile grid:Ninths 3x3", gr.id = "grid:Ninths" && gr.cols = 3 && gr.rows = 3
        && IsObject(sc) && InStr(cellIds, "Column 1, row 1|Column 2, row 1|Column 3, row 1|Column 1, row 2|Centre ninth|") = 1
        && g2.h = 400 && g2.first.items.Length = 18, {cells: cellIds, panelH: g2.h, items: g2.first.items.Length})
    ; restore the table
    for L in added {
        for i, x in Snap.Layouts
            if x = L {
                Snap.Layouts.RemoveAt(i)
                break
            }
        Snap.LayoutIndex.Delete(L.name)
    }
    Check("P2 table restored", Snap.Layouts.Length = 28 && SnapPicker.Model().tiles.Length = 13)
}

; ================================================================ helpers for on-screen tests
Regedit() {
    for e in ReadRegistry()
        if e.kind = "regedit"
            return e.hwnd
    RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open regedit > C:\ahk-gordon\run\apps-open.log 2>&1"', , "Hide")
    for e in ReadRegistry()
        if e.kind = "regedit"
            return e.hwnd
    return 0
}

PrepTarget(hwnd) {
    EnsureRestored(hwnd)
    wa := WorkAreaOf(hwnd).wa
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", wa.l + 170, "int", wa.t + 90, "int", 720, "int", 520, "uint", 0x0014)
    WinActivate(hwnd), WinWaitActive(hwnd, , 2)
}

OpenOn(hwnd, theme) {
    SnapPicker.Theme := theme
    SnapPicker.StayOpen := true
    if SnapPicker.IsOpen
        SnapPicker.Close("esc")
    PrepTarget(hwnd)
    return SnapPicker.Open(hwnd)
}

; ================================================================ P4, P5, P14, P16: pixel for pixel
TestPixels(tag) {
    hwnd := Regedit()
    if !Check("regedit open", hwnd)
        return
    wa := WorkAreaOf(hwnd).wa
    ; the pointer off the panel: on this VM the cursor is drawn into the screen image, and after a resolution
    ; change it sits at the screen centre, on the panel (a fix-round-1 rerun saw it as 117 wrong pixels)
    MouseMove(wa.r - 3, wa.t + 3, 0)
    dpi := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
    DllCall("shcore\GetDpiForMonitor", "ptr", WorkAreaOf(hwnd).hmon, "int", 0, "uint*", &dpi := 0, "uint*", &dy := 0)
    e := PG_Geometry(dpi)
    states := [["first", "", "mouse", false], ["first", "layout:CenterThird", "mouse", false], ["first", "layout:CenterThird", "mouse", true]
        , ["first", "layout:LeftHalf", "keys", false], ["first", "grid:Sixths", "mouse", false], ["first", "grid:Row thirds", "keys", false]]
    for gr in PG_GRIDS {
        states.Push([gr.id, "", "mouse", false], [gr.id, "cell:1,1", "mouse", false], [gr.id, "cell:" gr.cols "," gr.rows, "keys", false]
            , [gr.id, "back", "mouse", false])
        if gr.extras.Length
            states.Push([gr.id, "layout:" gr.extras[2], "mouse", false], [gr.id, "layout:" gr.extras[1], "keys", false])
    }
    for theme in ["light", "dark"] {
        if !Check("open " theme, OpenOn(hwnd, theme))
            continue
        pw := SnapPicker.Hwnd
        r := RectOf(pw), p := PG_PanelPos(e, wa)
        Check("P14 panel position " theme, r.l = p.x && r.t = p.y && r.w = e.w && r.h = e.h, {got: RectStr(r), want: p.x "," p.y " " e.w "x" e.h})
        Check("P15 panel DPI", DllCall("GetDpiForWindow", "ptr", pw, "uint") = dpi, {panelDpi: DllCall("GetDpiForWindow", "ptr", pw, "uint"), monitorDpi: dpi})
        for st in states {
            SnapPicker.SetState(st[1], st[2], st[3], st[4])
            Sleep(90)
            grab := ScreenGrab(r.l, r.t, r.w, r.h)
            exp := PG_Paint(e, theme, {screen: st[1], cur: st[2], by: st[3], pressed: st[4], edge: SnapPicker.Edge})
            cmp := PG_Compare(grab, exp)
            name := StrReplace(StrReplace(st[1] "-" (st[2] = "" ? "idle" : st[2]) "-" st[3] (st[4] ? "-pressed" : ""), ":", "_"), " ", "_")
            file := OUT_DIR "\" tag "-pick-" theme "-" name ".png"
            SaveScreenPng(file, r.l, r.t, r.w, r.h)
            if cmp.bad
                PG_SaveExpected(exp, OUT_DIR "\" tag "-pick-" theme "-" name "-EXPECTED.png")
            ; the footer text the picker drew
            fwant := ""
            if st[2] = "" || st[2] = "back"
                fwant := st[1] = "first" ? "Click where the window should go" : "Click a cell"
            else if InStr(st[2], "layout:") = 1
                fwant := PG_LAYOUTS[SubStr(st[2], 8)].label
            else if InStr(st[2], "grid:") = 1
                fwant := PG_GridById(st[2]).title
            else {
                gr := PG_GridById(st[1])
                for c in e.grids[st[1]].cells
                    if c.id = st[2]
                        fwant := c.label
            }
            hint := ""
            if InStr(st[2], "layout:") = 1
                hint := PG_LAYOUTS[SubStr(st[2], 8)].key
            else if InStr(st[2], "cell:") = 1 {
                for c in e.grids[st[1]].cells
                    if c.id = st[2] && c.name != ""
                        hint := PG_LAYOUTS[c.name].key
            } else if InStr(st[2], "grid:") = 1
                hint := PG_GridById(st[2]).cols " x " PG_GridById(st[2]).rows " grid, click to open"
            Check("P4/P5 pixels " theme " " st[1] " " (st[2] = "" ? "idle" : st[2]) " " st[3] (st[4] ? " pressed" : "")
                , cmp.bad = 0 && SnapPicker.Footer = fwant && SnapPicker.FooterKey = hint
                , {badPixels: cmp.bad, comparedPixels: cmp.cared, first: cmp.first, footer: SnapPicker.Footer " | " SnapPicker.FooterKey
                    , wantFooter: fwant " | " hint, png: file})
        }
        ; control: the same screenshot compared with the other palette must fail
        SnapPicker.SetState("first", "", "mouse", false)
        Sleep(90)
        grab := ScreenGrab(r.l, r.t, r.w, r.h)
        other := theme = "light" ? "dark" : "light"
        cmp := PG_Compare(grab, PG_Paint(e, other, {screen: "first", cur: "", by: "mouse", pressed: false, edge: SnapPicker.Edge}))
        Check("control: " theme " panel against the " other " palette fails", cmp.bad > 1000, {badPixels: cmp.bad})
        ; P26 (picker fix round 1): every text of the header stands on one baseline
        for scr in ["first", PG_GRIDS[2].id] {
            SnapPicker.SetState(scr, "", "mouse", false)
            Sleep(90)
            hb := HeaderBaselines(r, e, PG_PALETTE[theme]["panelBg"])
            same := hb.segs.Length >= (scr = "first" ? 2 : 3)
            for sg in hb.segs
                same := same && sg.row = hb.segs[1].row
            Check("P26 header texts on one baseline " theme " " scr, same, {segments: hb.str})
        }
        SnapPicker.StayOpen := false
        SnapPicker.Close("esc")
    }
    ; P16: "auto" follows AppsUseLightTheme at the next opening; the value is put back
    key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    had := true
    try orig := RegRead(key, "AppsUseLightTheme")
    catch
        had := false, orig := 1
    for v in [0, 1] {
        RegWrite(v, "REG_DWORD", key, "AppsUseLightTheme")
        OpenOn(hwnd, "auto")
        Sleep(90)
        r := RectOf(SnapPicker.Hwnd)
        grab := ScreenGrab(r.l, r.t, r.w, r.h)
        want := v = 0 ? "dark" : "light"
        cmp := PG_Compare(grab, PG_Paint(e, want, {screen: "first", cur: "", by: "mouse", pressed: false, edge: SnapPicker.Edge}))
        Check("P16 auto theme follows AppsUseLightTheme=" v, cmp.bad = 0, {badPixels: cmp.bad, want: want})
        SnapPicker.StayOpen := false
        SnapPicker.Close("esc")
    }
    if had
        RegWrite(orig, "REG_DWORD", key, "AppsUseLightTheme")
    else
        RegDelete(key, "AppsUseLightTheme")
    SnapPicker.Theme := "auto"
}

; The header's pieces of text (ink runs separated by more than S(8) empty columns; pieces are S(TITLE_GAP) apart) and the baseline row of
; each: the most common bottom row of the strongly inked columns (descenders are a minority of the columns).
HeaderBaselines(r, e, bg) {
    hd := e.header, x0 := r.l + hd.l, y0 := r.t + hd.t, w := hd.r - hd.l, h := hd.b - hd.t
    grab := ScreenGrab(x0, y0, w, h)
    Lum(c) => ((c >> 16) & 0xFF) + ((c >> 8) & 0xFF) + (c & 0xFF)
    bl := Lum(bg)
    con := [], maxc := 0
    loop w {
        x := A_Index - 1, col := []
        loop h {
            v := Abs(Lum(Px(grab, x0 + x, y0 + A_Index - 1)) - bl)
            col.Push(v), maxc := Max(maxc, v)
        }
        con.Push(col)
    }
    gapMin := PG_S(8, e.dpi), segs := [], cur := "", empty := 0      ; Back's arrow is S(6) to S(7) from "Back"
    loop w {
        col := con[A_Index], x := A_Index - 1
        bottom := -1
        for i, v in col
            if v * 2 >= maxc
                bottom := i - 1
        if bottom < 0 {
            empty++
            if IsObject(cur) && empty > gapMin
                segs.Push(cur), cur := ""
            continue
        }
        empty := 0
        if !IsObject(cur)
            cur := {l: x, r: x, bottoms: Map()}
        cur.r := x
        cur.bottoms[bottom] := (cur.bottoms.Has(bottom) ? cur.bottoms[bottom] : 0) + 1
    }
    if IsObject(cur)
        segs.Push(cur)
    str := ""
    for sg in segs {
        best := -1, n := 0
        for row, k in sg.bottoms
            if k > n
                best := row, n := k
        sg.row := best
        str .= sg.l "-" sg.r ":" best " "
    }
    return {segs: segs, str: RTrim(str)}
}

; ================================================================ P28: no GDI object leak on DPI changes
TestGdi() {
    SnapPicker.Init()
    GdiCount() => DllCall("GetGuiResources", "ptr", DllCall("GetCurrentProcess", "ptr"), "uint", 0, "uint")
    Cycle() {
        for dpi in [120, 144, 168, 96] {
            SnapPicker._Prepare(dpi, "light")
            SnapPicker._SetScreen("first")
            SnapPicker.Render()
        }
    }
    Cycle()                                       ; first pass: every size once
    n0 := GdiCount()
    loop 10
        Cycle()
    n1 := GdiCount()
    ; control: the count does see fonts: five fonts made and not deleted
    leak := []
    loop 5
        leak.Push(SnapPicker._Font(-20 - A_Index, 400))
    n2 := GdiCount()
    for f in leak
        DllCall("DeleteObject", "ptr", f)
    ; what deleting a font that is still selected does (the defect the round-1 review named): DeleteObject's
    ; answer and the count once the DC lets go of it (reported, not judged)
    dc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    f := SnapPicker._Font(-17, 400)
    n3 := GdiCount()
    orig := DllCall("SelectObject", "ptr", dc, "ptr", f, "ptr")
    del := DllCall("DeleteObject", "ptr", f, "int")
    n4 := GdiCount()
    DllCall("SelectObject", "ptr", dc, "ptr", orig, "ptr")
    n5 := GdiCount()
    DllCall("DeleteDC", "ptr", dc)
    Out({check: "P28 info: DeleteObject on a selected font", returned: del, countWithFont: n3, afterDelete: n4, afterDeselect: n5})
    Check("P28 GDI objects stable over 40 DPI changes", n1 <= n0 && n2 = n1 + 5, {before: n0, after: n1, controlFiveFonts: n2 - n1})
}

; ================================================================ section 11 check A
CheckA() {
    hwnd := Regedit()
    PrepTarget(hwnd)
    bd := EnsureBackdrop(BACKDROP_MAGENTA)
    ToTop(bd)
    SnapPicker.Edge := "round"
    SnapPicker.Theme := "light"
    SnapPicker.StayOpen := true
    SnapPicker.Open(hwnd)
    Sleep(300)
    r := RectOf(SnapPicker.Hwnd)
    g := ScreenGrab(r.l - 2, r.t - 2, r.w + 4, r.h + 4)
    corner := Px(g, r.l, r.t), edge := Px(g, r.l + r.w // 2, r.t), inner := Px(g, r.l + r.w // 2, r.t + 1)
    outside := Px(g, r.l + r.w // 2, r.t - 1)
    SaveScreenPng(OUT_DIR "\checkA-round.png", r.l - 20, r.t - 20, 120, 120)
    round := IsBackdrop(corner) && edge = 0xBDBDBD
    Out({checkA: "round", panel: RectStr(r), cornerPixel: Format("{:06X}", corner), topEdgeMid: Format("{:06X}", edge)
        , belowEdge: Format("{:06X}", inner), aboveEdge: Format("{:06X}", outside), cornerIsBackdrop: IsBackdrop(corner)
        , edgeIsPanelBorder: edge = 0xBDBDBD, ship: round ? "round" : "square"})
    SnapPicker.StayOpen := false
    SnapPicker.Close("esc")
    SnapPicker.Edge := "square"
    SnapPicker.Open(hwnd)
    SnapPicker.StayOpen := true
    Sleep(300)
    r := RectOf(SnapPicker.Hwnd)
    SaveScreenPng(OUT_DIR "\checkA-square.png", r.l - 20, r.t - 20, 120, 120)
    g := ScreenGrab(r.l - 2, r.t - 2, r.w + 4, r.h + 4)
    Out({checkA: "square", cornerPixel: Format("{:06X}", Px(g, r.l, r.t)), topEdgeMid: Format("{:06X}", Px(g, r.l + r.w // 2, r.t))
        , aboveEdge: Format("{:06X}", Px(g, r.l + r.w // 2, r.t - 1))})
    SnapPicker.StayOpen := false
    SnapPicker.Close("esc")
}

; ================================================================ P20: the target closes while the panel is open
TestGone() {
    ; a throw-away Gui of this process as the target
    tg := Gui("+Resize", "picker-gone-target")
    tg.BackColor := "2E7D32"
    tg.Show("x200 y150 w500 h300")
    WinWaitActive(tg.Hwnd, , 2)
    others := Map()
    for e in ReadRegistry()
        others[e.hwnd] := RectStr(FrameOf(e.hwnd))
    SnapPicker.Theme := "auto"
    ok := SnapPicker.Open(tg.Hwnd)
    th := tg.Hwnd
    tg.Destroy()
    Sleep(100)
    it := SnapPicker._byId["layout:LeftHalf"]
    SnapPicker._Activate(it, "mouse", Win32.QPC())
    moved := ""
    for h, fr in others
        if RectStr(FrameOf(h)) != fr
            moved .= " " h
    onScreen := DllCall("IsWindowVisible", "ptr", SnapPicker.Hwnd) && RectOf(SnapPicker.Hwnd).l > -20000
    Check("P20 target gone: panel closed, nothing moved", ok && !SnapPicker.IsOpen && !onScreen
        && moved = "", {opened: ok, moved: moved})
}

; ================================================================ show mode
ShowMode(what) {
    hwnd := Regedit()
    theme := ARGS.Has("theme") ? ARGS["theme"] : "light"
    try FileDelete(STOP_FILE)
    if ARGS.Has("backdrop") {
        bd := EnsureBackdrop(ARGS["backdrop"] = "green" ? BACKDROP_GREEN : BACKDROP_MAGENTA)
        ToTop(bd)
    }
    OpenOn(hwnd, theme)
    p := StrSplit(what, ":")
    gid := p.Length >= 2 ? "grid:" p[2] : ""
    switch p[1] {
        case "first":        SnapPicker.SetState("first")
        case "hover":        SnapPicker.SetState("first", "layout:" p[2], "mouse")
        case "pressed":      SnapPicker.SetState("first", "layout:" p[2], "mouse", true)
        case "keys":         SnapPicker.SetState("first", "layout:" p[2], "keys")
        case "gridtile":     SnapPicker.SetState("first", gid, "mouse")
        case "gridtilekeys": SnapPicker.SetState("first", gid, "keys")
        case "grid":         SnapPicker.SetState(gid, p.Length >= 3 ? "cell:" p[3] : "", "mouse")
        case "gridkeys":     SnapPicker.SetState(gid, "cell:" (p.Length >= 3 ? p[3] : "1,1"), "keys")
        case "extra":        SnapPicker.SetState(gid, "layout:" p[3], "mouse")
        case "back":         SnapPicker.SetState(gid, "back", "mouse")
        default:
            Say("unknown show=" what)
            ExitApp(2)
    }
    Out({show: what, theme: theme, panel: RectStr(RectOf(SnapPicker.Hwnd)), footer: SnapPicker.Footer " | " SnapPicker.FooterKey})
    while !FileExist(STOP_FILE)
        Sleep(200)
    SnapPicker.StayOpen := false
    SnapPicker.Close("esc")
}
