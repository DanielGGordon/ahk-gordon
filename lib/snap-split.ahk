#Requires AutoHotkey v2.0
; snap-split.ahk -- multi-window layouts: one key takes the last few active windows and fills one monitor's
; work area with them, one window per place. Specification: docs/design.md section 19.
;
;   #Include lib\snap-split.ahk
;   ^#!2::SnapSplitLeftRight()            ; the two most recently active windows, side by side
;   SnapSplit.Apply("SixWay")             ; any row of SnapSplit.Splits, by name
;
; Dan calls these "layouts". In the code a layout is already ONE window's position (Snap.Layout,
; Snap.Layouts), so a multi-window layout is a "split" here. Every window is placed by the library's own
; single-window snap (Snap.ToCell), so each one lands exactly as a single snap would.
#Include %A_LineFile%\..\snap.ahk

class SnapSplit {
    ; ---------------------------------------------------------------- settings (set them in hotkeys.ahk)
    static AnyMonitor := true        ; true = recent windows on any monitor count (they all move to the target
                                     ; monitor); false = only windows already on the target monitor
    static LogFile := ""             ; JSON-lines log, one line per split; "" at Init() = env SNAP_SPLIT_LOG

    ; ---------------------------------------------------------------- the split table
    ; One row per multi-window layout: name, label, places in fill order. The most recent window gets the
    ; first place, the one before it the second, and so on. A place is the name of a single-window layout of
    ; Snap.Layouts or a cell [cols, rows, col, row, colSpan, rowSpan]. A seventh split is one more row (plus
    ; a key in hotkeys.ahk and, if wanted, a one-line SnapSplit<Name> helper below).
    ; Keymap Studio reads this table line by line (names and pictures of the keyboard keys): keep its row shape.
    static SplitRows := [
        ["TopBottom",    "Top and bottom",        ["TopHalf", "BottomHalf"]],
        ["LeftRight",    "Left and right",        ["LeftHalf", "RightHalf"]],
        ["ThreeColumns", "Three columns",         ["LeftThird", "CenterThird", "RightThird"]],
        ["FourWay",      "Four-way (2 x 2)",      ["TopLeftQuarter", "TopRightQuarter", "BottomLeftQuarter", "BottomRightQuarter"]],
        ["WideCenter",   "25% | 50% | 25%",       ["CenterHalf", "LeftFourth", "RightFourth"]],
        ["SixWay",       "Six-way (3 x 2)",       ["TopLeftSixth", "TopCenterSixth", "TopRightSixth"
                                                 , "BottomLeftSixth", "BottomCenterSixth", "BottomRightSixth"]],
    ]
    static Splits := []              ; the rows as {name, label, places: [{name, cols, rows, col, row, colSpan, rowSpan}]}
    static SplitIndex := Map()       ; name -> split (case-insensitive)

    static Last := ""                ; the most recent result (see Apply)

    ; ---------------------------------------------------------------- internal state
    static _inited := false
    static _prev := ""               ; the last split: {name, hwnds (by place), results, refused}, for the second press
    static _held := Map()            ; key -> tick of its last down event, while it has not been released
    static _act := Map()             ; hwnd -> number of its last activation (shell hook and WinEvent hook)
    static _actSeq := 0
    static _anchor := Map()          ; always-on-top hwnd -> the ordinary window on top when it was last activated
    static _actCb := 0

    static __New() {
        if this != SnapSplit
            return
        SnapSplit.SplitIndex.CaseSense := false
        for row in SnapSplit.SplitRows {
            places := []
            for p in row[3] {
                if p is String {
                    if !Snap.LayoutIndex.Has(p)
                        throw ValueError("split " row[1] ": unknown layout " p, -1)
                    L := Snap.LayoutIndex[p]
                    places.Push({name: L.name, cols: L.cols, rows: L.rows, col: L.col, row: L.row, colSpan: L.colSpan, rowSpan: L.rowSpan})
                } else
                    places.Push({name: "", cols: p[1], rows: p[2], col: p[3], row: p[4], colSpan: p[5], rowSpan: p[6]})
            }
            s := {name: row[1], label: row[2], places: places}
            SnapSplit.Splits.Push(s)
            SnapSplit.SplitIndex[s.name] := s
        }
    }

