#Requires AutoHotkey v2.0
; snap-save.ahk -- saved arrangements: save where every window is (three slots, kept in a text file) and
; bring them all back with one key. Specification: docs/layouts-save-design.md.
;
;   #Include scripts\windows\snap-save.ahk
;   ^#!F5::SnapSaveSlot(1)                ; save the open windows as arrangement 1
;   ^#!F1::SnapRestoreSlot(1)             ; bring arrangement 1 back
;
; A save records, per window: program, title, class, app id, state, stacking order, monitor and visible
; frame in physical pixels. A restore finds each saved window among the open ones (same window, same title,
; closest title, same program), puts it back pixel for pixel through the snapping library (Snap.ToRect),
; in its state and stacking order, and gives the focus back. A saved window that is closed now leaves a
; "blank spot", filled with the first window, left to right on the taskbar, that the restore has not used.
; Chrome and Firefox can also have a protected web page. These match only by browser and URL, and a
; missing page is opened in a new window instead of taking a taskbar replacement.
; "Layout" is taken twice already (Snap.Layouts, the multi-window layouts), so the user-facing word is
; "arrangement".
#Include %A_LineFile%\..\..\..\lib\snap-split.ahk
#Include %A_LineFile%\..\taskbar.ahk
#Include %A_LineFile%\..\browser-pages.ahk

class SnapSave {
    ; ---------------------------------------------------------------- settings (set them in hotkeys.ahk)
    static File := ""                 ; "" at Init = env SNAP_SAVE_FILE, else A_ScriptDir "\saved-arrangements.ini"
    static Slots := 3
    static BrowserUrls := true         ; save the active web page and reopen missing pages on restore
    static _opening := false
    static Notify := true             ; the tooltip after a save or restore
    static TipMs := 2500
    static LogFile := ""              ; JSON lines, one per press; "" at Init = env SNAP_SAVE_LOG
    static Last := ""                 ; the most recent result

    static SaveKeys := Map()          ; slot -> "Ctrl+Win+Alt+F6": named by the empty-slot tooltip (SnapSaveBind)

    ; ---------------------------------------------------------------- internal state
    static _inited := false
    static _slots := []               ; slot -> arrangement {saved, active, monitors, windows} or ""
    static _sig := "-"                ; the file's modification time and size when last read or written
    static _unsaved := false          ; the last write failed: memory is newer than the file
    static _bad := false              ; the file could not be read: copied to .bad at the next save
    static _tipOff := ""
    static _transOff := []            ; windows whose transitions are switched off until a moment after a restore

    static Init() {
        if this._inited
            return
        this._inited := true
        if (env := EnvGet("SNAP_SAVE_FILE")) != ""
            this.File := env
        else if this.File = ""
            this.File := A_ScriptDir "\saved-arrangements.ini"
        if this.LogFile = ""
            this.LogFile := EnvGet("SNAP_SAVE_LOG")
        this._slots := []
        loop this.Slots
            this._slots.Push("")
        this._tipOff := () => ToolTip(, , , 20)
        this._Reload()
        Taskbar.Init()
    }

    ; the arrangement in memory, or ""
    static Slot(n) {
        this.Init()
        this._Reload()
        return n >= 1 && n <= this._slots.Length ? this._slots[n] : ""
    }

    ; ================================================================ save (section 5)

