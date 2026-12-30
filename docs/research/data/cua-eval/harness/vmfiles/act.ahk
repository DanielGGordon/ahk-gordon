#Requires AutoHotkey v2.0
#SingleInstance Off
; act.ahk -- carry out one computer-use action on the desktop (CUA eval harness, not part of ahk-gordon).
;   act.ahk click X Y [left|right|middle|double] | drag X1 Y1 X2 Y2 | move X Y | scroll X Y up|down N
;   act.ahk key ctrl+win+alt+space | type "text"
DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")
CoordMode("Mouse", "Screen")
SetMouseDelay(10)
SetKeyDelay(10, 10)
A := A_Args
try {
    switch A[1] {
    case "click":
        btn := A.Length >= 4 ? A[4] : "left"
        if btn = "double"
            Click(A[2], A[3], "Left", 2)
        else
            Click(A[2], A[3], btn)
    case "drag":
        MouseMove(A[2], A[3], 2)
        Sleep(50)
        Click("Down")
        Sleep(80)
        MouseMove(A[4], A[5], 8)
        Sleep(80)
        Click("Up")
    case "move":
        MouseMove(A[2], A[3], 2)
    case "scroll":
        MouseMove(A[2], A[3], 2)
        Click("Wheel" (A[4] = "up" ? "Up" : "Down"), A.Length >= 5 ? A[5] : 3)
    case "key":
        Chord(A[2])
    case "type":
        SendText(A[2])
    default:
        throw Error("unknown action " A[1])
    }
} catch as e {
    FileAppend("act error: " e.Message "`n", "**")
    ExitApp(2)
}
ExitApp(0)

; Modifiers go down 15 ms apart, then the key, then up 10 ms apart: the same pattern as test/picker-keys.ahk.
ModName(p) {
    switch p {
    case "ctrl", "control": return "Ctrl"
    case "win", "windows", "super", "lwin": return "LWin"
    case "alt": return "Alt"
    case "shift": return "Shift"
    }
    return ""
}
KeyName(k) {
    switch k {
    case "esc", "escape": return "Esc"
    case "enter", "return": return "Enter"
    case "space": return "Space"
    case "tab": return "Tab"
    case "backspace": return "Backspace"
    case "delete", "del": return "Delete"
    case "home": return "Home"
    case "end": return "End"
    case "pageup", "pgup": return "PgUp"
    case "pagedown", "pgdn": return "PgDn"
    case "left": return "Left"
    case "right": return "Right"
    case "up": return "Up"
    case "down": return "Down"
    case "comma": return ","
    case "period": return "."
    case "plus": return "+"
    case "minus": return "-"
    case "insert": return "Insert"
    case "apps", "menu": return "AppsKey"
    }
    if RegExMatch(k, "^f\d{1,2}$")
        return StrUpper(k)
    if StrLen(k) = 1
        return k
    m := ModName(k)
    return m
}
Chord(spec) {
    spec := StrLower(Trim(spec))
    parts := StrSplit(spec, "+")
    if RegExMatch(spec, "\+\+$")           ; "ctrl++" = ctrl and the plus key
        parts.Pop(), parts[parts.Length] := "plus"
    key := Trim(parts.Pop())
    mods := []
    for p in parts {
        m := ModName(Trim(p))
        if m = ""
            throw Error("unknown modifier '" p "'")
        mods.Push(m)
    }
    name := KeyName(key)
    if name = ""
        throw Error("unknown key '" key "'")
    SendLevel(1)
    for m in mods
        SendEvent("{" m " down}"), Sleep(15)
    SendEvent("{" name " down}{" name " up}")
    Sleep(15)
    loop mods.Length
        SendEvent("{" mods[mods.Length - A_Index + 1] " up}"), Sleep(10)
    SendLevel(0)
}
