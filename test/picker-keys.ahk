#Requires AutoHotkey v2.0
#SingleInstance Off
; picker-keys.ahk -- the layout picker through a RUNNING C:\ahk-gordon\main.ahk (test/vm.sh main): its real hotkey
; Ctrl+Win+Alt+Space, real mouse clicks and real key presses, timed from this separate process. Shares no
; code with lib\: the expected geometry, order, palette and cell arithmetic are test\lib\pickgeo.ahk's.
;
;   test/vm.sh main && test/vm.sh run picker-keys.ahk all [kind...]       everything below (default target regedit)
;   test/vm.sh run picker-keys.ahk tiles regedit notepad                  one part; parts:
;
;   tiles    P6 + P7: each of the 13 layout tiles: hover it, read the thumbnail's solid block off the screen,
;            click it; the target's DWM frame must be exactly the cell the block depicts; click-to-frame time
;   grids    P6 + P8: each grid tile, then each of its cells and extra tiles (15 picks); grid screen on
;            screen time; Back by button and by Backspace; a double-click on each grid tile snaps nothing
;   keys     P9: the keyboard sequences of the design (arrows, rows, Home/End, Tab wrap, Enter, Space,
;            Backspace, Esc) and every one of the 28 layouts chosen by keyboard alone
;   close    P10: hotkey twice, click on another window, Esc, Alt+F4, click on empty panel area, right-click
;   hover    P22: hover and press colours with the real mouse; release off the tile snaps nothing; a panel
;            opening under a resting cursor highlights nothing
;   redirect P11 (part) / never itself: Ctrl+Win+Alt+Left with the panel open snaps the TARGET, not the panel;
;            releasing the modifiers in all 6 orders leaves the panel open and Notepad without key tips
;   refuse   P12: desktop, taskbar, Start, a window without a frame: no panel, a tooltip, a refuse line
;   states   P13: only the target moves; a maximized, a minimized-then-restored and a Win+Left-arranged target
;   focus    P27 (picker fix round 1): the closed panel never ends up with the keyboard focus. Start opened
;            with the panel open (Win), then closed (Esc): the target is active again, as in the control run
;            without the panel; every test window minimized after an Esc close and after an "away" close:
;            the panel is not the active window
;   timing   P17: 30 openings, picker key to the complete first screen on screen
;   held     section 11 check D: Space held under Ctrl+Win+Alt (20 key-down repeats 30 ms apart, one key-up):
;            how many opens and closes the log shows. Reported, not judged (synthetic keys may not count as
;            physical for the guard); not part of `all`.
;   pixels   P15: the first screen opened by the hotkey, pixel for pixel against pickgeo's picture, and the
;            panel's DPI equal to the monitor's (run after a live scale change: no blur, no stretch)
;   keyboard keyboard-keys.ahk's picker chord, Shift+Alt+F24, pressed as a keyboard sends it: the first press
;            opens the complete panel on the target (the picker's log: "open" for it), the second closes it
;            ("close", why "hotkey") and the target has the focus again, nothing moved
;   hold     a picker key held past the auto-repeat delay opens the picker once and it stays open, for
;            Ctrl+Win+Alt+Space and for keyboard-keys.ahk's Shift+Alt+F24; after the release the next press
;            closes it. The control: the same F24 repeats without the key marked physically down open and
;            close the panel again and again (what the picker did before the fix), so the test can see it.
;            How the hold is made: see HoldKey below.
;
; One JSON line per check; a summary with the worst click-to-frame time. Exit code 1 on any failure.
#Include lib\winprobe.ahk
#Include lib\pickgeo.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
CoordMode("Mouse", "Screen")
SetMouseDelay(-1)
SetDefaultMouseSpeed(0)

PICKLOG := "C:\ahk-gordon\out\picker.jsonl"
FAILS := 0, PICK_MS := [], OPEN_MS := [], GRID_MS := [], KEY_MS := []
parts := A_Args.Length ? StrSplit(A_Args[1], ",") : ["all"]
kinds := []
loop A_Args.Length - 1
    kinds.Push(A_Args[A_Index + 1])
if !kinds.Length
    kinds := ["regedit"]
if parts[1] = "all"
    parts := ["pixels", "tiles", "grids", "keys", "close", "hover", "redirect", "refuse", "states", "focus", "timing", "keyboard", "hold"]

DetectHiddenWindows(true)
MAIN := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey")
MAIN_PID := MAIN ? WinGetPID(MAIN) : 0
PANEL := 0
for h in WinGetList("Snap picker ahk_class AutoHotkeyGUI")
    if WinGetPID(h) = MAIN_PID
        PANEL := h
DetectHiddenWindows(false)
if !MAIN || !PANEL {
    Say('{"error":"main.ahk with the picker is not running: test/vm.sh main"}')
    ExitApp(1)
}
THEME := "light"
try THEME := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme") = 0 ? "dark" : "light"
PAL := PG_PALETTE[THEME]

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

for part in parts {
    switch part {
        case "tiles":    for k in kinds
                             PartTiles(k)
        case "grids":    PartGrids(kinds[1])
        case "keys":     PartKeys(kinds[1])
        case "close":    PartClose(kinds[1])
        case "hover":    PartHover(kinds[1])
        case "redirect": PartRedirect()
        case "refuse":   PartRefuse()
        case "states":   PartStates()
        case "timing":   PartTiming(kinds[1])
        case "pixels":   PartPixels(kinds[1])
        case "held":     PartHeld(kinds[1])
        case "focus":    PartFocus(kinds[1])
        case "keyboard": PartKeyboard(kinds[1])
        case "hold":     PartHold(kinds[1])
        default:        Check("unknown part " part, false)
    }
}
Stats(name, list) => list.Length ? {what: name, n: list.Length, medianMs: Median(list), worstMs: Round(Max(list*), 1)} : {what: name, n: 0}
Out(Stats("click or key to frame on cell (pick)", PICK_MS))
Out(Stats("keyboard Enter/Space to frame on cell", KEY_MS))
Out(Stats("picker key to complete first screen on screen", OPEN_MS))
Out(Stats("grid tile click to complete grid screen on screen", GRID_MS))
Out({summary: "picker-keys", parts: parts.Length, fails: FAILS, pass: FAILS = 0})
ExitApp(FAILS ? 1 : 0)

; ================================================================ helpers

Target(kind) {
    for e in ReadRegistry([kind])
        return e.hwnd
    RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open ' kind ' > C:\ahk-gordon\run\apps-open.log 2>&1"', , "Hide")
    for e in ReadRegistry([kind])
        return e.hwnd
    return 0
}

MonDpi(hwnd) {
    DllCall("shcore\GetDpiForMonitor", "ptr", WorkAreaOf(hwnd).hmon, "int", 0, "uint*", &dx := 0, "uint*", &dy := 0)
    return dx
}

; a floating target at a fixed place, active, cursor parked in the work area's top-right corner
Floating(hwnd, x := 170, y := 90, w := 720, h := 520) {
    EnsureRestored(hwnd)
    wa := WorkAreaOf(hwnd).wa
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", wa.l + x, "int", wa.t + y, "int", w, "int", h, "uint", 0x0014)
    Park()
    WinActivate(hwnd)
    WinWaitActive(hwnd, , 2)
    Sleep(250)
}

Park() {
    wa := WorkAreaOf(0).wa
    MouseMove(wa.r - 3, wa.t + 3, 0)
}

; The picker key as a keyboard sends it: Ctrl, Win, Alt down one by one, Space, and the modifiers released
; 90 ms later (a timer), by which time the panel has the focus. (A chord sent in one burst releases Alt into the target
; before the panel can take the focus: a lone Alt tap, Notepad's key tips; docs/design.md section 9.)
; Returns the QueryPerformanceCounter time of the Space press.
PressHotkey() {
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    t := QPC()
    SendEvent("{Space down}{Space up}")
    SendLevel(0)
    SetTimer(ReleaseModifiers, -90)          ; while the caller already polls the screen
    return t
}
ReleaseModifiers() {
    SendLevel(1)
    SendEvent("{Alt up}"), Sleep(10), SendEvent("{LWin up}"), Sleep(10), SendEvent("{Ctrl up}")
    SendLevel(0)
}

; the panel is on the screen: shown and not parked off the screen (closed, it is hidden or parked at -32000)
Visible(h) => DllCall("IsWindowVisible", "ptr", h) && RectOf(h).l > -20000

; log lines written since the last call (the picker's own log, SNAP_PICKER_LOG)
NewLog() {
    static seen := 0
    out := []
    if !FileExist(PICKLOG)
        return out
    text := ""
    loop 20 {                                    ; main.ahk may be appending to it right now
        try {
            text := FileRead(PICKLOG, "UTF-8")
            break
        }
        Sleep(10)
    }
    lines := StrSplit(RTrim(text, "`n"), "`n", "`r")
    if lines.Length < seen
        seen := 0
    loop lines.Length - seen
        out.Push(lines[seen + A_Index])
    seen := lines.Length
    return out
}
LastCur() {
    static cur := ""
    for line in NewLog()
        if RegExMatch(line, '"ev":"cur","by":"(\w+)","id":"([^"]*)"', &m)
            cur := m[2] " " m[1]
        else if RegExMatch(line, '"ev":"(open|close)"')
            cur := ""
    return cur
}
LogHas(re) {
    for line in NewLog()
        if RegExMatch(line, re)
            return line
    return ""
}

; geometry and the panel's expected place for a target
Geo(hwnd) {
    wa := WorkAreaOf(hwnd).wa, g := PG_Geometry(MonDpi(hwnd)), p := PG_PanelPos(g, wa)
    return {g: g, x: p.x, y: p.y, wa: wa}
}
Scr(G, rc) => PG_Translate(rc, G.x, G.y)
Mid(rc) => {x: (rc.l + rc.r) // 2, y: (rc.t + rc.b) // 2}

; the complete first screen on the screen: panelBg near the four inner corners, tile 1's zone, the last grid tile's zoneSoft
FirstOnScreen(G, cur := "") {
    gg := G.g, d := PG_S(10, gg.dpi)
    grab := ScreenGrab(G.x, G.y, gg.w, gg.h)
    t1 := gg.tiles[1], gl := gg.gridTiles[gg.gridTiles.Length]
    probes := [[G.x + d, G.y + d, "panelBg"], [G.x + gg.w - d, G.y + d, "panelBg"], [G.x + d, G.y + gg.h - d, "panelBg"]
        , [G.x + gg.w - d, G.y + gg.h - d, "panelBg"], [G.x + t1.fill.l + 2, G.y + t1.fill.t + 2, cur = t1.id ? "accent" : "zone"]
        , [G.x + gl.I.l + 2, G.y + gl.I.t + 2, cur = gl.id ? "accentSoft" : "zoneSoft"]]
    for p in probes
        if Px(grab, p[1], p[2]) != PAL[p[3]]
            return false
    return true
}

; the complete grid screen: the large grid's outline, its first and last cell, Back's place
GridOnScreen(G, gid) {
    gg := G.g, sc := gg.grids[gid]
    grab := ScreenGrab(G.x, G.y, gg.w, gg.h)
    b := Scr(G, sc.box), c1 := Scr(G, sc.cells[1].vis), cn := Scr(G, sc.cells[sc.cells.Length].vis)
    if Px(grab, b.l, (b.t + b.b) // 2) != PAL["thumbBorder"] || Px(grab, b.r - 1, (b.t + b.b) // 2) != PAL["thumbBorder"]
        return false
    for p in [[c1.l + 1, c1.t + 1], [cn.r - 2, cn.b - 2]] {
        v := Px(grab, p[1], p[2])
        if v != PAL["zoneSoft"] && v != PAL["accent"] && v != PAL["focus"]
            return false
    }
    return true
}

WaitUntil(fn, t0, timeout := 1000) {
    loop {
        if fn()
            return Round(QPC() - t0, 1)
        if QPC() - t0 > timeout
            return -1
    }
}

; the cell of a layout on a work area, with this script's own arithmetic
CellOf(wa, lay) {
    xl := wa.l + Floor((lay.col - 1) * wa.w / lay.cols), xr := wa.l + Floor((lay.col - 1 + lay.cs) * wa.w / lay.cols)
    yt := wa.t + Floor((lay.row - 1) * wa.h / lay.rows), yb := wa.t + Floor((lay.row - 1 + lay.rs) * wa.h / lay.rows)
    return MkRect(xl, yt, xr - xl, yb - yt)
}

; poll the DWM frame from t0 until it sits on `want` and stays (800 ms window). {hitMs, final, exact}
WaitFrame(hwnd, want, t0, maxMs := 800) {
    hit := -1, last := RectStr(FrameOf(hwnd)), lastChange := -1
    loop {
        ms := QPC() - t0
        f := FrameOf(hwnd)
        if RectStr(f) != last
            last := RectStr(f), lastChange := ms
        if RectEq(f, want) {
            if hit < 0
                hit := ms
        } else
            hit := -1
        if ms > maxMs
            break
    }
    fin := FrameOf(hwnd)
    return {hitMs: hit < 0 ? -1 : Round(hit, 1), final: fin, exact: RectEq(fin, want), lastChangeMs: Round(lastChange, 1)}
}

; the anchor rule of docs/design.md section 5, written out again (as snap-keys.ahk does)
Anchored(f, c, wa) {
    if !f || (f.w = c.w && f.h = c.h)
        return false
    ax := (c.r = wa.r && c.l != wa.l) ? c.r - f.w : c.l
    ay := (c.b = wa.b && c.t != wa.t) ? c.b - f.h : c.t
    ax := Max(Min(ax, wa.r - f.w), wa.l), ay := Max(Min(ay, wa.b - f.h), wa.t)
    inside := f.l >= wa.l && f.t >= wa.t && (f.w > wa.w || f.r <= wa.r) && (f.h > wa.h || f.b <= wa.b)
    return f.l = ax && f.t = ay && inside
}

; P6: the solid block of a thumbnail (accent while hovered), as fractions of the interior, against the frame
; as fractions of the work area: at most `tol` interior pixels apart on every side
Depicts(block, I, frame, wa, tol) {
    worst := 0
    for side in [["l", "l", "w"], ["t", "t", "h"], ["r", "l", "w"], ["b", "t", "h"]] {
        s := side[1], o := side[2], dim := side[3]
        a := block.%s% - I.%o%
        b := (frame.%s% - wa.%o%) / wa.%dim% * I.%dim%
        worst := Max(worst, Abs(a - b))
    }
    return {ok: worst <= tol, worst: Round(worst, 2)}
}

FramesOf(list) {
    m := Map()
    for h in list
        m[h] := RectStr(FrameOf(h))
    return m
}
Moved(before) {
    s := ""
    for h, fr in before
        if RectStr(FrameOf(h)) != fr
            s .= " " Format("0x{:X}", h)
    return s
}

; one pick by mouse: hover the item, check the thumbnail block, click, time the frame
PickByMouse(hwnd, G, screen, it, lay, label, tag) {
    global PICK_MS
    gg := G.g
    rc := Scr(G, it.rect), c := Mid(rc)
    MouseMove(c.x, c.y, 0)
    ; the block the thumbnail (or the large cell) shows while hovered, read until it is there (at most
    ; 800 ms: at 150% under load one hover reached the screen only after the test's earlier fixed 120 ms)
    isCell := InStr(it.id, "cell:") = 1
    area := isCell ? Scr(G, gg.grids[screen].J) : Scr(G, it.I)
    wantBlock := isCell ? Scr(G, it.vis) : Scr(G, it.fill)
    th0 := QPC(), cur := ""
    loop {
        Sleep(40)
        cur := LastCur()
        grab := ScreenGrab(area.l, area.t, area.w, area.h)
        block := PG_BBox(grab, area, PAL["accent"])
        if (RectEq(block, wantBlock) && InStr(cur, it.id " mouse") = 1) || QPC() - th0 > 800
            break
    }
    hoverMs := Round(QPC() - th0, 1)
    wa := WorkAreaOf(hwnd).wa, want := CellOf(wa, lay)
    t0 := QPC()
    Click()
    r := WaitFrame(hwnd, want, t0)
    gone := !Visible(PANEL), fg := WinExist("A") = hwnd
    dep := IsObject(block) ? Depicts(block, area, r.final, wa, 1.5 + (isCell ? gg.line : 0)) : {ok: false, worst: "no block"}
    logMs := ""
    line := LogHas('"ev":"pick"')
    if RegExMatch(line, '"ms":([\d.]+)', &m)
        logMs := m[1]
    ; a window held back by its own minimum size (Notepad is at least 322 px wide) is anchored in the cell
    ; (docs/design.md section 5): accepted when the library said size-limit and the anchor rule holds
    status := RegExMatch(line, '"status":"([^"]*)"', &sm) ? sm[1] : ""
    isAnch := !r.exact && status = "size-limit" && Anchored(r.final, want, wa)
    if isAnch
        r.hitMs := r.lastChangeMs                   ; the time it reached its final frame
    ok := (r.exact || isAnch) && r.hitMs >= 0 && r.hitMs < 400 && gone && fg && dep.ok && RectEq(block, wantBlock) && InStr(cur, it.id " mouse") = 1
    if r.hitMs >= 0
        PICK_MS.Push(r.hitMs)
    Check(tag " " label, ok, {item: it.id, status: status, cell: RectStr(want), frame: RectStr(r.final), err: InsStr(RectErr(r.final, want))
        , clickToFrameMs: r.hitMs, pickLogMs: logMs, panelGone: gone, targetForeground: fg, hoverSeenMs: hoverMs, thumbBlock: RectStr(block)
        , thumbBlockExpected: RectStr(wantBlock), depictsWorstPx: dep.worst, hovered: cur})
    return ok
}

OpenPanel(hwnd, G) {
    global OPEN_MS
    NewLog()
    t0 := PressHotkey()
    ms := WaitUntil(() => Visible(PANEL) && FirstOnScreen(G), t0, 1500)
    while QPC() - t0 < 150                       ; the modifiers are up again before the test goes on
        Sleep(10)
    r := RectOf(PANEL)
    okPos := r && r.l = G.x && r.t = G.y && r.w = G.g.w && r.h = G.g.h
    if ms >= 0
        OPEN_MS.Push(ms)
    if ms < 0 || !okPos
        Check("open the panel", false, {ms: ms, panel: RectStr(r), want: G.x "," G.y " " G.g.w "x" G.g.h})
    return ms >= 0 && okPos
}

CloseIfOpen() {
    if Visible(PANEL) {
        SendEvent("{Esc}")
        Sleep(150)
    }
}

; ================================================================ parts

PartTiles(kind) {
    hwnd := Target(kind)
    if !Check("target " kind, hwnd)
        return
    for t in G0(hwnd).g.tiles {
        Floating(hwnd)
        G := Geo(hwnd)
        if !OpenPanel(hwnd, G)
            continue
        name := SubStr(t.id, 8)
        PickByMouse(hwnd, G, "first", t, PG_LAYOUTS[name], name, "P7 one click " kind)
    }
}
G0(hwnd) => Geo(hwnd)

PartGrids(kind) {
    global GRID_MS
    hwnd := Target(kind)
    if !Check("target " kind, hwnd)
        return
    for gi, gt in G0(hwnd).g.gridTiles {
        gid := gt.id
        sc0 := G0(hwnd).g.grids[gid]
        items := []
        for c in sc0.cells
            items.Push(c)
        for x in sc0.extras
            items.Push(x)
        for it in items {
            Floating(hwnd)
            G := Geo(hwnd)
            if !OpenPanel(hwnd, G)
                continue
            before := RectStr(FrameOf(hwnd))
            c := Mid(Scr(G, gt.rect))
            MouseMove(c.x, c.y, 0)
            Sleep(80)
            t0 := QPC()
            Click()
            ms := WaitUntil(() => GridOnScreen(G, gid), t0, 1500)
            if ms >= 0
                GRID_MS.Push(ms)
            Sleep(30)
            Check("P8 grid screen " gid, ms >= 0 && ms < 100 && RectStr(FrameOf(hwnd)) = before && Visible(PANEL)
                , {gridOnScreenMs: ms, targetUnmoved: RectStr(FrameOf(hwnd)) = before})
            sc := G.g.grids[gid]
            if InStr(it.id, "cell:") = 1 {
                lay := it.lay, label := it.label
                for x in sc.cells
                    if x.id = it.id
                        it := x
            } else {
                lay := PG_LAYOUTS[SubStr(it.id, 8)], label := lay.label
                for x in sc.extras
                    if x.id = it.id
                        it := x
            }
            PickByMouse(hwnd, G, gid, it, lay, label, "P8 two clicks " gid)
        }
        ; Back by button, Back by Backspace
        for how in ["button", "backspace"] {
            Floating(hwnd)
            G := Geo(hwnd)
            if !OpenPanel(hwnd, G)
                continue
            before := RectStr(FrameOf(hwnd))
            c := Mid(Scr(G, gt.rect))
            MouseMove(c.x, c.y, 0), Sleep(60), Click()
            WaitUntil(() => GridOnScreen(G, gid), QPC(), 1000)
            Sleep(DllCall("GetDoubleClickTime", "uint") + 50)
            NewLog()
            if how = "button" {
                b := Mid(Scr(G, G.g.grids[gid].back))
                MouseMove(b.x, b.y, 0), Sleep(60)
                t0 := QPC()
                Click()
            } else {
                t0 := QPC()
                SendEvent("{Backspace}")
            }
            curAfter := how = "backspace" ? gid : ""           ; (a for-loop variable cannot be captured by a closure)
            ms := WaitUntil(() => FirstOnScreen(G, curAfter), t0, 1000)
            Sleep(60)
            cur := LastCur()
            ok := ms >= 0 && Visible(PANEL) && RectStr(FrameOf(hwnd)) = before && (how = "button" || cur = gid " keys")
            Check("P8 back by " how " " gid, ok, {firstOnScreenMs: ms, current: cur, targetUnmoved: RectStr(FrameOf(hwnd)) = before})
            CloseIfOpen()
        }
        ; a double-click on the grid tile opens the grid and snaps nothing
        Floating(hwnd)
        G := Geo(hwnd)
        if OpenPanel(hwnd, G) {
            before := RectStr(FrameOf(hwnd))
            c := Mid(Scr(G, gt.rect))
            MouseMove(c.x, c.y, 0), Sleep(60)
            Click(c.x, c.y, 2)
            Sleep(500)
            ok := Visible(PANEL) && GridOnScreen(G, gid) && RectStr(FrameOf(hwnd)) = before
            Check("P8 double-click " gid " opens the grid, snaps nothing", ok, {open: Visible(PANEL), frame: RectStr(FrameOf(hwnd)), before: before})
            CloseIfOpen()
        }
    }
}

PartKeys(kind) {
    global KEY_MS
    hwnd := Target(kind)
    if !Check("target " kind, hwnd)
        return
    Key(k, wantCur, label) {
        local cur
        SendEvent(k)
        Sleep(70)
        cur := LastCur()
        return Check("P9 " label, cur = wantCur, {key: k, current: cur, want: wantCur})
    }
    ; the focus ring on an item: its outer S(RING) ring in `focus`
    RingOn(G, rc) {
        local sr := Scr(G, rc), gb := ScreenGrab(sr.l, sr.t, sr.w, sr.h)
        return Px(gb, sr.l, (sr.t + sr.b) // 2) = PAL["focus"] && Px(gb, sr.r - 1, (sr.t + sr.b) // 2) = PAL["focus"]
    }
    ; (a) .. (c)
    Floating(hwnd), G := Geo(hwnd)
    if OpenPanel(hwnd, G) {
        LastCur()
        Key("{Right}", "layout:LeftHalf keys", "(a) Right with nothing current: LeftHalf")
        Check("P9 (a) focus ring on LeftHalf", RingOn(G, G.g.tiles[1].rect))
        Key("{Right 4}", "layout:Full keys", "(b) Right x4: Full")
        SendEvent("{Right}"), Sleep(70)
        Check("P9 (b) Right at the row end: still Full", LastCur() = "layout:Full keys" && RingOn(G, G.g.tiles[5].rect))
        Key("{Down}", "layout:RightTwoThirds keys", "(c) Down: RightTwoThirds")
        Key("{Down}", "layout:RightFourth keys", "(c) Down onto the shorter row: RightFourth")
        Key("{Down}", "grid:Row thirds keys", "(c) Down: Row thirds")
        Check("P9 (c) focus ring on the Row thirds tile", RingOn(G, G.g.gridTiles[3].rect))
        ; (g) Tab from the last item wraps to the first
        Key("{End}", "grid:Row thirds keys", "(g) End: the last item")
        Key("{Tab}", "layout:LeftHalf keys", "(g) Tab from the last item wraps to the first")
        Key("+{Tab}", "grid:Row thirds keys", "(g) Shift+Tab wraps back")
        ; (f) Backspace on the first screen does nothing; from a grid it comes back with that grid tile current
        Key("{Home}{Down 3}", "grid:Quarters keys", "(d) Home, Down x3: Quarters")
        Key("{Enter}", "cell:1,1 keys", "(d) Enter opens Quarters with cell 1,1 current")
        Check("P9 (d) focus ring on cell 1,1", RingOn(G, G.g.grids["grid:Quarters"].cells[1].vis))
        Key("{Backspace}", "grid:Quarters keys", "(f) Backspace: first screen, Quarters current")
        Key("{Enter}", "cell:1,1 keys", "(d) Enter again")
        Key("{Right}", "cell:2,1 keys", "(d) Right")
        Key("{Down}", "cell:2,2 keys", "(d) Down")
        t0 := QPC(), want := CellOf(G.wa, PG_LAYOUTS["BottomRightQuarter"])
        SendEvent("{Enter}")
        r := WaitFrame(hwnd, want, t0)
        if r.hitMs >= 0
            KEY_MS.Push(r.hitMs)
        Check("P9 (d) Enter snaps to the bottom-right quarter", r.exact && r.hitMs >= 0 && r.hitMs < 400 && !Visible(PANEL)
            , {frame: RectStr(r.final), cell: RectStr(want), keyToFrameMs: r.hitMs})
    }
    ; (e) Row thirds: Down x3 reaches the first extra tile
    Floating(hwnd), G := Geo(hwnd)
    if OpenPanel(hwnd, G) {
        LastCur()
        Key("{End}", "grid:Row thirds keys", "(e) End: Row thirds")
        Key("{Enter}", "cell:1,1 keys", "(e) Enter: Row thirds grid, cell 1,1")
        Key("{Down 3}", "layout:TopTwoThirds keys", "(e) Down x3: extra tile 1")
        Key("{Right}", "layout:BottomTwoThirds keys", "(e) Right: extra tile 2")
        Key("{Up}", "cell:1,3 keys", "(e) Up from extra 2: the last grid row")
        Key("{Down}{Right}", "layout:BottomTwoThirds keys", "(e) back to extra 2")
        t0 := QPC(), want := CellOf(G.wa, PG_LAYOUTS["BottomTwoThirds"])
        SendEvent("{Enter}")
        r := WaitFrame(hwnd, want, t0)
        if r.hitMs >= 0
            KEY_MS.Push(r.hitMs)
        Check("P9 (e) Enter snaps to the bottom two-thirds", r.exact && r.hitMs >= 0 && r.hitMs < 400, {frame: RectStr(r.final), keyToFrameMs: r.hitMs})
    }
    ; (h) Space activates like Enter
    Floating(hwnd), G := Geo(hwnd)
    if OpenPanel(hwnd, G) {
        LastCur()
        Key("{Home}", "layout:LeftHalf keys", "(h) Home: LeftHalf")
        t0 := QPC(), want := CellOf(G.wa, PG_LAYOUTS["LeftHalf"])
        SendEvent("{Space}")
        r := WaitFrame(hwnd, want, t0)
        if r.hitMs >= 0
            KEY_MS.Push(r.hitMs)
        Check("P9 (h) Space snaps like Enter", r.exact && r.hitMs >= 0 && r.hitMs < 400, {frame: RectStr(r.final), keyToFrameMs: r.hitMs})
    }
    ; (i) Esc
    Floating(hwnd), G := Geo(hwnd)
    if OpenPanel(hwnd, G) {
        before := RectStr(FrameOf(hwnd))
        SendEvent("{Right}{Esc}")
        Sleep(200)
        Check("P9 (i) Esc closes, target foreground and unmoved", !Visible(PANEL) && WinExist("A") = hwnd && RectStr(FrameOf(hwnd)) = before)
    }
    ; every layout by keyboard alone: Home, Tab to it, Enter (grids: then Tab to the cell, Enter)
    G := Geo(hwnd), gg := G.g
    order := []
    for t in gg.tiles
        order.Push(t.id)
    for t in gg.gridTiles
        order.Push(t.id)
    for name, lay in PG_LAYOUTS {
        Floating(hwnd), G := Geo(hwnd)
        if !OpenPanel(hwnd, G)
            continue
        seq := "{Home}", path := ""
        idx := 0
        for i, id in order
            if id = "layout:" name
                idx := i
        if idx {
            seq .= idx > 1 ? "{Tab " (idx - 1) "}" : ""
            path := "layout:" name
        } else {
            for gi, gr in PG_GRIDS {
                k := 0, sc := gg.grids[gr.id]
                list := []
                for c in sc.cells
                    list.Push(c.id = "cell:" lay.col "," lay.row && lay.cs = 1 && lay.rs = 1 && lay.cols = gr.cols && lay.rows = gr.rows ? name : "")
                for x in sc.extras
                    list.Push(x.id = "layout:" name ? name : "")
                for j2, v in list
                    if v = name
                        k := j2
                if k {
                    gpos := 0
                    for i, id in order
                        if id = gr.id
                            gpos := i
                    seq .= "{Tab " (gpos - 1) "}{Enter}" (k > 1 ? "{Tab " (k - 1) "}" : "")
                    path := gr.id " > " (k <= sc.cells.Length ? sc.cells[k].id : "layout:" name)
                    break
                }
            }
        }
        SendEvent(seq)
        Sleep(80)
        cur := LastCur()
        want := CellOf(G.wa, lay)
        t0 := QPC()
        SendEvent("{Enter}")
        r := WaitFrame(hwnd, want, t0)
        if r.hitMs >= 0
            KEY_MS.Push(r.hitMs)
        Check("P9 keyboard pick " name, r.exact && r.hitMs >= 0 && r.hitMs < 400 && !Visible(PANEL) && WinExist("A") = hwnd
            , {keys: seq "{Enter}", path: path, current: cur, frame: RectStr(r.final), cell: RectStr(want), keyToFrameMs: r.hitMs})
    }
}

PartClose(kind) {
    hwnd := Target(kind), other := Target("gui-resize")          ; a plain coloured window: a click on it does nothing else
    if !Check("targets " kind " gui-resize", hwnd && other)
        return
    wa := WorkAreaOf(hwnd).wa
    EnsureRestored(other)
    DllCall("SetWindowPos", "ptr", other, "ptr", 0, "int", wa.l + 4, "int", wa.b - 304, "int", 300, "int", 300, "uint", 0x0014)
    all := [hwnd, other]
    ; hotkey twice
    Floating(hwnd), G := Geo(hwnd), before := FramesOf(all)
    if OpenPanel(hwnd, G) {
        Sleep(100)
        PressHotkey()
        Sleep(300)
        Check("P10 hotkey twice closes", !Visible(PANEL) && WinExist("A") = hwnd && Moved(before) = "" && LogHas('"why":"hotkey"') != ""
            , {open: Visible(PANEL), foreground: WinExist("A") = hwnd, moved: Moved(before)})
    }
    ; click on another window
    Floating(hwnd), G := Geo(hwnd), before := FramesOf(all)
    ToTop(other)
    if OpenPanel(hwnd, G) {
        t0 := QPC()
        Click(wa.l + 60, wa.b - 60)
        ms := WaitUntil(() => !Visible(PANEL), t0, 1000)
        Sleep(200)
        fg := WinExist("A")
        Check("P10 click on another window closes", ms >= 0 && ms < 100 && fg = other && Moved(before) = ""
            , {hiddenAfterMs: ms, foregroundIsClicked: fg = other, foreground: SafeGet(() => WinGetClass("ahk_id " fg)) " " SafeGet(() => WinGetTitle("ahk_id " fg))
            , explorer: RectStr(FrameOf(other)), clickAt: (wa.l + 60) "," (wa.b - 60), moved: Moved(before)})
    }
    ; Esc, Alt+F4
    for k in ["{Esc}", "!{F4}"] {
        Floating(hwnd), G := Geo(hwnd), before := FramesOf(all)
        if OpenPanel(hwnd, G) {
            SendEvent(k)
            Sleep(250)
            Check("P10 " k " closes", !Visible(PANEL) && WinExist("A") = hwnd && Moved(before) = "" && WinExist("ahk_id " hwnd)
                , {open: Visible(PANEL), foreground: WinExist("A") = hwnd, moved: Moved(before), targetExists: WinExist("ahk_id " hwnd) != 0})
        }
    }
    ; a click on empty panel area; a right-click on a tile; the wheel
    Floating(hwnd), G := Geo(hwnd), before := FramesOf(all)
    if OpenPanel(hwnd, G) {
        t1 := Scr(G, G.g.tiles[1].rect)
        Click(t1.r + G.g.tg // 2, (t1.t + t1.b) // 2)                 ; between tile 1 and tile 2
        Sleep(200)
        okEmpty := Visible(PANEL) && Moved(before) = ""
        c := Mid(Scr(G, G.g.tiles[3].rect))
        Click(c.x, c.y, "Right")
        Sleep(200)
        okRight := Visible(PANEL) && Moved(before) = ""
        MouseMove(c.x, c.y), Click("WheelDown"), Sleep(150)
        okWheel := Visible(PANEL) && Moved(before) = ""
        Check("P10 empty click, right-click, wheel: still open, nothing moved", okEmpty && okRight && okWheel
            , {afterEmptyClick: okEmpty, afterRightClick: okRight, afterWheel: okWheel, moved: Moved(before)})
        CloseIfOpen()
    }
}

PartHover(kind) {
    hwnd := Target(kind)
    Floating(hwnd), G := Geo(hwnd), gg := G.g
    if !OpenPanel(hwnd, G)
        return
    t7 := gg.tiles[7], rc := Scr(G, t7.rect), c := Mid(rc), fill := Scr(G, t7.fill)
    Look(name) {
        grab := ScreenGrab(rc.l, rc.t, rc.w, rc.h)
        return {bg: Px(grab, rc.l + 1, rc.t + 1), fill: Px(grab, (fill.l + fill.r) // 2, (fill.t + fill.b) // 2)}
    }
    MouseMove(c.x, c.y, 0), Sleep(100)
    a := Look("hover")
    Click("Down"), Sleep(100)
    b := Look("pressed")
    off := Scr(G, gg.header)
    MouseMove(off.r - 5, off.t + 3, 0), Sleep(100)
    d := Look("off")
    before := RectStr(FrameOf(hwnd))
    Click("Up"), Sleep(200)
    Check("P22 hover: tileHover behind tile 7, accent block", a.bg = PAL["tileHover"] && a.fill = PAL["accent"], {bg: Format("{:06X}", a.bg), fill: Format("{:06X}", a.fill)})
    Check("P22 pressed: tilePressed behind tile 7", b.bg = PAL["tilePressed"] && b.fill = PAL["accent"], {bg: Format("{:06X}", b.bg)})
    Check("P22 moved off while pressed: idle", d.bg = PAL["panelBg"] && d.fill = PAL["zone"], {bg: Format("{:06X}", d.bg), fill: Format("{:06X}", d.fill)})
    Check("P22 release off the tile snaps nothing, panel open", Visible(PANEL) && RectStr(FrameOf(hwnd)) = before)
    CloseIfOpen()
    ; a panel opening under a resting cursor highlights nothing until the cursor moves
    Floating(hwnd), G := Geo(hwnd)
    MouseMove(c.x, c.y, 0), Sleep(100)
    NewLog()
    PressHotkey()
    WaitUntil(() => Visible(PANEL) && FirstOnScreen(G), QPC(), 1500)
    Sleep(150)
    e := Look("resting")
    MouseMove(c.x + 2, c.y + 1, 0), Sleep(120)
    f := Look("moved")
    Check("P22 resting cursor: no hover until it moves", e.bg = PAL["panelBg"] && e.fill = PAL["zone"] && f.bg = PAL["tileHover"] && f.fill = PAL["accent"]
        , {resting: Format("{:06X}", e.bg), afterMove: Format("{:06X}", f.bg)})
    CloseIfOpen()
}

; separate key events, like a keyboard (keytip.ahk)
Chord(key, order) {
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(60), SendEvent("{LWin down}"), Sleep(60), SendEvent("{Alt down}"), Sleep(80)
    SendEvent("{" key " down}"), Sleep(50), SendEvent("{" key " up}"), Sleep(80)
    for ch in StrSplit(order) {
        SendEvent(ch = "c" ? "{Ctrl up}" : ch = "w" ? "{LWin up}" : "{Alt up}")
        Sleep(50)
    }
    SendLevel(0)
}

Band(hwnd) {
    fr := FrameOf(hwnd), s := DllCall("GetDpiForWindow", "ptr", hwnd, "uint") / 96
    return ScreenGrab(fr.l, fr.t + Round(40 * s), fr.w, Round(65 * s))
}
Diff(a, b) {
    if a.w != b.w || a.h != b.h
        return a.w * a.h
    n := 0, off := 0
    loop a.w * a.h {
        if (NumGet(a.buf, off, "uint") & 0xFFFFFF) != (NumGet(b.buf, off, "uint") & 0xFFFFFF)
            n++
        off += 4
    }
    return n
}

; Notepad's key tips (access-key badges) in its toolbar band: grab the band, press Esc in Notepad (which
; clears badges and otherwise does nothing), grab again. Changed pixels > 50 = badges were showing.
KeyTips(hwnd) {
    WinActivate(hwnd)
    b1 := Band(hwnd)
    SendEvent("{Esc}")
    Sleep(500)
    return Diff(b1, Band(hwnd))
}

PartRedirect() {
    hwnd := Target("notepad")
    if !Check("target notepad", hwnd)
        return
    wa := WorkAreaOf(hwnd).wa
    for order in ["awc", "acw", "wac", "wca", "cwa", "caw"] {
        ; open with separate key events, release in this order: still open, nothing else came up
        Floating(hwnd), G := Geo(hwnd)
        NewLog()
        Chord("Space", order)
        Sleep(300)
        fg := WinExist("A")
        Check("P11 opened, modifiers released " order ": panel open and foreground", Visible(PANEL) && fg = PANEL
            , {foreground: SafeGet(() => WinGetClass("ahk_id " fg))})
        LastCur()
        SendEvent("{Right}"), Sleep(80)
        Check("P11 then Right: LeftHalf current", LastCur() = "layout:LeftHalf keys")
        SendEvent("{Esc}"), Sleep(600)
        closed := !Visible(PANEL) && WinExist("A") = hwnd
        n := KeyTips(hwnd)
        Check("P11 Esc: closed, Notepad foreground, no key tips", closed && n <= 50, {changedPixels: n})
        ; a snap key while the panel is open snaps the target, never the panel. The panel is opened the way a
        ; keyboard does it (separate key events, Alt held until after the panel has the focus): a chord sent in
        ; one burst releases Alt into the target before the panel can take the focus, a lone Alt tap that
        ; shows Notepad's key tips by itself (the race of docs/design.md section 9, measured here too)
        Floating(hwnd), G := Geo(hwnd)
        NewLog()
        Chord("Space", order)
        if !Check("P11 open with separate key events (" order ")", WaitUntil(() => Visible(PANEL) && FirstOnScreen(G), QPC(), 1500) >= 0)
            continue
        Sleep(200)
        pr := RectStr(RectOf(PANEL))
        want := CellOf(wa, PG_LAYOUTS["LeftHalf"])
        t0 := QPC()
        Chord("Left", order)
        r := WaitFrame(hwnd, want, t0)
        prAfter := RectStr(RectOf(PANEL))
        redirect := LogHas('"why":"redirect"')
        Sleep(100)
        pa := RectOf(PANEL)
        prAfter := RectStr(pa)
        ; the panel was not snapped: it kept its size and is nowhere near the cell (it is hidden, maybe parked off screen)
        notSnapped := pa.w = G.g.w && pa.h = G.g.h && !RectEq(FrameOf(PANEL), want)
        Check("P11 Ctrl+Win+Alt+Left (" order ") with the panel open snaps the target", r.exact && !Visible(PANEL) && WinExist("A") = hwnd
            && notSnapped && redirect != "", {frame: RectStr(r.final), cell: RectStr(want), panelRect: pr, panelRectAfter: prAfter
            , frameMs: r.hitMs, logRedirect: redirect != ""})
        fr := FrameOf(hwnd)
        SaveScreenPng("C:\ahk-gordon\out\p11-" order "-before-esc.png", fr.l, fr.t, fr.w, 140)
        n := KeyTips(hwnd)
        SaveScreenPng("C:\ahk-gordon\out\p11-" order "-after-esc.png", fr.l, fr.t, fr.w, 140)
        Check("P11 no key tips after the redirected snap (" order ")", n <= 50, {changedPixels: n})
    }
}

PartRefuse() {
    bl := Target("gui-borderless")
    Floating(Target("regedit"))
    cases := [["desktop", () => WinActivate("ahk_class Progman"), "shell"]
        , ["taskbar", () => WinActivate("ahk_class Shell_TrayWnd"), "shell"]
        , ["start", () => (SendEvent("{LWin}"), Sleep(900)), "no-frame"]
        , ["gui-borderless", () => (WinActivate(bl), WinWaitActive(bl, , 2)), "no-frame"]]
    TopWindows() {
        m := Map()
        for h in WinGetList()
            if !(WinGetExStyle(h) & 0x80)                 ; not tool windows (tooltips, the panel)
                m[h] := SafeGet(() => WinGetClass(h)) " " SafeGet(() => WinGetTitle(h))
        return m
    }
    for c in cases {
        before := Map()
        for e in ReadRegistry()
            before[e.hwnd] := RectStr(FrameOf(e.hwnd))
        wins0 := TopWindows()
        c[2]()
        Sleep(300)
        fg := WinExist("A")
        NewLog()
        PressHotkey()
        Sleep(300)
        tip := "", tips := 0
        DetectHiddenWindows(false)
        for h in WinGetList("ahk_class tooltips_class32")
            if WinGetPID(h) = MAIN_PID {
                tips++
                tip := SafeGet(() => WinGetTitle(h)) || SafeGet(() => WinGetText(h))
            }
        line := LogHas('"ev":"refuse"')
        RegExMatch(line, '"reason":"([^"]*)"', &m)
        reason := IsObject(m) ? m[1] : ""
        wantTip := c[3] = "no-frame" ? "Snap picker: this window has no frame to snap" : "Snap picker: click a window first"
        ; the tooltip's text is not readable from another process; a visible tooltip of main.ahk is required,
        ; and its text is checked when it can be read
        Check("P12 no eligible window: " c[1], !Visible(PANEL) && reason = c[3] && tips >= 1 && (tip = "" || InStr(tip, wantTip)) && Moved(before) = ""
            , {foreground: SafeGet(() => WinGetClass("ahk_id " fg)), reason: reason, tooltips: tips, tooltipText: tip, wantText: wantTip, moved: Moved(before)})
        SaveScreenPng("C:\ahk-gordon\out\p12-" c[1] ".png")
        if c[1] = "start"
            SendEvent("{Esc}"), Sleep(400)
        appeared := ""
        for h, what in TopWindows()
            if !wins0.Has(h)
                appeared .= what "; "
        Check("P12 " c[1] ": no other window appeared", appeared = "", {appeared: appeared})
        Sleep(1600)            ; let the tooltip go
    }
}

PartStates() {
    A := Target("notepad"), B := Target("explorer"), C := Target("regedit")
    if !Check("targets notepad explorer regedit", A && B && C)
        return
    wa := WorkAreaOf(A).wa
    Floating(C, 600, 200, 600, 400), Floating(B, 40, 60, 600, 400)
    Floating(A)
    before := FramesOf([B, C])
    G := Geo(A)
    if OpenPanel(A, G)
        PickByMouse(A, G, "first", G.g.tiles[2], PG_LAYOUTS["RightHalf"], "RightHalf", "P13 the window you were in")
    Check("P13 only the target moved", Moved(before) = "", {moved: Moved(before)})
    ; maximized, minimized then restored, arranged by Win+Left
    for st in ["maximized", "restored", "arranged"] {
        Floating(A)
        switch st {
            case "maximized": WinMaximize(A)
            case "restored":  WinMinimize(A), Sleep(400), WinRestore(A)
            case "arranged":  SendEvent("#{Left}"), Sleep(700), SendEvent("{Esc}")
        }
        Sleep(500)
        WinActivate(A), WinWaitActive(A, , 2), Park(), Sleep(200)
        Out({state: st, zoomed: DllCall("IsZoomed", "ptr", A, "int"), arranged: IsArranged(A), frame: RectStr(FrameOf(A))})
        G := Geo(A)
        if OpenPanel(A, G)
            PickByMouse(A, G, "first", G.g.tiles[1], PG_LAYOUTS["LeftHalf"], "LeftHalf", "P13 from " st)
        Check("P13 from " st ": not zoomed, not arranged", !DllCall("IsZoomed", "ptr", A, "int") && !IsArranged(A))
    }
}

; P27: the closed panel must never be the active window (verifier, picker round 1: after Win then Esc, and
; with every window minimized, the parked panel had the keyboard focus and typing went nowhere)
PartFocus(kind) {
    hwnd := Target(kind)
    if !Check("focus target " kind, hwnd)
        return
    Fg() {
        h := DllCall("GetForegroundWindow", "ptr")
        return {h: h, desc: SafeGet(() => WinGetClass("ahk_id " h)) " | " SafeGet(() => WinGetTitle("ahk_id " h))}
    }
    StartAndBack() {
        SendEvent("{LWin}")
        Sleep(1000)
        a := Fg()
        SendEvent("{Esc}")
        Sleep(900)
        return a
    }
    MinimizeAll() {
        list := []
        DetectHiddenWindows(false)
        for e in ReadRegistry()
            if DllCall("IsWindowVisible", "ptr", e.hwnd) && !DllCall("IsIconic", "ptr", e.hwnd)
                list.Push(e.hwnd)
        for h in list
            DllCall("ShowWindow", "ptr", h, "int", 6)              ; SW_MINIMIZE: activates the next window
        Sleep(900)
        return list
    }
    RestoreAll(list) {
        for h in list
            DllCall("ShowWindow", "ptr", h, "int", 9)
        Sleep(400)
    }
    ; control: Start opened and closed without the picker
    Floating(hwnd)
    StartAndBack()
    ctl := Fg()
    Out({check: "P27 control: Win then Esc without the picker", foreground: ctl.desc, targetActive: ctl.h = hwnd})
    ; Win with the panel open (closes it: away), then Esc closes Start
    Floating(hwnd), G := Geo(hwnd), before := FramesOf([hwnd])
    if OpenPanel(hwnd, G) {
        SendEvent("{Right}"), Sleep(150)
        st := StartAndBack()
        f := Fg()
        Check("P27 Win then Esc with the panel open: the target is active, not the panel", f.h = hwnd && f.h != PANEL && !Visible(PANEL)
            , {withStart: st.desc, foreground: f.desc, control: ctl.desc, panelOpen: Visible(PANEL)})
        ; a key typed now reaches the target, not the panel: Enter must not snap anything
        SendEvent("{Home}"), Sleep(100)
        Check("P27 after Start: no stray snap", Moved(before) = "" && !Visible(PANEL), {moved: Moved(before)})
        SaveScreenPng("C:\ahk-gordon\out\p27-after-start.png")
    }
    ; every test window minimized, after a close by Esc and after a close by "away" (Start)
    for how in ["esc", "away"] {
        Floating(hwnd), G := Geo(hwnd)
        if !OpenPanel(hwnd, G)
            continue
        SendEvent("{Right}"), Sleep(150)
        if how = "esc"
            SendEvent("{Esc}"), Sleep(400)
        else
            StartAndBack()
        list := MinimizeAll()
        f := Fg()
        SaveScreenPng("C:\ahk-gordon\out\p27-allmin-" how ".png")
        Check("P27 all minimized after a close by " how ": the panel is not active", f.h != PANEL && !Visible(PANEL)
            , {foreground: f.desc, minimized: list.Length})
        ; the picker key now has no window to work on: no panel
        NewLog()
        PressHotkey(), Sleep(400)
        Check("P27 all minimized: the picker key opens nothing", !Visible(PANEL) && Fg().h != PANEL, {foreground: Fg().desc, refuse: LogHas('"ev":"refuse"') != ""})
        Sleep(1600)
        RestoreAll(list)
    }
    Floating(hwnd)
}

PartHeld(kind) {
    hwnd := Target(kind)
    Floating(hwnd)
    NewLog()
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    loop 20
        SendEvent("{Space down}"), Sleep(30)
    SendEvent("{Space up}"), Sleep(30)
    SendEvent("{Alt up}"), Sleep(10), SendEvent("{LWin up}"), Sleep(10), SendEvent("{Ctrl up}")
    SendLevel(0)
    Sleep(300)
    opens := 0, closes := 0
    for line in NewLog()
        if InStr(line, '"ev":"open"')
            opens++
        else if InStr(line, '"ev":"close"')
            closes++
    Out({checkD: "Space held 20 repeats under Ctrl+Win+Alt", opens: opens, closes: closes, openAtEnd: Visible(PANEL)})
    CloseIfOpen()
}

PartPixels(kind) {
    hwnd := Target(kind)
    Floating(hwnd), G := Geo(hwnd)
    if !OpenPanel(hwnd, G)
        return
    Sleep(150)
    grab := ScreenGrab(G.x, G.y, G.g.w, G.g.h)
    exp := PG_Paint(G.g, THEME, {screen: "first", cur: "", by: "mouse", pressed: false, edge: "round"})
    cmp := PG_Compare(grab, exp)
    pdpi := DllCall("GetDpiForWindow", "ptr", PANEL, "uint"), mdpi := MonDpi(hwnd)
    file := "C:\ahk-gordon\out\keys-first-" mdpi "dpi-panel" pdpi ".png"
    SaveScreenPng(file, G.x, G.y, G.g.w, G.g.h)
    if cmp.bad
        PG_SaveExpected(exp, StrReplace(file, ".png", "-EXPECTED.png"))
    Check("P15 first screen through main.ahk: every pixel as designed, panel DPI = monitor DPI", cmp.bad = 0 && pdpi = mdpi
        , {badPixels: cmp.bad, comparedPixels: cmp.cared, first: cmp.first, panelDpi: pdpi, monitorDpi: mdpi, theme: THEME, png: file})
    CloseIfOpen()
}

PartTiming(kind) {
    hwnd := Target(kind)
    Floating(hwnd)
    G := Geo(hwnd)
    list := [], logs := [], how := Map(), visList := []
    loop 30 {
        WinActivate(hwnd), WinWaitActive(hwnd, , 2)
        Park()
        Sleep(150)
        NewLog()
        t0 := PressHotkey()
        sent := 0
        vis := WaitUntil(() => Visible(PANEL), t0, 1500)
        ms := WaitUntil(() => FirstOnScreen(G), t0, 1500)
        list.Push(ms), visList.Push(vis)
        Sleep(80)
        line := LogHas('"ev":"open"')
        if RegExMatch(line, '"ms":([\d.]+)', &m)
            logs.Push(m[1] + 0)
        if RegExMatch(line, '"activate":"(\w+)"', &m)
            how[m[1]] := (how.Has(m[1]) ? how[m[1]] : 0) + 1
        ; the same clock in both processes (QueryPerformanceCounter): key sent -> hotkey entry -> panel presented -> on screen
        if RegExMatch(line, '"qpcIn":([\d.]+),"qpcOut":([\d.]+)', &m)
            Out({opening: A_Index, keySentMs: Round(sent, 1), toHotkeyMs: Round(m[1] - t0, 1), toPresentedMs: Round(m[2] - t0, 1), onScreenMs: ms})
        SendEvent("{Esc}")
        Sleep(150)
    }
    bad := 0
    for v in list
        if v < 0 || v >= 100
            bad++
    for v in logs
        if v >= 30
            bad++
    hs := ""
    for k, v in how
        hs .= k "=" v " "
    Check("P17 picker key to complete panel on screen, 30 openings", bad = 0 && logs.Length = 30 && !how.Has("fallback")
        , {screenMedianMs: Median(list), screenWorstMs: Max(list*), openLogMedianMs: logs.Length ? Median(logs) : -1
        , openLogWorstMs: logs.Length ? Max(logs*) : -1, visibleMedianMs: Median(visList), visibleWorstMs: Max(visList*), activation: Trim(hs)})
}

Median(list) {
    if !list.Length
        return -1
    a := list.Clone(), n := a.Length
    loop n - 1 {
        i := A_Index + 1, v := a[i], j2 := i - 1
        while j2 >= 1 && a[j2] > v
            a[j2 + 1] := a[j2], j2--
        a[j2 + 1] := v
    }
    return Round(Mod(n, 2) ? a[(n + 1) // 2] : (a[n // 2] + a[n // 2 + 1]) / 2, 1)
}

; ================================================================ keyboard-keys.ahk's picker chord

; Shift, Alt down one by one, F24, the modifiers released 90 ms later (as PressHotkey does for its chord)
PressShiftAltF24() {
    SendLevel(1)
    SendEvent("{Shift down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    t := QPC()
    SendEvent("{F24 down}{F24 up}")
    SendLevel(0)
    SetTimer(ReleaseShiftAlt, -90)
    return t
}
ReleaseShiftAlt() {
    SendLevel(1)
    SendEvent("{Alt up}"), Sleep(10), SendEvent("{Shift up}")
    SendLevel(0)
}

PartKeyboard(kind) {
    hwnd := Target(kind)
    if !Check("keyboard: target " kind, hwnd)
        return
    Floating(hwnd), G := Geo(hwnd)
    before := RectStr(FrameOf(hwnd))
    NewLog()
    t0 := PressShiftAltF24()
    ms := WaitUntil(() => Visible(PANEL) && FirstOnScreen(G), t0, 1500)
    while QPC() - t0 < 300
        Sleep(10)
    opened := LogHas('"ev":"open".*"target":"0x' Format("{:X}", hwnd) '"')
    Check("keyboard: Shift+Alt+F24 opens the complete panel on the target", ms >= 0 && opened != "", {ms: ms, log: opened})
    t0 := PressShiftAltF24()
    ms := WaitUntil(() => !Visible(PANEL), t0, 1000)
    while QPC() - t0 < 400
        Sleep(10)
    closed := LogHas('"ev":"close","why":"hotkey"')
    Check("keyboard: Shift+Alt+F24 again closes it, the target active again, not moved", ms >= 0 && closed != "" && WinExist("A") = hwnd
        && RectStr(FrameOf(hwnd)) = before, {ms: ms, log: closed, foreground: WinExist("A") = hwnd, frame: RectStr(FrameOf(hwnd)), was: before})
    if Visible(PANEL)
        SendEvent("{Esc}"), Sleep(200)
}

; ================================================================ held picker keys

; A key held down on a real keyboard sends one key-down, then, after the auto-repeat delay (about 500 ms),
; another key-down about every 33 ms until the key-up. The picker ignores the repeats while its timer sees the
; key physically down (GetKeyState(key, "P"), which main.ahk's keyboard hook keeps). This VM's keyboard
; (QEMU's PS/2) cannot send F24 and never repeats, and keys sent by a program are never physically down for
; AutoHotkey. So the hold is made in two layers: the key is marked physically down and up with SendInput and
; dwExtraInfo 0xFFC3D44E (AutoHotkey's KEY_PHYS_IGNORE: its hook counts such an event as a physical one and
; fires no hotkey with it; checked on the VM: GetKeyState "P" reads 1 for it, 0 for extra 0, 0xFFC3D44F,
; 0xFFC3D44D), and the press and its repeats are ordinary key-downs (SendLevel 1) that fire the hotkey.
; physical false: the repeats alone (the control). Returns the picker log's lines from the press on.
HoldKey(mods, key, vk, sc, physical := true) {
    NewLog()
    SendLevel(1)
    for m in mods
        SendEvent("{" m " down}"), Sleep(15)
    if physical
        PhysKey(vk, sc, false)
    SendEvent("{" key " down}"), Sleep(500)
    loop 20                                              ; 20 repeats, about 0.7 s
        SendEvent("{" key " down}"), Sleep(33)
    SendEvent("{" key " up}")
    if physical
        PhysKey(vk, sc, true)
    loop mods.Length
        SendEvent("{" mods[mods.Length + 1 - A_Index] " up}"), Sleep(10)
    SendLevel(0)
    Sleep(400)
    return NewLog()
}

PhysKey(vk, sc, up) {
    buf := Buffer(40, 0)                                 ; INPUT (64-bit): type, then KEYBDINPUT at 8
    NumPut("uint", 1, buf, 0), NumPut("ushort", vk, buf, 8), NumPut("ushort", sc, buf, 10)
    NumPut("uint", up ? 2 : 0, buf, 12), NumPut("uptr", 0xFFC3D44E, buf, 24)
    DllCall("SendInput", "uint", 1, "ptr", buf, "int", 40)
}

OpensCloses(lines) {
    o := 0, c := 0
    for line in lines
        if InStr(line, '"ev":"open"')
            o++
        else if InStr(line, '"ev":"close"')
            c++
    return {opens: o, closes: c}
}

PartHold(kind) {
    hwnd := Target(kind)
    if !Check("hold: target " kind, hwnd)
        return
    for c in [["Ctrl+Win+Alt+Space", ["Ctrl", "LWin", "Alt"], "Space", 0x20, 0x39, () => PressHotkey()]
            , ["Shift+Alt+F24 (keyboard-keys.ahk)", ["Shift", "Alt"], "F24", 0x87, 0x76, () => PressShiftAltF24()]] {
        Floating(hwnd)
        n := OpensCloses(HoldKey(c[2], c[3], c[4], c[5]))
        open := Visible(PANEL)
        Check("hold: " c[1] " held past the auto-repeat delay (20 repeats) opens the picker once and it stays open"
            , n.opens = 1 && n.closes = 0 && open, {opens: n.opens, closes: n.closes, openAtEnd: open})
        NewLog()
        t0 := c[6].Call(), ms := WaitUntil(() => !Visible(PANEL), t0, 1000)
        Sleep(400)
        closed := LogHas('"ev":"close","why":"hotkey"')
        Check("hold: " c[1] " released, the next press closes it", ms >= 0 && closed != "" && WinExist("A") = hwnd
            , {ms: ms, log: closed, foreground: WinExist("A") = hwnd})
        CloseIfOpen()
    }
    ; the control: the same repeats with F24 never physically down
    Floating(hwnd)
    n := OpensCloses(HoldKey(["Shift", "Alt"], "F24", 0x87, 0x76, false))
    Check("hold: control: Shift+Alt+F24 repeats without F24 physically down toggle the picker (the test sees a flicker)"
        , n.opens + n.closes > 2, {opens: n.opens, closes: n.closes})
    CloseIfOpen()
    Sleep(300)
}
