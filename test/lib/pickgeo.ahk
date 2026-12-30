#Requires AutoHotkey v2.0
; pickgeo.ahk -- what the layout picker should look like, written out again from docs/picker-design.md
; (sections 2.1 to 2.7), NOT read from scripts\windows\snap-picker.ahk: the DIP table, S(), the tile order, the cell
; arithmetic, the palette, and a painter that draws the expected panel into a bitmap so that a screenshot
; can be compared with it pixel for pixel. Used by picker-test.ahk and picker-keys.ahk.
; Needs lib\winprobe.ahk (ScreenGrab, MkRect).

PG_S(d, dpi) => Max(1, Round(d * dpi / 96))
PG_Edge(start, len, n, i) => start + Floor(i * len / n)
PG_R(l, t, r, b) => {l: l, t: t, r: r, b: b, w: r - l, h: b - t}
PG_Inset(rc, d) => PG_R(rc.l + d, rc.t + d, rc.r - d, rc.b - d)
PG_Cell(I, cols, rows, col, row, cs := 1, rs := 1) => PG_R(PG_Edge(I.l, I.w, cols, col - 1), PG_Edge(I.t, I.h, rows, row - 1)
    , PG_Edge(I.l, I.w, cols, col - 1 + cs), PG_Edge(I.t, I.h, rows, row - 1 + rs))

; every layout of docs/design.md (name, label, cols, rows, col, row, colSpan, rowSpan, default key)
PG_LAYOUTS := Map()
PG_LAYOUTS.CaseSense := false
for row in [
    ["LeftHalf", "Left half", 2, 1, 1, 1, 1, 1, "Left"], ["RightHalf", "Right half", 2, 1, 2, 1, 1, 1, "Right"]
    , ["TopHalf", "Top half", 1, 2, 1, 1, 1, 1, "Up"], ["BottomHalf", "Bottom half", 1, 2, 1, 2, 1, 1, "Down"]
    , ["TopLeftQuarter", "Top-left quarter", 2, 2, 1, 1, 1, 1, "U"], ["TopRightQuarter", "Top-right quarter", 2, 2, 2, 1, 1, 1, "I"]
    , ["BottomLeftQuarter", "Bottom-left quarter", 2, 2, 1, 2, 1, 1, "J"], ["BottomRightQuarter", "Bottom-right quarter", 2, 2, 2, 2, 1, 1, "K"]
    , ["LeftThird", "Left third", 3, 1, 1, 1, 1, 1, "D"], ["CenterThird", "Centre third", 3, 1, 2, 1, 1, 1, "F"]
    , ["RightThird", "Right third", 3, 1, 3, 1, 1, 1, "G"], ["LeftTwoThirds", "Left two-thirds", 3, 1, 1, 1, 2, 1, "E"]
    , ["RightTwoThirds", "Right two-thirds", 3, 1, 2, 1, 2, 1, "T"]
    , ["TopThird", "Top third", 1, 3, 1, 1, 1, 1, "Y"], ["MiddleThird", "Middle third", 1, 3, 1, 2, 1, 1, "H"]
    , ["BottomThird", "Bottom third", 1, 3, 1, 3, 1, 1, "N"], ["TopTwoThirds", "Top two-thirds", 1, 3, 1, 1, 1, 2, "O"]
    , ["BottomTwoThirds", "Bottom two-thirds", 1, 3, 1, 2, 1, 2, "L"]
    , ["LeftFourth", "Left fourth (25%)", 4, 1, 1, 1, 1, 1, "C"], ["CenterHalf", "Centre half (50%)", 4, 1, 2, 1, 2, 1, "V"]
    , ["RightFourth", "Right fourth (25%)", 4, 1, 4, 1, 1, 1, "B"]
    , ["TopLeftSixth", "Top-left sixth", 3, 2, 1, 1, 1, 1, "7"], ["TopCenterSixth", "Top-centre sixth", 3, 2, 2, 1, 1, 1, "8"]
    , ["TopRightSixth", "Top-right sixth", 3, 2, 3, 1, 1, 1, "9"], ["BottomLeftSixth", "Bottom-left sixth", 3, 2, 1, 2, 1, 1, "M"]
    , ["BottomCenterSixth", "Bottom-centre sixth", 3, 2, 2, 2, 1, 1, ","], ["BottomRightSixth", "Bottom-right sixth", 3, 2, 3, 2, 1, 1, "."]
    , ["Full", "Whole work area", 1, 1, 1, 1, 1, 1, "Enter"]]
    PG_LAYOUTS[row[1]] := {name: row[1], label: row[2], cols: row[3], rows: row[4], col: row[5], row: row[6], cs: row[7], rs: row[8]
        , key: "Ctrl+Win+Alt+" row[9]}

