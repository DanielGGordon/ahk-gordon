#Requires AutoHotkey v2.0
#SingleInstance Off
; winvm lock -- test/vm.sh run clipboard-restart.ahk
; Unpinned clips survive a restart and nothing else. A second process with its own LOCALAPPDATA runs the
; history, and lists what it holds in items.txt whenever it has finished loading.
#Include lib\winprobe.ahk
#Include ..\lib\clipboard-history.ahk

ID_RELOAD := 65303, ID_EXIT := 65307

Check(ok, what, detail := "") {
    if !ok
        throw Error("Failed: " what,, detail)
    FileAppend("PASS " what "`n", "*")
}

Bytes(text) {
    b := Buffer(StrPut(text, "UTF-16"))
    StrPut(text, b, "UTF-16")
    return b
}

Contents(path) {
    b := FileRead(path, "RAW")
    return StrGet(b, b.Size, "CP28591")
}

RestartTest() {
    dir := A_Temp "\clipboard-restart-" ProcessExist(), data := dir "\ahk-gordon\clipboard-restart.dat"
    DirCreate(dir)
    oldAppData := EnvGet("LOCALAPPDATA"), oldClipboard := ClipboardAll()
    EnvSet("LOCALAPPDATA", dir)
    FileCopy(A_ScriptDir "\..\lib\clipboard-history.ahk", dir "\clipboard-history.ahk")
    child := dir "\child.ahk", list := dir "\items.txt"
    FileAppend('
    (
        #Requires AutoHotkey v2.0
        #SingleInstance Force
        #Include clipboard-history.ahk
        ClipboardHistory.Start("^!#F11")
        OnMessage(0x8001, (*) => ExitApp(1))
        SetTimer(Report, 50)
        Report() {
            static last := ""
            if ClipboardHistory.Loading
                return
            text := ProcessExist() "``n"
            for clip in ClipboardHistory.Items
                text .= clip.Time " " (clip.File ? "pin " : "") clip.Kind " " clip.Size " " SubStr(clip.Text, 1, 40) "``n"
            if text == last
                return
            last := text
            try FileOpen(A_ScriptDir "\items.txt", "w", "UTF-8").Write(text)
        }
    )', child, "UTF-8")
    DetectHiddenWindows(true)
    title := child " - AutoHotkey ahk_class AutoHotkey", pid := 0

    ; Wait for a new process to list its clips. Returns them without the process id.
    Loaded(was) {
        loop 200 {
            try {
                text := FileRead(list, "UTF-8"), cut := InStr(text, "`n")
                if cut && (pid := Integer(SubStr(text, 1, cut - 1))) != was && ProcessExist(pid)
                    return SubStr(text, cut + 1)
            }
            Sleep(50)
        }
        throw Error("The history did not start")
    }
    Launch() {
        was := pid
        Run('"' A_AhkPath '" /ErrorStdOut "' child '"')
        return Loaded(was)
    }
    Close(marked := false) {
        hwnd := WinExist(title)
        if marked
            DllCall("SetProp", "ptr", hwnd, "str", "ahk-gordon.restart", "ptr", 1)
        PostMessage(0x111, ID_EXIT, 0,, hwnd)
        if !WinWaitClose(hwnd,, 4)
            throw Error("The history did not exit")
    }
    Reloaded() {
        was := pid
        PostMessage(0x111, ID_RELOAD, 0,, title)
        return Loaded(was)
    }
    Listed() {
        Sleep(300)
        text := FileRead(list, "UTF-8")
        return SubStr(text, InStr(text, "`n") + 1)
    }

    try {
        A_Clipboard := "from before the start"
        Check(Launch() = "", "starts empty")
        A_Clipboard := "secret alpha", Sleep(150)
        dib := Buffer(40 + 64 * 32 * 4, 0)
        NumPut("uint", 40, "int", 64, "int", 32, "ushort", 1, "ushort", 32, dib)
        A_Clipboard := ClipboardAll(ClipboardClip(Map("Bitmap", dib)).Pack(false)), Sleep(150)
        A_Clipboard := "secret beta", Sleep(1100)
        items := Listed()
        Check(RegExMatch(items, "s)^\d+ Text \d+ secret beta\n\d+ Image \d+ \n\d+ Text \d+ secret alpha\n$"), "three clips held", items)
        Check(Reloaded() == items, "reload keeps every clip, its time and the order", Listed())
        Check(!FileExist(data), "the file is gone once it is loaded")

        Close(true)
        raw := FileExist(data) ? Contents(data) : ""
        Check(raw != "" && !InStr(raw, "s`0e`0c`0r`0e`0t") && !InStr(raw, "secret"), "marked exit writes an encrypted file")
        Check(Launch() == items, "start after a marked exit has the same clips", Listed())
        Check(Launch() == items, "second launch replacing the first keeps them", Listed())

        ; A new version that fails while it starts exits with a nonzero code. The restored one still needs the clips.
        PostMessage(0x8001, 0, 0,, title)
        WinWaitClose(title,, 4)
        Check(Launch() == items, "failed start (exit code 1) keeps them", Listed())

        Close()
        Check(!FileExist(data) && Launch() = "", "Exit from the tray forgets them", Listed())

        Close()
        FileAppend("not clipboard data at all", data, "UTF-8-RAW")
        Check(Launch() = "" && !FileExist(data), "a damaged file is dropped")
        Close()

        ; In this process: pins are not written twice, and the largest history stays inside the time limit.
        ch := ClipboardHistory
        ch.PinDir := dir "\pins", ch.RestartFile := dir "\big.dat"
        pinned := ClipboardClip(Map("Text", Bytes("pinned")))
        ch.Remember(pinned), pinned.Pin(ch.PinDir)
        ch.Remember(ClipboardClip(Map("Text", Bytes("loose"))))
        ch.SaveRestart()
        ch.Items := [], ch.LoadPins(), ch.LoadRestart()
        Check(ch.Items.Length = 2 && ch.Items[1].Text = "loose" && !ch.Items[1].File && ch.Items[2].File, "pins and other clips come back once each")
        pinned.Unpin()

        ch.Items := []
        loop 500
            ch.Remember(ClipboardClip(Map("Text", Bytes("clip " A_Index))))
        t := A_TickCount, ch.SaveRestart(), save := A_TickCount - t
        ch.Items := [], t := A_TickCount, ch.LoadRestart(), load := A_TickCount - t
        Check(ch.Items.Length = 500 && ch.Items[1].Text = "clip 500" && ch.Items[500].Text = "clip 1",
            "500 text clips: save " save " ms, load " load " ms", ch.Items.Length)

        ch.Items := []
        loop 4 { ; about 33 MB each, as a 4K screenshot
            big := Buffer(40 + 3840 * 2160 * 4, A_Index)
            clip := ClipboardClip(Map("Bitmap", big))
            clip.OcrNote := "skip"
            ch.Remember(clip)
        }
        t := A_TickCount, ch.SaveRestart(), save := A_TickCount - t
        ch.Items := [], t := A_TickCount, ch.LoadRestart(), load := A_TickCount - t
        Check(save < 1500 && ch.Items.Length = 4 && NumGet(ch.Items[1].Parts["Bitmap"], 100, "uchar") = 4,
            "four 4K pictures: " ch.Items.Length " kept, newest first, save " save " ms, load " load " ms", save)

        ; Out of time before the first clip.
        ch.RestartMs := -1, ch.SaveRestart()
        Check(!FileExist(ch.RestartFile ".tmp"), "no partial file")
        ch.RestartMs := 1000

        ; One changed byte in the last clip: the others still load, and the bad one never does.
        ch.Items := []
        for text in ["older", "newer"]
            ch.Remember(ClipboardClip(Map("Text", Bytes(text))))
        ch.SaveRestart()
        raw := FileRead(ch.RestartFile, "RAW")
        NumPut("uchar", NumGet(raw, raw.Size - 1, "uchar") ^ 1, raw, raw.Size - 1)
        FileOpen(ch.RestartFile, "w", "UTF-8-RAW").RawWrite(raw)
        ch.Items := [], ch.LoadRestart()
        Check(ch.Items.Length = 1 && ch.Items[1].Text = "newer", "a changed clip is refused")
    } finally {
        if hwnd := WinExist(title)
            try ProcessClose(WinGetPID(hwnd)), Sleep(300)
        ClipboardHistory.Items := []
        EnvSet("LOCALAPPDATA", oldAppData)
        A_Clipboard := oldClipboard
        try DirDelete(dir, true)
    }
}
try RestartTest()
catch as e
    ProbeOnError(e, "")
ExitApp()
