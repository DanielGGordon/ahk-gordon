#Requires AutoHotkey v2.0
#SingleInstance Force
; backdrop.ahk -- resident loud backdrop for screenshots taken from outside (winvm screenshot).
;
;   test/vm.sh bg  backdrop.ahk [green]    show a magenta (or green) window over the work area, below
;                                          the registered test windows, and keep it there until closed;
;                                          starting it again replaces the running one (new colour)
;   test/vm.sh run backdrop.ahk off        close it
;
; Take one screenshot over magenta and one over green and give both to test/gapcheck.py: a pixel that
; is a magenta shade in the first and a green shade in the second is desktop showing through.
; It is a tool window that never takes focus, so Alt-Tab and "the active window" ignore it.
; `apps.ahk close` also stops it (its pid is appended to C:\ahk-gordon\run\guis.pid).
#Include lib\winprobe.ahk

if A_Args.Length && A_Args[1] = "off" {
    DetectHiddenWindows(true)
    for hwnd in WinGetList(BACKDROP_TITLE " ahk_class AutoHotkeyGUI")
        try ProcessClose(WinGetPID(hwnd))
    ExitApp(0)
}
Persistent(true)
DirCreate("C:\ahk-gordon\run")
FileAppend(ProcessExist() "`n", "C:\ahk-gordon\run\guis.pid")
hw := []
for e in ReadRegistry()
    hw.Push(e.hwnd)
; keep the current stacking of the test windows: raise them bottom-most first
ordered := []
for hwnd in WinGetList()
    for h in hw
        if h = hwnd
            ordered.InsertAt(1, hwnd)
EnsureBackdrop(A_Args.Length && A_Args[1] = "green" ? BACKDROP_GREEN : BACKDROP_MAGENTA)
RaiseOverBackdrop(ordered, false)