    ; Called by SnapSplitBind and by the first Apply.
    static Init() {
        if this._inited
            return
        this._inited := true
        if this.LogFile = ""
            this.LogFile := EnvGet("SNAP_SPLIT_LOG")
        ; activations, for the place of always-on-top windows in the recency order (Recent): the shell hook
        ; (what the taskbar follows) and EVENT_SYSTEM_FOREGROUND, each of which missed some activations on
        ; the VM that the other saw (docs/design.md section 19)
        DllCall("RegisterShellHookWindow", "ptr", A_ScriptHwnd)
        OnMessage(DllCall("RegisterWindowMessageW", "str", "SHELLHOOK", "uint"), ObjBindMethod(SnapSplit, "_OnShell"))
        this._actCb := CallbackCreate(ObjBindMethod(SnapSplit, "_OnForeground"), "F", 7)
        DllCall("SetWinEventHook", "uint", 3, "uint", 3, "ptr", 0, "ptr", this._actCb, "uint", 0, "uint", 0, "uint", 0, "ptr")
    }

    ; ================================================================ public API

    ; Put the most recently active windows into the split `name`, one per place (docs/design.md section 19).
    ; Returns {name, status, rotated, active, monitor, hwnds, results, refused, ms, stage}: status "done"
    ; (`hwnds` lists the windows placed, by place, and `results` each one's Snap.ToCell result), "none" (no
    ; window could be placed: nothing moved). `refused`: [{hwnd, reason}] of windows ToCell refused (an
    ; elevated window, a hung one); the next recent window took the place instead.
    static Apply(name) {
        t0 := Win32.QPC()
        if !this.SplitIndex.Has(name)
            throw ValueError("unknown split " name, -1)
        if !this._inited
            this.Init()
        S := this.SplitIndex[name], n := S.places.Length
        res := {name: S.name, status: "", rotated: false, active: 0, monitor: 0, hwnds: [], results: [], refused: [], ms: 0, stage: ""}
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        Snap._MaskMenu()                          ; Alt held: one masking key pair for the whole press, not one per window
        Snap._maskOff := true
        try {
            ; the active window; with the picker open, the window it was opened for (Snap.Resolve closes it)
            fg := DllCall("GetForegroundWindow", "ptr")
            if fg && Snap.Resolve != ""
                fg := Snap.Resolve.Call(fg)
            res.active := fg
            isActive := this._IsActive(fg)
            ; the target monitor: the active window's, or the mouse pointer's when no window is active
            if isActive
                hmon := Win32.MonitorOfWindow(fg)
            else {
                pt := Buffer(8, 0)
                DllCall("GetCursorPos", "ptr", pt)
                hmon := Win32.MonitorOfPoint(NumGet(pt, 0, "int"), NumGet(pt, 4, "int"))
            }
            res.monitor := this._MonitorNumber(hmon)
            ; the recent windows, with a few more in reserve for a window that refuses to move. A window the
            ; last press of this key could not move is left out, so that the same windows are recognised: but
            ; one that was only not answering (busy) is left out no longer than that, or it would stay out
            ; after it answers again, even as the active window.
            prev := this._prev
            skip := Map()
            if IsObject(prev) && prev.name = S.name
                for h, why in prev.refused
                    if why != "busy" || !DllCall("SendMessageTimeoutW", "ptr", h, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 30, "ptr*", &reply := 0, "ptr")
                        skip[h] := why
            cands := []
            for h in this.Recent(n + 4, this.AnyMonitor ? 0 : hmon, fg)
                if !skip.Has(h)
                    cands.Push(h)
            list := []
            for h in cands
                if A_Index <= n
                    list.Push(h)
            ; the same windows again, still where the last press of this key put them: every window moves on
            ; by one place (the last one to the first place)
            order := list
            if list.Length && IsObject(prev) && prev.name = S.name && this._SameSet(prev.hwnds, list) && this._StillPlaced(prev) {
                order := [prev.hwnds[prev.hwnds.Length]]
                loop prev.hwnds.Length - 1
                    order.Push(prev.hwnds[A_Index])
                res.rotated := true
            }
            if order.Length > 1 {                 ; the apps lay themselves out in parallel first (Snap.Prestage)
                jobs := []
                for i, h in order {
                    P := S.places[i]
                    jobs.Push({hwnd: h, cols: P.cols, rows: P.rows, col: P.col, row: P.row, colSpan: P.colSpan, rowSpan: P.rowSpan})
                }
                Snap.Prestage(jobs, res.monitor)
                for r in Snap.LastPrestage
                    res.stage .= (res.stage = "" ? "" : "; ") r.sent " sent, " r.ms " ms" (r.late != "" ? ", late " r.late : "")
            }
            ; every place in order; a window that is refused gives its place to the next one (the reserve)
            queue := order.Clone(), inOrder := Map()
            for h in order
                inOrder[h] := 1
            for h in cands
                if !inOrder.Has(h)
                    queue.Push(h)
            refusedNow := Map()
            for h in queue {
                if res.hwnds.Length >= n
                    break
                P := S.places[res.hwnds.Length + 1]
                r := Snap.ToCell(P.cols, P.rows, P.col, P.row, P.colSpan, P.rowSpan, h, res.monitor)
                if r.status = "refused" {
                    res.refused.Push({hwnd: h, reason: r.reason}), refusedNow[h] := r.reason
                    continue
                }
                res.hwnds.Push(h), res.results.Push(r)
            }
            for h, why in skip                     ; still left out on the next press of this key
                if Win32.IsWindow(h)
                    refusedNow[h] := why
            if !res.hwnds.Length {
                res.status := "none"
                this._prev := ""
            } else {
                placed := Map(), recentPlaced := []
                for h in res.hwnds
                    placed[h] := 1
                for h in cands
                    if placed.Has(h)
                        recentPlaced.Push(h)
                ; With a hung active window nothing is raised: moving it in the stacking would wait until it
                ; answers, and raising the others alone would cover the window the user is in.
                if !(isActive && (refusedNow.Has(fg) || DllCall("IsHungAppWindow", "ptr", fg, "int")))
                    this._Raise(recentPlaced, isActive ? fg : 0, Win32.MonitorInfo(hmon).work)
                this._prev := {name: S.name, hwnds: res.hwnds, results: res.results, refused: refusedNow}
                res.status := "done"
            }
            res.ms := Round(Win32.QPC() - t0, 2)
        } finally {
            Snap._maskOff := false
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        this._Finish(res)
        return res
    }

    ; The `n` most recently active windows that a split may take (Snap.Eligibility(hwnd, true): what Alt+Tab
    ; shows, minimized windows skipped; hung windows skipped too), most recent first: the active window (for
    ; an active dialog, the window that owns it), then the others in the top-to-bottom window order, which is
    ; the order they were last active in: activating a window brings it to the top. hmon <> 0: only windows
    ; on that monitor. active: the active window ("" = the foreground window).
    ;
    ; Always-on-top windows have a stacking order of their own, above all others, so their place among the
    ; others comes from the activations this script saw (shell hook and EVENT_SYSTEM_FOREGROUND): one goes
    ; just before the ordinary window that was on top when it was last activated (every window above that
    ; one now was activated after it). If that window was activated again since, before the first ordinary
    ; window not activated since; one never seen active comes after every ordinary window.
    ;
    ; Why the stacking order and not the activation history for the ordinary windows: measured on the VM,
    ; EVENT_SYSTEM_FOREGROUND missed activations by another process's WinActivate (3 of 7 in one sequence,
    ; in main.ahk and in a separate logging process alike) and a history then took a window you had left
    ; before the one you were in (docs/design.md section 19). The stacking order had every one right.
    static Recent(n, hmon := 0, active := "") {
        found := [], seen := Map()
        Add(h) {
            if !h || seen.Has(h)
                return
            seen[h] := 1
            if Snap.Eligibility(h, true) != "" || DllCall("IsHungAppWindow", "ptr", h, "int")
                return
            if hmon && Win32.MonitorOfWindow(h) != hmon
                return
            found.Push(h)
        }
        if active = ""
            active := DllCall("GetForegroundWindow", "ptr")
        if active {
            Add(active)
            Add(DllCall("GetAncestor", "ptr", active, "uint", 3, "ptr"))         ; GA_ROOTOWNER
        }
        ; the ordinary windows top to bottom (as many as can matter), and the always-on-top ones
        normal := [], tops := []
        h := DllCall("GetTopWindow", "ptr", 0, "ptr")
        while h {
            if Win32.ExStyle(h) & 0x8                                       ; WS_EX_TOPMOST
                tops.Push(h)
            else if normal.Length < n + 8 && Snap.Eligibility(h, true) = "" && (!hmon || Win32.MonitorOfWindow(h) = hmon)
                normal.Push(h)
            h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")      ; GW_HWNDNEXT
        }
        before := Map(), late := []                                      ; index in normal -> always-on-top windows
        for t in tops {
            if Snap.Eligibility(t, true) != ""
                continue
            i := this._TopSlot(t, normal)
            if !i
                late.Push(t)
            else if before.Has(i)
                before[i].Push(t)
            else
                before[i] := [t]
        }
        for i, h in normal {
            if found.Length >= n
                break
            if before.Has(i)
                for t in before[i]
                    Add(t)
            Add(h)
        }
        for t in late
            Add(t)
        while found.Length > n
            found.Pop()
        return found
    }

