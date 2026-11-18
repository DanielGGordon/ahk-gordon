#Requires AutoHotkey v2.0
#SingleInstance Off
; capture-stop.ahk -- end a running test/capture-probe.ahk (its window's own exit message).
for h in WinGetList("capture-probe ahk_class AutoHotkeyGUI")
    PostMessage(0x8002, 0, 0, , h)
ExitApp(0)
