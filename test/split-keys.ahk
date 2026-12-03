#Requires AutoHotkey v2.0
#SingleInstance Off
; split-keys.ahk -- the multi-window layouts ("splits", lib\snap-split.ahk) through a RUNNING C:\ahk-gordon\main.ahk
; (test/vm.sh main): the real Ctrl+Win+Alt+1..6, pressed from this separate process as a keyboard presses them,
; timed from here. Shares no code with lib\: which windows a press must take, which place each one gets and
; the cell arithmetic are written out again below from docs/design.md section 19.
;
;   test/vm.sh main && test/vm.sh run split-keys.ahk all [tag=D1]
;   test/vm.sh run split-keys.ahk layouts,minimized [tag=D1] [keys=2,4]   some parts (keys=: only those layouts); parts:
;   test/vm.sh run split-keys.ahk layouts keys=keyboard[,2,4]   the same, each layout pressed with its chord of
;              keyboard-keys.ahk (Ctrl+Shift+Alt+F22 ...) instead of Ctrl+Win+Alt+1..6
;   test/vm.sh run split-keys.ahk held keys=keyboard   the held-key part with those chords
;
;   layouts    each of the six keys with its own mix of apps: decoy windows activated first, then the chosen
;              ones in a known order; the press must take exactly the chosen ones, put each on its place
;              (frame exactly on the cell), keep the focus, raise them over everything else, move nothing
;              else; the two-backdrop gap count over the whole work area (and screenshots); then the same
;              key again: every window moves on by one place (and once more for 25 | 50 | 25)
;   minimized  a minimized window among the recent ones is skipped
;   maximized  a maximized window among the recent ones is restored onto its place
;   maxall     six maximized windows, the six-way key: the slow case, timed
;   fewer      three windows, the six-way key: the first three places filled, the rest empty; again: rotation
;   none       every window minimized: nothing moves, main.ahk shows a tooltip, the log says "none"
;   picker     the key pressed while the picker panel is open: the panel's window is taken, never the panel
;   ontop      an always-on-top window (never activated) is not taken and stays where it is, on top
;   ontoprecent an always-on-top window counts by when it was used: used just before the active window it is
;              taken second, used before the last two it is taken third; the same key again rotates
;   refused    the active window stops answering (stall.ahk): it is refused, the next two recent windows fill
;              both places, focus stays; the same key again rotates them (the refused one left out); the
;              hung window is never moved by those presses, also not after it answers again; once it
;              answers and is active, the same key takes it again
;   held       auto-repeat of a held key splits once; a release and a new press while a slow layout (six
;              maximized windows) is still running is a second press: it rotates
;   ownedtop   a placed window that has to be raised owns an always-on-top palette: the palette is still
;              always on top afterwards
;   frameless  a frameless window is active (no split takes it): it keeps the focus and stays above the placed
;              windows when they have to be raised over the backdrop
;   zorder     main.ahk restarted, then a window raised over the active one without being activated: it is
;              taken second (the stacking order is the recency order; design section 19 says what that gets wrong)
;
; Time = from the key-down event to the moment the last window's DWM frame reached its final rectangle (and
; stayed there for the rest of the 1 s watch). One JSON line per check; a summary with the worst time.
; Screenshots C:\ahk-gordon\out\<tag>-split-<case>.png (magenta backdrop) and -green.png. Exit 1 on any failure.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
CoordMode("Mouse", "Screen")

OUTDIR := "C:\ahk-gordon\out"
SPLITLOG := OUTDIR "\split.jsonl"
FAILS := 0, TIMES := [], TAG := "D1"

; key -> the places in fill order, each [cols, rows, col, row, colSpan, rowSpan] (docs/design.md section 19)
SPLITS := Map(
    "1", {name: "TopBottom",    places: [[1, 2, 1, 1, 1, 1], [1, 2, 1, 2, 1, 1]]},
    "2", {name: "LeftRight",    places: [[2, 1, 1, 1, 1, 1], [2, 1, 2, 1, 1, 1]]},
    "3", {name: "ThreeColumns", places: [[3, 1, 1, 1, 1, 1], [3, 1, 2, 1, 1, 1], [3, 1, 3, 1, 1, 1]]},
    "4", {name: "FourWay",      places: [[2, 2, 1, 1, 1, 1], [2, 2, 2, 1, 1, 1], [2, 2, 1, 2, 1, 1], [2, 2, 2, 2, 1, 1]]},
    "5", {name: "WideCenter",   places: [[4, 1, 2, 1, 2, 1], [4, 1, 1, 1, 1, 1], [4, 1, 4, 1, 1, 1]]},
    "6", {name: "SixWay",       places: [[3, 2, 1, 1, 1, 1], [3, 2, 2, 1, 1, 1], [3, 2, 3, 1, 1, 1], [3, 2, 1, 2, 1, 1], [3, 2, 2, 2, 1, 1], [3, 2, 3, 2, 1, 1]]})

; keys=keyboard: the chord of keyboard-keys.ahk for each layout key, written out again from its design
KEYBOARD := Map("1", ["Ctrl", "Shift", "Alt", "F22"], "2", ["Ctrl", "Shift", "Alt", "F23"], "4", ["Ctrl", "Shift", "Alt", "F24"]
    , "3", ["Ctrl", "Shift", "F22"], "6", ["Ctrl", "Shift", "F23"], "5", ["Shift", "Alt", "F23"])
OWN := false, HELD := []

