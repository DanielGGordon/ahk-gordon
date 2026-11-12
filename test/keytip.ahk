#Requires AutoHotkey v2.0
#SingleInstance Off
; keytip.ahk -- regression test for fix round 2: a Ctrl+Win+Alt snap hotkey must not leave Windows 11
; Notepad showing its access-key badges (key tips). Needs a running main.ahk (test/vm.sh main) and an open
; notepad (apps.ahk open notepad).
;
;   test/vm.sh run keytip.ahk [orders...]      default orders: awc acw wac wca cwa caw
;
; Per release order (letters: a = Alt, w = LWin, c = Ctrl): the hotkey Ctrl+Win+Alt+Left is pressed as
; separate key events (SendLevel 1, like a keyboard), modifiers released in that order. The first press
; puts Notepad on the left half; Esc clears anything it showed; then the band of Notepad's toolbar is
; grabbed (baseline), the same hotkey is pressed again (the window does not move) and the band is grabbed
; again 600 ms later. Key tips change hundreds of pixels in that band; a quiet window changes none.
; One JSON line per order; exit code 1 if any order showed key tips. Then two more cases:
;   held: hold the three modifiers and press Left, then Right: both must snap (the library's Ctrl key
;         events leave Ctrl held);
;   bare: Ctrl, Win, Alt down and Alt released first with NO key in between (no hotkey fires, so the
;         library does nothing): no key tips. Synthetic `Send "^#!x"` against a hotkey script without the
;         library's Ctrl events left Windows in a state where even this bare sequence shows Notepad's key
;         tips, with no AutoHotkey running at all, until a real Ctrl key event (docs/design.md section 9).
;         run-all.sh runs this right after snap-keys.ahk, so this checks the hotkeys left no such state.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)

orders := A_Args.Length ? A_Args : ["awc", "acw", "wac", "wca", "cwa", "caw"]
hwnd := 0
for e in ReadRegistry()
    if e.kind = "notepad"
        hwnd := e.hwnd
if !hwnd {
    Say("notepad is not open (apps.ahk open notepad)")
    ExitApp(2)
}

Press(order, key := "Left") {
    SendLevel(1)
    SendEvent("{Ctrl down}"), Sleep(70), SendEvent("{LWin down}"), Sleep(70), SendEvent("{Alt down}"), Sleep(90)
    if key != ""
        SendEvent("{" key " down}"), Sleep(60), SendEvent("{" key " up}")
    Sleep(80)
    for ch in StrSplit(order) {
        SendEvent(ch = "c" ? "{Ctrl up}" : ch = "w" ? "{LWin up}" : "{Alt up}")
        Sleep(50)
    }
    SendLevel(0)
}

; the toolbar band of Notepad: from 40 to 105 px (at 100%) below the frame top, full width
Band(fr) {
    s := DllCall("GetDpiForWindow", "ptr", hwnd, "uint") / 96
    return ScreenGrab(fr.l, fr.t + Round(40 * s), fr.w, Round(65 * s))
}

Diff(a, b) {
    n := 0, off := 0
    loop a.w * a.h {
        if (NumGet(a.buf, off, "uint") & 0xFFFFFF) != (NumGet(b.buf, off, "uint") & 0xFFFFFF)
            n++
        off += 4
    }
    return n
}

bad := 0
for order in orders {
    WinActivate(hwnd), WinWaitActive(hwnd, , 2)
    Press(order)
    Sleep(500)
    SendEvent("{Esc}")
    Sleep(400)
    fr := FrameOf(hwnd)
    base := Band(fr)
    Press(order)
    Sleep(600)
    after := Band(FrameOf(hwnd))
    n := Diff(base, after)
    tips := n > 50
    if tips
        SaveScreenPng("C:\ahk-gordon\out\keytip-" order ".png", fr.l, fr.t, fr.w, Round(fr.h / 3))
    Out({keytip: order, changedPixels: n, keyTips: tips, active: WinExist("A") = hwnd, frame: RectStr(FrameOf(hwnd))})
    if tips {
        bad++
        SendEvent("{Esc}")
        Sleep(300)
    }
}
; the mask key must not release a held modifier: with Ctrl+Win+Alt held, Left then Right both snap
WinActivate(hwnd), WinWaitActive(hwnd, , 2)
SendLevel(1)
SendEvent("{Ctrl down}{LWin down}{Alt down}"), Sleep(90)
SendEvent("{Left}"), Sleep(300)
afterLeft := FrameOf(hwnd)
SendEvent("{Right}"), Sleep(300)
afterRight := FrameOf(hwnd)
SendEvent("{Alt up}{LWin up}{Ctrl up}")
SendLevel(0)
wa := WorkAreaOf().wa
held := afterLeft.l = wa.l && afterLeft.r = wa.l + (wa.w // 2) && afterRight.l = wa.l + (wa.w // 2) && afterRight.r = wa.r
Out({keytip: "held", afterLeft: RectStr(afterLeft), afterRight: RectStr(afterRight), bothSnapped: held})
if !held
    bad++
Sleep(300)
; bare: no key between, so no hotkey
WinActivate(hwnd), WinWaitActive(hwnd, , 2)
SendEvent("{Esc}"), Sleep(400)
fr := FrameOf(hwnd), base := Band(fr)
Press("awc", "")
Sleep(600)
n := Diff(base, Band(FrameOf(hwnd)))
Out({keytip: "bare", changedPixels: n, keyTips: n > 50})
if n > 50 {
    bad++
    SendEvent("{Esc}")
}
Out({summary: "keytip", orders: orders.Length, withKeyTips: bad, pass: bad = 0})
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(bad ? 1 : 0)
