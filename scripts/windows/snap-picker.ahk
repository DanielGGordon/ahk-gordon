#Requires AutoHotkey v2.0
; snap-picker.ahk -- the layout picker: a small panel of thumbnails; a click snaps the window you were in.
; Specification: docs/picker-design.md.
;
;   #Include scripts\windows\snap-picker.ahk
;   SnapPickerBind("^#!", "Space", SnapKeys)      ; Ctrl+Win+Alt+Space opens it; SnapKeys supplies the key hints
;
; One window, created hidden at script start, no controls, drawn with GDI rectangles into an off-screen
; bitmap in physical pixels and copied to the screen with BitBlt. Its tiles come from Snap.Layouts and
; Snap.Groups. A pick is the library's ordinary snap, Snap.ToCell, on the window that was active when the
; picker opened (SnapPicker.Target); the picker never places a window itself.
#Include %A_LineFile%\..\..\..\lib\snap.ahk

class SnapPicker {
    ; ---------------------------------------------------------------- settings
    static Theme := "auto"           ; "auto" follows Windows' app theme (read at every opening); "light" or "dark" forces one
    static Edge := "round"           ; "round": DWM rounds the corners and draws the edge (section 11 check A); "square": the picker draws a 1-DIP ring
    static LogFile := ""             ; JSON-lines log; "" at Init() = the environment variable SNAP_PICKER_LOG (normally unset)
    static StayOpen := false         ; tests and screenshots: true ignores "away" (a click elsewhere)

    ; ---------------------------------------------------------------- state (read-only for callers)
    static IsOpen := false
    static Hwnd := 0                 ; the panel
    static Target := 0               ; the window a pick snaps; never the panel
    static Items := []               ; the items of the screen now showing
    static Screen := "first"         ; "first" or the id of the grid showing ("grid:Sixths")
    static Cur := ""                 ; the current item's id, or ""
    static CurBy := ""               ; "mouse" or "keys"
    static Footer := ""              ; the footer's left text (label or prompt)
    static FooterKey := ""           ; the key hint after it, or ""
    static Last := ""                ; the last pick {id, by, ms, handMs, res}
    static Key := "Space"            ; the picker key (with Modifier)
    static Modifier := "^#!"
    static Hints := Map()            ; layout name -> "Ctrl+Win+Alt+E"

    ; ---------------------------------------------------------------- the DIP table (section 2.3)
    static DIP := {PAD: 16, HEAD_H: 24, HEAD_GAP: 12, TILE_W: 88, TILE_H: 60, TILE_GAP: 6, THUMB_W: 64, THUMB_H: 40
        , LINE: 1, RING: 2, SEC_GAP: 10, SEC_LABEL_H: 16, SEC_LABEL_GAP: 6, FOOT_GAP: 12, FOOT_PAD: 8, FOOT_H: 20
        , PAD_BOTTOM: 12, COLS: 5, BIG_W: 464, BIG_H: 290, MID_W: 352, MID_H: 220, EXTRA_GAP: 15, BACK_W: 68
        , TITLE_GAP: 10, HINT_GAP: 12, CELL_PAD: 6, LABEL_MIN_W: 72, LABEL_MIN_H: 24, DBL_SLOP: 4
        , BODY: 12, TITLE: 15}

    ; ---------------------------------------------------------------- the palette (section 2.7), 0xRRGGBB
    static Palettes := Map(
        "light", {panelBg: 0xF3F3F3, panelBorder: 0xBDBDBD, text: 0x1A1A1A, text2: 0x5C5C5C, divider: 0xDDDDDD
            , tileHover: 0xE5E5E5, tilePressed: 0xD6D6D6, focus: 0x1A1A1A, thumbBg: 0xFFFFFF, thumbBorder: 0x8C8C8C
            , thumbLine: 0xD4D4D4, zone: 0x66727F, zoneSoft: 0xC5CDD6, accent: 0x0F6CBD, accentSoft: 0xA6CCEE
            , onAccent: 0xFFFFFF, onSoft: 0x1A1A1A},
        "dark", {panelBg: 0x202020, panelBorder: 0x484848, text: 0xFFFFFF, text2: 0xB8B8B8, divider: 0x383838
            , tileHover: 0x2D2D2D, tilePressed: 0x3B3B3B, focus: 0xFFFFFF, thumbBg: 0x0F0F0F, thumbBorder: 0x7A7A7A
            , thumbLine: 0x3A3A3A, zone: 0xA9B4C0, zoneSoft: 0x4B5560, accent: 0x60CDFF, accentSoft: 0x2C6E8E
            , onAccent: 0x000000, onSoft: 0xFFFFFF})

    ; ---------------------------------------------------------------- internal
    static _gui := 0, _dc := 0, _bmp := 0, _bmpOld := 0, _fontOld := 0, _fBody := 0, _fTitle := 0
    static _bmpW := 0, _bmpH := 0, _fontDpi := 0
    static _geo := "", _pal := "", _themeName := "", _title := "", _rc := 0
    static _pressed := "", _pressedOver := false, _capture := false
    static _closing := false, _opening := false, _keyHeld := false, _heldKey := "", _heldTimer := 0
    static _openPt := "", _lastPt := "", _tracking := false, _switch := ""
    static _byId := Map(), _inited := false, _t0 := 0, _geoKey := "", _renderMs := 0
    static _handTo := 0, _handToT := 0, _handToTimer := 0, _fgCb := 0, _fgHook := 0, _bmpShownW := 0, _bmpShownH := 0
    static _strayTimer := 0, _ascBody := 0, _ascTitle := 0, _hTitle := 0

    ; ================================================================ public API