; section 2.1: the first screen's order
PG_TILES := ["LeftHalf", "RightHalf", "TopHalf", "BottomHalf", "Full", "LeftThird", "CenterThird", "RightThird", "LeftTwoThirds"
    , "RightTwoThirds", "LeftFourth", "CenterHalf", "RightFourth"]
PG_GRIDS := [
    {id: "grid:Quarters", title: "Quarters", cols: 2, rows: 2, extras: []
        , cells: Map("1,1", "TopLeftQuarter", "2,1", "TopRightQuarter", "1,2", "BottomLeftQuarter", "2,2", "BottomRightQuarter")},
    {id: "grid:Sixths", title: "Sixths", cols: 3, rows: 2, extras: []
        , cells: Map("1,1", "TopLeftSixth", "2,1", "TopCenterSixth", "3,1", "TopRightSixth", "1,2", "BottomLeftSixth"
            , "2,2", "BottomCenterSixth", "3,2", "BottomRightSixth")},
    {id: "grid:Row thirds", title: "Row thirds", cols: 1, rows: 3, extras: ["TopTwoThirds", "BottomTwoThirds"]
        , cells: Map("1,1", "TopThird", "1,2", "MiddleThird", "1,3", "BottomThird")},
]
PG_GridById(id) {
    for g in PG_GRIDS
        if g.id = id
            return g
    return ""
}

PG_PALETTE := Map(
    "light", Map("panelBg", 0xF3F3F3, "panelBorder", 0xBDBDBD, "text", 0x1A1A1A, "text2", 0x5C5C5C, "divider", 0xDDDDDD
        , "tileHover", 0xE5E5E5, "tilePressed", 0xD6D6D6, "focus", 0x1A1A1A, "thumbBg", 0xFFFFFF, "thumbBorder", 0x8C8C8C
        , "thumbLine", 0xD4D4D4, "zone", 0x66727F, "zoneSoft", 0xC5CDD6, "accent", 0x0F6CBD, "accentSoft", 0xA6CCEE
        , "onAccent", 0xFFFFFF, "onSoft", 0x1A1A1A),
    "dark", Map("panelBg", 0x202020, "panelBorder", 0x484848, "text", 0xFFFFFF, "text2", 0xB8B8B8, "divider", 0x383838
        , "tileHover", 0x2D2D2D, "tilePressed", 0x3B3B3B, "focus", 0xFFFFFF, "thumbBg", 0x0F0F0F, "thumbBorder", 0x7A7A7A
        , "thumbLine", 0x3A3A3A, "zone", 0xA9B4C0, "zoneSoft", 0x4B5560, "accent", 0x60CDFF, "accentSoft", 0x2C6E8E
        , "onAccent", 0x000000, "onSoft", 0xFFFFFF))