    ; Where an always-on-top window goes among the ordinary windows (top to bottom): the index of the first
    ; one it was activated after, 0 = after all of them (Recent)
    static _TopSlot(t, normal) {
        if !this._act.Has(t)
            return 0
        seq := this._act[t]
        a := this._anchor.Get(t, 0)
        if a && (!this._act.Has(a) || this._act[a] < seq)
            for i, h in normal
                if h = a
                    return i
        for i, h in normal
            if !this._act.Has(h) || this._act[h] < seq
                return i
        return 0
    }

    ; activation seen (shell hook: HSHELL_WINDOWACTIVATED, HSHELL_RUDEAPPACTIVATED; or EVENT_SYSTEM_FOREGROUND)
    static _OnShell(wParam, lParam, *) {
        if wParam = 4 || wParam = 0x8004
            this._Activated(lParam)
    }

    static _OnForeground(hHook, event, hwnd, idObject, idChild, thread, time) {
        if idObject = 0
            this._Activated(hwnd)
    }

    static _Activated(h) {
        if !h || this._actSeq && this._act.Get(h, 0) = this._actSeq     ; the second report of the same activation
            return
        this._act[h] := ++this._actSeq
        if Win32.ExStyle(h) & 0x8 {                             ; always on top: remember the ordinary window on top
            a := DllCall("GetTopWindow", "ptr", 0, "ptr")
            while a && (a = h || Win32.ExStyle(a) & 0x8 || Snap.Eligibility(a, true) != "")
                a := DllCall("GetWindow", "ptr", a, "uint", 2, "ptr")
            this._anchor[h] := a
        }
        if this._act.Count > 400 {                              ; forget closed windows now and then
            for k in [this._act*]
                if !Win32.IsWindow(k)
                    this._act.Delete(k), this._anchor.Delete(k)
        }
    }

