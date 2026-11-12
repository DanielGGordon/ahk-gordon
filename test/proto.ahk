#Requires AutoHotkey v2.0
#SingleInstance Off      ; the resident mode and a second mode run side by side
; proto.ahk -- design-stage PROTOTYPE of the snap algorithm in docs/design.md, plus the experiments
; that settled its open points on the VM. It is evidence, not the library: the builder writes
; lib/snap.ahk from the design and may delete this file once the real tests exist.
;
;   test/vm.sh run proto.ahk time   [kind...]   start state x target: exactness and elapsed ms (DllCall only)
;   test/vm.sh run proto.ahk screen [kind...]   when the ON-SCREEN pixels reach the target rectangle
;   test/vm.sh run proto.ahk force  [kind...]   SWP_NOSENDCHANGING against minimum sizes
;   test/vm.sh run proto.ahk appbar [kind...]   work area shifted by an app bar docked on top / left
;   test/vm.sh run proto.ahk hook   [kind...]   WinEvent move/size hook on a foreign window
;   test/vm.sh run proto.ahk elig               the eligibility rule against every top-level window
;   test/vm.sh run proto.ahk virt   [kind...]   DPI-virtualized windows: bounded nudge search
;   test/vm.sh run proto.ahk odd    [kind...]   odd work area (two app bars): 2x2 and 3x2 gap test
;   test/vm.sh bg  proto.ahk resident           hotkeys Ctrl+Win+Alt+key that snap the active window
;   test/vm.sh run proto.ahk fire   [kind...]   press those hotkeys, time each snap from outside
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
CoordMode("Mouse", "Screen")

mode := A_Args.Length ? A_Args[1] : ""
kinds := []
loop A_Args.Length - 1
    kinds.Push(A_Args[A_Index + 1])
switch mode {
    case "time":   ExpTime(kinds)
    case "screen": ExpScreen(kinds)
    case "force":  ExpForce(kinds)
    case "appbar": ExpAppbar(kinds)
    case "hook":   ExpHook(kinds)
    case "elig":   ExpElig()
    case "virt":   ExpVirt(kinds)
    case "odd":    ExpOdd(kinds)
    case "resident": Resident()
    case "fire":   ExpFire(kinds)
    default:
        Say("usage: proto.ahk time|screen|force|appbar|hook|elig|virt [kind...]")
        ExitApp(2)
}
if mode = "resident"
    return
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(0)

; ================================================================ the prototype

LTRB(l, t, r, b) => {l: l, t: t, r: r, b: b, w: r - l, h: b - t}

; shared cell edges: edge i (0-based) of n equal parts of [start, start+len)
EdgeAt(start, len, n, i) => start + (i * len) // n

CellOf(wa, cols, rows, col, row, cs := 1, rs := 1) => LTRB(EdgeAt(wa.l, wa.w, cols, col - 1), EdgeAt(wa.t, wa.h, rows, row - 1)
    , EdgeAt(wa.l, wa.w, cols, col - 1 + cs), EdgeAt(wa.t, wa.h, rows, row - 1 + rs))

MonOfRect(r) {
    rcb := Buffer(16)
    NumPut("int", r.l, "int", r.t, "int", r.r, "int", r.b, rcb)
    hmon := DllCall("MonitorFromRect", "ptr", rcb, "uint", 2, "ptr")
    mi := Buffer(40, 0), NumPut("uint", 40, mi)
    DllCall("GetMonitorInfoW", "ptr", hmon, "ptr", mi)
    return {mon: LTRB(NumGet(mi, 4, "int"), NumGet(mi, 8, "int"), NumGet(mi, 12, "int"), NumGet(mi, 16, "int"))
        , wa: LTRB(NumGet(mi, 20, "int"), NumGet(mi, 24, "int"), NumGet(mi, 28, "int"), NumGet(mi, 32, "int"))}
}

; where the frame of a window of size fw x fh goes when it cannot be the cell
AnchorIn(tgt, fw, fh, wa) {
    x := tgt.l, y := tgt.t
    if tgt.r = wa.r && tgt.l != wa.l
        x := tgt.r - fw
    if tgt.b = wa.b && tgt.t != wa.t
        y := tgt.b - fh
    return {x: Max(x, wa.l), y: Max(y, wa.t)}
}

