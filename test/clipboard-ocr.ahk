#Requires AutoHotkey v2.0
#SingleInstance Off
; winvm lock -- test/vm.sh run clipboard-ocr.ahk
; Text drawn into real bitmaps, read by Windows' own OCR: search, Ctrl+O, Enter, limits and
; failures in this process, then the single file on its own with real keys.
; Needs an installed Windows OCR language that reads English. Uses the desktop clipboard.
#Include lib\winprobe.ahk
#Include ..\lib\clipboard-history.ahk

CheckOcr(condition, what, extra := "") {
    if !condition
        throw Error("Failed: " what,, extra)
    FileAppend("PASS " what Chr(10), "*")
}

; A top-down 32-bit CF_DIB with black text on white, large enough to be read without mistakes.
Picture(w, h, lines, size := 24) {
    info := Buffer(40, 0)
    NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, info)
    dc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    dib := DllCall("CreateDIBSection", "ptr", dc, "ptr", info, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
    if !dib
        throw OSError()
    font := DllCall("CreateFont", "int", -size, "int", 0, "int", 0, "int", 0, "int", 400, "uint", 0, "uint", 0, "uint", 0,
        "uint", 1, "uint", 0, "uint", 0, "uint", 5, "uint", 0, "str", "Segoe UI", "ptr")
    old := DllCall("SelectObject", "ptr", dc, "ptr", dib, "ptr"), oldFont := DllCall("SelectObject", "ptr", dc, "ptr", font, "ptr")
    DllCall("PatBlt", "ptr", dc, "int", 0, "int", 0, "int", w, "int", h, "uint", 0xFF0062)
    for i, line in lines
        DllCall("TextOut", "ptr", dc, "int", 12, "int", 10 + Round((i - 1) * size * 1.6), "str", line, "int", StrLen(line))
    DllCall("GdiFlush")
    out := Buffer(40 + w * h * 4)
    DllCall("RtlMoveMemory", "ptr", out, "ptr", info, "uptr", 40)
    DllCall("RtlMoveMemory", "ptr", out.Ptr + 40, "ptr", bits, "uptr", w * h * 4)
    DllCall("SelectObject", "ptr", dc, "ptr", old), DllCall("SelectObject", "ptr", dc, "ptr", oldFont)
    DllCall("DeleteObject", "ptr", font), DllCall("DeleteObject", "ptr", dib), DllCall("DeleteDC", "ptr", dc)
    return out
}

