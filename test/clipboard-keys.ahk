#Requires AutoHotkey v2.0
#SingleInstance Off
; Run against main.ahk with the desktop lock. Use only unpinned test clips.
#Include lib\winprobe.ahk

OpenClipboardPicker() {
    SendEvent("#v")
    if !(hwnd := WinWaitActive("Clipboard history ahk_class AutoHotkeyGUI",, 2))
        throw Error("Win+V did not open the AHK picker")
    Sleep(120)
    return hwnd
}

DriveClipboard() {
    old := ClipboardAll()
    w := Gui(, "Clipboard key target")
    edit := w.AddEdit("w440 r4")
    w.Show()
    edit.Focus()
    SendLevel(1)
    SetKeyDelay(35, 35)
    Sleep(800)
    try {
        for text in ["first clip", "second clip", "third clip", "fourth clip", "last clip"]
            A_Clipboard := text, Sleep(140)
        h := OpenClipboardPicker()
        if A_Args.Length && A_Args[1] = "show"
            Sleep(5000)
        SendEvent("{Down}{Enter}")
        Sleep(300)
        if !WinActive(w.Hwnd) || edit.Value != "fourth clip"
            throw Error("Arrow + Enter paste failed",, edit.Value)
        OpenClipboardPicker()
        SendEvent("first")
        Sleep(150)
        SendEvent("^{Enter}")
        Sleep(320)
        if edit.Value != "fourth clipfirst clip"
            throw Error("Search + plain paste failed",, edit.Value)
        OpenClipboardPicker()
        SendEvent("{Escape}")
        Sleep(200)
        if DllCall("IsWindowVisible", "ptr", h) || A_Clipboard != "first clip"
            throw Error("Escape changed clipboard or left picker visible")
        WinActivate(w.Hwnd)
        OpenClipboardPicker()
        CoordMode("Mouse", "Client")
        Click(85, 190)
        Sleep(300)
        if edit.Value != "fourth clipfirst clipfourth clip"
            throw Error("Mouse paste failed",, edit.Value)
        OpenClipboardPicker()
        WinActivate(w.Hwnd)
        Sleep(250)
        if DllCall("IsWindowVisible", "ptr", h)
            throw Error("Picker stayed open after focus loss")
        FileAppend("PASS Win+V, arrows, Enter, search, Ctrl+Enter, Escape, click, focus loss" Chr(10), "*")
    } finally {
        A_Clipboard := old
        w.Destroy()
    }
}
try DriveClipboard()
catch as e
    ProbeOnError(e, "")
ExitApp()
