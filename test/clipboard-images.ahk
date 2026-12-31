#Requires AutoHotkey v2.0
#SingleInstance Off
; Run the single file from a temporary folder, with its own LOCALAPPDATA.
; Put a real CF_BITMAP on the desktop clipboard, pin it, restart the picker
; and verify its preview and the pixels delivered to a different process.
#Include lib\winprobe.ahk

StartHistory(path, delay := 650) {
    Run('"' A_AhkPath '" /ErrorStdOut "' path '"',,, &pid)
    Sleep(delay)
    if !ProcessExist(pid)
        throw Error("Standalone clipboard failed to start")
    return pid
}

ImagePicker(pid) {
    SendEvent("#v")
    if !(h := WinWaitActive("Clipboard history ahk_pid " pid,, 5))
        throw Error("Standalone Win+V failed",, WinGetTitle("A") " picker " WinExist("Clipboard history") " child " ProcessExist(pid))
    Sleep(200)
    CoordMode("Pixel", "Client")
    ; The time filter can move the first row. Look within its preview column.
    if !PixelSearch(&x, &y, 35, 85, 135, 220, 0x21865C)
        throw Error("Thumbnail pixel mismatch")
    return h
}

CopyBitmap() {
    screen := DllCall("GetDC", "ptr", 0, "ptr")
    h := DllCall("gdi32\CreateCompatibleBitmap", "ptr", screen, "int", 1920, "int", 1080, "ptr")
    DllCall("ReleaseDC", "ptr", 0, "ptr", screen)
    if !h
        throw OSError()
    dc := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
    prev := DllCall("gdi32\SelectObject", "ptr", dc, "ptr", h, "ptr")
    brush := DllCall("gdi32\CreateSolidBrush", "uint", 0x5C8621, "ptr")
    r := Buffer(16, 0)
    NumPut("int", 1920, "int", 1080, r, 8)
    DllCall("FillRect", "ptr", dc, "ptr", r, "ptr", brush)
    DllCall("gdi32\SetPixel", "ptr", dc, "int", 0, "int", 0, "uint", 0x123456)
    DllCall("gdi32\SelectObject", "ptr", dc, "ptr", prev)
    DllCall("gdi32\DeleteObject", "ptr", brush)
    DllCall("gdi32\DeleteDC", "ptr", dc)
    if !DllCall("OpenClipboard", "ptr", A_ScriptHwnd)
        throw OSError()
    try {
        DllCall("EmptyClipboard")
        if !DllCall("SetClipboardData", "uint", 2, "ptr", h, "ptr")
            throw OSError()
    } finally DllCall("CloseClipboard")
}

ReceiveBitmap(wp, lp, msg, hwnd) {
    global delivered
    if wp != 0x56 || !GetKeyState("Ctrl") || !DllCall("OpenClipboard", "ptr", A_ScriptHwnd)
        return
    try {
        h := DllCall("GetClipboardData", "uint", 2, "ptr")
        if !h
            return
        dc := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
        prev := DllCall("gdi32\SelectObject", "ptr", dc, "ptr", h, "ptr")
        delivered := DllCall("gdi32\GetPixel", "ptr", dc, "int", 0, "int", 0, "uint") = 0x123456
            && DllCall("gdi32\GetPixel", "ptr", dc, "int", 1919, "int", 1079, "uint") = 0x5C8621
        DllCall("gdi32\SelectObject", "ptr", dc, "ptr", prev)
        DllCall("gdi32\DeleteDC", "ptr", dc)
    } finally DllCall("CloseClipboard")
}

delivered := false
OnMessage(0x100, ReceiveBitmap)
RunImageTest() {
    global delivered
    path := A_Temp "\clipboard-picture-" ProcessExist()
    DirCreate(path)
    EnvSet("LOCALAPPDATA", path)
    script := path "\clipboard-history.ahk"
    FileCopy(A_ScriptDir "\..\lib\clipboard-history.ahk", script)
    old := ClipboardAll(), pid := 0
    try {
        target := Gui(, "Image paste destination")
        target.AddEdit("w300")
        target.Show()
        SetKeyDelay(40, 40)
        SendLevel(1)
        pid := StartHistory(script)
        WinActivate(target.Hwnd)
        if !WinWaitActive(target.Hwnd,, 2)
            throw Error("Test window cannot get focus")
        CopyBitmap()
        Sleep(400)
        ImagePicker(pid)
        SendEvent("^p")
        Sleep(700)
        if !FileExist(path "\ahk-gordon\pins\*.pin")
            throw Error("Image was not saved")
        SendEvent("{Escape}")
        ProcessClose(pid)
        ProcessWaitClose(pid, 3)
        pid := 0
        A_Clipboard := "replacement"
        pid := StartHistory(script, 300) ; Win+V during a large pin load
        WinActivate(target.Hwnd)
        panel := ImagePicker(pid)
        button := RectOf(ControlGetHwnd("Copy", panel))
        CoordMode("Mouse", "Screen")
        Click(button.l + button.w // 2, button.t + button.h // 2)
        if !WinWaitActive(target.Hwnd,, 3) || delivered
            throw Error("Copy should close without pasting")
        Sleep(250)
        if delivered
            throw Error("Copy sent Ctrl+V")
        SendEvent("^v")
        Sleep(300)
        if !delivered
            throw Error("Manual paste did not deliver the copied bitmap")
        delivered := false
        ImagePicker(pid)
        if A_Args.Length
            Sleep(4000)
        SendEvent("{Enter}")
        Sleep(500)
        if !delivered
            throw Error("Ctrl+V did not deliver the expected bitmap pixels")
        FileAppend("PASS standalone 1920x1080 bitmap, thumbnail, pin, restart, Copy, manual and automatic paste pixels" Chr(10), "*")
    } finally {
        if pid && ProcessExist(pid)
            ProcessClose(pid), ProcessWaitClose(pid, 3)
        A_Clipboard := old
        DirDelete(path, true)
    }
}
try RunImageTest()
catch as e
    ProbeOnError(e, "")
ExitApp()
