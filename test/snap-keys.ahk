#Requires AutoHotkey v2.0
#SingleInstance Off
; snap-keys.ahk -- press the REAL default hotkeys at a running C:\ahk-gordon\main.ahk and time each snap
; from outside. Shares no code with lib\snap.ahk: its own key table, its own cell arithmetic, its own clock.
;
;   test/vm.sh main                                          start main.ahk on the VM
;   test/vm.sh run snap-keys.ahk explorer                    scenario 3
;   test/vm.sh run snap-keys.ahk notepad explorer edge taskmgr   scenario 26
;
; For every kind and every key: the window is put floating and activated, the key is sent (SendLevel 1,
; or another script's hook hotkeys ignore it), and the DWM frame is polled without sleeping for 800 ms.
; frameMs = time from the send until the frame first sat on its final rectangle. Pass: the final
; rectangle is the cell (or, for a window held back by its own minimum / maximum size, a frame anchored
; in the cell as docs/design.md section 5 says), frameMs < 400, the window is still the active one.
; Exit code 1 on any failure.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
SendLevel(1)

; key, cols, rows, col, row, colSpan, rowSpan: the default table of hotkeys.ahk, written out again here
KEYS := [["Left", 2, 1, 1, 1, 1, 1], ["Right", 2, 1, 2, 1, 1, 1], ["Up", 1, 2, 1, 1, 1, 1], ["Down", 1, 2, 1, 2, 1, 1]
    , ["u", 2, 2, 1, 1, 1, 1], ["i", 2, 2, 2, 1, 1, 1], ["j", 2, 2, 1, 2, 1, 1], ["k", 2, 2, 2, 2, 1, 1]
    , ["d", 3, 1, 1, 1, 1, 1], ["f", 3, 1, 2, 1, 1, 1], ["g", 3, 1, 3, 1, 1, 1], ["e", 3, 1, 1, 1, 2, 1], ["t", 3, 1, 2, 1, 2, 1]
    , ["c", 4, 1, 1, 1, 1, 1], ["v", 4, 1, 2, 1, 2, 1], ["b", 4, 1, 4, 1, 1, 1]
    , ["y", 1, 3, 1, 1, 1, 1], ["h", 1, 3, 1, 2, 1, 1], ["n", 1, 3, 1, 3, 1, 1], ["o", 1, 3, 1, 1, 1, 2], ["l", 1, 3, 1, 2, 1, 2]
    , ["7", 3, 2, 1, 1, 1, 1], ["8", 3, 2, 2, 1, 1, 1], ["9", 3, 2, 3, 1, 1, 1], ["m", 3, 2, 1, 2, 1, 1], [",", 3, 2, 2, 2, 1, 1]
    , [".", 3, 2, 3, 2, 1, 1], ["Enter", 1, 1, 1, 1, 1, 1]]

kinds := []
for a in A_Args
    kinds.Push(a)
if !kinds.Length
    kinds := ["explorer"]
DetectHiddenWindows(true)
mainUp := WinExist("ahk-gordon\main.ahk ahk_class AutoHotkey")
DetectHiddenWindows(false)
if !mainUp {
    Say('{"error":"main.ahk is not running: test/vm.sh main"}')
    ExitApp(1)
}
; open missing kinds through apps.ahk (stdout redirected: apps.ahk prints)
have := Map()
for e in ReadRegistry()
    have[e.kind] := e.hwnd
miss := ""
for k in kinds
    if !have.Has(k)
        miss .= " " k
if miss != ""
    RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open' miss ' > C:\ahk-gordon\run\apps-open.log 2>&1"', , "Hide")
have := Map()
for e in ReadRegistry()
    have[e.kind] := e.hwnd

fails := 0, times := Map()
for k in kinds {
    if !have.Has(k) {
        Out({kind: k, FAIL: "could not open"}), fails++
        continue
    }
    hwnd := have[k], times[k] := []
    EnsureRestored(hwnd)
    for row in KEYS {
        key := row[1]
        DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 170, "int", 90, "int", 720, "int", 520, "uint", 0x0014)
        WinActivate(hwnd)
        WinWaitActive(hwnd, , 2)
        Sleep(250)
        wa := WorkAreaOf(hwnd).wa
        want := Cell(wa, row[2], row[3], row[4], row[5], row[6], row[7])
        start := FrameOf(hwnd), last := RectStr(start), lastChange := -1
        t0 := QPC()
        SendEvent("^#!" (StrLen(key) > 1 ? "{" key "}" : key))
        tSent := QPC() - t0
        hit := -1
        loop {
            ms := QPC() - t0
            f := FrameOf(hwnd), s := RectStr(f)
            if s != last
                last := s, lastChange := ms
            if hit < 0 && RectEq(f, want)
                hit := ms
            if ms > 800
                break
        }
        fin := FrameOf(hwnd)
        a := WinExist("A")
        exact := RectEq(fin, want)
        isAnch := !exact && Anchored(fin, want, wa) && lastChange >= 0
        frameMs := exact ? hit : isAnch ? lastChange : -1
        ok := (exact || isAnch) && frameMs >= 0 && frameMs < 400 && a = hwnd
        if !ok
            fails++
        if frameMs >= 0
            times[k].Push(frameMs)
        Out({kind: k, key: "Ctrl+Win+Alt+" key, cell: RectStr(want), frame: RectStr(fin), result: exact ? "exact" : isAnch ? "size-limit (anchored)" : "WRONG"
            , err: InsStr(RectErr(fin, want)), sendMs: Round(tSent, 1), frameMs: frameMs < 0 ? "never" : Round(frameMs, 1), stillActive: a = hwnd, pass: ok})
    }
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", 170, "int", 90, "int", 720, "int", 520, "uint", 0x0014)
}
for k, list in times
    if list.Length
        Out({timing: k, keys: list.Length, medianMs: Median(list), worstMs: Round(Max(list*), 1)})