    ; Create the hidden panel, fonts and bitmap (for the primary monitor) and render once, so that opening
    ; has nothing left to create. Called by SnapPickerBind.
    static Init() {
        if this._inited
            return
        this._inited := true
        if this.LogFile = ""
            this.LogFile := EnvGet("SNAP_PICKER_LOG")
        this._t0 := Win32.QPC()
        old := Win32.EnterPhysical()
        try {
            ; created in the per-monitor-v2 thread context and with -DPIScale: never bitmap-stretched by
            ; Windows, never scaled by AutoHotkey; the picker lays itself out in physical pixels
            this._gui := Gui("+AlwaysOnTop -Caption +ToolWindow -SysMenu -MinimizeBox -DPIScale", "Snap picker")
            this._gui.BackColor := "F3F3F3"
            this._gui.OnEvent("Escape", (*) => SnapPicker.Close("esc"))
            this._gui.OnEvent("Close", (*) => (SnapPicker.Close("esc"), true))
            this.Hwnd := this._gui.Hwnd
            Snap.Exclude[this.Hwnd] := "picker"                  ; never a target of a snap or a multi-window layout
            Win32.DwmSetInt(this.Hwnd, 3, 1)                     ; DWMWA_TRANSITIONS_FORCEDISABLED: no open/close animation
            DllCall("imm32\ImmAssociateContextEx", "ptr", this.Hwnd, "ptr", 0, "uint", 0)   ; no input method: nothing to type into
            hdc := DllCall("GetDC", "ptr", 0, "ptr")
            this._dc := DllCall("CreateCompatibleDC", "ptr", hdc, "ptr")
            DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
            this._fontOld := DllCall("GetCurrentObject", "ptr", this._dc, "uint", 6, "ptr")     ; OBJ_FONT: put back before a font is deleted
            DllCall("SetBkMode", "ptr", this._dc, "int", 1)       ; TRANSPARENT
            this._rc := Buffer(16, 0)
            hmon := DllCall("MonitorFromPoint", "int64", 0, "uint", 1, "ptr")     ; the primary monitor
            this._Prepare(Win32.MonitorDpi(hmon) || 96, this._ReadTheme())
            this._title := ""
            this._SetScreen("first")
            this.Render()
            ; The panel is shown once and then lives parked far off the screen while closed: opening it is a
            ; move onto the screen, which this VM's compositor puts on the screen one frame (about 16 ms)
            ; sooner than showing a hidden window (test/showprobe.ahk: median 33 against 50 ms, 25 tries each).
            this._Place(-32000, -32000, this._geo.w, this._geo.h, 0x0040)
            this.Present()
            this._bmpShownW := this._geo.w, this._bmpShownH := this._geo.h
        } finally
            Win32.LeavePhysical(old)
        for msg, fn in Map(0x000F, "_OnPaint", 0x0014, "_OnErase", 0x0200, "_OnMouseMove", 0x02A3, "_OnMouseLeave"
            , 0x0201, "_OnLButtonDown", 0x0203, "_OnLButtonDown", 0x0202, "_OnLButtonUp", 0x0100, "_OnKeyDown"
            , 0x0104, "_OnSysKeyDown", 0x0112, "_OnSysCommand", 0x0006, "_OnActivate", 0x007E, "_OnDisplay"
            , 0x02E0, "_OnDisplay", 0x0204, "_OnSwallow", 0x0205, "_OnSwallow", 0x0207, "_OnSwallow", 0x0208, "_OnSwallow"
            , 0x020A, "_OnSwallow")
            OnMessage(msg, ObjBindMethod(SnapPicker, fn))
        ; a snap key pressed while the panel is the active window acts on the target (section 5.7)
        Snap.Resolve := ObjBindMethod(SnapPicker, "_Resolve")
        ; "away" (section 5.5): any other window becoming the foreground window while the panel is open. Also
        ; seen through WM_ACTIVATE, but a panel activated with attached thread input did not always get it.
        this._fgCb := CallbackCreate(ObjBindMethod(SnapPicker, "_OnForeground"), "F", 7)
        this._fgHook := DllCall("SetWinEventHook", "uint", 3, "uint", 3, "ptr", 0, "ptr", this._fgCb, "uint", 0, "uint", 0, "uint", 0, "ptr")
        this._heldTimer := ObjBindMethod(SnapPicker, "_HeldTick")
        this._handToTimer := ObjBindMethod(SnapPicker, "_HandOffTick")
        this._strayTimer := ObjBindMethod(SnapPicker, "_StrayTick")
        OnExit(ObjBindMethod(SnapPicker, "_OnExit"))
    }

