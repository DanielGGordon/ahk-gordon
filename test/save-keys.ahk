#Requires AutoHotkey v2.0
#SingleInstance Off
; save-keys.ahk -- the saved arrangements (scripts\windows\snap-save.ahk) through a RUNNING C:\ahk-gordon\main.ahk
; (test/vm.sh main): the real Ctrl+Win+Alt+F1..F3 / F5..F7, pressed from this separate process as a keyboard
; presses them, timed from here. Shares no code with lib\: the harness reads the windows, the stacking, the
; foreground window, the file and the log with its own code (docs/layouts-save-design.md section 13).
;
;   test/vm.sh main && test/vm.sh run save-keys.ahk all [tag=D1]
;   test/vm.sh run save-keys.ahk empty,roundtrip [tag=D1]          some parts; parts:
;
;   empty      L14  F3 with slot 3 never saved: nothing changes, tooltip "Arrangement 3 is empty. ..."
;   roundtrip  L8 L9 L9c  eight windows (two snapped halves, four floating, one past the right edge, one
;              maximized, one minimized) saved with F5: nothing moves, the file holds every window as the
;              harness read it; then scrambled (moved, resized, maximized, minimized, stacking reversed, focus
;              elsewhere) and two windows opened that are not in it; F1: every frame back with 0 px error,
;              states and restore rectangles as saved, stacking as saved and above the two others, the saved
;              active window in front, the two others untouched, every match by window handle, under 400 ms.
;              Control: the same check against the scrambled frames must fail.
;   slots      L15 L20  three arrangements of six windows with F5 F6 F7, then F2 F3 F1: each slot's frames;
;              a held F1 (three auto-repeats) restores once
;   restart    L16a  main.ahk stopped and started again between save and restore: slot from the file, matched by handle
;   titles     L10  the handles removed from the file, three windows of one program renamed since the save:
;              matched by closest title, then by program; the unchanged ones by title
;   fill       L11 L12  two apps of a five-window arrangement closed, four others opened in a known taskbar order
;              (the first minimized): the left spot gets the first, the other spot the second, the focus stays
;              on the saved active window, the others are untouched; then with one other window only: one spot
;              filled, one left empty
;   hung       L18a  a window of the arrangement stops answering (stall.ahk) after the save: it is not moved,
;              also not after it answers again; the others are restored; "1 window could not be moved"
;   picker     L21  the picker panel open, then F5: the panel closes and is not saved; open again, then F1:
;              the panel closes and the arrangement is restored
;   none       L13  every window closed: status none, tooltip "none of its windows are open"
;   shots      L25  the README's four pictures over the real wallpaper -> C:\ahk-gordon\out\arrangement-*.png
;
; One JSON line per check; a summary with the worst and median time. Exit 1 on any failure.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
CoordMode("Mouse", "Screen")

OUTDIR := "C:\ahk-gordon\out"
SAVELOG := OUTDIR "\save.jsonl"
SAVEFILE := "C:\ahk-gordon\run\saved-arrangements.ini"
FAILS := 0, TIMES := [], TAG := "D1"

parts := []
for a in A_Args
    if SubStr(a, 1, 4) = "tag="
        TAG := SubStr(a, 5)
    else
        for p in StrSplit(a, ",")
            parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["empty", "roundtrip", "slots", "restart", "titles", "fill", "hung", "picker", "none"]

FindMain()
if !MAIN {
    Say('{"error":"main.ahk is not running: test/vm.sh main"}')
    ExitApp(1)
}
GUIS := []
ParkMouse()
FOREIGN := []
OnExit((*) => ShowForeign(FOREIGN))
HideForeign()

