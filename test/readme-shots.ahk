#Requires AutoHotkey v2.0
#SingleInstance Off
; Real windows, sample data only. Do not register for desktop clipboard changes or load personal pins.
; winvm lock -- test/vm.sh run readme-shots.ahk
#Include lib\winprobe.ahk
#Include ..\scripts\windows\snap-picker.ahk
#Include ..\lib\clipboard-history.ahk

Shot(hwnd, name) {
    if !WinWaitActive(hwnd,, 2)
        throw Error("Window did not open",, name)
    if InStr(name, "clipboard-")
        WinMove(216,,,, hwnd)
    Sleep(350)
    r := FrameOf(hwnd)
    if !WinActive(hwnd) || !SaveScreenPng(A_ScriptDir "\..\out\" name ".png", r.l - 24, r.t - 24, r.w + 48, r.h + 48)
        throw Error("Could not capture " name)
}

; Use the two real picker screenshots as the clipboard examples.
PickerClip(target, theme, screen, selection, name) {
    SnapPicker.Theme := theme
    if !SnapPicker.Open(target)
        throw Error("Could not open the layout picker")
    SnapPicker.SetState(screen, selection, "keys")
    Shot(SnapPicker.Hwnd, name)
    r := FrameOf(SnapPicker.Hwnd)
    image := ScreenGrab(r.l - 24, r.t - 24, r.w + 48, r.h + 48)
    SnapPicker.Close("esc")
    return ImageClip(image)
}

ImageClip(image) {
    dib := Buffer(40 + image.buf.Size, 0)
    NumPut("uint", 40, "int", image.w, "int", -image.h, "ushort", 1, "ushort", 32, dib)
    DllCall("RtlMoveMemory", "ptr", dib.Ptr + 40, "ptr", image.buf, "uptr", image.buf.Size)
    return ClipboardClip(Map("Bitmap", dib))
}

TextClip(s) {
    text := Buffer(StrPut(s, "UTF-16"))
    StrPut(s, text, "UTF-16")
    return ClipboardClip(Map("Text", text))
}

ReadmeShots() {
    DirCreate(A_ScriptDir "\..\out")
    CoordMode("Mouse", "Screen")
    MouseGetPos(&mx, &my)
    MouseMove(10, 10, 0)
    dir := A_Temp "\ahk-demo-pins-" ProcessExist()
    try {
        backdrop := Gui("-Caption +ToolWindow")
        backdrop.BackColor := "DCE8F5"
        backdrop.Show("Maximize")
        target := Gui("+Resize", "Project notes")
        target.Show("x40 y60 w120 h120")
        Click(96, 120)
        MouseMove(10, 10, 0)
        WinWaitActive(target.Hwnd,, 2)
        SnapPicker.BuildHints("^#!", [["e", SnapLeftTwoThirds], ["g", SnapRightThird], [",", SnapBottomCenterSixth]])
        light := PickerClip(target.Hwnd, "light", "first", "layout:LeftTwoThirds", "picker-1-layouts")
        dark := PickerClip(target.Hwnd, "dark", "grid:Sixths", "cell:2,2", "picker-2-sixths")
        note := Gui("-Caption +ToolWindow")
        note.BackColor := "FFFFFF"
        note.SetFont("s22 bold c17436B", "Segoe UI")
        note.AddText("x22 y16 w430", "Conference schedule")
        note.SetFont("s16 norm c172B42")
        note.AddText("x22 y64 w430", "Friday workshop in Room 204")
        note.Show("w480 h120")
        Sleep(350)
        r := FrameOf(note.Hwnd)
        schedule := ImageClip(ScreenGrab(r.l, r.t, r.w, r.h))
        note.Destroy()
        ch := ClipboardHistory
        ch.Loading := false
        ch.PinDir := dir
        ch.Remember(dark)
        ch.Remember(TextClip("https://github.com/DanielGGordon/ahk-gordon"))
        ; The screenshot was taken earlier. Simulate copying it now, after the URL.
        light.Time := A_NowUTC
        ch.Remember(light)
        ch.Remember(TextClip("Press Ctrl+Win+Alt+Space to choose a layout."))
        for i, clip in ch.Items
            clip.Time := DateAdd(A_NowUTC, -(i - 1) * 7, "m")
        loop 120 {
            if !ch.NextUnread() && !ch.Reading
                break
            Sleep(100)
        }
        WinActivate(target.Hwnd)
        ch.Toggle()
        Shot(ch.Panel.Hwnd, "clipboard-1-history")
        ch.Search.Value := "image"
        ch.Refresh(1)
        ch.Action("pin")
        if ch.Matches.Length != 2 || !FileExist(light.File)
            throw Error("Expected two images and a saved pin")
        Shot(ch.Panel.Hwnd, "clipboard-2-images")
        ch.Close()
        ch.Remember(schedule)
        loop 80 {
            if !schedule.Unread()
                break
            Sleep(100)
        }
        if !InStr(schedule.Ocr, "workshop")
            throw Error("Windows OCR did not find workshop",, schedule.OcrNote)
        WinActivate(target.Hwnd)
        ch.Toggle()
        ch.Search.Value := "workshop"
        ch.Refresh(1)
        if ch.Matches.Length != 1
            throw Error("Expected one match from the picture")
        Shot(ch.Panel.Hwnd, "clipboard-4-ocr")
        ch.Close()
        ch.Items := []
        for line in ["Pick a date", "Book the room", "Send invitations", "Confirm speakers", "Draft the agenda",
            "Collect slides", "Check the projector", "Print name tags", "Share the agenda"]
            ch.Remember(TextClip(line))
        for i, clip in ch.Items
            clip.Time := DateAdd(A_NowUTC, -(i - 1) * 7, "m")
        WinActivate(target.Hwnd)
        ch.Toggle()
        Sleep(180)
        SendLevel(1)
        SendEvent("^b")
        Sleep(180)
        Shot(ch.Panel.Hwnd, "clipboard-3-batch")
        ch.Close()
    } finally {
        MouseMove(mx, my, 0)
        if DirExist(dir)
            DirDelete(dir, true)
    }
}
try ReadmeShots()
catch as e
    ProbeOnError(e, "")
ExitApp()