; SetWindowPlacement: leave minimized / maximized / arranged and land the normal rectangle on the target.
; showCmd 4 = SW_SHOWNOACTIVATE, 1 = SW_SHOWNORMAL (activates).
PlaceNormal(hwnd, tgt, ins, exstyle, sizable, showCmd := 4) {
    m := MonOfRect(tgt)
    dx := 0, dy := 0
    if !(exstyle & 0x80)          ; workspace coordinates unless WS_EX_TOOLWINDOW
        dx := m.wa.l - m.mon.l, dy := m.wa.t - m.mon.t
    wp := Buffer(44, 0), NumPut("uint", 44, wp)
    DllCall("GetWindowPlacement", "ptr", hwnd, "ptr", wp)
    l := tgt.l - ins.l, t := tgt.t - ins.t, r := tgt.r + ins.r, b := tgt.b + ins.b
    if !sizable {
        ow := NumGet(wp, 36, "int") - NumGet(wp, 28, "int"), oh := NumGet(wp, 40, "int") - NumGet(wp, 32, "int")
        p := AnchorIn(tgt, ow - ins.l - ins.r, oh - ins.t - ins.b, m.wa)
        l := p.x - ins.l, t := p.y - ins.t, r := l + ow, b := t + oh
    }
    NumPut("uint", 0, wp, 4), NumPut("uint", showCmd, wp, 8)
    NumPut("int", l - dx, "int", t - dy, "int", r - dx, "int", b - dy, wp, 28)
    return DllCall("SetWindowPlacement", "ptr", hwnd, "ptr", wp)
}

; The prototype snap. tgt = wanted visible frame. Returns {status, passes, steps, frame, tProbe, tState, ms}.
PSnap(hwnd, tgt, showCmd := 4, noTrans := false) {
    t0 := QPC()
    res := {status: "ok", passes: 0, steps: "", tProbe: 0, tState: 0, ms: 0, frame: 0}
    old := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
    try {
        if !DllCall("SendMessageTimeoutW", "ptr", hwnd, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 200, "ptr*", &reply := 0, "ptr") {
            res.status := "busy"
            return res
        }
        res.tProbe := Round(QPC() - t0, 2)
        style := DllCall("GetWindowLongPtrW", "ptr", hwnd, "int", -16, "ptr")
        ex := DllCall("GetWindowLongPtrW", "ptr", hwnd, "int", -20, "ptr")
        sizable := (style & 0x40000) != 0
        wa := MonOfRect(tgt).wa
        iconic := DllCall("IsIconic", "ptr", hwnd, "int"), zoomed := DllCall("IsZoomed", "ptr", hwnd, "int"), arranged := 0
        try arranged := DllCall("IsWindowArranged", "ptr", hwnd, "int")
        if iconic || zoomed || arranged {
            ins := iconic ? {l: 0, t: 0, r: 0, b: 0} : InsetsOf(hwnd)
            if zoomed
                ins.t := 0
            if noTrans
                DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 3, "int*", 1, "uint", 4, "int")
            PlaceNormal(hwnd, tgt, ins, ex, sizable, showCmd)
            if noTrans
                DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 3, "int*", 0, "uint", 4, "int")
            res.steps .= (iconic ? "min" : zoomed ? "max" : "arr") ">normal "
        }
        res.tState := Round(QPC() - t0, 2)
        loop 3 {
            ins := InsetsOf(hwnd), rc := RectOf(hwnd), fr := FrameOf(hwnd)
            if sizable
                want := LTRB(tgt.l - ins.l, tgt.t - ins.t, tgt.r + ins.r, tgt.b + ins.b)
            else {
                p := AnchorIn(tgt, fr.w, fr.h, wa)
                want := LTRB(p.x - ins.l, p.y - ins.t, p.x - ins.l + rc.w, p.y - ins.t + rc.h)
            }
            if RectEq(rc, want)
                break
            ok := DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", want.l, "int", want.t, "int", want.w, "int", want.h
                , "uint", 0x0214 | (sizable ? 0 : 1))
            if !ok {
                res.status := A_LastError = 5 ? "access-denied" : "failed:" A_LastError
                break
            }
            res.passes++
            ins2 := InsetsOf(hwnd)
            if RectEq(FrameOf(hwnd), tgt) || InsStr(ins2) = InsStr(ins)
                break
        }
        fr := FrameOf(hwnd)
        if res.status = "ok" && !RectEq(fr, tgt) {
            res.status := sizable ? "size-limit" : "fixed-size"
            ins := InsetsOf(hwnd)
            p := AnchorIn(tgt, fr.w, fr.h, wa)
            if fr.l != p.x || fr.t != p.y {
                DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", p.x - ins.l, "int", p.y - ins.t, "int", 0, "int", 0, "uint", 0x0215)
                res.steps .= "anchor "
                fr := FrameOf(hwnd)
            }
        }
        res.frame := fr
    } finally {
        DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
        res.ms := Round(QPC() - t0, 2)
    }
    return res
}

; ================================================================ helpers for the experiments

PrepState(hwnd, state) {
    EnsureRestored(hwnd)
    MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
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
    }
    Sleep(150)
    return {arranged: IsArranged(hwnd), minmax: WinGetMinMax(hwnd)}
}

; ================================================================ time

