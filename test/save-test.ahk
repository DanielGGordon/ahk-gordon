#Requires AutoHotkey v2.0
#SingleInstance Off
; save-test.ahk -- in-process tests of scripts\windows\snap-save.ahk (docs/layouts-save-design.md section 13).
;
;   test/vm.sh run save-test.ahk model        L1 title similarity, L2 matching, L3 monitors and MapRect: no windows
;   test/vm.sh run save-test.ahk file         L4 the file: write three arrangements, read back, hand edits
;   test/vm.sh run save-test.ahk torect       L5 (part) Snap.ToRect on test windows: odd rectangles, past the
;                                             screen edge, from maximized and minimized without activation
;   test/vm.sh run save-test.ahk taskbar      L7 (part) Taskbar.Order against windows with app ids in a known
;                                             button order; L11 (model) a fill that refuses its spot
;   test/vm.sh run save-test.ahk all          all of them
;
; One JSON line per check, a summary line; exit 1 when a check fails.
#Include lib\winprobe.ahk
#Include ..\scripts\windows\snap-save.ahk

FAILS := 0, CHECKS := 0
parts := []
for a in A_Args
    for p in StrSplit(a, ",")
        parts.Push(p)
if !parts.Length || parts[1] = "all"
    parts := ["model", "file", "torect", "taskbar"]
for part in parts {
    try {
        switch part {
            case "model":   PartModel()
            case "file":    PartFile()
            case "torect":  PartToRect()
            case "taskbar": PartTaskbar()
            default:        Check("unknown part " part, false)
        }
    } catch as e
        Check("part " part ": error " e.Message " line " e.Line, false)
}
Out({summary: "save-test", parts: parts.Length, checks: CHECKS, fails: FAILS, pass: FAILS = 0})
ExitApp(FAILS ? 1 : 0)

Check(name, ok, extra := "") {
    global FAILS, CHECKS
    CHECKS++
    o := {check: name, pass: ok ? 1 : 0}
    if IsObject(extra)
        for k, v in extra.OwnProps()
            o.%k% := v
    Out(o)
    if !ok
        FAILS++
    return ok
}

Rc(l, t, w, h) => Win32.LTRB(l, t, l + w, t + h)
RS(r) => IsObject(r) ? r.l "," r.t "," r.w "," r.h : "none"

; ================================================================ L1 L2 L3