; ---------------------------------------------------------------- geometry (section 2.3), panel-relative pixels
PG_Geometry(dpi) {
    S(d) => PG_S(d, dpi)
    pad := S(16), tw := S(88), th := S(60), tg := S(6), ln := S(1)
    cw := 5 * tw + 4 * tg
    g := {dpi: dpi, w: 2 * pad + cw, cw: cw, pad: pad, line: ln, ring: S(2), tw: tw, th: th, tg: tg}
    g.header := PG_R(pad, pad, pad + cw, pad + S(24))
    top := pad + S(24) + S(12)
    g.top := top
    g.tiles := [], g.gridTiles := []
    for i, name in PG_TILES {
        r := (i - 1) // 5, c := Mod(i - 1, 5)
        g.tiles.Push(PG_Tile("layout:" name, pad + c * (tw + tg), top + r * (th + tg), dpi, PG_LAYOUTS[name]))
    }
    y := top + 3 * th + 2 * tg + S(10)
    g.divider := PG_R(pad, y, pad + cw, y + ln)
    y += ln + S(10)
    g.secLabel := PG_R(pad, y, pad + cw, y + S(16))
    y += S(16) + S(6)
    for i, gr in PG_GRIDS
        g.gridTiles.Push(PG_Tile(gr.id, pad + (i - 1) * (tw + tg), y, dpi, {cols: gr.cols, rows: gr.rows, col: 1, row: 1, cs: gr.cols, rs: gr.rows}))
    y += th
    g.h := y + S(12) + ln + S(8) + S(20) + S(12)
    g.footDiv := PG_R(pad, y + S(12), pad + cw, y + S(12) + ln)
    g.footText := PG_R(pad, g.footDiv.b + S(8), pad + cw, g.footDiv.b + S(8) + S(20))
    g.grids := Map()
    for gr in PG_GRIDS {
        ex := gr.extras.Length > 0
        gw := Min(S(ex ? 352 : 464), cw), gh := S(ex ? 220 : 290)
        gx := pad + (cw - gw) // 2
        box := PG_R(gx, top, gx + gw, top + gh), J := PG_Inset(box, ln)
        sc := {box: box, J: J, cells: [], extras: [], back: PG_R(pad, pad, pad + S(68), pad + S(24))}
        loop gr.rows {
            r := A_Index
            loop gr.cols {
                c := A_Index
                rc := PG_Cell(J, gr.cols, gr.rows, c, r)
                vis := PG_R(rc.l + (c > 1 ? ln : 0), rc.t + (r > 1 ? ln : 0), rc.r - (c < gr.cols ? ln : 0), rc.b - (r < gr.rows ? ln : 0))
                name := gr.cells.Has(c "," r) ? gr.cells[c "," r] : ""
                sc.cells.Push({id: "cell:" c "," r, c: c, r: r, rect: rc, vis: vis, name: name
                    , label: name != "" ? PG_LAYOUTS[name].label : "Column " c ", row " r
                    , lay: {cols: gr.cols, rows: gr.rows, col: c, row: r, cs: 1, rs: 1}})
            }
        }
        if ex {
            n := gr.extras.Length, rowW := n * tw + (n - 1) * tg
            for i, name in gr.extras
                sc.extras.Push(PG_Tile("layout:" name, pad + (cw - rowW) // 2 + (i - 1) * (tw + tg), top + gh + S(15), dpi, PG_LAYOUTS[name]))
        }
        g.grids[gr.id] := sc
    }
    return g
}

PG_Tile(id, x, y, dpi, lay) {
    S(d) => PG_S(d, dpi)
    tw := S(88), th := S(60), bw := S(64), bh := S(40), ln := S(1)
    bx := x + (tw - bw) // 2, by := y + (th - bh) // 2
    thumb := PG_R(bx, by, bx + bw, by + bh), I := PG_Inset(thumb, ln)
    return {id: id, rect: PG_R(x, y, x + tw, y + th), thumb: thumb, I: I, lay: lay
        , fill: PG_Cell(I, lay.cols, lay.rows, lay.col, lay.row, lay.cs, lay.rs), name: lay.HasOwnProp("name") ? lay.name : ""}
}

; Panel position on a work area (section 2.3)
PG_PanelPos(g, wa) => {x: Max(wa.l + (wa.w - g.w) // 2, wa.l), y: Max(wa.t + (wa.h - g.h) // 2, wa.t)}

; every item of a screen with its hit rectangle: [{id, rect, lay?}]
PG_Items(g, screen) {
    out := []
    if screen = "first" {
        for t in g.tiles
            out.Push(t)
        for t in g.gridTiles
            out.Push(t)
    } else {
        sc := g.grids[screen]
        out.Push({id: "back", rect: sc.back})
        for c in sc.cells
            out.Push(c)
        for t in sc.extras
            out.Push(t)
    }
    return out
}

PG_ItemById(g, screen, id) {
    for it in PG_Items(g, screen)
        if it.id = id
            return it
    return ""
}

; ---------------------------------------------------------------- the expected picture
; state: {screen, cur ("" or an id), by ("mouse" | "keys"), pressed (bool), edge ("square" | "round")}
; Returns {w, h, bits: Buffer of 0x00RRGGBB, care: Buffer of bytes (1 = compare this pixel), notes}
PG_Paint(g, theme, state) {
    P := PG_PALETTE[theme], w := g.w, h := g.h, ln := g.line, dpi := g.dpi
    S(d) => PG_S(d, dpi)
    exp := Buffer(w * h * 4, 0), care := Buffer(w * h, 1)
    Fill(rc, tok) {
        local col := P[tok], fl := Max(rc.l, 0), fr := Min(rc.r, w), fy := Max(rc.t, 0), fo := 0
        if fr <= fl
            return
        while fy < Min(rc.b, h) {
            fo := (fy * w + fl) * 4
            loop fr - fl
                NumPut("uint", col, exp, fo), fo += 4
            fy++
        }
    }
    Ignore(rc) {
        local il := Max(rc.l, 0), ir := Min(rc.r, w), iy := Max(rc.t, 0)
        if ir <= il
            return
        while iy < Min(rc.b, h) {
            DllCall("RtlFillMemory", "ptr", care.Ptr + iy * w + il, "uptr", ir - il, "uchar", 0)
            iy++
        }
    }
    Ring(rc, th, tok) {
        Fill(PG_R(rc.l, rc.t, rc.r, rc.t + th), tok), Fill(PG_R(rc.l, rc.b - th, rc.r, rc.b), tok)
        Fill(PG_R(rc.l, rc.t, rc.l + th, rc.b), tok), Fill(PG_R(rc.r - th, rc.t, rc.r, rc.b), tok)
    }
    Lines(I, cols, rows, width, before, tok) {
        local lx := 0, ly := 0
        loop cols - 1 {
            lx := PG_Edge(I.l, I.w, cols, A_Index)
            Fill(PG_R(lx - before, I.t, lx - before + width, I.b), tok)
        }
        loop rows - 1 {
            ly := PG_Edge(I.t, I.h, rows, A_Index)
            Fill(PG_R(I.l, ly - before, I.r, ly - before + width), tok)
        }
    }
    Tile(t, kind) {
        local cur := state.cur = t.id
        if cur
            Fill(t.rect, state.pressed ? "tilePressed" : "tileHover")
        if cur && state.by = "keys"
            Ring(t.rect, g.ring, "focus")
        Ring(t.thumb, ln, "thumbBorder")
        if kind = "layout" {
            Fill(t.I, "thumbBg")
            Lines(t.I, t.lay.cols, t.lay.rows, ln, 0, "thumbLine")
            Fill(t.fill, cur ? "accent" : "zone")
        } else {
            Fill(t.I, cur ? "accentSoft" : "zoneSoft")
            Lines(t.I, t.lay.cols, t.lay.rows, ln, 0, "thumbBg")
        }
    }
    Fill(PG_R(0, 0, w, h), "panelBg")
    if state.edge = "round" {
        Ignore(PG_R(0, 0, w, ln)), Ignore(PG_R(0, h - ln, w, h)), Ignore(PG_R(0, 0, ln, h)), Ignore(PG_R(w - ln, 0, w, h))
        for c in [[0, 0], [w - S(8), 0], [0, h - S(8)], [w - S(8), h - S(8)]]
            Ignore(PG_R(c[1], c[2], c[1] + S(8), c[2] + S(8)))
    } else
        Ring(PG_R(0, 0, w, h), ln, "panelBorder")
    ; text: the header (after Back), the section line, the footer, large cell labels
    Fill(g.footDiv, "divider")
    Ignore(g.footText)
    if state.screen = "first" {
        Ignore(g.header)
        for t in g.tiles
            Tile(t, "layout")
        for t in g.gridTiles
            Tile(t, "grid")
        Fill(g.divider, "divider")
        Ignore(g.secLabel)
    } else {
        sc := g.grids[state.screen], gr := PG_GridById(state.screen)
        b := sc.back
        if state.cur = "back"
            Fill(b, state.pressed ? "tilePressed" : "tileHover")
        Ignore(PG_R(b.l + S(4), b.t, b.r - S(4), b.b))                ; the Back label
        Ignore(PG_R(b.r, g.header.t, g.header.r, g.header.b))          ; group title and target title
        Ring(sc.box, ln, "thumbBorder")
        Fill(sc.J, "thumbBg")
        for c in sc.cells
            Fill(c.rect, state.cur = c.id ? "accent" : "zoneSoft")
        Lines(sc.J, gr.cols, gr.rows, 2 * ln, ln, "thumbBg")
        for c in sc.cells {
            v := c.vis, pd := S(6)
            if v.w >= S(72) && v.h >= S(24) {
                ; one line of text, vertically centred: a band of S(20) around the middle of the inset cell
                ins := PG_R(v.l + pd, v.t + pd, v.r - pd, v.b - pd), cy := (ins.t + ins.b) // 2
                Ignore(PG_R(ins.l, Max(ins.t, cy - S(10)), ins.r, Min(ins.b, cy + S(10))))
            }
            if state.cur = c.id && state.by = "keys"
                Ring(v, g.ring, "focus")
        }
        for t in sc.extras
            Tile(t, "layout")
    }
    return {w: w, h: h, bits: exp, care: care}
}

; Compare a ScreenGrab of the panel (same size) with PG_Paint's picture. Returns {bad, cared, first: [..]}
PG_Compare(grab, exp) {
    w := exp.w, h := exp.h, bad := 0, cared := 0, first := []
    rowBytes := w * 4, ones := Buffer(w, 1)
    loop h {
        y := A_Index - 1
        allCare := DllCall("ntdll\RtlCompareMemory", "ptr", exp.care.Ptr + y * w, "ptr", ones, "uptr", w, "uptr") = w
        if allCare && DllCall("ntdll\RtlCompareMemory", "ptr", exp.bits.Ptr + y * rowBytes, "ptr", grab.buf.Ptr + y * rowBytes
            , "uptr", rowBytes, "uptr") = rowBytes {
            cared += w
            continue
        }
        off := y * rowBytes, coff := y * w
        loop w {
            if NumGet(exp.care, coff, "uchar") {
                cared++
                e := NumGet(exp.bits, off, "uint") & 0xFFFFFF, a := NumGet(grab.buf, off, "uint") & 0xFFFFFF
                if e != a {
                    bad++
                    if first.Length < 8
                        first.Push((A_Index - 1) "," y " want " Format("{:06X}", e) " got " Format("{:06X}", a))
                }
            }
            off += 4, coff++
        }
    }
    return {bad: bad, cared: cared, first: first}
}

; bounding box of the pixels of one colour inside rc of a grab (screen coordinates), or "" when none
PG_BBox(grab, rc, rgb) {
    l := 1e9, t := 1e9, r := -1e9, b := -1e9
    y := rc.t
    while y < rc.b {
        x := rc.l
        while x < rc.r {
            if Px(grab, x, y) = rgb
                l := Min(l, x), t := Min(t, y), r := Max(r, x + 1), b := Max(b, y + 1)
            x++
        }
        y++
    }
    return r < 0 ? "" : PG_R(l, t, r, b)
}

PG_Translate(rc, dx, dy) => PG_R(rc.l + dx, rc.t + dy, rc.r + dx, rc.b + dy)

; save the expected picture as a PNG (for a reviewer: expected next to actual)
PG_SaveExpected(exp, path) {
    bi := Buffer(40, 0)
    NumPut("uint", 40, "int", exp.w, "int", -exp.h, "ushort", 1, "ushort", 32, bi)
    hdc := DllCall("GetDC", "ptr", 0, "ptr")
    hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
    DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
    DllCall("RtlMoveMemory", "ptr", bits, "ptr", exp.bits, "uptr", exp.w * exp.h * 4)
    DllCall("LoadLibrary", "str", "gdiplus", "ptr")
    si := Buffer(24, 0), NumPut("uint", 1, si)
    DllCall("gdiplus\GdiplusStartup", "ptr*", &tok := 0, "ptr", si, "ptr", 0)
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", hbm, "ptr", 0, "ptr*", &bmp := 0)
    clsid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "ptr", clsid)
    try FileDelete(path)
    DllCall("gdiplus\GdipSaveImageToFile", "ptr", bmp, "wstr", path, "ptr", clsid, "ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "ptr", bmp)
    DllCall("gdiplus\GdiplusShutdown", "ptr", tok)
    DllCall("DeleteObject", "ptr", hbm)
}