; key, chosen kinds most recent first, decoys (activated before them, must not be taken)
MIXES := [
    ["1", ["vscode", "explorer"], ["calc", "notepad"]],
    ["2", ["notepad", "conhost"], ["explorer", "gui-resize"]],
    ["3", ["explorer", "regedit", "vscode"], ["notepad", "win32"]],
    ["4", ["edge", "terminal", "vscode", "explorer"], ["notepad", "regedit"]],
    ["5", ["edge", "regedit", "conhost"], ["notepad", "vscode"]],
    ["6", ["notepad", "explorer", "conhost", "vscode", "win32", "regedit"], ["gui-resize", "edge"]],
]

parts := [], ONLY := ""
for a in A_Args
    if SubStr(a, 1, 4) = "tag="
        TAG := SubStr(a, 5)
    else if SubStr(a, 1, 5) = "keys=" {
        ONLY := "," SubStr(a, 6) ","
        if InStr(ONLY, ",keyboard,")
            OWN := true, ONLY := StrReplace(ONLY, ",keyboard,", ","), ONLY := ONLY = "," ? "" : ONLY
    }
    else
        for p in StrSplit(a, ",")
            parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["layouts", "minimized", "maximized", "maxall", "fewer", "none", "picker", "ontop", "ontoprecent", "refused", "held", "ownedtop", "frameless", "zorder"]