PartModel() {
    ; L1: the table of section 6.1
    rows := [["main.ahk - ahk-gordon - Visual Studio Code", "hotkeys.ahk - ahk-gordon - Visual Studio Code", 0.857]
        , ["main.ahk - ahk-gordon - Visual Studio Code", "index.ts - webapp - Visual Studio Code", 0.462]
        , ["Inbox (3) - Gmail - Google Chrome", "Inbox (12) - Gmail - Google Chrome", 0.8]
        , ["Untitled - Notepad", "notes.txt - Notepad", 0.4]
        , ["Calculator", "", 0]]
    for row in rows {
        s := Round(SnapSave.Similarity(row[1], row[2]), 3), s2 := Round(SnapSave.Similarity(row[2], row[1]), 3)
        Check("L1 similarity " row[1] " / " row[2], s = row[3] && s2 = s, {got: s, symmetric: s2, want: row[3]})
    }
    Check("L1 Similarity(a, a) = 1", SnapSave.Similarity("report - draft 2", "report - draft 2") = 1)
    Check("L1 words of letters in any script", Round(SnapSave.Similarity(Chr(0x65E5) Chr(0x672C) " - caf" Chr(0xE9), "caf" Chr(0xE9) " " Chr(0x65E5) Chr(0x672C)), 3) = 1)

    ; L2: matching
    E(exe, title, cls := "C", app := "", hwnd := 0, pid := 0) => {exe: exe, title: title, class: cls, app: app, hwnd: hwnd, pid: pid}
    entries := [
        E("Code.exe", "main.ahk - ahk-gordon - Visual Studio Code"),          ; 1 -> similar (ahk-gordon)
        E("Code.exe", "index.ts - webapp - Visual Studio Code"),              ; 2 -> similar (webapp)
        E("notepad.exe", "todo.txt - Notepad", "Notepad", "", 0x111, 50),     ; 3 -> title: the title decides before the handle
        E("ApplicationFrameHost.exe", "Calculator", "AFW", "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"),   ; 4 -> title
        E("ApplicationFrameHost.exe", "Settings", "AFW", "windows.immersivecontrolpanel_cw5n1h2txyewy!microsoft.windows.immersivecontrolpanel"),   ; 5 -> none
        E("explorer.exe", "Public", "CabinetWClass", "", 0x222, 60),          ; 6 -> hwnd 0x222 belongs to another exe now: title
        E("explorer.exe", "Public", "CabinetWClass"),                         ; 7 -> same title twice: the second Public
        E("mspaint.exe", "a.png - Paint"),                                    ; 8 -> app (no common word... "paint" is common: similar)
        E("cmd.exe", "zzz"),                                                  ; 9 -> nothing open
        E("regedit.exe", "Registry Editor", "RegEdit_RegEdit"),               ; 10 -> app (title shares no word)
    ]
    live := [
        E("Code.exe", "app.ts - webapp - Visual Studio Code"),                ; 1
        E("Code.exe", "hotkeys.ahk - ahk-gordon - Visual Studio Code"),       ; 2
        E("notepad.exe", "something else - Notepad", "Notepad", "", 0x111, 50),   ; 3 entry 3's own window, another title now: unused
        E("ApplicationFrameHost.exe", "Calculator", "AFW", "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"),   ; 4
        E("notepad.exe", "todo.txt - Notepad", "Notepad", "", 0x333, 51),     ; 5 entry 3's title
        E("Paint.exe", "b.png - Paint"),                                      ; 6 other exe: never
        E("explorer.exe", "Public", "CabinetWClass", "", 0x444, 70),          ; 7
        E("explorer.exe", "Public", "CabinetWClass", "", 0x222, 99),          ; 8 hwnd reused by another pid
        E("mspaint.exe", "c.png - Paint"),                                    ; 9
        E("regedit.exe", "HKEY_LOCAL_MACHINE", "RegEdit_RegEdit"),            ; 10
        E("regedit.exe", "xyz", "Other"),                                     ; 11 same exe, other class: after 10
        E("ApplicationFrameHost.exe", "Calculator", "AFW", "Some.Other!App"), ; 12 same exe, other app id
    ]
    want := [[2, "similar"], [1, "similar"], [5, "title"], [4, "title"], [0, ""], [7, "title"], [8, "title"], [9, "similar"], [0, ""], [10, "app"]]
    got := SnapSave.Match(entries, live)
    usedTwice := false, seen := Map()
    for i, g in got {
        if g.live && seen.Has(g.live)
            usedTwice := true
        seen[g.live] := 1
        Check("L2 match entry " i " (" entries[i].title ")", g.live = want[i][1] && g.how = want[i][2], {got: g.live " " g.how, want: want[i][1] " " want[i][2]})
    }
    Check("L2 no live window used twice", !usedTwice)
    ; the two-project case saved in the other order gives the same pairs
    got2 := SnapSave.Match([entries[2], entries[1]], [live[2], live[1]])
    Check("L2 two VS Code projects, other order", got2[1].live = 2 && got2[2].live = 1, {got: got2[1].live "," got2[2].live})
    ; two Explorer windows that swapped folders: each saved folder goes where a window shows it now (review fix)
    gs := SnapSave.Match([E("explorer.exe", "X", "CabinetWClass", "", 0xA1, 7), E("explorer.exe", "Y", "CabinetWClass", "", 0xA2, 7)]
        , [E("explorer.exe", "Y", "CabinetWClass", "", 0xA1, 7), E("explorer.exe", "X", "CabinetWClass", "", 0xA2, 7)])
    Check("L2 swapped titles: by title, not by handle", gs[1].live = 2 && gs[1].how = "title" && gs[2].live = 1 && gs[2].how = "title"
        , {got: gs[1].live " " gs[1].how ", " gs[2].live " " gs[2].how})
    ; two windows with one title: each entry gets its own window back
    gs := SnapSave.Match([E("explorer.exe", "Public", "CabinetWClass", "", 0xB1, 8), E("explorer.exe", "Public", "CabinetWClass", "", 0xB2, 8)]
        , [E("explorer.exe", "Public", "CabinetWClass", "", 0xB2, 8), E("explorer.exe", "Public", "CabinetWClass", "", 0xB1, 8)])
    Check("L2 one title twice: each its own window", gs[1].live = 2 && gs[1].how = "hwnd" && gs[2].live = 1 && gs[2].how = "hwnd"
        , {got: gs[1].live " " gs[1].how ", " gs[2].live " " gs[2].how})
    ; the same window with a new title, another window of the app with an unrelated one: the handle decides
    gs := SnapSave.Match([E("msedge.exe", "Inbox - Mail", "Chrome_WidgetWin_1", "", 0xC1, 9)]
        , [E("msedge.exe", "News", "Chrome_WidgetWin_1", "", 0xC2, 9), E("msedge.exe", "Weather", "Chrome_WidgetWin_1", "", 0xC1, 9)])
    Check("L2 new title: the same window by handle", gs[1].live = 2 && gs[1].how = "hwnd", {got: gs[1].live " " gs[1].how})
    ; more windows than entries / more entries than windows
    got3 := SnapSave.Match([E("a.exe", "x"), E("a.exe", "y"), E("a.exe", "z")], [E("a.exe", "q")])
    Check("L2 more entries than windows: the first entry by tier 3", got3[1].live = 1 && got3[1].how = "app" && !got3[2].live && !got3[3].live)

    ; Page identity takes priority over titles and handles, but only for Chrome and Firefox.
    Page(exe, url, h := 0) {
        item := E(exe, "Same title", exe = "chrome.exe" ? "Chrome_WidgetWin_1" : "MozillaWindowClass", "", h, 9)
        item.url := url
        return item
    }
    a := "https://example.org/Left?q=1&more=2#tab", b := "https://example.org/left?q=1&more=2#tab"
    gs := SnapSave.Match([Page("chrome.exe", a, 1), Page("chrome.exe", b, 2), Page("firefox.exe", a)]
        , [Page("chrome.exe", b, 1), Page("firefox.exe", a), Page("chrome.exe", a, 2)])
    Check("L2 swapped case-sensitive URLs before HWND or title, browser-specific", gs[1].live = 3 && gs[2].live = 1 && gs[3].live = 2)
    gs := SnapSave.Match([E("chrome.exe", "Same title"), Page("chrome.exe", a), Page("chrome.exe", a)]
        , [Page("chrome.exe", a), Page("chrome.exe", b)])
    Check("L2 repeated URL needs a separate window and has priority over title", gs[1].live = 2 && gs[2].live = 1 && !gs[3].live)
    gs := SnapSave.Match([Page("firefox.exe", a, 55)], [Page("firefox.exe", b, 55)])
    Check("L2 changed tab never satisfies saved URL", !gs[1].live)
    SnapSave.BrowserUrls := false
    gs := SnapSave.Match([Page("firefox.exe", a, 55)], [Page("firefox.exe", b, 55)])
    SnapSave.BrowserUrls := true
    Check("L2 URL setting off restores by window", gs[1].how = "hwnd")
    Check("L2 only web pages in supported browsers", BrowserPages.Valid("http://localhost:9100/test%20one")
        && !BrowserPages.Page(Page("msedge.exe", a)) && !BrowserPages.Page(Page("cmd.exe", a)))
    for bad in ["file:///C:/test", "javascript:alert(1)", "about:config", "chrome://settings", 'https://example.org/" --switch'
        , "https://host/\", "https://name:password@example.org/", "https://site/`n", "https://", "http://site/ spaces"]
        Check("L2 reject unsafe link " A_Index, !BrowserPages.Valid(bad))

    pages := [Page("chrome.exe", a), Page("chrome.exe", b), Page("chrome.exe", a), Page("firefox.exe", a)]
    matches := SnapSave.Match(pages, [])
    first := BrowserPages.Pending(pages, matches, Map(), 100)
    later := BrowserPages.Pending(pages, matches, Map(1, 100, 4, 100), 5200)
    Check("L2 one cold launch per browser, then every missing URL despite redirects", first.Length = 2
        && first[1] = 1 && first[2] = 4 && later.Length = 2 && later[1] = 2 && later[2] = 3)

    ; L3: monitors
    M(name, id, primary, mon, work) => {name: name, id: id, primary: primary, mon: mon, work: work, dpi: 96}
    m1 := M("\\.\DISPLAY1", "ID-A", 1, Rc(0, 0, 2560, 1440), Rc(0, 0, 2560, 1392))
    m2 := M("\\.\DISPLAY2", "ID-B", 0, Rc(2560, 0, 1920, 1080), Rc(2560, 0, 1920, 1032))
    m0 := M("\\.\DISPLAY3", "ID-C", 0, Rc(-1920, 0, 1920, 1080), Rc(-1920, 0, 1920, 1032))
    cases := [
        ["unchanged pair", m2, [m1, m2], "ID-B", "id"],
        ["second monitor gone", m2, [m1], "ID-A", "primary"],
        ["same id under another name", m2, [m1, M("\\.\DISPLAY7", "ID-B", 0, m2.mon, m2.work)], "ID-B", "id"],
        ["same id at another position", m0, [m1, M("\\.\DISPLAY3", "ID-C", 0, Rc(2560, 0, 1920, 1080), Rc(2560, 0, 1920, 1032))], "ID-C", "id"],
        ["no id on either side: name and rect", M("\\.\DISPLAY2", "", 0, m2.mon, m2.work), [M("\\.\DISPLAY1", "", 1, m1.mon, m1.work), M("\\.\DISPLAY2", "", 0, m2.mon, m2.work)], "\\.\DISPLAY2", "name+rect"],
        ["no id: renumbered, same rect", M("\\.\DISPLAY2", "", 0, m2.mon, m2.work), [M("\\.\DISPLAY1", "", 1, m1.mon, m1.work), M("\\.\DISPLAY5", "", 0, m2.mon, m2.work)], "\\.\DISPLAY5", "rect"],
        ["no id: same name, resolution changed", M("\\.\DISPLAY1", "", 1, Rc(0, 0, 1280, 800), Rc(0, 0, 1280, 752)), [M("\\.\DISPLAY1", "", 1, Rc(0, 0, 1360, 768), Rc(0, 0, 1360, 720))], "\\.\DISPLAY1", "name"],
        ["left of the primary (negative)", m0, [m0, m1], "ID-C", "id"],
        ["gone, another monitor moved into its place (review fix)", m2, [m1, M("\\.\DISPLAY3", "ID-C", 0, m2.mon, m2.work)], "ID-A", "primary"],
        ["gone, another monitor with its name and place", m2, [m1, M("\\.\DISPLAY2", "ID-C", 0, m2.mon, m2.work)], "ID-A", "primary"],
        ["saved without id: name and rect still decide", M("\\.\DISPLAY2", "", 0, m2.mon, m2.work), [m1, M("\\.\DISPLAY2", "ID-C", 0, m2.mon, m2.work)], "ID-C", "name+rect"],
    ]
    for c in cases {
        r := SnapSave.MapMonitor(c[2], c[3])
        key := r.monitor.id != "" ? r.monitor.id : r.monitor.name
        Check("L3 monitor: " c[1], key = c[4] && r.how = c[5], {got: key " " r.how, want: c[4] " " c[5]})
    }
    ; MapRect: the six rows of section 6.2
    rows := [[Rc(2560, 0, 1920, 1032), Rc(0, 0, 2560, 1392), Rc(2560, 0, 960, 1032), "0,0,1280,1392"]
        , [Rc(2560, 0, 1920, 1032), Rc(0, 0, 2560, 1392), Rc(2700, 100, 801, 601), "187,135,1068,811"]
        , [Rc(2560, 0, 1920, 1032), Rc(0, 0, 2560, 1392), Rc(4000, 100, 580, 400), "1787,135,773,539"]
        , [Rc(0, 0, 1280, 752), Rc(0, 0, 1360, 720), Rc(640, 0, 640, 376), "680,0,680,360"]
        , [Rc(0, 0, 1280, 752), Rc(0, 0, 1360, 720), Rc(0, 0, 426, 752), "0,0,453,720"]
        , [Rc(-1920, 0, 1920, 1032), Rc(2560, 0, 1920, 1032), Rc(-1900, 50, 800, 600), "2580,50,800,600"]]
    for row in rows {
        got := RS(SnapSave.MapRect(row[3], row[1], row[2]))
        Check("L3 MapRect " RS(row[3]) " from " RS(row[1]) " to " RS(row[2]), got = row[4], {got: got, want: row[4]})
    }
}

; ================================================================ L4

PartFile() {
    dir := A_Temp "\ahkg-save-test"
    DirCreate(dir)
    f := dir "\arr.ini"
    try FileDelete(f)
    try FileDelete(f ".bak")
    titles := ["Edge" Chr(0x200B) " - Microsoft Edge", "caf" Chr(0xE9) ".txt - Notepad", Chr(0x65E5) Chr(0x672C) Chr(0x8A9E) " - Paint", "a=b; c [x] ", "plain"]
    mons := [{name: "\\.\DISPLAY1", id: "\\?\DISPLAY#RHT1234#x", primary: 1, mon: Rc(0, 0, 1280, 800), work: Rc(0, 0, 1280, 752), dpi: 96}]
    slots := []
    loop 3 {
        s := A_Index, wins := []
        for i, t in titles
            wins.Push({exe: "app" i ".exe", title: t, class: "Cls" i, app: i = 2 ? "Microsoft.WindowsNotepad_8wekyb3d8bbwe!App" : "", state: i = 4 ? "maximized" : i = 5 ? "minimized" : "normal"
                , monitor: 1, frame: i <= 3 ? Rc(10 * s + i, 20 + i, 300 + s, 200 + i) : "", restore: i > 3 ? Rc(-7, 3, 900, 700 + s) : ""
                , maxOnRestore: i = 5 ? 1 : 0, square: i = 1 ? 1 : 0, hwnd: 0x10000 + i, pid: 4000 + i})
        slots.Push({saved: "2026-11-18 14:0" s ":00", active: s, monitors: mons, windows: wins})
    }
    text := SnapSave.Format(slots)
    fo := FileOpen(f, "w", "UTF-8-RAW"), fo.Write(text), fo.Close()
    raw := FileRead(f, "RAW")
    bom := raw.Size >= 3 && NumGet(raw, 0, "uchar") = 0xEF && NumGet(raw, 1, "uchar") = 0xBB
    Check("L4 written without a byte-order mark, CR LF", !bom && InStr(text, "`r`n"))
    back := SnapSave.Parse(FileRead(f, "UTF-8"))
    Check("L4 read back equal to what was written (a title's trailing space trimmed)", IsObject(back) && SnapSave.Format(back) == StrReplace(text, "[x] `r`n", "[x]`r`n"))
    ok := true
    for i, t in titles
        ok := ok && back[1].windows[i].title == Trim(t)
    Check("L4 titles with U+200B, e-acute, CJK, =, semicolon, [x] (trailing space trimmed)", ok)
    page := slots[1].windows[1], page.exe := "firefox.exe", page.class := "MozillaWindowClass"
    page.url := "https://example.org/Desk?q=1&x=2;z=3#view"
    secured := SnapSave.Format(slots)
    Check("L4 URL encrypted on disk and preserved", !InStr(secured, "example.org") && InStr(secured, "page=")
        && SnapSave.Parse(secured)[1].windows[1].url == page.url)
    damaged := RegExReplace(secured, "page=[0-9A-F]+", "page=invalid")
    Check("L4 broken blob still restores position", SnapSave.Parse(damaged)[1].windows[1].url = "")
    changed := StrReplace(secured, "exe=firefox.exe", "exe=cmd.exe")
    Check("L4 another exe cannot acquire URL handling", !BrowserPages.Page(SnapSave.Parse(changed)[1].windows[1]))

    ; hand edits
    ed := StrReplace(text, "frame=11,21,301,201", "frame=50,60,700,500")
    ed := StrReplace(ed, "[slot 1 window 2]`r`nexe=app2.exe", "[slot 1 window 2]`r`nunknown=1`r`nexe=app2.exe")
    ed := StrReplace(ed, "[slot 2 window 3]`r`nexe=app3.exe", "[slot 2 window 3]`r`nexx=app3.exe")
    ed := SubStr(ed, 1, StrLen(ed) - 12)                ; a truncated last line
    b2 := SnapSave.Parse(ed)
    Check("L4 hand-edited frame is used", IsObject(b2) && RS(b2[1].windows[1].frame) = "50,60,700,500", {got: IsObject(b2) ? RS(b2[1].windows[1].frame) : "unreadable"})
    Check("L4 unknown key ignored", IsObject(b2) && b2[1].windows[2].exe = "app2.exe")
    Check("L4 window section without exe dropped, the rest kept", IsObject(b2) && b2[2].windows.Length = 4 && b2[2].windows[3].exe = "app4.exe")
    Check("L4 active follows its window when one before it was dropped", IsObject(b2) && b2[3].active = 3 && b2[2].active = 2)
    Check("L4 no version: unreadable", !IsObject(SnapSave.Parse(StrReplace(text, "version=1", "versio=1"))))
    ; the library itself: a file that does not exist gives three empty slots
    SnapSave.File := dir "\missing.ini", SnapSave.Notify := false, SnapSave.Init()
    try FileDelete(SnapSave.File)
    SnapSave._sig := "-"
    Check("L4 no file: three empty slots", SnapSave.Slot(1) = "" && SnapSave.Slot(2) = "" && SnapSave.Slot(3) = "")
    DirDelete(dir, true)
}

; ================================================================ L5 (part)

PartToRect() {
    kinds := ["notepad", "explorer", "conhost", "regedit", "vscode", "win32", "edge", "calc"]      ; no terminal: its window opens in a Windows Terminal process other threads on the VM may share
    have := Map()
    for e in ReadRegistry()
        have[e.kind] := e.hwnd
    miss := ""
    for k in kinds
        if !have.Has(k)
            miss .= " " k
    if miss != "" {
        RunWait(A_ComSpec ' /c ""' A_AhkPath '" /ErrorStdOut "' A_ScriptDir '\apps.ahk" open' miss ' > C:\ahk-gordon\run\apps-open.log 2>&1"', , "Hide")
        for e in ReadRegistry()
            have[e.kind] := e.hwnd
    }
    wa := WorkAreaOf().wa
    rects := [Rc(wa.l + 13, wa.t + 7, 611, 413), Rc(wa.l, wa.t, 777, wa.h), Rc(wa.r - 701, wa.b - 333, 701, 333)
        , Rc(wa.r - 500, wa.t + 40, 600, 400), Rc(wa.l + 101, wa.t + 99, 703, 501), Rc(wa.l + wa.w // 2, wa.t, wa.w - wa.w // 2, wa.h // 2 + 1)]
    worst := 0
    for k in kinds {
        if !have.Has(k) {
            Check("L5 " k ": not opened", false)
            continue
        }
        h := have[k]
        EnsureRestored(h)
        for i, want in rects {
            r := Snap.ToRect(want, h, {square: true})
            fr := Snap._ReadFrame(h)
            worst := Max(worst, r.ms)
            exact := Win32.RectEq(fr, want)
            ok := exact && r.status = "exact" || r.status = "size-limit" && fr.l = Max(Min(want.l, Max(wa.r, want.r) - fr.w), wa.l)
            Check("L5 " k " rect " i " " RS(want), ok && r.ms < 400, {status: r.status, frame: RS(fr), ms: r.ms})
        }
        ; from maximized
        WinMaximize(h), Sleep(300)
        r := Snap.ToRect(rects[1], h)
        Check("L5 " k " from maximized", (r.status = "exact" || r.status = "size-limit") && !Win32.IsZoomed(h), {status: r.status, frame: RS(Snap._ReadFrame(h)), ms: r.ms})
        ; from minimized, without activation: another test window is the active one
        other := k = "notepad" ? have["explorer"] : have["notepad"]
        WinMinimize(h), Sleep(300)
        WinActivate(other), WinWaitActive(other, , 1), Sleep(100)
        fg := DllCall("GetForegroundWindow", "ptr")
        r := Snap.ToRect(rects[5], h, {activate: false, square: false})
        Sleep(150)
        fg2 := DllCall("GetForegroundWindow", "ptr")
        Check("L5 " k " from minimized, not activated", (r.status = "exact" || r.status = "size-limit") && !Win32.IsIconic(h) && fg2 = fg && fg = other
            && !Snap.Tracked.Has(h), {status: r.status, fgBefore: Format("0x{:X}", fg), fgAfter: Format("0x{:X}", fg2), hwnd: Format("0x{:X}", h), ms: r.ms})
    }
    Out({torectWorstMs: worst})
    Snap.UnsnapAll()
}

; ================================================================ L7 (part)

PartTaskbar() {
    t0 := QPC()
    b := Taskbar.Buttons()
    ms := Round(QPC() - t0, 1)
    Check("L7 the taskbar is readable", IsObject(b) && b.Length > 0, {buttons: IsObject(b) ? b.Length : 0, ms: ms, err: Taskbar.LastError})
    if !IsObject(b)
        return
    ids := ""
    for x in b
        ids .= x.id " | "
    Out({buttons: ids})
    ; (a) a known order: four windows of this script, each given an app id of its own (A, B, C, then a second
    ; A) and shown one after the other, so the taskbar appends a button for A, B and C in that order and puts
    ; the second A on A's button. Given most recent first as C, A2, B, A, the order must be A2, A, B, C.
    guis := Map(), stamp := A_TickCount
    for k in ["A", "B", "C", "A2"] {
        g := Gui("+Resize", "ahkg-taskbar-" k)
        id := "AhkGordon.TaskbarTest." stamp "." SubStr(k, 1, 1)
        Check("L7 setup: app id " k, SetWindowAppId(g.Hwnd, id))
        g.Show("x" (40 + 60 * A_Index) " y" (40 + 40 * A_Index) " w320 h160 NoActivate")
        guis[k] := g
        Sleep(500)                                   ; the button appears before the next window
    }
    Sleep(500)
    given := [guis["C"].Hwnd, guis["A2"].Hwnd, guis["B"].Hwnd, guis["A"].Hwnd]
    want := [guis["A2"].Hwnd, guis["A"].Hwnd, guis["B"].Hwnd, guis["C"].Hwnd]
    Names(list) {
        out := ""
        for h in list {
            n := Format("0x{:X}", h)
            for k, g in guis
                if g.Hwnd = h
                    n := k
            out .= (out = "" ? "" : ",") n
        }
        return out
    }
    for useResolver in [true, false] {
        Taskbar.UseResolver := useResolver
        o := Taskbar.Order(given)
        ok := o.source = "read" && o.order.Length = want.Length
        if ok
            for i, h in want
                ok := ok && o.order[i] = h
        Check("L7 Taskbar.Order " (useResolver ? "with" : "without") " the app resolver: buttons left to right, a combined button's windows in the order given"
            , ok, {got: Names(o.order), want: Names(want), source: o.source, ms: o.ms})
        ; the same windows given in another order: the buttons decide, only A2 and A swap
        o := Taskbar.Order([guis["A"].Hwnd, guis["B"].Hwnd, guis["C"].Hwnd, guis["A2"].Hwnd])
        Check("L7 Taskbar.Order " (useResolver ? "with" : "without") " the app resolver, other input order"
            , Names(o.order) = "A,A2,B,C", {got: Names(o.order)})
    }
    Taskbar.UseResolver := true
    ; (b) every ordinary window: each once, the read under 150 ms
    wins := []
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        if SnapSave._Ordinary(h)
            wins.Push(h)
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    o := Taskbar.Order(wins)
    seen := Map(), dup := false
    for h in o.order
        dup := dup || seen.Has(h), seen[h] := 1
    all := !dup && o.order.Length = wins.Length
    for h in wins
        all := all && seen.Has(h)
    Check("L7 Taskbar.Order of every ordinary window: each window once, under 150 ms", o.source = "read" && all && o.ms < 150
        , {windows: wins.Length, got: o.order.Length, ms: o.ms})
    ; (c) a fill that refuses its spot (6.3): the next candidate, also one meant for a spot further right that
    ; is not placed yet; a spot already placed keeps its window
    A := guis["A"].Hwnd, B := guis["B"].Hwnd, C := guis["C"].Hwnd
    Spot(n) => {entry: n, state: "normal", hwnd: 0, how: "", result: "", moved: false}
    s1 := Spot(1), s2 := Spot(2), used := Map(), queue := [A, B, C]
    SnapSave._NextFill(s1, queue, used), SnapSave._NextFill(s2, queue, used)
    Check("L11 model: two spots take the first two candidates", s1.hwnd = A && s2.hwnd = B, {got: Names([s1.hwnd, s2.hwnd])})
    SnapSave._Refill(s1, [s1, s2], queue, used)
    Check("L11 model: the left spot's fill refuses: it takes the right spot's, the right spot the next", s1.hwnd = B && s2.hwnd = C
        , {got: Names([s1.hwnd, s2.hwnd])})
    SnapSave._Refill(s1, [s1, s2], queue, used)
    Check("L11 model: refuses again: the left spot takes the last one, the right spot is left empty", s1.hwnd = C && !s2.hwnd && s2.how = ""
        , {got: Names([s1.hwnd, s2.hwnd])})
    s1 := Spot(1), s2 := Spot(2), used := Map(), queue := [A, B, C]
    SnapSave._NextFill(s1, queue, used), SnapSave._NextFill(s2, queue, used)
    s2.result := {status: "exact"}
    SnapSave._Refill(s1, [s1, s2], queue, used)
    Check("L11 model: a spot already placed keeps its window", s1.hwnd = C && s2.hwnd = B, {got: Names([s1.hwnd, s2.hwnd])})
    for k, g in guis
        g.Destroy()
}

; PKEY_AppUserModel_ID of a window: the taskbar groups the window under this id
SetWindowAppId(hwnd, id) {
    iid := Taskbar._Guid("{886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99}")                        ; IPropertyStore
    key := Taskbar._PKey("{9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3}", 5)
    if DllCall("shell32\SHGetPropertyStoreForWindow", "ptr", hwnd, "ptr", iid, "ptr*", &ps := 0, "int") != 0 || !ps
        return false
    str := Buffer(StrLen(id) * 2 + 2, 0), StrPut(id, str, "UTF-16")
    pv := Buffer(24, 0), NumPut("ushort", 31, pv, 0), NumPut("ptr", str.Ptr, pv, 8)              ; VT_LPWSTR
    ok := false
    try
        ok := ComCall(6, ps, "ptr", key, "ptr", pv, "int") = 0 && ComCall(7, ps, "int") = 0     ; SetValue, Commit
    finally
        ObjRelease(ps)
    return ok
}
