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
        body := ControlGetHwnd("fourth clip", h)
        ControlGetPos(&x, &y,,, body)
        Click(x + 12, y + 8)
        Sleep(300)
        if edit.Value != "fourth clipfirst clipfourth clip"
            throw Error("Mouse paste failed",, edit.Value)
        OpenClipboardPicker()
        WinActivate(w.Hwnd)
        Sleep(250)
        if DllCall("IsWindowVisible", "ptr", h)
            throw Error("Picker stayed open after focus loss")
        edit.Value := ""
        loop 9
            A_Clipboard := "step " A_Index, Sleep(130)
        OpenClipboardPicker()
        SendEvent("^b")
        Sleep(180)
        SendEvent("9")
        Sleep(420)
        if !WinActive(w.Hwnd) || edit.Value != "step 1`nstep 2`nstep 3`nstep 4`nstep 5`nstep 6`nstep 7`nstep 8`nstep 9"
            throw Error("Numbered paste order failed",, edit.Value)
        edit.Value := ""
        for text in ["group 20", "skip me", "group 21", "group 22"]
            A_Clipboard := text, Sleep(130)
        OpenClipboardPicker()
        ; The native month calendar is an owned popup. It must not dismiss the picker.
        dateCtrl := ControlGetHwnd("SysDateTimePick321", h)
        ControlGetPos(&dx, &dy, &dw, &dh, dateCtrl)
        Click(dx + dw - 9, dy + dh // 2)
        Sleep(350)
        if !DllCall("IsWindowVisible", "ptr", h) || !SendMessage(0x1008, 0, 0, dateCtrl)
            throw Error("Date popup closed the picker")
        SendEvent("{Escape}")
        Sleep(190)
        if !WinActive(h)
            throw Error("Could not return from calendar to search")
        SendEvent("group 2")
        Sleep(160)
        SendEvent("^b")
        Sleep(180)
        SendEvent("2")
        Sleep(380)
        if !WinActive(w.Hwnd) || edit.Value != "group 21`ngroup 22"
            throw Error("Filtered paste or regular digit search failed",, edit.Value)
        FileAppend("PASS Ctrl+B 9, numeric filter, last two matching clips oldest first" Chr(10), "*")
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