    static Save(slot) {
        t0 := Win32.QPC()
        this.Init()
        if !IsInteger(slot) || slot < 1 || slot > this.Slots
            throw ValueError("no slot " slot, -1)
        res := {action: "save", slot: slot, status: "", pages: 0, windows: 0, monitors: 0, replaced: "", ms: 0, file: this.File}
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        Snap._MaskMenu()
        try {
            fg := DllCall("GetForegroundWindow", "ptr")
            if fg && Snap.Resolve != ""                    ; the picker's panel: closed, its window stands in
                fg := Snap.Resolve.Call(fg)
            this._Reload()
            mons := Win32.Monitors()
            wins := []
            h := DllCall("GetTopWindow", "ptr", 0, "ptr")
            while h {
                if this._Ordinary(h)
                    wins.Push(this._Entry(h, mons))
                h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")       ; GW_HWNDNEXT
            }
            if !wins.Length {
                res.status := "none"
            } else {
                active := 0
                root := fg ? DllCall("GetAncestor", "ptr", fg, "uint", 3, "ptr") : 0         ; GA_ROOTOWNER
                for i, e in wins
                    if e.hwnd = fg
                        active := i
                if !active
                    for i, e in wins
                        if root && e.hwnd = root
                            active := i
                used := Map()
                for e in wins
                    used[e.monitor] := 1
                if this.BrowserUrls
                    res.pages := BrowserPages.Capture(wins)
                prev := this._slots[slot]
                res.replaced := IsObject(prev) ? prev.saved : ""
                this._slots[slot] := {saved: FormatTime(, "yyyy-MM-dd HH:mm:ss"), active: active, monitors: mons, windows: wins}
                res.windows := wins.Length, res.monitors := used.Count
                res.status := this._Write() ? "saved" : "write-failed"
            }
        } finally {
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        res.ms := Round(Win32.QPC() - t0, 2)
        this._Finish(res)
        return res
    }

    ; Alt+Tab's windows, minimized ones included: no tool windows, owned dialogs, shell, cloaked or frameless
    static _Ordinary(h) {
        why := Snap.Eligibility(h, true)
        return why = "" || why = "minimized"
    }

    ; one window as an entry of section 4
    static _Entry(h, mons) {
        e := {hwnd: h, pid: 0, exe: "", title: "", class: Win32.ClassName(h), app: Taskbar.AppId(h), state: "normal"
            , monitor: 0, frame: "", restore: "", maxOnRestore: 0, square: 0}
        DllCall("GetWindowThreadProcessId", "ptr", h, "uint*", &pid := 0)
        e.pid := pid
        try e.exe := WinGetProcessName(h)
        try e.title := RegExReplace(WinGetTitle(h), "[\r\n]", " ")
        iconic := Win32.IsIconic(h), zoomed := Win32.IsZoomed(h)
        if !iconic && !zoomed {
            e.frame := Snap._ReadFrame(h)
            hmon := Win32.MonitorOfWindow(h)
            if Snap.Tracked.Has(h) && Snap.Tracked[h].squared && Win32.RectEq(e.frame, Snap.Tracked[h].frame)
                e.square := 1
        } else {
            e.state := iconic ? "minimized" : "maximized"
            wp := Win32.GetPlacement(h)
            n := Win32.RectFromBuf(wp, 28)                       ; workspace coordinates
            tool := Win32.ExStyle(h) & 0x80                       ; a tool window's are desktop coordinates
            Desk(mi) => tool ? n : Win32.LTRB(n.l + mi.work.l - mi.mon.l, n.t + mi.work.t - mi.mon.t
                , n.r + mi.work.l - mi.mon.l, n.b + mi.work.t - mi.mon.t)
            if zoomed {
                hmon := Win32.MonitorOfWindow(h)
            } else {
                ; minimized: the monitor of the rectangle in desktop coordinates, which depend on that monitor's
                ; work area offset (a taskbar at the top or left). First guess: the workspace rectangle taken as
                ; desktop coordinates; then the monitor of the rectangle converted with the guess's offset,
                ; once more if that is another monitor
                hmon := Win32.MonitorOfRect(n)
                loop 2 {
                    next := Win32.MonitorOfRect(Desk(Win32.MonitorInfo(hmon)))
                    if next = hmon
                        break
                    hmon := next
                }
            }
            e.restore := Desk(Win32.MonitorInfo(hmon))
            if iconic
                e.maxOnRestore := (NumGet(wp, 4, "uint") & 2) ? 1 : 0       ; WPF_RESTORETOMAXIMIZED
        }
        for i, m in mons
            if m.hmon = hmon
                e.monitor := i
        if !e.monitor
            for i, m in mons
                if m.primary
                    e.monitor := i
        if !e.monitor
            e.monitor := 1
        return e
    }

    ; ================================================================ restore (section 6)

    static Restore(slot) {
        t0 := Win32.QPC()
        this.Init()
        if !IsInteger(slot) || slot < 1 || slot > this.Slots
            throw ValueError("no slot " slot, -1)
        if this._opening
            return {action: "restore", slot: slot, status: "opening"}
        res := {action: "restore", slot: slot, status: "", missingPages: 0, ms: 0, taskbar: "not-needed", taskbarMs: 0, matched: 0, filled: 0
            , empty: 0, stuck: 0, entries: 0, active: 0, focus: "", raised: 0, stages: "", windows: []}
        prevCritical := A_IsCritical
        Critical("On")
        old := Win32.EnterPhysical()
        Snap._MaskMenu()
        prevNotify := Snap.Notify
        try {
            fg := DllCall("GetForegroundWindow", "ptr")
            if fg && Snap.Resolve != ""
                fg := Snap.Resolve.Call(fg)
            this._Reload()
            A := this._slots[slot]
            if !IsObject(A) {
                res.status := "empty"
            } else {
                urls := Map()
                if this.BrowserUrls && BrowserPages.Any(A.windows) {
                    ; A cold browser start can take seconds. Let unrelated hotkeys and timers run.
                    this._opening := true
                    Critical("Off")
                    try urls := BrowserPages.Prepare(A.windows)
                    finally {
                        Critical("On")
                        this._opening := false
                    }
                }
                Snap._maskOff := true
                Snap.Notify := "off"
                this._Restore(A, res, fg, urls)
            }
        } finally {
            Snap.Notify := prevNotify
            Snap._maskOff := false
            Win32.LeavePhysical(old)
            Critical(prevCritical)
        }
        res.ms := Round(Win32.QPC() - t0, 2)
        this._Finish(res)
        return res
    }

    static _Restore(A, res, fg, urls) {
        t0 := Win32.QPC()
        Stage(name) => res.stages .= (res.stages = "" ? "" : " ") name " " Round(Win32.QPC() - t0, 1)
        res.entries := A.windows.Length
        mons := Win32.Monitors()
        primary := mons.Length ? mons[1] : ""
        for m in mons
            if m.primary
                primary := m
        ; the live ordinary windows, top of the stacking first
        live := []
        h := DllCall("GetTopWindow", "ptr", 0, "ptr")
        while h {
            if this._Ordinary(h) {
                w := this._Live(h)
                w.url := urls.Get(h, "")
                live.Push(w)
            }
            h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
        }
        Stage("windows")
        ; 6.1 match, 6.2 targets
        match := this.Match(A.windows, live)
        items := [], used := Map()
        for i, e in A.windows {
            sm := e.monitor >= 1 && e.monitor <= A.monitors.Length ? A.monitors[e.monitor] : this._PrimaryOf(A.monitors)
            mm := IsObject(sm) ? this.MapMonitor(sm, mons) : {monitor: primary, how: "primary"}
            lm := mm.monitor
            r := e.state = "normal" ? e.frame : e.restore
            target := !IsObject(sm) || !IsObject(lm) || Win32.RectEq(sm.work, lm.work) ? r : this.MapRect(r, sm.work, lm.work)
            it := {entry: i, e: e, hwnd: 0, how: "", state: e.state, monitor: mm.how, lm: lm, target: target, moved: false, result: ""}
            if match[i].live {
                it.hwnd := live[match[i].live].hwnd, it.how := match[i].how
                used[it.hwnd] := 1
            }
            items.Push(it)
        }
        ; matched windows that do not answer are not sent anything (6.4)
        for it in items
            if it.hwnd && !this._Answers(it.hwnd)
                it.result := {status: "refused", reason: "busy"}
        ; 6.3 blank spots, filled from the taskbar left to right
        spots := []
        for it in items
            if !it.hwnd {
                if this.BrowserUrls && BrowserPages.Page(it.e)
                    res.missingPages++  ; never put an unrelated window into a saved page's spot
                else if it.state != "minimized"
                    spots.Push(it)
            }
        queue := []
        if spots.Length {
            cands := [], ids := Map()
            for w in live
                if !used.Has(w.hwnd) && !w.hung
                    cands.Push(w.hwnd), ids[w.hwnd] := w.app
            if cands.Length {
                tb := Taskbar.Order(cands, ids)
                res.taskbar := tb.source, res.taskbarMs := tb.ms
                queue := tb.order
            }
            ; left to right as the taskbar is read: left edge of the target (of the work area when maximized),
            ; then top edge, then file order
            loop spots.Length - 1 {
                i := A_Index + 1, v := spots[i], k := i - 1
                while k >= 1 && this._SpotAfter(spots[k], v)
                    spots[k + 1] := spots[k], k--
                spots[k + 1] := v
            }
            for sp in spots
                this._NextFill(sp, queue, used)
            Stage("filled")
        }
        Stage("matched")
        ; the spots left to right first, then the matched windows: a fill that refuses hands its spot on to the
        ; next candidate, and only spots not placed yet can give theirs up for it (_Refill)
        order := [], isSpot := Map()
        for sp in spots
            order.Push(sp), isSpot[sp.entry] := 1
        for it in items
            if !isSpot.Has(it.entry)
                order.Push(it)
        ; 6.4 move: minimized, maximized, then every normal frame together
        for it in order {
            if !it.hwnd || IsObject(it.result)
                continue
            if it.state = "minimized"
                this._ToMinimized(it)
            else if it.state = "maximized"
                this._ToMaximized(it, spots, queue, used)
        }
        ; a matched window that cannot be resized by the user (a dialog-style main window, Character Map) is
        ; given its saved size back first: the frame was that size when saved; ToRect then only moves it
        for it in items
            if it.hwnd && it.how != "fill" && it.state = "normal" && !IsObject(it.result) && !(Win32.Style(it.hwnd) & 0x40000)
                && !Win32.IsIconic(it.hwnd) && !Win32.IsZoomed(it.hwnd) && (rc := Win32.Rect(it.hwnd)) {
                fr := Snap._ReadFrame(it.hwnd, rc)
                if fr.w != it.target.w || fr.h != it.target.h
                    Win32.SetPos(it.hwnd, 0, 0, rc.w + it.target.w - fr.w, rc.h + it.target.h - fr.h, 0x0216)   ; NOMOVE NOZORDER NOACTIVATE NOOWNERZORDER
            }
        jobs := []
        for it in items
            if it.hwnd && it.state = "normal" && !IsObject(it.result)
                && (Win32.IsIconic(it.hwnd) || Win32.IsZoomed(it.hwnd) || !Win32.RectEq(Snap._ReadFrame(it.hwnd), it.target))
                jobs.Push({hwnd: it.hwnd, rect: it.target}), it.moved := true
        if jobs.Length > 1
            Snap.Prestage(jobs)
        Stage("prestaged")
        for it in order {
            while it.hwnd && it.state = "normal" && !IsObject(it.result) {
                r := Snap.ToRect(it.target, it.hwnd, {square: it.how != "fill" && it.e.square, activate: false})
                if r.status = "refused" && it.how = "fill" {   ; the spot goes to the next candidate
                    this._Refill(it, spots, queue, used)
                    continue
                }
                it.result := r, it.moved := it.moved || r.moves > 0
            }
        }
        Stage("placed")
        ; the asynchronous maximize and minimize calls carried out (at most 300 ms), before the stacking
        tw := Win32.QPC()
        loop {
            left := 0
            for it in items
                if it.hwnd && it.moved && (it.state = "maximized" && !Win32.IsZoomed(it.hwnd) || it.state = "minimized" && !Win32.IsIconic(it.hwnd))
                    left++
            if !left || Win32.QPC() - tw > 300
                break
            DllCall("Sleep", "uint", 1)
        }
        if this._transOff.Length
            SetTimer(ObjBindMethod(SnapSave, "_TransitionsOn"), -400)
        Stage("waited")
        ; counts
        for it in items {
            if it.hwnd && it.how != "fill" {
                if this._St(it) = "refused"
                    res.stuck++
                else
                    res.matched++
            } else if it.hwnd && it.how = "fill" {
                if this._St(it) = "refused"
                    it.hwnd := 0, it.how := "", res.empty++
                else
                    res.filled++
            } else if it.state != "minimized"
                res.empty++
        }
        res.status := res.matched + res.filled + res.stuck ? "done" : "none"
        ; 6.5 the restored windows in the entries' order, entry 1 on top, above every other window
        seq := []
        for it in items
            if it.hwnd && this._St(it) != "refused" && it.state != "minimized" && !(Win32.ExStyle(it.hwnd) & 0x8)
                seq.Push(it.hwnd)
        ; focus first: the window of the entry that had it. An activation (WinActivate's fallbacks above all)
        ; may reorder windows, so the stacking comes after it and is checked once more (measured on the VM:
        ; with the focus set last, a window that had the focus before the press ended up second from the top
        ; in one of eight round trips)
        want := 0
        if A.active >= 1 && A.active <= items.Length {
            it := items[A.active]
            if it.hwnd && this._St(it) != "refused" && it.state != "minimized"
                want := it.hwnd
        }
        if !want && fg && seq.Length
            for it in items
                if it.hwnd = fg && it.state = "minimized" {           ; the focus was minimized by this restore
                    want := seq[1]
                    break
                }
        ; the attached call first: a plain SetForegroundWindow that Windows refuses flashes the window's taskbar
        ; button, and the button stays red ("wants attention") after a later call activated it (seen on the VM
        ; in the README's pictures)
        if want && DllCall("GetForegroundWindow", "ptr") != want {
            if this._ForegroundAttached(want)
                res.focus := "attached"
            else {
                SetWinDelay(-1)                          ; this thread only: no 100 ms sleep after the activation
                try WinActivate(want)
                res.focus := DllCall("GetForegroundWindow", "ptr") = want ? "activated" : "failed"
            }
        } else
            res.focus := want ? "had" : "none"
        Stage("focus")
        ; the window that gets the focus goes on top, also where a window was raised above it without
        ; activation before the save
        for i, h in seq
            if h = want && i > 1 {
                seq.RemoveAt(i), seq.InsertAt(1, want)
                break
            }
        if seq.Length {
            vs := Win32.LTRB(SysGet(76), SysGet(77), SysGet(76) + SysGet(78), SysGet(77) + SysGet(79))   ; the virtual screen
            loop 2 {
                if SnapSplit._Stacked(seq, vs)
                    break
                i := seq.Length
                while i >= 1
                    SnapSplit._ToTop(seq[i--])
                res.raised++
            }
        }
        Stage("stacked")
        res.active := want
        for it in items
            res.windows.Push({entry: it.entry, hwnd: it.hwnd, how: it.how, state: it.state, monitor: it.monitor, target: it.target
                , moved: it.moved, result: it.result})
    }

    ; SetForegroundWindow with this thread's and the target's input attached to the foreground window's
    ; thread, which Windows often allows where a plain call from a background process is refused (measured on
    ; the VM: the plain call failed after every restore; this worked in 26 ms with Windows Terminal in front,
    ; not with Paint in front, where WinActivate's further fallbacks took 85 to 130 ms; docs section 17).
    ; Not when the foreground window does not answer: attaching to a hung thread can block.
    static _ForegroundAttached(want) {
        fgw := DllCall("GetForegroundWindow", "ptr")
        if !fgw || DllCall("IsHungAppWindow", "ptr", fgw, "int")
            return false
        ft := DllCall("GetWindowThreadProcessId", "ptr", fgw, "ptr", 0, "uint"), me := DllCall("GetCurrentThreadId", "uint")
        tt := DllCall("GetWindowThreadProcessId", "ptr", want, "ptr", 0, "uint")
        a1 := ft != me && DllCall("AttachThreadInput", "uint", me, "uint", ft, "int", 1)
        a2 := tt != me && tt != ft && DllCall("AttachThreadInput", "uint", tt, "uint", ft, "int", 1)
        try {
            DllCall("SetForegroundWindow", "ptr", want)
            DllCall("BringWindowToTop", "ptr", want)
        } finally {
            if a1
                DllCall("AttachThreadInput", "uint", me, "uint", ft, "int", 0)
            if a2
                DllCall("AttachThreadInput", "uint", tt, "uint", ft, "int", 0)
        }
        return DllCall("GetForegroundWindow", "ptr") = want
    }

    static _St(it) => IsObject(it.result) ? it.result.status : ""

    static _PrimaryOf(mons) {
        for m in mons
            if m.primary
                return m
        return mons.Length ? mons[1] : ""
    }

    static _SpotAfter(a, b) {
        al := a.state = "maximized" ? a.lm.work.l : a.target.l, bl := b.state = "maximized" ? b.lm.work.l : b.target.l
        at := a.state = "maximized" ? a.lm.work.t : a.target.t, bt := b.state = "maximized" ? b.lm.work.t : b.target.t
        return al > bl || al = bl && (at > bt || at = bt && a.entry > b.entry)
    }

    ; the next taskbar candidate that answers for a blank spot; none left: the spot stays empty
    static _NextFill(sp, queue, used) {
        sp.hwnd := 0, sp.how := "", sp.result := ""
        while queue.Length {
            h := queue.RemoveAt(1)
            if used.Has(h) || !Win32.IsWindow(h) || !this._Answers(h)
                continue
            used[h] := 1
            sp.hwnd := h, sp.how := "fill"
            return true
        }
        return false
    }

    ; A fill that refused its spot (6.3): the spot takes the next candidate in taskbar order, also one that
    ; was meant for a spot further right that is not placed yet; those spots take the candidates after it in
    ; turn, and the last one may be left empty. Spots already placed keep their windows. spots: left to right.
    static _Refill(sp, spots, queue, used) {
        later := [], back := [], after := false
        for s in spots {
            if s = sp {
                after := true
                continue
            }
            ; a maximized spot is placed before any normal one: from a normal spot's refusal on, they stay
            if after && !IsObject(s.result) && (s.state = "normal" || sp.state = "maximized") {
                later.Push(s)
                if s.hwnd && s.how = "fill"
                    back.Push(s.hwnd), used.Delete(s.hwnd)
                s.hwnd := 0, s.how := "", s.moved := false
            }
        }
        if back.Length
            queue.InsertAt(1, back*)
        sp.moved := false
        this._NextFill(sp, queue, used)
        for s in later
            this._NextFill(s, queue, used)
    }

    ; not hung, and answers WM_NULL within 30 ms
    static _Answers(h) => !DllCall("IsHungAppWindow", "ptr", h, "int")
        && DllCall("SendMessageTimeoutW", "ptr", h, "uint", 0, "ptr", 0, "ptr", 0, "uint", 2, "uint", 30, "ptr*", &reply := 0, "ptr")

    static _Live(h) {
        w := {hwnd: h, pid: 0, exe: "", title: "", class: Win32.ClassName(h), app: Taskbar.AppId(h), hung: DllCall("IsHungAppWindow", "ptr", h, "int")}
        DllCall("GetWindowThreadProcessId", "ptr", h, "uint*", &pid := 0)
        w.pid := pid
        try w.exe := WinGetProcessName(h)
        try w.title := RegExReplace(WinGetTitle(h), "[\r\n]", " ")
        return w
    }

    ; WINDOWPLACEMENT with a restore rectangle in desktop coordinates (converted to workspace coordinates
    ; of its monitor, except for tool windows), showCmd and flags
    static _Placement(h, rect, lm, showCmd, flags) {
        wp := Win32.GetPlacement(h)
        dx := 0, dy := 0
        if !(Win32.ExStyle(h) & 0x80)
            dx := lm.work.l - lm.mon.l, dy := lm.work.t - lm.mon.t
        NumPut("uint", flags, wp, 4)
        NumPut("uint", showCmd, wp, 8)
        NumPut("int", rect.l - dx, "int", rect.t - dy, "int", rect.r - dx, "int", rect.b - dy, wp, 28)
        return wp
    }

    static _NormalRect(h, lm) {
        n := Win32.RectFromBuf(Win32.GetPlacement(h), 28)
        dx := 0, dy := 0
        if !(Win32.ExStyle(h) & 0x80)
            dx := lm.work.l - lm.mon.l, dy := lm.work.t - lm.mon.t
        return Win32.LTRB(n.l + dx, n.t + dy, n.r + dx, n.b + dy)
    }

    static _ToMinimized(it) {
        h := it.hwnd
        flags := NumGet(Win32.GetPlacement(h), 4, "uint")
        if Win32.IsIconic(h) && Win32.RectEq(this._NormalRect(h, it.lm), it.target) && ((flags & 2) ? 1 : 0) = (it.e.maxOnRestore ? 1 : 0) {
            it.result := {status: "minimized", reason: "in-place"}
            return
        }
        ok := Win32.SetPlacement(h, this._Placement(h, it.target, it.lm, 7, 4 | (it.e.maxOnRestore ? 2 : 0)))   ; SW_SHOWMINNOACTIVE, async
        it.result := ok ? {status: "minimized", reason: ""} : {status: "refused", reason: A_LastError = 5 ? "access-denied" : "failed:" A_LastError}
        it.moved := ok ? true : false
    }

    static _ToMaximized(it, spots, queue, used) {
        loop {
            h := it.hwnd
            if !h
                return
            if Win32.IsZoomed(h) && Win32.MonitorOfWindow(h) = it.lm.hmon && Win32.RectEq(this._NormalRect(h, it.lm), it.target) {
                it.result := {status: "maximized", reason: "in-place"}
                return
            }
            if !Snap.Animate
                Win32.DwmSetInt(h, 3, 1), this._transOff.Push(h)                 ; DWMWA_TRANSITIONS_FORCEDISABLED
            ok := true
            if Win32.IsZoomed(h) && Win32.MonitorOfWindow(h) != it.lm.hmon       ; maximized on another monitor: normal there first
                ok := Win32.SetPlacement(h, this._Placement(h, it.target, it.lm, 4, 4))
            if ok
                ok := Win32.SetPlacement(h, this._Placement(h, it.target, it.lm, 3, 4))   ; SW_SHOWMAXIMIZED, async
            if ok {
                it.result := {status: "maximized", reason: ""}, it.moved := true
                return
            }
            why := A_LastError = 5 ? "access-denied" : "failed:" A_LastError
            if it.how != "fill" {
                it.result := {status: "refused", reason: why}
                return
            }
            this._Refill(it, spots, queue, used)                                 ; a fill that refuses: the next one
        }
    }

    static _TransitionsOn() {
        for h in this._transOff
            if Win32.IsWindow(h)
                Win32.DwmSetInt(h, 3, 0)
        this._transOff := []
    }

    ; ================================================================ pure parts (the tests call them)

    ; Title similarity (6.1): 2 * common words / (words of a + words of b); a word is a run of letters and
    ; digits, compared lower-cased, counted with repeats.
    static Similarity(a, b) {
        wa := this._Words(a), wb := this._Words(b)
        na := 0, nb := 0, common := 0
        for w, c in wa
            na += c
        for w, c in wb
            nb += c
        if !na || !nb
            return 0
        for w, c in wa
            if wb.Has(w)
                common += Min(c, wb[w])
        return 2 * common / (na + nb)
    }

    static _Words(s) {
        m := Map(), pos := 1
        s := StrLower(s)
        while pos := RegExMatch(s, "[\p{L}\p{N}]+", &mm, pos) {
            w := mm[0]
            m[w] := m.Get(w, 0) + 1
            pos += mm.Len
        }
        return m
    }

    static _SameApp(e, w) => e.exe = w.exe && (e.app = "" || w.app = "" || e.app == w.app)

    ; Match entries to live windows (6.1). entries and live: [{exe, title, class, app, hwnd, pid}], both top of
    ; the stacking first. Returns, per entry, {live: index or 0, how: "hwnd" | "title" | "similar" | "app" | ""}.
    ; Each live window is the match of at most one entry. The title decides first: a saved window shows its
    ; saved title wherever a window has that title now; the same window only where none has.
    static Match(entries, live) {
        out := [], used := Map()
        for e in entries
            out.Push({live: 0, how: ""})
        ; the same window: handle and process id, exe and class (handles are reused)
        Same(e, w) => e.hwnd && w.hwnd = e.hwnd && w.pid = e.pid && e.exe = w.exe && e.class == w.class
        SameTitle(e, w) => SnapSave._SameApp(e, w) && Trim(e.title, " `t") == Trim(w.title, " `t")
        ; Reserve URL slots before any title or handle matching. Two pages can have the same title.
        if this.BrowserUrls {
            for i, e in entries {
                if !(url := BrowserPages.Page(e))
                    continue
                best := 0
                for j, w in live {
                    if used.Has(j) || w.exe != e.exe || !(BrowserPages.Page(w) == url)
                        continue
                    if !best || Same(e, w)
                        best := j
                }
                out[i] := {live: best, how: "page"}
                if best
                    used[best] := 1
            }
        }
        ; tier 1a: the same window, and its title unchanged
        for i, e in entries {
            if out[i].how != ""
                continue
            for j, w in live
                if !used.Has(j) && Same(e, w) && SameTitle(e, w) {
                    out[i] := {live: j, how: "hwnd"}, used[j] := 1
                    break
                }
        }
        ; tier 1b: same app, same title; same class first, then the higher live window
        for i, e in entries {
            if out[i].how != ""
                continue
            best := 0
            for j, w in live
                if !used.Has(j) && SameTitle(e, w)
                    if !best || e.class == w.class && !(e.class == live[best].class)
                        best := j
            if best
                out[i] := {live: best, how: "title"}, used[best] := 1
        }
        ; tier 1c: the same window with another title now (a browser whose tab changed)
        for i, e in entries {
            if out[i].how != ""
                continue
            for j, w in live
                if !used.Has(j) && Same(e, w) {
                    out[i] := {live: j, how: "hwnd"}, used[j] := 1
                    break
                }
        }
        ; tier 2: same app, similar title; pairs best first over all entries at once
        pairs := []
        for i, e in entries {
            if out[i].how != ""
                continue
            for j, w in live
                if !used.Has(j) && this._SameApp(e, w) && (s := this.Similarity(e.title, w.title)) > 0
                    pairs.Push({i: i, j: j, s: s, c: e.class == w.class})
        }
        this._Greedy(pairs, out, used, "similar", true)
        ; tier 3: same app; same class first, then the earlier entry, then the higher live window
        pairs := []
        for i, e in entries {
            if out[i].how != ""
                continue
            for j, w in live
                if !used.Has(j) && this._SameApp(e, w)
                    pairs.Push({i: i, j: j, s: 0, c: e.class == w.class})
        }
        this._Greedy(pairs, out, used, "app", false)
        return out
    }

    static _Greedy(pairs, out, used, how, bySim) {
        Before(a, b) {                                   ; does pair a come before pair b?
            if bySim && a.s != b.s
                return a.s > b.s
            if a.c != b.c
                return a.c
            if a.i != b.i
                return a.i < b.i
            return a.j < b.j
        }
        loop pairs.Length - 1 {
            i := A_Index + 1, v := pairs[i], k := i - 1
            while k >= 1 && Before(v, pairs[k])
                pairs[k + 1] := pairs[k], k--
            pairs[k + 1] := v
        }
        for p in pairs
            if !out[p.i].live && !used.Has(p.j)
                out[p.i] := {live: p.j, how: how}, used[p.j] := 1
    }

    ; The live monitor that stands for a saved one (6.2): same id, same name and rectangle, same rectangle,
    ; same name, else the primary. Returns {monitor, how}. A live monitor whose id is known and differs from
    ; a known saved id is another monitor: the name and rectangle rules never pick it (the saved one is gone,
    ; and the screen that took its place on the desktop is not it).
    static MapMonitor(saved, live) {
        if saved.id != ""
            for m in live
                if m.id = saved.id
                    return {monitor: m, how: "id"}
        Other(m) => saved.id != "" && m.id != "" && m.id != saved.id
        for m in live
            if !Other(m) && m.name = saved.name && Win32.RectEq(m.mon, saved.mon)
                return {monitor: m, how: "name+rect"}
        for m in live
            if !Other(m) && Win32.RectEq(m.mon, saved.mon)
                return {monitor: m, how: "rect"}
        for m in live
            if !Other(m) && m.name = saved.name
                return {monitor: m, how: "name"}
        return {monitor: this._PrimaryOf(live), how: "primary"}
    }

    ; A rectangle mapped proportionally from work area a onto work area b, every edge on its own, then made
    ; no larger than b and shifted (not resized) into it (6.2).
    static MapRect(r, a, b) {
        MapX(px) => b.l + Floor((px - a.l) * b.w / a.w + 0.5)
        MapY(py) => b.t + Floor((py - a.t) * b.h / a.h + 0.5)
        l := MapX(r.l), rr := MapX(r.r), t := MapY(r.t), bb := MapY(r.b)
        w := Min(rr - l, b.w), h := Min(bb - t, b.h)
        l := Max(Min(l, b.r - w), b.l), t := Max(Min(t, b.b - h), b.t)
        return Win32.LTRB(l, t, l + w, t + h)
    }

    ; ================================================================ the file (section 4)

    static _RectText(r) => r.l "," r.t "," r.w "," r.h

    static _RectParse(s) {
        p := StrSplit(s, ",", " `t")
        if p.Length != 4
            return ""
        for v in p
            if !IsInteger(v)
                return ""
        if Integer(p[3]) <= 0 || Integer(p[4]) <= 0
            return ""
        return Win32.LTRB(Integer(p[1]), Integer(p[2]), Integer(p[1]) + Integer(p[3]), Integer(p[2]) + Integer(p[4]))
    }

    ; the slots as file text (CR LF)
    static Format(slots) {
        n := "`r`n"
        t := "; ahk-gordon saved arrangements (scripts\windows\snap-save.ahk). Rectangles are left,top,width,height in physical" n
            . "; pixels of the whole desktop. You may edit this file; comments are not kept by the next save." n
            . "version=1" n
        for s, A in slots {
            if !IsObject(A)
                continue
            t .= n "[slot " s "]" n "saved=" A.saved n "active=" A.active n "monitors=" A.monitors.Length n "windows=" A.windows.Length n
            for k, m in A.monitors
                t .= n "[slot " s " monitor " k "]" n "name=" m.name n "id=" m.id n "primary=" (m.primary ? 1 : 0) n
                    . "rect=" this._RectText(m.mon) n "work=" this._RectText(m.work) n "dpi=" m.dpi n
            for k, e in A.windows {
                t .= n "[slot " s " window " k "]" n "exe=" e.exe n "title=" RegExReplace(e.title, "[\r\n]", " ") n
                    . "class=" e.class n "app=" e.app n "state=" e.state n "monitor=" e.monitor n
                if url := BrowserPages.Page(e)
                    t .= "page=" BrowserPages.Seal(url) n
                if e.state = "normal"
                    t .= "frame=" this._RectText(e.frame) n (e.square ? "square=1" n : "")
                else
                    t .= "restore=" this._RectText(e.restore) n
                if e.state = "minimized"
                    t .= "maxOnRestore=" (e.maxOnRestore ? 1 : 0) n
                if e.hwnd
                    t .= "hwnd=" Format("0x{:X}", e.hwnd) n "pid=" e.pid n
            }
        }
        return t
    }

    ; file text -> slots (an Array of Slots arrangements or ""); "" when the text has no version=1
    static Parse(text) {
        slots := []
        loop this.Slots
            slots.Push("")
        secs := [], cur := "", version := false
        for line in StrSplit(text, "`n", "`r") {
            line := Trim(line, " `t")
            if line = "" || SubStr(line, 1, 1) = ";"
                continue
            if RegExMatch(line, "^\[(.*)\]$", &m) {
                cur := {name: Trim(m[1]), kv: Map()}
                cur.kv.CaseSense := false
                secs.Push(cur)
                continue
            }
            if !(p := InStr(line, "="))
                continue
            k := Trim(SubStr(line, 1, p - 1), " `t"), v := Trim(SubStr(line, p + 1), " `t")
            if !IsObject(cur) {
                if k = "version" && v = "1"
                    version := true
                continue
            }
            cur.kv[k] := v
        }
        if !version
            return ""
        mons := Map(), wins := Map()
        for sec in secs {
            if RegExMatch(sec.name, "i)^slot (\d+)$", &m) {
                n := Integer(m[1])
                if n >= 1 && n <= this.Slots
                    slots[n] := {saved: sec.kv.Get("saved", ""), active: this._Int(sec.kv.Get("active", "0")), monitors: [], windows: []}
            }
        }
        for sec in secs {
            if RegExMatch(sec.name, "i)^slot (\d+) monitor (\d+)$", &m) {
                n := Integer(m[1])
                if n < 1 || n > this.Slots || !IsObject(slots[n])
                    continue
                mon := this._RectParse(sec.kv.Get("rect", "")), work := this._RectParse(sec.kv.Get("work", ""))
                if !IsObject(mon)
                    continue
                if !IsObject(work)
                    work := mon
                mons[n "," Integer(m[2])] := {k: Integer(m[2]), slot: n, name: sec.kv.Get("name", ""), id: sec.kv.Get("id", "")
                    , primary: this._Int(sec.kv.Get("primary", "0")), mon: mon, work: work, dpi: this._Int(sec.kv.Get("dpi", "96"))}
            } else if RegExMatch(sec.name, "i)^slot (\d+) window (\d+)$", &m) {
                n := Integer(m[1])
                if n < 1 || n > this.Slots || !IsObject(slots[n])
                    continue
                kv := sec.kv
                e := {k: Integer(m[2]), exe: kv.Get("exe", ""), title: kv.Get("title", ""), class: kv.Get("class", ""), app: kv.Get("app", "")
                    , state: StrLower(kv.Get("state", "normal")), monitor: this._Int(kv.Get("monitor", "0")), frame: "", restore: ""
                    , maxOnRestore: this._Int(kv.Get("maxOnRestore", "0")), square: this._Int(kv.Get("square", "0"))
                    , hwnd: this._Int(kv.Get("hwnd", "0")), pid: this._Int(kv.Get("pid", "0")), slot: n}
                if e.exe = ""
                    continue
                if BrowserPages.Supported(e) && kv.Has("page")
                    e.url := BrowserPages.Unseal(kv["page"])
                if e.state = "normal" {
                    if !IsObject(e.frame := this._RectParse(kv.Get("frame", "")))
                        continue
                } else if e.state = "maximized" || e.state = "minimized" {
                    if !IsObject(e.restore := this._RectParse(kv.Get("restore", "")))
                        continue
                } else
                    continue
                wins[n "," e.k] := e
            }
        }
        ; in their numbers' order; the monitor numbers of the windows renumbered to the kept monitors
        for n, A in slots {
            if !IsObject(A)
                continue
            renum := Map()
            for m in this._SortedByK(mons, n, renum)
                A.monitors.Push(m)
            prim := 0
            for i, m in A.monitors
                if m.primary
                    prim := i
            wrenum := Map()
            for e in this._SortedByK(wins, n, wrenum) {
                e.monitor := renum.Has(e.monitor) ? renum[e.monitor] : prim ? prim : A.monitors.Length ? 1 : 0
                A.windows.Push(e)
            }
            A.active := wrenum.Get(A.active, 0)          ; the window it names, wherever that ended up
            if !A.windows.Length
                slots[n] := ""                           ; nothing left to bring back
        }
        return slots
    }

    ; the monitor or window sections of one slot in their numbers' order; renum: old number -> new, filled
    static _SortedByK(map, slot, renum := "") {
        list := []
        for key, v in map
            if v.HasOwnProp("slot") && v.slot = slot
                list.Push(v)
        loop list.Length - 1 {
            i := A_Index + 1, v := list[i], k := i - 1
            while k >= 1 && list[k].k > v.k
                list[k + 1] := list[k], k--
            list[k + 1] := v
        }
        for i, v in list {
            if IsObject(renum)
                renum[v.k] := i
            v.DeleteProp("k"), v.DeleteProp("slot")
        }
        return list
    }

    static _Int(s) {
        s := Trim(s)
        return IsInteger(s) ? Integer(s) : 0
    }

    static _FileSig() {
        try
            return FileGetTime(this.File, "M") "|" FileGetSize(this.File)
        catch
            return ""
    }

    ; read the file again when it changed since the script last read or wrote it (a hand edit, a deleted file)
    static _Reload() {
        if this._unsaved
            return
        sig := this._FileSig()
        if sig == this._sig
            return
        this._sig := sig
        slots := ""
        this._bad := false
        if sig != "" {
            try
                slots := this.Parse(FileRead(this.File, "UTF-8"))
            if !IsObject(slots)
                this._bad := true
        }
        if !IsObject(slots) {
            slots := []
            loop this.Slots
                slots.Push("")
        }
        this._slots := slots
    }

    ; the whole file from memory: to <file>.tmp, the old file to <file>.bak (or .bad), then moved over it
    static _Write() {
        f := this.File
        try {
            text := this.Format(this._slots)
            if FileExist(f)
                FileCopy(f, f (this._bad ? ".bad" : ".bak"), true)
            fo := FileOpen(f ".tmp", "w", "UTF-8-RAW")
            fo.Write(text)
            fo.Close()
            FileMove(f ".tmp", f, true)
            this._sig := this._FileSig(), this._unsaved := false, this._bad := false
            return true
        } catch {
            this._unsaved := true
            return false
        }
    }

    ; ================================================================ result, log, tooltip

    static _Finish(res) {
        this.Last := res
        if this.LogFile != ""
            try FileAppend(this._Json(res) "`n", this.LogFile, "UTF-8-RAW")
        if this.Notify
            this._Tip(this.Message(res))
    }

    ; the tooltip text of a result (section 3)
    static Message(res) {
        head := "Arrangement " res.slot
        Win(count) => count " window" (count = 1 ? "" : "s")
        if res.action = "save" {
            switch res.status {
                case "none": return head " not saved: no windows open"
                case "write-failed": return head " not saved: cannot write " this.File
            }
            s := head " saved: " Win(res.windows) (res.monitors > 1 ? " on " res.monitors " monitors" : "")
            if res.pages
                s .= ", " res.pages " web page" (res.pages = 1 ? "" : "s")
            if res.replaced != ""
                s .= "`nReplaced the one from " SubStr(res.replaced, 1, 16)
            return s
        }
        switch res.status {
            case "empty": return head " is empty" (this.SaveKeys.Has(res.slot) ? ". " this.SaveKeys[res.slot] " saves one" : "")
            case "none": return head (res.missingPages ? ": could not restore the saved web pages" : ": none of its windows are open")
        }
        if res.matched = res.entries && !res.stuck
            return head ": all " Win(res.entries) " back in place"
        s := head ": " res.matched " of " Win(res.entries) " back in place"
        if res.missingPages
            s .= "`n" res.missingPages " web page" (res.missingPages = 1 ? "" : "s") " could not be restored"
        if res.filled
            s .= "`n" res.filled " empty spot" (res.filled = 1 ? "" : "s") " filled from the taskbar"
        if res.empty
            s .= "`n" res.empty " spot" (res.empty = 1 ? "" : "s") " left empty"
        if res.stuck
            s .= "`n" Win(res.stuck) " could not be moved"
        if res.filled && res.taskbar = "unreadable"
            s .= "`nTaskbar not readable: filled with the most recent windows"
        return s
    }

    static _Tip(msg) {
        ToolTip(msg, , , 20)
        SetTimer(this._tipOff, -this.TipMs)
    }

    static _Json(res) {
        Q(v) => '"' StrReplace(StrReplace(StrReplace(StrReplace(v, "\", "\\"), '"', '\"'), "`n", "\n"), "`r", "\r") '"'
        QRect(rc) => IsObject(rc) ? Q(Win32.RectStr(rc)) : '""'
        QHwnd(hw) => Q(Format("0x{:X}", hw))
        if res.action = "save"
            return '{"action":"save","slot":' res.slot ',"status":' Q(res.status) ',"windows":' res.windows ',"monitors":' res.monitors
                . ',"replaced":' Q(res.replaced) ',"ms":' res.ms ',"tooltip":' Q(this.Message(res)) '}'
        w := ""
        for x in res.windows {
            r := x.result, rj := ""
            if IsObject(r) && r.HasOwnProp("grid")
                rj := Snap.ResultJson(r)
            else if IsObject(r)
                rj := '{"status":' Q(r.status) ',"reason":' Q(r.reason) '}'
            else
                rj := '""'
            w .= (w = "" ? "" : ",") '{"entry":' x.entry ',"hwnd":' QHwnd(x.hwnd) ',"how":' Q(x.how) ',"state":' Q(x.state)
                . ',"monitor":' Q(x.monitor) ',"target":' QRect(x.target) ',"moved":' (x.moved ? "true" : "false") ',"result":' rj '}'
        }
        return '{"action":"restore","slot":' res.slot ',"status":' Q(res.status) ',"ms":' res.ms ',"taskbar":' Q(res.taskbar)
            . ',"taskbarMs":' res.taskbarMs ',"entries":' res.entries ',"matched":' res.matched ',"filled":' res.filled ',"empty":' res.empty
            . ',"stuck":' res.stuck ',"active":' QHwnd(res.active) ',"focus":' Q(res.focus) ',"raised":' res.raised ',"stages":' Q(res.stages) ',"tooltip":' Q(this.Message(res)) ',"windows":[' w ']}'
    }
}

; ==================================================================== global helpers

SnapSaveSlot(n) => SnapSave.Save(n)
SnapRestoreSlot(n) => SnapSave.Restore(n)

; Register a table of [key, "save" | "restore", slot] rows under one modifier, as SnapSplitBind does: buffered,
; Critical to the end of the press, and a held key saves or restores once, not once per key repeat.
SnapSaveBind(modifier, table) {
    SnapSave.Init()
    SnapSplit.Init()
    for row in table {
        if !(row[2] = "save" || row[2] = "restore")
            throw ValueError("SnapSaveBind: action must be save or restore, not " row[2], -1)
        hk := Shortcut.Hotkey(modifier, row[1]), key := Shortcut.Key(row[1])
        if row[2] = "save" && !SnapSave.SaveKeys.Has(row[3])
            SnapSave.SaveKeys[row[3]] := Shortcut.Text(hk)
        Hotkey(hk, _SnapSaveAction(key, row[2], row[3]), "B")
        Hotkey("~*" key " up", _SnapSplitRelease(key))
        Shortcut.Register(hk)
    }
}

_SnapSaveAction(key, action, slot) {
    if action = "save"
        return (*) => (Critical("On"), SnapSplit.Held(key) ? 0 : SnapSave.Save(slot))
    return (*) => (Critical("On"), SnapSplit.Held(key) ? 0 : SnapSave.Restore(slot))
}
