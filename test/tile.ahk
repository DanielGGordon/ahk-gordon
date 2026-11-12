#Requires AutoHotkey v2.0
; tile.ahk -- tile registered test windows into a grid over the work area and count the desktop
; (backdrop) pixels that still show: the reference gap test.
;
;   test/vm.sh run tile.ahk <cols>x<rows> <kind> <kind> ... [naive] [square] [border=RRGGBB] [name=<tag>] [hold=<seconds>]
;
;   kinds      one per cell, row by row; "-" leaves a cell empty
;   naive      plain WinMove with the cell rectangle (no compensation): the control that must show gaps
;   square     DWMWA_WINDOW_CORNER_PREFERENCE = DONOTROUND on every tiled window (reset on exit)
;   border=RRGGBB  DWMWA_BORDER_COLOR on every tiled window (reset on exit); "none" removes the border
;   name=tag   screenshots go to C:\ahk-gordon\out\tile-<tag>.png (magenta backdrop) and
;              tile-<tag>-green.png (green backdrop); default tag "last"
;   hold=N     keep the layout and the backdrop on screen N seconds before exiting (for `winvm screenshot`)
;
; Cell edges are shared: x[i] = left + Round(i * width / cols). Neighbours use the identical coordinate.
; Output: one JSON line per window (cell, frame, error per side l/t/r/b, passes) and a summary with
; gapPixels (backdrop pixels in the work area away from cell corners), cornerPixels (near cell corners:
; rounded corners), overlapPixels (from the DWM frames).
#Include lib\winprobe.ahk

if A_Args.Length < 2 || !RegExMatch(A_Args[1], "^(\d+)x(\d+)$", &mm) {
    Say("usage: tile.ahk <cols>x<rows> <kind>... [naive] [square] [name=tag] [hold=seconds]")
    ExitApp(2)
}
cols := Integer(mm[1]), rows := Integer(mm[2])
naive := false, square := false, tag := "last", hold := 0, kinds := [], border := ""
loop A_Args.Length - 1 {
    a := A_Args[A_Index + 1]
    if a = "naive"
        naive := true
    else if a = "square"
        square := true
    else if SubStr(a, 1, 7) = "border="
        border := SubStr(a, 8)
    else if SubStr(a, 1, 5) = "name="
        tag := SubStr(a, 6)
    else if SubStr(a, 1, 5) = "hold="
        hold := Integer(SubStr(a, 6))
    else
        kinds.Push(a)
}
reg := Map()
for e in ReadRegistry()
    reg[e.kind] := e.hwnd
WA := WorkAreaOf().wa
xs := [], ys := []
loop cols + 1
    xs.Push(WA.l + Round((A_Index - 1) * WA.w / cols))
loop rows + 1
    ys.Push(WA.t + Round((A_Index - 1) * WA.h / rows))

placed := []
for i, kind in kinds {
    if i > cols * rows
        break
    if kind = "-"
        continue
    if !reg.Has(kind) {
        Out({kind: kind, error: "not registered (apps.ahk open " kind ")"})
        continue
    }
    hwnd := reg[kind]
    c := Mod(i - 1, cols) + 1, r := (i - 1) // cols + 1
    cell := MkRect(xs[c], ys[r], xs[c + 1] - xs[c], ys[r + 1] - ys[r])
    EnsureRestored(hwnd)
    if square
        DwmSetInt(hwnd, 33, 1)
    if border != "" {
        ; COLORREF is 0x00BBGGRR; 0xFFFFFFFE = DWMWA_COLOR_NONE
        rgb := border = "none" ? 0 : Integer("0x" border)
        DwmSetInt(hwnd, 34, border = "none" ? 0xFFFFFFFE : ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | (rgb >> 16))
    }
    if naive {
        WinMove(cell.l, cell.t, cell.w, cell.h, hwnd)
        f := WaitSettled(hwnd, 100, 1500), passes := 1
    } else {
        m := MoveFrame(hwnd, cell.l, cell.t, cell.w, cell.h, 4, 100, 1500)
        f := m.frame, passes := m.passes
    }
    placed.Push({kind: kind, hwnd: hwnd, cell: cell, frame: f})
    Out({kind: kind, cell: RectStr(cell), frame: RectStr(f), err: InsStr(RectErr(f, cell)), ok: RectEq(f, cell), passes: passes})
}