    ; ================================================================ internals

    ; Make the placed windows visible in their places (they fill the work area, so no unrelated window may
    ; stay above them) and keep the active window on top of them: the wanted top-down order is the active
    ; window, then the placed windows most recent first. Nothing changes when the stacking already starts
    ; that way (the usual case: you activated them in that order). Otherwise each goes to the top of the
    ; normal band, the least recent first. Always-on-top windows stay above (they are on top for a reason).
    ; active: the window the user is in (it may be one no split takes, a frameless window), or 0. Measured on
    ; the VM: SetWindowPos(h, <the window above>) from this process returns success and leaves a window that
    ; has to move UP where it was; topmost-then-not-topmost moves it.
    static _Raise(recentPlaced, active, work) {
        seq := []
        if active && DllCall("IsWindowVisible", "ptr", active) && !(Win32.ExStyle(active) & 0x8)
            seq.Push(active)
        for h in recentPlaced
            if h != active && !(Win32.ExStyle(h) & 0x8)
                seq.Push(h)
        if !seq.Length || this._Stacked(seq, work)
            return
        i := seq.Length
        while i >= 1
            this._ToTop(seq[i--])
    }

    ; Does the stacking over the work area start with the windows of `seq`, in that order? Topmost, hidden,
    ; minimized and cloaked windows, windows off the work area and the windows' own dialogs do not count.
    static _Stacked(seq, work) {
        inSeq := Map()
        for h in seq
            inSeq[h] := 1
        k := 1
        h := DllCall("GetTopWindow", "ptr", 0, "ptr")
        while h {
            if h = seq[k] {
                if ++k > seq.Length
                    return true
            } else if DllCall("IsWindowVisible", "ptr", h) && !Win32.IsIconic(h) && !(Win32.ExStyle(h) & 0x8)
                && !Snap.Exclude.Has(h) && !inSeq.Has(DllCall("GetAncestor", "ptr", h, "uint", 3, "ptr")) {   ; GA_ROOTOWNER
                rc := Win32.Rect(h)
                if rc && rc.l < work.r && rc.r > work.l && rc.t < work.b && rc.b > work.t
                    && !(Win32.DwmGetInt(h, 14, &cloaked) = 0 && cloaked)
                    return false
            }
            h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")      ; GW_HWNDNEXT
        }
        return false
    }

