#Requires AutoHotkey v2.0
#SingleInstance Off
; capture-drive.ahk -- presses chords at a running test/capture-probe.ahk as a keyboard does (separate key
; events, SendLevel 1, from this other process) and reports, per chord, what the probe recorded and what
; Windows did: the foreground window, windows that appeared, whether the probe's window moved or closed.
;
;   test/vm.sh bg capture-probe.ahk && test/vm.sh run capture-drive.ahk all
;   test/vm.sh run capture-drive.ahk hotkey,win,windows,mods,repeat,held        some parts (all = these six)
;   test/vm.sh run capture-drive.ahk control      with the probe started capture=0: Windows must react
;   test/vm.sh run capture-drive.ahk free         with the probe started capture=0 hotkeys=0: what Windows
;                                                 itself does with Ctrl+Win+Alt+S and five other keys
;   test/vm.sh run capture-drive.ahk lock         a sent Win+L (Windows ignores it, with or without the capture)
;
; Start the probe, run this and stop the probe (capture-stop.ahk) as ONE host command under `winvm lock`:
; while a capture is on, the probe has the whole keyboard of the shared desktop (for 15 s at most).
; One JSON line per case. Not a pass / fail test: the numbers went into docs/shortcut-editor-design.md
; section 12.
#Include lib\winprobe.ahk
DllCall("winmm\timeBeginPeriod", "uint", 1)
SetKeyDelay(-1, -1)
LOGFILE := "C:\ahk-gordon\out\capture.jsonl"

PROBE := WinExist("capture-probe ahk_class AutoHotkeyGUI")
if !PROBE {
    Say('{"error":"capture-probe.ahk is not running"}')
    ExitApp(2)
}
parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["hotkey", "win", "windows", "mods", "repeat", "held"]

LogLines() {
    try
        return StrSplit(RTrim(FileRead(LOGFILE, "UTF-8"), "`n"), "`n")
    return []
}

; the visible top-level windows, "class|title|exe"
Windows() {
    m := Map()
    for h in WinGetList() {
        try {
            t := WinGetTitle(h), c := WinGetClass(h)
            if t = "" && c != "Shell_TrayWnd"
                continue
            m[h] := c "|" t "|" WinGetProcessName(h)
        }
    }
    return m
}

FgInfo() {
    h := DllCall("GetForegroundWindow", "ptr")
    if !h
        return "none"
    try
        return WinGetClass(h) "|" WinGetTitle(h) "|" WinGetProcessName(h)
    return "?"
}

; press `mods` (key names) one after the other, then `key` (down, `repeats` more downs, up), then release
; the modifiers in `order` (indexes into mods; "" = reverse)
Chord(mods, key, order := "", repeats := 0, hold := 60) {
    SendLevel(1)
    for m in mods
        SendEvent("{" m " down}"), Sleep(60)
    Sleep(40)
    if key != "" {
        SendEvent("{" key " down}")
        loop repeats
            Sleep(33), SendEvent("{" key " down}")
        Sleep(hold), SendEvent("{" key " up}")
    }
    Sleep(70)
    if order = "" {                 ; braces: an `else` straight after a loop would belong to the loop
        loop mods.Length
            SendEvent("{" mods[mods.Length + 1 - A_Index] " up}"), Sleep(50)
    } else {
        for i in StrSplit(order)
            SendEvent("{" mods[Integer(i)] " up}"), Sleep(50)
    }
    SendLevel(0)
}

; one case: start a capture (kind "chord" or "mod", "" = none), run fn, report
Shot(name, kind, fn) {
    if DllCall("GetForegroundWindow", "ptr") != PROBE {
        WinActivate(PROBE)
        WinWaitActive(PROBE, , 2)
    }
    before := Windows(), n0 := LogLines().Length, rc0 := RectStr(RectOf(PROBE))
    if kind != ""
        PostMessage(0x8001, kind = "mod" ? 1 : 0, 0, , PROBE), Sleep(200)
    fn()
    Sleep(700)
    lines := LogLines(), ev := "", result := "", hot := "", endWhy := ""
    loop lines.Length - n0 {
        L := lines[n0 + A_Index]
        if RegExMatch(L, '"ev":"(chord|mods|cancel)","result":"([^"]*)"', &m)
            ev := m[1], result := m[2]
        if RegExMatch(L, '"ev":"hotkey","name":"([^"]*)"', &m)
            hot .= (hot = "" ? "" : " ") m[1]
        if RegExMatch(L, '"ev":"end","why":"([^"]*)"', &m)
            endWhy := m[1] (InStr(L, '"lwin":1') || InStr(L, '"ctrl":1') || InStr(L, '"alt":1') || InStr(L, '"shift":1') ? " STUCK" : "")
    }
    fg := FgInfo(), new := ""
    exists := DllCall("IsWindow", "ptr", PROBE)
    for h, s in Windows()
        if !before.Has(h)
            new .= (new = "" ? "" : " // ") s
    Out({case: name, kind: kind, got: ev, result: result, hotkeys: hot, end: endWhy, fgIsProbe: DllCall("GetForegroundWindow", "ptr") = PROBE
        , fg: fg, newWindows: new, probeMoved: exists ? RectStr(RectOf(PROBE)) != rc0 : "closed", probeMin: exists ? DllCall("IsIconic", "ptr", PROBE) : -1})
    ; leave the capture, close what opened
    if kind != "" && endWhy = ""
        SendLevel(1), SendEvent("{Esc down}"), Sleep(40), SendEvent("{Esc up}"), SendLevel(0), Sleep(200)
    if DllCall("GetForegroundWindow", "ptr") != PROBE || new != "" {
        SendEvent("{Esc}"), Sleep(400)
        for h, s in Windows()
            if !before.Has(h)
                try WinClose(h)
        Sleep(400)
        if DllCall("IsIconic", "ptr", PROBE)
            WinRestore(PROBE)
        WinActivate(PROBE), Sleep(300)
    }
}

