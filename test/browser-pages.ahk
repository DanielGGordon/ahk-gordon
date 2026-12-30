#Requires AutoHotkey v2.0
#SingleInstance Off
; Disposable Windows desktop only. Start with no browser windows. Requires Chrome and Firefox.
#Include ..\scripts\windows\snap-save.ahk

CheckPage(ok, description) {
    if !ok
        throw Error(description)
    FileAppend("PASS " description "`n", "*")
}

WebTest() {
    pages := [{exe: "chrome.exe", class: "Chrome_WidgetWin_1", url: "https://example.org/?side=left&slot=1#first"}
        , {exe: "firefox.exe", class: "MozillaWindowClass", url: "https://example.com/?side=right&slot=1#second"}]
    if A_Args.Length {
        same := A_Args[1] = "chrome" ? 1 : 2
        pages[3 - same].exe := pages[same].exe
        pages[3 - same].class := pages[same].class
    }
    for w in pages
        if WinExist("ahk_exe " w.exe) || !BrowserPages.Path(w.exe)
            throw Error("Need an installed, closed " w.exe)
    dir := A_Temp "\ahk-page-test-" ProcessExist()
    DirCreate(dir)
    EnvSet("SNAP_SAVE_FILE", dir "\saved.ini")
    SnapSave.Notify := false, Snap.Notify := "off"
    SnapSave.Init()
    try {
        opened := BrowserPages.Prepare(pages)
        for i, w in pages {
            h := 0
            for hwnd, url in opened
                if url == w.url && WinGetProcessName(hwnd) = w.exe
                    h := hwnd
            w.hwnd := h
            CheckPage(h, "launch and read " w.exe)
            if i = 1
                SnapLeftHalf(h)
            else
                SnapRightHalf(h)
        }
        Sleep(500)
        saved := SnapSave.Save(1)
        CheckPage(saved.status = "saved" && saved.pages = 2, "capture both pages")
        slot := SnapSave.Parse(FileRead(SnapSave.File, "UTF-8"))[1]
        ; Leave other windows on the test desktop alone on restore.
        only := []
        for e in slot.windows
            if BrowserPages.Page(e)
                only.Push(e)
        slot.windows := only, slot.active := 1
        SnapSave._slots[1] := slot
        CheckPage(only.Length = 2 && only[1].frame.l != only[2].frame.l, "saved distinct frames and reloaded URLs")
        for w in pages
            WinClose(w.hwnd)
        for w in pages
            CheckPage(WinWaitClose(w.hwnd,, 6), "close " w.exe)
        Sleep(1500)
        loop 2 {
            result := SnapSave.Restore(1)
            CheckPage(result.matched = 2, "restore both windows on pass " A_Index)
            Sleep(500)
            for i, e in only {
                win := result.windows[i]
                live := SnapSave._Live(win.hwnd)
                CheckPage(live.exe = e.exe && BrowserPages.Read(live) == e.url
                    && Win32.RectEq(Snap._ReadFrame(win.hwnd), e.frame), e.exe " URL on correct side")
                CheckPage(WinGetCount("ahk_class " e.class " ahk_exe " e.exe) = (A_Args.Length ? 2 : 1), "no duplicates for " e.exe)
            }
        }
    } finally {
        for w in pages
            for h in WinGetList("ahk_class " w.class " ahk_exe " w.exe)
                try WinClose(h)
        DirDelete(dir, true)
    }
}

try WebTest()
catch as err {
    FileAppend("FAIL " err.Message " at " err.File " line " err.Line "`n", "*")
    ExitApp(1)
}
ExitApp(0)
