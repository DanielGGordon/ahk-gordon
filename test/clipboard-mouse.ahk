#Requires AutoHotkey v2.0
#SingleInstance Off
#Include lib\winprobe.ahk

; Click at the actual screen location. ControlClick would bypass overlapping controls.
ClickAction(panel, name, occurrence := 1) {
    for ctrl in WinGetControlsHwnd(panel) {
        if WinGetClass(ctrl) != "Button" || ControlGetText(ctrl) != name
            || !DllCall("IsWindowVisible", "ptr", ctrl)
            continue
        if --occurrence
            continue
        rect := RectOf(ctrl)
        Click((rect.l + rect.r) // 2, (rect.t + rect.b) // 2)
        Sleep(300)
        return
    }
    throw Error("Missing button",, name)
}

OpenHistory(pid) {
    SendEvent("#v")
    if !(panel := WinWaitActive("Clipboard history ahk_pid " pid,, 3))
        throw Error("Win+V failed")
    Sleep(150)
    return panel
}

TestMouse() {
    root := A_Temp "\clipboard-mouse-" ProcessExist()
    DirCreate(root)
    EnvSet("LOCALAPPDATA", root)
    old := ClipboardAll(), pid := 0
    try {
        target := Gui(, "Mouse paste destination")
        edit := target.AddEdit("w440 r4")
        target.Show()
        SendLevel(1)
        SendMode("Event")
        SetKeyDelay(35, 35)
        CoordMode("Mouse", "Screen")
        Run('"' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\..\lib\clipboard-history.ahk"',,, &pid)
        Sleep(600)
        WinActivate(target.Hwnd)
        edit.Focus()
        for sample in ["oldest clip", "delete me", "latest clip"] {
            A_Clipboard := sample
            Sleep(180)
        }
        panel := OpenHistory(pid)
        ClickAction(panel, "Delete", 2)
        if !WinActive(panel) || edit.Value != "" || A_Clipboard != "latest clip"
            throw Error("Delete closed the picker, pasted, or changed the clipboard",, edit.Value)
        if InStr(WinGetText(panel), "delete me") || !InStr(WinGetText(panel), "oldest clip")
            throw Error("Wrong item deleted")
        ClickAction(panel, "Pin", 2)
        if !FileExist(root "\ahk-gordon\pins\*.pin")
            throw Error("Row was not pinned")
        ClickAction(panel, "Unpin")
        if FileExist(root "\ahk-gordon\pins\*.pin") || edit.Value != ""
            throw Error("Unpin failed or pasted")
        WinGetPos(&x, &y,,, panel)
        MouseMove(x + 55, y + 22, 0)
        SendEvent("{LButton down}")
        Sleep(150)
        MouseMove(x + 115, y + 62, 10)
        SendEvent("{LButton up}")
        Sleep(200)
        WinGetPos(&movedX, &movedY,,, panel)
        if movedX != x + 60 || movedY != y + 40
            throw Error("Title drag failed",, (movedX - x) ", " (movedY - y))
        ClickAction(panel, "Copy", 2)
        if !WinActive(target.Hwnd) || edit.Value != "" || A_Clipboard != "oldest clip"
            throw Error("Copy did not stage the second clip",, A_Clipboard)
        SendEvent("^v")
        if edit.Value != "oldest clip"
            throw Error("Manual paste failed")
        panel := OpenHistory(pid)
        WinGetPos(&x, &y,,, panel)
        if x != movedX || y != movedY
            throw Error("Picker forgot its position")
        list := WinGetText(panel)
        if !InStr(list, "latest clip") || InStr(list, "oldest clip") < InStr(list, "latest clip")
            throw Error("Copy changed the history order")
        ClickAction(panel, "Clear all")
        if !WinActive(panel) || InStr(WinGetText(panel), "oldest clip")
            throw Error("Clear all failed")
        FileAppend("PASS mouse delete, pin, unpin, drag, copy, manual paste and clear`n", "*")
    } finally {
        if pid && ProcessExist(pid)
            ProcessClose(pid), ProcessWaitClose(pid, 3)
        A_Clipboard := old
        DirDelete(root, true)
    }
}
try TestMouse()
catch as e
    ProbeOnError(e, "")
ExitApp()
