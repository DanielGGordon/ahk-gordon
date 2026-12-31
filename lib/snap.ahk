#Requires AutoHotkey v2.0
; snap.ahk -- pixel-perfect window snapping for stock AutoHotkey v2.0+. Specification: docs/design.md.
;
;   #Include lib\snap.ahk
;   ^#!Left::SnapLeftHalf()                    ; the active window to the left half of its monitor's work area
;   SnapToCell(4, 1, 2, 1, 2)                  ; any cell of any grid: columns 2-3 of four
;   Snap.Layout("CenterHalf", hwnd)            ; a named layout from the table Snap.Layouts, by window handle
;
; Every snap aims the window's VISIBLE frame (the DWM extended frame bounds) at a cell whose edges are
; shared with its neighbours, measures the window's invisible borders at snap time, moves it with one
; SetWindowPos and reads the frame back. Every call returns a result object (docs/design.md section 3).
#Include %A_LineFile%\..\win32.ahk
#Include %A_LineFile%\..\shortcut.ahk

class Snap {
    ; ---------------------------------------------------------------- settings (set them in hotkeys.ahk)
    static SquareCorners := true     ; square the corners of a snapped window; restored on un-snap
    static BorderColor := ""         ; "" = leave the border alone; 0xRRGGBB = that opaque colour while snapped
    static Animate := false          ; false = no restore animation when leaving maximized / minimized
    static ForceSize := false        ; true = push a window below its own minimum size (SWP_NOSENDCHANGING)
    static Notify := "problems"      ; "problems" = tooltip on refusals that need attention, size limits, inexact; "off"
    static LogFile := ""             ; JSON-lines log of every result; "" = none
    static BudgetMs := 400           ; a snap that takes this long or longer is a miss
    static RecheckMs := 100          ; the one deferred re-check runs this long after a snap
    static MaskAlt := true           ; Ctrl key events while Alt is held at snap time, so its release shows no key tips

    static Last := ""                ; the most recent result
    static LastPrestage := ""        ; Prestage's rounds: [{sent, ms (since its start), late (hwnds not done in time)}]
    static Trace := ""               ; an Array to collect the virtualized search's tries (tests); "" = off
    static Tracked := Map()          ; hwnd -> {frame, corner, squared, border}: windows this script snapped

    ; ---------------------------------------------------------------- the layout table
    ; One row per named layout: name, label, group, cols, rows, col, row, colSpan, rowSpan.
    ; The global Snap<name>() helpers, the hotkey table and any future picker all read this table.
    ; Keymap Studio reads this table line by line (names and pictures of the keyboard keys): keep its row shape.
    static LayoutRows := [
        ["LeftHalf",              "Left half",                  "Halves",          2, 1, 1, 1, 1, 1],
        ["RightHalf",             "Right half",                 "Halves",          2, 1, 2, 1, 1, 1],
        ["TopHalf",               "Top half",                   "Halves",          1, 2, 1, 1, 1, 1],
        ["BottomHalf",            "Bottom half",                "Halves",          1, 2, 1, 2, 1, 1],
        ["TopLeftQuarter",        "Top-left quarter",           "Quarters",        2, 2, 1, 1, 1, 1],
        ["TopRightQuarter",       "Top-right quarter",          "Quarters",        2, 2, 2, 1, 1, 1],
        ["BottomLeftQuarter",     "Bottom-left quarter",        "Quarters",        2, 2, 1, 2, 1, 1],
        ["BottomRightQuarter",    "Bottom-right quarter",       "Quarters",        2, 2, 2, 2, 1, 1],
        ["LeftThird",             "Left third",                 "Column thirds",   3, 1, 1, 1, 1, 1],
        ["CenterThird",           "Centre third",               "Column thirds",   3, 1, 2, 1, 1, 1],
        ["RightThird",            "Right third",                "Column thirds",   3, 1, 3, 1, 1, 1],
        ["LeftTwoThirds",         "Left two-thirds",            "Column thirds",   3, 1, 1, 1, 2, 1],
        ["RightTwoThirds",        "Right two-thirds",           "Column thirds",   3, 1, 2, 1, 2, 1],
        ["TopThird",              "Top third",                  "Row thirds",      1, 3, 1, 1, 1, 1],
        ["MiddleThird",           "Middle third",               "Row thirds",      1, 3, 1, 2, 1, 1],
        ["BottomThird",           "Bottom third",               "Row thirds",      1, 3, 1, 3, 1, 1],
        ["TopTwoThirds",          "Top two-thirds",             "Row thirds",      1, 3, 1, 1, 1, 2],
        ["BottomTwoThirds",       "Bottom two-thirds",          "Row thirds",      1, 3, 1, 2, 1, 2],
        ["LeftFourth",            "Left fourth (25%)",          "Centre half",     4, 1, 1, 1, 1, 1],
        ["CenterHalf",            "Centre half (50%)",          "Centre half",     4, 1, 2, 1, 2, 1],
        ["RightFourth",           "Right fourth (25%)",         "Centre half",     4, 1, 4, 1, 1, 1],
        ["TopLeftSixth",          "Top-left sixth",             "Sixths",          3, 2, 1, 1, 1, 1],
        ["TopCenterSixth",        "Top-centre sixth",           "Sixths",          3, 2, 2, 1, 1, 1],
        ["TopRightSixth",         "Top-right sixth",            "Sixths",          3, 2, 3, 1, 1, 1],
        ["BottomLeftSixth",       "Bottom-left sixth",          "Sixths",          3, 2, 1, 2, 1, 1],
        ["BottomCenterSixth",     "Bottom-centre sixth",        "Sixths",          3, 2, 2, 2, 1, 1],
        ["BottomRightSixth",      "Bottom-right sixth",         "Sixths",          3, 2, 3, 2, 1, 1],
        ["Full",                  "Whole work area",            "Full",            1, 1, 1, 1, 1, 1],
    ]
    static Layouts := []             ; the rows above as objects {name, label, group, cols, rows, col, row, colSpan, rowSpan}
    static LayoutIndex := Map()      ; name -> layout object (case-insensitive)

    ; The groups in the order the picker shows them (docs/picker-design.md section 3). "tiles": every layout
    ; of the group is its own tile on the first screen (the common ones). "grid": the group is one tile that
    ; opens its grid (two clicks). A group missing here is appended as "grid".
    static GroupRows := [
        ["Halves",        "tiles"],
        ["Full",          "tiles"],
        ["Column thirds", "tiles"],
        ["Centre half",   "tiles"],
        ["Quarters",      "grid"],
        ["Sixths",        "grid"],
        ["Row thirds",    "grid"],
    ]
    static Groups := []              ; the rows above as objects {name, picker}

    ; "" or a function (hwnd) => hwnd: the window to snap instead of the resolved one. The picker sets it
    ; so that a snap key pressed while its panel is the active window snaps the picker's target instead.
    static Resolve := ""

    ; hwnd -> reason: windows of this script that are never a target (the picker registers its panel as
    ; "picker"). Eligibility returns the reason, so no feature ever picks them.
    static Exclude := Map()

    ; ---------------------------------------------------------------- internal state
    static _seq := 0
    static _pending := Map()         ; hwnd -> token of the deferred re-check that may still run
    static _maskOff := false         ; true while SnapSplit places its windows (it masks Alt once per press)
    static _tapped := false          ; true while a key of keyboard-keys.ahk runs: a held Ctrl is left alone (_MaskMenu)
    static _floor := Map()           ; hwnd -> {w, h, t}: frame size a window kept against a smaller request (Prestage)
    static _hookHandle := 0
    static _hookCb := 0

    static __New() {
        if this != Snap
            return
        Snap.LayoutIndex.CaseSense := false
        for row in Snap.LayoutRows {
            lay := {name: row[1], label: row[2], group: row[3], cols: row[4], rows: row[5], col: row[6], row: row[7]
                , colSpan: row[8], rowSpan: row[9]}
            Snap.Layouts.Push(lay)
            Snap.LayoutIndex[lay.name] := lay
        }
        for row in Snap.GroupRows
            Snap.Groups.Push({name: row[1], picker: row[2]})
        OnExit(ObjBindMethod(Snap, "_OnExit"))
    }