    ; The hotkey's function: open, or close when open. A held key's repeats do nothing (section 5.6): until
    ; `key` is released, a press of any picker key is ignored. `key` is the key that was pressed, without
    ; its modifiers ("F24" for keyboard-keys.ahk's Shift+Alt+F24); "" means the picker key (SnapPicker.Key).
    static Toggle(key := "") {
        t0 := Win32.QPC()
        if !this._inited
            this.Init()                          ; creates the timer _HeldTick runs on
        if this._keyHeld
            return
        this._keyHeld := true, this._heldKey := key != "" ? key : this.Key
        SetTimer(this._heldTimer, 20)
        this.Open("A", t0)
    }

    ; Open the panel for a window ("A" = the foreground window, or a HWND). Returns true when it opened.
    static Open(win := "A", t0 := 0) {
        if !t0
            t0 := Win32.QPC()
        if !this._inited
            this.Init()
        if this.IsOpen {
            this.Close("hotkey")
            return false
        }
        prevCritical := A_IsCritical
        Critical(1000)
        old := Win32.EnterPhysical()
        try {
            if win = "A"
                hwnd := DllCall("GetForegroundWindow", "ptr")
            else if IsInteger(win)
                hwnd := Integer(win)
            else
                hwnd := WinExist(win)
            if hwnd = this.Hwnd && this._handTo && Win32.IsWindow(this._handTo) {    ; reopened while Alt is still held
                hwnd := this._handTo, this._handTo := 0
                SetTimer(this._handToTimer, 0)
            }
            why := Snap.Eligibility(hwnd)                  ; the panel itself is "picker" (Snap.Exclude, set in Init)
            if why != "" {
                if Snap.Notify != "off"
                    this._Tip(why = "no-frame" ? "Snap picker: this window has no frame to snap" : "Snap picker: click a window first")
                this._Log("refuse", {reason: why, target: Format("0x{:X}", hwnd)})
                return false
            }
            this.Target := hwnd
            T := [Win32.QPC()]
            mi := Win32.MonitorInfo(Win32.MonitorOfWindow(hwnd))
            dpi := Win32.MonitorDpi(mi.hmon) || 96
            this._Prepare(dpi, this._ReadTheme())
            this._title := this._TitleOf(hwnd)
            T.Push(Win32.QPC())
            this.Cur := "", this.CurBy := "", this._pressed := "", this._pressedOver := false, this._switch := ""
            this._SetScreen("first")
            tr := Win32.QPC()
            this.Render()
            this._renderMs := Win32.QPC() - tr
            g := this._geo, work := mi.work
            x := Max(work.l + (work.w - g.w) // 2, work.l), y := Max(work.t + (work.h - g.h) // 2, work.t)
            this._opening := true, this._closing := false
            T.Push(Win32.QPC())
            if g.w = this._bmpShownW && g.h = this._bmpShownH
                this.Present()                   ; into the parked window, so the first frame on the screen is complete
            this._Place(x, y, g.w, g.h, 0x0040)                                ; + SWP_SHOWWINDOW (if it was hidden)
            T.Push(Win32.QPC())
            this._openPt := this._CursorPos(), this._lastPt := this._openPt
            this.IsOpen := true
            this.Present()                       ; the picture first: taking the focus waits for the target's deactivation
            this._bmpShownW := g.w, this._bmpShownH := g.h
            T.Push(Win32.QPC())
            DllCall("SetForegroundWindow", "ptr", this.Hwnd)
            how := "direct"
            T.Push(Win32.QPC())
            if DllCall("GetForegroundWindow", "ptr") != this.Hwnd {
                how := "fallback"
                SetWinDelay(-1)
                try WinActivate(this.Hwnd)
                if DllCall("GetForegroundWindow", "ptr") != this.Hwnd {
                    this.IsOpen := false
                    this._Off()
                    this._opening := false
                    this._Tip("Snap picker: could not take the keyboard focus")
                    this._Log("close", {why: "nofocus"})
                    return false
                }
            }
            this.Present()                       ; again: harmless, and covers a repaint the activation may have asked for
            this._opening := false
            t1 := Win32.QPC()
            T.Push(t1)
            steps := ""
            for i, name in ["prepare", "render", "place", "show", "foreground", "present"]
                steps .= name "=" Round(T[i + 1] - T[i], 2) " "
            this._Log("open", {ms: Round(t1 - t0, 2), qpcIn: Round(t0, 1), qpcOut: Round(t1, 1), steps: RTrim(steps), activate: how, dpi: dpi, theme: this._themeName
                , panel: Win32.RectStr(Win32.Rect(this.Hwnd)), target: Format("0x{:X}", hwnd)})
            return true
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
    }

    ; Close the panel (section 5.5). `why`: esc, hotkey, away, display (pick, redirect and gone close
    ; through their own paths).
    static Close(why := "esc") {
        if !this.IsOpen
            return false
        this.IsOpen := false
        this._closing := true
        old := Win32.EnterPhysical()
        try {
            if this._capture
                DllCall("ReleaseCapture"), this._capture := false
            if (why = "esc" || why = "hotkey") && Win32.IsWindow(this.Target)
                this._HandOff(this.Target)
            else
                this._Off()
        } finally {
            Win32.LeavePhysical(old)
            this._closing := false
        }
        this._pressed := "", this._pressedOver := false
        this._Log("close", {why: why})
        return true
    }

    ; {tiles: [layout...], grids: [{id, group, title, cols, rows, cells: Map("c,r" -> layout), extras: [layout...]}]}
    static Model() {
        order := [], kind := Map()
        kind.CaseSense := false
        for g in Snap.Groups
            if !kind.Has(g.name)
                order.Push(g.name), kind[g.name] := g.picker
        for L in Snap.Layouts
            if !kind.Has(L.group)
                order.Push(L.group), kind[L.group] := "grid"
        tiles := [], grids := []
        for gname in order {
            if kind[gname] = "tiles" {
                for L in Snap.Layouts
                    if L.group = gname
                        tiles.Push(L)
                continue
            }
            seen := Map(), list := []
            for L in Snap.Layouts {
                if L.group != gname
                    continue
                k := L.cols "x" L.rows
                if !seen.Has(k) {
                    seen[k] := {group: gname, cols: L.cols, rows: L.rows, cells: Map(), extras: []}
                    list.Push(seen[k])
                }
                gr := seen[k]
                if L.colSpan = 1 && L.rowSpan = 1 {
                    if !gr.cells.Has(L.col "," L.row)
                        gr.cells[L.col "," L.row] := L
                } else
                    gr.extras.Push(L)
            }
            for gr in list {
                multi := list.Length > 1
                gr.title := multi ? gname " (" gr.cols " x " gr.rows ")" : gname
                gr.id := multi ? "grid:" gname ":" gr.cols "x" gr.rows : "grid:" gname
                grids.Push(gr)
            }
        }
        return {tiles: tiles, grids: grids}
    }

    ; Panel size and every item of both kinds of screen, in panel-relative physical pixels, for a DPI.
    ; Positions are sums of scaled sizes (section 2.3), so every tile and every gap has the same size.
    static Geometry(dpi, model := "") {
        if !IsObject(model)
            model := this.Model()
        D := this.DIP
        Z(n) => Max(1, Round(n * dpi / 96))
        pad := Z(D.PAD), ln := Z(D.LINE)
        cw := D.COLS * Z(D.TILE_W) + (D.COLS - 1) * Z(D.TILE_GAP)
        g := {dpi: dpi, w: 2 * pad + cw, h: 0, contentW: cw, pad: pad, line: ln, ring: Z(D.RING), Z: Z}
        g.header := Win32.LTRB(pad, pad, pad + cw, pad + Z(D.HEAD_H))
        top := pad + Z(D.HEAD_H) + Z(D.HEAD_GAP)
        g.contentTop := top
        first := {items: [], rows: [], divider: "", secLabel: ""}
        y := this._TileRows(first, model.tiles, "layout", top, g, false)
        if model.grids.Length {
            y += Z(D.SEC_GAP)
            first.divider := Win32.LTRB(pad, y, pad + cw, y + ln)
            y += ln + Z(D.SEC_GAP)
            first.secLabel := Win32.LTRB(pad, y, pad + cw, y + Z(D.SEC_LABEL_H))
            y += Z(D.SEC_LABEL_H) + Z(D.SEC_LABEL_GAP)
            y := this._TileRows(first, model.grids, "grid", y, g, false)
        }
        need := y
        grids := Map()
        for gr in model.grids {
            sc := {grid: gr, items: [], rows: []}
            hasX := gr.extras.Length > 0
            gw := Min(hasX ? Z(D.MID_W) : Z(D.BIG_W), cw), gh := hasX ? Z(D.MID_H) : Z(D.BIG_H)
            gx := pad + (cw - gw) // 2
            sc.box := Win32.LTRB(gx, top, gx + gw, top + gh)
            J := Win32.LTRB(gx + ln, top + ln, gx + gw - ln, top + gh - ln)
            sc.interior := J
            sc.items.Push({id: "back", kind: "back", rect: Win32.LTRB(pad, pad, pad + Z(D.BACK_W), pad + Z(D.HEAD_H)), label: ""})
            loop gr.rows {
                r := A_Index, rowIds := []
                loop gr.cols {
                    c := A_Index
                    rc := Snap.CellRect(J, gr.cols, gr.rows, c, r)
                    vis := Win32.LTRB(rc.l + (c > 1 ? ln : 0), rc.t + (r > 1 ? ln : 0)
                        , rc.r - (c < gr.cols ? ln : 0), rc.b - (r < gr.rows ? ln : 0))
                    L := gr.cells.Has(c "," r) ? gr.cells[c "," r] : ""
                    it := {id: "cell:" c "," r, kind: "cell", rect: rc, fill: vis, cols: gr.cols, rows: gr.rows, col: c, row: r
                        , colSpan: 1, rowSpan: 1, layout: L, label: IsObject(L) ? L.label : "Column " c ", row " r}
                    sc.items.Push(it), rowIds.Push(it.id)
                }
                sc.rows.Push(rowIds)
            }
            y2 := top + gh
            if hasX
                y2 := this._TileRows(sc, gr.extras, "layout", top + gh + Z(D.EXTRA_GAP), g, true)
            need := Max(need, y2)
            grids[gr.id] := sc
        }
        g.h := need + Z(D.FOOT_GAP) + ln + Z(D.FOOT_PAD) + Z(D.FOOT_H) + Z(D.PAD_BOTTOM)
        ft := g.h - Z(D.PAD_BOTTOM) - Z(D.FOOT_H)
        g.footText := Win32.LTRB(pad, ft, pad + cw, ft + Z(D.FOOT_H))
        fd := ft - Z(D.FOOT_PAD) - ln
        g.footDiv := Win32.LTRB(pad, fd, pad + cw, fd + ln)
        g.first := first, g.grids := grids
        return g
    }

    ; Draw the whole current screen, state included, into the off-screen bitmap.
    static Render() {
        g := this._geo, P := this._pal, D := this.DIP, Z := g.Z, ln := g.line
        this._Fill(0, 0, g.w, g.h, P.panelBg)
        if this.Edge != "round"
            this._Ring(Win32.LTRB(0, 0, g.w, g.h), ln, P.panelBorder)
        sc := this.Screen = "first" ? g.first : g.grids[this.Screen]
        ; header: its texts share one baseline, the title's with the title vertically centred in the line
        ; (section 2.6), so the smaller body text does not sit higher than the title
        hd := g.header, x := hd.l
        base := hd.t + (hd.h - this._hTitle) // 2 + this._ascTitle
        if this.Screen != "first" {
            b := sc.items[1]
            st := this._StateOf(b)
            if st.bg != ""
                this._FillR(b.rect, P.%st.bg%)
            this._Text(Chr(0x2190) " Back", b.rect, "body", P.text, 0x1, base)    ; DT_CENTER
            x := b.rect.r + Z(D.TITLE_GAP)
            title := sc.grid.title
        } else
            title := "Snap window"
        w := this._Text(title, Win32.LTRB(x, hd.t, hd.r, hd.b), "title", P.text, 0x8000, base)
        x += w + Z(D.TITLE_GAP)
        if x < hd.r && this._title != ""
            this._Text(this._title, Win32.LTRB(x, hd.t, hd.r, hd.b), "body", P.text2, 0x8000, base)
        ; content
        if this.Screen = "first" {
            for it in sc.items
                this._DrawTile(it)
            if IsObject(sc.divider) {
                this._FillR(sc.divider, P.divider)
                this._Text("More grids: pick a grid, then a cell", sc.secLabel, "body", P.text2, 0x8000)
            }
        } else {
            this._DrawGrid(sc)
            for it in sc.items
                if it.kind = "layout"
                    this._DrawTile(it)
        }
        ; footer
        this._FillR(g.footDiv, P.divider)
        ft := g.footText
        right := this.Screen = "first" ? "Esc: close" : "Backspace: back    Esc: close"
        wr := this._Text(right, ft, "body", P.text2, 0x2)                        ; DT_RIGHT
        leftR := ft.r - wr - Z(D.HINT_GAP)
        label := "", hint := ""
        if this.Cur != "" && this._byId.Has(this.Cur) {
            it := this._byId[this.Cur]
            if it.kind = "grid"
                label := it.grid.title, hint := it.grid.cols " x " it.grid.rows " grid, click to open"
            else if it.kind = "layout" || it.kind = "cell" {
                label := it.label
                if IsObject(it.layout) && this.Hints.Has(it.layout.name)
                    hint := this.Hints[it.layout.name]
            }
        }
        this.Footer := label, this.FooterKey := hint
        if label = "" {
            this.Footer := this.Screen = "first" ? "Click where the window should go" : "Click a cell"
            this._Text(this.Footer, Win32.LTRB(ft.l, ft.t, leftR, ft.b), "body", P.text2, 0x8000)
        } else {
            w1 := this._Text(label, Win32.LTRB(ft.l, ft.t, leftR, ft.b), "body", P.text, 0x8000)
            x2 := ft.l + w1 + Z(D.HINT_GAP)
            if hint != "" && x2 < leftR
                this._Text(hint, Win32.LTRB(x2, ft.t, leftR, ft.b), "body", P.text2, 0x8000)
        }
    }

    ; Copy the bitmap to the panel.
    static Present() {
        hdc := DllCall("GetDC", "ptr", this.Hwnd, "ptr")
        DllCall("BitBlt", "ptr", hdc, "int", 0, "int", 0, "int", this._geo.w, "int", this._geo.h, "ptr", this._dc
            , "int", 0, "int", 0, "uint", 0x00CC0020)
        DllCall("ReleaseDC", "ptr", this.Hwnd, "ptr", hdc)
    }

    ; Tests and show mode: put the open panel in a state. screen = "first" or a grid id; cur = an item id or "";
    ; by = "mouse" or "keys"; pressed = show `cur` pressed.
    static SetState(screen, cur := "", by := "mouse", pressed := false) {
        old := Win32.EnterPhysical()
        try {
            if screen != this.Screen
                this._SetScreen(screen)
            this.Cur := cur, this.CurBy := cur = "" ? "" : by
            this._pressed := pressed ? cur : "", this._pressedOver := pressed
            this.Render(), this.Present()
        } finally
            Win32.LeavePhysical(old)
    }

    ; The footer's key hints from a snap key table (rows [key, action]; an action is a function named
    ; Snap<LayoutName> or a layout name): Shortcut.Text, modifiers spelled out in the order written, joined by
    ; "+", a one-character key upper-cased; a key with its own modifiers shows those.
    static BuildHints(modifier, keys) {
        this.Hints := Map()
        this.Hints.CaseSense := false
        if !IsObject(keys)
            return
        for row in keys {
            act := row[2], name := ""
            if act is String
                name := act
            else if HasProp(act, "Name") && SubStr(act.Name, 1, 4) = "Snap"
                name := SubStr(act.Name, 5)
            if name != "" && Snap.LayoutIndex.Has(name) && !this.Hints.Has(name)
                this.Hints[name] := Shortcut.Text(Shortcut.Hotkey(modifier, row[1]))
        }
    }

    ; ================================================================ layout helpers

    ; Tiles of `list` (layouts or grids) five per row from y; appends items and navigation rows to `sc`.
    ; Returns the y below the last row.
    static _TileRows(sc, list, kind, y, g, centred) {
        D := this.DIP, Z := g.Z
        n := list.Length
        if !n
            return y
        tw := Z(D.TILE_W), th := Z(D.TILE_H), tg := Z(D.TILE_GAP), ln := g.line
        bw := Z(D.THUMB_W), bh := Z(D.THUMB_H)
        rowsN := Ceil(n / D.COLS), rowIds := ""
        for i, obj in list {
            r := (i - 1) // D.COLS, c := Mod(i - 1, D.COLS)
            if c = 0 {
                rowIds := []
                sc.rows.Push(rowIds)
            }
            x0 := g.pad
            if centred {
                k := Min(D.COLS, n - r * D.COLS)
                x0 := g.pad + (g.contentW - (k * tw + (k - 1) * tg)) // 2
            }
            x := x0 + c * (tw + tg), ty := y + r * (th + tg)
            bx := x + (tw - bw) // 2, by := ty + (th - bh) // 2
            thumb := Win32.LTRB(bx, by, bx + bw, by + bh)
            inner := Win32.LTRB(bx + ln, by + ln, bx + bw - ln, by + bh - ln)
            rect := Win32.LTRB(x, ty, x + tw, ty + th)
            if kind = "layout"
                it := {id: "layout:" obj.name, kind: "layout", rect: rect, thumb: thumb, interior: inner
                    , fill: Snap.CellRect(inner, obj.cols, obj.rows, obj.col, obj.row, obj.colSpan, obj.rowSpan)
                    , cols: obj.cols, rows: obj.rows, col: obj.col, row: obj.row, colSpan: obj.colSpan, rowSpan: obj.rowSpan
                    , layout: obj, label: obj.label}
            else
                it := {id: obj.id, kind: "grid", rect: rect, thumb: thumb, interior: inner, fill: inner, cols: obj.cols, rows: obj.rows
                    , grid: obj, label: obj.title, layout: ""}
            sc.items.Push(it), rowIds.Push(it.id)
        }
        return y + rowsN * th + (rowsN - 1) * tg
    }

    static _SetScreen(screen) {
        g := this._geo
        sc := screen = "first" ? g.first : g.grids[screen]
        this.Screen := screen
        this.Items := sc.items
        this._byId := Map()
        for it in sc.items
            this._byId[it.id] := it
    }

    ; Fonts and geometry for a DPI and theme; the bitmap when the panel size changed.
    static _Prepare(dpi, theme) {
        this._themeName := theme
        this._pal := this.Palettes[theme]
        key := dpi "#" this._Signature()                 ; the layout is rebuilt only when the DPI or the table changed
        if key != this._geoKey
            this._geo := this.Geometry(dpi), this._geoKey := key
        if this._fontDpi != dpi {
            ; _Text leaves its font selected into the DC, and a selected font cannot be deleted (DeleteObject
            ; fails and the font leaks): select the DC's own font back first
            DllCall("SelectObject", "ptr", this._dc, "ptr", this._fontOld, "ptr")
            for f in [this._fBody, this._fTitle]
                if f
                    DllCall("DeleteObject", "ptr", f)
            this._fBody := this._Font(-this._geo.Z.Call(this.DIP.BODY), 400)
            this._fTitle := this._Font(-this._geo.Z.Call(this.DIP.TITLE), 600)
            this._fontDpi := dpi
            tm := this._Metrics(this._fBody), this._ascBody := tm.asc
            tm := this._Metrics(this._fTitle), this._ascTitle := tm.asc, this._hTitle := tm.h
        }
        if this._bmpW != this._geo.w || this._bmpH != this._geo.h {
            hdc := DllCall("GetDC", "ptr", 0, "ptr")
            bmp := DllCall("CreateCompatibleBitmap", "ptr", hdc, "int", this._geo.w, "int", this._geo.h, "ptr")
            DllCall("ReleaseDC", "ptr", 0, "ptr", hdc)
            prev := DllCall("SelectObject", "ptr", this._dc, "ptr", bmp, "ptr")
            if this._bmp
                DllCall("DeleteObject", "ptr", this._bmp)
            else
                this._bmpOld := prev
            this._bmp := bmp, this._bmpW := this._geo.w, this._bmpH := this._geo.h
        }
        if this.Edge = "round" {
            Win32.DwmSetInt(this.Hwnd, 33, 2)                                   ; DWMWCP_ROUND
            Win32.DwmSetInt(this.Hwnd, 34, this._Bgr(this._pal.panelBorder))
        } else
            Win32.DwmSetInt(this.Hwnd, 33, 1)                                   ; DWMWCP_DONOTROUND
    }

    ; what the model depends on: the layout table and the group table
    static _Signature() {
        sig := ""
        for L in Snap.Layouts
            sig .= L.name "|" L.label "|" L.group "|" L.cols "," L.rows "," L.col "," L.row "," L.colSpan "," L.rowSpan ";"
        for g in Snap.Groups
            sig .= g.name "=" g.picker ";"
        return sig
    }

    ; {h, asc}: a font's cell height and ascent (TEXTMETRICW tmHeight, tmAscent), in pixels
    static _Metrics(font) {
        tm := Buffer(64, 0)
        prev := DllCall("SelectObject", "ptr", this._dc, "ptr", font, "ptr")
        DllCall("GetTextMetricsW", "ptr", this._dc, "ptr", tm)
        DllCall("SelectObject", "ptr", this._dc, "ptr", prev, "ptr")
        return {h: NumGet(tm, 0, "int"), asc: NumGet(tm, 4, "int")}
    }

    static _Font(height, weight) => DllCall("CreateFontW", "int", height, "int", 0, "int", 0, "int", 0, "int", weight
        , "uint", 0, "uint", 0, "uint", 0, "uint", 1, "uint", 0, "uint", 0, "uint", 5, "uint", 0, "str", "Segoe UI", "ptr")

    ; Move and size the panel; read back and once more if the size is not what was asked.
    static _Place(x, y, w, h, more := 0) {
        loop 2 {
            Win32.SetPos(this.Hwnd, x, y, w, h, 0x0014 | more)                 ; SWP_NOZORDER | SWP_NOACTIVATE
            rc := Win32.Rect(this.Hwnd)
            if rc && rc.l = x && rc.t = y && rc.w = w && rc.h = h
                return
        }
    }

    static _ReadTheme() {
        if this.Theme = "light" || this.Theme = "dark"
            return this.Theme
        v := 1
        try v := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme")
        return v = 0 ? "dark" : "light"
    }

    static _TitleOf(hwnd) {
        buf := Buffer(1024, 0)
        n := DllCall("GetWindowTextW", "ptr", hwnd, "ptr", buf, "int", 512, "int")
        t := n ? StrGet(buf, n, "UTF-16") : ""
        if t = ""
            try t := WinGetProcessName(hwnd)
        return t
    }

    ; ================================================================ drawing helpers

    static _Bgr(c) => ((c & 0xFF) << 16) | (c & 0xFF00) | ((c >> 16) & 0xFF)

    static _Fill(l, t, r, b, color) {
        static brush := DllCall("GetStockObject", "int", 18, "ptr")             ; DC_BRUSH
        if r <= l || b <= t
            return
        NumPut("int", l, "int", t, "int", r, "int", b, this._rc)
        DllCall("SetDCBrushColor", "ptr", this._dc, "uint", this._Bgr(color))
        DllCall("FillRect", "ptr", this._dc, "ptr", this._rc, "ptr", brush)
    }

    static _FillR(rc, color) => this._Fill(rc.l, rc.t, rc.r, rc.b, color)

    ; a ring `w` px thick along the inside edge of rc
    static _Ring(rc, w, color) {
        this._Fill(rc.l, rc.t, rc.r, rc.t + w, color)
        this._Fill(rc.l, rc.b - w, rc.r, rc.b, color)
        this._Fill(rc.l, rc.t + w, rc.l + w, rc.b - w, color)
        this._Fill(rc.r - w, rc.t + w, rc.r, rc.b - w, color)
    }

    ; One line of text, vertically centred in rc, or, with `base`, standing on that baseline (pixel row of the
    ; baseline, panel-relative). flags: DT_CENTER 1, DT_RIGHT 2, DT_END_ELLIPSIS 0x8000.
    ; Returns the drawn width (the text's width, at most the rectangle's).
    static _Text(str, rc, font, color, flags := 0, base := "") {
        DllCall("SelectObject", "ptr", this._dc, "ptr", font = "title" ? this._fTitle : this._fBody, "ptr")
        DllCall("SetTextColor", "ptr", this._dc, "uint", this._Bgr(color))
        sz := Buffer(8, 0)
        DllCall("GetTextExtentPoint32W", "ptr", this._dc, "str", str, "int", StrLen(str), "ptr", sz)
        if base = ""
            NumPut("int", rc.l, "int", rc.t, "int", rc.r, "int", rc.b, this._rc), flags |= 0x4            ; DT_VCENTER
        else {
            top := base - (font = "title" ? this._ascTitle : this._ascBody)                                ; DT_TOP
            NumPut("int", rc.l, "int", top, "int", rc.r, "int", Max(rc.b, top + 2 * this._ascTitle), this._rc)
        }
        DllCall("DrawTextW", "ptr", this._dc, "str", str, "int", -1, "ptr", this._rc, "uint", flags | 0x20 | 0x800)
        return Min(NumGet(sz, 0, "int"), rc.r - rc.l)
    }

    ; what the item looks like now: {bg: "" | token, cur, ring}
    static _StateOf(it) {
        cur := this.Cur = it.id
        bg := ""
        if this._pressed = it.id && this._pressedOver
            bg := "tilePressed"
        else if cur
            bg := "tileHover"
        return {bg: bg, cur: cur, ring: cur && this.CurBy = "keys" && it.kind != "back"}
    }

    static _DrawTile(it) {
        P := this._pal, g := this._geo, ln := g.line
        st := this._StateOf(it)
        if st.bg != ""
            this._FillR(it.rect, P.%st.bg%)
        if st.ring
            this._Ring(it.rect, g.ring, P.focus)
        this._Ring(it.thumb, ln, P.thumbBorder)
        I := it.interior
        if it.kind = "layout" {
            this._FillR(I, P.thumbBg)
            this._GridLines(I, it.cols, it.rows, ln, 0, P.thumbLine)
            this._FillR(it.fill, st.cur ? P.accent : P.zone)
        } else {
            this._FillR(I, st.cur ? P.accentSoft : P.zoneSoft)
            this._GridLines(I, it.cols, it.rows, ln, 0, P.thumbBg)
        }
    }

    ; inner grid lines of a cols x rows grid over rc: [edge - before, edge - before + width)
    static _GridLines(rc, cols, rows, width, before, color) {
        loop cols - 1 {
            x := Snap.EdgeAt(rc.l, rc.r - rc.l, cols, A_Index)
            this._Fill(x - before, rc.t, x - before + width, rc.b, color)
        }
        loop rows - 1 {
            y := Snap.EdgeAt(rc.t, rc.b - rc.t, rows, A_Index)
            this._Fill(rc.l, y - before, rc.r, y - before + width, color)
        }
    }

    static _DrawGrid(sc) {
        P := this._pal, g := this._geo, D := this.DIP, Z := g.Z, ln := g.line
        this._Ring(sc.box, ln, P.thumbBorder)
        J := sc.interior
        this._FillR(J, P.thumbBg)
        for it in sc.items
            if it.kind = "cell"
                this._FillR(it.rect, this.Cur = it.id ? P.accent : P.zoneSoft)
        this._GridLines(J, sc.grid.cols, sc.grid.rows, 2 * ln, ln, P.thumbBg)
        for it in sc.items {
            if it.kind != "cell"
                continue
            cur := this.Cur = it.id, v := it.fill
            if v.w >= Z(D.LABEL_MIN_W) && v.h >= Z(D.LABEL_MIN_H) {
                pd := Z(D.CELL_PAD)
                this._Text(it.label, Win32.LTRB(v.l + pd, v.t + pd, v.r - pd, v.b - pd), "body", cur ? P.onAccent : P.onSoft, 0x8001)
            }
            if cur && this.CurBy = "keys"
                this._Ring(v, g.ring, P.focus)
        }
    }

    ; ================================================================ input

    static _CursorPos() {
        pt := Buffer(8, 0)
        DllCall("GetCursorPos", "ptr", pt)
        return {x: NumGet(pt, 0, "int"), y: NumGet(pt, 4, "int")}
    }

    static _HitTest(x, y) {
        for it in this.Items {
            r := it.rect
            if x >= r.l && x < r.r && y >= r.t && y < r.b
                return it
        }
        return ""
    }

    static _SetCur(id, by) {
        changed := id != this.Cur || by != this.CurBy
        this.Cur := id, this.CurBy := id = "" ? "" : by
        if changed && id != ""
            this._Log("cur", {id: id, by: by})
        return changed
    }

    static _Redraw() {
        this.Render()
        this.Present()
    }

    static _Mine(hwnd) => hwnd = this.Hwnd && this.IsOpen

    static _OnPaint(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd
            return
        ps := Buffer(72, 0)
        hdc := DllCall("BeginPaint", "ptr", hwnd, "ptr", ps, "ptr")
        l := NumGet(ps, 12, "int"), t := NumGet(ps, 16, "int"), r := NumGet(ps, 20, "int"), b := NumGet(ps, 24, "int")
        DllCall("BitBlt", "ptr", hdc, "int", l, "int", t, "int", r - l, "int", b - t, "ptr", this._dc, "int", l, "int", t, "uint", 0x00CC0020)
        DllCall("EndPaint", "ptr", hwnd, "ptr", ps)
        return 0
    }

    static _OnErase(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd
            return 1
    }

    ; right button, middle button, wheel: nothing
    static _OnSwallow(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd
            return 0
    }

    static _OnMouseMove(wParam, lParam, msg, hwnd) {
        Critical(1000)                          ; first line; see _OnKeyDown
        if !this._Mine(hwnd)
            return
        old := Win32.EnterPhysical()
        try {
            pt := this._CursorPos()
            if pt.x = this._lastPt.x && pt.y = this._lastPt.y      ; not a real movement (a panel opening under a resting cursor)
                return 0
            this._lastPt := pt
            if !this._tracking {
                tme := Buffer(24, 0)
                NumPut("uint", 24, "uint", 2, tme), NumPut("ptr", hwnd, tme, 8)        ; TME_LEAVE
                this._tracking := DllCall("TrackMouseEvent", "ptr", tme)
            }
            x := lParam << 48 >> 48, y := lParam << 32 >> 48
            it := this._HitTest(x, y)
            over := it && this._pressed != "" && it.id = this._pressed
            redraw := over != this._pressedOver
            this._pressedOver := over
            if it
                redraw := this._SetCur(it.id, "mouse") || redraw
            else if this.CurBy = "mouse"
                redraw := this._SetCur("", "") || redraw
            if redraw
                this._Redraw()
        } finally
            Win32.LeavePhysical(old)
        return 0
    }

    static _OnMouseLeave(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if hwnd != this.Hwnd
            return
        this._tracking := false
        if !this.IsOpen || this._capture
            return 0
        old := Win32.EnterPhysical()
        try {
            if this.CurBy = "mouse" && this._SetCur("", "")
                this._Redraw()
        } finally
            Win32.LeavePhysical(old)
        return 0
    }

    static _OnLButtonDown(wParam, lParam, msg, hwnd) {
        Critical(1000)                          ; first line; see _OnKeyDown
        if !this._Mine(hwnd)
            return
        old := Win32.EnterPhysical()
        try {
            x := lParam << 48 >> 48, y := lParam << 32 >> 48
            ; the double-click guard: the second click of a double-click on a grid tile does not also pick
            sw := this._switch, slop := this._geo.Z.Call(this.DIP.DBL_SLOP)
            if IsObject(sw) && Win32.QPC() - sw.t <= DllCall("GetDoubleClickTime", "uint")
                && Abs(x - sw.x) <= slop && Abs(y - sw.y) <= slop
                return 0
            it := this._HitTest(x, y)
            if !it
                return 0
            this._pressed := it.id, this._pressedOver := true
            DllCall("SetCapture", "ptr", hwnd), this._capture := true
            this._SetCur(it.id, "mouse")
            this._Redraw()
        } finally
            Win32.LeavePhysical(old)
        return 0
    }

    static _OnLButtonUp(wParam, lParam, msg, hwnd) {
        Critical(1000)                          ; first line; see _OnKeyDown
        if !this._Mine(hwnd)
            return
        t0 := Win32.QPC()
        if this._pressed = "" {
            if this._capture
                DllCall("ReleaseCapture"), this._capture := false
            return 0
        }
        old := Win32.EnterPhysical()
        try {
            id := this._pressed
            this._pressed := "", this._pressedOver := false
            if this._capture
                DllCall("ReleaseCapture"), this._capture := false
            x := lParam << 48 >> 48, y := lParam << 32 >> 48
            it := this._HitTest(x, y)
            if it && it.id = id
                this._Activate(it, "mouse", t0, x, y)
            else
                this._Redraw()
        } finally
            Win32.LeavePhysical(old)
        return 0
    }

    ; Every handler starts with Critical(1000): uninterruptible, and the message queue is not checked for a
    ; second (measured: with Critical("On") the queue is checked every 16 ms, and a key that arrived while the
    ; previous key's handler was still running was then handled as unmonitored and lost). Keys and clicks
    ; that arrive meanwhile stay queued and are handled in order once the handler returns.
    static _OnKeyDown(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if !this._Mine(hwnd)
            return
        t0 := Win32.QPC()
        vk := wParam & 0xFF, rep := (lParam >> 30) & 1
        old := Win32.EnterPhysical()
        try {
            switch vk {
                case 0x25, 0x27, 0x26, 0x28, 0x09, 0x24, 0x23:        ; Left Right Up Down Tab Home End
                    if rep && vk != 0x25 && vk != 0x27 && vk != 0x26 && vk != 0x28 && vk != 0x09
                        return 0
                    this._Move(vk)
                case 0x0D, 0x20:                                      ; Enter, Space
                    if !rep && this.Cur != "" && this._byId.Has(this.Cur)
                        this._Activate(this._byId[this.Cur], "keys", t0)
                case 0x08:                                            ; Backspace
                    if !rep && this.Screen != "first"
                        this._SwitchTo("first", "keys")
                case 0x1B:                                            ; Esc
                    if !rep
                        this.Close("esc")
            }
        } finally
            Win32.LeavePhysical(old)
        return 0
    }

    static _OnSysKeyDown(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if hwnd != this.Hwnd
            return
        if (wParam & 0xFF) = 0x73 && this.IsOpen                     ; Alt+F4
            this.Close("esc")
        return 0
    }

    static _OnSysCommand(wParam, lParam, msg, hwnd) {
        if hwnd = this.Hwnd && (wParam & 0xFFF0) = 0xF100               ; SC_KEYMENU: no menu mode on Alt
            return 0
    }

    static _OnActivate(wParam, lParam, msg, hwnd) {
        Critical(1000)
        if hwnd != this.Hwnd
            return
        if (wParam & 0xFFFF) = 0 && this.IsOpen && !this._closing && !this._opening && !this.StayOpen
            this.Close("away")
        else if (wParam & 0xFFFF) != 0 && !this.IsOpen && !this._opening
            SetTimer(this._strayTimer, -1)
    }

    static _OnForeground(hHook, event, hwnd, idObject, idChild, thread, time) {
        if hwnd != this.Hwnd && this.IsOpen && !this._closing && !this._opening && !this.StayOpen
            SetTimer(() => (SnapPicker.IsOpen && DllCall("GetForegroundWindow", "ptr") != SnapPicker.Hwnd && !SnapPicker.StayOpen
                ? SnapPicker.Close("away") : 0), -1)
        else if hwnd = this.Hwnd && !this.IsOpen && !this._opening
            SetTimer(this._strayTimer, -1)
    }

    ; The closed panel never keeps the keyboard focus (section 5.5). Parked off the screen it is still a shown
    ; window, and Windows can give it the focus: the Start menu, closed, gives the focus back to the window
    ; that was active when it opened (the panel, when Win was pressed with the panel open), and minimizing
    ; the last window activates the next shown one (the parked panel instead of the desktop). Then the panel
    ; passes the focus to the target when it is a shown, not minimized window (where the user was), and
    ; otherwise hides itself for real, so that Windows activates the window it would have without the picker.
    ; Not while a hand-off waits for Alt's release: then the panel keeps the focus on purpose (_HandOff).
    static _StrayTick() {
        if this.IsOpen || this._opening || this._closing || this._handTo
            return
        if DllCall("GetForegroundWindow", "ptr") != this.Hwnd
            return
        t := this.Target, how := "hide"
        if Win32.IsWindow(t) && DllCall("IsWindowVisible", "ptr", t) && !Win32.IsIconic(t) {
            DllCall("SetForegroundWindow", "ptr", t)
            if DllCall("GetForegroundWindow", "ptr") = t
                how := "target"
        }
        if how = "hide"
            DllCall("ShowWindow", "ptr", this.Hwnd, "int", 0), this._bmpShownW := 0
        this._Log("stray", {to: how, fg: Format("0x{:X}", DllCall("GetForegroundWindow", "ptr"))})
    }

    static _OnDisplay(wParam, lParam, msg, hwnd) {
        if hwnd != this.Hwnd
            return
        if this.IsOpen && !this._opening
            this.Close("display")
        ; parked off the screen, the panel could be moved back onto it by Windows after a display change:
        ; hide it for real; the next opening shows it again
        if !this.IsOpen && !this._opening
            DllCall("ShowWindow", "ptr", this.Hwnd, "int", 0), this._bmpShownW := 0
        if msg = 0x02E0
            return 0
    }

    ; keyboard movement of the current item (section 5.3)
    static _Move(vk) {
        sc := this.Screen = "first" ? this._geo.first : this._geo.grids[this.Screen]
        rows := sc.rows, order := []
        for r in rows
            for id in r
                order.Push(id)
        if !order.Length
            return
        shift := GetKeyState("Shift")
        pos := ""
        if this.Cur != ""
            for ri, r in rows
                for ci, id in r
                    if id = this.Cur
                        pos := {r: ri, c: ci}
        new := ""
        if !IsObject(pos) {
            new := vk = 0x23 ? order[order.Length] : order[1]
        } else {
            switch vk {
                case 0x25: new := rows[pos.r][Max(pos.c - 1, 1)]
                case 0x27: new := rows[pos.r][Min(pos.c + 1, rows[pos.r].Length)]
                case 0x26:
                    rr := Max(pos.r - 1, 1)
                    new := rows[rr][Min(pos.c, rows[rr].Length)]
                case 0x28:
                    rr := Min(pos.r + 1, rows.Length)
                    new := rows[rr][Min(pos.c, rows[rr].Length)]
                case 0x24: new := order[1]
                case 0x23: new := order[order.Length]
                case 0x09:
                    k := 0
                    for i, id in order
                        if id = this.Cur
                            k := i
                    k := shift ? (k <= 1 ? order.Length : k - 1) : (k >= order.Length ? 1 : k + 1)
                    new := order[k]
            }
        }
        this._SetCur(new, "keys")
        this._Redraw()
    }

    static _Activate(it, by, t0, x := 0, y := 0) {
        switch it.kind {
            case "grid": this._SwitchTo(it.id, by, x, y)
            case "back": this._SwitchTo("first", by, x, y)
            default: this._Pick(it, by, t0)
        }
    }

    static _SwitchTo(screen, by, x := 0, y := 0) {
        t0 := Win32.QPC()
        prev := this.Screen
        this._SetScreen(screen)
        this._pressed := "", this._pressedOver := false
        if by = "mouse" {
            this._switch := {t: Win32.QPC(), x: x, y: y}
            it := this._HitTest(x, y)
            this.Cur := "", this.CurBy := ""
            if it
                this._SetCur(it.id, "mouse")
        } else {
            this._switch := ""
            this.Cur := ""
            this._SetCur(screen = "first" ? prev : "cell:1,1", "keys")
        }
        this._Redraw()
        this._Log("screen", {to: screen, by: by, ms: Round(Win32.QPC() - t0, 2)})
    }

    ; Snap the target to the item's cell and close (section 5.4).
    static _Pick(it, by, t0) {
        this._closing := true
        this.IsOpen := false
        t := this.Target
        if !Win32.IsWindow(t) {
            this._Off()
            this._closing := false
            this._Tip("Snap picker: that window has closed")
            this._Log("close", {why: "gone"})
            return
        }
        this._HandOff(t)                                    ; the panel is off the screen before the target moves
        this._closing := false
        handMs := Win32.QPC() - t0
        res := Snap.ToCell(it.cols, it.rows, it.col, it.row, it.colSpan, it.rowSpan, t)
        ms := Win32.QPC() - t0
        this.Last := {id: it.id, by: by, ms: Round(ms, 2), handMs: Round(handMs, 2), res: res}
        this._Log("pick", {id: it.id, by: by, grid: this.Screen, ms: Round(ms, 2), handMs: Round(handMs, 2)}, Snap.ResultJson(res))
        this._Log("close", {why: "pick"})
        if ms >= Snap.BudgetMs && !res.miss && Snap.Notify != "off"
            this._Tip("Snap took " Round(ms) " ms")
    }

    ; Snap.Resolve: a snap aimed at the open panel snaps the target instead and closes the panel (section 5.7)
    static _Resolve(hwnd) {
        if hwnd = this.Hwnd && !this.IsOpen && this._handTo && Win32.IsWindow(this._handTo)
            return this._handTo                            ; a second snap key while the hand-off waits for Alt
        if !this.IsOpen || hwnd != this.Hwnd
            return hwnd
        this._closing := true
        this.IsOpen := false
        if this._capture
            DllCall("ReleaseCapture"), this._capture := false
        t := this.Target
        if !Win32.IsWindow(t) {
            this._Off()
            this._closing := false
            this._Tip("Snap picker: that window has closed")
            this._Log("close", {why: "gone"})
            return 0
        }
        this._HandOff(t)
        this._closing := false
        this._Log("close", {why: "redirect"})
        return t
    }

    ; Off the screen: parked far away and still shown (see Init), or, when the panel still has the keyboard
    ; focus and nothing to hand it to, hidden for real so that Windows activates another window.
    static _Off() {
        if DllCall("GetForegroundWindow", "ptr") = this.Hwnd
            DllCall("ShowWindow", "ptr", this.Hwnd, "int", 0), this._bmpShownW := 0
        else
            this._Park()
    }

    static _Park() => Win32.SetPos(this.Hwnd, -32000, -32000, 0, 0, 0x0015)   ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE

    ; Take the panel off the screen and give the keyboard focus to the target. While Alt is still held (the
    ; picker key pressed again, a snap key with the panel open, Alt+F4), the panel keeps the focus, moved
    ; off the screen, until Alt is released: that release then reaches the panel, which ignores it, and not
    ; the target, which would take it for a lone Alt tap (Notepad's key tips, a classic menu bar's menu
    ; mode; measured with picker-keys.ahk redirect: the target showed its key tips in all 6 release orders
    ; when it was activated while Alt was held). After 3 s the focus moves anyway.
    static _HandOff(t) {
        if DllCall("GetAsyncKeyState", "int", 0x12, "short") >= 0 || DllCall("GetForegroundWindow", "ptr") != this.Hwnd {
            DllCall("SetForegroundWindow", "ptr", t)
            this._Off()
            return
        }
        this._Park()
        this._handTo := t, this._handToT := Win32.QPC()
        SetTimer(this._handToTimer, 10)
    }

    static _HandOffTick() {
        if DllCall("GetAsyncKeyState", "int", 0x12, "short") < 0 && Win32.QPC() - this._handToT < 3000
            return
        SetTimer(this._handToTimer, 0)
        t := this._handTo
        this._handTo := 0
        if this.IsOpen                                      ; opened again meanwhile
            return
        if DllCall("GetForegroundWindow", "ptr") = this.Hwnd && Win32.IsWindow(t)
            DllCall("SetForegroundWindow", "ptr", t)
        this._Off()
        this._Log("handoff", {ms: Round(Win32.QPC() - this._handToT, 1)})
    }

    static _HeldTick() {
        if !GetKeyState(this._heldKey, "P") {
            this._keyHeld := false
            SetTimer(this._heldTimer, 0)
        }
    }

    ; ================================================================ output

    static _Tip(msg) {
        if Snap.Notify = "off"
            return
        ToolTip(msg, , , 19)
        SetTimer(() => ToolTip(, , , 19), -1500)
    }

    ; one JSON line: {"t": ms since Init, "ev": ev, fields...[, "snap": raw JSON]}
    static _Log(ev, fields := "", raw := "") {
        if this.LogFile = ""
            return
        s := '{"t":' Round(Win32.QPC() - this._t0, 1) ',"ev":"' ev '"'
        if IsObject(fields)
            for k, v in fields.OwnProps()
                s .= ',"' k '":' (v is Number || RegExMatch(v, "^-?\d+(\.\d+)?$") ? v : '"' StrReplace(StrReplace(v, "\", "\\"), '"', '\"') '"')
        if raw != ""
            s .= ',"snap":' raw
        try FileAppend(s "}`n", this.LogFile, "UTF-8-RAW")
    }

    static _OnExit(*) {
        if this._fgHook
            DllCall("UnhookWinEvent", "ptr", this._fgHook)
        if this._dc {
            if this._bmpOld
                DllCall("SelectObject", "ptr", this._dc, "ptr", this._bmpOld)
            if this._fontOld
                DllCall("SelectObject", "ptr", this._dc, "ptr", this._fontOld)
            DllCall("DeleteDC", "ptr", this._dc)
        }
        for o in [this._bmp, this._fBody, this._fTitle]
            if o
                DllCall("DeleteObject", "ptr", o)
        this._dc := 0, this._bmp := 0, this._fBody := 0, this._fTitle := 0
    }
}

; Opens the picker for the active window, or closes it when it is open (keyboard-keys.ahk binds it to a key).
; key: the key the hotkey was pressed with, alone or as the hotkey's name ("F24" or "!+F24"), so that holding
; it down opens the picker once; "" = the picker key. So Hotkey("!+F24", SnapOpenPicker) works too.
SnapOpenPicker(key := "") => SnapPicker.Toggle(key != "" ? Shortcut.Key(key) : "")

; Bind the picker key under the snap modifier (Ctrl+Win+Alt + Space by default), build the footer's key
; hints from the snap key table (rows [key, action]; an action is a function named Snap<LayoutName> or a
; layout name) and create the hidden panel.
SnapPickerBind(modifier, key, keys := "") {
    SnapPicker.Modifier := modifier, SnapPicker.Key := Shortcut.Key(key)
    SnapPicker.BuildHints(modifier, keys)
    hk := Shortcut.Hotkey(modifier, key)
    Hotkey(hk, (*) => SnapPicker.Toggle())
    Shortcut.Register(hk)
    SnapPicker.Init()
}