ExpTime(kinds) {
    wa := WorkAreaOf().wa
    T := Map("left-half", CellOf(wa, 2, 1, 1, 1), "right-half", CellOf(wa, 2, 1, 2, 1), "mid-third", CellOf(wa, 3, 1, 2, 1)
        , "br-sixth", CellOf(wa, 3, 2, 3, 2), "tr-quarter", CellOf(wa, 2, 2, 2, 1), "right-third", CellOf(wa, 3, 1, 3, 1))
    plan := [["floating", "left-half"], ["floating", "mid-third"], ["floating", "br-sixth"], ["floating", "right-third"]
        , ["maximized", "left-half"], ["arranged", "right-half"], ["minimized", "left-half"], ["min-from-max", "tr-quarter"]]
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        for sc in plan {
            pre := PrepState(hwnd, sc[1])
            tgt := T[sc[2]]
            fg0 := WinExist("A")
            r := PSnap(hwnd, tgt)
            atReturn := FrameOf(hwnd)
            tr := Trace(hwnd, 500, 2)
            fin := FrameOf(hwnd)
            Out({kind: e.kind, state: sc[1], pre: pre.minmax "/" pre.arranged, target: sc[2], cell: RectStr(tgt), status: r.status, ms: r.ms
                , tProbe: r.tProbe, tState: r.tState, passes: r.passes, steps: r.steps, frame: RectStr(fin), err: InsStr(RectErr(fin, tgt))
                , finalAtReturn: RectEq(atReturn, fin), lateChanges: tr.Length - 1, arrangedAfter: IsArranged(hwnd)
                , minmaxAfter: WinGetMinMax(hwnd), fgChanged: WinExist("A") != fg0})
        }
        EnsureRestored(hwnd)
        MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
    }
}

; ================================================================ screen

; All four edges of tgt are on screen with backdrop outside: 12 backdrop pixels outside, a window pixel on the edge.
; One BitBlt per sample (each screen BitBlt waits for a DWM frame, about 16 ms).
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

ExpScreen(kinds) {
    wa := WorkAreaOf().wa
    tgt := LTRB(wa.l + 300, wa.t + 100, wa.l + 940, wa.t + 620)
    EnsureBackdrop()
    for e in ReadRegistry(["gui-ontop"])          ; a topmost window would sit above the backdrop
        WinMinimize(e.hwnd)
    ; state, showCmd for SetWindowPlacement, DWMWA_TRANSITIONS_FORCEDISABLED around it
    variants := [["floating", 4, false], ["maximized", 4, false], ["maximized", 4, true], ["arranged", 4, false], ["arranged", 4, true]
        , ["minimized", 1, false], ["minimized", 1, true], ["min-from-max", 1, true]]
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        for v in variants {
            EnsureRestored(hwnd)
            RaiseOverBackdrop([hwnd], true)
            pre := PrepState(hwnd, v[1])
            if !InStr(v[1], "min")
                RaiseOverBackdrop([hwnd], true)
            Sleep(500)
            t0 := QPC()
            r := PSnap(hwnd, tgt, v[2], v[3])
            tRet := QPC() - t0
            samples := 0, firstOk := -1, lastBad := -1, seq := "", prev := ""
            loop {
                st := EdgesOnScreen(tgt)
                ms := QPC() - t0
                samples++
                if st = "LRTB" {
                    if firstOk < 0
                        firstOk := ms
                } else
                    lastBad := ms, firstOk := -1
                if st != prev || samples = 1
                    seq .= Round(ms) ":" st " "
                prev := st
                if ms > 900
                    break
            }
            Out({kind: e.kind, state: v[1], showCmd: v[2], noTransitions: v[3], status: r.status, err: InsStr(RectErr(FrameOf(hwnd), tgt))
                , apiMs: Round(tRet, 1), screenMs: firstOk < 0 ? "never" : Round(firstOk, 1), lastBadMs: Round(lastBad, 1)
                , samples: samples, seq: seq, active: WinExist("A") = hwnd})
        }
        EnsureRestored(hwnd)
    }
    for e in ReadRegistry(["gui-ontop"])
        WinRestore(e.hwnd)
}

; ================================================================ force (SWP_NOSENDCHANGING)

ExpForce(kinds) {
    for e in ReadRegistry(["gui-ontop"])          ; a topmost window would hide the screenshots
        WinMinimize(e.hwnd)
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        EnsureRestored(hwnd)
        tgt := LTRB(200, 100, 500, 300)
        ins := InsetsOf(hwnd)
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", tgt.l - ins.l, "int", tgt.t - ins.t, "int", tgt.w + ins.l + ins.r
            , "int", tgt.h + ins.t + ins.b, "uint", 0x0214)
        a := FrameOf(hwnd)
        ins := InsetsOf(hwnd)
        t0 := QPC()
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", tgt.l - ins.l, "int", tgt.t - ins.t, "int", tgt.w + ins.l + ins.r
            , "int", tgt.h + ins.t + ins.b, "uint", 0x0614)
        ms := QPC() - t0
        b := FrameOf(hwnd)
        tr := Trace(hwnd, 800, 3)
        c := FrameOf(hwnd)
        RaiseOverBackdrop([hwnd], true)
        Sleep(500)
        DirCreate("C:\ahk-gordon\out")
        SaveScreenPng("C:\ahk-gordon\out\force-" e.kind ".png", 180, 80, 560, 560)
        Out({kind: e.kind, asked: "300x200", normal: a.w "x" a.h, forced: b.w "x" b.h, forcedMs: Round(ms, 1), after800ms: c.w "x" c.h
            , lateChanges: tr.Length - 1, client: RectStr(ClientOf(hwnd))})
        MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
    }
}