CWA := ["Ctrl", "LWin", "Alt"]
for part in parts {
    switch part {
        case "hotkey":       ; a chord that is a hotkey of the probe itself, the six release orders
            for order in ["321", "312", "231", "213", "132", "123"]
                Shot("^#!Left release " order, "chord", ((o) => Chord(CWA, "Left", o)).Bind(order))
            Shot("^#!1 (buffered, has a key-up hotkey)", "chord", () => Chord(CWA, "1"))
            Shot("^#!F1 (buffered, has a key-up hotkey)", "chord", () => Chord(CWA, "F1"))
            Shot("^#!s", "chord", () => Chord(CWA, "s"))
            Shot("F9 (a hotkey with no modifier)", "chord", () => Chord([], "F9"))
            ; the modifiers are already down when the capture starts
            Shot("^#!Left, modifiers held before the start", "", () => (
                SendLevel(1), SendEvent("{Ctrl down}{LWin down}{Alt down}"), Sleep(60),
                PostMessage(0x8001, 0, 0, , PROBE), Sleep(200),
                SendEvent("{Left down}"), Sleep(60), SendEvent("{Left up}"), Sleep(60),
                SendEvent("{Alt up}{LWin up}{Ctrl up}"), SendLevel(0)))
        case "win":          ; the Win key alone: nothing recorded, Start must stay closed
            Shot("LWin tap", "chord", () => Chord(["LWin"], ""))
            Shot("RWin tap", "chord", () => Chord(["RWin"], ""))
            Shot("Ctrl+Esc", "chord", () => Chord(["Ctrl"], "Esc"))
        case "windows":      ; chords Windows owns
            for c in [[["LWin"], "d"], [["LWin"], "e"], [["LWin"], "r"], [["LWin"], "x"], [["LWin"], "Tab"], [["LWin"], "Left"]
                , [["LWin"], "Up"], [["LWin"], "m"], [["LWin"], "a"], [["LWin"], "s"], [["LWin"], "Space"], [["LWin"], "1"]
                , [["LWin", "Shift"], "s"], [["LWin", "Ctrl"], "d"], [["Alt"], "Tab"], [["Alt"], "Esc"], [["Ctrl", "Shift"], "Esc"]
                , [["Alt"], "F4"], [["Alt"], "Space"], [[], "PrintScreen"], [["Ctrl", "Alt"], "Delete"], [[], "F5"], [["Shift"], "a"]
                , [["Ctrl", "LWin", "Alt", "Shift"], "w"], [["RCtrl", "RWin", "RAlt"], "Right"], [[], "NumpadEnter"], [[], "Volume_Mute"]] {
                label := ""
                for m in c[1]
                    label .= m "+"
                Shot(label c[2], "chord", ((mods, k) => Chord(mods, k)).Bind(c[1], c[2]))
            }
        case "mods":         ; modifiers only
            Shot("mod: Ctrl+Win+Alt", "mod", () => Chord(CWA, ""))
            Shot("mod: Ctrl+Alt", "mod", () => Chord(["Ctrl", "Alt"], ""))
            Shot("mod: Win", "mod", () => Chord(["LWin"], ""))
            Shot("mod: Ctrl+Win+Alt+Shift (the Office key)", "mod", () => Chord(["Ctrl", "LWin", "Alt", "Shift"], ""))
            Shot("mod: Alt first released", "mod", () => Chord(CWA, "", "312"))
            Shot("chord: Ctrl+Win+Alt+Shift alone, then Esc", "chord", () => Chord(["Ctrl", "LWin", "Alt", "Shift"], ""))
        case "repeat":       ; the key held: five auto-repeats before its release, then the modifiers
            Shot("^#!Left held, 5 repeats", "chord", () => Chord(CWA, "Left", "", 5))
            Shot("^#!1 held, 5 repeats", "chord", () => Chord(CWA, "1", "", 5))
        case "held":         ; Enter is down when the capture starts (it started it) and repeats
            Shot("Enter held at start", "", () => (
                SendLevel(1), SendEvent("{Enter down}"), Sleep(30),
                PostMessage(0x8001, 0, 0, , PROBE), Sleep(200),
                SendEvent("{Enter down}"), Sleep(33), SendEvent("{Enter down}"), Sleep(33), SendEvent("{Enter up}"), Sleep(100),
                Chord(CWA, "q")))
        case "control":      ; probe started with capture=0: no hook, so Windows and the hotkeys react
            Shot("control ^#!Left", "", () => Chord(CWA, "Left"))
            Shot("control LWin tap", "", () => Chord(["LWin"], ""))
            Shot("control Win+R", "", () => Chord(["LWin"], "r"))
            Shot("control Ctrl+Shift+Esc", "", () => Chord(["Ctrl", "Shift"], "Esc"))
        case "lock":         ; Win+L while capturing; with the probe started capture=0 it is the control
            Shot("Win+L", "chord", () => Chord(["LWin"], "l"))
            Sleep(1500)
            Out({afterWinL: FgInfo(), locked: !DllCall("GetForegroundWindow", "ptr") || InStr(FgInfo(), "LockApp") ? 1 : 0})
        case "free":         ; nothing of ours bound: does Windows do anything with Ctrl+Win+Alt+S (and neighbours)?
            for k in ["s", "k", "/", "F12", "a", "w"]
                Shot("free ^#!" k, "", ((key) => Chord(CWA, key)).Bind(k))
    }
}
DllCall("winmm\timeEndPeriod", "uint", 1)
ExitApp(0)
