#Requires AutoHotkey v2.0
#SingleInstance Off
; keytip-first.ahk -- fix round 3: the round-3 verifier saw Windows 11 Notepad show its access-key badges
; (key tips) once, on the FIRST Ctrl+Win+Alt hotkey after the test windows were reopened and main.ahk was
; restarted, at 1360 x 768. This replays that exact press the way the verifier's driver sent it, from a
; separate process: every other registered window minimized, Notepad and Edge floating, Notepad activated,
; 250 ms, then one SendEvent "^#!{Left}" at SendLevel 1 with no key delay; then Edge and "^#!{Right}".
; Notepad's toolbar band is read 900 ms after each press: key tips are grey badges (118,118,118), a few
; hundred pixels each. Needs a running main.ahk and the default window set (apps.ahk open).
;
;   test/vm.sh run keytip-first.ahk [tag]      one JSON line; exit code 1 when key tips showed
;   test/vm.sh run keytip-first.ahk control    positive control: a lone Alt tap must show them
; The repeat loop (close and reopen the windows, restart main.ahk, this script) is test/keytip-first.sh.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
tag := A_Args.Length ? A_Args[1] : ""

reg := Map()
for e in ReadRegistry()
    reg[e.kind] := e.hwnd
if !reg.Has("notepad") || !reg.Has("edge") {
    Say("notepad and edge must be open (apps.ahk open)")
    ExitApp(2)
}
np := reg["notepad"], ed := reg["edge"]
scale := DllCall("GetDpiForWindow", "ptr", np, "uint") / 96

; badge-grey pixels in Notepad's toolbar band (55 to 120 px below its top at 100%)
Gray(hw) {
    f := FrameOf(hw), y0 := f.t + Round(55 * scale), hh := Round(65 * scale)
    g := ScreenGrab(f.l, y0, f.w, hh), n := 0
    loop f.w * hh {
        px := NumGet(g.buf, (A_Index - 1) * 4, "uint")
        r := (px >> 16) & 0xFF, gg := (px >> 8) & 0xFF, b := px & 0xFF
        if Abs(r - 118) <= 3 && Abs(gg - 118) <= 3 && Abs(b - 118) <= 3
            n++
    }
    return n
}

Press(hw, key) {
    WinActivate(hw)
    act := WinWaitActive(hw, , 2) ? 1 : 0
    Sleep(250)
    SendLevel(1)
    SendEvent("^#!{" key "}")
    SendLevel(0)
    Sleep(900)
    return act
}

if tag = "control" {
    ; positive control: a lone Alt tap at Notepad must show the badges, or this check is blind
    WinActivate(np), WinWaitActive(np, , 2), Sleep(250)
    SendEvent("{Alt down}"), Sleep(50), SendEvent("{Alt up}"), Sleep(900)
    g := Gray(np)
    WinActivate(np), SendEvent("{Esc}")
    Out({keytipControl: g, seen: g > 400 * scale * scale})
    ExitApp(g > 400 * scale * scale ? 0 : 1)
}
for k, h in reg
    if h != np && h != ed && !DllCall("IsIconic", "ptr", h)
        WinMinimize(h)
wa := WorkAreaOf().wa
DllCall("SetWindowPos", "ptr", np, "ptr", 0, "int", wa.l + 127, "int", wa.t + 79, "int", 760, "int", 520, "uint", 0x0014)
DllCall("SetWindowPos", "ptr", ed, "ptr", 0, "int", wa.l + 164, "int", wa.t + 108, "int", 760, "int", 520, "uint", 0x0014)
Sleep(500)
a1 := Press(np, "Left")
g1 := Gray(np), f1 := FrameOf(np)
if g1 > 400 * scale * scale
    SaveScreenPng("C:\ahk-gordon\out\keytip-first-" tag "-1.png", f1.l, f1.t, f1.w, Round(140 * scale))
a2 := Press(ed, "Right")
g2 := Gray(np)
if g2 > 400 * scale * scale
    SaveScreenPng("C:\ahk-gordon\out\keytip-first-" tag "-2.png", f1.l, f1.t, f1.w, Round(140 * scale))
hit := g1 > 400 * scale * scale || g2 > 400 * scale * scale
if hit {
    WinActivate(np), Sleep(200), SendEvent("{Esc}")
}
Out({keytipFirst: tag, notepadActivated: a1, edgeActivated: a2, grayAfterNotepadKey: g1, grayAfterEdgeKey: g2
    , notepadFrame: RectStr(f1), edgeFrame: RectStr(FrameOf(ed)), keytips: hit})
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(hit ? 1 : 0)