Out({summary: "snap-keys", kinds: kinds.Length, keys: KEYS.Length, fails: fails, pass: fails = 0})
ExitApp(fails ? 1 : 0)

Cell(wa, cols, rows, col, row, cs, rs) {
    xl := wa.l + Floor((col - 1) * wa.w / cols), xr := wa.l + Floor((col - 1 + cs) * wa.w / cols)
    yt := wa.t + Floor((row - 1) * wa.h / rows), yb := wa.t + Floor((row - 1 + rs) * wa.h / rows)
    return MkRect(xl, yt, xr - xl, yb - yt)
}

; a window held back by its own size, placed by the anchor rule of docs/design.md section 5: left (or, in a
; cell touching only the right work-area edge, right) edge flush, top (or bottom) edge flush, then pulled
; back inside the right / bottom work-area edge; the left / top work-area edge wins last. Whatever the
; rule says, a frame that fits the work area must be inside it on all four sides.
Anchored(f, c, wa) {
    if !f || (f.w = c.w && f.h = c.h)
        return false
    ax := (c.r = wa.r && c.l != wa.l) ? c.r - f.w : c.l
    ay := (c.b = wa.b && c.t != wa.t) ? c.b - f.h : c.t
    ax := Max(Min(ax, wa.r - f.w), wa.l), ay := Max(Min(ay, wa.b - f.h), wa.t)
    inside := f.l >= wa.l && f.t >= wa.t && (f.w > wa.w || f.r <= wa.r) && (f.h > wa.h || f.b <= wa.b)
    return f.l = ax && f.t = ay && inside
}

Median(list) {
    a := list.Clone(), n := a.Length
    loop n - 1 {
        i := A_Index + 1, v := a[i], j2 := i - 1
        while j2 >= 1 && a[j2] > v
            a[j2 + 1] := a[j2], j2--
        a[j2 + 1] := v
    }
    return Round(Mod(n, 2) ? a[(n + 1) // 2] : (a[n // 2] + a[n // 2 + 1]) / 2, 1)
}