    ; ================================================================ public API

    ; Snap a window to a named layout of Snap.Layouts.
    static Layout(name, win := "A", monitor := 0) {
        if !Snap.LayoutIndex.Has(name)
            throw ValueError("unknown layout " name, -1)
        L := Snap.LayoutIndex[name]
        return Snap.ToCell(L.cols, L.rows, L.col, L.row, L.colSpan, L.rowSpan, win, monitor)
    }

    ; Cell edges are computed once per grid: edge i of n parts of [start, start + len).
    static EdgeAt(start, len, n, i) => start + (i * len) // n

    ; The cell rectangle of a grid over the work area `work` ({l, t, r, b}).
    static CellRect(work, cols, rows, col, row, colSpan := 1, rowSpan := 1) {
        W := work.r - work.l, H := work.b - work.t
        return Win32.LTRB(Snap.EdgeAt(work.l, W, cols, col - 1), Snap.EdgeAt(work.t, H, rows, row - 1)
            , Snap.EdgeAt(work.l, W, cols, col - 1 + colSpan), Snap.EdgeAt(work.t, H, rows, row - 1 + rowSpan))
    }

    ; Why a window cannot be snapped, or "" when it can (docs/design.md section 7). This is the one rule
    ; every feature uses to decide which windows it may act on: the single-window snap and the picker take
    ; the base rule; `ordinary` = true adds what Alt+Tab leaves out (the multi-window layouts of
    ; lib\snap-split.ahk take only such windows, section 19): tool windows and owned windows (unless
    ; WS_EX_APPWINDOW), minimized windows, and windows on no monitor.
    static Eligibility(hwnd, ordinary := false) {
        static shellClasses := Map("Progman", 1, "WorkerW", 1, "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1)
        if !Win32.IsWindow(hwnd)
            return "no-window"
        if Snap.Exclude.Has(hwnd)                       ; this script's own panels (the picker)
            return Snap.Exclude[hwnd]
        if hwnd = DllCall("GetDesktopWindow", "ptr") || hwnd = DllCall("GetShellWindow", "ptr")
            || shellClasses.Has(Win32.ClassName(hwnd))
            return "shell"
        style := Win32.Style(hwnd)
        if !(style & 0x10000000)
            return "hidden"
        if (style & 0x40000000) || DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr") != hwnd
            return "child"
        if Win32.ExStyle(hwnd) & 0x08000000
            return "no-activate"
        if Win32.DwmGetInt(hwnd, 14, &cloaked) = 0 && cloaked
            return "cloaked"
        if !(style & 0x40000) && (style & 0xC00000) != 0xC00000
            return "no-frame"
        if !ordinary
            return ""
        ex := Win32.ExStyle(hwnd)
        if !(ex & 0x40000) {                            ; WS_EX_APPWINDOW: in Alt+Tab whatever else it is
            if ex & 0x80                                ; WS_EX_TOOLWINDOW
                return "tool-window"
            if DllCall("GetWindow", "ptr", hwnd, "uint", 4, "ptr")      ; GW_OWNER: a dialog or palette of another window
                return "owned"
        }
        if Win32.IsIconic(hwnd)
            return "minimized"
        if !DllCall("MonitorFromWindow", "ptr", hwnd, "uint", 0, "ptr")   ; MONITOR_DEFAULTTONULL: parked off every screen
            return "off-screen"
        return ""
    }

    ; The placement algorithm of docs/design.md section 4. Returns the result object.
    static ToCell(cols, rows, col, row, colSpan := 1, rowSpan := 1, win := "A", monitor := 0) {
        t0 := Win32.QPC()
        for v in [cols, rows, col, row, colSpan, rowSpan]
            if !IsInteger(v) || v < 1
                throw ValueError("grid arguments must be positive integers", -1)
        if col + colSpan - 1 > cols || row + rowSpan - 1 > rows
            throw ValueError("cell " col "," row " span " colSpan "x" rowSpan " does not fit a " cols "x" rows " grid", -1)
        res := {ok: false, status: "", reason: "", hwnd: 0, cell: "", frame: "", err: "", ms: 0, moves: 0
            , forced: false, late: false, miss: false, corners: "", grid: cols "x" rows " " col "," row " " colSpan "x" rowSpan, t0: t0}
        Snap._MaskMenu()
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        ctx := 0
        try {
            Snap._Sweep()
            ctx := Snap._Place(res, cols, rows, col, row, colSpan, rowSpan, win, monitor)
            if res.status != "refused" {
                res.corners := Snap._Cosmetics(res.hwnd, res.frame, ctx)
                Snap._ScheduleRecheck(res, ctx)
            }
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        Snap._Report(res)
        return res
    }

    ; Put a window's visible frame on a rectangle of physical desktop pixels ({l, t, r, b}, as Win32.LTRB
    ; makes): ToCell from step 3 on, with the rectangle in the place of the cell (docs/layouts-save-design.md
    ; section 8). The monitor is the one the rectangle is on; the bounds that stand for the work area in the
    ; anchor rule are that monitor's work area, widened to include the rectangle when it is not inside it, so
    ; a rectangle that hangs over the screen's edge is taken as it is. opts:
    ;   square    true (default): corners, border and tracking as for any snap. false: corners and border
    ;             are left alone, the window is not tracked, and a window that was tracked is un-snapped.
    ;   activate  true (default): a minimized window comes back active, as with ToCell. false: it comes back
    ;             without activation (SW_SHOWNOACTIVATE) and nothing is brought to the foreground.
    ; Returns the same result object as ToCell, with cell = the rectangle and grid = "rect".
    static ToRect(rect, win := "A", opts := "") {
        t0 := Win32.QPC()
        if !IsObject(rect)
            throw ValueError("ToRect needs a rectangle {l, t, r, b}", -1)
        cell := Win32.LTRB(rect.l, rect.t, rect.r, rect.b)
        if cell.w <= 0 || cell.h <= 0
            throw ValueError("empty rectangle " Win32.RectStr(cell), -1)
        square := !IsObject(opts) || !opts.HasOwnProp("square") || opts.square
        activate := !IsObject(opts) || !opts.HasOwnProp("activate") || opts.activate
        res := {ok: false, status: "", reason: "", hwnd: 0, cell: "", frame: "", err: "", ms: 0, moves: 0
            , forced: false, late: false, miss: false, corners: "", grid: "rect", t0: t0}
        Snap._MaskMenu()
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        ctx := 0
        try {
            Snap._Sweep()
            ctx := Snap._Place(res, 0, 0, 0, 0, 0, 0, win, 0, {rect: cell, activate: activate, square: square})
            if res.status != "refused" {
                if square
                    res.corners := Snap._Cosmetics(res.hwnd, res.frame, ctx)
                else {
                    Snap.Unsnap(res.hwnd)
                    res.corners := "unchanged"
                }
                Snap._ScheduleRecheck(res, ctx)
            }
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        Snap._Report(res)
        return res
    }

    ; The bounds of a rectangle job: the work area, widened to include the rectangle (ToRect)
    static _Bounds(work, rect) => Win32.LTRB(Min(work.l, rect.l), Min(work.t, rect.t), Max(work.r, rect.r), Max(work.b, rect.b))

    ; Several windows at once (lib\snap-split.ahk, docs/design.md section 19). A window answers a move only
    ; after it has laid itself out at the new size, so moving six windows one after the other takes the sum
    ; of six apps' layout times. Prestage sends every window of `jobs` ([{hwnd, cols, rows, col, row, colSpan,
    ; rowSpan}], or {hwnd, rect} for a rectangle of ToRect) the move ToCell would make first, without waiting for the app (WPF_ASYNCWINDOWPLACEMENT,
    ; SWP_ASYNCWINDOWPOS), so the apps lay themselves out side by side, and waits until each one has carried
    ; its move out (at most waitMs in all). A second round goes to the windows not yet on their cells: a
    ; window's invisible borders change when it leaves maximized, and a window that refused its size (its own
    ; minimum) is sent where the anchor rule of section 5 puts it at the size it kept. Prestage decides
    ; nothing and reports nothing: every window still goes through ToCell afterwards, which finds it on its
    ; cell (or moves it the rest of the way) and makes and checks the result as for any snap. Minimized,
    ; fixed-size and ineligible windows and windows that do not answer within 30 ms are left to ToCell.
    ; Returns the number of moves sent.
    static Prestage(jobs, monitor := 0, rounds := 2, waitMs := 250) {
        old := Win32.EnterPhysical()
        DllCall("winmm\timeBeginPeriod", "uint", 1)                         ; 1 ms sleeps while waiting
        sent := 0, st := [], Snap.LastPrestage := rounds_ := []
        try {
            for j in jobs {
                h := j.hwnd
                if Snap.Eligibility(h) != "" || Win32.IsIconic(h)
                    continue
                ; not answering at once (hung, or busy): left to ToCell, which waits for it or refuses it. A move
                ; sent to it now would be carried out whenever it answers again, after everything else.
                if !DllCall("SendMessageTimeoutW", "ptr", h, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 30, "ptr*", &reply := 0, "ptr")
                    continue
                if j.HasOwnProp("rect") {                 ; a rectangle job (ToRect): its rectangle's monitor
                    cell := Win32.LTRB(j.rect.l, j.rect.t, j.rect.r, j.rect.b)
                    m := Win32.MonitorInfo(Win32.MonitorOfRect(cell))
                    bounds := Snap._Bounds(m.work, cell)
                } else {
                    m := monitor ? Win32.MonitorByNumber(monitor) : Win32.MonitorInfo(Win32.MonitorOfWindow(h))
                    cell := Snap.CellRect(m.work, j.cols, j.rows, j.col, j.row, j.colSpan, j.rowSpan)
                    bounds := m.work
                }
                style := Win32.Style(h)
                st.Push({h: h, m: m, cell: cell, bounds: bounds
                    , sizable: (style & 0x40000) != 0, ex: Win32.ExStyle(h), fw: 0, fh: 0, sureW: false, sureH: false, leaving: false, restore: false})
            }
            t0 := Win32.QPC()
            loop rounds {
                batch := []
                for s in st {
                    h := s.h, rc := Win32.Rect(h)
                    if !rc
                        continue
                    if Win32.IsZoomed(h) || Win32.IsArranged(h) {
                        wp := Snap._LeavePlacement(h, s.cell, s.m, s.sizable, false, Win32.IsZoomed(h), s.ex, &req, s.bounds)
                        NumPut("uint", 4, wp, 4)                                  ; WPF_ASYNCWINDOWPLACEMENT
                        if !Snap.Animate
                            Win32.DwmSetInt(h, 3, 1)                              ; DWMWA_TRANSITIONS_FORCEDISABLED
                        s.leaving := true, s.restore := true
                        if !Win32.SetPlacement(h, wp)
                            continue
                    } else if s.sizable {
                        ; the cell's size, at the place where the anchor rule puts the size the window kept in
                        ; the round before (if it kept one): a window held by its minimum then lands there
                        fr := Snap._ReadFrame(h, rc), ins := Win32.Insets(rc, fr)
                        p := Snap._Anchor(s.cell, Max(s.cell.w, s.fw), Max(s.cell.h, s.fh), s.bounds)
                        req := Win32.LTRB(p.x - ins.l, p.y - ins.t, p.x + s.cell.w + ins.r, p.y + s.cell.h + ins.b)
                        if Win32.RectEq(rc, req)
                            continue
                        ; same place and it kept a larger size: asking again could change nothing, and an
                        ; unchanged window gives no sign that it is done; ToCell sees to it
                        if (s.fw || s.fh) && rc.l = req.l && rc.t = req.t
                            continue
                        if !Win32.SetPos(h, req.l, req.t, req.w, req.h, 0x4214)  ; SWP_ASYNCWINDOWPOS NOOWNERZORDER NOACTIVATE NOZORDER
                            continue
                        s.restore := false
                    } else
                        continue
                    s.req := req, s.rc0 := rc, s.done := false
                    batch.Push(s), sent++
                }
                if !batch.Length
                    break
                ; wait until every window has carried its move out: no longer maximized and somewhere else
                loop {
                    left := 0
                    for s in batch {
                        if s.done
                            continue
                        rc := Win32.Rect(s.h)
                        if !rc || !Win32.IsZoomed(s.h) && !Win32.RectEq(rc, s.rc0) {
                            s.done := true
                            ; larger than asked: the app's own minimum size, or (after leaving maximized) an
                            ; app that sets its own size once restored (VS Code took its old floating size,
                            ; 1038x595, for a moment). The next round asks for the cell's size again where the
                            ; anchor rule puts the larger size. ToCell is told only of a clear refusal of a
                            ; plain move (8 px or more), never of what a window did on leaving maximized.
                            s.fw := s.fh := 0
                            if rc && s.sizable {
                                fr := Snap._ReadFrame(s.h, rc)
                                if rc.w > s.req.w
                                    s.fw := fr.w, s.sureW := !s.restore && rc.w - s.req.w >= 8
                                if rc.h > s.req.h
                                    s.fh := fr.h, s.sureH := !s.restore && rc.h - s.req.h >= 8
                            }
                        } else
                            left++
                    }
                    if !left || Win32.QPC() - t0 > waitMs
                        break
                    DllCall("Sleep", "uint", 1)
                }
                late := ""
                for s in batch
                    if !s.done
                        late .= (late = "" ? "" : " ") Format("0x{:X}", s.h)
                rounds_.Push({sent: batch.Length, ms: Round(Win32.QPC() - t0, 1), late: late})
            }
        } finally {
            for s in st {
                if s.leaving && !Snap.Animate
                    Win32.DwmSetInt(s.h, 3, 0)
                ; for ToCell: the size this window kept, if it still has it
                fr := (s.sureW || s.sureH) ? Snap._ReadFrame(s.h) : ""
                if fr && (!s.sureW || fr.w = s.fw) && (!s.sureH || fr.h = s.fh)
                    Snap._floor[s.h] := {w: s.sureW ? s.fw : 0, h: s.sureH ? s.fh : 0, t: Win32.QPC()}
            }
            DllCall("winmm\timeEndPeriod", "uint", 1)
            Win32.LeavePhysical(old)
        }
        return sent
    }

    ; Un-snap a window this script snapped: corner preference and border back to what they were.
    static Unsnap(hwnd) {
        if !Snap.Tracked.Has(hwnd)
            return false
        e := Snap.Tracked[hwnd]
        Snap.Tracked.Delete(hwnd)
        if Snap._pending.Has(hwnd)
            Snap._pending.Delete(hwnd)
        if Win32.IsWindow(hwnd) {
            if e.squared
                Win32.DwmSetInt(hwnd, 33, e.corner)
            if e.border
                Win32.DwmSetInt(hwnd, 34, 0xFFFFFFFF)          ; DWMWA_COLOR_DEFAULT
        }
        if !Snap.Tracked.Count
            Snap._Unhook()
        return true
    }

    ; Un-snap every tracked window (also runs when the script exits).
    static UnsnapAll() {
        hw := []
        for h in Snap.Tracked
            hw.Push(h)
        for h in hw
            Snap.Unsnap(h)
    }

    ; ================================================================ the algorithm

    ; Steps 3 to 10. Fills `res`; returns the context the deferred re-check needs. R = {rect, activate, square}:
    ; the rectangle of ToRect in the place of the grid cell (and its monitor in the place of `monitor`);
    ; square = false: the corners stay round, so the fit does not look for a size that square corners need.
    static _Place(res, cols, rows, col, row, colSpan, rowSpan, win, monitor, R := "") {
        ; step 3: resolve and check
        hwnd := 0
        if IsInteger(win)
            hwnd := Integer(win)
        else
            try hwnd := WinExist(win)
        if Snap.Resolve != "" && hwnd             ; e.g. the picker's panel -> the picker's target
            hwnd := Snap.Resolve.Call(hwnd)
        res.hwnd := hwnd
        why := Snap.Eligibility(hwnd)
        if why != ""
            return Snap._Refuse(res, why)
        ; step 4: is it answering?
        if !DllCall("SendMessageTimeoutW", "ptr", hwnd, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 200, "ptr*", &reply := 0, "ptr")
            return Snap._Refuse(res, "busy")
        ; step 5: monitor and work area
        activate := true, square := true
        if IsObject(R) {
            cell := R.rect, activate := R.activate, square := R.square
            m := Win32.MonitorInfo(Win32.MonitorOfRect(cell))
            work := Snap._Bounds(m.work, cell)
        } else {
            m := monitor ? Win32.MonitorByNumber(monitor) : Win32.MonitorInfo(Win32.MonitorOfWindow(hwnd))
            work := m.work
            ; step 6: the cell, from shared edges
            cell := Snap.CellRect(work, cols, rows, col, row, colSpan, rowSpan)
        }
        res.cell := cell
        ; step 7: state
        style := Win32.Style(hwnd), ex := Win32.ExStyle(hwnd)
        sizable := (style & 0x40000) != 0
        iconic := Win32.IsIconic(hwnd), zoomed := Win32.IsZoomed(hwnd), arranged := Win32.IsArranged(hwnd)
        ctx := {hwnd: hwnd, cell: cell, work: work, mon: m.mon, hmon: m.hmon, sizable: sizable, square: square}
        ; step 8: leave minimized, maximized and arranged in one call
        fg0 := iconic && !activate ? DllCall("GetForegroundWindow", "ptr") : 0
        if iconic || zoomed || arranged {
            wp := Snap._LeavePlacement(hwnd, cell, m, sizable, iconic, zoomed, ex, , work, activate)
            if !Snap.Animate
                Win32.DwmSetInt(hwnd, 3, 1)                       ; DWMWA_TRANSITIONS_FORCEDISABLED
            ok := Win32.SetPlacement(hwnd, wp)
            lastErr := A_LastError
            res.moves++
            if !Snap.Animate
                Win32.DwmSetInt(hwnd, 3, 0)
            if !ok && lastErr = 5
                return Snap._Refuse(res, "access-denied")
            ; SW_SHOWNORMAL activates, except tool windows (measured: a minimized +ToolWindow Gui came
            ; back inactive, behind other windows). A window the user brings back must be in front.
            if iconic && activate && DllCall("GetForegroundWindow", "ptr") != hwnd
                DllCall("SetForegroundWindow", "ptr", hwnd)
        }
        ; steps 9 and 10
        Snap._Fit(res, ctx)
        ; activate = false: Windows still activated some windows brought back from minimized with
        ; SW_SHOWNOACTIVATE (measured on the VM: every app in some runs, none in others); the focus goes back
        if fg0 && fg0 != hwnd && DllCall("GetForegroundWindow", "ptr") = hwnd && Win32.IsWindow(fg0)
            DllCall("SetForegroundWindow", "ptr", fg0)
        return ctx
    }

    ; Step 8's WINDOWPLACEMENT: normal state (SW_SHOWNORMAL for a minimized window, which activates it, else
    ; SW_SHOWNOACTIVATE) with the restore rectangle on the cell, from the insets measured now. bounds: what
    ; stands for the work area in the anchor rule ("" = m.work; ToRect widens it); activate = false: a
    ; minimized window comes back with SW_SHOWNOACTIVATE too.
    static _LeavePlacement(hwnd, cell, m, sizable, iconic, zoomed, ex, &req := "", bounds := "", activate := true) {
        work := IsObject(bounds) ? bounds : m.work
        if iconic
            ins := {l: 0, t: 0, r: 0, b: 0}
        else {
            ins := Snap._VisibleInsets(hwnd)
            if zoomed {
                ; A maximized window draws no border, so its frame is the work area and its insets are one
                ; border wider than they will be once it is restored (measured on every test app at 150%: 11
                ; maximized, 9 restored; Notepad 11/11/11/9 and 7). Predicted here so that the window comes
                ; out on its cell in this one move; a wrong guess only costs the usual corrective move of step 9.
                d := Max(0, Min(ins.l, ins.r, ins.b) - Snap._BorderPx(Win32.WindowDpi(hwnd)))
                ins := {l: d, t: 0, r: d, b: d}
            }
        }
        wp := Win32.GetPlacement(hwnd)
        dx := 0, dy := 0
        if !(ex & 0x80)                                       ; workspace coordinates unless WS_EX_TOOLWINDOW
            dx := m.work.l - m.mon.l, dy := m.work.t - m.mon.t
        if sizable {
            l := cell.l - ins.l, t := cell.t - ins.t, r := cell.r + ins.r, b := cell.b + ins.b
        } else {
            ow := NumGet(wp, 36, "int") - NumGet(wp, 28, "int"), oh := NumGet(wp, 40, "int") - NumGet(wp, 32, "int")
            p := Snap._Anchor(cell, ow - ins.l - ins.r, oh - ins.t - ins.b, work)
            l := p.x - ins.l, t := p.y - ins.t, r := l + ow, b := t + oh
        }
        NumPut("uint", 0, wp, 4)
        NumPut("uint", iconic && activate ? 1 : 4, wp, 8)     ; SW_SHOWNORMAL (activates) / SW_SHOWNOACTIVATE
        NumPut("int", l - dx, "int", t - dy, "int", r - dx, "int", b - dy, wp, 28)
        req := Win32.LTRB(l, t, r, b)
        return wp
    }

    ; Steps 9 (measure, move, read back) and 10 (when the frame is not the cell).
    static _Fit(res, ctx) {
        hwnd := ctx.hwnd, cell := ctx.cell, work := ctx.work, sizable := ctx.sizable
        ins0 := "", lastReq := ""
        ; a size the window kept against a smaller request moments ago (Prestage): aim at once where the
        ; anchor rule puts it at that size, instead of asking for the cell again and then moving it back
        fw := cell.w, fh := cell.h
        if Snap._floor.Has(hwnd) {
            f := Snap._floor[hwnd]
            Snap._floor.Delete(hwnd)
            if Win32.QPC() - f.t < 1000
                fw := Max(fw, f.w), fh := Max(fh, f.h)
        }
        loop 3 {
            if A_Index > 1 && Win32.QPC() - res.t0 > 250
                break
            rc := Win32.Rect(hwnd)
            if !rc
                return Snap._Refuse(res, "no-window")
            fr := Snap._ReadFrame(hwnd, rc)
            ins := Win32.Insets(rc, fr)
            if ins0 = ""
                ins0 := ins
            if sizable {
                p := Snap._Anchor(cell, fw, fh, work)              ; = the cell's corner when fw, fh are the cell's
                want := Win32.LTRB(p.x - ins.l, p.y - ins.t, p.x + fw + ins.r, p.y + fh + ins.b)
            } else {
                p := Snap._Anchor(cell, fr.w, fr.h, work)
                want := Win32.LTRB(p.x - ins.l, p.y - ins.t, p.x - ins.l + rc.w, p.y - ins.t + rc.h)
            }
            if Win32.RectEq(rc, want)
                break
            if !Snap._Move(res, hwnd, want, sizable ? 0x0214 : 0x0215)
                return
            lastReq := want
            rc2 := Win32.Rect(hwnd), fr2 := Snap._ReadFrame(hwnd, rc2)
            if Win32.RectEq(fr2, cell) || Win32.InsetsEq(Win32.Insets(rc2, fr2), ins)
                break
        }
        fr := Snap._ReadFrame(hwnd)
        res.forced := false
        virt := sizable && Snap._IsVirtualized(hwnd, ctx.hmon)
        shrunk := sizable && Snap._IsShrunk(hwnd, ctx.hmon)
        ctx.shrunk := shrunk
        ; a stretched window on its cell whose size would leave a transparent line under square corners
        ; (section 8) still goes through the search, which looks for a size without that line
        lineOnCell := virt && Snap.SquareCorners && (!ctx.HasOwnProp("square") || ctx.square) && Win32.RectEq(fr, cell) && Snap._LineClasses(hwnd, ctx.hmon)
            && Snap._SquareLeavesLine(hwnd, ctx.hmon)
        if Win32.RectEq(fr, cell) && !lineOnCell {
            res.status := "exact"
        } else if !sizable {
            res.status := "fixed-size"
        } else if (virt || shrunk) && Snap._MaxErr(fr, cell) <= 2 {
            fr := Snap._VirtualSearch(res, ctx, ins0, lastReq)
            ; `approx` only when its promise holds; the search can stop (9th try, 250 ms) short of it
            res.status := Win32.RectEq(fr, cell) ? "exact" : Snap._ApproxHolds(fr, cell, work, ctx) ? "approx" : "inexact"
        } else {
            res.status := "size-limit"
            if Snap.ForceSize {
                ins := Snap._VisibleInsets(hwnd)
                want := Win32.LTRB(cell.l - ins.l, cell.t - ins.t, cell.r + ins.r, cell.b + ins.b)
                if !Snap._Move(res, hwnd, want, 0x0614)              ; + SWP_NOSENDCHANGING: skips the app's size check
                    return
                fr := Snap._ReadFrame(hwnd)
                if Win32.RectEq(fr, cell)
                    res.status := "exact", res.forced := true
            }
            if res.status = "size-limit" {
                p := Snap._Anchor(cell, fr.w, fr.h, work)
                if fr.l != p.x || fr.t != p.y {
                    ins := Snap._VisibleInsets(hwnd)
                    if !Snap._Move(res, hwnd, Win32.LTRB(p.x - ins.l, p.y - ins.t, p.x - ins.l, p.y - ins.t), 0x0215)
                        return
                    fr := Snap._ReadFrame(hwnd)
                }
            }
        }
        res.frame := fr
        res.err := {l: cell.l - fr.l, t: cell.t - fr.t, r: fr.r - cell.r, b: fr.b - cell.b}
        res.ok := Win32.RectEq(fr, cell)
        res.ms := Round(Win32.QPC() - res.t0, 2)
        res.miss := res.ms >= Snap.BudgetMs
    }

    ; The visible frame: the DWM frame, or the rect when there is none; for a bitmap-shrunk window the part
    ; of that frame Windows really paints (_PaintedFrame). Every frame the library compares, records or
    ; reports comes from here.
    static _ReadFrame(hwnd, rc := "") {
        if !IsObject(rc)
            rc := Win32.Rect(hwnd)
        fr := Win32.Frame(hwnd)
        if !fr
            return rc
        return Snap._PaintedFrame(hwnd, fr, rc)
    }

    static _VisibleInsets(hwnd) {
        rc := Win32.Rect(hwnd)
        return Win32.Insets(rc, Snap._ReadFrame(hwnd, rc))
    }

    ; One SetWindowPos. On failure fills `res` as refused and returns false.
    static _Move(res, hwnd, want, flags) {
        ok := Win32.SetPos(hwnd, want.l, want.t, want.w, want.h, flags)
        lastErr := A_LastError
        res.moves++
        if !ok {
            Snap._Refuse(res, lastErr = 5 ? "access-denied" : "failed:" lastErr)
            return false
        }
        return true
    }

    static _Refuse(res, why) {
        res.status := "refused", res.reason := why, res.ok := false
        res.ms := Round(Win32.QPC() - res.t0, 2)
        return 0
    }

    ; Where the frame (fw x fh) of a window that cannot be the cell goes (docs/design.md section 5): keep
    ; the left / top edge, except in a cell that touches only the right / bottom work-area edge; then pull
    ; the window back inside the right / bottom work-area edge (a cell in the middle, such as the middle
    ; row third, touches neither); never above or left of the work area, which wins when the window is
    ; larger than the whole work area.
    static _Anchor(cell, fw, fh, work) {
        x := cell.l, y := cell.t
        if cell.r = work.r && cell.l != work.l
            x := cell.r - fw
        if cell.b = work.b && cell.t != work.t
            y := cell.b - fh
        return {x: Max(Min(x, work.r - fw), work.l), y: Max(Min(y, work.b - fh), work.t)}
    }

    ; The promise of `approx`: an inner edge never short of the cell (no gap to the neighbour) and at most
    ; 2 px over it (2 only where the search avoided the line of section 8; otherwise 1), a work-area edge
    ; never past it (no spill) and at most 1 px short. A bitmap-shrunk window (fix round 3), whose visible
    ; frame is exactly what it paints: a work-area edge never short (that would be a line of desktop), and
    ; past it only off screen (no monitor beyond the edge), by at most 2 px.
    static _ApproxHolds(fr, cell, work, ctx := "") {
        shrunk := IsObject(ctx) && ctx.HasOwnProp("shrunk") && ctx.shrunk
        for side in ["l", "t", "r", "b"] {
            v := (side = "l" || side = "t") ? cell.%side% - fr.%side% : fr.%side% - cell.%side%    ; + = sticks out
            if cell.%side% != work.%side%
                bad := v < 0 || v > 2
            else if shrunk
                bad := v < 0 || v > 2 || (v > 0 && !Snap._Offscreen(ctx, side))
            else
                bad := v < -1 || v > 0
            if bad
                return false
        }
        return true
    }

    ; Is the work-area edge `side` of the cell also the monitor's edge, with no monitor beyond it? A frame
    ; that sticks out there is off screen. Cached in ctx.
    static _Offscreen(ctx, side) {
        if !ctx.HasOwnProp("off")
            ctx.off := Map()
        if ctx.off.Has(side)
            return ctx.off[side]
        c := ctx.cell, w := ctx.work, m := ctx.mon, mx := (c.l + c.r) // 2, my := (c.t + c.b) // 2
        if c.%side% != w.%side% || w.%side% != m.%side%
            v := false
        else {
            x := side = "l" ? w.l - 1 : side = "r" ? w.r : mx
            y := side = "t" ? w.t - 1 : side = "b" ? w.b : my
            v := !DllCall("MonitorFromPoint", "int64", (y << 32) | (x & 0xFFFFFFFF), "uint", 0, "ptr")   ; MONITOR_DEFAULTTONULL
        }
        ctx.off[side] := v
        return v
    }

    ; Where a bitmap-SHRUNK window (its DPI above its monitor's: a system-aware app after the scale went
    ; down, or on a second monitor with a lower scale) really paints, against its DWM frame (docs/design.md
    ; section 5, fix round 3). Measured on Windows 11 25H2 at six DPI pairs (120/96, 144/96, 144/120,
    ; 168/96, 168/120, 168/144) with four window kinds, 32 to 72 positions and sizes each: Windows scales the
    ; window's bitmap, whose border band B (AdjustWindowRectExForDpi at the window's DPI) is transparent,
    ; by k = monitor DPI / window DPI and draws its own border (T = 1 px at 96 and 120 DPI, 2 at 144 and 168)
    ; just outside the scaled content, which starts ceil(B * k) inside the rect. The DWM frame instead sits
    ; round((B - Tw) * k) inside the rect (Tw = the border at the window's DPI), up to 1 px further out:
    ; that pixel is desktop. So, per side whose inset is not 0, the paint begins at
    ; Max(frame inset, ceil(B * k) - T). When the frame inset the model predicts is not the measured one
    ; (a window that draws its own frame), the paint is taken to be 1 px inside the frame on that side,
    ; which costs at most a hidden 1 px overlap and never a gap. Any other window: the frame itself.
    static _PaintedFrame(hwnd, fr, rc) {
        wdpi := Win32.WindowDpi(hwnd)
        mdpi := wdpi ? Win32.MonitorDpi(Win32.MonitorOfWindow(hwnd)) : 0
        if !wdpi || !mdpi || wdpi <= mdpi || !IsObject(rc)
            return fr
        a := Buffer(16, 0)
        if !DllCall("AdjustWindowRectExForDpi", "ptr", a, "uint", Win32.Style(hwnd), "int", 0, "uint", Win32.ExStyle(hwnd), "uint", wdpi)
            return fr
        B := -NumGet(a, 0, "int")                               ; the sizing border, same on every side
        Tw := Snap._BorderPx(wdpi), Tm := Snap._BorderPx(mdpi)
        fPred := ((B - Tw) * mdpi * 2 + wdpi) // (wdpi * 2)       ; round half up of (B - Tw) * k
        p := (B * mdpi + wdpi - 1) // wdpi - Tm                   ; ceil(B * k) - T
        ins := Win32.Insets(rc, fr), out := {}
        for side in ["l", "t", "r", "b"] {
            f := ins.%side%
            out.%side% := f <= 0 ? f : f = fPred ? Max(f, p) : f + 1
        }
        return Win32.LTRB(rc.l + out.l, rc.t + out.t, rc.r - out.r, rc.b - out.b)
    }

    ; the width of the border DWM draws at a DPI: 1 px at 96 and 120, 2 at 144 to 216, 3 from 240
    ; (DWMWA_VISIBLE_FRAME_BORDER_THICKNESS of a window at that DPI)
    static _BorderPx(dpi) => Max(1, (dpi * 2 + 96) // 192)

    ; bitmap-shrunk: the window's DPI is above its monitor's (the counterpart of _IsVirtualized)
    static _IsShrunk(hwnd, hmon) {
        wdpi := Win32.WindowDpi(hwnd), mdpi := Win32.MonitorDpi(hmon)
        return wdpi && mdpi && wdpi > mdpi
    }

    static _MaxErr(fr, cell) => Max(Abs(fr.l - cell.l), Abs(fr.t - cell.t), Abs(fr.r - cell.r), Abs(fr.b - cell.b))

    ; DPI-virtualized: the window's DPI is below its monitor's, so Windows bitmap-stretches it
    static _IsVirtualized(hwnd, hmon) {
        wdpi := Win32.WindowDpi(hwnd), mdpi := Win32.MonitorDpi(hmon)
        return wdpi && mdpi && wdpi < mdpi
    }

    ; Cost of one axis of a frame against its cell: per pixel, a gap on an inner edge or a spill past a
    ; work-area edge costs 3; an overlap on an inner edge or a shortfall at a work-area edge costs 1.
    ; A bitmap-shrunk window (ctx.shrunk, fix round 3) paints exactly its visible frame, so a shortfall at a
    ; work-area edge is a line of desktop and costs 3; a spill there costs 0.25 when it is off screen
    ; (_Offscreen) and 2 otherwise (onto the taskbar or another monitor).
    static _AxisCost(fr, cell, work, lo, hi, ctx := "") {
        shrunk := IsObject(ctx) && ctx.HasOwnProp("shrunk") && ctx.shrunk
        c := 0
        for side in [lo, hi] {
            v := (side = "l" || side = "t") ? cell.%side% - fr.%side% : fr.%side% - cell.%side%    ; + = sticks out
            outer := cell.%side% = work.%side%
            if v > 0
                c += v * (!outer ? 1 : !shrunk ? 3 : Snap._Offscreen(ctx, side) ? 0.25 : 2)
            else if v < 0
                c += -v * (outer && !shrunk ? 1 : 3)
        }
        return c
    }

    ; Bounded search for DPI-virtualized windows (docs/design.md section 5). Returns the final frame.
    static _VirtualSearch(res, ctx, ins0, lastReq) {
        D := [[0, 0], [0, 1], [-1, 0], [-1, 1], [1, 0], [0, -1], [1, 1], [-1, -1], [1, -1]]
        hwnd := ctx.hwnd, cell := ctx.cell, work := ctx.work
        lineAware := Snap.SquareCorners && (!ctx.HasOwnProp("square") || ctx.square) && Snap._LineClasses(hwnd, ctx.hmon)
        if lineAware || ctx.shrunk {
            ; requests 2 px wider too: some cells have no size within 1 px that avoids the line, and a shrunk
            ; window whose rect crosses the monitor edge cannot take every width there (fix round 3)
            for more in [[0, 2], [-2, 0], [1, 2], [-2, -1], [-1, 2], [-2, 1]]
                D.Push(more)
            return Snap._VirtualSearchPairs(res, ctx, ins0, lastReq, D, lineAware)
        }
        base := Win32.LTRB(cell.l - ins0.l, cell.t - ins0.t, cell.r + ins0.r, cell.b + ins0.b)
        Req(kx, ky) => Win32.LTRB(base.l + D[kx][1], base.t + D[ky][1], base.r + D[kx][2], base.b + D[ky][2])
        bestX := 1, bestY := 1, costX := 1e9, costY := 1e9, lastX := 0, lastY := 0
        for k, cand in D {
            if costX <= 1 && costY <= 1
                break
            if k > 1 && Win32.QPC() - res.t0 > 250
                break
            kx := costX <= 1 ? bestX : k, ky := costY <= 1 ? bestY : k
            want := Req(kx, ky)
            if !(k = 1 && Win32.RectEq(lastReq, want)) {            ; candidate 1 is usually what step 9 just asked for
                if !Snap._Move(res, hwnd, want, 0x0214)
                    return Snap._ReadFrame(hwnd)
            }
            lastX := kx, lastY := ky
            fr := Snap._ReadFrame(hwnd)
            cx := Snap._AxisCost(fr, cell, work, "l", "r"), cy := Snap._AxisCost(fr, cell, work, "t", "b")
            if cx < costX
                costX := cx, bestX := kx
            if cy < costY
                costY := cy, bestY := ky
        }
        if lastX != bestX || lastY != bestY {
            if !Snap._Move(res, hwnd, Req(bestX, bestY), 0x0214)
                return Snap._ReadFrame(hwnd)
        }
        return Snap._ReadFrame(hwnd)
    }

    ; The search of a stretched window whose size decides whether square corners leave a transparent line
    ; (section 8): the two axes respond independently, so any tried x request combines with any tried y
    ; request. The chosen pair is the cheapest by _AxisCost, plus 1.5 for a size that would leave the
    ; line (that window then keeps round corners). So, in this order: no line within 1 px; no line with a
    ; 2 px overlap at an inner edge (hidden under the neighbour); the line within 1 px, with round corners;
    ; never a gap to avoid the line. Stops when a pair without the line has both axes at cost 1 or less,
    ; after the 15th try, or at 250 ms; then one more call when the last request is not the chosen pair.
    static _VirtualSearchPairs(res, ctx, ins0, lastReq, D, lineAware := true) {
        hwnd := ctx.hwnd, cell := ctx.cell, work := ctx.work
        wdpi := Win32.WindowDpi(hwnd), mdpi := Win32.MonitorDpi(ctx.hmon)
        base := Win32.LTRB(cell.l - ins0.l, cell.t - ins0.t, cell.r + ins0.r, cell.b + ins0.b)
        Req(kx, ky) => Win32.LTRB(base.l + D[kx][1], base.t + D[ky][1], base.r + D[kx][2], base.b + D[ky][2])
        cX := Map(), cY := Map(), wL := Map(), hL := Map()
        best := "", last := 0
        done := lineAware ? 1 : 0.5           ; a shrunk window keeps looking for a frame without an inner overlap
        for k, cand in D {
            if k > 1 && Win32.QPC() - res.t0 > 250
                break
            want := Req(k, k)
            if !(k = 1 && Win32.RectEq(lastReq, want)) {
                if !Snap._Move(res, hwnd, want, 0x0214)
                    return Snap._ReadFrame(hwnd)
            }
            last := k
            fr := Snap._ReadFrame(hwnd), rc := Win32.Rect(hwnd)
            cX[k] := Snap._AxisCost(fr, cell, work, "l", "r", ctx), cY[k] := Snap._AxisCost(fr, cell, work, "t", "b", ctx)
            wL[k] := Round(rc.w * wdpi / mdpi), hL[k] := Round(rc.h * wdpi / mdpi)
            if IsObject(Snap.Trace)
                Snap.Trace.Push(k " req " Win32.RectStr(want) " frame " Win32.RectStr(fr) " log " wL[k] "x" hL[k] " cost " cX[k] "/" cY[k])
            best := ""
            for kx, cx in cX
                for ky, cy in cY {
                    line := lineAware && Snap._StretchLine(Round(mdpi * 100 / wdpi), wL[kx], hL[ky])
                    c := cx + cy + (line ? 1.5 : 0)
                    if !IsObject(best) || c < best.c
                        best := {c: c, kx: kx, ky: ky, line: line, cx: cx, cy: cy}
                }
            if !best.line && best.cx <= done && best.cy <= done
                break
        }
        if best.kx != last || best.ky != last {
            if !Snap._Move(res, hwnd, Req(best.kx, best.ky), 0x0214)
                return Snap._ReadFrame(hwnd)
        }
        return Snap._ReadFrame(hwnd)
    }

    ; ================================================================ step 11: corners, border, tracking

    ; Would DWMWCP_DONOTROUND leave a 1 px transparent line between the window's content and the border
    ; DWM draws (docs/design.md section 8)? Measured on Windows 11 25H2: DWM draws a square-cornered
    ; window's border at most 2 px thick but leaves the window's whole 1-logical-px border band
    ; transparent, so a window whose band is 3 px (DWMWA_VISIBLE_FRAME_BORDER_THICKNESS = 3, at 250% and
    ; above) shows a line on every side; a bitmap-stretched window shows one on its right side for some
    ; logical sizes (_StretchLine). Rounded corners never showed the line.
    static _SquareLeavesLine(hwnd, hmon) {
        wdpi := Win32.WindowDpi(hwnd), mdpi := Win32.MonitorDpi(hmon)
        if !wdpi || !mdpi || wdpi >= mdpi
            return Win32.DwmGetInt(hwnd, 37, &t) = 0 && t > 2
        rc := Win32.Rect(hwnd)
        return Snap._StretchLine(Round(mdpi * 100 / wdpi), Round(rc.w * wdpi / mdpi), Round(rc.h * wdpi / mdpi))
    }

    ; For a stretched window: does its logical size (w x h, rect including the invisible borders) decide
    ; the line, so that the search can avoid it? True at the ratios where only some sizes show it.
    static _LineClasses(hwnd, hmon) {
        wdpi := Win32.WindowDpi(hwnd), mdpi := Win32.MonitorDpi(hmon)
        if !wdpi || !mdpi || wdpi >= mdpi
            return false
        pct := Round(mdpi * 100 / wdpi)
        return pct = 150 || pct = 175 || pct = 225
    }

    ; The measured table (monitor DPI / window DPI in percent; w, h = logical rect size). 125% and 200%:
    ; never (12 x 12 sizes each). 150%: w and h both odd. 175% and 225%: three of the 16 classes of
    ; (w mod 4, h mod 4). 250% and 300%: always, on every side. Any other ratio was not measured and
    ; counts as "always", so such a window keeps round corners.
    static _StretchLine(pct, w, h) {
        switch pct {
            case 125, 200:
                return false
            case 150:
                return Mod(w, 2) = 1 && Mod(h, 2) = 1
            case 175:
                k := Mod(w, 4) "," Mod(h, 4)
                return k = "1,2" || k = "2,2" || k = "2,3"
            case 225:
                k := Mod(w, 4) "," Mod(h, 4)
                return k = "2,0" || k = "3,0" || k = "2,3"
        }
        return true
    }

    ; Corners and border of a snapped window; returns what happened to the corners: "square", "unchanged"
    ; (SquareCorners off, or no DWM) or "round:line" (kept round because square corners would leave a line).
    static _Cosmetics(hwnd, frame, ctx) {
        if Snap.Tracked.Has(hwnd) {
            e := Snap.Tracked[hwnd]                 ; keeps the corner value saved the first time
        } else {
            hr := Win32.DwmGetInt(hwnd, 33, &corner)
            e := {frame: frame, corner: hr = 0 ? corner : 0, squared: false, border: false}
            Snap.Tracked[hwnd] := e
        }
        e.frame := frame
        corners := "unchanged"
        if Snap.SquareCorners {
            if Snap._SquareLeavesLine(hwnd, ctx.hmon) {
                corners := "round:line"
                if e.squared && Win32.DwmSetInt(hwnd, 33, e.corner) = 0     ; squared by an earlier snap
                    e.squared := false
            } else if Win32.DwmSetInt(hwnd, 33, 1) = 0 {   ; DWMWCP_DONOTROUND; fails harmlessly on Windows 10
                e.squared := true, corners := "square"
            }
        }
        if Snap.BorderColor != "" {
            c := Integer(Snap.BorderColor)
            if Win32.DwmSetInt(hwnd, 34, ((c & 0xFF) << 16) | (c & 0xFF00) | ((c >> 16) & 0xFF)) = 0
                e.border := true
        }
        Snap._Hook()
        return corners
    }

    ; Notepad's key tips (docs/design.md section 9). When Alt is held at snap time, send one Ctrl key event
    ; pair through keybd_event (not Send, which AutoHotkey adjusts by its own modifier and hook state):
    ; if a Ctrl is held, its up then its down, so it ends held as the user holds it; else a down then up.
    ; The foreground app then sees a key between Alt down and Alt up, so Alt is not a lone tap, and its
    ; idea of the Ctrl state is put back in step with the keyboard (measured: an unassigned key such as
    ; vkE8, F24 or a repeated Alt down did not stop the key tips once Windows was in the state where they
    ; appear; this pair did).
    ; Not for a chord of keyboard-keys.ahk with Ctrl in it (_tapped): a keyboard taps the whole chord in a few
    ; ms, so its Ctrl release can come just before the pair, whose Ctrl down then stayed down until Ctrl was
    ; pressed again (test/chord-tap.ahk). The other Ctrl key is no way out: its release makes Windows take the
    ; held Ctrl as up for hotkeys, and a held F18 repeats as Shift+Alt+F18, another snap.
    static _MaskMenu() {
        if !Snap.MaskAlt || Snap._maskOff || DllCall("GetAsyncKeyState", "int", 0x12, "short") >= 0      ; VK_MENU
            return
        for side in [[0xA2, 0], [0xA3, 1]] {                                          ; VK_LCONTROL, VK_RCONTROL (extended)
            if DllCall("GetAsyncKeyState", "int", side[1], "short") < 0 {
                if Snap._tapped
                    return
                Snap._Keys([[side[1], side[2], true], [side[1], side[2], false]])
                return
            }
        }
        Snap._Keys([[0xA2, 0, false], [0xA2, 0, true]])
    }

    ; The key events [[vk, extended, up], ...] in ONE SendInput call, so that no other input can come between
    ; them (fix round 1 of section 19: with two keybd_event calls, a layout key pressed again while six
    ; windows were being placed once fell between this Ctrl up and Ctrl down, so Windows saw Win+Alt+6 and
    ; opened the sixth taskbar button's jump list). Same events as keybd_event(vk, 0x1D, flags) sent.
    static _Keys(keys) {
        static size := A_PtrSize = 8 ? 40 : 28, kiOff := A_PtrSize = 8 ? 8 : 4
        buf := Buffer(size * keys.Length, 0)
        for i, k in keys {
            o := (i - 1) * size
            NumPut("uint", 1, buf, o)                                              ; INPUT_KEYBOARD
            NumPut("ushort", k[1], "ushort", 0x1D, "uint", (k[3] ? 2 : 0) | (k[2] ? 1 : 0), buf, o + kiOff)
        }
        DllCall("SendInput", "uint", keys.Length, "ptr", buf, "int", size)
    }

    ; Step 2: forget closed windows, un-snap windows that are no longer on their cell.
    static _Sweep() {
        drop := []
        for hwnd, e in Snap.Tracked {
            if !Win32.IsWindow(hwnd)
                drop.Push(hwnd)
            else if !Win32.IsIconic(hwnd) && !Win32.IsZoomed(hwnd) && !Win32.RectEq(Snap._ReadFrame(hwnd), e.frame)
                drop.Push(hwnd)
        }
        for hwnd in drop
            Snap.Unsnap(hwnd)
    }

    ; ================================================================ step 12: the deferred re-check

    static _ScheduleRecheck(res, ctx) {
        token := ++Snap._seq
        Snap._pending[res.hwnd] := token
        SetTimer(() => Snap._Recheck(res, ctx, token), -Snap.RecheckMs)
    }

    static _Recheck(res, ctx, token) {
        hwnd := res.hwnd
        if !Snap._pending.Has(hwnd) || Snap._pending[hwnd] != token
            return
        Snap._pending.Delete(hwnd)
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        corrected := false
        try {
            if !Win32.IsWindow(hwnd) || Win32.IsIconic(hwnd) || Win32.IsZoomed(hwnd)
                return
            if Win32.RectEq(Snap._ReadFrame(hwnd), res.frame)
                return
            res.lateFrom := Win32.RectStr(Snap._ReadFrame(hwnd))
            res.late := true
            Snap._Fit(res, ctx)
            if Snap.Tracked.Has(hwnd)
                res.corners := Snap._Cosmetics(hwnd, res.frame, ctx)     ; the new size may change the corner decision
            corrected := true
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        if corrected
            Snap._Report(res, true)
    }

    ; ================================================================ the move/size hook (un-snap on drag)

    static _Hook() {
        if Snap._hookHandle
            return
        Snap._hookCb := CallbackCreate(ObjBindMethod(Snap, "_OnWinEvent"), "F", 7)
        ; EVENT_SYSTEM_MOVESIZESTART .. MOVESIZEEND, out of context
        Snap._hookHandle := DllCall("SetWinEventHook", "uint", 0x000A, "uint", 0x000B, "ptr", 0, "ptr", Snap._hookCb
            , "uint", 0, "uint", 0, "uint", 0, "ptr")
    }

    static _Unhook() {
        if Snap._hookHandle
            DllCall("UnhookWinEvent", "ptr", Snap._hookHandle)
        if Snap._hookCb
            CallbackFree(Snap._hookCb)
        Snap._hookHandle := 0, Snap._hookCb := 0
    }

    static _OnWinEvent(hHook, event, hwnd, idObject, idChild, thread, time) {
        if idObject != 0 || !(Snap.Tracked.Has(hwnd) || Snap._pending.Has(hwnd))
            return
        SetTimer(() => Snap.OnMoveSize(event, hwnd), -1)
    }

    ; START cancels a pending re-check; END un-snaps the window when the user moved or resized it.
    static OnMoveSize(event, hwnd) {
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        try {
            if event = 0x000A {
                if Snap._pending.Has(hwnd)
                    Snap._pending.Delete(hwnd)
            } else if Snap.Tracked.Has(hwnd) {
                if !Win32.IsWindow(hwnd) || !Win32.RectEq(Snap._ReadFrame(hwnd), Snap.Tracked[hwnd].frame)
                    Snap.Unsnap(hwnd)
            }
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
    }

    static _OnExit(*) {
        try Snap.UnsnapAll()
        Snap._Unhook()
    }

    ; ================================================================ step 13: report

    static _Report(res, late := false) {
        Snap.Last := res
        if Snap.LogFile != ""
            try FileAppend(Snap.ResultJson(res, late ? "late" : "") "`n", Snap.LogFile, "UTF-8-RAW")
        if Snap.Notify = "problems" {
            msg := ""
            if res.status = "refused" && RegExMatch(res.reason, "^(busy|access-denied|no-frame|failed)")
                msg := "Snap refused: " (res.reason = "busy" ? "the window is not responding"
                    : res.reason = "access-denied" ? "access denied (the window belongs to an elevated program)"
                    : res.reason = "no-frame" ? "this window has no frame to snap" : res.reason)
            else if res.status = "size-limit"
                msg := "Snap: the window keeps its own minimum or maximum size"
            else if res.status = "inexact"
                msg := "Snap: this DPI-scaled window could not be placed on the cell (off by " Snap._MaxErr(res.frame, res.cell) " px)"
            else if res.miss
                msg := "Snap took " Round(res.ms) " ms"
            if msg != "" {
                ToolTip(msg, , , 20)
                SetTimer(() => ToolTip(, , , 20), -1500)
            }
        }
    }

    ; One JSON line for a result (also used by the tests).
    static ResultJson(res, tag := "") {
        R(r) => IsObject(r) ? '"' Win32.RectStr(r) '"' : '""'
        E(e) => IsObject(e) ? '"' e.l "/" e.t "/" e.r "/" e.b '"' : '""'
        cls := "", exe := ""
        if res.hwnd && Win32.IsWindow(res.hwnd) {
            cls := Win32.ClassName(res.hwnd)
            try exe := WinGetProcessName(res.hwnd)
        }
        return '{"tag":"' tag '","ok":' (res.ok ? "true" : "false") ',"status":"' res.status '","reason":"' res.reason
            . '","hwnd":"' Format("0x{:X}", res.hwnd) '","class":"' cls '","exe":"' exe '","grid":"' res.grid
            . '","cell":' R(res.cell) ',"frame":' R(res.frame) ',"err":' E(res.err) ',"ms":' res.ms ',"moves":' res.moves
            . ',"forced":' (res.forced ? "true" : "false") ',"late":' (res.late ? "true" : "false") ',"corners":"' res.corners '"'
            . ',"miss":' (res.miss ? "true" : "false") '}'
    }
}

; ==================================================================== global helpers
; Each is one line on top of the layout table; `win` is "A" (the active window), a HWND or a WinTitle.

SnapToCell(cols, rows, col, row, colSpan := 1, rowSpan := 1, win := "A", monitor := 0) => Snap.ToCell(cols, rows, col, row, colSpan, rowSpan, win, monitor)
SnapLayout(name, win := "A", monitor := 0) => Snap.Layout(name, win, monitor)
; the visible frame on a rectangle of physical desktop pixels (left, top, width, height)
SnapToRect(l, t, w, h, win := "A") => Snap.ToRect(Win32.LTRB(l, t, l + w, t + h), win)

SnapLeftHalf(win := "A") => Snap.Layout("LeftHalf", win)
SnapRightHalf(win := "A") => Snap.Layout("RightHalf", win)
SnapTopHalf(win := "A") => Snap.Layout("TopHalf", win)
SnapBottomHalf(win := "A") => Snap.Layout("BottomHalf", win)
SnapTopLeftQuarter(win := "A") => Snap.Layout("TopLeftQuarter", win)
SnapTopRightQuarter(win := "A") => Snap.Layout("TopRightQuarter", win)
SnapBottomLeftQuarter(win := "A") => Snap.Layout("BottomLeftQuarter", win)
SnapBottomRightQuarter(win := "A") => Snap.Layout("BottomRightQuarter", win)
SnapLeftThird(win := "A") => Snap.Layout("LeftThird", win)
SnapCenterThird(win := "A") => Snap.Layout("CenterThird", win)
SnapRightThird(win := "A") => Snap.Layout("RightThird", win)
SnapLeftTwoThirds(win := "A") => Snap.Layout("LeftTwoThirds", win)
SnapRightTwoThirds(win := "A") => Snap.Layout("RightTwoThirds", win)
SnapTopThird(win := "A") => Snap.Layout("TopThird", win)
SnapMiddleThird(win := "A") => Snap.Layout("MiddleThird", win)
SnapBottomThird(win := "A") => Snap.Layout("BottomThird", win)
SnapTopTwoThirds(win := "A") => Snap.Layout("TopTwoThirds", win)
SnapBottomTwoThirds(win := "A") => Snap.Layout("BottomTwoThirds", win)
SnapLeftFourth(win := "A") => Snap.Layout("LeftFourth", win)
SnapCenterHalf(win := "A") => Snap.Layout("CenterHalf", win)
SnapRightFourth(win := "A") => Snap.Layout("RightFourth", win)
SnapTopLeftSixth(win := "A") => Snap.Layout("TopLeftSixth", win)
SnapTopCenterSixth(win := "A") => Snap.Layout("TopCenterSixth", win)
SnapTopRightSixth(win := "A") => Snap.Layout("TopRightSixth", win)
SnapBottomLeftSixth(win := "A") => Snap.Layout("BottomLeftSixth", win)
SnapBottomCenterSixth(win := "A") => Snap.Layout("BottomCenterSixth", win)
SnapBottomRightSixth(win := "A") => Snap.Layout("BottomRightSixth", win)
SnapFull(win := "A") => Snap.Layout("Full", win)

; Register a table of [key, action] rows under one modifier. `action` is a function object
; (SnapLeftHalf) or the name of a layout ("LeftHalf"). Each row gets its own closure. A key with modifiers
; of its own ("^!q", "$F13") is bound as written, without the shared one (lib\shortcut.ahk).
SnapBindHotkeys(modifier, table) {
    for row in table {
        hk := Shortcut.Hotkey(modifier, row[1])
        Hotkey(hk, _SnapHotkeyAction(row[2]))
        Shortcut.Register(hk)
    }
}

_SnapHotkeyAction(action) {
    if action is String
        return (*) => Snap.Layout(action)
    return (*) => action()
}
