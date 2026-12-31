#Requires AutoHotkey v2.0
#SingleInstance Off
; chord-tap.ahk -- a snap chord tapped by a QMK keyboard must not leave a modifier down (docs/design.md section 9).
; Needs a running main.ahk (test/vm.sh main) and an open notepad (apps.ahk open notepad).
;
;   test/vm.sh run chord-tap.ahk [presses] [parts]      presses per gap, default 27; parts of taps,held,tips
;
; A keyboard's tap dance sends Ctrl+Shift+Alt+F13 as four reports a millisecond or so apart: modifiers down,
; key down, key up, modifiers up. The modifiers are therefore released while main.ahk is still handling the
; hotkey, which a person's fingers never do. Each report is one SendInput call of plain events (no AutoHotkey
; marker), as a keyboard's are. 150 ms after each chord no Ctrl, Shift, Alt or Win may be down.
; Then the opposite: Ctrl (left, then right) held with Shift and Alt over one snap must still be down after it.
; One JSON line per gap and per held side; exit code 1 if any check fails.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
n := A_Args.Length ? Integer(A_Args[1]) : 27
parts := A_Args.Length > 1 ? A_Args[2] : "taps,held,tips"
hwnd := 0
for e in ReadRegistry()
    if e.kind = "notepad"
        hwnd := e.hwnd
if !hwnd {
    Say("notepad is not open (apps.ahk open notepad)")
    ExitApp(2)
}
MODS := [[0xA2, 0], [0xA0, 0], [0xA4, 0]]                   ; LCtrl, LShift, LAlt
SIDES := Map("LCtrl", 0xA2, "RCtrl", 0xA3, "LShift", 0xA0, "RShift", 0xA1, "LAlt", 0xA4, "RAlt", 0xA5, "LWin", 0x5B, "Ctrl", 0x11)

Report(keys, up) {                                          ; one keyboard report: its events in one SendInput call
    static size := A_PtrSize = 8 ? 40 : 28, off := A_PtrSize = 8 ? 8 : 4
    buf := Buffer(size * keys.Length, 0)
    for i, k in keys {
        o := (i - 1) * size
        NumPut("uint", 1, buf, o)
        NumPut("ushort", k[1], "ushort", DllCall("MapVirtualKey", "uint", k[1], "uint", 0, "uint"), "uint", (up ? 2 : 0) | (k[2] ? 1 : 0), buf, o + off)
    }
    DllCall("SendInput", "uint", keys.Length, "ptr", buf, "int", size)
}
Gap(ms) {
    DllCall("QueryPerformanceFrequency", "int64*", &f := 0), DllCall("QueryPerformanceCounter", "int64*", &t0 := 0)
    loop
        DllCall("QueryPerformanceCounter", "int64*", &t := 0)
    until (t - t0) * 1000 / f >= ms
}
IsDown(vk) => DllCall("GetAsyncKeyState", "int", vk, "short") < 0
DownNow() {
    s := ""
    for name, vk in SIDES
        if IsDown(vk)
            s .= (s = "" ? "" : "+") name
    return s
}
ReleaseAll() {
    for name, vk in SIDES
        if name != "Ctrl" && IsDown(vk)
            Report([[vk, name = "RCtrl" || name = "RAlt" || name = "LWin"]], true)
}

bad := 0
WinActivate(hwnd), WinWaitActive(hwnd, , 2)
for ms in InStr(parts, "taps") ? [0.1, 0.2, 0.3, 0.45, 0.6, 1, 2, 4] : [] {
    stuck := 0, moved := 0, what := ""
    loop n {
        fk := [[0x7C + Mod(A_Index - 1, 9), 0]]             ; F13 to F21
        before := RectStr(FrameOf(hwnd))
        Report(MODS, false), Gap(ms), Report(fk, false), Gap(ms), Report(fk, true), Gap(ms), Report(MODS, true)
        Sleep(150)
        if RectStr(FrameOf(hwnd)) != before
            moved++
        d := DownNow()
        if d != "" {
            stuck++, what := d
            ReleaseAll(), Sleep(30)
        }
    }
    ok := stuck = 0 && moved >= n - 1                       ; the first cell can be where the window already is
    bad += !ok
    Out({chordTap: ms, presses: n, moved: moved, leftDown: stuck, keys: what, pass: ok})
}
for ctrl in InStr(parts, "held") ? [["LCtrl", 0xA2, 0], ["RCtrl", 0xA3, 1]] : [] {
    held := [[ctrl[2], ctrl[3]], [0xA0, 0], [0xA4, 0]]
    Report(held, false), Sleep(60)
    frames := ""
    for vk in [0x7F, 0x81] {                                ; F16 left half, F18 right half, under one hold
        Report([[vk, 0]], false), Sleep(40), Report([[vk, 0]], true), Sleep(250)
        frames .= (frames = "" ? "" : " / ") RectStr(FrameOf(hwnd))
    }
    side := IsDown(ctrl[2]), either := IsDown(0x11)
    Report(held, true), Sleep(100)
    after := DownNow(), p := StrSplit(frames, " / ")
    wa := WorkAreaOf().wa, half := wa.w // 2, l := wa.l "," wa.t " " half "x" (wa.b - wa.t), r := (wa.l + half) "," wa.t " " (wa.w - half) "x" (wa.b - wa.t)
    ok := side && either && after = "" && p[1] = l && p[2] = r
    bad += !ok
    Out({held: ctrl[1], sideDown: side, ctrlDown: either, frames: frames, afterRelease: after, pass: ok})
    ReleaseAll()
}
; Notepad's access-key badges, as keytip.ahk measures them: the same chord again, so the window does not move
Band() {
    fr := FrameOf(hwnd), s := DllCall("GetDpiForWindow", "ptr", hwnd, "uint") / 96
    return ScreenGrab(fr.l, fr.t + Round(40 * s), fr.w, Round(65 * s))
}
Diff(a, b) {
    c := 0, off := 0
    loop a.w * a.h {
        if (NumGet(a.buf, off, "uint") & 0xFFFFFF) != (NumGet(b.buf, off, "uint") & 0xFFFFFF)
            c++
        off += 4
    }
    return c
}
for ms in InStr(parts, "tips") ? [0.1, 1, 4, 60] : [] {
    tips := 0
    loop 4 {
        fk := [[0x7F, 0]]
        loop 2 {
            Report(MODS, false), Gap(ms), Report(fk, false), Gap(ms), Report(fk, true), Gap(ms), Report(MODS, true)
            Sleep(500), ReleaseAll()
            if A_Index = 1
                Report([[0x1B, 0]], false), Report([[0x1B, 0]], true), Sleep(300), base := Band()
        }
        if Diff(base, Band()) > 50
            tips++, Report([[0x1B, 0]], false), Report([[0x1B, 0]], true), Sleep(200)
    }
    bad += tips > 0
    Out({keyTips: tips, gap: ms, tries: 4, pass: tips = 0})
}
Out({summary: "chord-tap", failed: bad, pass: bad = 0})
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(bad ? 1 : 0)