hw := []
for p in placed
    hw.Push(p.hwnd)
RaiseOverBackdrop(hw, true)
Sleep(700)

; ---- count what shows through: desktop = magenta shade over magenta AND green shade over green
DirCreate("C:\ahk-gordon\out")
png := "C:\ahk-gordon\out\tile-" tag ".png"
SaveScreenPng(png)
both := GrabBothBackdrops(WA.l, WA.t, WA.w, WA.h)
EnsureBackdrop(BACKDROP_GREEN)
Sleep(250)
SaveScreenPng(StrReplace(png, ".png", "-green.png"))
EnsureBackdrop(BACKDROP_MAGENTA)
gap := 0, corner := 0, gapBox := 0
y := WA.t, bufM := both.m.buf, bufG := both.g.buf, off := 0
while y < WA.b {
    x := WA.l
    while x < WA.r {
        v := NumGet(bufM, off, "uint")
        ; cheap green-channel test first: this loop runs a million times
        if (v & 0xFF00) <= 0x1400 && IsDesktop(v & 0xFFFFFF, NumGet(bufG, off, "uint") & 0xFFFFFF) {
            if NearJunction(x, y)
                corner++
            else {
                gap++
                if !gapBox
                    gapBox := {l: x, t: y, r: x, b: y}
                else
                    gapBox.l := Min(gapBox.l, x), gapBox.t := Min(gapBox.t, y), gapBox.r := Max(gapBox.r, x), gapBox.b := Max(gapBox.b, y)
            }
        }
        x++, off += 4
    }
    y++
}
overlap := 0
for ia, pa in placed
    for ib, pb in placed
        if ib > ia {
            w := Min(pa.frame.r, pb.frame.r) - Max(pa.frame.l, pb.frame.l), h := Min(pa.frame.b, pb.frame.b) - Max(pa.frame.t, pb.frame.t)
            if w > 0 && h > 0
                overlap += w * h
        }
; pixels across the first vertical and first horizontal seam (3 each side), over the magenta backdrop
seamV := "", seamH := ""
if cols > 1 {
    sy := (ys[1] + ys[2]) // 2
    loop 6
        seamV .= Format("{:06X}", Px(both.m, xs[2] - 4 + A_Index, sy)) (A_Index = 3 ? " | " : " ")
}
if rows > 1 {
    sx := (xs[1] + xs[2]) // 2
    loop 6
        seamH .= Format("{:06X}", Px(both.m, sx, ys[2] - 4 + A_Index)) (A_Index = 3 ? " | " : " ")
}
Out({summary: tag, border: border, seamAcrossVertical: seamV, seamAcrossHorizontal: seamH, grid: cols "x" rows, mode: naive ? "naive" : "compensated", square: square, workArea: RectStr(WA)
    , xEdges: Join(xs), yEdges: Join(ys), gapPixels: gap, gapBox: gapBox ? gapBox.l "," gapBox.t " to " gapBox.r "," gapBox.b : ""
    , cornerPixels: corner, overlapPixels: overlap, png: png})

if hold
    Sleep(hold * 1000)
for p in placed {
    if square
        DwmSetInt(p.hwnd, 33, 0)
    if border != ""
        DwmSetInt(p.hwnd, 34, 0xFFFFFFFF)       ; DWMWA_COLOR_DEFAULT
}
ExitApp(0)

NearJunction(x, y) {
    for ex in xs
        if x >= ex - 10 && x < ex + 10
            for ey in ys
                if y >= ey - 10 && y < ey + 10
                    return true
    return false
}

Join(arr) {
    s := ""
    for v in arr
        s .= (s = "" ? "" : ",") v
    return s
}