; ================================================================ appbar

ExpAppbar(kinds) {
    if !kinds.Length
        kinds := ["notepad", "explorer", "gui-resize", "gui-tool-resize"]
    Out({workAreaBefore: RectStr(WorkAreaOf().wa)})
    for edge in [1, 0] {                 ; ABE_TOP, ABE_LEFT
        bar := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale", "ahkg-appbar")
        bar.BackColor := "303030"
        bar.Show("x0 y0 w100 h100 NoActivate")
        abd := Buffer(48, 0)
        NumPut("uint", 48, abd, 0), NumPut("ptr", bar.Hwnd, abd, 8), NumPut("uint", 0x8001, abd, 16)
        DllCall("shell32\SHAppBarMessage", "uint", 0, "ptr", abd, "uptr")           ; ABM_NEW
        mon := WorkAreaOf().mon
        NumPut("uint", edge, abd, 20)
        if edge = 1
            NumPut("int", mon.l, "int", mon.t, "int", mon.r, "int", mon.t + 40, abd, 24)
        else
            NumPut("int", mon.l, "int", mon.t, "int", mon.l + 60, "int", mon.b, abd, 24)
        DllCall("shell32\SHAppBarMessage", "uint", 2, "ptr", abd, "uptr")           ; ABM_QUERYPOS
        DllCall("shell32\SHAppBarMessage", "uint", 3, "ptr", abd, "uptr")           ; ABM_SETPOS
        bl := NumGet(abd, 24, "int"), bt := NumGet(abd, 28, "int"), br := NumGet(abd, 32, "int"), bb := NumGet(abd, 36, "int")
        WinMove(bl, bt, br - bl, bb - bt, bar.Hwnd)
        Sleep(800)
        m := WorkAreaOf()
        wa := m.wa
        Out({edge: edge = 1 ? "top" : "left", bar: bl "," bt " " (br - bl) "x" (bb - bt), workArea: RectStr(wa), monitor: RectStr(m.mon)})
        for e in ReadRegistry(kinds) {
            for sc in [["floating", CellOf(wa, 2, 1, 1, 1)], ["maximized", CellOf(wa, 2, 2, 1, 1)], ["arranged", CellOf(wa, 3, 1, 3, 1)], ["minimized", CellOf(wa, 2, 2, 2, 2)]] {
                pre := PrepState(e.hwnd, sc[1])
                r := PSnap(e.hwnd, sc[2])
                Sleep(300)
                fin := FrameOf(e.hwnd)
                Out({edge: edge = 1 ? "top" : "left", kind: e.kind, state: sc[1], pre: pre.minmax "/" pre.arranged, cell: RectStr(sc[2]), frame: RectStr(fin)
                    , err: InsStr(RectErr(fin, sc[2])), status: r.status, ms: r.ms, passes: r.passes, steps: r.steps})
            }
            EnsureRestored(e.hwnd)
        }
        DllCall("shell32\SHAppBarMessage", "uint", 1, "ptr", abd, "uptr")           ; ABM_REMOVE
        bar.Destroy()
        Sleep(800)
    }
    Out({workAreaAfter: RectStr(WorkAreaOf().wa)})
    for e in ReadRegistry(kinds)
        MoveFrame(e.hwnd, 170, 90, 720, 520, 1, 40, 600)
}

; ================================================================ hook