DetectHiddenWindows(true)
MAIN := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey")
MAIN_PID := MAIN ? WinGetPID(MAIN) : 0
PANEL := FindPanel()
DetectHiddenWindows(false)
if !MAIN || !PANEL {
    Say('{"error":"main.ahk with the picker is not running: test/vm.sh main"}')
    ExitApp(1)
}
FOREIGN := MinimizeForeign()
BD := EnsureBackdrop(BACKDROP_MAGENTA)
; the pointer on the taskbar between the widgets and the Start button: left where an earlier test clicked (the
; top-right corner), it ends up over a placed window's button and its hover tooltip counts as a new window
ParkMouse()
ParkMouse() {
    wa := WorkAreaOf().wa
    MouseMove(wa.l + 130, wa.b + (A_ScreenHeight - wa.b) // 2, 0)
}

for part in parts {
    try {
        switch part {
            case "layouts":   PartLayouts()
            case "minimized": PartMinimized()
            case "maximized": PartMaximized()
            case "maxall":    PartMaxAll()
            case "fewer":     PartFewer()
            case "none":      PartNone()
            case "picker":    PartPicker()
            case "ontop":     PartOnTop()
            case "ontoprecent": PartOnTopRecent()
            case "refused":   PartRefused()
            case "held":      PartHeld()
            case "ownedtop":  PartOwnedTop()
            case "frameless": PartFrameless()
            case "zorder":    PartZOrder()
            default:          Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " line " e.Line, false)
}
for h in FOREIGN
    DllCall("ShowWindow", "ptr", h, "int", 4)                     ; SW_SHOWNOACTIVATE: put back what was not ours
worst := {ms: -1, what: ""}
for t in TIMES
    if t.ms > worst.ms
        worst := t
Out({summary: "split-keys", tag: TAG, parts: parts.Length, presses: TIMES.Length, fails: FAILS, worstMs: worst.ms, worstCase: worst.what
    , medianMs: Median(TIMES), pass: FAILS = 0})
ExitApp(FAILS ? 1 : 0)

; ================================================================ helpers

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

Median(list) {
    a := []
    for t in list
        a.Push(t.ms)
    n := a.Length
    if !n
        return -1
    loop n - 1 {
        i := A_Index + 1, v := a[i], k := i - 1
        while k >= 1 && a[k] > v
            a[k + 1] := a[k], k--
        a[k + 1] := v
    }
    return Round(Mod(n, 2) ? a[(n + 1) // 2] : (a[n // 2] + a[n // 2 + 1]) / 2, 1)
}

FindPanel() {
    for h in WinGetList("Snap picker ahk_class AutoHotkeyGUI")
        if WinGetPID(h) = MAIN_PID
            return h
    return 0
}

Hex(h) => Format("0x{:X}", h)

; what Alt+Tab would show, written out again: visible, not cloaked, a top-level window with a frame, not the
; shell, not a tool window or an owned window (unless WS_EX_APPWINDOW), not minimized, on a monitor
Ordinary(h) {
    static shell := Map("Progman", 1, "WorkerW", 1, "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1)
    if !DllCall("IsWindowVisible", "ptr", h) || DllCall("IsIconic", "ptr", h)
        return false
    if shell.Has(SafeGet(() => WinGetClass("ahk_id " h)))
        return false
    st := DllCall("GetWindowLongPtrW", "ptr", h, "int", -16, "ptr"), ex := DllCall("GetWindowLongPtrW", "ptr", h, "int", -20, "ptr")
    if st & 0x40000000 || ex & 0x08000000 || DwmGetInt(h, 14) != 0
        return false
    if !(st & 0x40000) && (st & 0xC00000) != 0xC00000
        return false
    if !(ex & 0x40000) && (ex & 0x80 || DllCall("GetWindow", "ptr", h, "uint", 4, "ptr"))
        return false
    if h = PANEL
        return false
    return DllCall("MonitorFromWindow", "ptr", h, "uint", 0, "ptr") != 0
}

; ordinary windows that are not this harness's: minimized for the run (reported), put back at the end
MinimizeForeign() {
    reg := Map()
    for e in ReadRegistry()
        reg[e.hwnd] := 1
    found := [], desc := ""
    for h in WinGetList()
        if Ordinary(h) && !reg.Has(h) && WinGetPID(h) != ProcessExist() {
            found.Push(h), desc .= SafeGet(() => WinGetClass("ahk_id " h)) " | " SafeGet(() => WinGetTitle("ahk_id " h)) "; "
        }
    for h in found
        DllCall("ShowWindow", "ptr", h, "int", 7)                 ; SW_SHOWMINNOACTIVE
    Out({foreignWindows: found.Length, minimizedForTheRun: desc})
    return found
}

Need(kinds) {
    have := Map()
    for e in ReadRegistry()
        have[e.kind] := e.hwnd
    miss := ""
    for k in kinds
        if !have.Has(k)
            miss .= " " k
    if miss != "" {
        RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open' miss ' > C:\ahk-gordon\run\apps-open.log 2>&1"', , "Hide")
        for e in ReadRegistry()
            have[e.kind] := e.hwnd
    }
    out := []
    for k in kinds {
        if !have.Has(k)
            throw Error("could not open " k)
        out.Push(have[k])
    }
    return out
}

KindOf(h) {
    for e in ReadRegistry()
        if e.hwnd = h
            return e.kind
    return Hex(h) " " SafeGet(() => WinGetClass("ahk_id " h))
}

KindsOf(list) {
    s := ""
    for h in list
        s .= (s = "" ? "" : ",") (h ? KindOf(h) : "-")
    return s
}

; activate a window and make sure it became the foreground window (a setup failure is a failure of the run,
; not a wrong choice by the library)
Activate(h) {
    loop 3 {
        WinActivate(h)
        if WinWaitActive(h, , 1)
            break
    }
    Sleep(80)                       ; main.ahk's foreground hook runs on its own thread's message loop
    if DllCall("GetForegroundWindow", "ptr") != h
        Check("setup: activate " KindOf(h), false, {foreground: KindOf(DllCall("GetForegroundWindow", "ptr"))})
}

; floating, restored, somewhere that is no place of any split
FloatAll(list) {
    wa := WorkAreaOf().wa
    for i, h in list {
        EnsureRestored(h)
        DllCall("SetWindowPos", "ptr", h, "ptr", 0, "int", wa.l + 37 + 41 * i, "int", wa.t + 23 + 29 * i
            , "int", wa.w * 55 // 100, "int", wa.h * 60 // 100, "uint", 0x0014)
    }
    Sleep(150)
}

; decoys activated first, the backdrop raised over them, then the chosen windows, least recent first
Prepare(recent, decoys, float := true) {
    if float
        FloatAll(decoys), FloatAll(recent)
    for h in decoys
        Activate(h)
    ToTop(BD)
    i := recent.Length
    while i >= 1
        Activate(recent[i--])
}

Cell(wa, p) {
    xl := wa.l + Floor((p[3] - 1) * wa.w / p[1]), xr := wa.l + Floor((p[3] - 1 + p[5]) * wa.w / p[1])
    yt := wa.t + Floor((p[4] - 1) * wa.h / p[2]), yb := wa.t + Floor((p[4] - 1 + p[6]) * wa.h / p[2])
    return MkRect(xl, yt, xr - xl, yb - yt)
}

; the anchor rule of docs/design.md section 5 (a window held back by its own size), as snap-keys.ahk has it
Anchored(f, c, wa) {
    if !f || (f.w = c.w && f.h = c.h)
        return false
    ax := (c.r = wa.r && c.l != wa.l) ? c.r - f.w : c.l
    ay := (c.b = wa.b && c.t != wa.t) ? c.b - f.h : c.t
    ax := Max(Min(ax, wa.r - f.w), wa.l), ay := Max(Min(ay, wa.b - f.h), wa.t)
    inside := f.l >= wa.l && f.t >= wa.t && (f.w > wa.w || f.r <= wa.r) && (f.h > wa.h || f.b <= wa.b)
    return f.l = ax && f.t = ay && inside
}

; the chord as a keyboard sends it: Ctrl, Win, Alt down one by one, the key, the modifiers up 90 ms later.
; keys=keyboard: the layout's chord of keyboard-keys.ahk instead (its own modifiers, same timing)
PressKey(key) {
    global HELD
    HELD := OWN && KEYBOARD.Has(key) ? KEYBOARD[key].Clone() : ["Ctrl", "LWin", "Alt", key]
    key := HELD.Pop()
    SendLevel(1)
    for m in HELD
        SendEvent("{" m " down}"), Sleep(15)
    t := QPC()
    SendEvent("{" key " down}{" key " up}")
    SendLevel(0)
    SetTimer(ReleaseModifiers, -90)
    return t
}
ReleaseModifiers() {
    SendLevel(1)
    loop HELD.Length
        SendEvent("{" HELD[HELD.Length + 1 - A_Index] " up}"), Sleep(10)
    SendLevel(0)
}

NewLog() {
    static seen := 0
    out := []
    if !FileExist(SPLITLOG)
        return out
    text := ""
    loop 20 {
        try {
            text := FileRead(SPLITLOG, "UTF-8")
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

; visible top-level windows that are not tool windows (tooltips, the panel), for "nothing else appeared"
TopWindows() {
    m := Map()
    for h in WinGetList() {
        cls := Buffer(512, 0), n := DllCall("GetClassNameW", "ptr", h, "ptr", cls, "int", 256)
        if n && DllCall("IsWindowVisible", "ptr", h) && !(DllCall("GetWindowLongPtrW", "ptr", h, "int", -20, "ptr") & 0x80)
            m[h] := StrGet(cls, n) " " SafeGet(() => WinGetTitle("ahk_id " h))
    }
    return m
}

; position of each window in the top-to-bottom order (1 = top)
ZIndex() {
    m := Map(), i := 0
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        m[h] := ++i
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    return m
}

; One press and everything about it. key: "1".."6"; expect: hwnds by place (as many as are taken);
; active: the window that must still have the focus; still: windows that must not move (frames compared);
; opts: {what, gap (two-backdrop count), shot, maxMs, notAbove: hwnds the taken windows must be above}.
Press(key, expect, active, still, opts) {
    S := SPLITS[key], what := opts.what, wa := WorkAreaOf(expect.Length ? expect[1] : active).wa
    maxMs := opts.HasOwnProp("maxMs") ? opts.maxMs : 1000
    before := Map()
    for h in still
        before[h] := RectStr(FrameOf(h)) "|" DllCall("IsIconic", "ptr", h, "int") "|" DllCall("IsZoomed", "ptr", h, "int")
    wins0 := TopWindows()
    NewLog()
    st := []
    for i, h in expect
        st.Push({h: h, want: Cell(wa, S.places[i]), last: "", lastChange: -1, hit: -1})
    t0 := PressKey(key)
    loop {
        ms := QPC() - t0
        for w in st {
            f := FrameOf(w.h), sig := RectStr(f)
            if sig != w.last
                w.last := sig, w.lastChange := ms, w.hit := -1
            if w.hit < 0 && RectEq(f, w.want)
                w.hit := ms
        }
        if ms > maxMs
            break
        Sleep(1)
    }
    while QPC() - t0 < 400                         ; the modifiers are up and the focus settled
        Sleep(10)
    fg := DllCall("GetForegroundWindow", "ptr")
    ; every taken window on its place
    allMs := 0, placesOk := true, detail := []
    for i, w in st {
        fin := FrameOf(w.h)
        exact := RectEq(fin, w.want), anch := !exact && Anchored(fin, w.want, wa)
        t := exact ? w.hit : anch ? w.lastChange : -1
        ok := (exact || anch) && t >= 0 && !DllCall("IsZoomed", "ptr", w.h, "int") && !DllCall("IsIconic", "ptr", w.h, "int")
        placesOk := placesOk && ok, w.anch := anch
        allMs := t < 0 || allMs < 0 ? -1 : Max(allMs, t)
        detail.Push({place: i, kind: KindOf(w.h), cell: RectStr(w.want), frame: RectStr(fin), result: exact ? "exact" : anch ? "size-limit (anchored)" : "WRONG"
            , err: InsStr(RectErr(fin, w.want)), ms: Round(t, 1)})
    }
    ; nothing else moved, minimized, restored or maximized
    moved := ""
    for h, sig in before
        if RectStr(FrameOf(h)) "|" DllCall("IsIconic", "ptr", h, "int") "|" DllCall("IsZoomed", "ptr", h, "int") != sig
            moved .= KindOf(h) " "
    ; the log: which windows main.ahk took, by place
    logged := "", status := "", logMs := ""
    for line in NewLog() {
        if RegExMatch(line, '"status":"(\w+)"', &m1)
            status := m1[1]
        if RegExMatch(line, '"ms":([\d.]+),"hwnds":\[([^\]]*)\]', &m2)
            logMs := m2[1], logged := StrReplace(m2[2], '"')
    }
    want := ""
    for h in expect
        want .= (want = "" ? "" : ",") Hex(h)
    ; z-order: every taken window above every window in notAbove and the backdrop; the active one on top of them
    z := ZIndex(), zOk := true, zWhy := ""
    for h in expect {
        for o in (opts.HasOwnProp("notAbove") ? opts.notAbove : [])
            if z.Has(o) && z[h] > z[o]
                zOk := false, zWhy .= KindOf(o) " above " KindOf(h) "; "
        if z[h] > z[BD]
            zOk := false, zWhy .= "backdrop above " KindOf(h) "; "
        if active && h != active && z.Has(active) && z[h] < z[active] && !(WinGetExStyle(h) & 0x8)
            zOk := false, zWhy .= KindOf(h) " above the active " KindOf(active) "; "
    }
    appeared := ""
    for h, desc in TopWindows()                    ; a window Windows opened for the key (a jump list, an app) is still there
        if !wins0.Has(h)
            appeared .= desc "; "
    expStatus := expect.Length ? "done" : "none"
    ok := placesOk && moved = "" && fg = active && logged = want && status = expStatus && zOk && appeared = "" && (allMs >= 0 && allMs < 400 || !expect.Length)
    if expect.Length && allMs >= 0
        TIMES.Push({ms: Round(allMs, 1), what: what})
    Check(what, ok, {key: "Ctrl+Win+Alt+" key, split: S.name, taken: KindsOf(expect), loggedTaken: KindsOf(StrSplit(logged, ",")), status: status
        , keyToLastInPlaceMs: Round(allMs, 1), inScriptMs: logMs, focusKept: fg = active, foreground: KindOf(fg), othersMoved: moved, zOrder: zOk ? "ok" : zWhy
        , appeared: appeared, places: detail})
    m := ""
    if opts.HasOwnProp("gap") && opts.gap
        m := GapCheck(what, st, wa)
    else if opts.HasOwnProp("shot") && opts.shot {
        Sleep(200)
        SaveScreenPng(OUTDIR "\" TAG "-split-" what ".png")
    }
    return {ok: ok, ms: allMs, m: m}
}

; the two-backdrop count over the whole work area (test/README.md): a desktop pixel is a magenta shade over
; magenta and a green shade over green, AND the window adds nothing to it: its green channel over magenta and
; its red and blue over green are 4 or less (real desktop, shadowed or not, reads 0 there). The README's rule
; alone (20 or less) also counts a translucent border pixel under the active window's shadow: 521452 over
; magenta, 145214 over green, Explorer's top border row under the Terminal (measured at D1); that count is
; reported as looseRulePixels. Within 10 px of a cell corner a desktop pixel is a corner pixel, elsewhere a
; gap. Frames: every shared edge and work-area edge at 0 px, except an edge where a window held back by its
; own minimum size overlaps (reported as size-limit; a gap there still fails). Screenshots of both grabs.
GapCheck(what, st, wa) {
    Sleep(250)
    both := GrabBothBackdrops(wa.l, wa.t, wa.w, wa.h, 300)
    Sleep(300)
    SaveScreenPng(OUTDIR "\" TAG "-split-" what ".png")
    EnsureBackdrop(BACKDROP_GREEN), Sleep(300)
    SaveScreenPng(OUTDIR "\" TAG "-split-" what "-green.png")
    EnsureBackdrop(BACKDROP_MAGENTA)
    corners := []
    for w in st
        for cx in [w.want.l, w.want.r]
            for cy in [w.want.t, w.want.b]
                corners.Push([cx, cy])
    gap := 0, corner := 0, off := 0, box := "", loose := 0
    y := wa.t
    while y < wa.b {
        x := wa.l
        while x < wa.r {
            v := NumGet(both.m.buf, off, "uint")
            vg := NumGet(both.g.buf, off, "uint") & 0xFFFFFF
            isLoose := (v & 0xFF00) <= 0x1400 && IsDesktop(v & 0xFFFFFF, vg)
            if isLoose
                loose++
            if isLoose && (v & 0xFF00) <= 0x0400 && (vg >> 16) <= 4 && (vg & 0xFF) <= 4 {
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
                    box := box = "" ? {l: x, t: y, r: x, b: y} : {l: Min(box.l, x), t: Min(box.t, y), r: Max(box.r, x), b: Max(box.b, y)}
                }
            }
            x++, off += 4
        }
        y++
    }
    ; frames: overlap area between taken windows, and the distance at each shared and work-area edge
    overlap := 0, sizeOverlap := 0, edges := "", bad := 0
    for ia, a in st {
        fa := FrameOf(a.h)
        for ib, b in st {
            fb := FrameOf(b.h)
            held := a.anch || b.anch          ; a window held back by its own minimum size overlaps by design
            if ib > ia {
                ow := Min(fa.r, fb.r) - Max(fa.l, fb.l), oh := Min(fa.b, fb.b) - Max(fa.t, fb.t)
                if ow > 0 && oh > 0
                    if held
                        sizeOverlap += ow * oh
                    else
                        overlap += ow * oh
            }
            if a.want.r = b.want.l && Min(a.want.b, b.want.b) > Max(a.want.t, b.want.t)
                d := fb.l - fa.r, bad += d > 0 || d != 0 && !held, edges .= KindOf(a.h) "|" KindOf(b.h) " " d "px" (held && d ? " (size-limit)" : "") "; "
            if a.want.b = b.want.t && Min(a.want.r, b.want.r) > Max(a.want.l, b.want.l)
                d := fb.t - fa.b, bad += d > 0 || d != 0 && !held, edges .= KindOf(a.h) "/" KindOf(b.h) " " d "px" (held && d ? " (size-limit)" : "") "; "
        }
        for side in ["l", "t", "r", "b"]
            if a.want.%side% = wa.%side% {
                d := (side = "l" || side = "t") ? fa.%side% - wa.%side% : wa.%side% - fa.%side%
                bad += d != 0, edges .= KindOf(a.h) "@" side " " d "px; "
            }
    }
    m := {gapPixels: gap, looseRulePixels: loose, cornerPixels: corner, overlapPixels: overlap, sizeLimitOverlapPixels: sizeOverlap, edgesNotZero: bad
        , gapBox: box = "" ? "" : box.l "," box.t " to " box.r "," box.b, edges: edges, png: TAG "-split-" what ".png"}
    Check(what ": no desktop between or around the windows", gap = 0 && corner = 0 && overlap = 0 && bad = 0, m)
    return m
}

Others(taken) {
    m := Map()
    for h in taken
        m[h] := 1
    out := []
    for e in ReadRegistry()
        if !m.Has(e.hwnd) && e.kind != "gui-ontop"
            out.Push(e.hwnd)
    return out
}

; by place after one more press: the window in place k moves to place k + 1, the last one to place 1
Rotate(list) {
    out := [list[list.Length]]
    loop list.Length - 1
        out.Push(list[A_Index])
    return out
}

; ================================================================ parts

PartLayouts() {
    for mix in MIXES {
        key := mix[1], name := SPLITS[key].name
        if ONLY != "" && !InStr(ONLY, "," key ",")
            continue
        recent := Need(mix[2]), decoys := Need(mix[3])
        Prepare(recent, decoys)
        r := Press(key, recent, recent[1], Others(recent), {what: name, gap: true, notAbove: decoys})
        Out({layout: name, screenshot: TAG "-split-" name ".png"})
        ; the same key again: every window on by one place; focus still on the same window
        byPlace := Rotate(recent)
        Press(key, byPlace, recent[1], Others(recent), {what: name "-again", gap: true, notAbove: decoys})
        if key = "5" {
            byPlace := Rotate(byPlace)
            Press(key, byPlace, recent[1], Others(recent), {what: name "-third", gap: true, notAbove: decoys})
        }
    }
}

PartMinimized() {
    w := Need(["notepad", "explorer", "conhost", "regedit"]), decoys := Need(["vscode"])
    Prepare(w, decoys)
    WinMinimize(w[2]), Sleep(400)
    Check("minimized: setup (explorer minimized, notepad active)", DllCall("IsIconic", "ptr", w[2], "int") && WinActive("A") = w[1])
    Press("3", [w[1], w[3], w[4]], w[1], Others([w[1], w[3], w[4]]), {what: "minimized-skipped", gap: true})
}

PartMaximized() {
    w := Need(["terminal", "vscode", "explorer", "notepad"]), decoys := Need(["regedit"])
    FloatAll(decoys), FloatAll(w)
    WinMaximize(w[2]), Sleep(500)
    Prepare(w, decoys, false)
    Check("maximized: setup (vscode maximized)", DllCall("IsZoomed", "ptr", w[2], "int"))
    Press("4", w, w[1], Others(w), {what: "maximized-among", gap: true})
}

PartMaxAll() {
    w := Need(["notepad", "explorer", "conhost", "vscode", "win32", "regedit"])
    FloatAll(w)
    for h in w
        WinMaximize(h), Sleep(250)
    Prepare(w, [], false)
    n := 0
    for h in w
        n += DllCall("IsZoomed", "ptr", h, "int")
    Check("maxall: setup (six maximized)", n = 6, {maximized: n})
    Press("6", w, w[1], Others(w), {what: "six-maximized", gap: true, maxMs: 1500})
}

PartFewer() {
    w := Need(["explorer", "conhost", "regedit"])
    for e in ReadRegistry()
        if Ordinary(e.hwnd) && e.hwnd != w[1] && e.hwnd != w[2] && e.hwnd != w[3]
            WinMinimize(e.hwnd)
    Sleep(400)
    Prepare(w, [])
    left := ""
    for h in WinGetList()
        if Ordinary(h) && h != w[1] && h != w[2] && h != w[3]
            left .= KindOf(h) " "
    Check("fewer: setup (only three ordinary windows)", left = "", {others: left})
    Press("6", w, w[1], Others(w), {what: "fewer-three-in-six", shot: true})
    Press("6", Rotate(w), w[1], Others(w), {what: "fewer-again", shot: true})
}

PartNone() {
    for e in ReadRegistry()
        if Ordinary(e.hwnd)
            WinMinimize(e.hwnd)
    Sleep(600)
    left := ""
    for h in WinGetList()
        if Ordinary(h)
            left .= KindOf(h) " "
    WinActivate("ahk_class Progman")              ; as after a click on the desktop
    Sleep(300)
    Check("none: setup (no ordinary window)", left = "", {others: left})
    fg := DllCall("GetForegroundWindow", "ptr")
    all := []
    for e in ReadRegistry()
        all.Push(e.hwnd)
    Press("1", [], fg, all, {what: "no-window"})
    tips := 0
    for h in WinGetList("ahk_class tooltips_class32")
        if WinGetPID(h) = MAIN_PID
            tips++
    Check("none: main.ahk shows a tooltip", tips >= 1, {tooltips: tips})
    SaveScreenPng(OUTDIR "\" TAG "-split-no-window.png")
    Sleep(1600)
}

PartPicker() {
    w := Need(["regedit", "notepad"]), decoys := Need(["explorer"])
    Prepare(w, decoys)
    ; the picker key, as picker-keys.ahk presses it
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    SendEvent("{Space down}{Space up}")
    SendLevel(0)
    SetTimer(ReleaseModifiers, -90)
    t0 := QPC()
    while QPC() - t0 < 1000 && !(DllCall("IsWindowVisible", "ptr", PANEL) && RectOf(PANEL).l > -20000)
        Sleep(10)
    Sleep(300)
    open := DllCall("GetForegroundWindow", "ptr") = PANEL && RectOf(PANEL).l > -20000
    Check("picker: the panel is open and active", open)
    r := Press("2", w, w[1], Others(w), {what: "picker-open", gap: true, notAbove: decoys})
    pr := RectOf(PANEL)
    Check("picker: the panel was not taken and is closed", !(DllCall("IsWindowVisible", "ptr", PANEL) && pr.l > -20000), {panel: RectStr(pr)})
}

PartOnTop() {
    w := Need(["conhost", "explorer"]), decoys := Need(["vscode"]), top := Need(["gui-ontop"])[1]
    EnsureRestored(top)
    wa := WorkAreaOf().wa
    DllCall("SetWindowPos", "ptr", top, "ptr", 0, "int", wa.l + wa.w // 3, "int", wa.t + wa.h // 3, "int", 400, "int", 300, "uint", 0x0014)
    Prepare(w, decoys)
    Sleep(200)
    z := ZIndex()
    Check("ontop: setup (gui-ontop topmost, above the chosen windows)", WinGetExStyle(top) & 0x8 && z[top] < z[w[1]] && z[top] < z[w[2]])
    topFrame := RectStr(FrameOf(top))
    Press("2", w, w[1], Others(w), {what: "ontop-not-taken", shot: true, notAbove: decoys})
    z := ZIndex()
    Check("ontop: the always-on-top window stays where it was and on top", RectStr(FrameOf(top)) = topFrame && WinGetExStyle(top) & 0x8
        && z[top] < z[w[1]] && z[top] < z[w[2]], {frame: RectStr(FrameOf(top))})
    WinMinimize(top)
}

; An always-on-top window counts by when it was used (main.ahk saw it activated): it goes before the window
; that was on top when it was activated (docs/design.md section 19, fix round 1: the verifier's case e7a).
PartOnTopRecent() {
    w := Need(["win32", "explorer", "notepad"]), top := Need(["gui-ontop"])[1]
    EnsureRestored(top)
    FloatAll(w), FloatAll([top])
    for h in [w[1], w[2], top, w[3]]                  ; the always-on-top window used just before notepad
        Activate(h)
    Press("2", [w[3], top], w[3], Others([w[3], top]), {what: "ontop-used-before", shot: true})
    Press("2", [top, w[3]], w[3], Others([w[3], top]), {what: "ontop-used-before-again", shot: true})
    FloatAll(w), FloatAll([top])
    for h in [w[2], top, w[1], w[3]]                  ; used before the last two: third
        Activate(h)
    Press("3", [w[3], w[1], top], w[3], Others([w[3], w[1], top]), {what: "ontop-third", shot: true})
    WinMinimize(top)
}

; The active window stops answering: ToCell refuses it (busy), the next recent windows take the places, the
; focus stays on it and nothing is raised over it. The same key again rotates the two (the hung window is left
; out, so the set is the same). The hung window is never moved: not by the press, and not later by a move
; sent ahead (Snap.Prestage) that it would carry out once it answers again.
; Left out only while it does not answer: answering again and active, the same key takes it in the first place.
PartRefused() {
    w := Need(["regedit", "conhost"])
    FloatAll(w)
    Activate(w[2]), Activate(w[1])
    try FileDelete("C:\ahk-gordon\run\stall.started")
    Run('"' A_AhkPath '" "' A_ScriptDir '\stall.ahk" linger=8000')
    st := 0, t0 := A_TickCount
    while !st && A_TickCount - t0 < 3000 {
        for e in ReadRegistry()
            if e.kind = "stall" && WinExist("ahk_id " e.hwnd)
                st := e.hwnd
        Sleep(20)
    }
    if !Check("refused: setup (stall window open)", st)
        return
    Activate(st)
    while !FileExist("C:\ahk-gordon\run\stall.started") && A_TickCount - t0 < 5000
        Sleep(20)
    Sleep(150)
    stFrame := RectStr(FrameOf(st))
    Check("refused: setup (the stall window is active and not answering)", DllCall("GetForegroundWindow", "ptr") = st
        && !DllCall("SendMessageTimeoutW", "ptr", st, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 100, "ptr*", &dummy := 0, "ptr"))
    still := Others(w)
    Press("2", w, st, still, {what: "refused-hung-active", shot: true})
    line := ""
    for l in NewLog()
        line := l
    Press("2", [w[2], w[1]], st, still, {what: "refused-again-rotates", shot: true})
    ; after the stall: the window answers again and is still where it was
    while WinExist("ahk_id " st) && A_TickCount - t0 < 14000 && !DllCall("SendMessageTimeoutW", "ptr", st, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 100, "ptr*", &dummy := 0, "ptr")
        Sleep(100)
    Sleep(800)
    Check("refused: the hung window was never moved (checked after it answers again)", WinExist("ahk_id " st) && RectStr(FrameOf(st)) = stFrame
        , {before: stFrame, after: WinExist("ahk_id " st) ? RectStr(FrameOf(st)) : "closed"})
    ; it answers again and is the active window: the same key takes it, in the first place (verify round 2:
    ; it stayed left out on every later press of this key)
    if Check("refused: setup (the stall window is still open, answering)", WinExist("ahk_id " st)) {
        Activate(st)
        Press("2", [st, w[1]], st, Others([st, w[1]]), {what: "refused-answers-again-taken", shot: true})
    }
    while WinExist("ahk_id " st) && A_TickCount - t0 < 25000
        Sleep(100)
}

; Held keys: auto-repeat (key-down events with no key-up between) splits once. A release and a new press while
; the layout is still running (six maximized windows, the slow case) are a second press: the windows rotate.
; keys=keyboard: the same with keyboard-keys.ahk's chords for those layouts (Ctrl+Shift+F22, Ctrl+Shift+F23).
PartHeld() {
    global HELD
    w := Need(["explorer", "regedit", "vscode"])
    Prepare(w, [])
    NewLog()
    HELD := OWN ? KEYBOARD["3"].Clone() : ["Ctrl", "LWin", "Alt", "3"]
    k := HELD.Pop()
    SendLevel(1)
    for m in HELD
        SendEvent("{" m " down}"), Sleep(15)
    SendEvent("{" k " down}"), Sleep(300), SendEvent("{" k " down}"), Sleep(40), SendEvent("{" k " down}"), Sleep(40), SendEvent("{" k " down}")
    Sleep(40), SendEvent("{" k " up}")
    SendLevel(0)
    ReleaseModifiers()
    Sleep(700)
    n := NewLog().Length
    Check("held: a held key (three auto-repeats) is one layout", n = 1, {layouts: n})
    w := Need(["notepad", "explorer", "conhost", "vscode", "win32", "regedit"])
    FloatAll(w)
    for h in w
        WinMaximize(h), Sleep(250)
    Prepare(w, [], false)
    Sleep(300)
    NewLog()
    HELD := OWN ? KEYBOARD["6"].Clone() : ["Ctrl", "LWin", "Alt", "6"]
    k := HELD.Pop()
    SendLevel(1)
    for m in HELD
        SendEvent("{" m " down}"), Sleep(15)
    t0 := QPC()
    SendEvent("{" k " down}"), Sleep(25), SendEvent("{" k " up}"), Sleep(10), SendEvent("{" k " down}"), Sleep(25), SendEvent("{" k " up}")
    tSent := QPC() - t0
    SendLevel(0)
    ReleaseModifiers()
    Sleep(1500)
    lines := NewLog(), ms1 := -1, rot2 := ""
    for i, l in lines {
        if i = 1 && RegExMatch(l, '"ms":([\d.]+)', &m)
            ms1 := m[1] + 0
        if i = 2
            rot2 := InStr(l, '"rotated":true') ? "true" : "false"
    }
    fgc := SafeGet(() => WinGetClass("ahk_id " DllCall("GetForegroundWindow", "ptr")))
    SaveScreenPng(OUTDIR "\" TAG "-split-held-slow.png")
    Check("held: release and press again while the layout runs (six maximized) is a second press, rotated"
        , lines.Length = 2 && rot2 = "true" && ms1 > tSent, {layouts: lines.Length, firstMs: ms1, secondPressSentAtMs: Round(tSent, 1), secondRotated: rot2
        , foregroundAfter: fgc, log: lines.Length ? SubStr(lines[lines.Length], 1, 160) : ""})
    for h in w
        if DllCall("IsZoomed", "ptr", h, "int")
            EnsureRestored(h)
}

; A window raised by the press (topmost, then not topmost) owns an always-on-top palette: making a window not
; topmost also clears it on the windows it owns, so the press must give it back.
PartOwnedTop() {
    n := Need(["notepad"])[1]
    own := Gui("+Resize", "split-owner"), own.BackColor := "1565C0"
    own.Show("x200 y150 w500 h350 NoActivate")
    pal := Gui("+AlwaysOnTop +ToolWindow +Owner" own.Hwnd, "split-palette"), pal.BackColor := "F9A825"
    pal.Show("x260 y200 w180 h120 NoActivate")
    FloatAll([n])
    Activate(own.Hwnd), Activate(n)
    ToTop(own.Hwnd)                               ; above the active window: the press has to raise both
    pal.Opt("+AlwaysOnTop")                       ; ToTop (topmost, then not) took it from the palette too
    Sleep(200)
    z := ZIndex()
    Check("ownedtop: setup (palette always on top, owner above the active notepad)", WinGetExStyle(pal.Hwnd) & 0x8 && z[own.Hwnd] < z[n])
    Press("2", [n, own.Hwnd], n, Others([n]), {what: "ownedtop-raise", shot: true})
    Check("ownedtop: the owner's palette is still always on top", WinGetExStyle(pal.Hwnd) & 0x8, {exStyle: Format("0x{:X}", WinGetExStyle(pal.Hwnd))})
    pal.Destroy(), own.Destroy()
}

; A frameless window is active: no split takes it, but it is the window the user is in. When the placed
; windows have to be raised (the backdrop lies over everything), it stays above them and keeps the focus.
PartFrameless() {
    w := Need(["regedit", "explorer"])
    FloatAll(w)
    Activate(w[2]), Activate(w[1])
    fl := Gui("-Caption +Border", "split-frameless"), fl.BackColor := "6A1B9A"
    fl.Show("x300 y200 w400 h260")
    Activate(fl.Hwnd)
    ToTop(BD)                                     ; over every window, the active one included
    Sleep(200)
    Check("frameless: setup (frameless window active, backdrop on top)", DllCall("GetForegroundWindow", "ptr") = fl.Hwnd
        && ZIndex()[BD] < ZIndex()[fl.Hwnd])
    Press("2", w, fl.Hwnd, Others(w), {what: "frameless-active", shot: true})
    z := ZIndex()
    Check("frameless: the frameless window is above the placed windows", z[fl.Hwnd] < z[w[1]] && z[fl.Hwnd] < z[w[2]])
    fl.Destroy()
}

; main.ahk restarted first (nothing it remembers plays a part). A window raised over the active one without
; being activated counts as the more recent of the two: the press takes the active window, then the others in
; the top-to-bottom order (docs/design.md section 19: what the stacking order gets wrong).
PartZOrder() {
    w := Need(["win32", "regedit", "notepad", "explorer"])
    Prepare(w, [])
    EnvSet("SNAP_PICKER_LOG", OUTDIR "\picker.jsonl"), EnvSet("SNAP_SPLIT_LOG", SPLITLOG)
    Run('"' A_AhkPath '" C:\ahk-gordon\main.ahk')
    Sleep(2500)
    global MAIN, MAIN_PID, PANEL
    DetectHiddenWindows(true)
    MAIN := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey"), MAIN_PID := MAIN ? WinGetPID(MAIN) : 0
    PANEL := FindPanel()
    DetectHiddenWindows(false)
    Activate(w[1])
    ToTop(w[3])                    ; raised over the active window without activation: the order is now w3, w1, w2
    Sleep(200)
    exp := [w[1]]
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h && exp.Length < 3 {
        if Ordinary(h) && !(WinGetExStyle(h) & 0x8) && h != w[1]
            exp.Push(h)
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    Check("zorder: main.ahk restarted, active window then top-to-bottom order " KindsOf(exp), MAIN && PANEL && exp.Length = 3 && exp[2] = w[3] && exp[3] = w[2])
    Press("3", exp, w[1], Others(exp), {what: "zorder-raised-not-active", gap: true})
}