; The same picture as a PNG with black text on a fully transparent background, which is black too.
TransparentPng(dib) {
    ClipboardClip.GdiPlus()
    w := NumGet(dib, 4, "int"), h := -NumGet(dib, 8, "int"), px := Buffer(w * h * 4)
    loop w * h
        NumPut("uint", (255 - NumGet(dib, 40 + (A_Index - 1) * 4, "uchar")) << 24, px, (A_Index - 1) * 4)
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", w, "int", h, "int", w * 4, "int", 0x26200A, "ptr", px, "ptr*", &image := 0)
    id := Buffer(16)
    DllCall("ole32\CLSIDFromString", "wstr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "ptr", id)
    stream := DllCall("shlwapi\SHCreateMemStream", "ptr", 0, "uint", 0, "ptr")
    if DllCall("gdiplus\GdipSaveImageToStream", "ptr", image, "ptr", stream, "ptr", id, "ptr", 0)
        throw Error("Could not encode the PNG")
    DllCall("gdiplus\GdipDisposeImage", "ptr", image)
    ComCall(5, stream, "int64", 0, "uint", 1, "uint64*", &n := 0) ; Seek to the current position
    ComCall(5, stream, "int64", 0, "uint", 0, "ptr", 0)
    png := Buffer(n)
    ComCall(3, stream, "ptr", png, "uint", n, "ptr", 0)
    ObjRelease(stream)
    return png
}

; Put formats on the desktop clipboard, optionally with a privacy flag, and let the history capture them.
Copy(parts, flag := 0) {
    b := ClipboardClip(parts).Pack(false)
    if flag {
        pos := b.Size - 4, b.Size += 12
        NumPut("uint", flag, "uint", 4, "uint", 0, "uint", 0, b, pos)
    }
    A_Clipboard := ClipboardAll(b)
    Sleep(120)
}

WaitUntil(test, what, ms := 6000) {
    end := A_TickCount + ms
    while !test() {
        if A_TickCount > end
            throw Error("Timed out: " what)
        Sleep(15)
    }
}

ReadIt(clip) {
    WaitUntil(() => !clip.Unread(), "reading a picture")
    return clip.Ocr
}

Invoice := "Invoice 48213 is due on Friday"
Request := "Please send the signed contract before Monday"

InProcess() {
    ch := ClipboardHistory
    ch.PinDir := A_Temp "\clipboard-ocr-test-" ProcessExist()
    w := Gui(, "OCR paste target")
    edit := w.AddEdit("w460 r5")
    w.Show()
    Open() {
        WinActivate(w.Hwnd), WinWaitActive(w.Hwnd,, 2)
        edit.Value := "", edit.Focus()
        ch.Toggle()
        if !WinWaitActive(ch.Panel.Hwnd,, 2)
            throw Error("Picker did not open")
    }
    ch.Start("#v")
    try {
        ; Reading, search and both kinds of paste, from a source that forbids cloud upload.
        invoicePicture := Picture(620, 140, [Invoice, Request])
        A_Clipboard := "plain note"
        Sleep(120)
        Copy(Map("Bitmap", invoicePicture, "Local", Buffer(4, 0)))
        A_Clipboard := "a later note"
        Sleep(120)
        CheckOcr(ch.Items.Length = 3, "copies are captured before any text is read")
        clip := ch.Items[2]
        text := ReadIt(clip)
        CheckOcr(text == Invoice Chr(13) Chr(10) Request, "text read line by line", text)
        CheckOcr(clip.Text = "" && clip.Kind = "Image" && clip.Parts.Count = 2, "clip itself unchanged")
        Open()
        CheckOcr(ch.PlainAction = "plain" && ch.Plain.Text = "Paste as plain text", "text clip keeps its buttons")
        ch.Action("ocr")
        CheckOcr(ch.Target && InStr(ch.Hint.Text, "Ctrl+O"), "Ctrl+O on a text clip explains itself")
        ch.Search.Value := "friday please send" ; across a line break
        ch.Refresh(1)
        CheckOcr(ch.Matches.Length = 1 && ch.Matches[1] = clip, "search finds text inside the picture")
        CheckOcr(ch.Rows[1].pic.Visible && InStr(ch.Rows[1].body.Text, "Friday"), "row shows the picture and its text", ch.Rows[1].body.Text)
        CheckOcr(ch.Plain.Enabled && ch.Plain.Text = "Paste text from picture" && InStr(ch.Hint.Text, "Ctrl+O"), "button and hint offer the text")
        ch.Search.Value := "before monday"
        ch.Refresh(1)
        CheckOcr(SubStr(ch.Rows[1].body.Text, 1, 1) = "…" && InStr(ch.Rows[1].body.Text, "before monday"), "preview starts near a late match", ch.Rows[1].body.Text)
        ch.Action(ch.PlainAction)
        Sleep(250)
        CheckOcr(edit.Value == Invoice Chr(10) Request, "paste the text", edit.Value)
        CheckOcr(!ClipboardClip.Available(8) && ClipboardClip.Available(ClipboardClip.NoUpload)
            && ClipboardClip.Available(ClipboardClip.Exclude) && ch.Items.Length = 3, "pasted text keeps the privacy flags and is not recaptured")
        Open()
        ch.Search.Value := "48213"
        ch.Refresh(1)
        ch.Action("paste")
        Sleep(250)
        DllCall("OpenClipboard", "ptr", A_ScriptHwnd)
        try back := ClipboardClip.ReadBytes(8, 100000000)
        finally DllCall("CloseClipboard")
        CheckOcr(edit.Value = "" && back && back.Size = invoicePicture.Size
            && !DllCall("msvcrt\memcmp", "ptr", back, "ptr", invoicePicture, "uptr", back.Size, "cdecl int"), "Enter pastes the original picture bytes")

        ; Pins are read again after a restart. The text is never written to disk.
        clip.Pin(ch.PinDir)
        ch.Items := []
        ch.LoadPins()
        CheckOcr(ch.Items[1].Ocr = "" && InStr(ReadIt(ch.Items[1]), "48213"), "a reloaded pin becomes searchable")
        ch.Items[1].Unpin()

        ; Private and paused copies never reach the reader.
        ch.Items := []
        Copy(Map("Bitmap", invoicePicture), ClipboardClip.Exclude)
        Copy(Map("Bitmap", invoicePicture), ClipboardClip.Allow)
        ch.PauseCapture()
        Copy(Map("Bitmap", Picture(300, 60, ["paused"])))
        ch.PauseCapture()
        Sleep(400)
        CheckOcr(!ch.Items.Length && !ch.Reading, "excluded and paused pictures are neither kept nor read")

        ; PNG with transparency, and one that is copied with its own text.
        Copy(Map("PNG", TransparentPng(invoicePicture)))
        CheckOcr(InStr(ReadIt(ch.Items[1]), "48213"), "black text on a transparent PNG", ch.Items[1].Ocr ch.Items[1].OcrNote)
        own := Buffer(StrPut("cells", "UTF-16"))
        StrPut("cells", own, "UTF-16")
        Copy(Map("Text", own, "Bitmap", Picture(420, 60, ["Budget total 9157"])))
        Sleep(600)
        CheckOcr(ch.Items[1].Ocr = "", "a picture copied with text is not read by itself")
        Open()
        CheckOcr(ch.PlainAction = "plain" && InStr(ch.Hint.Text, "Ctrl+O"), "its plain text stays on the button")
        ch.Action("ocr")
        WaitUntil(() => !ch.Target, "paste after reading on request")
        Sleep(250)
        CheckOcr(edit.Value == "Budget total 9157", "Ctrl+O reads it on request and then pastes", edit.Value)

        ; Ctrl+O before the reader gets there, then the same with a change of mind.
        ch.Remember(ClipboardClip(Map("Bitmap", Picture(420, 60, ["Gate 27 boards now"]))))
        Open()
        ch.Action("ocr")
        CheckOcr(InStr(ch.Hint.Text, "Reading"), "shows that it is reading", ch.Hint.Text)
        WaitUntil(() => !ch.Target, "paste after reading")
        Sleep(250)
        CheckOcr(edit.Value == "Gate 27 boards now", "Ctrl+O waits for the text", edit.Value)
        ch.Remember(late := ClipboardClip(Map("Bitmap", Picture(420, 60, ["Do not paste this"]))))
        Open()
        ch.Action("ocr")
        ch.Move(1)
        ReadIt(late)
        Sleep(250)
        CheckOcr(ch.Target && edit.Value = "", "selecting another clip cancels it")
        ch.Close()

        ; A result that arrives while searching keeps the selection.
        ch.Items := []
        ch.Remember(older := ClipboardClip(Map("Bitmap", Picture(420, 60, ["Falcon report one"]))))
        ReadIt(older)
        Open()
        ch.Search.Value := "falcon"
        ch.Refresh(1)
        ch.Remember(newer := ClipboardClip(Map("Bitmap", Picture(420, 60, ["Falcon report two"]))))
        ReadIt(newer)
        WaitUntil(() => ch.Matches.Length = 2, "search gains a match")
        CheckOcr(ch.Cur = 2 && ch.Matches[ch.Cur] = older, "a new match does not move the selection")
        ch.Close()

        ; No text, too large, no recognizer. Enter still works for each.
        ch.Remember(blank := ClipboardClip(Map("Bitmap", Picture(200, 100, []))))
        ReadIt(blank)
        Open()
        CheckOcr(blank.OcrNote = "No text found" && ch.Plain.Text = blank.OcrNote && !ch.Plain.Enabled && ch.PasteButton.Enabled, "picture without text")
        ch.Close()
        limit := ClipboardOcr.MaxPixels, ClipboardOcr.MaxPixels := 1000
        ch.Remember(huge := ClipboardClip(Map("Bitmap", Picture(420, 60, ["Too many pixels"]))))
        ReadIt(huge)
        ClipboardOcr.MaxPixels := limit
        CheckOcr(huge.Ocr = "" && InStr(huge.OcrNote, "too large"), "oversized picture is skipped", huge.OcrNote)
        engine := ClipboardOcr.Engine, ClipboardOcr.Engine := 0
        factory := ClipboardOcr.GetOwnPropDesc("Factory")
        ClipboardOcr.DefineProp("Factory", {Call: (*) => ComCall(6, 0)}) ; fails like a missing Windows component
        try {
            ch.Remember(lost := ClipboardClip(Map("Bitmap", Picture(420, 60, ["Back again 306"]))))
            ReadIt(lost)
            CheckOcr(InStr(lost.OcrNote, "unavailable"), "missing recognizer is reported", lost.OcrNote)
            Open()
            ch.Action("ocr")
            Sleep(300)
            CheckOcr(ch.Target && InStr(ch.Hint.Text, "unavailable") && edit.Value = "", "Ctrl+O says so and keeps the picker open", ch.Hint.Text)
        } finally {
            ClipboardOcr.DefineProp("Factory", factory)
            ClipboardOcr.Engine := engine
        }
        ch.Action("ocr")
        WaitUntil(() => !ch.Target, "retry")
        Sleep(250)
        CheckOcr(edit.Value == "Back again 306", "Ctrl+O tries again once it works", edit.Value)

        ; Limits on kept text and size, and the time taken from the main thread.
        many := []
        loop 60
            many.Push("Row " A_Index " " Request)
        chars := ClipboardOcr.MaxChars, ClipboardOcr.MaxChars := 200
        ch.Remember(cut := ClipboardClip(Map("Bitmap", Picture(900, 2000, many))))
        ReadIt(cut)
        ClipboardOcr.MaxChars := chars
        CheckOcr(StrLen(cut.Ocr) > 100 && StrLen(cut.Ocr) <= 200 && RegExMatch(cut.Ocr, "Monday$"), "kept text stops at a whole line", cut.Ocr)
        for size in [[1920, 1080], [3840, 2160], [1000, 12000]] {
            big := ClipboardClip(Map("Bitmap", Picture(size[1], size[2], many, 24)))
            start := A_TickCount
            job := ClipboardOcr(big)
            busy := A_TickCount - start
            WaitUntil(() => job.Finish(), "large picture", 20000)
            CheckOcr(InStr(big.Ocr, "signed contract") && busy < 1000, size[1] "x" size[2] " read; main thread busy " busy " ms of " (A_TickCount - start))
        }
    } finally {
        ch.Paused := true
        if ch.Target
            ch.Close()
        ch.Items := []
        Hotkey("$#v", "Off")
        w.Destroy()
        if DirExist(ch.PinDir)
            DirDelete(ch.PinDir, true)
    }
}

; The downloaded file by itself, in a separate process, with real keys. Its TEMP and
; LOCALAPPDATA are a folder of our own, so a file it leaves behind is easy to see.
Standalone() {
    dir := A_Temp "\clipboard-ocr-" ProcessExist(), pid := 0
    DirCreate(dir)
    script := dir "\clipboard-history.ahk"
    FileCopy(A_ScriptDir "\..\lib\clipboard-history.ahk", script)
    env := Map()
    for name in ["LOCALAPPDATA", "TEMP", "TMP"]
        env[name] := EnvGet(name), EnvSet(name, dir)
    w := Gui(, "OCR key target")
    edit := w.AddEdit("w460 r5")
    w.Show()
    edit.Focus()
    try {
        SendLevel(1)
        SetKeyDelay(35, 35)
        Run('"' A_AhkPath '" /ErrorStdOut "' script '"',,, &pid)
        Sleep(800)
        Copy(Map("Bitmap", Picture(620, 140, [Invoice, Request])))
        Sleep(200)
        A_Clipboard := "a later note"
        Sleep(1500)
        Search(keys) {
            WinActivate(w.Hwnd), WinWaitActive(w.Hwnd,, 2)
            SendEvent("#v")
            if !(h := WinWaitActive("Clipboard history ahk_pid " pid,, 3))
                throw Error("Standalone Win+V failed")
            SendEvent("48213")
            Sleep(250)
            if A_Args.Length && A_Args[1] = "show"
                Sleep(4000)
            SendEvent(keys)
            if !WinWaitActive(w.Hwnd,, 3)
                throw Error("Nothing was pasted",, keys)
            Sleep(300)
        }
        Search("^o")
        CheckOcr(edit.Value == Invoice Chr(10) Request, "standalone: Win+V, search, Ctrl+O pastes the text", edit.Value)
        Search("{Enter}")
        CheckOcr(edit.Value == Invoice Chr(10) Request && ClipboardClip.Available(8), "standalone: Enter pastes the picture")
        files := ""
        loop files dir "\*", "FR"
            files .= A_LoopFileName " "
        CheckOcr(files = "clipboard-history.ahk ", "standalone: no picture or text left on disk", files)
    } finally {
        if pid && ProcessExist(pid)
            ProcessClose(pid), ProcessWaitClose(pid, 3)
        for name, value in env
            EnvSet(name, value)
        w.Destroy()
        DirDelete(dir, true)
    }
}

saved := ClipboardAll()
try {
    InProcess()
    Standalone()
} catch as e {
    A_Clipboard := saved
    ProbeOnError(e, "")
}
A_Clipboard := saved
ExitApp()