ExpHook(kinds) {
    global HookLog := []
    if !kinds.Length
        kinds := ["regedit", "notepad", "gui-resize"]
    cb := CallbackCreate(HookProc, "F", 7)
    hk := DllCall("SetWinEventHook", "uint", 0x000A, "uint", 0x000B, "ptr", 0, "ptr", cb, "uint", 0, "uint", 0, "uint", 0, "ptr")
    Out({hook: hk != 0})
    wa := WorkAreaOf().wa
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        EnsureRestored(hwnd)
        tgt := CellOf(wa, 2, 1, 1, 1)
        DwmSetInt(hwnd, 33, 1)
        PSnap(hwnd, tgt)
        WinActivate(hwnd), WinWaitActive(hwnd, , 2)
        Sleep(300)
        HookLog := []
        fr := FrameOf(hwnd)
        ; drag by the title bar: 260 px left of the right edge clears the caption buttons
        t0 := QPC()
        SendEvent("{Click " (fr.r - 260) " " (fr.t + 14) " Down}")
        Sleep(80)
        MouseMove(fr.r - 200, fr.t + 60, 8)
        MouseMove(fr.r - 100, fr.t + 120, 8)
        Sleep(80)
        SendEvent("{Click Up}")
        Sleep(400)
        after := FrameOf(hwnd)
        evs := ""
        for ev in HookLog
            evs .= (ev.event = 0x0A ? "START" : "END") "@" Round(ev.ms - t0) (ev.hwnd = hwnd ? "" : "(other " Format("0x{:X}", ev.hwnd) ")") " "
        Out({kind: e.kind, test: "mouse-drag", before: RectStr(fr), after: RectStr(after), moved: !RectEq(fr, after), events: evs})
        ; Windows' own snap on the same window: does it raise move/size events?
        HookLog := []
        t0 := QPC()
        SendEvent("#{Right}")
        Sleep(900)
        SendEvent("{Esc}")
        Sleep(300)
        evs := ""
        for ev in HookLog
            evs .= (ev.event = 0x0A ? "START" : "END") "@" Round(ev.ms - t0) " "
        Out({kind: e.kind, test: "win+right", frame: RectStr(FrameOf(hwnd)), arranged: IsArranged(hwnd), events: evs, corner33: DwmGetInt(hwnd, 33)})
        DwmSetInt(hwnd, 33, 0)
        EnsureRestored(hwnd)
        MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
    }
    DllCall("UnhookWinEvent", "ptr", hk)
    CallbackFree(cb)
}

HookProc(hook, event, hwnd, idObject, idChild, thread, time) {
    global HookLog
    HookLog.Push({event: event, hwnd: hwnd, obj: idObject, ms: QPC()})
}

; ================================================================ eligibility

Elig(hwnd) {
    static shell := Map("Progman", 1, "WorkerW", 1, "Shell_TrayWnd", 1, "Shell_SecondaryTrayWnd", 1)
    if !DllCall("IsWindow", "ptr", hwnd)
        return "no-window"
    cls := WinGetClass(hwnd)
    if shell.Has(cls) || hwnd = DllCall("GetDesktopWindow", "ptr") || hwnd = DllCall("GetShellWindow", "ptr")
        return "shell"
    style := DllCall("GetWindowLongPtrW", "ptr", hwnd, "int", -16, "ptr")
    if !(style & 0x10000000)
        return "hidden"
    if style & 0x40000000
        return "child"
    if DwmGetInt(hwnd, 14) != 0
        return "cloaked"
    if !(style & 0x40000) && (style & 0xC00000) != 0xC00000
        return "no-frame"
    return (style & 0x40000) ? "ok" : "ok-fixed-size"
}

ExpElig() {
    reg := Map()
    for e in ReadRegistry()
        reg[e.hwnd] := e.kind
    DetectHiddenWindows(true)
    all := WinGetList()
    DetectHiddenWindows(false)
    counts := Map()
    for hwnd in all {
        v := Elig(hwnd)
        counts[v] := (counts.Has(v) ? counts[v] : 0) + 1
        vis := DllCall("IsWindowVisible", "ptr", hwnd)
        if vis || reg.Has(hwnd)
            Out({verdict: v, kind: reg.Has(hwnd) ? reg[hwnd] : "", class: SafeGet(() => WinGetClass(hwnd)), exe: SafeGet(() => WinGetProcessName(hwnd))
                , title: SubStr(SafeGet(() => WinGetTitle(hwnd)), 1, 30), style: Format("0x{:08X}", WinGetStyle(hwnd)), ex: Format("0x{:08X}", WinGetExStyle(hwnd))
                , cloaked: DwmGetInt(hwnd, 14), rect: RectStr(RectOf(hwnd))})
    }
    Out({counts: counts, total: all.Length})
    ; what is "the active window" when the user is on the desktop, the taskbar, the Start menu
    try WinActivate("ahk_class Progman")
    Sleep(400)
    a := WinExist("A")
    Out({after: "activate desktop", activeClass: a ? WinGetClass(a) : "none", verdict: a ? Elig(a) : "no-window"})
    try WinActivate("ahk_class Shell_TrayWnd")
    Sleep(400)
    a := WinExist("A")
    Out({after: "activate taskbar", activeClass: a ? WinGetClass(a) : "none", verdict: a ? Elig(a) : "no-window"})
    SendEvent("{LWin}")
    Sleep(1500)
    a := WinExist("A")
    Out({after: "Start menu open", activeClass: a ? WinGetClass(a) : "none", exe: a ? SafeGet(() => WinGetProcessName(a)) : "", verdict: a ? Elig(a) : "no-window"
        , style: a ? Format("0x{:08X}", WinGetStyle(a)) : ""})
    SendEvent("{Esc}")
    Sleep(600)
    SendEvent("#{Tab}")
    Sleep(1500)
    a := WinExist("A")
    Out({after: "Task View open", activeClass: a ? WinGetClass(a) : "none", exe: a ? SafeGet(() => WinGetProcessName(a)) : "", verdict: a ? Elig(a) : "no-window"
        , style: a ? Format("0x{:08X}", WinGetStyle(a)) : ""})
    SendEvent("{Esc}")
    Sleep(600)
}