for part in parts {
    try {
        switch part {
            case "empty":     PartEmpty()
            case "roundtrip": PartRoundTrip()
            case "slots":     PartSlots()
            case "restart":   PartRestart()
            case "titles":    PartTitles()
            case "fill":      PartFill()
            case "hung":      PartHung()
            case "picker":    PartPicker()
            case "none":      PartNone()
            case "shots":     PartShots()
            default:          Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " line " e.Line, false)
}
for g in GUIS
    try g.Destroy()
ShowForeign(FOREIGN)
worst := {ms: -1, what: ""}
for t in TIMES
    if t.ms > worst.ms
        worst := t
Out({summary: "save-keys", tag: TAG, parts: parts.Length, restores: TIMES.Length, fails: FAILS, worstMs: worst.ms, worstCase: worst.what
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
    arr := []
    for t in list
        arr.Push(t.ms)
    n := arr.Length
    if !n
        return -1
    loop n - 1 {
        i := A_Index + 1, v := arr[i], k := i - 1
        while k >= 1 && arr[k] > v
            arr[k + 1] := arr[k], k--
        arr[k + 1] := v
    }
    return Round(Mod(n, 2) ? arr[(n + 1) // 2] : (arr[n // 2] + arr[n // 2 + 1]) / 2, 1)
}

FindMain() {
    global MAIN, MAIN_PID, PANEL
    DetectHiddenWindows(true)
    MAIN := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey")
    MAIN_PID := MAIN ? WinGetPID(MAIN) : 0
    PANEL := 0
    for h in WinGetList("Snap picker ahk_class AutoHotkeyGUI")
        if WinGetPID(h) = MAIN_PID
            PANEL := h
    DetectHiddenWindows(false)
}

; the pointer in the lower middle of the work area: the tooltips appear there, and not over a taskbar button
ParkMouse() {
    wa := WorkAreaOf().wa
    MouseMove(wa.l + wa.w // 2, wa.b - wa.h // 6, 0)
}

Hex(h) => Format("0x{:X}", h)

; Ordinary windows that are not this harness's (another thread's window on the shared VM, a leftover): a save
; would record them and a restore could take them as fills, so they are hidden for the run (SW_HIDE leaves
; the program running) and shown again at the end, also when the script exits early. Their handles are also
; written to run\save-keys-hidden.txt, so that a run that was killed can be undone by hand. A system prompt
; (the firewall's "allow this app", Shell_SystemDialog) is hidden the same way, so that it is not in the
; screenshots; it is not answered.
HideForeign() {
    global FOREIGN
    reg := Map()
    for e in ReadRegistry()
        reg[e.hwnd] := 1
    FOREIGN := found := [], desc := ""
    PidOf(w) => (DllCall("GetWindowThreadProcessId", "ptr", w, "uint*", &p := 0), p)
    Hide(h) {
        found.Push({h: h, min: DllCall("IsIconic", "ptr", h, "int")})
        try desc .= WinGetProcessName("ahk_id " h) " | " WinGetTitle("ahk_id " h) "; "
        DllCall("ShowWindow", "ptr", h, "int", 0)                                 ; SW_HIDE
    }
    for h in Stacking()
        if !reg.Has(h) && PidOf(h) != ProcessExist()
            Hide(h)
    ; a system prompt another thread's app raised (the firewall's): in a band of its own that WinGetList does
    ; not list, so found by WindowFromPoint over a grid of the screen, with the dimming window behind it
    seen := Map()
    loop 4 {
        n := 0
        loop 5 {
            y := A_ScreenHeight * (2 * A_Index - 1) // 10
            loop 5 {
                x := A_ScreenWidth * (2 * A_Index - 1) // 10
                h := DllCall("GetAncestor", "ptr", DllCall("WindowFromPoint", "int64", (y << 32) | x, "ptr"), "uint", 2, "ptr")
                if !h || seen.Has(h)
                    continue
                seen[h] := 1
                cls := Buffer(512, 0), k := DllCall("GetClassNameW", "ptr", h, "ptr", cls, "int", 256)
                if InStr(StrGet(cls, k), "Shell_SystemDi") = 1 && PidOf(h) != ProcessExist()
                    Hide(h), n++
            }
        }
    } until !n
    list := ""
    for f in found
        list .= Hex(f.h) "`n"
    try FileDelete("C:\ahk-gordon\run\save-keys-hidden.txt")
    if list != ""
        FileAppend(list, "C:\ahk-gordon\run\save-keys-hidden.txt")
    Out({foreignWindows: found.Length, hiddenForTheRun: desc})
    return found
}

ShowForeign(found) {
    static done := false
    if done
        return
    done := true
    for f in found
        if DllCall("IsWindow", "ptr", f.h)
            DllCall("ShowWindow", "ptr", f.h, "int", f.min ? 7 : 4)               ; SW_SHOWMINNOACTIVE / SW_SHOWNOACTIVATE
    try FileDelete("C:\ahk-gordon\run\save-keys-hidden.txt")
}

KindOf(h) {
    for e in ReadRegistry()
        if e.hwnd = h
            return e.kind
    for g in GUIS
        if g.Hwnd = h
            return "gui:" SafeGet(() => WinGetTitle("ahk_id " h))
    return Hex(h) " " SafeGet(() => WinGetClass("ahk_id " h))
}

KindsOf(list) {
    s := ""
    for h in list
        s .= (s = "" ? "" : ",") (h ? KindOf(h) : "-")
    return s
}

; what Alt+Tab shows, minimized windows included, written out again from docs/design.md section 7: visible,
; not cloaked, top-level with a frame, not the shell, not a tool window or an owned one (unless
; WS_EX_APPWINDOW), on a monitor unless minimized, not main.ahk's picker panel
Ordinary(h) {
    static shell := Map("Progman", 1, "WorkerW", 1, "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1)
    if !DllCall("IsWindowVisible", "ptr", h)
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
    return DllCall("IsIconic", "ptr", h) || DllCall("MonitorFromWindow", "ptr", h, "uint", 0, "ptr") != 0
}

; the ordinary windows, top of the stacking first
Stacking() {
    out := []
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        if Ordinary(h)
            out.Push(h)
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    return out
}

ZIndex() {
    m := Map(), i := 0
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        m[h] := ++i
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    return m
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

CloseApps() {
    RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" close > C:\ahk-gordon\run\apps-close.log 2>&1"', , "Hide")
    Sleep(500)
}

CloseKind(kind) {
    for e in ReadRegistry()
        if e.kind = kind {
            WinClose(e.hwnd)
            t0 := A_TickCount
            while WinExist("ahk_id " e.hwnd) && A_TickCount - t0 < 5000
                Sleep(50)
            if WinExist("ahk_id " e.hwnd)
                try ProcessClose(WinGetPID(e.hwnd))
        }
    Sleep(300)
}

Activate(h) {
    loop 3 {
        try WinActivate(h)
        if WinWaitActive(h, , 1)
            break
    }
    Sleep(80)
    if DllCall("GetForegroundWindow", "ptr") != h
        Check("setup: activate " KindOf(h), false, {foreground: KindOf(DllCall("GetForegroundWindow", "ptr"))})
}

; the frame (left, top, width, height) of a restored window, put there by this harness's own moves
Place(h, l, t, w, hgt) {
    EnsureRestored(h)
    MoveFrame(h, l, t, w, hgt)
    Sleep(60)
}

; rcNormalPosition of GetWindowPlacement in desktop coordinates (workspace + the work area's offset)
NormalRect(h) {
    wp := Buffer(44, 0), NumPut("uint", 44, wp)
    DllCall("GetWindowPlacement", "ptr", h, "ptr", wp)
    l := NumGet(wp, 28, "int"), t := NumGet(wp, 32, "int"), r := NumGet(wp, 36, "int"), b := NumGet(wp, 40, "int")
    w := WorkAreaOf(h)
    dx := 0, dy := 0
    if !(WinGetExStyle(h) & 0x80)
        dx := w.wa.l - w.mon.l, dy := w.wa.t - w.mon.t
    return MkRect(l + dx, t + dy, r - l, b - t)
}

; everything the harness compares about one window
Snapshot(h) {
    st := DllCall("IsIconic", "ptr", h, "int") ? "minimized" : DllCall("IsZoomed", "ptr", h, "int") ? "maximized" : "normal"
    return {h: h, state: st, frame: st = "minimized" ? "" : FrameOf(h), normal: NormalRect(h)}
}

; "" when b is what a was (frame for a normal window; frame and restore rect for a maximized one; restore
; rect for a minimized one), else what differs
Diff(a, b) {
    if a.state != b.state
        return "state " b.state " (want " a.state ")"
    if a.state != "minimized" && !RectEq(a.frame, b.frame)
        return "frame " RectStr(b.frame) " err " InsStr(RectErr(b.frame, a.frame)) " (want " RectStr(a.frame) ")"
    if a.state != "normal" && !RectEq(a.normal, b.normal)
        return "restore rect " RectStr(b.normal) " (want " RectStr(a.normal) ")"
    return ""
}

SnapAll(list) {
    m := Map()
    for h in list
        m[h] := Snapshot(h)
    return m
}

; the chord as a keyboard sends it: Ctrl, Win, Alt down one by one, the key, the modifiers up 90 ms later
PressKey(key) {
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    t := QPC()
    SendEvent("{" key " down}{" key " up}")
    SendLevel(0)
    SetTimer(ReleaseModifiers, -90)
    return t
}
ReleaseModifiers() {
    SendLevel(1)
    SendEvent("{Alt up}"), Sleep(10), SendEvent("{LWin up}"), Sleep(10), SendEvent("{Ctrl up}")
    SendLevel(0)
}

NewLog() {
    static seen := 0
    out := []
    if !FileExist(SAVELOG)
        return out
    text := ""
    loop 20 {
        try {
            text := FileRead(SAVELOG, "UTF-8")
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

; the text of main.ahk's visible tooltip ("" = none)
TipText() {
    for h in WinGetList("ahk_class tooltips_class32")
        if WinGetPID(h) = MAIN_PID && DllCall("IsWindowVisible", "ptr", h) {
            t := ""
            try t := TooltipText(h)
            return t = "" ? "<shown>" : t
        }
    return ""
}

; The text of another process's tooltip window: TTM_ENUMTOOLSW for its first tool, then TTM_GETTEXTW, with
; the TOOLINFOW and the text buffer in that process's memory (a tooltip has no window text of its own).
TooltipText(hTip) {
    pid := WinGetPID("ahk_id " hTip)
    hp := DllCall("OpenProcess", "uint", 0x0038, "int", 0, "uint", pid, "ptr")       ; VM_OPERATION | VM_READ | VM_WRITE
    if !hp
        return ""
    tiSize := A_PtrSize = 8 ? 72 : 48, textOff := A_PtrSize = 8 ? 48 : 36, chars := 1024
    rem := DllCall("VirtualAllocEx", "ptr", hp, "ptr", 0, "uptr", tiSize + chars * 2, "uint", 0x3000, "uint", 4, "ptr")
    s := ""
    if rem {
        ti := Buffer(tiSize, 0), NumPut("uint", tiSize, ti)
        DllCall("WriteProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
        if DllCall("SendMessageTimeoutW", "ptr", hTip, "uint", 0x43A, "ptr", 0, "ptr", rem, "uint", 2, "uint", 200, "ptr*", &got := 0, "ptr") && got {   ; TTM_ENUMTOOLSW
            DllCall("ReadProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
            NumPut("ptr", rem + tiSize, ti, textOff)
            DllCall("WriteProcessMemory", "ptr", hp, "ptr", rem, "ptr", ti, "uptr", tiSize, "ptr", 0)
            DllCall("SendMessageTimeoutW", "ptr", hTip, "uint", 0x438, "ptr", chars, "ptr", rem, "uint", 2, "uint", 200, "ptr*", &got, "ptr")   ; TTM_GETTEXTW
            buf := Buffer(chars * 2, 0)
            DllCall("ReadProcessMemory", "ptr", hp, "ptr", rem + tiSize, "ptr", buf, "uptr", chars * 2, "ptr", 0)
            s := StrGet(buf, "UTF-16")
        }
        DllCall("VirtualFreeEx", "ptr", hp, "ptr", rem, "uptr", 0, "uint", 0x8000)
    }
    DllCall("CloseHandle", "ptr", hp)
    return s
}

; last-write time of a file in 100 ns units (0 = no file)
FileStamp(path) {
    d := Buffer(36, 0)
    if !DllCall("GetFileAttributesExW", "str", path, "int", 0, "ptr", d)
        return 0
    return NumGet(d, 20, "int64")
}

; ---------------------------------------------------------------- the file, read with the harness's own code

; {sections: Map name -> Map key -> value}; "" when there is no file
ReadSaveFile() {
    if !FileExist(SAVEFILE)
        return ""
    secs := Map(), cur := ""
    secs.CaseSense := false
    top := Map()
    secs[""] := top, cur := top
    for line in StrSplit(FileRead(SAVEFILE, "UTF-8"), "`n", "`r") {
        line := Trim(line)
        if line = "" || SubStr(line, 1, 1) = ";"
            continue
        if RegExMatch(line, "^\[(.*)\]$", &m) {
            cur := Map(), secs[m[1]] := cur
            continue
        }
        if p := InStr(line, "=")
            cur[Trim(SubStr(line, 1, p - 1))] := Trim(SubStr(line, p + 1))
    }
    return secs
}

ParseRect(s) {
    p := StrSplit(s, ",")
    return p.Length = 4 ? MkRect(Integer(p[1]), Integer(p[2]), Integer(p[3]), Integer(p[4])) : ""
}

; ---------------------------------------------------------------- one press, watched

; Press a key and watch `wins` until maxMs: returns {ms (key to the last change of any of them), log, tip}
PressWatch(key, wins, maxMs := 1000) {
    last := Map(), changed := Map()
    for h in wins
        last[h] := Sig(h), changed[h] := -1
    NewLog()
    t0 := PressKey(key)
    tip := ""
    loop {
        ms := QPC() - t0
        for h in wins {
            s := Sig(h)
            if s != last[h]
                last[h] := s, changed[h] := ms
        }
        if ms > 300 && tip = ""
            tip := TipText()
        if ms > maxMs
            break
        Sleep(1)
    }
    if tip = ""
        tip := TipText()
    lastMs := 0
    for h, c in changed
        lastMs := Max(lastMs, c)
    lines := NewLog()
    return {ms: Round(lastMs, 1), log: lines.Length ? lines[lines.Length] : "", logs: lines.Length, tip: tip}
}

Sig(h) => RectStr(FrameOf(h)) "|" DllCall("IsIconic", "ptr", h, "int") "|" DllCall("IsZoomed", "ptr", h, "int")

LogField(line, name) => RegExMatch(line, '"' name '":"?([^",]*)', &m) ? m[1] : ""

TierList(line) {
    s := "", pos := 1
    while pos := RegExMatch(line, '"how":"(\w*)"', &m, pos)
        s .= (s = "" ? "" : ",") (m[1] = "" ? "-" : m[1]), pos += m.Len
    return s
}

; the tooltip's text: from main.ahk's tooltip window when Windows gives it, else from the log line (main.ahk
; writes the text it passed to ToolTip). "" when no tooltip was on the screen at all.
TipOf(r) {
    t := r.tip
    if t = ""
        return ""
    if t = "<shown>" && RegExMatch(r.log, '"tooltip":"((?:[^"\\]|\\.)*)"', &m)
        t := StrReplace(StrReplace(m[1], "\n", "`n"), '\"', '"')
    return t
}

; One restore press and everything about it. want: Map hwnd -> Snapshot it must end as. order: the windows
; that must stand in this stacking order (top first). still: windows that must not change. active: the
; foreground window wanted. hows: the expected match tiers, comma-joined ("" = do not check).
Restore(key, what, want, order, still, active, tipWant, hows := "", extra := "") {
    watch := []
    for h, s in want
        watch.Push(h)
    for h in still
        watch.Push(h)
    before := SnapAll(still)
    r := PressWatch(key, watch)
    Sleep(150)
    bad := ""
    for h, s in want
        if (d := Diff(s, Snapshot(h))) != ""
            bad .= KindOf(h) ": " d "; "
    moved := ""
    for h, s in before
        if (d := Diff(s, Snapshot(h))) != ""
            moved .= KindOf(h) ": " d "; "
    z := ZIndex(), zWhy := ""
    for i, h in order {
        if i > 1 && z[order[i - 1]] > z[h]
            zWhy .= KindOf(order[i - 1]) " below " KindOf(h) "; "
        for o in still
            if z.Has(o) && !DllCall("IsIconic", "ptr", o) && z[o] < z[h]
                zWhy .= KindOf(o) " above " KindOf(h) "; "
    }
    fg := DllCall("GetForegroundWindow", "ptr")
    tip := TipOf(r)
    gotHows := TierList(r.log)
    ok := bad = "" && moved = "" && zWhy = "" && (!active || fg = active) && tip = tipWant && (hows = "" || gotHows = hows)
        && r.ms < 400 && LogField(r.log, "status") = "done"
    TIMES.Push({ms: r.ms, what: what})
    o := {key: "Ctrl+Win+Alt+" key, keyToLastWindowMs: r.ms, inScriptMs: LogField(r.log, "ms"), wrong: bad, othersChanged: moved, zOrder: zWhy = "" ? "ok" : zWhy
        , foreground: KindOf(fg), wantForeground: active ? KindOf(active) : "-", tooltip: tip, how: gotHows, taskbar: LogField(r.log, "taskbar")
        , taskbarMs: LogField(r.log, "taskbarMs")}
    if IsObject(extra)
        for k, v in extra.OwnProps()
            o.%k% := v
    Check(what, ok, o)
    return r
}

; a scramble of `wins` (all restored first): each moved somewhere else at another size, the first one
; maximized, the second minimized, the stacking reversed, `focus` activated at the end
Scramble(wins, focus := 0) {
    wa := WorkAreaOf().wa
    for i, h in wins {
        EnsureRestored(h)
        DllCall("SetWindowPos", "ptr", h, "ptr", 0, "int", wa.l + 29 * i + 5, "int", wa.t + 17 * i + 3
            , "int", wa.w * 45 // 100 + 11 * i, "int", wa.h * 50 // 100 + 7 * i, "uint", 0x0014)
    }
    Sleep(200)
    for h in wins                                 ; reversed: the first ends at the bottom
        ToTop(h)
    if wins.Length >= 1
        WinMaximize(wins[1])
    if wins.Length >= 2
        WinMinimize(wins[2])
    Sleep(400)
    if focus
        Activate(focus)
}

; ================================================================ parts

PartEmpty() {
    try FileDelete(SAVEFILE)
    try FileDelete(SAVEFILE ".bak")
    w := Need(["notepad", "explorer"])
    Place(w[1], 100, 80, 600, 400), Place(w[2], 300, 200, 640, 420)
    Activate(w[2])
    before := SnapAll(w)
    r := PressWatch("F3", w, 600)
    moved := ""
    for h, s in before
        if (d := Diff(s, Snapshot(h))) != ""
            moved .= KindOf(h) ": " d "; "
    tip := TipOf(r)
    Check("L14 empty slot: nothing moves, the tooltip names the save key", moved = "" && tip = "Arrangement 3 is empty. Ctrl+Win+Alt+F7 saves one"
        && LogField(r.log, "status") = "empty" && DllCall("GetForegroundWindow", "ptr") = w[2], {changed: moved, tooltip: tip, tipFromWindow: r.tip, log: SubStr(r.log, 1, 200)})
}

; the windows of the round trip: two snapped halves (the snap keys), four floating, one maximized, one minimized
SetupEight() {
    wa := WorkAreaOf().wa
    w := Need(["notepad", "explorer", "conhost", "regedit", "vscode", "win32", "edge", "calc"])
    Activate(w[1]), PressWatch("Left", [w[1]], 300)            ; Ctrl+Win+Alt+Left: notepad on the left half
    Activate(w[2]), PressWatch("Right", [w[2]], 300)           ; explorer on the right half
    Place(w[3], wa.l + 60, wa.t + 50, 601, 377)
    Place(w[4], wa.l + 300, wa.t + 200, 555, 411)
    Place(w[5], wa.r - 500, wa.t + 120, 640, 480)                ; 140 px past the right edge of the screen
    Place(w[6], wa.l + 170, wa.t + 330, 503, 349)
    Place(w[7], wa.l + 200, wa.t + 90, 700, 500)
    Place(w[8], wa.l + 420, wa.t + 60, 340, 540)
    WinMaximize(w[7]), WinMinimize(w[8])
    Sleep(500)
    for h in [w[6], w[3], w[5], w[7], w[4]]                    ; a known stacking; regedit last: active, on top
        Activate(h)
    return w
}

PartRoundTrip() {
    CloseApps()
    try FileDelete(SAVEFILE)
    w := SetupEight()
    foreign := Stacking().Length - w.Length
    Out({setup: "eight windows", others: foreign})
    stack := Stacking(), saved := SnapAll(stack), active := DllCall("GetForegroundWindow", "ptr")
    ; ---- L8 save
    s0 := FileStamp(SAVEFILE)
    NewLog()
    t0 := PressKey("F5")
    fileMs := -1
    while QPC() - t0 < 1000 {
        if FileStamp(SAVEFILE) != s0 {
            fileMs := Round(QPC() - t0, 1)
            break
        }
        Sleep(1)
    }
    Sleep(300)
    tipWin := TipText()
    lines := NewLog(), line := lines.Length ? lines[lines.Length] : ""
    tip := TipOf({tip: tipWin, log: line})
    moved := ""
    for h, s in saved
        if (d := Diff(s, Snapshot(h))) != ""
            moved .= KindOf(h) ": " d "; "
    f := ReadSaveFile(), fileBad := ""
    if !IsObject(f)
        fileBad := "no file"
    else {
        sl := f.Has("slot 1") ? f["slot 1"] : Map()
        if sl.Get("windows", "") != stack.Length
            fileBad .= "windows=" sl.Get("windows", "") " (want " stack.Length "); "
        act := 0
        for i, h in stack
            if h = active
                act := i
        if sl.Get("active", "") != act
            fileBad .= "active=" sl.Get("active", "") " (want " act "); "
        wa := WorkAreaOf()
        mon := f.Has("slot 1 monitor 1") ? f["slot 1 monitor 1"] : Map()
        if mon.Get("work", "") != wa.wa.l "," wa.wa.t "," wa.wa.w "," wa.wa.h || mon.Get("rect", "") != wa.mon.l "," wa.mon.t "," wa.mon.w "," wa.mon.h
            fileBad .= "monitor " mon.Get("rect", "") " / " mon.Get("work", "") "; "
        for i, h in stack {
            sec := f.Has("slot 1 window " i) ? f["slot 1 window " i] : Map()
            s := saved[h]
            exe := "", title := ""
            try exe := WinGetProcessName("ahk_id " h)
            try title := Trim(WinGetTitle("ahk_id " h))
            exp := Map("exe", exe, "title", title, "class", WinGetClass("ahk_id " h), "state", s.state, "hwnd", Hex(h))
            if s.state = "normal"
                exp["frame"] := s.frame.l "," s.frame.t "," s.frame.w "," s.frame.h
            else
                exp["restore"] := s.normal.l "," s.normal.t "," s.normal.w "," s.normal.h
            for k, v in exp
                if sec.Get(k, "") != v
                    fileBad .= "window " i " " k "=" sec.Get(k, "") " (want " v "); "
        }
    }
    tipWant := "Arrangement 1 saved: " stack.Length " windows"
    Check("L8 save: nothing moves, the file has every window as the harness read it", moved = "" && fileBad = "" && tip = tipWant && fileMs >= 0 && fileMs < 100
        , {changed: moved, file: fileBad, tooltip: tip, keyToFileMs: fileMs, inScriptMs: LogField(line, "ms"), windows: KindsOf(stack)})
    ; ---- L9 scramble, two more windows, F1
    others := Need(["paint", "charmap"])
    Scramble([w[2], w[1], w[3], w[4], w[5], w[6], w[7], w[8]], others[1])
    ; the maximized edge and the minimized calc were changed by Scramble too (restored, moved)
    if DllCall("IsZoomed", "ptr", w[7], "int") || DllCall("IsIconic", "ptr", w[8], "int")
        Check("setup: scramble restores edge and calc", false)
    scrambled := SnapAll(stack)
    order := []
    for h in stack
        if saved[h].state != "minimized"
            order.Push(h)
    hows := ""
    loop stack.Length
        hows .= (A_Index > 1 ? "," : "") "hwnd"
    Restore("F1", "L9 restore: every window back, pixel for pixel, states, stacking, focus", saved, order, others, active
        , "Arrangement 1: all " stack.Length " windows back in place", hows)
    ; ---- L9c control: the same check against the scrambled frames must find differences
    n := 0
    for h, s in scrambled
        if Diff(s, Snapshot(h)) != ""
            n++
    Check("L9c control: the frame check sees the scrambled frames as wrong", n >= stack.Length - 1, {differ: n})
    ; the corners of the two snapped halves are square again (square=1 in the file)
    corners := DwmGetInt(w[1], 33) "," DwmGetInt(w[2], 33)
    Check("L9 the snapped halves have square corners again", corners = "1,1", {corners: corners})
    CloseKind("paint"), CloseKind("charmap")
}

; three arrangements of six windows, then F2, F3, F1
PartSlots() {
    w := Need(["notepad", "explorer", "conhost", "regedit", "vscode", "win32"])
    for k in ["edge", "calc", "paint", "charmap"]
        CloseKind(k)
    wa := WorkAreaOf().wa
    layouts := []
    loop 3 {
        s := A_Index
        for i, h in w {
            col := Mod(i - 1, 3), row := (i - 1) // 3
            if s = 1          ; a 3 x 2 grid of odd sizes
                Place(h, wa.l + col * (wa.w // 3), wa.t + row * (wa.h // 2), wa.w // 3 - 3, wa.h // 2 - 5)
            else if s = 2     ; a cascade
                Place(h, wa.l + 40 * i, wa.t + 30 * i, wa.w // 2 + 13 * i, wa.h // 2 + 3 * i)
            else              ; two columns of three
                Place(h, wa.l + (i <= 3 ? 0 : wa.w // 2), wa.t + Mod(i - 1, 3) * (wa.h // 3), wa.w // 2, wa.h // 3)
        }
        Activate(w[s])
        layouts.Push({saved: SnapAll(w), stack: Stacking(), active: w[s]})
        r := PressWatch("F" (4 + s), w, 400)
        Check("L15 save slot " s, InStr(TipOf(r), "Arrangement " s " saved: " Stacking().Length " windows") = 1, {tooltip: TipOf(r)})
    }
    for s in [2, 3, 1] {
        L := layouts[s]
        Scramble(w, w[6])
        order := []
        for h in L.stack
            order.Push(h)
        Restore("F" s, "L15 restore slot " s, L.saved, order, [], L.active, "Arrangement " s ": all " L.stack.Length " windows back in place")
    }
    ; L20: a held F1 (three auto-repeats, then the release) restores once
    Scramble(w, w[2])
    NewLog()
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
    SendEvent("{F1 down}"), Sleep(300), SendEvent("{F1 down}"), Sleep(40), SendEvent("{F1 down}"), Sleep(40), SendEvent("{F1 down}")
    Sleep(40), SendEvent("{F1 up}")
    SendLevel(0)
    ReleaseModifiers()
    Sleep(800)
    n := NewLog().Length
    bad := ""
    for h, s in layouts[1].saved
        if (d := Diff(s, Snapshot(h))) != ""
            bad .= KindOf(h) ": " d "; "
    Check("L20 a held key restores once", n = 1 && bad = "", {restores: n, wrong: bad})
}

; main.ahk stopped and started again between the save and the restore
PartRestart() {
    w := Need(["notepad", "explorer", "conhost", "regedit", "vscode", "win32"])
    wa := WorkAreaOf().wa
    for i, h in w
        Place(h, wa.l + 23 * i, wa.t + 19 * i, wa.w // 2 - 7 * i, wa.h // 2 + 9 * i)
    Activate(w[3])
    saved := SnapAll(w), stack := Stacking()
    PressWatch("F5", w, 400)
    oldPid := MAIN_PID
    EnvSet("SNAP_PICKER_LOG", OUTDIR "\picker.jsonl"), EnvSet("SNAP_SPLIT_LOG", OUTDIR "\split.jsonl")
    EnvSet("SNAP_SAVE_LOG", SAVELOG), EnvSet("SNAP_SAVE_FILE", SAVEFILE)
    Run('"' A_AhkPath '" C:\ahk-gordon\main.ahk')
    t0 := A_TickCount
    loop {
        Sleep(200)
        FindMain()
    } until MAIN && MAIN_PID != oldPid || A_TickCount - t0 > 8000
    Sleep(1500)
    FindMain()
    Check("L16 setup: main.ahk restarted", MAIN && MAIN_PID != oldPid, {oldPid: oldPid, newPid: MAIN_PID})
    Scramble(w, w[5])
    hows := ""
    loop stack.Length
        hows .= (A_Index > 1 ? "," : "") "hwnd"
    Restore("F1", "L16a restore after a restart of main.ahk: the slot from the file, matched by handle", saved, stack, [], w[3]
        , "Arrangement 1: all " stack.Length " windows back in place", hows)
}

; the handles removed from the file; windows of one program renamed since the save
PartTitles() {
    w := Need(["notepad", "explorer", "conhost"])
    wa := WorkAreaOf().wa
    mk(title, color) {
        g := Gui("+Resize", title), g.BackColor := color
        g.SetFont("s14 cWhite", "Segoe UI"), g.AddText("x16 y16", title)
        g.Show("w400 h260 NoActivate")
        GUIS.Push(g)
        return g.Hwnd
    }
    g1 := mk("report - draft 2", "1565C0"), g2 := mk("notes - today", "2E7D32"), g3 := mk("zzz alpha", "6A1B9A")
    all := [w[1], w[2], w[3], g1, g2, g3]
    for i, h in all
        Place(h, wa.l + 37 * i, wa.t + 31 * i, 420 + 17 * i, 300 + 11 * i)
    for h in [g3, g1, g2, w[3], w[2], w[1]]                ; notes - today above report - draft 2
        Activate(h)
    saved := SnapAll(all), stack := Stacking()
    r := PressWatch("F6", all, 400)
    text := FileRead(SAVEFILE, "UTF-8")
    text := RegExReplace(text, "m)^(hwnd|pid)=.*\R")
    FileOpen(SAVEFILE, "w", "UTF-8-RAW").Write(text)
    WinSetTitle("report - draft 3", g1), WinSetTitle("notes - monday", g2), WinSetTitle("qqq", g3)
    Scramble(all, w[2])
    ; the expected tier per entry, in the order of the stacking at save time
    hows := ""
    for h in stack
        hows .= (hows = "" ? "" : ",") (h = g1 || h = g2 ? "similar" : h = g3 ? "app" : "title")
    Restore("F2", "L10 restore by title: no handles in the file, renamed windows by closest title, then by program", saved, stack, [], w[1]
        , "Arrangement 2: all " stack.Length " windows back in place", hows)
    for g in GUIS
        try g.Destroy()
    GUIS.Length := 0
}

; two apps of a five-window arrangement closed; four others opened in a known taskbar order
PartFill() {
    CloseApps()
    wa := WorkAreaOf().wa
    A := Need(["notepad", "explorer", "vscode", "conhost", "edge"])
    Place(A[1], wa.l, wa.t, wa.w // 3, wa.h)                         ; notepad: the left third
    Place(A[2], wa.l + wa.w // 3, wa.t, wa.w // 3, wa.h // 2)       ; explorer
    Place(A[3], wa.l + 2 * wa.w // 3, wa.t, wa.w - 2 * wa.w // 3, wa.h)   ; vscode: the right third
    Place(A[4], wa.l + wa.w // 3, wa.t + wa.h // 2, wa.w // 3, wa.h - wa.h // 2)   ; conhost
    Place(A[5], wa.l + wa.w // 4, wa.t + wa.h // 5, wa.w // 2, wa.h // 2)           ; edge, floating on top
    for h in [A[1], A[2], A[3], A[5], A[4]]
        Activate(h)
    saved := SnapAll(A), stack := Stacking()
    others := Stacking().Length - A.Length
    PressWatch("F5", A, 400)
    CloseKind("notepad"), CloseKind("vscode")
    ; the candidates, opened one by one so that their taskbar buttons come in this order (none is pinned)
    C := []
    for k in ["regedit", "win32", "paint", "calc"]
        C.Push(Need([k])[1])
    for i, h in C
        Place(h, wa.l + 50 + 40 * i, wa.t + 40 + 30 * i, 520, 380)
    WinMinimize(C[1]), Sleep(400)
    Activate(C[3])
    extra := Stacking().Length - 3 - C.Length
    Check("L11 setup: no window open but the arrangement's three and the four candidates", extra = 0 && others = 0, {otherWindows: extra, beforeSave: others})
    ; the spots: notepad's (left) gets the first candidate in taskbar order, vscode's the second
    want := Map()
    for h in [A[2], A[4], A[5]]
        want[h] := saved[h]
    want[C[1]] := {h: C[1], state: "normal", frame: saved[A[1]].frame, normal: ""}
    want[C[2]] := {h: C[2], state: "normal", frame: saved[A[3]].frame, normal: ""}
    order := []
    for h in stack
        order.Push(h = A[1] ? C[1] : h = A[3] ? C[2] : h)
    hows := ""
    for h in stack
        hows .= (hows = "" ? "" : ",") (h = A[1] || h = A[3] ? "fill" : "hwnd")
    r := Restore("F1", "L11 two closed apps: their spots filled from the taskbar, left to right", want, order, [C[3], C[4]], A[4]
        , "Arrangement 1: 3 of 5 windows back in place`n2 empty spots filled from the taskbar", hows)
    Check("L11 the taskbar was read", LogField(r.log, "taskbar") = "read", {taskbar: LogField(r.log, "taskbar"), taskbarMs: LogField(r.log, "taskbarMs")})
    ; L12: one candidate left (regedit, now on notepad's spot): one spot filled, one left empty
    CloseKind("win32"), CloseKind("paint"), CloseKind("calc")
    Scramble([A[2], A[4], A[5], C[1]], A[5])
    want := Map()
    for h in [A[2], A[4], A[5]]
        want[h] := saved[h]
    want[C[1]] := {h: C[1], state: "normal", frame: saved[A[1]].frame, normal: ""}
    order := []
    for h in stack
        if h != A[3]
            order.Push(h = A[1] ? C[1] : h)
    hows := ""
    for h in stack
        hows .= (hows = "" ? "" : ",") (h = A[1] ? "fill" : h = A[3] ? "-" : "hwnd")
    Restore("F1", "L12 more spots than candidates: one filled, one left empty", want, order, [], A[4]
        , "Arrangement 1: 3 of 5 windows back in place`n1 empty spot filled from the taskbar`n1 spot left empty", hows)
}

PartNone() {
    CloseApps()
    w := Need(["notepad", "explorer"])
    PressWatch("F7", w, 400)
    CloseApps()
    left := ""
    for h in Stacking()
        left .= KindOf(h) " | "
    Check("L13 setup: no ordinary window open", left = "", {open: left})
    r := PressWatch("F3", [], 600)
    tip := TipOf(r)
    Check("L13 none of its windows open: nothing to do, the tooltip says so", LogField(r.log, "status") = "none"
        && tip = "Arrangement 3: none of its windows are open", {tooltip: tip, log: SubStr(r.log, 1, 200)})
}

; a window of the arrangement stops answering (stall.ahk): it is not moved, also not after it answers again;
; the others are restored; the tooltip counts it
PartHung() {
    w := Need(["notepad", "explorer"])
    wa := WorkAreaOf().wa
    Place(w[1], wa.l + 40, wa.t + 30, 600, 420), Place(w[2], wa.l + 500, wa.t + 200, 640, 450)
    old := Map(), t0 := A_TickCount
    loop {                                        ; a stall window of an earlier run still open: let it go first
        old.Clear()
        for e in ReadRegistry()
            if e.kind = "stall"
                old[e.hwnd] := 1
        if !old.Count || A_TickCount - t0 > 20000
            break
        Sleep(200)
    }
    try FileDelete("C:\ahk-gordon\run\stall.started")
    Run('"' A_AhkPath '" "' A_ScriptDir '\stall.ahk" linger=6000')
    st := 0, t0 := A_TickCount
    while !st && A_TickCount - t0 < 3000 {
        for e in ReadRegistry()
            if e.kind = "stall" && !old.Has(e.hwnd) && WinExist("ahk_id " e.hwnd)
                st := e.hwnd
        Sleep(10)
    }
    if !Check("L18 setup: stall window open", st)
        return
    Activate(w[1])
    stack := Stacking(), saved := SnapAll(stack)
    PressKey("F5"), Sleep(120)
    ; moved while it still answers, so that a restore that moved it would show
    DllCall("SetWindowPos", "ptr", st, "ptr", 0, "int", wa.l + 700, "int", wa.t + 380, "int", 0, "int", 0, "uint", 0x0015)
    moved := Snapshot(st)
    while !FileExist("C:\ahk-gordon\run\stall.started") && A_TickCount - t0 < 5000
        Sleep(20)
    Sleep(150)
    hung := !DllCall("SendMessageTimeoutW", "ptr", st, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 100, "ptr*", &dummy := 0, "ptr")
    Check("L18 setup: saved while answering, then moved, now not answering", hung && Diff(saved[st], moved) != "" && FileExist(SAVEFILE))
    Scramble([w[2], w[1]], w[2])
    want := Map()
    for h in stack
        if h != st
            want[h] := saved[h]
    order := []
    for h in stack
        if h != st
            order.Push(h)
    hows := ""
    for h in stack
        hows .= (hows = "" ? "" : ",") "hwnd"
    Restore("F1", "L18a a window that does not answer is not moved, the others are restored", want, order, [], w[1]
        , "Arrangement 1: " (stack.Length - 1) " of " stack.Length " windows back in place`n1 window could not be moved", hows)
    ; after the stall: it answers again and is still where it was moved to
    while WinExist("ahk_id " st) && A_TickCount - t0 < 16000 && !DllCall("SendMessageTimeoutW", "ptr", st, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 100, "ptr*", &dummy := 0, "ptr")
        Sleep(100)
    Sleep(600)
    after := WinExist("ahk_id " st) ? Snapshot(st) : ""
    Check("L18a the hung window was never moved (checked after it answers again)", IsObject(after) && Diff(moved, after) = ""
        , {after: IsObject(after) ? RectStr(after.frame) : "closed", want: RectStr(moved.frame)})
    while WinExist("ahk_id " st) && A_TickCount - t0 < 25000
        Sleep(100)
}

; the picker panel open: a restore key closes it and restores; a save key closes it and never saves it
PartPicker() {
    FindMain()                                    ; after a restart of main.ahk its panel may be newer than MAIN
    if !PANEL {
        Check("L21 setup: the picker panel of main.ahk", false)
        return
    }
    w := Need(["notepad", "explorer"])
    wa := WorkAreaOf().wa
    Place(w[1], wa.l + 60, wa.t + 40, 620, 430), Place(w[2], wa.l + 420, wa.t + 160, 660, 470)
    Activate(w[2])
    saved := SnapAll(w), stack := Stacking()
    OpenPicker() {
        SendLevel(1)
        SendEvent("{Ctrl down}"), Sleep(15), SendEvent("{LWin down}"), Sleep(15), SendEvent("{Alt down}"), Sleep(15)
        SendEvent("{Space down}{Space up}")
        SendLevel(0)
        SetTimer(ReleaseModifiers, -90)
        t := QPC()
        while QPC() - t < 1000 && !(DllCall("IsWindowVisible", "ptr", PANEL) && RectOf(PANEL).l > -20000)
            Sleep(10)
        Sleep(300)
        return DllCall("GetForegroundWindow", "ptr") = PANEL
    }
    PanelOpen() => DllCall("IsWindowVisible", "ptr", PANEL) && RectOf(PANEL).l > -20000
    Check("L21 setup: the panel is open and active (before F5)", OpenPicker())
    r := PressWatch("F5", w, 500)
    f := ReadSaveFile(), n := IsObject(f) && f.Has("slot 1") ? f["slot 1"].Get("windows", "") : ""
    panelSaved := false
    if IsObject(f)
        loop Integer(n = "" ? 0 : n)
            if f.Has("slot 1 window " A_Index) && f["slot 1 window " A_Index].Get("hwnd", "") = Hex(PANEL)
                panelSaved := true
    Check("L21 F5 with the panel open: the panel closes and is not saved", !PanelOpen() && n = stack.Length && !panelSaved
        , {windows: n, want: stack.Length, panelSaved: panelSaved, tooltip: TipOf(r)})
    Scramble(w, w[1])
    Check("L21 setup: the panel is open and active (before F1)", OpenPicker())
    Restore("F1", "L21 F1 with the panel open: the panel closes, the arrangement is restored", saved, stack, [], w[2]
        , "Arrangement 1: all " stack.Length " windows back in place")
    Check("L21 the panel is closed", !PanelOpen())
}

; the README's pictures over the real wallpaper: saved, scrambled, restored, two apps closed and filled.
; Notepad, not Edge: the test Edge runs under a profile of its own and gets a second taskbar button beside
; the pinned one. Notepad brings back the tabs it had, so a new blank tab is opened in it (Ctrl+N). The
; windows are activated by a click, not WinActivate: a SetForegroundWindow that Windows refuses leaves the
; taskbar button red ("wants attention").
; Before each picture the pointer goes into the screen's bottom-right corner (the VM draws it into the
; picture), after the tooltip came up next to it.
PartShots() {
    CloseApps()
    try FileDelete(SAVEFILE)
    wa := WorkAreaOf().wa
    X(pct) => wa.l + wa.w * pct // 100
    Y(pct) => wa.t + wa.h * pct // 100
    w := Need(["vscode", "explorer", "conhost", "notepad", "calc", "charmap"])
    vscode := w[1], explorer := w[2], conhost := w[3], notepad := w[4], calc := w[5], charmap := w[6]
    ClickActivate(notepad, "body"), CloseBlankTabs(notepad)
    SendEvent("^n"), Sleep(500)                                             ; a blank tab, not what other tests left
    Activate(vscode), PressWatch("Left", [vscode], 300)                     ; Ctrl+Win+Alt+Left: left half
    Activate(explorer), PressWatch("i", [explorer], 300)                    ; top-right quarter
    Place(conhost, X(67), Y(62), wa.w * 29 // 100, wa.h * 34 // 100)       ; floating, bottom right
    Place(notepad, X(29), Y(64), wa.w * 37 // 100, wa.h * 33 // 100)       ; wide enough for its two tabs
    Place(calc, X(3), Y(30), 330, 490)
    EnsureRestored(charmap), WinMove(X(32), Y(4), , , charmap)              ; fixed size: only moved
    for h in [conhost, notepad, charmap, calc]
        ClickActivate(h, h = notepad ? "body" : "caption")
    ; Calculator's button is red from its start (apps.ahk opened it in the background), also after a click.
    ; What cleared it in every run is what a restore does: minimized, shown without activation, then
    ; activated with attached input (WinRestore activates, Windows refuses it, and the button flashes again)
    WinMinimize(calc), Sleep(400), DllCall("ShowWindow", "ptr", calc, "int", 4), Sleep(400)   ; SW_SHOWNOACTIVATE
    AttachedActivate(calc), Sleep(300)
    Shot(name, key := "") {
        ClosePopups()
        StopFlashing()
        ParkMouse()
        Sleep(300)
        if key != ""
            PressKey(key)
        Sleep(700)
        MouseMove(A_ScreenWidth - 1, A_ScreenHeight - 1, 0)                 ; the tooltip stays where it came up
        ClosePopups()
        StopFlashing()
        Sleep(400)
        SaveScreenPng(OUTDIR "\" name)
    }
    Shot("arrangement-1-saved.png", "F5")
    Sleep(2600)
    ; moved apart so that each one can be told: Explorer maximized at the back, Calculator minimized
    WinMaximize(explorer), Sleep(300)
    Place(vscode, X(44), Y(5), wa.w * 47 // 100, wa.h * 53 // 100)
    Place(conhost, X(5), Y(8), wa.w * 36 // 100, wa.h * 35 // 100)
    Place(notepad, X(6), Y(56), wa.w * 38 // 100, wa.h * 37 // 100)
    WinMove(X(54), Y(40), , , charmap)
    WinMinimize(calc), Sleep(300)
    for h in [vscode, notepad, charmap, conhost]
        ClickActivate(h, h = vscode || h = notepad ? "body" : "caption")
    Shot("arrangement-2-scrambled.png")
    Shot("arrangement-3-restored.png", "F1")
    Sleep(2600)
    ClickActivate(notepad, "body"), CloseBlankTabs(notepad)                  ; Notepad keeps its tabs for next time
    CloseKind("notepad"), CloseKind("calc")
    f := [Need(["regedit"])[1], Need(["win32"])[1]]                          ; regedit's taskbar button left of font viewer's
    for i, h in f
        Place(h, wa.l + 20 + 30 * i, wa.t + 20 + 30 * i, 600, 420)
    ClickActivate(explorer, "caption", 0.6)
    Shot("arrangement-4-filled.png", "F1")
    Out({shots: "arrangement-1-saved.png arrangement-2-scrambled.png arrangement-3-restored.png arrangement-4-filled.png"})
    Sleep(2600)
}

; activate a window as a user does: raised without activation (so that the click lands on it), then a click
; on its caption at fx of its width, or in the middle of its body (VS Code's caption holds a search box,
; Notepad's its tabs; a click in Calculator's body would press a key, in a console's would start a selection)
ClickActivate(h, where := "caption", fx := 0.35) {
    ToTop(h), Sleep(150)
    f := FrameOf(h)
    if where = "body"
        MouseClick("Left", f.l + f.w // 2, f.t + f.h // 2, 1, 0)
    else
        MouseClick("Left", f.l + Round(f.w * fx), f.t + 12, 1, 0)
    t := A_TickCount
    while DllCall("GetForegroundWindow", "ptr") != h && A_TickCount - t < 1000
        Sleep(20)
    Sleep(80)
    if DllCall("GetForegroundWindow", "ptr") != h
        Check("setup: click-activate " KindOf(h), false, {foreground: KindOf(DllCall("GetForegroundWindow", "ptr"))})
}

; close every empty "Untitled" tab of Notepad (Ctrl+W; an empty tab closes without a question), so that the
; picture's blank tab does not stay in Notepad's session; the others are left alone
CloseBlankTabs(h) {
    loop 12 {
        t := WinGetTitle("ahk_id " h)
        if InStr(t, "Untitled") = 1 && InStr(t, "*") != 1 {
            SendEvent("^w"), Sleep(300)
            if !WinExist("ahk_id " h)
                return
        } else
            SendEvent("^{Tab}"), Sleep(250)
    }
}

; OneDrive's reminders ("Turn On Windows Backup") pop up over the desktop now and then: closed, as its X does
ClosePopups() {
    for h in WinGetList("ahk_exe OneDrive.exe")
        if DllCall("IsWindowVisible", "ptr", h) && (f := FrameOf(h)) && f.w > 100 && f.h > 100
            PostMessage(0x10, 0, 0, , "ahk_id " h)                              ; WM_CLOSE
}

; SetForegroundWindow with this thread's input attached to the foreground window's thread, as the restore
; does it (scripts\windows\snap-save.ahk _ForegroundAttached, written again here)
AttachedActivate(h) {
    fg := DllCall("GetForegroundWindow", "ptr")
    ft := DllCall("GetWindowThreadProcessId", "ptr", fg, "ptr", 0, "uint"), me := DllCall("GetCurrentThreadId", "uint")
    a := ft != me && DllCall("AttachThreadInput", "uint", me, "uint", ft, "int", 1)
    DllCall("SetForegroundWindow", "ptr", h), DllCall("BringWindowToTop", "ptr", h)
    if a
        DllCall("AttachThreadInput", "uint", me, "uint", ft, "int", 0)
}

; FLASHW_STOP on every ordinary window: a taskbar button that "wants attention" is drawn red
StopFlashing() {
    Stop(w) {
        fi := Buffer(32, 0)                                                     ; FLASHWINFO
        NumPut("uint", 32, fi, 0), NumPut("ptr", w, fi, 8), NumPut("uint", 0, fi, 16)
        DllCall("FlashWindowEx", "ptr", fi)
    }
    for h in Stacking() {
        Stop(h)
        try for c in WinGetControlsHwnd("ahk_id " h)                            ; a UWP app's CoreWindow
            Stop(c)
    }
}
