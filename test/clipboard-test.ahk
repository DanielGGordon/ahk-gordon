#Requires AutoHotkey v2.0
#SingleInstance Off
; winvm lock -- test/vm.sh run clipboard-test.ahk
#Include lib\winprobe.ahk
#Include ..\lib\clipboard-history.ahk

CheckClip(condition, what) {
    if !condition
        throw Error("Failed: " what)
    FileAppend("PASS " what Chr(10), "*")
}

Bytes(text, encoding := "UTF-16") {
    b := Buffer(StrPut(text, encoding))
    StrPut(text, b, encoding)
    return b
}

PutParts(parts, extra := 0) {
    b := ClipboardClip(parts).Pack(false)
    if extra {
        pos := b.Size - 4, b.Size += 12
        NumPut("uint", extra, "uint", 4, "uint", 0, "uint", 0, b, pos)
    }
    A_Clipboard := ClipboardAll(b)
    Sleep(120)
}

TestHistory() {
    ch := ClipboardHistory
    ch.PinDir := A_Temp "\clipboard-history-test-" ProcessExist()
    ch.RestartFile := ch.PinDir "\restart.dat"
    ch.Limit := 3
    old := ClipboardAll()
    try {
        ch.Start("#v")
        for text in ["one", "two", "one"]
            A_Clipboard := text, Sleep(100)
        CheckClip(ch.Items.Length = 2 && ch.Items[1].Text == "one", "repeated text promoted")
        ch.Items[1].Pin(ch.PinDir)
        for text in ["three", "four", "five"]
            A_Clipboard := text, Sleep(100)
        CheckClip(ch.Items.Length = 3 && ch.Items[3].File && ch.Items[2].Text = "four", "eviction skips pins")
        ch.TotalBytes := ch.Items[3].Size + 12
        ch.Remember(ClipboardClip(Map("Text", Bytes("new"))))
        CheckClip(ch.Items.Length = 2 && ch.Items[1].Text = "new" && ch.Items[2].File, "byte limit evicts unpinned clips")
        ch.TotalBytes := 160 * 1024 * 1024
        ch.Items := []
        ch.LoadPins()
        CheckClip(ch.Items.Length = 1 && ch.Items[1].Text == "one", "pin reload")
        ch.Items[1].Unpin()
        CheckClip(!FileExist(ch.PinDir "\*.pin"), "unpin removes file")
        ch.Items := []
        for id in [ClipboardClip.Exclude, ClipboardClip.Allow]
            PutParts(Map("Text", Bytes("private")), id)
        ch.PauseCapture()
        A_Clipboard := "skipped"
        Sleep(100)
        ch.PauseCapture()
        ch.MaxBytes := 8
        A_Clipboard := "too big"
        Sleep(100)
        CheckClip(!ch.Items.Length, "excluded, paused and oversized copies skipped")
        ch.MaxBytes := 4194304
        ; A two-pixel red/green PNG with no CF_DIB from the source application.
        hex := "89504e470d0a1a0a0000000d4948445200000002000000010806000000f4227f8a0000000e49444154789c63f8cfc0f01f040110f803fd4e95c16f0000000049454e44ae426082"
        png := Buffer(StrLen(hex) // 2)
        loop png.Size
            NumPut("uchar", Integer("0x" SubStr(hex, A_Index * 2 - 1, 2)), png, A_Index - 1)
        PutParts(Map("PNG", png))
        pic := ch.Items[1].Parts
        CheckClip(pic.Has("PNG") && pic.Has("Bitmap") && NumGet(pic["Bitmap"], 40, "uint") = 0xFFFF0000
            && NumGet(pic["Bitmap"], 44, "uint") = 0xFF00FF00, "PNG kept and decoded for bitmap-only targets")
        ch.Items := []
        parts := Map("Text", Bytes("café & 日本語"), "HTML", Bytes("<b>café</b>", "UTF-8"),
            "RTF", Bytes("{\rtf1 hello}", "UTF-8"), "Local", Buffer(4, 0))
        PutParts(parts)
        CheckClip(ch.Items.Length = 1 && ch.Items[1].Same(ClipboardClip(parts)), "Unicode, HTML, RTF and upload restriction")
        rich := ch.Items[1]
        rich.Pin(ch.PinDir)
        ch.Items := []
        ch.LoadPins()
        CheckClip(ch.Items[1].Same(rich), "rich pin reload")
        dib := Buffer(40 + 64 * 32 * 4, 0)
        NumPut("uint", 40, "int", 64, "int", 32, "ushort", 1, "ushort", 32, dib)
        loop 2048
            NumPut("uint", A_Index * 7179, dib, 40 + (A_Index - 1) * 4)
        PutParts(Map("Bitmap", dib))
        CheckClip(ch.Items.Length = 2 && ch.Items[1].Kind = "Image", "bitmap captured")
        w := Gui(, "Clipboard target")
        edit := w.AddEdit("w420 r4")
        w.Show()
        Sleep(120)
        ch.Toggle()
        Sleep(250)
        CheckClip(WinActive(ch.Panel.Hwnd) && ch.Rows[1].pic.Visible, "picker shows image")
        ch.ToggleCombine()
        ch.Combine(2)
        CheckClip(ch.Target && ch.Combining && InStr(ch.Hint.Text, "no text"), "mixed batch reports image without pasting")
        ch.Escape()
        Sleep(120)
        ch.Action("paste")
        Sleep(150)
        CheckClip(ClipboardClip.Available(8) && ch.Items.Length = 2, "bitmap replay without recapture")
        ch.Toggle()
        ch.Clear()
        CheckClip(ch.Items.Length = 1 && ch.Items[1].File, "clear preserves pins")
        Sleep(120)
        ch.Action("plain")
        Sleep(150)
        CheckClip(edit.Value == rich.Text && !ClipboardClip.Available(ClipboardClip.Formats["HTML"])
            && ClipboardClip.Available(ClipboardClip.Exclude) && ClipboardClip.Available(ClipboardClip.NoUpload) && ch.Items.Length = 1, "plain paste and no duplicate")
        ch.Toggle()
        Sleep(120)
        ch.Action("paste")
        Sleep(150)
        CheckClip(ClipboardClip.Available(ClipboardClip.Formats["HTML"]) && edit.Value == rich.Text rich.Text, "formatted paste")
        ch.Toggle()
        ch.Action("delete")
        CheckClip(!ch.Items.Length && !FileExist(ch.PinDir "\*.pin"), "delete removes pinned item")
        ch.Close()
        oldClip := ClipboardClip(Map("Text", Bytes("earlier note")))
        oldClip.Time := DateAdd(A_NowUTC, -48, "h")
        oldClip.Pin(ch.PinDir)
        ch.LoadPins()
        CheckClip(ch.Items.Length = 1 && ch.Items[1].Time = oldClip.Time, "pin reload keeps the original UTC timestamp")
        yesterday := ClipboardClip(Map("Text", Bytes("yesterday")))
        yesterday.Time := DateAdd(A_NowUTC, -24, "h")
        ch.Remember(yesterday)
        ch.Remember(ClipboardClip(Map("Text", Bytes("recent note"))))
        ch.Toggle()
        Sleep(130)
        CheckClip(ch.Matches.Length = 1 && ch.Matches[1].Text = "recent note", "only the last 12 hours by default")
        ch.Range.Value := 3
        ch.Search.Value := "note"
        ch.Refresh(1)
        CheckClip(ch.Matches.Length = 2 && ch.Matches[2].Text = "earlier note", "search older clips")
        ch.Date.Value := oldClip.LocalTime()
        ch.PickDate()
        CheckClip(ch.Matches.Length = 1 && ch.Matches[1].Time = oldClip.Time, "local calendar date and search together")
        ch.ToggleCombine()
        ch.Combine(2)
        CheckClip(ch.Target && ch.Combining, "too few clips keeps picker open")
        ch.Escape()
        CheckClip(ch.Target && !ch.Combining, "Escape cancels multi-paste")
        ch.Close()
        WinActivate(w.Hwnd)
        ch.Toggle()
        CheckClip(ch.Range.Value = 1 && ch.Matches.Length = 1, "reopen returns to recent clips")
        ch.Remember(ClipboardClip(Map("Text", Bytes("private upload flag"), "Local", Buffer(4, 0))))
        ch.ToggleCombine()
        ch.Combine(2)
        Sleep(220)
        CheckClip(A_Clipboard = "recent note`r`nprivate upload flag" && ClipboardClip.Available(ClipboardClip.NoUpload)
            && ClipboardClip.Available(ClipboardClip.Exclude), "numbered paste preserves privacy flags")
        ch.Remember(ClipboardClip(Map("Text", Bytes("earlier note"))))
        CheckClip(ch.Items[1].File && FileExist(ch.Items[1].File) && ch.Items[1].Time > oldClip.Time, "copying a pin again refreshes its time")
        ch.Items[1].Unpin()
        ch.Items := []
        left := ClipboardClip(Map("Text", Bytes("A")))
        right := ClipboardClip(Map("Text", Bytes("B")))
        right.Time := left.Time
        ch.Remember(left), ch.Remember(right)
        left.Pin(ch.PinDir), right.Pin(ch.PinDir)
        ch.Items := []
        ch.LoadPins()
        CheckClip(ch.Items[1].Text == "B" && ch.Items[2].Text == "A", "same-second pins retain copy order on reload")
        left.Unpin(), right.Unpin()
        right.Pin(ch.PinDir), left.Pin(ch.PinDir)
        ch.Items := []
        ch.LoadPins()
        CheckClip(ch.Items[1].Text == "B" && ch.Items[2].Text == "A", "pinning in reverse order also preserves copy order")
        WinActivate(w.Hwnd)
        ch.Toggle()
        Sleep(100)
        ch.ToggleCombine()
        ch.Combine(2)
        Sleep(200)
        CheckClip(A_Clipboard == "A`r`nB", "paste reloaded pins in copy order")
    } finally {
        ch.Paused := true
        A_Clipboard := old
        if DirExist(ch.PinDir)
            DirDelete(ch.PinDir, true)
    }
}
try TestHistory()
catch as e
    ProbeOnError(e, "")
ExitApp()