; ================================================================ virtualized windows

; cost of a frame against its cell: a gap on an inner edge or a spill over a work-area edge costs 3 per pixel,
; an overlap on an inner edge or a gap at a work-area edge costs 1 per pixel.
EdgeCost(fr, tgt, wa) {
    e := RectErr(fr, tgt)            ; positive = sticks out past the cell
    c := 0
    for side in ["l", "t", "r", "b"] {
        v := e.%side%
        outer := (side = "l" && tgt.l = wa.l) || (side = "t" && tgt.t = wa.t) || (side = "r" && tgt.r = wa.r) || (side = "b" && tgt.b = wa.b)
        if v > 0
            c += v * (outer ? 3 : 1)
        else if v < 0
            c += -v * (outer ? 1 : 3)
    }
    return c
}

; cost of one axis only: side names "l","r" or "t","b"
AxisCost(fr, tgt, wa, lo, hi) {
    e := RectErr(fr, tgt), c := 0
    for side in [lo, hi] {
        v := e.%side%
        outer := tgt.%side% = wa.%side%
        if v > 0
            c += v * (outer ? 3 : 1)
        else if v < 0
            c += -v * (outer ? 1 : 3)
    }
    return c
}

; Search used for DPI-virtualized windows only. Candidate k moves the requested low edge by D[k][1] and the high
; edge by D[k][2] on BOTH axes at once; the best candidate is kept per axis; stop as soon as both axes cost 0.
ExpVirt(kinds) {
    static D := [[0, 0], [0, 1], [-1, 0], [-1, 1], [1, 0], [0, -1], [1, 1], [-1, -1], [1, -1]]
    wa := WorkAreaOf().wa
    mdpi := 0
    DllCall("shcore\GetDpiForMonitor", "ptr", WorkAreaOf().hmon, "int", 0, "uint*", &mdpi, "uint*", &ydpi := 0)
    cells := [["left-half", CellOf(wa, 2, 1, 1, 1)], ["mid-third", CellOf(wa, 3, 1, 2, 1)], ["br-sixth", CellOf(wa, 3, 2, 3, 2)]
        , ["tl-quarter", CellOf(wa, 2, 2, 1, 1)], ["right-third", CellOf(wa, 3, 1, 3, 1)], ["bottom-half", CellOf(wa, 1, 2, 1, 2)]
        , ["mid-sixth", CellOf(wa, 3, 2, 2, 1)], ["left-2/3", CellOf(wa, 3, 1, 1, 1, 2)]]
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        wdpi := DllCall("GetDpiForWindow", "ptr", hwnd, "uint")
        for c in cells {
            EnsureRestored(hwnd)
            MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
            tgt := c[2]
            t0 := QPC()
            ins := InsetsOf(hwnd)
            base := LTRB(tgt.l - ins.l, tgt.t - ins.t, tgt.r + ins.r, tgt.b + ins.b)
            bestX := 1, bestY := 1, costX := 1e9, costY := 1e9, calls := 0, hist := "", last := 0
            for k, cand in D {
                if costX = 0 && costY = 0
                    break
                kx := costX = 0 ? bestX : k, ky := costY = 0 ? bestY : k
                DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", base.l + D[kx][1], "int", base.t + D[ky][1]
                    , "int", base.w - D[kx][1] + D[kx][2], "int", base.h - D[ky][1] + D[ky][2], "uint", 0x0214)
                calls++, last := k
                fr := FrameOf(hwnd)
                cx := AxisCost(fr, tgt, wa, "l", "r"), cy := AxisCost(fr, tgt, wa, "t", "b")
                hist .= InsStr(RectErr(fr, tgt)) " "
                if kx = k && cx < costX
                    costX := cx, bestX := k
                if ky = k && cy < costY
                    costY := cy, bestY := k
            }
            if !(costX = 0 && costY = 0) && (bestX != last || bestY != last) {
                DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", base.l + D[bestX][1], "int", base.t + D[bestY][1]
                    , "int", base.w - D[bestX][1] + D[bestX][2], "int", base.h - D[bestY][1] + D[bestY][2], "uint", 0x0214)
                calls++
            }
            ms := QPC() - t0
            fr := FrameOf(hwnd)
            Out({kind: e.kind, winDpi: wdpi, monDpi: mdpi, cell: c[1], rect: RectStr(tgt), tried: hist, calls: calls, final: InsStr(RectErr(fr, tgt))
                , cost: EdgeCost(fr, tgt, wa), ms: Round(ms, 1)})
        }
    }
}

; ================================================================ odd work area