    ; The top of the normal band, without activating: HWND_TOP is not honoured for another process's window
    ; from a process in the background (test/README.md), topmost-then-not-topmost is. Making a window not
    ; topmost also clears always-on-top on its owners and on the windows it owns (SetWindowPos documentation),
    ; so those that had it get it back afterwards (an always-on-top palette of a placed window, the owner of
    ; an active dialog).
    static _ToTop(h) {
        keep := []
        o := h
        while o := DllCall("GetWindow", "ptr", o, "uint", 4, "ptr")              ; GW_OWNER, up the chain
            if Win32.ExStyle(o) & 0x8
                keep.Push(o)
        for w in WinGetList() {                                                 ; owned by h, at any depth
            if w = h || !(Win32.ExStyle(w) & 0x8)
                continue
            o := w
            while o := DllCall("GetWindow", "ptr", o, "uint", 4, "ptr")
                if o = h {
                    keep.Push(w)
                    break
                }
        }
        DllCall("SetWindowPos", "ptr", h, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
        DllCall("SetWindowPos", "ptr", h, "ptr", -2, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
        for w in keep                                                           ; HWND_TOPMOST again
            DllCall("SetWindowPos", "ptr", w, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
    }

    ; Is `fg` a window the user is in (it keeps the focus, decides the monitor and stays on top)? Any window
    ; but none, the desktop or the taskbar, a hidden, child or cloaked one and this script's own panels: a
    ; frameless or a no-activate window counts, although no split takes it.
    static _IsActive(fg) {
        why := Snap.Eligibility(fg)
        return why = "" || why = "no-frame" || why = "no-activate"
    }

    static _SameSet(a, b) {
        if a.Length != b.Length
            return false
        m := Map()
        for h in a
            m[h] := 1
        for h in b
            if !m.Has(h)
                return false
        return true
    }

    ; every window of the last split still shows the frame the snap left it with (re-check included)
    static _StillPlaced(prev) {
        for i, h in prev.hwnds
            if !Win32.IsWindow(h) || Win32.IsIconic(h) || !Win32.RectEq(Snap._ReadFrame(h), prev.results[i].frame)
                return false
        return true
    }

    ; AutoHotkey's number of a monitor handle (Snap.ToCell takes monitor numbers)
    static _MonitorNumber(hmon) {
        loop MonitorGetCount() {
            MonitorGet(A_Index, &l, &t, &r, &b)
            if Win32.MonitorOfPoint((l + r) // 2, (t + b) // 2) = hmon
                return A_Index
        }
        return 0
    }

    ; true while `key` is still held since its last press (keyboard auto-repeat): a held key splits once.
    ; The release comes from a key-up hotkey (SnapSplitBind), which waits in the queue behind a running
    ; split like the presses do, so a release and a new press during a slow split are seen in their order.
    ; A key whose release was never seen counts as released after 1.5 s without a press (auto-repeat sends
    ; one every 33 to 400 ms).
    static Held(key) {
        now := A_TickCount
        held := this._held.Has(key) && now - this._held[key] < 1500
        this._held[key] := now
        return held
    }

    static Released(key) {
        if this._held.Has(key)
            this._held.Delete(key)
    }

    static _Finish(res) {
        this.Last := res
        if this.LogFile != "" {
            pl := ""
            for i, r in res.results
                pl .= (i > 1 ? "," : "") Snap.ResultJson(r)
            hw := "", rf := ""
            for i, h in res.hwnds
                hw .= (i > 1 ? "," : "") '"' Format("0x{:X}", h) '"'
            for i, x in res.refused
                rf .= (i > 1 ? "," : "") '{"hwnd":"' Format("0x{:X}", x.hwnd) '","reason":"' x.reason '"}'
            try FileAppend('{"split":"' res.name '","status":"' res.status '","rotated":' (res.rotated ? "true" : "false")
                . ',"active":"' Format("0x{:X}", res.active) '","monitor":' res.monitor ',"ms":' res.ms
                . ',"hwnds":[' hw '],"refused":[' rf '],"stage":"' res.stage '","places":[' pl ']}' "`n", this.LogFile, "UTF-8-RAW")
        }
        if Snap.Notify = "off"
            return
        msg := res.status = "none" ? "Layout: no window to arrange" : res.ms >= Snap.BudgetMs ? "Layout took " Round(res.ms) " ms" : ""
        if msg != "" {
            ToolTip(msg, , , 20)
            SetTimer(() => ToolTip(, , , 20), -1500)
        }
    }
}

; ==================================================================== global helpers
; One per row of SnapSplit.SplitRows; each takes the most recently active windows itself.

SnapSplitTopBottom() => SnapSplit.Apply("TopBottom")
SnapSplitLeftRight() => SnapSplit.Apply("LeftRight")
SnapSplitThreeColumns() => SnapSplit.Apply("ThreeColumns")
SnapSplitFourWay() => SnapSplit.Apply("FourWay")
SnapSplitWideCenter() => SnapSplit.Apply("WideCenter")
SnapSplitSixWay() => SnapSplit.Apply("SixWay")

; Register a table of [key, action] rows under one modifier, like SnapBindHotkeys. `action` is a function
; object (SnapSplitLeftRight) or a split name ("LeftRight"). Holding a key splits once: its auto-repeat is
; ignored until it is released, so only a real second press moves the windows on by one place.
SnapSplitBind(modifier, table) {
    SnapSplit.Init()
    for row in table {
        hk := Shortcut.Hotkey(modifier, row[1]), key := Shortcut.Key(row[1])
        Hotkey(hk, _SnapSplitAction(key, row[2]), "B")
        Hotkey("~*" key " up", _SnapSplitRelease(key))            ; any release of the key, passed on unchanged
        Shortcut.Register(hk)
    }
}

_SnapSplitRelease(key) => (*) => SnapSplit.Released(key)

; The press runs Critical to its very end, so the key events that came in meanwhile (a release, a new press)
; run afterwards in the order they happened. Measured on the VM: with Critical turned off before the thread
; ended, the queued release ran at once while the new press was dropped (the hotkey's thread was still
; running) or, with "B", buffered behind the release of that same new press.
_SnapSplitAction(key, action) {
    if action is String
        return (*) => (Critical("On"), SnapSplit.Held(key) ? 0 : SnapSplit.Apply(action))
    return (*) => (Critical("On"), SnapSplit.Held(key) ? 0 : action())
}
