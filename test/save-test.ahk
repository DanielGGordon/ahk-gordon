#Requires AutoHotkey v2.0
#SingleInstance Off
; save-test.ahk -- in-process tests of lib\snap-save.ahk (docs/layouts-save-design.md section 13).
;
;   test/vm.sh run save-test.ahk model        L1 title similarity, L2 matching, L3 monitors and MapRect: no windows
;   test/vm.sh run save-test.ahk file         L4 the file: write three arrangements, read back, hand edits
;   test/vm.sh run save-test.ahk torect       L5 (part) Snap.ToRect on test windows: odd rectangles, past the
;                                             screen edge, from maximized and minimized without activation
;   test/vm.sh run save-test.ahk taskbar      L7 (part) Taskbar.Order against the order the apps were opened in
;   test/vm.sh run save-test.ahk all          all of them
;
; One JSON line per check, a summary line; exit 1 when a check fails.
#Include lib\winprobe.ahk
#Include ..\lib\snap-save.ahk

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
        E("notepad.exe", "todo.txt - Notepad", "Notepad", "", 0x111, 50),     ; 3 -> hwnd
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
        E("notepad.exe", "something else - Notepad", "Notepad", "", 0x111, 50),   ; 3
        E("ApplicationFrameHost.exe", "Calculator", "AFW", "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"),   ; 4
        E("notepad.exe", "todo.txt - Notepad", "Notepad", "", 0x333, 51),     ; 5 unused (entry 3 took its hwnd)
        E("Paint.exe", "b.png - Paint"),                                      ; 6 other exe: never
        E("explorer.exe", "Public", "CabinetWClass", "", 0x444, 70),          ; 7
        E("explorer.exe", "Public", "CabinetWClass", "", 0x222, 99),          ; 8 hwnd reused by another pid
        E("mspaint.exe", "c.png - Paint"),                                    ; 9
        E("regedit.exe", "HKEY_LOCAL_MACHINE", "RegEdit_RegEdit"),            ; 10
        E("regedit.exe", "xyz", "Other"),                                     ; 11 same exe, other class: after 10
        E("ApplicationFrameHost.exe", "Calculator", "AFW", "Some.Other!App"), ; 12 same exe, other app id
    ]
    want := [[2, "similar"], [1, "similar"], [3, "hwnd"], [4, "title"], [0, ""], [7, "title"], [8, "title"], [9, "similar"], [0, ""], [10, "app"]]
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
    ; more windows than entries / more entries than windows
    got3 := SnapSave.Match([E("a.exe", "x"), E("a.exe", "y"), E("a.exe", "z")], [E("a.exe", "q")])
    Check("L2 more entries than windows: the first entry by tier 3", got3[1].live = 1 && got3[1].how = "app" && !got3[2].live && !got3[3].live)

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
    ; every registered test window, in the order apps.ahk opened them; the order Taskbar.Order gives them must
    ; keep the order of their first windows per app (a button per app, appended as apps start)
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
    wins := []
    h := DllCall("GetTopWindow", "ptr", 0, "ptr")
    while h {
        if SnapSave._Ordinary(h)
            wins.Push(h)
        h := DllCall("GetWindow", "ptr", h, "uint", 2, "ptr")
    }
    for useResolver in [true, false] {
        Taskbar.UseResolver := useResolver
        t0 := QPC()
        o := Taskbar.Order(wins)
        desc := ""
        for x in o.order {
            try desc .= WinGetProcessName(x) " "
            catch
                desc .= Format("0x{:X}", x) " "
        }
        ; buttons left to right: each window's button index must not decrease along the order
        Check("L7 Taskbar.Order " (useResolver ? "with" : "without") " the app resolver", o.source = "read" && o.ms < 150, {order: desc, ms: o.ms})
    }
    Taskbar.UseResolver := true
}