MakeAppbar(edge, thick) {
    bar := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale", "ahkg-appbar")
    bar.BackColor := "303030"
    bar.Show("x0 y0 w100 h100 NoActivate")
    abd := Buffer(48, 0)
    NumPut("uint", 48, abd, 0), NumPut("ptr", bar.Hwnd, abd, 8), NumPut("uint", 0x8001, abd, 16)
    DllCall("shell32\SHAppBarMessage", "uint", 0, "ptr", abd, "uptr")
    mon := WorkAreaOf().mon
    NumPut("uint", edge, abd, 20)
    if edge = 1
        NumPut("int", mon.l, "int", mon.t, "int", mon.r, "int", mon.t + thick, abd, 24)
    else
        NumPut("int", mon.l, "int", mon.t, "int", mon.l + thick, "int", mon.b, abd, 24)
    DllCall("shell32\SHAppBarMessage", "uint", 2, "ptr", abd, "uptr")
    if edge = 1
        NumPut("int", NumGet(abd, 28, "int") + thick, abd, 36)
    else
        NumPut("int", NumGet(abd, 24, "int") + thick, abd, 32)
    DllCall("shell32\SHAppBarMessage", "uint", 3, "ptr", abd, "uptr")
    WinMove(NumGet(abd, 24, "int"), NumGet(abd, 28, "int"), NumGet(abd, 32, "int") - NumGet(abd, 24, "int"), NumGet(abd, 36, "int") - NumGet(abd, 28, "int"), bar.Hwnd)
    return {gui: bar, abd: abd}
}

DropAppbar(a) {
    DllCall("shell32\SHAppBarMessage", "uint", 1, "ptr", a.abd, "uptr")
    a.gui.Destroy()
}

; desktop pixels showing in the work area: {gap, corner}; cells = array of rects
CountDesktop(wa, cells) {
    both := GrabBothBackdrops(wa.l, wa.t, wa.w, wa.h)
    gap := 0, corner := 0, y := wa.t, off := 0, bufM := both.m.buf, bufG := both.g.buf
    while y < wa.b {
        x := wa.l
        while x < wa.r {
            v := NumGet(bufM, off, "uint")
            if (v & 0xFF00) <= 0x1400 && IsDesktop(v & 0xFFFFFF, NumGet(bufG, off, "uint") & 0xFFFFFF) {
                near := false
                for c in cells
                    if (Abs(x - c.l) < 10 || Abs(x - c.r) < 10) && (Abs(y - c.t) < 10 || Abs(y - c.b) < 10)
                        near := true
                if near
                    corner++
                else
                    gap++
            }
            x++, off += 4
        }
        y++
    }
    return {gap: gap, corner: corner}
}

ExpOdd(kinds) {
    if kinds.Length < 6
        kinds := ["notepad", "explorer", "conhost", "vscode", "win32", "regedit"]
    for e in ReadRegistry(["gui-ontop"])
        WinMinimize(e.hwnd)
    a1 := MakeAppbar(0, 61)
    Sleep(500)
    a2 := MakeAppbar(1, 41)
    Sleep(800)
    wa := WorkAreaOf().wa
    Out({workArea: RectStr(wa), widthMod2: Mod(wa.w, 2), widthMod3: Mod(wa.w, 3), heightMod2: Mod(wa.h, 2), heightMod3: Mod(wa.h, 3)})
    reg := Map()
    for e in ReadRegistry(kinds)
        reg[e.kind] := e.hwnd
    for grid in [[2, 2], [3, 2], [2, 3], [3, 3]] {
        cols := grid[1], rows := grid[2], placed := [], cells := [], hw := [], worst := 0, errs := ""
        loop cols * rows {
            if A_Index > kinds.Length
                break
            hwnd := reg[kinds[A_Index]]
            c := Mod(A_Index - 1, cols) + 1, r := (A_Index - 1) // cols + 1
            cell := CellOf(wa, cols, rows, c, r)
            EnsureRestored(hwnd)
            DwmSetInt(hwnd, 33, 1)
            res := PSnap(hwnd, cell)
            worst := Max(worst, res.ms)
            fr := FrameOf(hwnd)
            if !RectEq(fr, cell)
                errs .= kinds[A_Index] ":" InsStr(RectErr(fr, cell)) " "
            placed.Push(fr), cells.Push(cell), hw.Push(hwnd)
        }
        ; cover the cells the six windows do not fill (3x3 has nine) is not needed: only count inside placed cells
        RaiseOverBackdrop(hw, true)
        Sleep(700)
        n := CountDesktop(wa, cells)
        overlap := 0
        for ia, pa in placed
            for ib, pb in placed
                if ib > ia {
                    w := Min(pa.r, pb.r) - Max(pa.l, pb.l), h := Min(pa.b, pb.b) - Max(pa.t, pb.t)
                    if w > 0 && h > 0
                        overlap += w * h
                }
        xe := "", ye := ""
        loop cols + 1
            xe .= EdgeAt(wa.l, wa.w, cols, A_Index - 1) " "
        loop rows + 1
            ye .= EdgeAt(wa.t, wa.h, rows, A_Index - 1) " "
        emptyCells := cols * rows - placed.Length
        Out({grid: cols "x" rows, xEdges: xe, yEdges: ye, windows: placed.Length, emptyCells: emptyCells, frameErrors: errs = "" ? "none" : errs
            , gapPixels: n.gap, cornerPixels: n.corner, overlapPixels: overlap, worstMs: worst
            , note: emptyCells ? "gap count includes the " emptyCells " empty cells" : ""})
        DirCreate("C:\ahk-gordon\out")
        SaveScreenPng("C:\ahk-gordon\out\odd-" cols "x" rows ".png")
    }
    for h in hw
        DwmSetInt(h, 33, 0)
    for k, h in reg {
        DwmSetInt(h, 33, 0)
        MoveFrame(h, 170, 90, 720, 520, 1, 40, 600)
    }
    DropAppbar(a2), DropAppbar(a1)
    Sleep(800)
    Out({workAreaAfter: RectStr(WorkAreaOf().wa)})
}

; ================================================================ real hotkeys, timed from outside

; the default hotkey map of docs/design.md: key -> [cols, rows, col, row, colSpan, rowSpan]
HotCells() => Map("Left", [2, 1, 1, 1, 1, 1], "Right", [2, 1, 2, 1, 1, 1], "Up", [1, 2, 1, 1, 1, 1], "Down", [1, 2, 1, 2, 1, 1]
    , "u", [2, 2, 1, 1, 1, 1], "i", [2, 2, 2, 1, 1, 1], "j", [2, 2, 1, 2, 1, 1], "k", [2, 2, 2, 2, 1, 1]
    , "d", [3, 1, 1, 1, 1, 1], "f", [3, 1, 2, 1, 1, 1], "g", [3, 1, 3, 1, 1, 1], "e", [3, 1, 1, 1, 2, 1], "t", [3, 1, 2, 1, 2, 1]
    , "y", [1, 3, 1, 1, 1, 1], "h", [1, 3, 1, 2, 1, 1], "n", [1, 3, 1, 3, 1, 1], "o", [1, 3, 1, 1, 1, 2], "l", [1, 3, 1, 2, 1, 2]
    , "7", [3, 2, 1, 1, 1, 1], "8", [3, 2, 2, 1, 1, 1], "9", [3, 2, 3, 1, 1, 1], "m", [3, 2, 1, 2, 1, 1], ",", [3, 2, 2, 2, 1, 1], ".", [3, 2, 3, 2, 1, 1]
    , "Enter", [1, 1, 1, 1, 1, 1])

Resident() {
    Persistent(true)
    for key, c in HotCells()
        Hotkey("^#!" key, HotFn(c))
    FileAppend("ready`n", "C:\ahk-gordon\run\hk.ready")
}

HotFn(c) => (*) => HotSnap(c)

HotSnap(c) {
    t0 := QPC()
    hwnd := WinExist("A")
    if !hwnd
        return
    old := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
    wa := WorkAreaOf(hwnd).wa
    DllCall("SetThreadDpiAwarenessContext", "ptr", old, "ptr")
    r := PSnap(hwnd, CellOf(wa, c[1], c[2], c[3], c[4], c[5], c[6]))
    FileAppend(A_ThisHotkey "`t" r.status "`t" Round(QPC() - t0, 2) "`n", "C:\ahk-gordon\run\hk.log")
}

ExpFire(kinds) {
    if !kinds.Length
        kinds := ["notepad", "explorer", "edge", "regedit"]
    SetKeyDelay(-1, -1)
    SendLevel(1)        ; hook hotkeys of another AutoHotkey script ignore level-0 Send (measured: ^#!Left did not fire at level 0)
    try FileDelete("C:\ahk-gordon\run\hk.log")
    wa := WorkAreaOf().wa
    for e in ReadRegistry(kinds) {
        hwnd := e.hwnd
        EnsureRestored(hwnd)
        for key, c in HotCells() {
            MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
            WinActivate(hwnd), WinWaitActive(hwnd, , 2)
            Sleep(250)
            want := CellOf(wa, c[1], c[2], c[3], c[4], c[5], c[6])
            name := StrLen(key) > 1 ? "{" key "}" : key
            t0 := QPC()
            SendEvent("^#!" name)
            tSent := QPC() - t0
            hit := -1
            loop {
                ms := QPC() - t0
                if RectEq(FrameOf(hwnd), want) {
                    hit := ms
                    break
                }
                if ms > 1000
                    break
            }
            Sleep(250)
            a := WinExist("A")
            Out({kind: e.kind, key: "Ctrl+Win+Alt+" key, cell: RectStr(want), sendMs: Round(tSent, 1), frameOnTargetMs: hit < 0 ? "never" : Round(hit, 1)
                , frame: RectStr(FrameOf(hwnd)), stillActive: a = hwnd, activeClass: a ? WinGetClass(a) : "none"})
        }
        MoveFrame(hwnd, 170, 90, 720, 520, 1, 40, 600)
    }
    if FileExist("C:\ahk-gordon\run\hk.log")
        Out({residentLog: StrReplace(FileRead("C:\ahk-gordon\run\hk.log"), "`n", " | ")})
}
